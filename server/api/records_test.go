package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func (f *fakeStore) ReadingMetrics(_ context.Context, user string) ([]ReadingMetric, error) {
	f.lastUser = user
	return []ReadingMetric{}, f.err
}
func (f *fakeStore) ReadingMetric(_ context.Context, key string) (ReadingMetric, error) {
	if key == "nonsense" {
		return ReadingMetric{}, badRequestf("unknown metric")
	}
	return ReadingMetric{Metric: key}, f.err
}
func (f *fakeStore) StreamReadings(_ context.Context, user string, _ ReadingMetric, _ RecordFilters, fn func(Reading) error) error {
	f.lastUser = user
	if f.err != nil {
		return f.err
	}
	return fn(Reading{Value: 61})
}
func (f *fakeStore) StreamRecords(_ context.Context, user string, _ RecordFilters, fn func(Record) error) error {
	f.lastUser = user
	if f.err != nil {
		return f.err
	}
	return fn(Record{Type: "ExerciseSessionRecord", Detail: json.RawMessage(`{"title":"Run"}`)})
}
func (f *fakeStore) Record(_ context.Context, user, _ string) (*RecordDetail, error) {
	f.lastUser = user
	return nil, f.err
}
func (f *fakeStore) PlatformTotals(_ context.Context, user string, _, _ time.Time) ([]PlatformTotal, error) {
	f.lastUser = user
	return []PlatformTotal{}, f.err
}

func TestRecordEndpointParameters(t *testing.T) {
	t.Parallel()
	srv := testServer(t, &fakeStore{})
	const week, month, year = "start=1760000000000&end=1760600000000", "start=1760000000000&end=1763000000000", "start=1700000000000&end=1760000000000"
	for path, want := range map[string]int{
		"/v1/readings/metrics":                             200,
		"/v1/readings?metric=steps&" + week:                200,
		"/v1/readings?" + week:                             400,
		"/v1/readings?metric=nonsense&" + week:             400,
		"/v1/readings?metric=steps&" + month:               400,
		"/v1/readings?metric=steps&limit=x&" + week:        400,
		"/v1/records?" + month:                             200,
		"/v1/records?" + year:                              400,
		"/v1/records?":                                     400,
		"/v1/records/x":                                    400,
		"/v1/records/d62af224-5a2e-8598-b913-dbb0ec309d0f": 404,
		"/v1/platform-totals?" + month:                     200,
		"/v1/export?format=csv&dataset=readings&" + week:   400,
		"/v1/export?format=csv&dataset=records&" + month:   200,
		"/v1/export?format=jsonl&dataset=records&" + month: 200,
	} {
		req := httptest.NewRequest(http.MethodGet, path, nil)
		req.Header.Set("Authorization", "Bearer "+srv.token)
		rec := httptest.NewRecorder()
		srv.routes().ServeHTTP(rec, req)
		if rec.Code != want {
			t.Errorf("%s: %d %s, want %d", path, rec.Code, rec.Body, want)
		}
		if strings.Contains(path, "csv&dataset=records") && !strings.Contains(rec.Body.String(), `"{""title"":""Run""}"`) {
			t.Errorf("csv: %s", rec.Body)
		}
	}
}

// Rows as ingest writes them (server/ingest/records_store.go), read back as
// the scoped reader role.
func TestIntegrationRecords(t *testing.T) {
	store, admin, ctx, cleanup := writeIntegrationStore(t)
	defer cleanup()
	var user string
	if err := admin.QueryRow(ctx, `INSERT INTO users (id) VALUES (gen_random_uuid()) RETURNING id::text`).Scan(&user); err != nil {
		t.Fatal(err)
	}
	defer func() {
		if _, err := admin.Exec(context.Background(), `SELECT auth.purge_user_data($1::uuid)`, user); err != nil {
			t.Error(err)
		}
	}()
	night := time.Date(2025, 3, 1, 6, 0, 0, 0, time.UTC)
	var id int64
	var uuid string
	if err := admin.QueryRow(ctx, `
		WITH st AS (INSERT INTO data_stores (user_id, platform, arrival) VALUES ($1, 'health_connect', 'phone') RETURNING store_id),
		dv AS (INSERT INTO data_devices (user_id, type) VALUES ($1, 'watch') RETURNING device_id),
		sm AS (INSERT INTO data_streams (user_id, store_id, app_id, device_id) SELECT $1, store_id, 'com.example', device_id FROM st, dv RETURNING stream_id),
		ty AS (INSERT INTO external_types (platform, name) VALUES ('health_connect', 'SleepSessionRecord')
			ON CONFLICT (platform, name) DO UPDATE SET name = excluded.name RETURNING external_type_id),
		tot AS (INSERT INTO platform_totals (user_id, store_id, installation_id, external_type_id, field, metric_id, day, time_zone, value)
			SELECT $1, store_id, 'p', external_type_id, 'count', 1, '2025-03-01', 'UTC', 8421 FROM st, ty)
		INSERT INTO records (record_uuid, start_ts, end_ts, user_id, store_id, stream_id, external_type_id, external_id, content_hash, metric_ids, detail)
		SELECT gen_random_uuid(), $2, $2::timestamptz + interval '2 hours', $1, store_id, stream_id, external_type_id, 'n', '',
			(SELECT array_agg(metric_id) FROM metrics WHERE key = 'sleep_stage'), '{"title":"Night"}' FROM st, sm, ty
		RETURNING record_id, record_uuid::text`, user, night).Scan(&id, &uuid); err != nil {
		t.Fatal(err)
	}
	if _, err := admin.Exec(ctx, `
		INSERT INTO readings SELECT $1::uuid, m.metric_id, r.stream_id, r.record_id, n, r.start_ts + n * interval '1 hour', r.start_ts + (n + 1) * interval '1 hour', (m.states ->> s)::float8
		FROM records r, metrics m, unnest(ARRAY['deep', 'rem']) WITH ORDINALITY AS u(s, o), LATERAL (SELECT (o - 1)::integer AS n) x
		WHERE r.record_id = $2 AND m.key = 'sleep_stage'`, user, id); err != nil {
		t.Fatal(err)
	}
	if _, err := admin.Exec(ctx, `INSERT INTO record_routes (record_id, ts, lat, lon, altitude_m, h_acc_m, v_acc_m)
		VALUES ($1, ARRAY[$2::timestamptz], '{37.1}', '{-122.1}', '{NULL}', '{5}', '{NULL}')`, id, night); err != nil {
		t.Fatal(err)
	}

	metrics, err := store.ReadingMetrics(ctx, user)
	if err != nil || len(metrics) != 1 || metrics[0].Metric != "sleep_stage" || metrics[0].Last != night.Add(time.Hour).UnixMilli() {
		t.Fatalf("metrics %+v, %v", metrics, err)
	}
	f := RecordFilters{Start: night, End: night.Add(24 * time.Hour)}
	var states []string
	if err := store.StreamReadings(ctx, user, metrics[0], f, func(r Reading) error {
		states = append(states, *r.State+" "+*r.Source.App+" "+*r.Source.DeviceType)
		return nil
	}); err != nil || strings.Join(states, ", ") != "deep com.example watch, rem com.example watch" {
		t.Fatalf("readings %v, %v", states, err)
	}
	count := func(user string) (n int) {
		t.Helper()
		if err := store.StreamRecords(ctx, user, f, func(Record) error { n++; return nil }); err != nil {
			t.Fatal(err)
		}
		return n
	}
	if count(user) != 1 || count(defaultUserID) != 0 {
		t.Error("records of the wrong user")
	}
	detail, err := store.Record(ctx, user, uuid)
	if err != nil || detail == nil || len(detail.Readings) != 2 || len(detail.Route) != 1 || detail.Route[0].Altitude != nil || string(detail.Detail) != `{"title": "Night"}` {
		t.Fatalf("record %+v, %v", detail, err)
	}
	if other, err := store.Record(ctx, defaultUserID, uuid); err != nil || other != nil {
		t.Errorf("another user's record: %+v, %v", other, err)
	}
	totals, err := store.PlatformTotals(ctx, user, night, night.Add(24*time.Hour))
	if err != nil || len(totals) != 1 || *totals[0].Value != 8421 || *totals[0].Metric != "steps" {
		t.Fatalf("totals %+v, %v", totals, err)
	}
	if _, err := admin.Exec(ctx, `UPDATE records SET deleted_at = now() WHERE record_id = $1`, id); err != nil {
		t.Fatal(err)
	}
	if gone, err := store.Record(ctx, user, uuid); err != nil || gone != nil || count(user) != 0 {
		t.Errorf("a deleted record is still served: %+v, %v", gone, err)
	}
}
