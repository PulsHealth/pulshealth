package main

import (
	"context"
	"errors"
	"net/http"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// What Android and other platforms sent, worked out per day, per night and per
// workout (054_records_reading.sql). A figure always comes from the platform's
// own total or from one app and device, never from adding several up. The Apple
// endpoints know nothing of it, and nothing here reads Apple data.

const (
	workoutRecord  = "ExerciseSessionRecord"
	maxReadingDays = 366
)

type ReadingDay struct {
	Date  string   `json:"date"`
	Value *float64 `json:"value"`
	// The name of Value for a metric of states, such as "heavy".
	State *string  `json:"state,omitempty"`
	Low   *float64 `json:"low"`
	High  *float64 `json:"high"`
	// True when the value is the platform's own total for the day.
	PlatformTotal bool `json:"platformTotal"`
}

type ReadingDays struct {
	Metric string  `json:"metric"`
	Name   string  `json:"name"`
	Unit   *string `json:"unit"`
	// The rule that made the values; "duration" is in minutes and "none" counts
	// the readings.
	Daily string       `json:"daily"`
	Days  []ReadingDay `json:"days"`
}

type RecordSleepStages struct {
	Light float64 `json:"light"`
	Deep  float64 `json:"deep"`
	REM   float64 `json:"rem"`
	// Asleep without a stage.
	Unspecified float64 `json:"unspecified"`
	Awake       float64 `json:"awake"`
}

// RecordNight is one night or nap, on the day the person woke up where they
// were then.
type RecordNight struct {
	Date          string            `json:"date"`
	Start         int64             `json:"start"`
	End           int64             `json:"end"`
	AsleepMinutes float64           `json:"asleepMinutes"`
	Stages        RecordSleepStages `json:"stages"`
	Sources       int               `json:"sources"`
}

type RecordWorkout struct {
	UUID string `json:"uuid"`
	// The platform's name, such as "running"; null when it gave none.
	ActivityType *string      `json:"activityType"`
	Title        *string      `json:"title"`
	Start        int64        `json:"start"`
	End          int64        `json:"end"`
	Source       RecordSource `json:"source"`
	HasRoute     bool         `json:"hasRoute"`
	// What was measured during it. The platform keeps these apart from the
	// workout, so they are the readings of its time, the writing app's first.
	DistanceM    *float64 `json:"distanceM"`
	ActiveKcal   *float64 `json:"activeKcal"`
	AvgHeartRate *float64 `json:"avgHeartRate"`
	MaxHeartRate *float64 `json:"maxHeartRate"`

	stream int32
}

type RecordWorkoutStat struct {
	Name     string   `json:"name"`
	Unit     *string  `json:"unit"`
	Total    *float64 `json:"total,omitempty"`
	Mean     *float64 `json:"mean,omitempty"`
	Low      *float64 `json:"low,omitempty"`
	High     *float64 `json:"high,omitempty"`
	Readings int64    `json:"readings"`
}

type RecordWorkoutDetail struct {
	RecordWorkout
	Statistics map[string]RecordWorkoutStat `json:"statistics"`
}

// ReadingDays returns the days from start's to end's in the user's calendar.
func (st *Store) ReadingDays(ctx context.Context, userID string, metrics []ReadingMetric, start, end time.Time) ([]ReadingDays, error) {
	loc, err := st.UserLocation(ctx, userID)
	if err != nil {
		return nil, err
	}
	first, afterLast, err := localDayBounds(start, end, loc)
	if err != nil {
		return nil, err
	}
	if calendarDays(first, afterLast) > maxReadingDays {
		return nil, badRequestf("range must not exceed %d days", maxReadingDays)
	}
	out := make([]ReadingDays, 0, len(metrics))
	for _, m := range metrics {
		days := ReadingDays{Metric: m.Metric, Name: m.Name, Unit: m.Unit, Daily: m.Daily, Days: make([]ReadingDay, 0)}
		switch m.Daily {
		case "duration":
			days.Unit = ptr("min")
		case "none":
			days.Unit = ptr("count")
		}
		rows, err := st.pool.Query(ctx, `
			SELECT day::text, value, low, high, platform_total
			FROM record_days($1, $2, $3::date, $4::date, $5) ORDER BY day`,
			userID, m.id, first.Format(time.DateOnly), afterLast.AddDate(0, 0, -1).Format(time.DateOnly), loc.String())
		if err != nil {
			return nil, err
		}
		for rows.Next() {
			var d ReadingDay
			if err := rows.Scan(&d.Date, &d.Value, &d.Low, &d.High, &d.PlatformTotal); err != nil {
				rows.Close()
				return nil, err
			}
			if m.Kind == "state" {
				d.Low, d.High = nil, nil
				if (m.Daily == "last" || m.Daily == "max") && d.Value != nil {
					d.State = stateName(m.states, *d.Value)
				}
			}
			days.Days = append(days.Days, d)
		}
		rows.Close()
		if err := rows.Err(); err != nil {
			return nil, err
		}
		out = append(out, days)
	}
	return out, nil
}

func ptr[T any](v T) *T { return &v }

var recordStages = map[string]sleepStage{
	"awake": sleepStageAwake, "asleep": sleepStageAsleepUnspecified,
	"light": sleepStageCore, "deep": sleepStageDeep, "rem": sleepStageREM,
}

// RecordSleep returns the nights that ended from start's day to end's, by the
// rules of SleepDaily: sessions close together are one night, and its numbers
// come from the one source with the most sleep.
func (st *Store) RecordSleep(ctx context.Context, userID string, start, end time.Time) ([]RecordNight, error) {
	loc, err := st.UserLocation(ctx, userID)
	if err != nil {
		return nil, err
	}
	first, afterLast, err := localDayBounds(start, end, loc)
	if err != nil {
		return nil, err
	}
	if calendarDays(first, afterLast) > maxSleepDays {
		return nil, badRequestf("range must not exceed %d days", maxSleepDays)
	}
	rows, err := st.pool.Query(ctx, `SELECT start_ts, end_ts, stage, stream_id, end_offset_s FROM record_sleep($1, $2, $3)`,
		userID, first.Add(-sleepQueryPadding), afterLast.Add(sleepQueryPadding))
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var samples []sleepSample
	for rows.Next() {
		var s sleepSample
		var stage string
		var offset *int
		if err := rows.Scan(&s.Start, &s.End, &stage, &s.SourceID, &offset); err != nil {
			return nil, err
		}
		if s.Stage = recordStages[stage]; s.Stage == sleepStageUnknown {
			continue
		}
		if offset != nil {
			s.Zone = time.FixedZone("", *offset)
		}
		samples = append(samples, s)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	out := make([]RecordNight, 0)
	from, to := first.Format(time.DateOnly), afterLast.AddDate(0, 0, -1).Format(time.DateOnly)
	for _, n := range segmentNights(samples, loc) {
		if n.Date < from || n.Date > to {
			continue
		}
		out = append(out, RecordNight{Date: n.Date, Start: n.Start, End: n.End, AsleepMinutes: n.AsleepMinutes, Sources: n.Sources,
			Stages: RecordSleepStages{Light: n.Stages.Core, Deep: n.Stages.Deep, REM: n.Stages.REM, Unspecified: n.Stages.Unspecified, Awake: n.Stages.Awake}})
	}
	return out, nil
}

const workoutSelect = `
	SELECT w.record_uuid::text, w.detail ->> 'exerciseType', w.detail ->> 'title', w.start_ts, w.end_ts, w.stream_id,
	       EXISTS (SELECT 1 FROM record_routes p WHERE p.record_id = w.record_id),
	       x.distance, x.energy, x.hr, x.hr_max, ` + sourceColumns + `
	FROM w
	LEFT JOIN LATERAL (
		SELECT max(s.total) FILTER (WHERE m.key = 'distance') AS distance, max(s.total) FILTER (WHERE m.key = 'active_energy') AS energy,
		       max(s.mean) FILTER (WHERE m.key = 'heart_rate') AS hr, max(s.high) FILTER (WHERE m.key = 'heart_rate') AS hr_max
		FROM record_span($1, (SELECT array_agg(metric_id) FROM metrics WHERE key IN ('distance', 'active_energy', 'heart_rate')),
			w.start_ts, w.end_ts, w.stream_id) s JOIN metrics m ON m.metric_id = s.metric_id
	) x ON true
	JOIN data_streams s ON s.stream_id = w.stream_id
	JOIN data_stores ds ON ds.store_id = s.store_id
	LEFT JOIN data_devices d ON d.device_id = s.device_id`

const workoutWhere = ` FROM records r WHERE r.user_id = $1 AND r.deleted_at IS NULL
	AND r.external_type_id IN (SELECT external_type_id FROM external_types WHERE name = '` + workoutRecord + `')`

func scanWorkout(row pgx.Row) (RecordWorkout, error) {
	var w RecordWorkout
	var start, end time.Time
	err := row.Scan(append([]any{&w.UUID, &w.ActivityType, &w.Title, &start, &end, &w.stream, &w.HasRoute,
		&w.DistanceM, &w.ActiveKcal, &w.AvgHeartRate, &w.MaxHeartRate}, w.Source.dest()...)...)
	w.Start, w.End = start.UnixMilli(), end.UnixMilli()
	return w, err
}

// RecordWorkouts returns the workouts that started in [f.Start, f.End), newest first.
func (st *Store) RecordWorkouts(ctx context.Context, userID string, f RecordFilters) ([]RecordWorkout, error) {
	rows, err := st.pool.Query(ctx, `
		WITH w AS MATERIALIZED (SELECT r.*`+workoutWhere+` AND r.start_ts >= $2 AND r.start_ts < $3
			ORDER BY r.start_ts DESC, r.record_id DESC LIMIT $4 OFFSET $5)`+workoutSelect+`
		ORDER BY w.start_ts DESC, w.record_id DESC`, userID, f.Start, f.End, nullableLimit(f.Limit), f.Offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]RecordWorkout, 0)
	for rows.Next() {
		w, err := scanWorkout(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, w)
	}
	return out, rows.Err()
}

// RecordWorkout returns one workout with everything measured during it, or nil.
func (st *Store) RecordWorkout(ctx context.Context, userID, uuid string) (*RecordWorkoutDetail, error) {
	w, err := scanWorkout(st.pool.QueryRow(ctx, `
		WITH w AS MATERIALIZED (SELECT r.*`+workoutWhere+` AND r.record_uuid = $2)`+workoutSelect, userID, uuid))
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	out := &RecordWorkoutDetail{RecordWorkout: w, Statistics: map[string]RecordWorkoutStat{}}
	rows, err := st.pool.Query(ctx, `
		SELECT m.key, m.name, m.unit, s.total, s.mean, s.low, s.high, s.readings
		FROM record_span($1, (SELECT array_agg(metric_id) FROM metrics WHERE group_key IN ('activity', 'heart', 'respiratory')), $2, $3, $4) s
		JOIN metrics m ON m.metric_id = s.metric_id`, userID, time.UnixMilli(w.Start), time.UnixMilli(w.End), w.stream)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var key string
		var s RecordWorkoutStat
		if err := rows.Scan(&key, &s.Name, &s.Unit, &s.Total, &s.Mean, &s.Low, &s.High, &s.Readings); err != nil {
			return nil, err
		}
		out.Statistics[key] = s
	}
	return out, rows.Err()
}

func (s *Server) handleReadingDays(w http.ResponseWriter, r *http.Request) {
	f, err := recordRange(r, (maxReadingDays+1)*24*time.Hour)
	var metrics []ReadingMetric
	if err == nil {
		metrics, err = s.metricsParam(r)
	}
	var days []ReadingDays
	if err == nil {
		days, err = s.store.ReadingDays(r.Context(), s.requestUser(r), metrics, f.Start, f.End)
	}
	if err != nil {
		s.writeStoreError(w, err, "reading days")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"metrics": days})
}

func (s *Server) metricsParam(r *http.Request) ([]ReadingMetric, error) {
	var keys []string
	for _, key := range strings.Split(r.URL.Query().Get("metrics"), ",") {
		if key = strings.TrimSpace(key); key != "" && !slices.Contains(keys, key) {
			keys = append(keys, key)
		}
	}
	if len(keys) == 0 {
		return nil, badRequestf("missing metrics (see /v1/readings/metrics)")
	}
	if len(keys) > maxTypesPerRequest {
		return nil, badRequestf("metrics names %d keys; at most %d per request", len(keys), maxTypesPerRequest)
	}
	out := make([]ReadingMetric, 0, len(keys))
	for _, key := range keys {
		if key == "sleep_stage" {
			return nil, badRequestf("sleep_stage has no daily value; use /v1/records/sleep")
		}
		m, err := s.store.ReadingMetric(r.Context(), key)
		if err != nil {
			return nil, err
		}
		out = append(out, m)
	}
	return out, nil
}

func (s *Server) handleRecordSleep(w http.ResponseWriter, r *http.Request) {
	f, err := recordRange(r, (maxSleepDays+1)*24*time.Hour)
	var nights []RecordNight
	if err == nil {
		nights, err = s.store.RecordSleep(r.Context(), s.requestUser(r), f.Start, f.End)
	}
	if err != nil {
		s.writeStoreError(w, err, "record sleep")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"nights": nights})
}

func (s *Server) handleRecordWorkouts(w http.ResponseWriter, r *http.Request) {
	f, err := recordRange(r, maxExportRange)
	if err == nil {
		if f.Limit, f.Offset, err = parseLimitOffsetBounds(r, 50, 200); err != nil {
			err = asBadRequest(err)
		}
	}
	var workouts []RecordWorkout
	if err == nil {
		workouts, err = s.store.RecordWorkouts(r.Context(), s.requestUser(r), f)
	}
	if err != nil {
		s.writeStoreError(w, err, "record workouts")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"workouts": workouts, "nextOffset": f.Offset + len(workouts)})
}

func (s *Server) handleRecordWorkout(w http.ResponseWriter, r *http.Request) {
	uuid := r.PathValue("uuid")
	if !isUUID(uuid) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid record uuid"})
		return
	}
	workout, err := s.store.RecordWorkout(r.Context(), s.requestUser(r), uuid)
	if err != nil {
		s.writeStoreError(w, err, "record workout", "uuid", uuid)
		return
	}
	if workout == nil {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "workout not found"})
		return
	}
	writeJSON(w, http.StatusOK, workout)
}
