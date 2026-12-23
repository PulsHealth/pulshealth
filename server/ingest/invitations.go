package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5"
)

// Invitations: the owner of this server asks someone to send data to it, from
// the app. Each invitation is a new user with a device token of their own (see
// db/migrations/041). The app puts the token in a setup link
// (docs/setup-links.md); this server never sees or stores the link.
//
// The route gives other people access, so it answers only the owner (mayInvite),
// never someone who was invited. The server CLI lists and revokes these tokens
// like any other (devices.go).

// featureInvitations is advertised only to a caller who may use it, so the app
// can offer the button on that alone.
const featureInvitations = "invitations"

// errTokenOnOtherDevice is InsertBatch's answer when an invitation is used from
// a second phone.
var errTokenOnOtherDevice = errors.New("this invitation is already in use on another device")

// inviter is the Store side; nil when invitations are off
// (PULS_INVITATIONS=false).
type inviter interface {
	Invite(ctx context.Context) (token, userID string, err error)
}

// mayInvite says whether a caller may make invitations: whoever
// holds the shared token, which can write as anyone already, or a device token
// of the default user, the person the server was set up for. Never a token that
// came with an invitation, a household member's, or a collection's.
func (s *Server) mayInvite(p principal) bool {
	if s.inviter == nil || p.invited {
		return false
	}
	return p.shared || (p.tokenID != 0 && strings.EqualFold(p.userID, defaultUserID))
}

// ownerOnly wraps the invitation route.
func (s *Server) ownerOnly(next http.HandlerFunc) http.HandlerFunc {
	return s.auth(func(w http.ResponseWriter, r *http.Request) {
		if s.inviter == nil {
			writeJSON(w, http.StatusNotFound, map[string]string{"error": "invitations are turned off on this server"})
			return
		}
		if p, ok := principalFrom(r.Context()); !ok || !s.mayInvite(p) {
			writeJSON(w, http.StatusForbidden, map[string]string{"error": "this token cannot make invitations"})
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

func (s *Server) handleInvite(w http.ResponseWriter, r *http.Request) {
	token, userID, err := s.inviter.Invite(r.Context())
	if err != nil {
		s.log.Error("invitation failed", "err", err.Error())
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "invitation failed"})
		return
	}
	s.log.Info("invitation created", "user_id", userID, "token_prefix", tokenPrefix(token))
	// The only time the token exists in plaintext here.
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusCreated, map[string]string{"userID": userID, "token": token})
}

// ---- Store ----

// Invite makes a user and a token bound to them.
func (st *Store) Invite(ctx context.Context) (token, userID string, err error) {
	token, err = newDeviceToken()
	if err != nil {
		return "", "", err
	}
	err = st.pool.QueryRow(ctx, `
		WITH person AS (
			INSERT INTO users (id) VALUES (gen_random_uuid()) RETURNING id
		)
		INSERT INTO device_tokens (token_hash, token_prefix, user_id, name, invited)
		SELECT $1, $2, id, 'Request', true FROM person
		RETURNING user_id::text`, hashToken(token), tokenPrefix(token)).Scan(&userID)
	if err != nil {
		return "", "", fmt.Errorf("insert invitation: %w", err)
	}
	return token, userID, nil
}

// bindInvitation gives an invitation to the first device that uploads with it,
// and refuses any other. The UPDATE comes first and matches one row once, so
// two phones that arrive together are settled by its row lock; afterwards it
// matches none and locks nothing.
func bindInvitation(ctx context.Context, tx pgx.Tx, tokenID int64, deviceID string) error {
	if _, err := tx.Exec(ctx, `
		UPDATE device_tokens SET bound_device_id = $2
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
