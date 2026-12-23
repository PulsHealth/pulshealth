package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	ownerTok   = "2222222222222222222222222222222222222222222222222222222222222222"
	invitedTok = "3333333333333333333333333333333333333333333333333333333333333333"
)

type fakeInviter struct{ names []string }

func (f *fakeInviter) Invite(_ context.Context, name string) (string, string, error) {
	f.names = append(f.names, name)
	return invitedTok, otherUser, nil
}
func (f *fakeInviter) RenewInvitation(_ context.Context, userID string) (string, error) {
	if userID != otherUser {
		return "", errTokenNotFound
	}
	return invitedTok, nil
}
func (f *fakeInviter) StopInvitation(ctx context.Context, userID string) error {
	_, err := f.RenewInvitation(ctx, userID)
	return err
}
func (f *fakeInviter) Invitations(context.Context) ([]invitation, error) { return nil, nil }

func send(t *testing.T, srv *Server, method, path, token, body string) *httptest.ResponseRecorder {
	t.Helper()
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	req.Header.Set("Authorization", "Bearer "+token)
	req.RemoteAddr = devicePeer
	rec := httptest.NewRecorder()
	srv.routes().ServeHTTP(rec, req)
	return rec
}

func newInvitationServer() (*Server, *fakeInviter) {
	srv, fr := newDeviceTestServer(&fakeStore{}, true)
	fr.add(ownerTok, deviceToken{ID: 9, UserID: defaultUserID, Status: "active"})
	fr.add(invitedTok, deviceToken{ID: 10, UserID: otherUser, Status: "active", Invited: true})
	inviter := &fakeInviter{}
	srv.inviter = inviter
	return srv, inviter
}

func offersInvitations(t *testing.T, srv *Server, token string) bool {
	t.Helper()
	var caps capabilities
	if err := json.Unmarshal(send(t, srv, "GET", "/v1/capabilities", token, "").Body.Bytes(), &caps); err != nil {
		t.Fatal(err)
	}
	return slices.Contains(caps.Features, featureInvitations)
}

// What the app is told in the capabilities and what the routes allow agree, and
// only the owner is allowed anything.
func TestOnlyTheOwnerManagesInvitations(t *testing.T) {
	srv, inviter := newInvitationServer()
	for name, c := range map[string]struct {
		token   string
		allowed bool
	}{
		"shared token": {"secret", true}, "owner's device": {ownerTok, true},
		"household member's device": {activeTok, false}, "invited person": {invitedTok, false},
	} {
		if got := offersInvitations(t, srv, c.token); got != c.allowed {
			t.Errorf("%s: advertised = %v, want %v", name, got, c.allowed)
		}
		for _, r := range [][2]string{
			{"GET", "/v1/invitations"}, {"POST", "/v1/invitations"},
			{"POST", "/v1/invitations/" + otherUser + "/link"}, {"DELETE", "/v1/invitations/" + otherUser},
		} {
			code := send(t, srv, r[0], r[1], c.token, "").Code
			if (code < 300) != c.allowed || (!c.allowed && code != http.StatusForbidden) {
				t.Errorf("%s: %s %s = %d, allowed %v", name, r[0], r[1], code, c.allowed)
			}
		}
	}
	if len(inviter.names) != 2 {
		t.Fatalf("%d invitations made, want the two allowed", len(inviter.names))
	}
	if slices.Contains(capabilityFeatures, featureInvitations) {
		t.Fatal("the shared feature list was changed")
	}
}

func TestInvitationsCanBeTurnedOff(t *testing.T) {
	srv, _ := newInvitationServer()
	srv.inviter = nil
	if offersInvitations(t, srv, "secret") {
		t.Fatal("advertised while off")
	}
	if code := send(t, srv, "POST", "/v1/invitations", "secret", "").Code; code != http.StatusNotFound {
		t.Fatalf("status = %d, want 404", code)
	}
}

func TestInvitationRequests(t *testing.T) {
	srv, inviter := newInvitationServer()
	rec := send(t, srv, "POST", "/v1/invitations", "secret", `{"name":"  Alex \n Doe "}`)
	if rec.Code != http.StatusCreated || rec.Header().Get("Cache-Control") != "no-store" ||
		!strings.Contains(rec.Body.String(), invitedTok) || inviter.names[0] != "Alex Doe" {
		t.Fatalf("invite: %d %s, names %q", rec.Code, rec.Body, inviter.names)
	}
	for _, c := range []struct {
		method, path, body string
		want               int
	}{
		{"POST", "/v1/invitations", `{"name":"` + strings.Repeat("a", 101) + `"}`, 400},
		{"POST", "/v1/invitations", `not json`, 400},
		{"DELETE", "/v1/invitations/nope", "", 400},
		{"DELETE", "/v1/invitations/" + deviceUser, "", 404},
		{"POST", "/v1/invitations/" + deviceUser + "/link", "", 404},
	} {
		if rec := send(t, srv, c.method, c.path, "secret", c.body); rec.Code != c.want {
			t.Errorf("%s %s = %d %s, want %d", c.method, c.path, rec.Code, rec.Body, c.want)
		}
	}
	if body := send(t, srv, "GET", "/v1/invitations", "secret", "").Body.String(); strings.TrimSpace(body) != `{"invitations":[]}` {
		t.Fatalf("empty list = %s", body)
	}
}

func TestInvitedPersonCannotReadRoutes(t *testing.T) {
	srv, _ := newInvitationServer()
	for _, path := range []string{"/v1/routes", "/v1/routes/" + otherUser, "/v1/routes/" + otherUser + "/metrics"} {
		if code := send(t, srv, "GET", path, invitedTok, "").Code; code != http.StatusForbidden {
			t.Errorf("%s = %d, want 403", path, code)
		}
	}
	if code := send(t, srv, "GET", "/v1/stats", invitedTok, "").Code; code != http.StatusOK {
		t.Errorf("stats = %d, want 200", code)
	}
}

func TestIntegration_Invitations(t *testing.T) {
	url := integrationDatabaseURL(t)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	pool, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	store := NewStore(pool)
	srv := newServer(store, store, "itest-shared", true, false, slog.New(slog.NewJSONHandler(io.Discard, nil)))
	srv.inviter = store

	type credential struct{ UserID, Token string }
	issue := func(path, body string) credential {
		t.Helper()
		rec := send(t, srv, "POST", path, "itest-shared", body)
		var c credential
		if err := json.Unmarshal(rec.Body.Bytes(), &c); err != nil || rec.Code >= 300 {
			t.Fatalf("%s: %d %s", path, rec.Code, rec.Body)
		}
		return c
	}
	upload := func(token, device string) int {
		t.Helper()
		var id string
		if err := pool.QueryRow(ctx, `SELECT gen_random_uuid()::text`).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return send(t, srv, "POST", "/v1/batches", token, `{"batchID":"`+id+`","deviceID":"`+device+
			`","type":"HKQuantityTypeIdentifierHeartRate","reason":"manual","exportedAt":1718000000000,"sampleCount":0,"deletionCount":0}`+"\n").Code
	}
	find := func(user string) *invitation {
		t.Helper()
		list, err := store.Invitations(ctx)
		if err != nil {
			t.Fatal(err)
		}
		for i := range list {
			if list[i].UserID == user {
				return &list[i]
			}
		}
		return nil
	}

	alex, sam := issue("/v1/invitations", `{"name":"Alex"}`), issue("/v1/invitations", "")
	if alex.UserID == sam.UserID || alex.Token == sam.Token {
		t.Fatal("two invitations share an ID or a token")
	}
	var name *string
	if err := pool.QueryRow(ctx, `SELECT name FROM users WHERE id = $1`, alex.UserID).Scan(&name); err != nil || name == nil || *name != "Alex" {
		t.Fatalf("user name = %v, %v", name, err)
	}

	// A connection test is not joining. The first upload is.
	if code := send(t, srv, "GET", "/v1/capabilities", alex.Token, "").Code; code != 200 {
		t.Fatalf("connection test = %d", code)
	}
	if i := find(alex.UserID); i == nil || i.JoinedAt != nil || i.LastDataAt != nil || i.StoppedAt != nil {
		t.Fatalf("before joining: %+v", i)
	}

	// Two phones at once: one gets it, and the other is refused for good.
	codes := atOnce(func(device string) int { return upload(alex.Token, device) }, "phone-a", "phone-b")
	if codes[0]+codes[1] != 200+403 {
		t.Fatalf("two phones at once = %v, want one 200 and one 403", codes)
	}
	first, second := "phone-a", "phone-b"
	if codes[1] == 200 {
		first, second = second, first
	}
	if a, b := upload(alex.Token, first), upload(alex.Token, second); a != 200 || b != 403 {
		t.Fatalf("again = %d and %d", a, b)
	}
	if i := find(alex.UserID); i == nil || i.JoinedAt == nil || i.LastDataAt == nil {
		t.Fatalf("after joining: %+v", i)
	}

	// The app's connection test names the phone, so the second one is told
	// before anything is set up.
	for device, want := range map[string]int{first: 200, second: 403, "": 200} {
		req := httptest.NewRequest("GET", "/v1/capabilities", nil)
		req.Header.Set("Authorization", "Bearer "+alex.Token)
		req.Header.Set("X-Device-ID", device)
		req.RemoteAddr = devicePeer
		rec := httptest.NewRecorder()
		srv.routes().ServeHTTP(rec, req)
		if rec.Code != want {
			t.Errorf("connection test from %q = %d, want %d", device, rec.Code, want)
		}
	}

	// A new link: the other phone may now join as the same person.
	renewed := issue("/v1/invitations/"+alex.UserID+"/link", "")
	if renewed.UserID != alex.UserID {
		t.Fatal("a new link made a new person")
	}
	if a, b := upload(alex.Token, first), upload(renewed.Token, second); a != 401 || b != 200 {
		t.Fatalf("old link = %d, new link = %d", a, b)
	}

	// Stopping ends it for Alex alone. Alex stays listed, with the date.
	if code := send(t, srv, "DELETE", "/v1/invitations/"+alex.UserID, "itest-shared", "").Code; code != 204 {
		t.Fatalf("stop = %d", code)
	}
	if a, b := upload(renewed.Token, second), upload(sam.Token, "phone-c"); a != 401 || b != 200 {
		t.Fatalf("after stopping Alex: Alex %d, Sam %d", a, b)
	}
	if i := find(alex.UserID); i == nil || i.StoppedAt == nil || i.LastDataAt == nil || i.Name != "Alex" {
		t.Fatalf("after stopping: %+v", i)
	}

	// Someone who never joined leaves nothing behind in the list.
	unused := issue("/v1/invitations", "")
	if err := store.StopInvitation(ctx, unused.UserID); err != nil {
		t.Fatal(err)
	}
	if find(unused.UserID) != nil {
		t.Fatal("an unused, stopped invitation is still listed")
	}
	// The owner is no invitation.
	if err := store.StopInvitation(ctx, defaultUserID); !errors.Is(err, errTokenNotFound) {
		t.Fatalf("stopping the owner = %v", err)
	}
}

// atOnce calls f for both at the same time.
func atOnce(f func(string) int, a, b string) [2]int {
	first := make(chan int)
	go func() { first <- f(a) }()
	second := f(b)
	return [2]int{<-first, second}
}
