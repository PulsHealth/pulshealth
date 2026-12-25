package main

import (
	"context"
	"encoding/json"
	"net/http"
	"testing"
	"time"
)

func TestClinicalHandlers(t *testing.T) {
	t.Parallel()

	classification, hr, medication := "sinusRhythm", 61.0, "Ibuprofen"
	store := &fakeStore{
		ecgs:  []ECGEntry{{UUID: "a", Date: "2025-07-01", Timestamp: 1, Classification: &classification, AverageHR: &hr}},
		doses: []MedicationDose{{UUID: "b", Date: "2025-07-01", Timestamp: 2, Medication: &medication}},
	}
	for path, want := range map[string]struct {
		key, field string
		value      any
	}{
		"/v1/ecg":         {"entries", "averageHeartRate", 61.0},
		"/v1/medications": {"doses", "medication", "Ibuprofen"},
	} {
		rec := serveAuthorized(t, testServer(t, store), http.MethodGet, path+"?start=1751328000000&end=1751414400000", nil)
		var body map[string][]map[string]any
		if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || rec.Code != http.StatusOK {
			t.Fatalf("%s: %d %v", path, rec.Code, err)
		}
		if len(body[want.key]) != 1 || body[want.key][0][want.field] != want.value {
			t.Errorf("%s = %#v", path, body)
		}
		empty := serveAuthorized(t, testServer(t, &fakeStore{ecgs: []ECGEntry{}, doses: []MedicationDose{}}), http.MethodGet, path+"?start=1751328000000&end=1751414400000", nil)
		assertJSONKeyIsArray(t, empty.Body.Bytes(), want.key)
		if bad := serveAuthorized(t, testServer(t, store), http.MethodGet, path+"?start=nope&end=1", nil); bad.Code != http.StatusBadRequest {
			t.Errorf("%s with a bad range = %d, want 400", path, bad.Code)
		}
	}
}

func TestIntegrationECGsAndMedications(t *testing.T) {
	store, admin, ctx, cleanup := writeIntegrationStore(t)
	defer cleanup()
	loc, err := losAngelesLocation()
	if err != nil {
		t.Fatal(err)
	}
	suffix := time.Now().UTC().UnixNano()
	day := fixtureDay(2086, loc, suffix)
	// 23:30 local is the next day in UTC: rows are dated by the user's zone.
	late := day.Add(23*time.Hour + 30*time.Minute)
	ecg, dose, other := fixtureUUID("ecececec", suffix, 1), fixtureUUID("d05ed05e", suffix, 1), fixtureUUID("d05ed05e", suffix, 2)
	otherUser := fixtureUUID("0b0b0b0b", suffix, 1)
	defer func() {
		bg := context.Background()
		_, _ = admin.Exec(bg, `DELETE FROM ecg_samples WHERE uuid = $1`, ecg)
		_, _ = admin.Exec(bg, `DELETE FROM medication_dose_events WHERE uuid = ANY($1)`, []string{dose, other})
		_, _ = admin.Exec(bg, `DELETE FROM users WHERE id = $1`, otherUser)
	}()
	for _, stmt := range []struct {
		sql  string
		args []any
	}{
		{`INSERT INTO users (id) VALUES ($1)`, []any{otherUser}},
		{`INSERT INTO ecg_samples (uuid, start_ts, end_ts, classification, average_hr_bpm, symptoms_status, voltage_uv, user_id)
		  VALUES ($1, $2, $2, 'sinusRhythm', 61, 'none', ARRAY[1,2,3]::real[], $3)`, []any{ecg, late, defaultUserID}},
		{`INSERT INTO medication_dose_events (uuid, start_ts, end_ts, medication, status, scheduled_ts, dose_quantity, dose_unit, user_id)
		  VALUES ($1, $2, $2, 'Ibuprofen', 'taken', $3, 2, 'count', $4)`, []any{dose, late, day, defaultUserID}},
		{`INSERT INTO medication_dose_events (uuid, start_ts, end_ts, user_id) VALUES ($1, $2, $2, $3)`, []any{other, late, otherUser}},
	} {
		if _, err := admin.Exec(ctx, stmt.sql, stmt.args...); err != nil {
			t.Fatalf("%s: %v", stmt.sql, err)
		}
	}

	ecgs, err := store.ECGs(ctx, defaultUserID, day, day.AddDate(0, 0, 1))
	if err != nil {
		t.Fatal(err)
	}
	if len(ecgs) != 1 || ecgs[0].UUID != ecg || ecgs[0].Date != day.Format("2006-01-02") || *ecgs[0].Classification != "sinusRhythm" || *ecgs[0].AverageHR != 61 {
		t.Errorf("ecgs = %+v", ecgs)
	}
	doses, err := store.Medications(ctx, defaultUserID, day, day.AddDate(0, 0, 1))
	if err != nil {
		t.Fatal(err)
	}
	if len(doses) != 1 || doses[0].UUID != dose || doses[0].Date != day.Format("2006-01-02") || *doses[0].Medication != "Ibuprofen" ||
		*doses[0].Scheduled != day.UnixMilli() || *doses[0].DoseQuantity != 2 {
		t.Errorf("doses = %+v (another person's dose must not appear)", doses)
	}
	bare, err := store.Medications(ctx, otherUser, day, day.AddDate(0, 0, 1))
	if err != nil || len(bare) != 1 || bare[0].Medication != nil || bare[0].Scheduled != nil {
		t.Errorf("a dose without details = %+v, %v", bare, err)
	}
	_, err = store.ECGs(ctx, defaultUserID, day.AddDate(-2, 0, 0), day)
	wantRequestError(t, err, "at most 366 days")
}

// A type the phone checked and found nothing for has only empty aggregate
// buckets: the catalog must not say it holds data. And a daily answer says
// whether its days may be added up.
func TestIntegrationEmptyBucketsAreNotData(t *testing.T) {
	store, admin, ctx, cleanup := writeIntegrationStore(t)
	defer cleanup()
	loc, err := losAngelesLocation()
	if err != nil {
		t.Fatal(err)
	}
	suffix := time.Now().UTC().UnixNano()
	day := fixtureDay(2087, loc, suffix)
	user := fixtureUUID("0e0e0e0e", suffix, 1)
	filled, empty := fixtureUUID("HKFilled", suffix, 1), fixtureUUID("HKEmpty", suffix, 1)
	defer func() {
		bg := context.Background()
		_, _ = admin.Exec(bg, `DELETE FROM aggregate_samples WHERE user_id = $1`, user)
		_, _ = admin.Exec(bg, `DELETE FROM aggregate_series WHERE type_id IN (SELECT type_id FROM sample_types WHERE identifier = ANY($1))`, []string{filled, empty})
		_, _ = admin.Exec(bg, `DELETE FROM sample_types WHERE identifier = ANY($1)`, []string{filled, empty})
		_, _ = admin.Exec(bg, `DELETE FROM users WHERE id = $1`, user)
	}()
	if _, err := admin.Exec(ctx, `INSERT INTO users (id, time_zone) VALUES ($1, 'America/Los_Angeles')`, user); err != nil {
		t.Fatal(err)
	}
	for identifier, value := range map[string]*float64{filled: new(float64), empty: nil} {
		if _, err := admin.Exec(ctx, `
			WITH t AS (INSERT INTO sample_types (identifier, kind, unit) VALUES ($1, 'quantity', 'count') RETURNING type_id),
			     s AS (INSERT INTO aggregate_series (type_id, agg_func, interval_value, interval_unit, device_filter)
			           SELECT type_id, 'sum', 1, 'day', 'all' FROM t RETURNING series_id)
			INSERT INTO aggregate_samples (series_id, bucket_start, bucket_end, value, user_id)
			SELECT series_id, $2, $3, $4::float8, $5 FROM s`, identifier, day, day.AddDate(0, 0, 1), value, user); err != nil {
			t.Fatal(err)
		}
	}
	types, err := store.CatalogTypes(ctx, user)
	if err != nil {
		t.Fatal(err)
	}
	// A recorded zero is data; an empty bucket is not.
	if len(types) != 1 || types[0].Identifier != filled || types[0].AggregateRows != 1 {
		t.Errorf("catalog = %+v, want only the type with a value", types)
	}
	metrics, err := store.DailyMetrics(ctx, user, DailyFilters{Types: []string{filled, empty}, Start: day, End: day.AddDate(0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	if len(metrics) != 1 || metrics[0].Aggregation != "sum" || len(metrics[0].Days) != 1 {
		t.Errorf("daily = %+v", metrics)
	}
}
