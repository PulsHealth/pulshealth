package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// Records as Health Connect sends them, stored as the scoped role: edits,
// repeats, deletions, and an account deletion at the end.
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

	sendAs := func(uploadID string, lines ...string) recordResult {
		t.Helper()
		u, err := parseRecords(strings.NewReader(recBody(uploadID, lines...)))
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
	send := func(lines ...string) recordResult { t.Helper(); return sendAs(newUUID(), lines...) }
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

	// Someone with only an Android phone: their calendar comes from it.
	if _, err := admin.Exec(ctx, `INSERT INTO users (id, time_zone_auto_initialize) VALUES ($1, true)`, user); err != nil {
		t.Fatal(err)
	}

	first := newUUID()
	res := sendAs(first, recSteps("walk", old, old, "1200"), night)
	expect("first", res, "added 2 revised 0 unchanged 0 stale 0 deleted 0 unknown 0 routes 0 totals 0 readings 3 rejected 0")
	res = sendAs(first, recSteps("walk", old, old, "1200"), night)
	expect("same upload again repeats its answer", res, "added 2 revised 0 unchanged 0 stale 0 deleted 0 unknown 0 routes 0 totals 0 readings 3 rejected 0")
	expect("same content in a new upload", send(recSteps("walk", old, old, "1200"), night),
		"added 0 revised 0 unchanged 2 stale 0 deleted 0 unknown 0 routes 0 totals 0 readings 0 rejected 0")
	value("calendar", "America/Los_Angeles", `SELECT time_zone FROM users WHERE id = $1`, user)
	value("steps", "steps=1200", readings, user, "walk")

	// Three-month-old readings are compressed; an edit must still replace them.
	if _, err := admin.Exec(ctx, `SELECT compress_chunk(c, if_not_compressed => true) FROM show_chunks('readings', older_than => INTERVAL '30 days') c`); err != nil {
		t.Fatal(err)
	}
	expect("edit", send(recSteps("walk", old, old+5, "1300")),
		"added 0 revised 1 unchanged 0 stale 0 deleted 0 unknown 0 routes 0 totals 0 readings 1 rejected 0")
	value("edited steps", "steps=1300", readings, user, "walk")
	expect("a late old page", send(recSteps("walk", old, old, "1200")),
		"added 0 revised 0 unchanged 0 stale 1 deleted 0 unknown 0 routes 0 totals 0 readings 0 rejected 0")

	// A record still being written.
	now := time.Now().Add(-2 * time.Hour).UnixMilli()
	send(recSteps("today", now, now, "10"))
	send(recSteps("today", now, now+1, "20"))
	value("today", "steps=20", readings, user, "today")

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

	// Gone at the source: nothing that it said is left, only its ID.
	del := func(id string) string { return fmt.Sprintf(`{"deleted":{"id":%q}}`, id) }
	expect("delete", send(del("walk"), del("never")),
		"added 0 revised 0 unchanged 0 stale 0 deleted 1 unknown 1 routes 0 totals 0 readings 0 rejected 0")
	value("no steps", "", readings, user, "walk")
	value("nothing left", "0 0", `SELECT
		(SELECT count(*) FROM record_routes v WHERE v.record_id = r.record_id) || ' ' ||
		num_nonnulls(start_ts, end_ts, method, detail, unmapped, client_id) FROM records r WHERE user_id = $1 AND external_id = 'walk'`, user)
	expect("old page after a deletion", send(recSteps("walk", old, old+5, "1300")),
		"added 0 revised 0 unchanged 0 stale 1 deleted 0 unknown 0 routes 0 totals 0 readings 0 rejected 0")
	expect("written again", send(recSteps("walk", old, old+9, "1400")),
		"added 0 revised 1 unchanged 0 stale 0 deleted 0 unknown 0 routes 0 totals 0 readings 1 rejected 0")
	value("back", "steps=1400", readings, user, "walk")

	// The protocol's own example: every type and field is known and stored.
	body, err := os.ReadFile("../../docs/protocol/fixtures/records/every-type.ndjson")
	if err != nil {
		t.Fatal(err)
	}
	lines := strings.Split(strings.TrimSpace(string(body)), "\n")[1:]
	sent := 0
	for _, l := range lines {
		var x struct{ Record incomingRecord }
		if err := json.Unmarshal([]byte(l), &x); err != nil {
			t.Fatal(err)
		}
		sent += len(x.Record.Readings)
	}
	const everyType = "added %d revised 0 unchanged %d stale 0 deleted 0 unknown 1 routes 1 totals 2 readings %d rejected 0"
	expect("every type", send(lines...), fmt.Sprintf(everyType, len(lines)-4, 0, sent))
	expect("every type again", send(lines...), fmt.Sprintf(everyType, 0, len(lines)-4, 0))
	value("every metric", "82 0", `SELECT (SELECT count(DISTINCT x.metric_id) FROM readings x JOIN records r USING (record_id)
			WHERE x.user_id = $1 AND r.external_id LIKE 'every-type-%') || ' ' ||
		(SELECT count(*) FROM records WHERE user_id = $1 AND external_id LIKE 'every-type-%' AND unmapped IS NOT NULL)`, user)

	// What a phone can ask for: its own records, without deleted ones.
	expect("one more, deleted", send(recSteps("gone", old+60_000, old, "5")),
		"added 1 revised 0 unchanged 0 stale 0 deleted 0 unknown 0 routes 0 totals 0 readings 1 rejected 0")
	send(del("gone"))
	ids := func(device string, from, to int64) string {
		t.Helper()
		got, err := st.RecordIDs(ctx, user, "health_connect", "StepsRecord", device, time.UnixMilli(from), time.UnixMilli(to))
		if err != nil {
			t.Fatal(err)
		}
		out, _ := json.Marshal(got)
		return string(out)
	}
	same := func(what, got, want string) {
		t.Helper()
		if got != want {
			t.Fatalf("%s: got %s, want %s", what, got, want)
		}
	}
	walk := fmt.Sprintf(`[["walk",%d]]`, old+9)
	same("this phone's", ids(recDevice, old, old+100_000), walk)
	same("the end is not included", ids(recDevice, old-1000, old), "[]")
	same("another phone's", ids("new-phone", old, old+100_000), "[]")
	u, err := parseRecords(strings.NewReader(strings.Replace(recBody(newUUID(), recSteps("walk", old, old+9, "1400")), recDevice, "new-phone", 1)))
	if err != nil {
		t.Fatal(err)
	}
	u.UserID = user
	if _, err := st.StoreRecords(ctx, u, 1); err != nil {
		t.Fatal(err)
	}
	same("the phone that sent it last has it", ids("new-phone", old, old+100_000)+ids(recDevice, old, old+100_000), walk+"[]")

	// Whole milliseconds come back as sent, .300 too, which a float cuts short.
	const at = 1795888007300
	send(fmt.Sprintf(`{"record":{"id":"odd","type":"HeartRateRecord","start":%d,"end":%d,"modified":%d,"app":"a","readings":[["beatsPerMinute",%d,%d,60]]}}`, at, at+1001, at+2, at+3, at+3),
		fmt.Sprintf(`{"route":{"id":"odd","points":[[%d,1,2,null,null,null]]}}`, at+4))
	value("whole milliseconds", "0 1001 2 3 3 4", `SELECT string_agg(trim_scale(extract(epoch FROM t) * 1000 - 1795888007300)::text, ' ' ORDER BY i)
		FROM records r JOIN readings x USING (record_id) JOIN record_routes p USING (record_id),
			unnest(ARRAY[r.start_ts, r.end_ts, r.source_modified, x.start_ts, x.end_ts, p.ts[1]]) WITH ORDINALITY u(t, i)
		WHERE r.user_id = $1 AND r.external_id = 'odd'`, user)

	// Aggregates: worked out again they replace themselves, a day also in
	// another time zone. A duration keeps its seconds, a value its unit.
	const midnight = 1795852800000 // Nov 28, 2026, 00:00 in Los Angeles
	const hour = 3_600_000
	agg := func(fn, unit string, start, end int64, v string) string { return recAggregate(fn, unit, start, end, v) }
	if res := send(agg("average", "day", midnight, midnight+24*hour, "60"), agg("average", "hour", midnight, midnight+hour, "50"),
		agg("average", "hour", midnight+hour, midnight+2*hour, "51"), agg("duration", "month", midnight, midnight+24*hour, "90")); res.Aggregates != 4 {
		t.Fatalf("aggregates: %+v", res)
	}
	send(agg("average", "day", midnight+hour, midnight+25*hour, "61"), agg("average", "hour", midnight, midnight+hour, "null"))
	value("aggregates", "average day 1 61, average hour 0 -, average hour 1 51, duration month 0 90", `
		SELECT string_agg(concat_ws(' ', func, interval_unit, (extract(epoch FROM start_ts) * 1000 - 1795852800000)::bigint / 3600000, coalesce(value::text, '-')), ', ' ORDER BY func, interval_unit, start_ts)
		FROM platform_aggregates WHERE user_id = $1`, user)

	// The profile: only what changed on Android touches what an iPhone sent.
	profile := func(what, sent, want string) {
		t.Helper()
		send(`{"profile":` + sent + `}`)
		value(what, want, `SELECT concat_ws(' ', coalesce(name, '-'), coalesce(email, '-'), coalesce(dob::text, '-'), coalesce(biological_sex, '-')) FROM users WHERE id = $1`, user)
	}
	if _, err := admin.Exec(ctx, `UPDATE users SET name = 'Ann', dob = '1980-01-02' WHERE id = $1`, user); err != nil {
		t.Fatal(err)
	}
	profile("an empty one clears nothing", `{"name":null,"email":""}`, "Ann - 1980-01-02 -")
	profile("filled in", `{"name":"Anna","biologicalSex":"female"}`, "Anna - 1980-01-02 female")
	if _, err := admin.Exec(ctx, `UPDATE users SET name = 'Annie' WHERE id = $1`, user); err != nil {
		t.Fatal(err)
	}
	profile("a repeat undoes nothing", `{"name":"Anna","biologicalSex":"female"}`, "Annie - 1980-01-02 female")
	profile("emptied", `{"dateOfBirth":"1981-03-04"}`, "Annie - 1981-03-04 -")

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
			u, err := parseRecords(strings.NewReader(recBody(id, recSteps("same", 1_760_000_000_000, int64(1000+i), fmt.Sprint(i)))))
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
