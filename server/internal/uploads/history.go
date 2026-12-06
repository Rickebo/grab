package uploads

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"time"
)

const staticOwner = "token"
const historyPageSize = 50

type historyEntry struct {
	ID        string    `json:"id"`
	Name      string    `json:"name"`
	URL       string    `json:"url"`
	ExpiresAt time.Time `json:"expires_at"`
}

func (s *Server) history(w http.ResponseWriter, r *http.Request, owner string) {
	before := int64(math.MaxInt64)
	if value := r.URL.Query().Get("before"); value != "" {
		var err error
		before, err = strconv.ParseInt(value, 10, 64)
		if err != nil || before < 1 {
			writeError(w, http.StatusBadRequest, "invalid history cursor")
			return
		}
	}
	// The server token can also manage old uploads whose owner was never stored.
	rows, err := s.db.QueryContext(r.Context(), `SELECT rowid, id, name, expires_at FROM uploads
		WHERE rowid < ? AND expires_at > ? AND (owner = ? OR (? = 'token' AND owner = ''))
		ORDER BY rowid DESC LIMIT ?`, before, s.clock().Unix(), owner, owner, historyPageSize+1)
	if err != nil {
		fail(w, "list shares", err)
		return
	}
	defer rows.Close()

	result := struct {
		Items []historyEntry `json:"items"`
		Next  string         `json:"next,omitempty"`
	}{Items: make([]historyEntry, 0, historyPageSize)}
	var last int64
	for rows.Next() {
		if len(result.Items) == historyPageSize {
			result.Next = strconv.FormatInt(last, 10)
			break
		}
		var item historyEntry
		var expires int64
		if err := rows.Scan(&last, &item.ID, &item.Name, &expires); err != nil {
			fail(w, "read share history", err)
			return
		}
		item.URL = s.public.JoinPath("s", item.ID).String()
		item.ExpiresAt = time.Unix(expires, 0).UTC()
		result.Items = append(result.Items, item)
	}
	if err := rows.Err(); err != nil {
		fail(w, "read share history", err)
		return
	}
	writeJSON(w, http.StatusOK, result)
}

func (s *Server) deleteShare(w http.ResponseWriter, r *http.Request, owner string) {
	id := r.PathValue("id")
	if !validID(id) {
		http.NotFound(w, r)
		return
	}
	// Revoke the link first. Expire retries removal if the storage is unavailable.
	err := s.db.QueryRowContext(r.Context(), `UPDATE uploads SET expires_at = 0
		WHERE id = ? AND expires_at > ? AND (owner = ? OR (? = 'token' AND owner = ''))
		RETURNING id`, id, s.clock().Unix(), owner, owner).Scan(&id)
	if errors.Is(err, sql.ErrNoRows) {
		http.NotFound(w, r)
		return
	}
	if err != nil {
		fail(w, "revoke share", err)
		return
	}
	if err := s.removeShare(r.Context(), id); err != nil {
		slog.Error("remove revoked share", "error", err)
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) removeShare(ctx context.Context, id string) error {
	if err := os.Remove(filepath.Join(s.objects, id)); err != nil && !errors.Is(err, os.ErrNotExist) {
		return fmt.Errorf("remove object %s: %w", id, err)
	}
	_, err := s.db.ExecContext(ctx, "DELETE FROM uploads WHERE id = ?", id)
	return err
}
