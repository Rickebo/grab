package uploads

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"golang.org/x/oauth2"
)

func TestOIDCGrantAndSession(t *testing.T) {
	config := Config{
		DataDir: t.TempDir(), PublicURL: "https://grab.example", Token: "static-token",
		MaxUploadBytes: 32, DefaultRetention: time.Hour, MaxRetention: time.Hour,
	}
	service, err := Open(config)
	if err != nil {
		t.Fatal(err)
	}
	defer service.Close()
	now := time.Now().Truncate(time.Second)
	service.clock = func() time.Time { return now }
	service.oidc = &loginProvider{sessionLifetime: time.Minute}
	service.handlers.HandleFunc("POST /api/v1/auth/session", service.exchangeGrant)
	code, verifier := oauth2.GenerateVerifier(), oauth2.GenerateVerifier()
	_, err = service.db.Exec("INSERT INTO oidc_grants VALUES (?, ?, ?, ?)",
		oauth2.S256ChallengeFromVerifier(code), oauth2.S256ChallengeFromVerifier(verifier), now.Add(time.Minute).Unix(), "oidc:test-user")
	if err != nil {
		t.Fatal(err)
	}

	exchange := func(clientVerifier string) *httptest.ResponseRecorder {
		t.Helper()
		payload, err := json.Marshal(map[string]string{"code": code, "verifier": clientVerifier})
		if err != nil {
			t.Fatal(err)
		}
		request := httptest.NewRequest(http.MethodPost, "/api/v1/auth/session", strings.NewReader(string(payload)))
		reply := httptest.NewRecorder()
		service.ServeHTTP(reply, request)
		return reply
	}
	if reply := exchange(oauth2.GenerateVerifier()); reply.Code != http.StatusUnauthorized {
		t.Fatalf("wrong verifier returned %d", reply.Code)
	}
	reply := exchange(verifier)
	if reply.Code != http.StatusOK {
		t.Fatalf("valid grant returned %d", reply.Code)
	}
	var session struct {
		Token     string `json:"token"`
		ExpiresAt int64  `json:"expires_at"`
	}
	if err := json.Unmarshal(reply.Body.Bytes(), &session); err != nil {
		t.Fatal(err)
	}
	if reply := exchange(verifier); reply.Code != http.StatusUnauthorized {
		t.Fatalf("replayed grant returned %d", reply.Code)
	}

	status := func(token string) int {
		request := httptest.NewRequest(http.MethodGet, "/api/v1/status", nil)
		request.Header.Set("Authorization", "Bearer "+token)
		reply := httptest.NewRecorder()
		service.ServeHTTP(reply, request)
		return reply.Code
	}
	if !validVerifier(session.Token) || session.ExpiresAt != now.Add(time.Minute).Unix() {
		t.Fatal("invalid session or expiry")
	}
	if result := status(session.Token); result != http.StatusOK {
		t.Fatalf("valid session returned %d", result)
	}
	now = now.Add(time.Minute)
	if result := status(session.Token); result != http.StatusUnauthorized {
		t.Fatalf("expired session returned %d", result)
	}
	if result := status(config.Token); result != http.StatusOK {
		t.Fatalf("static token returned %d", result)
	}
	if err := service.Expire(t.Context()); err != nil {
		t.Fatal(err)
	}
	var count int
	if err := service.db.QueryRow("SELECT COUNT(*) FROM oidc_sessions").Scan(&count); err != nil || count != 0 {
		t.Fatalf("session cleanup count = %d, error = %v", count, err)
	}
}
