package uploads

import (
	"database/sql"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"golang.org/x/oauth2"
)

func TestHistoryOwnershipAndLegacyDeletion(t *testing.T) {
	config := Config{
		DataDir: t.TempDir(), PublicURL: "https://grab.example", Token: "static-token",
		MaxUploadBytes: 32, DefaultRetention: time.Hour, MaxRetention: time.Hour,
	}
	now := time.Now().Truncate(time.Second)
	legacyID := strings.Repeat("a", 32)
	db, err := sql.Open("sqlite", filepath.Join(config.DataDir, "grab.db"))
	if err != nil {
		t.Fatal(err)
	}
	_, err = db.Exec(`CREATE TABLE uploads (
		id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, content_type TEXT NOT NULL, expires_at INTEGER NOT NULL
	);
	INSERT INTO uploads VALUES (?, 'legacy.txt', 'text/plain', ?)`, legacyID, now.Add(time.Hour).Unix())
	db.Close()
	if err != nil {
		t.Fatal(err)
	}

	service, err := Open(config)
	if err != nil {
		t.Fatal(err)
	}
	defer service.Close()
	service.clock = func() time.Time { return now }
	service.oidc = &loginProvider{}
	object := filepath.Join(service.objects, legacyID)
	if err := os.WriteFile(object, []byte("legacy share"), 0600); err != nil {
		t.Fatal(err)
	}

	newSession := func(owner string) string {
		t.Helper()
		token := oauth2.GenerateVerifier()
		_, err := service.db.Exec(`INSERT INTO oidc_sessions (digest, expires_at, owner) VALUES (?, ?, ?)`,
			oauth2.S256ChallengeFromVerifier(token), now.Add(time.Hour).Unix(), owner)
		if err != nil {
			t.Fatal(err)
		}
		return token
	}
	alice, bob, oldSession := newSession("oidc:alice"), newSession("oidc:bob"), newSession("")
	const api = "/api/v1/uploads"
	request := func(method, path, token, body string, status int) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		reply := httptest.NewRecorder()
		service.ServeHTTP(reply, req)
		if reply.Code != status {
			t.Fatalf("%s %s returned %d, want %d: %s", method, path, reply.Code, status, reply.Body)
		}
		return reply
	}

	request("GET", api, "", "", http.StatusUnauthorized)
	request("GET", api, oldSession, "", http.StatusUnauthorized)
	request("DELETE", api+"/"+legacyID, "", "", http.StatusUnauthorized)
	request("DELETE", api+"/"+legacyID, alice, "", http.StatusNotFound)
	if reply := request("GET", "/s/"+legacyID, "", "", http.StatusOK); reply.Body.String() != "legacy share" {
		t.Fatalf("migrated share returned %q", reply.Body)
	}

	checkHistory := func(token, name string) historyEntry {
		t.Helper()
		reply := request("GET", api, token, "", http.StatusOK)
		var history struct{ Items []historyEntry }
		if err := json.Unmarshal(reply.Body.Bytes(), &history); err != nil {
			t.Fatal(err)
		}
		if name == "" && len(history.Items) == 0 {
			return historyEntry{}
		}
		if len(history.Items) != 1 || history.Items[0].Name != name {
			t.Fatalf("history for expected name %q contains %+v", name, history.Items)
		}
		return history.Items[0]
	}
	checkHistory(config.Token, "legacy.txt")
	request("POST", api+"?name=alice.txt", alice, "Alice's share", http.StatusCreated)
	entry := checkHistory(alice, "alice.txt")
	checkHistory(bob, "")
	checkHistory(config.Token, "legacy.txt")
	request("DELETE", api+"/"+entry.ID, bob, "", http.StatusNotFound)
	request("GET", "/s/"+entry.ID, "", "", http.StatusOK)
	request("DELETE", api+"/"+entry.ID, alice, "", http.StatusNoContent)
	request("GET", "/s/"+entry.ID, "", "", http.StatusNotFound)
	checkHistory(alice, "")

	request("DELETE", api+"/"+legacyID, config.Token, "", http.StatusNoContent)
	request("GET", "/s/"+legacyID, "", "", http.StatusNotFound)
	checkHistory(config.Token, "")
	for _, id := range []string{legacyID, entry.ID} {
		if _, err := os.Stat(filepath.Join(service.objects, id)); !os.IsNotExist(err) {
			t.Fatalf("deleted share %s object still exists: %v", id, err)
		}
	}
}
