package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestOpenAIChallenge(t *testing.T) {
	next := http.NotFoundHandler()
	vars := map[string]string{"PULS_API_TOKEN": "t", "PULS_MCP_OPENAI_CHALLENGE": " tok-123\n"}
	cfg, err := loadConfig(func(k string) string { return vars[k] })
	if err != nil {
		t.Fatal(err)
	}
	get := func(h http.Handler, method, path string) *httptest.ResponseRecorder {
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, httptest.NewRequest(method, path, nil))
		return rec
	}

	on := withOpenAIChallenge(cfg.openAIChallenge, next)
	if rec := get(on, http.MethodGet, openAIChallengePath); rec.Code != http.StatusOK || rec.Body.String() != "tok-123" {
		t.Errorf("challenge = %d %q, want 200 and exactly the token", rec.Code, rec.Body)
	}
	if rec := get(on, http.MethodPost, openAIChallengePath); rec.Code != http.StatusNotFound {
		t.Errorf("POST = %d, want 404", rec.Code)
	}
	if rec := get(on, http.MethodGet, "/other"); rec.Code != http.StatusNotFound {
		t.Errorf("another path = %d, want it passed on", rec.Code)
	}
	if rec := get(withOpenAIChallenge("", next), http.MethodGet, openAIChallengePath); rec.Code != http.StatusNotFound {
		t.Errorf("without a token = %d, want 404", rec.Code)
	}
}
