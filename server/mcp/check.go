package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"time"
)

// The `check` subcommand: is everything behind this server in order? It
// walks the chain an assistant's question takes — settings, the product API,
// its token, the person, their data — and says in plain words which link is
// broken and what to do. scripts/connect-ai.sh runs it before it prints any
// client's configuration, because a client shows a broken server only as
// "failed". Exit 0 when a question would be answered, 1 otherwise. It prints
// no secret and no health data beyond how many types there are and how
// recent the newest is.

const checkTimeout = 20 * time.Second

func runCheck(getenv func(string) string, stdout io.Writer) int {
	ctx, cancel := context.WithTimeout(context.Background(), checkTimeout)
	defer cancel()
	ok := func(format string, a ...any) { fmt.Fprintf(stdout, "ok    "+format+"\n", a...) }
	fail := func(problem, fix string) int {
		fmt.Fprintf(stdout, "FAIL  %s\n      %s\n", problem, fix)
		return 1
	}

	cfg, err := loadConfig(getenv)
	if err != nil {
		return fail(err.Error(), "Correct it in server/.env, then run `docker compose up -d` there.")
	}
	base, err := NewAPIClient(cfg.apiURL, cfg.apiToken, nil)
	if err != nil {
		return fail(err.Error(), "PULS_API_URL is the product API's address, e.g. http://127.0.0.1:8081.")
	}
	api := base.ForUser(cfg.userID)
	if err := api.Healthz(ctx); err != nil {
		return fail(fmt.Sprintf("the product API at %s is not answering: %v", api.BaseURL(), err),
			"Is it running? See `docker compose ps` and `docker compose logs api` in server/.")
	}
	ok("the product API answers at %s", api.BaseURL())

	users, err := api.Users(ctx)
	if err != nil {
		var apiErr *APIError
		if errors.As(err, &apiErr) {
			switch apiErr.Status {
			case http.StatusUnauthorized:
				return fail("the product API refused the token",
					"PULS_API_TOKEN must be the same here as in the product API's server/.env.")
			case http.StatusForbidden:
				return fail("the product API will not answer for the person this server is pinned to",
					"Set PULS_MULTI_USER=true in server/.env, or clear PULS_USER_ID (PULS_MCP_USER_ID).")
			}
		}
		return fail("the product API could not say who has data: "+err.Error(), "See `docker compose logs api` in server/.")
	}
	ok("the token is accepted")

	svc := newService(api, cfg.loc)
	loc, err := svc.selectedZone(ctx, api)
	if err != nil {
		return fail(err.Error(), "Check PULS_TIME_ZONE in server/.env: a name such as America/New_York.")
	}
	ok("%d %s on this server; days are cut in %s", len(users.Users), plural(len(users.Users), "person", "people"), loc)

	types, err := api.CatalogTypes(ctx)
	if err != nil {
		return fail("the list of data types could not be read: "+err.Error(), "See `docker compose logs api` in server/.")
	}
	var latest int64
	for _, t := range types {
		if t.Latest != nil && *t.Latest > latest {
			latest = *t.Latest
		}
	}
	if latest == 0 {
		// Not a failure: the connection works, and may well be made before
		// the phone's first sync.
		fmt.Fprintln(stdout, "note  this person has no data yet: connect the iPhone app to this server and let it sync")
	} else {
		ok("%d data types, the newest reading at %s", len(types), formatInstant(latest, loc))
	}
	if cfg.oauth != nil {
		ok("signing in is on for %s", cfg.oauth.resource)
	}
	fmt.Fprintln(stdout, "Ready to connect an assistant.")
	return 0
}

func plural(n int, one, many string) string {
	if n == 1 {
		return one
	}
	return many
}
