package uploads

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"mime"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	_ "modernc.org/sqlite"
)

type Config struct {
	DataDir          string
	PublicURL        string
	Token            string
	OIDC             OIDCConfig
	MaxUploadBytes   int64
	DefaultRetention time.Duration
	MaxRetention     time.Duration
}

type Server struct {
	db       *sql.DB
	objects  string
	public   *url.URL
	token    [sha256.Size]byte
	config   Config
	clock    func() time.Time
	handlers *http.ServeMux
	oidc     *loginProvider
}

func Open(config Config) (*Server, error) {
	public, err := url.Parse(config.PublicURL)
	if err != nil || public.Hostname() == "" || (public.Scheme != "https" && public.Scheme != "http") ||
		public.User != nil || public.RawQuery != "" || public.Fragment != "" {
		return nil, errors.New("public URL must be an HTTP(S) base URL")
	}
	if config.DataDir == "" || config.MaxUploadBytes < 1 ||
		config.DefaultRetention < time.Second || config.MaxRetention < config.DefaultRetention {
		return nil, errors.New("provide a storage directory, a positive upload limit and valid retention limits")
	}

	if strings.TrimSpace(config.Token) == "" && config.OIDC == (OIDCConfig{}) {
		return nil, errors.New("configure an upload token or OIDC")
	}
	provider, err := openProvider(public, config.OIDC)
	if err != nil {
		return nil, err
	}

	objects := filepath.Join(config.DataDir, "objects")
	if err := os.MkdirAll(objects, 0700); err != nil {
		return nil, err
	}
	db, err := sql.Open("sqlite", filepath.Join(config.DataDir, "grab.db"))
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1)
	_, err = db.Exec(`CREATE TABLE IF NOT EXISTS uploads (
		id TEXT PRIMARY KEY NOT NULL,
		name TEXT NOT NULL,
		content_type TEXT NOT NULL,
		expires_at INTEGER NOT NULL
	);
	CREATE INDEX IF NOT EXISTS uploads_expiry ON uploads (expires_at, id)`)
	if err != nil {
		db.Close()
		return nil, err
	}

	server := &Server{
		db: db, objects: objects, public: public, token: sha256.Sum256([]byte("Bearer " + config.Token)),
		config: config, clock: time.Now, handlers: http.NewServeMux(), oidc: provider,
	}
	if err := server.removeInterruptedUploads(); err != nil {
		db.Close()
		return nil, err
	}
	if provider != nil {
		if err := server.setupLogin(); err != nil {
			db.Close()
			return nil, err
		}
	}
	server.handlers.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusNoContent)
	})
	server.handlers.HandleFunc("GET /api/v1/status", server.requireToken(server.status))
	server.handlers.HandleFunc("POST /api/v1/uploads", server.requireToken(server.upload))
	server.handlers.HandleFunc("GET /s/{id}", server.share)
	return server, nil
}

func (s *Server) Close() error {
	return s.db.Close()
}

func (s *Server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("X-Content-Type-Options", "nosniff")
	s.handlers.ServeHTTP(w, r)
}

func (s *Server) requireToken(handler http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		digest := sha256.Sum256([]byte(r.Header.Get("Authorization")))
		if strings.TrimSpace(s.config.Token) != "" && subtle.ConstantTimeCompare(digest[:], s.token[:]) == 1 {
			handler(w, r)
			return
		}
		valid, err := s.validSession(r.Context(), r.Header.Get("Authorization"))
		if err != nil {
			fail(w, "verify upload session", err)
			return
		}
		if !valid {
			w.Header().Set("WWW-Authenticate", "Bearer")
			writeError(w, http.StatusUnauthorized, "valid upload token required")
			return
		}
		handler(w, r)
	}
}

func (s *Server) status(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]int64{
		"default_retention_seconds": int64(s.config.DefaultRetention / time.Second),
		"max_retention_seconds":     int64(s.config.MaxRetention / time.Second),
		"max_upload_bytes":          s.config.MaxUploadBytes,
	})
}

func (s *Server) upload(w http.ResponseWriter, r *http.Request) {
	name := r.URL.Query().Get("name")
	if name == "" || name == "." || name == ".." || len(name) > 1024 ||
		strings.ContainsAny(name, "/\\") || strings.ContainsAny(name, "\x00\r\n") {
		writeError(w, http.StatusBadRequest, "a file name is required")
		return
	}
	retention := s.config.DefaultRetention
	if raw := r.URL.Query().Get("retention_seconds"); raw != "" {
		seconds, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || seconds < 1 || seconds > int64(s.config.MaxRetention/time.Second) {
			writeError(w, http.StatusBadRequest, "retention_seconds exceeds the configured limits")
			return
		}
		retention = time.Duration(seconds) * time.Second
	}
	if r.ContentLength > s.config.MaxUploadBytes {
		writeError(w, http.StatusRequestEntityTooLarge, "upload exceeds the configured size limit")
		return
	}

	file, err := os.CreateTemp(s.objects, ".upload-")
	if err != nil {
		fail(w, "create temporary upload", err)
		return
	}
	defer os.Remove(file.Name())
	defer file.Close()

	if _, err := io.Copy(file, http.MaxBytesReader(w, r.Body, s.config.MaxUploadBytes)); err != nil {
		var limitError *http.MaxBytesError
		if errors.As(err, &limitError) {
			writeError(w, http.StatusRequestEntityTooLarge, "upload exceeds the configured size limit")
		} else if errors.Is(err, io.ErrUnexpectedEOF) {
			writeError(w, http.StatusBadRequest, "upload ended early")
		} else {
			fail(w, "write upload", err)
		}
		return
	}

	var header [512]byte
	readBytes, err := file.ReadAt(header[:], 0)
	if err != nil && !errors.Is(err, io.EOF) {
		fail(w, "read upload header", err)
		return
	}
	if err := file.Sync(); err != nil {
		fail(w, "sync upload", err)
		return
	}
	if err := file.Close(); err != nil {
		fail(w, "close upload", err)
		return
	}

	var key [16]byte
	rand.Read(key[:])
	id := hex.EncodeToString(key[:])
	object := filepath.Join(s.objects, id)
	if err := os.Rename(file.Name(), object); err != nil {
		fail(w, "finalize upload", err)
		return
	}

	expires := s.clock().Add(retention).UTC().Truncate(time.Second)
	contentType := http.DetectContentType(header[:readBytes])
	if _, err := s.db.ExecContext(r.Context(),
		"INSERT INTO uploads (id, name, content_type, expires_at) VALUES (?, ?, ?, ?)",
		id, name, contentType, expires.Unix()); err != nil {
		os.Remove(object)
		fail(w, "index upload", err)
		return
	}

	writeJSON(w, http.StatusCreated, struct {
		URL       string    `json:"url"`
		ExpiresAt time.Time `json:"expires_at"`
	}{URL: s.public.JoinPath("s", id).String(), ExpiresAt: expires})
}

func (s *Server) share(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	if !validID(id) {
		http.NotFound(w, r)
		return
	}
	var name, contentType string
	err := s.db.QueryRowContext(r.Context(),
		"SELECT name, content_type FROM uploads WHERE id = ? AND expires_at > ?", id, s.clock().Unix(),
	).Scan(&name, &contentType)
	if errors.Is(err, sql.ErrNoRows) {
		http.NotFound(w, r)
		return
	}
	if err != nil {
		fail(w, "load share", err)
		return
	}

	file, err := os.Open(filepath.Join(s.objects, id))
	if errors.Is(err, os.ErrNotExist) {
		http.NotFound(w, r)
		return
	}
	if err != nil {
		fail(w, "open share", err)
		return
	}
	defer file.Close()

	disposition := "attachment"
	switch contentType {
	case "image/png", "image/jpeg", "image/gif", "image/webp":
		disposition = "inline"
	default:
		contentType = "application/octet-stream"
	}
	w.Header().Set("Content-Type", contentType)
	w.Header().Set("Content-Disposition", mime.FormatMediaType(disposition, map[string]string{"filename": name}))
	w.Header().Set("Cache-Control", "private, no-store")
	w.Header().Set("Referrer-Policy", "no-referrer")
	http.ServeContent(w, r, name, time.Time{}, file)
}

func (s *Server) Expire(ctx context.Context) error {
	if s.oidc != nil {
		if err := s.expireLogins(ctx); err != nil {
			slog.Error("expire sign-ins", "error", err)
		}
	}
	rows, err := s.db.QueryContext(ctx,
		"SELECT id FROM uploads WHERE expires_at <= ? ORDER BY expires_at, id LIMIT 256", s.clock().Unix())
	if err != nil {
		return err
	}
	var ids []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			return err
		}
		ids = append(ids, id)
	}
	if err := rows.Close(); err != nil {
		return err
	}
	if err := rows.Err(); err != nil {
		return err
	}

	var failures []error
	for _, id := range ids {
		if err := ctx.Err(); err != nil {
			return err
		}
		if err := os.Remove(filepath.Join(s.objects, id)); err != nil && !errors.Is(err, os.ErrNotExist) {
			failures = append(failures, fmt.Errorf("remove expired object %s: %w", id, err))
			continue
		}
		if _, err := s.db.ExecContext(ctx, "DELETE FROM uploads WHERE id = ?", id); err != nil {
			failures = append(failures, err)
		}
	}
	return errors.Join(failures...)
}

func (s *Server) removeInterruptedUploads() error {
	directory, err := os.Open(s.objects)
	if err != nil {
		return err
	}
	defer directory.Close()

	for {
		entries, err := directory.ReadDir(256)
		for _, entry := range entries {
			name := entry.Name()
			if !entry.Type().IsRegular() {
				continue
			}
			if validID(name) {
				var present int
				err := s.db.QueryRow("SELECT 1 FROM uploads WHERE id = ?", name).Scan(&present)
				if err == nil {
					continue
				}
				if !errors.Is(err, sql.ErrNoRows) {
					return err
				}
			} else if !strings.HasPrefix(name, ".upload-") {
				continue
			}
			if err := os.Remove(filepath.Join(s.objects, name)); err != nil {
				return err
			}
		}
		if errors.Is(err, io.EOF) {
			return nil
		}
		if err != nil {
			return err
		}
	}
}

func validID(id string) bool {
	if len(id) != 32 {
		return false
	}
	_, err := hex.DecodeString(id)
	return err == nil
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(value); err != nil {
		slog.Debug("write JSON response", "error", err)
	}
}

func writeError(w http.ResponseWriter, status int, message string) {
	writeJSON(w, status, map[string]string{"error": message})
}

func fail(w http.ResponseWriter, operation string, err error) {
	slog.Error(operation, "error", err)
	writeError(w, http.StatusInternalServerError, "server could not complete the request")
}
