package main

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// Records as Health Connect sends them, stored as the scoped role: edits,
// repeats, deletions both ways, and an account deletion at the end.
func TestIntegration_Records(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	pool, err := pgxpool.New(ctx, integrationDatabaseURL(t))
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	admin := adminPool(t, ctx)
	st := &Store{pool: pool}
	newUUID := func() (id string) {
		t.Helper()
		if err := pool.QueryRow(ctx, `SELECT gen_random_uuid()::text`).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	user := newUUID()

	sendAs := func(uploadID, extra string, lines ...string) recordResult {
		t.Helper()
		u, err := parseRecords(strings.NewReader(recBody(uploadID, extra, lines...)))
		if err != nil {
			t.Fatal(err)
		}
		u.UserID = user
		raw, err := st.StoreRecords(ctx, u, 1)
		if err != nil {
			t.Fatal(err)
		}
		var res recordResult
		if err := json.Unmarshal(raw, &res); err != nil {
			t.Fatal(err)
		}
		return res
	}
	send := func(lines ...string) recordResult { t.Helper(); return sendAs(newUUID(), "", lines...) }
	expect := func(what string, got recordResult, want string) {
		t.Helper()
		if g := fmt.Sprintf("added %d revised %d unchanged %d stale %d deleted %d unknown %d routes %d totals %d readings %d rejected %d",
			got.Added, got.Revised, got.Unchanged, got.Stale, got.Deleted, got.UnknownDeletions, got.Routes, got.Totals, got.Readings, len(got.Rejected)); g != want {
			t.Fatalf("%s:\n got %s (%v)\nwant %s", what, g, got.Rejected, want)
		}
	}
	value := func(what, want, sql string, args ...any) {
		t.Helper()
		var got string
		if err := admin.QueryRow(ctx, sql, args...).Scan(&got); err != nil {
			t.Fatalf("%s: %v", what, err)
		}
		if got != want {
			t.Fatalf("%s: got %s, want %s", what, got, want)
		}
	}
	const readings = `SELECT coalesce(string_agg(m.key || '=' || r.value, ' ' ORDER BY m.key, r.start_ts, r.seq), '')
		FROM readings r JOIN metrics m USING (metric_id) JOIN records c USING (record_id) WHERE r.user_id = $1 AND c.external_id = $2`

	old := time.Now().Add(-90 * 24 * time.Hour).Truncate(time.Hour).UnixMilli()
	night := fmt.Sprintf(`{"record":{"id":"night","type":"SleepSessionRecord","start":%d,"end":%d,"startOffset":3600,"modified":%d,"app":"com.example.watch","readings":[["stage",%d,%d,"deep"],["stage",%d,%d,"rem"]],"detail":{"title":"Night"}}}`,
		old, old+7_200_000, old, old, old+3_600_000, old+3_600_000, old+7_200_000)

	first := newUUID()
	res := sendAs(first, "", recSteps("walk", old, old, "1200"), night)
	expect("first", res, "added 2 revised 0 unchanged 0 stale 0 deleted 0 unknown 0 routes 0 totals 0 readings 3 rejected 0")
	res = sendAs(first, "", recSteps("walk", old, old, "1200"), night)
	expect("same upload again repeats its answer", res, "added 2 revised 0 unchanged 0 stale 0 deleted 0 unknown 0 routes 0 totals 0 readings 3 rejected 0")
	expect("same content in a new upload", send(recSteps("walk", old, old, "1200"), night),
		"added 0 revised 0 unchanged 2 stale 0 deleted 0 unknown 0 routes 0 totals 0 readings 0 rejected 0")
	value("steps", "steps=1200", readings, user, "walk")

	// Three-month-old readings are compressed; an edit must still replace them.
	if _, err := admin.Exec(ctx, `SELECT compress_chunk(c, if_not_compressed => true) FROM show_chunks('readings', older_than => INTERVAL '30 days') c`); err != nil {
		t.Fatal(err)
	}
	expect("edit", send(recSteps("walk", old, old+5, "1300")),
		"added 0 revised 1 unchanged 0 stale 0 deleted 0 unknown 0 routes 0 totals 0 readings 1 rejected 0")
	value("edited steps", "steps=1300", readings, user, "walk")
	value("version before the edit", "1200", `SELECT v.content -> 'readings' -> 0 ->> 3 FROM record_versions v JOIN records USING (record_id) WHERE user_id = $1 AND external_id = 'walk'`, user)
	expect("a late old page", send(recSteps("walk", old, old, "1200")),
		"added 0 revised 0 unchanged 0 stale 1 deleted 0 unknown 0 routes 0 totals 0 readings 0 rejected 0")

	// A record still being written keeps no versions.
	now := time.Now().Add(-2 * time.Hour).UnixMilli()
	send(recSteps("today", now, now, "10"))
	send(recSteps("today", now, now+1, "20"))
	value("today", "steps=20", readings, user, "today")
	value("versions of today", "0", `SELECT count(*)::text FROM record_versions JOIN records USING (record_id) WHERE user_id = $1 AND external_id = 'today'`, user)

	// A path, totals, an unknown field and one bad record beside good ones.
	odd := fmt.Sprintf(`{"record":{"id":"odd","type":"FutureRecord","start":%d,"end":%d,"readings":[["glow",%d,%d,3]]}}`, now, now, now, now)
	badStage := strings.Replace(strings.Replace(night, `"night"`, `"bad"`, 1), `"rem"`, `"flying"`, 1)
	expect("mixed", send(odd, badStage,
		fmt.Sprintf(`{"route":{"id":"walk","points":[[%d,37.1,-122.1,null,5,null],[%d,37.2,-122.2,10,5,2]]}}`, old, old+1000),
		`{"route":{"id":"nowhere","points":[]}}`,
		`{"total":{"type":"StepsRecord","field":"count","date":"2026-12-24","value":8421}}`),
		"added 1 revised 0 unchanged 0 stale 0 deleted 0 unknown 0 routes 1 totals 1 readings 0 rejected 2")
	value("unknown field kept", "3", `SELECT unmapped -> 0 ->> 3 FROM records WHERE user_id = $1 AND external_id = 'odd'`, user)
	send(`{"total":{"type":"StepsRecord","field":"count","date":"2026-12-24","value":9000}}`)
	value("total", "2026-12-24 9000", `SELECT day || ' ' || value FROM platform_totals WHERE user_id = $1`, user)

	// Gone at the source: out of the readings, last content kept.
	del := func(id string) string { return fmt.Sprintf(`{"deleted":{"id":%q}}`, id) }
	expect("delete", send(del("walk"), del("never")),
		"added 0 revised 0 unchanged 0 stale 0 deleted 1 unknown 1 routes 0 totals 0 readings 0 rejected 0")
	value("no steps", "", readings, user, "walk")
	value("last content", "1300", `SELECT v.content -> 'readings' -> 0 ->> 3 FROM record_versions v JOIN records USING (record_id) WHERE user_id = $1 AND external_id = 'walk' ORDER BY v.revision DESC LIMIT 1`, user)
	expect("old page after a deletion", send(recSteps("walk", old, old+5, "1300")),
		"added 0 revised 0 unchanged 0 stale 1 deleted 0 unknown 0 routes 0 totals 0 readings 0 rejected 0")
	expect("written again", send(recSteps("walk", old, old+9, "1400")),
		"added 0 revised 1 unchanged 0 stale 0 deleted 0 unknown 0 routes 0 totals 0 readings 1 rejected 0")
	value("back", "steps=1400", readings, user, "walk")

	// Erased: nothing that it said is left, and it can't come back by accident.
	sendAs(newUUID(), `,"deletions":"erase"`, del("walk"))
	value("erased", "0 0 0", `SELECT
		(SELECT count(*) FROM record_versions v WHERE v.record_id = r.record_id) || ' ' ||
		(SELECT count(*) FROM record_routes v WHERE v.record_id = r.record_id) || ' ' ||
		num_nonnulls(start_ts, end_ts, method, detail, unmapped, client_id) FROM records r WHERE user_id = $1 AND external_id = 'walk'`, user)
	expect("old page after erasing", send(recSteps("walk", old, old+9, "1400")),
		"added 0 revised 0 unchanged 0 stale 1 deleted 0 unknown 0 routes 0 totals 0 readings 0 rejected 0")

	// Nothing of it entered the Apple tables or their upload log.
	value("apple tables", "0", `SELECT ((SELECT count(*) FROM quantity_samples WHERE user_id = $1) + (SELECT count(*) FROM category_samples WHERE user_id = $1)
		+ (SELECT count(*) FROM workouts WHERE user_id = $1) + (SELECT count(*) FROM batches WHERE user_id = $1))::text`, user)

	if _, err := admin.Exec(ctx, `SELECT auth.purge_user_data($1::uuid)`, user); err != nil {
		t.Fatal(err)
	}
	value("purged", "0", `SELECT ((SELECT count(*) FROM records WHERE user_id = $1) + (SELECT count(*) FROM readings WHERE user_id = $1)
		+ (SELECT count(*) FROM data_stores WHERE user_id = $1) + (SELECT count(*) FROM users WHERE id = $1))::text`, user)
}

// Two phones sending at once must neither fail nor store a record twice.
func TestIntegration_RecordsConcurrently(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	pool, err := pgxpool.New(ctx, integrationDatabaseURL(t))
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	st := &Store{pool: pool}
	var user string
	if err := pool.QueryRow(ctx, `SELECT gen_random_uuid()::text`).Scan(&user); err != nil {
		t.Fatal(err)
	}
	errs := make(chan error, 8)
	for i := range cap(errs) {
		go func() {
			var id string
			if err := pool.QueryRow(ctx, `SELECT gen_random_uuid()::text`).Scan(&id); err != nil {
				errs <- err
				return
			}
			u, err := parseRecords(strings.NewReader(recBody(id, "", recSteps("same", 1_760_000_000_000, int64(1000+i), fmt.Sprint(i)))))
			if err == nil {
				u.UserID = user
				_, err = st.StoreRecords(ctx, u, 1)
			}
			errs <- err
		}()
	}
	for range cap(errs) {
		if err := <-errs; err != nil {
			t.Error(err)
		}
	}
	admin := adminPool(t, ctx)
	var n int
	var v float64
	if err := admin.QueryRow(ctx, `SELECT count(*), max(value) FROM readings WHERE user_id = $1`, user).Scan(&n, &v); err != nil {
		t.Fatal(err)
	}
	if n != 1 || v != 7 {
		t.Errorf("%d readings, value %v; want the newest alone", n, v)
	}
	if _, err := admin.Exec(ctx, `SELECT auth.purge_user_data($1::uuid)`, user); err != nil {
		t.Error(err)
	}
}
