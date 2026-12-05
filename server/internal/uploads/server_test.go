package uploads

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestUploadAndExpire(t *testing.T) {
	config := Config{
		DataDir:          t.TempDir(),
		PublicURL:        "https://grab.example/",
		Token:            "test-token",
		MaxUploadBytes:   32,
		DefaultRetention: time.Hour,
		MaxRetention:     2 * time.Hour,
	}
	service, err := Open(config)
	if err != nil {
		t.Fatal(err)
	}
	defer service.Close()

	now := time.Date(2026, 12, 5, 12, 0, 0, 0, time.UTC)
	service.clock = func() time.Time { return now }
	request := func(method, path, token string, body io.Reader) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest(method, path, body)
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		recorder := httptest.NewRecorder()
		service.ServeHTTP(recorder, req)
		return recorder
	}

	path := "/api/v1/uploads?name=screenshot.png&retention_seconds=60"
	image := []byte("\x89PNG\r\n\x1a\nimage contents")
	if got := request("POST", path, "", bytes.NewReader(image)).Code; got != http.StatusUnauthorized {
		t.Fatalf("anonymous upload status = %d", got)
	}
	reader := struct{ io.Reader }{strings.NewReader(strings.Repeat("x", 33))}
	if got := request("POST", path, config.Token, reader).Code; got != http.StatusRequestEntityTooLarge {
		t.Fatalf("oversized streaming upload status = %d", got)
	}
	if got := request("POST", path+"000", config.Token, bytes.NewReader(image)).Code; got != http.StatusBadRequest {
		t.Fatalf("excessive retention status = %d", got)
	}

	created := request("POST", path, config.Token, bytes.NewReader(image))
	if created.Code != http.StatusCreated {
		t.Fatalf("upload status = %d, body = %s", created.Code, created.Body)
	}
	var reply struct {
		URL       string    `json:"url"`
		ExpiresAt time.Time `json:"expires_at"`
	}
	if err := json.Unmarshal(created.Body.Bytes(), &reply); err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(reply.URL, "https://grab.example/s/") || !reply.ExpiresAt.Equal(now.Add(time.Minute)) {
		t.Fatalf("unexpected upload metadata: %+v", reply)
	}
	share := strings.TrimPrefix(reply.URL, "https://grab.example")
	got := request("GET", share, "", nil)
	if got.Code != http.StatusOK || !bytes.Equal(got.Body.Bytes(), image) {
		t.Fatalf("share status = %d, body = %q", got.Code, got.Body)
	}
	if got.Header().Get("Content-Type") != "image/png" || !strings.HasPrefix(got.Header().Get("Content-Disposition"), "inline") {
		t.Fatalf("image headers = %v", got.Header())
	}
	now = now.Add(time.Minute)
	if got := request("GET", share, "", nil).Code; got != http.StatusNotFound {
		t.Fatalf("expired share status = %d", got)
	}
	if err := service.Expire(t.Context()); err != nil {
		t.Fatal(err)
	}
	object := filepath.Join(config.DataDir, "objects", strings.TrimPrefix(share, "/s/"))
	if _, err := os.Stat(object); !os.IsNotExist(err) {
		t.Fatalf("expired object still exists: %v", err)
	}
}
