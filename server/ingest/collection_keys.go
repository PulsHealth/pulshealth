package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"fmt"
	"regexp"
	"strings"
)

// Collection keys: how a server recognises everyone who joined a business's
// collection on PulsHealth (docs/business.md) without keeping a list of
// people. Each phone sends its own bearer token beside its X-User-ID:
//
//	pcm_ + base64url(HMAC-SHA256(key, lowercase X-User-ID))
//
// so a token works for exactly one user, and the key itself never leaves this
// server and the business's page. web/lib/business/tokens.ts makes the same
// value; both are pinned to the vector in docs/business.md.

const personTokenPrefix = "pcm_"

var collectionKeyPattern = regexp.MustCompile(`^pck_[A-Za-z0-9_-]{43}$`)

// parseCollectionKeys reads PULS_COLLECTION_KEYS: keys separated by commas,
// more than one for several collections or while one is being replaced. A key
// that was cut short would refuse every phone, so it stops the start instead.
func parseCollectionKeys(raw string) ([]string, error) {
	var keys []string
	for i, part := range strings.Split(raw, ",") {
		key := strings.TrimSpace(part)
		if key == "" {
			continue
		}
		if !collectionKeyPattern.MatchString(key) {
			return nil, fmt.Errorf("PULS_COLLECTION_KEYS: entry %d is not a collection key; copy it again from the collection's page", i+1)
		}
		keys = append(keys, key)
	}
	return keys, nil
}

func personToken(key, userID string) string {
	mac := hmac.New(sha256.New, []byte(key))
	mac.Write([]byte(strings.ToLower(userID)))
	return personTokenPrefix + base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

// collectionTokenValid says whether token belongs to userID under any key.
func collectionTokenValid(keys []string, token, userID string) bool {
	if !isUUID(userID) {
		return false
	}
	valid := 0
	for _, key := range keys {
		valid |= subtle.ConstantTimeCompare([]byte(token), []byte(personToken(key, userID)))
	}
	return valid == 1
}
