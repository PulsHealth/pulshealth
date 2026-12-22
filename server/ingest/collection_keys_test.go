package main

import (
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
)

// The vector in docs/business.md and web/lib/business/tokens.test.ts.
const (
	vectorKey   = "pck_AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
	vectorUser  = "5ea4d000-0000-4000-8000-000000000001"
	vectorToken = "pcm_aZgYdOJg0mU30fY4RyzJNypYnU0Ga9GblguYxNw8etQ"
)

func TestPersonTokenVector(t *testing.T) {
	if got := personToken(vectorKey, vectorUser); got != vectorToken {
		t.Fatalf("personToken = %q", got)
	}
	if got := personToken(vectorKey, "5EA4D000-0000-4000-8000-000000000001"); got != vectorToken {
		t.Fatal("an uppercase X-User-ID, as iOS writes UUIDs, must give the same token")
	}
}

func TestParseCollectionKeys(t *testing.T) {
	keys, err := parseCollectionKeys(" " + vectorKey + ", ," + vectorKey + " ")
	if err != nil || len(keys) != 2 {
		t.Fatalf("keys %v, err %v", keys, err)
	}
	if keys, err := parseCollectionKeys(""); err != nil || keys != nil {
		t.Fatalf("empty: keys %v, err %v", keys, err)
	}
	for _, bad := range []string{"change-me", vectorKey[:20], vectorToken} {
		if _, err := parseCollectionKeys(bad); err == nil {
			t.Errorf("%q was accepted", bad)
		}
	}
}

func TestCollectionTokenAuthenticatesOnlyItsOwnUser(t *testing.T) {
	fr := newFakeResolver()
	srv := newServer(&fakeStore{}, fr, "", false, false, slog.New(slog.NewJSONHandler(io.Discard, nil)))
	call := func(token, user string) int {
		req := httptest.NewRequest(http.MethodGet, "/v1/capabilities", nil)
		req.Header.Set("Authorization", "Bearer "+token)
		if user != "" {
			req.Header.Set("X-User-ID", user)
		}
		rec := httptest.NewRecorder()
		srv.routes().ServeHTTP(rec, req)
		return rec.Code
	}

	if code := call(vectorToken, vectorUser); code != http.StatusUnauthorized {
		t.Fatalf("no keys configured: %d", code)
	}
	srv.collectionKeys = []string{"pck_BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB", vectorKey}
	if code := call(vectorToken, vectorUser); code != http.StatusOK {
		t.Errorf("own user: %d", code)
	}
	for name, user := range map[string]string{"another user": otherUser, "no user": "", "not a UUID": "me"} {
		if code := call(vectorToken, user); code != http.StatusUnauthorized {
			t.Errorf("%s: %d", name, code)
		}
	}
	if code := call(vectorKey, vectorUser); code != http.StatusUnauthorized {
		t.Errorf("the key itself as a token: %d", code)
	}
	if n := fr.calls.Load(); n != 1 {
		t.Errorf("%d device-token lookups; only the key itself should reach the database", n)
	}
}
