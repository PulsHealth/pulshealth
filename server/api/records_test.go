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
func (f *fakeStore) PlatformAggregates(context.Context, string, RecordFilters) ([]PlatformAggregate, error) {
	return []PlatformAggregate{}, nil
}

func (f *fakeStore) PlatformTotals(_ context.Context, user string, _, _ time.Time) ([]PlatformTotal, error) {
	f.lastUser = user
	return []PlatformTotal{}, f.err
}

func (f *fakeStore) ReadingDays(_ context.Context, user string, _ []ReadingMetric, _, _ time.Time) ([]ReadingDays, error) {
	f.lastUser = user
	return []ReadingDays{}, f.err
}
func (f *fakeStore) RecordSleep(_ context.Context, user string, _, _ time.Time) ([]RecordNight, error) {
	f.lastUser = user
	return []RecordNight{}, f.err
}
func (f *fakeStore) RecordWorkouts(_ context.Context, user string, _ RecordFilters) ([]RecordWorkout, error) {
	f.lastUser = user
	return []RecordWorkout{}, f.err
}
func (f *fakeStore) RecordWorkout(_ context.Context, user, _ string) (*RecordWorkoutDetail, error) {
	f.lastUser = user
	return nil, f.err
}

func TestRecordEndpointParameters(t *testing.T) {
	t.Parallel()
	srv := testServer(t, &fakeStore{})
	const week, month, year = "start=1760000000000&end=1760600000000", "start=1760000000000&end=1763000000000", "start=1700000000000&end=1760000000000"
	for path, want := range map[string]int{
		"/v1/readings/metrics":                                      200,
		"/v1/readings?metric=steps&" + week:                         200,
		"/v1/readings?" + week:                                      400,
		"/v1/readings?metric=nonsense&" + week:                      400,
		"/v1/readings?metric=steps&" + month:                        400,
		"/v1/readings?metric=steps&limit=x&" + week:                 400,
		"/v1/records?" + month:                                      200,
		"/v1/records?" + year:                                       400,
		"/v1/records?":                                              400,
		"/v1/records/x":                                             400,
		"/v1/records/d62af224-5a2e-8598-b913-dbb0ec309d0f":          404,
		"/v1/platform-aggregates?" + month:                          200,
		"/v1/platform-aggregates?type=StepsRecord":                  400,
		"/v1/platform-totals?" + month:                              200,
		"/v1/readings/daily?metrics=steps,weight&" + month:          200,
		"/v1/readings/daily?metrics=steps&" + year:                  400,
		"/v1/readings/daily?metrics=nonsense&" + month:              400,
		"/v1/readings/daily?metrics=sleep_stage&" + month:           400,
		"/v1/readings/daily?" + month:                               400,
		"/v1/records/sleep?" + month:                                200,
		"/v1/records/sleep?" + year:                                 400,
		"/v1/records/workouts?" + month:                             200,
		"/v1/records/workouts/x":                                    400,
		"/v1/records/workouts/d62af224-5a2e-8598-b913-dbb0ec309d0f": 404,
		"/v1/export?format=csv&dataset=readings&" + week:            400,
		"/v1/export?format=csv&dataset=records&" + month:            200,
		"/v1/export?format=jsonl&dataset=records&" + month:          200,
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
	nights, err := store.RecordSleep(ctx, user, night, night.Add(24*time.Hour))
	if err != nil || len(nights) != 1 || nights[0].AsleepMinutes != 120 || nights[0].Stages.Deep != 60 || nights[0].Date != "2025-03-01" {
		t.Fatalf("nights %+v, %v", nights, err)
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

// Two apps that hold the same walk, a platform total, a night in another zone
// and a workout whose numbers are records of their own.
func TestIntegrationRecordDays(t *testing.T) {
	store, admin, ctx, cleanup := writeIntegrationStore(t)
	defer cleanup()
	var user string
	if err := admin.QueryRow(ctx, `INSERT INTO users (id, time_zone) VALUES (gen_random_uuid(), 'America/Los_Angeles') RETURNING id::text`).Scan(&user); err != nil {
		t.Fatal(err)
	}
	defer func() {
		if _, err := admin.Exec(context.Background(), `SELECT auth.purge_user_data($1::uuid)`, user); err != nil {
			t.Error(err)
		}
	}()
	var storeID int32
	if err := admin.QueryRow(ctx, `INSERT INTO data_stores (user_id, platform, arrival) VALUES ($1, 'health_connect', 'phone') RETURNING store_id`, user).Scan(&storeID); err != nil {
		t.Fatal(err)
	}
	streams := map[string]int32{}
	for _, app := range []string{"watch", "phone"} {
		var id int32
		if err := admin.QueryRow(ctx, `INSERT INTO data_streams (user_id, store_id, app_id) VALUES ($1, $2, $3) RETURNING stream_id`, user, storeID, app).Scan(&id); err != nil {
			t.Fatal(err)
		}
		streams[app] = id
	}
	n := 0
	record := func(typ, app string, start time.Time, length time.Duration, detail string, offset *int, readings map[string][]float64) string {
		t.Helper()
		n++
		var id int64
		var uuid string
		if err := admin.QueryRow(ctx, `
			WITH ty AS (INSERT INTO external_types (platform, name) VALUES ('health_connect', $1)
				ON CONFLICT (platform, name) DO UPDATE SET name = excluded.name RETURNING external_type_id)
			INSERT INTO records (record_uuid, start_ts, end_ts, user_id, store_id, stream_id, external_type_id, external_id, content_hash, detail, end_offset_s)
			SELECT gen_random_uuid(), $2, $3, $4, $5, $6, external_type_id, $7::int::text, '', nullif($8, '')::jsonb, $9 FROM ty
			RETURNING record_id, record_uuid::text`, typ, start, start.Add(length), user, storeID, streams[app], n, detail, offset).Scan(&id, &uuid); err != nil {
			t.Fatal(err)
		}
		for metric, values := range readings {
			// Spread evenly over the record.
			step := length / time.Duration(len(values))
			for i, v := range values {
				if _, err := admin.Exec(ctx, `INSERT INTO readings SELECT $1::uuid, metric_id, $2, $3, $4, $5, $6, $7 FROM metrics WHERE key = $8`,
					user, streams[app], id, i, start.Add(time.Duration(i)*step), start.Add(time.Duration(i+1)*step), v, metric); err != nil {
					t.Fatal(err)
				}
			}
		}
		return uuid
	}
	la, _ := time.LoadLocation("America/Los_Angeles")
	day := time.Date(2025, 3, 3, 0, 0, 0, 0, la)
	at := func(d, h int) time.Time { return day.AddDate(0, 0, d).Add(time.Duration(h) * time.Hour) }

	record("StepsRecord", "watch", at(0, 10), time.Hour, "", nil, map[string][]float64{"steps": {3000, 1000}})
	record("StepsRecord", "phone", at(0, 10), time.Hour, "", nil, map[string][]float64{"steps": {2500}})
	record("StepsRecord", "watch", at(1, 23), 30*time.Minute, "", nil, map[string][]float64{"steps": {700}})
	if _, err := admin.Exec(ctx, `INSERT INTO platform_totals (user_id, store_id, installation_id, external_type_id, field, metric_id, day, time_zone, value)
		SELECT $1, $2, i, external_type_id, 'count', 1, '2025-03-04', 'UTC', v FROM external_types, (VALUES ('a', 900), ('b', 650)) x(i, v)
		WHERE name = 'StepsRecord'`, user, storeID); err != nil {
		t.Fatal(err)
	}
	record("WeightRecord", "phone", at(0, 7), 0, "", nil, map[string][]float64{"weight": {80}})
	record("WeightRecord", "watch", at(0, 20), 0, "", nil, map[string][]float64{"weight": {79}})
	// A minute of many readings weighs as much in the day's mean as one reading.
	record("HeartRateRecord", "watch", at(0, 8), 0, "", nil, map[string][]float64{"heart_rate": {60}})
	record("HeartRateRecord", "watch", at(0, 18), time.Minute, "", nil, map[string][]float64{"heart_rate": {150, 160, 170}})

	metric := func(key string) ReadingMetric {
		t.Helper()
		m, err := store.ReadingMetric(ctx, key)
		if err != nil {
			t.Fatal(err)
		}
		return m
	}
	days, err := store.ReadingDays(ctx, user, []ReadingMetric{metric("steps"), metric("weight"), metric("heart_rate")}, day, at(2, 0))
	if err != nil {
		t.Fatal(err)
	}
	got, _ := json.Marshal(days)
	want := `[{"metric":"steps","name":"Steps","unit":"count","daily":"sum","days":[{"date":"2025-03-03","value":4000,"low":1000,"high":3000,"platformTotal":false},{"date":"2025-03-04","value":900,"low":700,"high":700,"platformTotal":true}]},` +
		`{"metric":"weight","name":"Weight","unit":"kg","daily":"last","days":[{"date":"2025-03-03","value":79,"low":79,"high":79,"platformTotal":false}]},` +
		`{"metric":"heart_rate","name":"Heart rate","unit":"count/min","daily":"mean","days":[{"date":"2025-03-03","value":110,"low":60,"high":170,"platformTotal":false}]}]`
	if string(got) != want {
		t.Errorf("days\n%s\nwant\n%s", got, want)
	}

	// What a phone worked out itself: used for a day without readings, and for a
	// sum before what an app counted. The newer phone's value wins, a cleared
	// one leaves the other's, and an hour or another function is never a day.
	if _, err := admin.Exec(ctx, `INSERT INTO platform_aggregates (user_id, store_id, installation_id, external_type_id, field, metric_id,
			func, interval_value, interval_unit, start_ts, end_ts, day, time_zone, value, updated_at)
		SELECT $1, $2, i, (SELECT external_type_id FROM external_types WHERE name = 'StepsRecord'), 'f', (SELECT metric_id FROM metrics WHERE key = k),
			f, 1, u, d::timestamp AT TIME ZONE 'America/Los_Angeles', (d + 1)::timestamp AT TIME ZONE 'America/Los_Angeles', d, 'America/Los_Angeles', v, now() + age * interval '1 hour'
		FROM (VALUES ('a', 'steps', 'sum', 'day', date '2025-03-03', 3100::float8, 0),
			('a', 'steps', 'sum', 'day', '2025-03-04', 1, 0),
			('a', 'heart_rate', 'average', 'day', '2025-03-03', 99, 0),
			('a', 'heart_rate', 'average', 'day', '2025-03-05', 64, 0),
			('b', 'heart_rate', 'average', 'day', '2025-03-05', 66, 1),
			('c', 'heart_rate', 'average', 'day', '2025-03-05', NULL, 2),
			('b', 'heart_rate', 'min', 'day', '2025-03-05', 48, 1),
			('b', 'heart_rate', 'max', 'day', '2025-03-05', 141, 1),
			('b', 'heart_rate', 'max', 'day', '2025-03-06', 150, 1),
			('b', 'heart_rate', 'average', 'hour', '2025-03-06', 70, 1),
			('b', 'vo2_max', 'mostRecent', 'day', '2025-03-05', 44, 1)) x(i, k, f, u, d, v, age)`, user, storeID); err != nil {
		t.Fatal(err)
	}
	days, err = store.ReadingDays(ctx, user, []ReadingMetric{metric("steps"), metric("heart_rate")}, day, at(5, 0))
	if err != nil {
		t.Fatal(err)
	}
	got, _ = json.Marshal([]any{days[0].Days, days[1].Days})
	want = `[[{"date":"2025-03-03","value":3100,"low":1000,"high":3000,"platformTotal":true},{"date":"2025-03-04","value":900,"low":700,"high":700,"platformTotal":true}],` +
		`[{"date":"2025-03-03","value":110,"low":60,"high":170,"platformTotal":false},{"date":"2025-03-05","value":66,"low":48,"high":141,"platformTotal":true}]]`
	if string(got) != want {
		t.Errorf("days with aggregates\n%s\nwant\n%s", got, want)
	}
	metrics, err := store.ReadingMetrics(ctx, user)
	if err != nil {
		t.Fatal(err)
	}
	latest := map[string]float64{}
	for _, m := range metrics {
		latest[m.Metric] = m.LatestValue
	}
	if len(latest) != 4 || latest["heart_rate"] != 170 || latest["vo2_max"] != 44 {
		t.Errorf("metrics %v", latest)
	}
	aggregates, err := store.PlatformAggregates(ctx, user, RecordFilters{Start: at(3, 0), End: at(5, 0), Limit: 10})
	if err != nil || len(aggregates) != 2 || aggregates[0].IntervalUnit != "hour" || aggregates[1].Date != "2025-03-06" || *aggregates[1].Unit != "count/min" {
		t.Errorf("aggregates %+v, %v", aggregates, err)
	}

	if _, err := admin.Exec(ctx, `DELETE FROM platform_aggregates WHERE user_id = $1`, user); err != nil {
		t.Fatal(err)
	}

	// Woke at 7 in Tokyo on the 5th, which is still the 4th in Los Angeles; the
	// phone's session has no stages.
	tokyo := 9 * 3600
	record("SleepSessionRecord", "watch", time.Date(2025, 3, 4, 14, 0, 0, 0, time.UTC), 8*time.Hour, "", &tokyo, map[string][]float64{"sleep_stage": {4, 5, 6, 7}})
	record("SleepSessionRecord", "phone", time.Date(2025, 3, 4, 15, 0, 0, 0, time.UTC), 5*time.Hour, "", &tokyo, nil)
	nights, err := store.RecordSleep(ctx, user, day, at(3, 0))
	if err != nil || len(nights) != 1 || nights[0].Date != "2025-03-05" || nights[0].AsleepMinutes != 360 || nights[0].Sources != 2 ||
		nights[0].Stages != (RecordSleepStages{Light: 120, Deep: 120, REM: 120, Awake: 120}) {
		t.Errorf("nights %+v, %v", nights, err)
	}

	run := record("ExerciseSessionRecord", "watch", at(0, 12), time.Hour, `{"exerciseType":"running","title":"Lunch"}`, nil, nil)
	record("DistanceRecord", "watch", at(0, 12), time.Hour, "", nil, map[string][]float64{"distance": {5000, 4000}})
	record("DistanceRecord", "phone", at(0, 12), time.Hour, "", nil, map[string][]float64{"distance": {9900}})
	// A record that starts just before the run is the run's; a longer one is not.
	record("DistanceRecord", "watch", at(0, 12).Add(-time.Second), time.Minute, "", nil, map[string][]float64{"distance": {150}})
	record("DistanceRecord", "watch", at(0, 12), 80*time.Minute, "", nil, map[string][]float64{"distance": {999}})
	record("HeartRateRecord", "phone", at(0, 12), time.Hour, "", nil, map[string][]float64{"heart_rate": {140, 160}})
	workouts, err := store.RecordWorkouts(ctx, user, RecordFilters{Start: day, End: at(1, 0), Limit: 5})
	if err != nil || len(workouts) != 1 || workouts[0].UUID != run || *workouts[0].ActivityType != "running" ||
		*workouts[0].DistanceM != 9150 || *workouts[0].AvgHeartRate != 150 || workouts[0].ActiveKcal != nil {
		t.Errorf("workouts %+v, %v", workouts, err)
	}
	detail, err := store.RecordWorkout(ctx, user, run)
	if err != nil || detail == nil || *detail.Statistics["distance"].Total != 9150 || *detail.Statistics["heart_rate"].High != 160 {
		t.Errorf("workout %+v, %v", detail, err)
	}
	if other, err := store.RecordWorkout(ctx, defaultUserID, run); err != nil || other != nil {
		t.Errorf("another user's workout: %+v, %v", other, err)
	}

	// The summary: nothing about Android until something was uploaded.
	store.now = func() time.Time { return at(2, 12) }
	data, err := store.Summary(ctx, user, 7)
	if err != nil || data.Records != nil {
		t.Fatalf("summary %+v, %v", data, err)
	}
	if _, err := admin.Exec(ctx, `INSERT INTO record_uploads (upload_id, user_id, store_id, installation_id, bytes) VALUES (gen_random_uuid(), $1, $2, 'a', 1)`, user, storeID); err != nil {
		t.Fatal(err)
	}
	data, err = store.Summary(ctx, user, 7)
	if err != nil || data.Records == nil {
		t.Fatalf("summary %+v, %v", data, err)
	}
	page := renderSummaryMarkdown(*data, la)
	for _, line := range []string{"- Steps: 2,450 per day on average (4,900 in total; 2 days with data)", "- Asleep: 6 h per night", "- Workouts: 1, 1 h in total, 9.2 km; most frequent: running (1)", "- Weight: 79.0 kg (latest reading, 2025-03-03)", "3 of 7 days have data"} {
		if !strings.Contains(page, line) {
			t.Errorf("no %q in\n%s", line, page)
		}
	}
	if strings.Contains(page, "never.") || strings.Contains(page, "## Coverage") {
		t.Errorf("it reports on an iPhone there never was:\n%s", page)
	}
}
