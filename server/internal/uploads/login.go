package uploads

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/coreos/go-oidc/v3/oidc"
	"golang.org/x/oauth2"
)

const loginLifetime = 5 * time.Minute
const grantLifetime = time.Minute

var providerHTTP = &http.Client{
	Timeout:       15 * time.Second,
	CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
}

type OIDCConfig struct {
	Issuer          string
	ClientID        string
	ClientSecret    string
	SessionLifetime time.Duration
}

type loginProvider struct {
	oauth           oauth2.Config
	verifier        *oidc.IDTokenVerifier
	sessionLifetime time.Duration
}

func openProvider(public *url.URL, config OIDCConfig) (*loginProvider, error) {
	if config == (OIDCConfig{}) {
		return nil, nil
	}
	issuer, err := url.Parse(config.Issuer)
	if err != nil || !secureLoginURL(issuer) || issuer.User != nil ||
		issuer.RawQuery != "" || issuer.Fragment != "" || config.ClientID == "" || config.ClientSecret == "" {
		return nil, errors.New("OIDC requires an HTTPS issuer, a client ID and a client secret")
	}
	if !secureLoginURL(public) {
		return nil, errors.New("OIDC requires an HTTPS public URL outside loopback")
	}
	if config.SessionLifetime == 0 {
		config.SessionLifetime = 24 * time.Hour
	}
	if config.SessionLifetime < time.Minute {
		return nil, errors.New("OIDC upload sessions must last at least one minute")
	}

	ctx, cancel := context.WithTimeout(oidc.ClientContext(context.Background(), providerHTTP), 15*time.Second)
	defer cancel()
	provider, err := oidc.NewProvider(ctx, config.Issuer)
	if err != nil {
		return nil, fmt.Errorf("discover OIDC provider: %w", err)
	}
	endpoint := provider.Endpoint()
	for _, raw := range []string{endpoint.AuthURL, endpoint.TokenURL} {
		address, err := url.Parse(raw)
		if err != nil || !secureLoginURL(address) || address.User != nil {
			return nil, errors.New("OIDC authorization and token endpoints must use HTTPS outside loopback")
		}
	}
	var metadata struct {
		JWKSURL string `json:"jwks_uri"`
	}
	if err := provider.Claims(&metadata); err != nil {
		return nil, fmt.Errorf("read OIDC provider metadata: %w", err)
	}
	keys, err := url.Parse(metadata.JWKSURL)
	if err != nil || !secureLoginURL(keys) || keys.User != nil {
		return nil, errors.New("OIDC signing keys must use HTTPS outside loopback")
	}
	callback := *public
	callback.Path = strings.TrimRight(public.Path, "/") + "/auth/callback"
	callback.RawPath = ""
	return &loginProvider{
		oauth: oauth2.Config{
			ClientID: config.ClientID, ClientSecret: config.ClientSecret,
			Endpoint: endpoint, RedirectURL: callback.String(), Scopes: []string{oidc.ScopeOpenID},
		},
		verifier:        provider.VerifierContext(ctx, &oidc.Config{ClientID: config.ClientID}),
		sessionLifetime: config.SessionLifetime,
	}, nil
}

func secureLoginURL(address *url.URL) bool {
	host := address.Hostname()
	return host != "" && (address.Scheme == "https" ||
		(address.Scheme == "http" && (host == "localhost" || net.ParseIP(host).IsLoopback())))
}

func (s *Server) setupLogin() error {
	_, err := s.db.Exec(`
		CREATE TABLE IF NOT EXISTS oidc_logins (
			state TEXT PRIMARY KEY NOT NULL,
			port INTEGER NOT NULL,
			client_state TEXT NOT NULL,
			challenge TEXT NOT NULL,
			nonce TEXT NOT NULL,
			verifier TEXT NOT NULL,
			expires_at INTEGER NOT NULL
		);
		CREATE TABLE IF NOT EXISTS oidc_grants (
			digest TEXT PRIMARY KEY NOT NULL,
			challenge TEXT NOT NULL,
			expires_at INTEGER NOT NULL
		);
		CREATE TABLE IF NOT EXISTS oidc_sessions (
			digest TEXT PRIMARY KEY NOT NULL,
			expires_at INTEGER NOT NULL
		);
		CREATE INDEX IF NOT EXISTS oidc_logins_expiry ON oidc_logins (expires_at);
		CREATE INDEX IF NOT EXISTS oidc_grants_expiry ON oidc_grants (expires_at);
		CREATE INDEX IF NOT EXISTS oidc_sessions_expiry ON oidc_sessions (expires_at);`)
	if err != nil {
		return err
	}
	s.handlers.HandleFunc("GET /auth/login", s.startLogin)
	s.handlers.HandleFunc("GET /auth/callback", s.finishLogin)
	s.handlers.HandleFunc("POST /api/v1/auth/session", s.exchangeGrant)
	return nil
}

func loginHeaders(w http.ResponseWriter) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Referrer-Policy", "no-referrer")
}

func validVerifier(value string) bool {
	decoded, err := base64.RawURLEncoding.Strict().DecodeString(value)
	return err == nil && len(decoded) == sha256.Size && len(value) == 43
}

func (s *Server) startLogin(w http.ResponseWriter, r *http.Request) {
	loginHeaders(w)
	query := r.URL.Query()
	port, err := strconv.Atoi(query.Get("port"))
	clientState, challenge := query.Get("state"), query.Get("challenge")
	if err != nil || port < 1024 || port > 65535 || !validVerifier(clientState) || !validVerifier(challenge) {
		writeError(w, http.StatusBadRequest, "invalid sign-in request")
		return
	}
	state, nonce, verifier := oauth2.GenerateVerifier(), oauth2.GenerateVerifier(), oauth2.GenerateVerifier()
	_, err = s.db.ExecContext(r.Context(), `INSERT INTO oidc_logins
		(state, port, client_state, challenge, nonce, verifier, expires_at) VALUES (?, ?, ?, ?, ?, ?, ?)`,
		state, port, clientState, challenge, nonce, verifier, s.clock().Add(loginLifetime).Unix())
	if err != nil {
		fail(w, "create OIDC login", err)
		return
	}
	http.Redirect(w, r, s.oidc.oauth.AuthCodeURL(state, oidc.Nonce(nonce),
		oauth2.S256ChallengeOption(verifier)), http.StatusFound)
}

func (s *Server) finishLogin(w http.ResponseWriter, r *http.Request) {
	loginHeaders(w)
	query := r.URL.Query()
	var port int
	var clientState, challenge, nonce, verifier string
	err := s.db.QueryRowContext(r.Context(), `DELETE FROM oidc_logins WHERE state = ? AND expires_at > ?
		RETURNING port, client_state, challenge, nonce, verifier`, query.Get("state"), s.clock().Unix()).
		Scan(&port, &clientState, &challenge, &nonce, &verifier)
	if errors.Is(err, sql.ErrNoRows) {
		writeError(w, http.StatusBadRequest, "invalid or expired sign-in")
		return
	}
	if err != nil {
		fail(w, "consume OIDC login", err)
		return
	}

	callback := url.URL{Scheme: "http", Host: fmt.Sprintf("127.0.0.1:%d", port), Path: "/callback"}
	values := url.Values{"state": {clientState}}
	ctx, cancel := context.WithTimeout(oidc.ClientContext(r.Context(), providerHTTP), 15*time.Second)
	defer cancel()
	if code := query.Get("code"); code == "" || !s.verifyLogin(ctx, code, verifier, nonce) {
		values.Set("error", "sign_in_failed")
	} else {
		grant := oauth2.GenerateVerifier()
		_, err := s.db.ExecContext(r.Context(), "INSERT INTO oidc_grants VALUES (?, ?, ?)",
			oauth2.S256ChallengeFromVerifier(grant), challenge, s.clock().Add(grantLifetime).Unix())
		if err != nil {
			fail(w, "create OIDC grant", err)
			return
		}
		values.Set("code", grant)
	}
	callback.RawQuery = values.Encode()
	http.Redirect(w, r, callback.String(), http.StatusSeeOther)
}

func (s *Server) verifyLogin(ctx context.Context, code, verifier, nonce string) bool {
	token, err := s.oidc.oauth.Exchange(ctx, code, oauth2.VerifierOption(verifier))
	if err != nil {
		slog.Warn("OIDC code exchange failed")
		return false
	}
	raw, _ := token.Extra("id_token").(string)
	identity, err := s.oidc.verifier.Verify(ctx, raw)
	if err != nil {
		slog.Warn("OIDC identity verification failed")
		return false
	}
	var claims struct {
		AuthorizedParty string `json:"azp"`
	}
	if err := identity.Claims(&claims); err != nil {
		return false
	}
	client := s.oidc.oauth.ClientID
	return identity.Subject != "" && identity.Nonce == nonce &&
		(claims.AuthorizedParty == client || (claims.AuthorizedParty == "" && len(identity.Audience) == 1))
}

func (s *Server) exchangeGrant(w http.ResponseWriter, r *http.Request) {
	loginHeaders(w)
	var input struct {
		Code     string `json:"code"`
		Verifier string `json:"verifier"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	if err := decoder.Decode(&input); err != nil || !validVerifier(input.Code) || !validVerifier(input.Verifier) {
		writeError(w, http.StatusBadRequest, "invalid sign-in grant")
		return
	}

	token := oauth2.GenerateVerifier()
	now := s.clock()
	expiry := now.Add(s.oidc.sessionLifetime)
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		fail(w, "begin OIDC session", err)
		return
	}
	defer tx.Rollback()
	var grant string
	err = tx.QueryRowContext(r.Context(), `DELETE FROM oidc_grants
		WHERE digest = ? AND challenge = ? AND expires_at > ? RETURNING digest`,
		oauth2.S256ChallengeFromVerifier(input.Code), oauth2.S256ChallengeFromVerifier(input.Verifier), now.Unix()).Scan(&grant)
	if errors.Is(err, sql.ErrNoRows) {
		writeError(w, http.StatusUnauthorized, "invalid or expired sign-in grant")
		return
	}
	if err != nil {
		fail(w, "consume OIDC grant", err)
		return
	}
	if _, err := tx.ExecContext(r.Context(), "INSERT INTO oidc_sessions VALUES (?, ?)",
		oauth2.S256ChallengeFromVerifier(token), expiry.Unix()); err != nil {
		fail(w, "create OIDC session", err)
		return
	}
	if err := tx.Commit(); err != nil {
		fail(w, "commit OIDC session", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"token": token, "expires_at": expiry.Unix()})
}

func (s *Server) validSession(ctx context.Context, authorization string) (bool, error) {
	token, bearer := strings.CutPrefix(authorization, "Bearer ")
	if s.oidc == nil || !bearer || !validVerifier(token) {
		return false, nil
	}
	var valid int
	err := s.db.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM oidc_sessions
		WHERE digest = ? AND expires_at > ?)`,
		oauth2.S256ChallengeFromVerifier(token), s.clock().Unix()).Scan(&valid)
	return valid == 1, err
}

func (s *Server) expireLogins(ctx context.Context) error {
	now := s.clock().Unix()
	for _, statement := range []string{
		"DELETE FROM oidc_logins WHERE expires_at <= ?",
		"DELETE FROM oidc_grants WHERE expires_at <= ?",
		"DELETE FROM oidc_sessions WHERE expires_at <= ?",
	} {
		if _, err := s.db.ExecContext(ctx, statement, now); err != nil {
			return err
		}
	}
	return nil
}
