package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// Invitations: the owner of this server asks someone to send data to it, from
// the app. Each invitation is a new user with a device token of their own (see
// db/migrations/041). The app puts the token in a setup link
// (docs/setup-links.md); this server never sees or stores the link.
//
// The routes manage other people's access, so they answer only the owner
// (mayInvite), never someone who was invited.

// featureInvitations is advertised only to a caller who may use it, so the app
// can offer the button on that alone.
const featureInvitations = "invitations"

// maxInvitationBody is far more than a name needs.
const maxInvitationBody = 4 << 10

// errTokenOnOtherDevice is InsertBatch's answer when an invitation is used from
// a second phone.
var errTokenOnOtherDevice = errors.New("this invitation is already in use on another device")

// invitation is one invited person. Dates are epoch milliseconds on the wire.
type invitation struct {
	// UserID is the person: it stays the same when they get a new link.
	UserID    string
	Name      string
	CreatedAt time.Time
	// JoinedAt is when the first data arrived, over any of their links.
	JoinedAt   *time.Time
	LastDataAt *time.Time
	// StoppedAt is set while no link of theirs works.
	StoppedAt *time.Time
}

func (i invitation) MarshalJSON() ([]byte, error) {
	ms := func(t *time.Time) *int64 {
		if t == nil {
			return nil
		}
		v := t.UnixMilli()
		return &v
	}
	return json.Marshal(struct {
		UserID     string `json:"userID"`
		Name       string `json:"name"`
		CreatedAt  int64  `json:"createdAt"`
		JoinedAt   *int64 `json:"joinedAt"`
		LastDataAt *int64 `json:"lastDataAt"`
		StoppedAt  *int64 `json:"stoppedAt"`
	}{i.UserID, i.Name, i.CreatedAt.UnixMilli(), ms(i.JoinedAt), ms(i.LastDataAt), ms(i.StoppedAt)})
}

// inviter is the Store side; nil when invitations are off
// (PULS_INVITATIONS=false).
type inviter interface {
	Invite(ctx context.Context, name string) (token, userID string, err error)
	RenewInvitation(ctx context.Context, userID string) (token string, err error)
	StopInvitation(ctx context.Context, userID string) error
	Invitations(ctx context.Context) ([]invitation, error)
}

// mayInvite says whether a caller manages this server's invitations: whoever
// holds the shared token, which can write as anyone already, or a device token
// of the default user, the person the server was set up for. Never a token that
// came with an invitation, a household member's, or a collection's.
func (s *Server) mayInvite(p principal) bool {
	if s.inviter == nil || p.invited {
		return false
	}
	return p.shared || (p.tokenID != 0 && strings.EqualFold(p.userID, defaultUserID))
}

// ownerOnly wraps the invitation routes.
func (s *Server) ownerOnly(next http.HandlerFunc) http.HandlerFunc {
	return s.auth(func(w http.ResponseWriter, r *http.Request) {
		if s.inviter == nil {
			writeJSON(w, http.StatusNotFound, map[string]string{"error": "invitations are turned off on this server"})
			return
		}
		if p, ok := principalFrom(r.Context()); !ok || !s.mayInvite(p) {
			writeJSON(w, http.StatusForbidden, map[string]string{"error": "this token cannot manage invitations"})
			return
		}
		next(w, r)
	})
}

// notInvited wraps the routes an invited person's token may not use. A link can
// be forwarded before its owner opens it, and a route shows where someone lives.
func (s *Server) notInvited(next http.HandlerFunc) http.HandlerFunc {
	return s.auth(func(w http.ResponseWriter, r *http.Request) {
		if p, ok := principalFrom(r.Context()); ok && p.invited {
			writeJSON(w, http.StatusForbidden, map[string]string{"error": "an invitation cannot read routes"})
			return
		}
		next(w, r)
	})
}

func (s *Server) handleInvitations(w http.ResponseWriter, r *http.Request) {
	list, err := s.inviter.Invitations(r.Context())
	if err != nil {
		s.invitationFailed(w, "list", err)
		return
	}
	if list == nil {
		list = []invitation{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"invitations": list})
}

func (s *Server) handleInvite(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Name string `json:"name"`
	}
	err := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxInvitationBody)).Decode(&body)
	if err != nil && !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "malformed invitation"})
		return
	}
	name := strings.Join(strings.Fields(body.Name), " ")
	if err := validateDeviceName(name); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": err.Error()})
		return
	}
	token, userID, err := s.inviter.Invite(r.Context(), name)
	if err != nil {
		s.invitationFailed(w, "create", err)
		return
	}
	s.log.Info("invitation created", "user_id", userID, "token_prefix", tokenPrefix(token))
	writeCredential(w, http.StatusCreated, userID, token)
}

func (s *Server) handleRenewInvitation(w http.ResponseWriter, r *http.Request) {
	userID, ok := invitedUser(w, r)
	if !ok {
		return
	}
	token, err := s.inviter.RenewInvitation(r.Context(), userID)
	if err != nil {
		s.invitationFailed(w, "renew", err)
		return
	}
	s.log.Info("invitation renewed", "user_id", userID, "token_prefix", tokenPrefix(token))
	writeCredential(w, http.StatusOK, userID, token)
}

func (s *Server) handleStopInvitation(w http.ResponseWriter, r *http.Request) {
	userID, ok := invitedUser(w, r)
	if !ok {
		return
	}
	if err := s.inviter.StopInvitation(r.Context(), userID); err != nil {
		s.invitationFailed(w, "stop", err)
		return
	}
	s.log.Info("invitation stopped", "user_id", userID)
	w.WriteHeader(http.StatusNoContent)
}

// writeCredential answers with a token, the only time it exists in plaintext.
func writeCredential(w http.ResponseWriter, status int, userID, token string) {
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, status, map[string]string{"userID": userID, "token": token})
}

func invitedUser(w http.ResponseWriter, r *http.Request) (string, bool) {
	userID := strings.ToLower(r.PathValue("user"))
	if !isUUID(userID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "user is not a UUID"})
		return "", false
	}
	return userID, true
}

func (s *Server) invitationFailed(w http.ResponseWriter, action string, err error) {
	if errors.Is(err, errTokenNotFound) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "no such invitation"})
		return
	}
	s.log.Error("invitation failed", "action", action, "err", err.Error())
	writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "invitation failed"})
}

// ---- Store ----

// insertInvitation mints an invited token for a user that exists already.
func insertInvitation(ctx context.Context, tx pgx.Tx, userID, name string) (string, error) {
	token, err := newDeviceToken()
	if err != nil {
		return "", err
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO device_tokens (token_hash, token_prefix, user_id, name, invited)
		VALUES ($1, $2, $3, $4, true)`,
		hashToken(token), tokenPrefix(token), userID, name); err != nil {
		return "", fmt.Errorf("insert invitation: %w", err)
	}
	return token, nil
}

// Invite makes a user and their token. The name becomes the user's, so that
// dashboards and the viewer say who the data is from: a setup link sends no
// profile that would.
func (st *Store) Invite(ctx context.Context, name string) (token, userID string, err error) {
	err = pgx.BeginFunc(ctx, st.pool, func(tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `
			INSERT INTO users (id, name) VALUES (gen_random_uuid(), nullif($1, ''))
			RETURNING id::text`, name).Scan(&userID); err != nil {
			return fmt.Errorf("insert invited user: %w", err)
		}
		token, err = insertInvitation(ctx, tx, userID, name)
		return err
	})
	return token, userID, err
}

// lockInvitation holds the person's users row, so that of two renewals at once
// the second revokes the first's token, and returns the name on their latest
// invitation. errTokenNotFound for a user nobody invited.
func lockInvitation(ctx context.Context, tx pgx.Tx, userID string) (name string, err error) {
	if _, err := tx.Exec(ctx, `SELECT 1 FROM users WHERE id = $1 FOR NO KEY UPDATE`, userID); err != nil {
		return "", fmt.Errorf("lock invited user: %w", err)
	}
	err = tx.QueryRow(ctx, `
		SELECT name FROM device_tokens WHERE user_id = $1 AND invited ORDER BY id DESC LIMIT 1`,
		userID).Scan(&name)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", errTokenNotFound
	}
	if err != nil {
		return "", fmt.Errorf("read invitation: %w", err)
	}
	return name, nil
}

func revokeInvitations(ctx context.Context, tx pgx.Tx, userID string) error {
	if _, err := tx.Exec(ctx, `
		UPDATE device_tokens SET status = 'revoked', revoked_at = now()
		WHERE user_id = $1 AND invited AND status = 'active'`, userID); err != nil {
		return fmt.Errorf("revoke invitation: %w", err)
	}
	return nil
}

// RenewInvitation replaces the person's token, for a new phone or a link that
// went astray. The old one stops working and their data stays theirs.
func (st *Store) RenewInvitation(ctx context.Context, userID string) (token string, err error) {
	err = pgx.BeginFunc(ctx, st.pool, func(tx pgx.Tx) error {
		name, err := lockInvitation(ctx, tx, userID)
		if err != nil {
			return err
		}
		if err := revokeInvitations(ctx, tx, userID); err != nil {
			return err
		}
		token, err = insertInvitation(ctx, tx, userID, name)
		return err
	})
	return token, err
}

// StopInvitation refuses the person's phone from its next request on. What it
// sent stays. Stopping twice is not an error.
func (st *Store) StopInvitation(ctx context.Context, userID string) error {
	return pgx.BeginFunc(ctx, st.pool, func(tx pgx.Tx) error {
		if _, err := lockInvitation(ctx, tx, userID); err != nil {
			return err
		}
		return revokeInvitations(ctx, tx, userID)
	})
}

// Invitations lists everyone invited, oldest first, without those who were
// stopped before they ever sent anything: there is nothing left of them.
func (st *Store) Invitations(ctx context.Context) ([]invitation, error) {
	rows, err := st.pool.Query(ctx, `
		SELECT t.user_id::text,
		       (array_agg(t.name ORDER BY t.id DESC))[1],
		       min(t.created_at), min(t.bound_at), max(b.received_at),
		       CASE WHEN bool_or(t.status = 'active') THEN NULL ELSE max(t.revoked_at) END
		FROM device_tokens t
		LEFT JOIN LATERAL (
			SELECT received_at FROM batches
			WHERE device_token_id = t.id ORDER BY received_at DESC LIMIT 1
		) b ON true
		WHERE t.invited
		GROUP BY t.user_id
		HAVING bool_or(t.status = 'active') OR min(t.bound_at) IS NOT NULL
		ORDER BY min(t.id)`)
	if err != nil {
		return nil, fmt.Errorf("list invitations: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (invitation, error) {
		var i invitation
		err := row.Scan(&i.UserID, &i.Name, &i.CreatedAt, &i.JoinedAt, &i.LastDataAt, &i.StoppedAt)
		return i, err
	})
}

// bindInvitation gives an invitation to the first device that uploads with it,
// and refuses any other. The UPDATE comes first and matches one row once, so
// two phones that arrive together are settled by its row lock; afterwards it
// matches none and locks nothing.
func bindInvitation(ctx context.Context, tx pgx.Tx, tokenID int64, deviceID string) error {
	if _, err := tx.Exec(ctx, `
		UPDATE device_tokens SET bound_device_id = $2, bound_at = now()
		WHERE id = $1 AND invited AND bound_device_id IS NULL`, tokenID, deviceID); err != nil {
		return fmt.Errorf("bind invitation: %w", err)
	}
	var bound *string
	if err := tx.QueryRow(ctx, `SELECT bound_device_id FROM device_tokens WHERE id = $1`, tokenID).Scan(&bound); err != nil {
		return fmt.Errorf("read invitation: %w", err)
	}
	if bound != nil && *bound != deviceID {
		return errTokenOnOtherDevice
	}
	return nil
}
