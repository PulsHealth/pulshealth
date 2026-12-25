package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// What Android and other platforms sent (docs/protocol/records.md), apart from
// the Apple endpoints: the readings of one metric, the records they came in,
// and the platform's own daily totals. Records deleted at the source appear in
// none of them. Like /v1/samples, nothing here removes the overlap between two
// apps or devices that recorded the same minutes.

// ReadingMetric is one metric the user has data in.
type ReadingMetric struct {
	Metric string  `json:"metric"`
	Name   string  `json:"name"`
	Kind   string  `json:"kind"`
	Unit   *string `json:"unit"`
	// How a day of it is summarised: a sum of steps, a mean of heart rates.
	Daily string `json:"daily"`
	First int64  `json:"first"`
	Last  int64  `json:"last"`
	// The newest reading.
	LatestValue float64 `json:"latestValue"`
	LatestState *string `json:"latestState,omitempty"`

	id     int32
	states map[float64]string
}

// RecordSource is what wrote a record.
type RecordSource struct {
	Platform     string  `json:"platform"`
	App          *string `json:"app"`
	DeviceType   *string `json:"deviceType"`
	Manufacturer *string `json:"manufacturer"`
	Model        *string `json:"model"`
}

type Reading struct {
	Start  int64        `json:"start"`
	End    int64        `json:"end"`
	Value  float64      `json:"value"`
	State  *string      `json:"state,omitempty"`
	Record string       `json:"record"`
	Source RecordSource `json:"source"`
}

type ReadingsPage struct {
	Metric     string    `json:"metric"`
	Unit       *string   `json:"unit"`
	Readings   []Reading `json:"readings"`
	NextOffset int       `json:"nextOffset"`
}

// Record is one item as the platform has it, without its readings.
type Record struct {
	UUID  string `json:"uuid"`
	Type  string `json:"type"`
	Start int64  `json:"start"`
	End   int64  `json:"end"`
	// Seconds east of UTC where it was recorded; null when the source gave none.
	StartOffset *int32 `json:"startOffset"`
	EndOffset   *int32 `json:"endOffset"`
	// How often the source changed it, counting from 1.
	Revision int32           `json:"revision"`
	Method   *string         `json:"method"`
	Source   RecordSource    `json:"source"`
	HasRoute bool            `json:"hasRoute"`
	Detail   json.RawMessage `json:"detail"`
	// Fields this server doesn't know yet, as [field, start, end, value].
	Unmapped json.RawMessage `json:"unmapped"`
}

type RecordsPage struct {
	Records    []Record `json:"records"`
	NextOffset int      `json:"nextOffset"`
}

type RecordReading struct {
	Metric string  `json:"metric"`
	Unit   *string `json:"unit"`
	Start  int64   `json:"start"`
	End    int64   `json:"end"`
	Value  float64 `json:"value"`
	State  *string `json:"state,omitempty"`
}

type RecordPoint struct {
	Timestamp          int64    `json:"timestamp"`
	Latitude           float64  `json:"latitude"`
	Longitude          float64  `json:"longitude"`
	Altitude           *float32 `json:"altitude"`
	HorizontalAccuracy *float32 `json:"horizontalAccuracy"`
	VerticalAccuracy   *float32 `json:"verticalAccuracy"`
}

type RecordDetail struct {
	Record
	Readings []RecordReading `json:"readings"`
	Route    []RecordPoint   `json:"route"`
}

// PlatformTotal is a platform's own total for one local day, with the overlap
// between devices already removed by it.
type PlatformTotal struct {
	Date   string   `json:"date"`
	Type   string   `json:"type"`
	Field  string   `json:"field"`
	Metric *string  `json:"metric"`
	Unit   *string  `json:"unit"`
	Value  *float64 `json:"value"`
	// The app installation that sent it. Two phones have a total each, and
	// those must not be added up.
	Installation string `json:"installation"`
	TimeZone     string `json:"timeZone"`
	Platform     string `json:"platform"`
}

// PlatformAggregate is a value the phone worked out for a stretch of time, such
// as an hour or a month.
type PlatformAggregate struct {
	Type          string  `json:"type"`
	Field         string  `json:"field"`
	Metric        *string `json:"metric"`
	Func          string  `json:"func"`
	IntervalValue int32   `json:"intervalValue"`
	IntervalUnit  string  `json:"intervalUnit"`
	Start         int64   `json:"start"`
	End           int64   `json:"end"`
	// The local day it begins on, in TimeZone.
	Date  string  `json:"date"`
	Value float64 `json:"value"`
	// "s" for a duration, else the metric's.
	Unit         *string `json:"unit"`
	Installation string  `json:"installation"`
	TimeZone     string  `json:"timeZone"`
	Platform     string  `json:"platform"`
}

type PlatformAggregatesPage struct {
	Aggregates []PlatformAggregate `json:"aggregates"`
	NextOffset int                 `json:"nextOffset"`
}

type RecordFilters struct {
	// Empty means every type.
	Type          string
	Start, End    time.Time
	Limit, Offset int
}

const sourceColumns = `ds.platform, nullif(s.app_id, ''), nullif(d.type, ''), nullif(d.manufacturer, ''), nullif(d.model, '')`

const sourceJoins = `
	JOIN data_streams s ON s.stream_id = r.stream_id
	JOIN data_stores ds ON ds.store_id = s.store_id
	LEFT JOIN data_devices d ON d.device_id = s.device_id`

func (s *RecordSource) dest() []any {
	return []any{&s.Platform, &s.App, &s.DeviceType, &s.Manufacturer, &s.Model}
}

// ReadingMetrics lists the metrics the user has readings in, or days that the
// phone worked out.
func (st *Store) ReadingMetrics(ctx context.Context, userID string) ([]ReadingMetric, error) {
	rows, err := st.pool.Query(ctx, `
		SELECT m.metric_id, m.key, m.name, m.kind, m.unit, m.daily_rule, m.states, r.first_ts, r.last_ts, r.latest
		FROM record_metrics($1) r JOIN metrics m USING (metric_id)
		ORDER BY m.metric_id`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]ReadingMetric, 0)
	for rows.Next() {
		var m ReadingMetric
		var states map[string]float64
		var first, last time.Time
		if err := rows.Scan(&m.id, &m.Metric, &m.Name, &m.Kind, &m.Unit, &m.Daily, &states, &first, &last, &m.LatestValue); err != nil {
			return nil, err
		}
		m.First, m.Last, m.states = first.UnixMilli(), last.UnixMilli(), invertStates(states)
		m.LatestState = stateName(m.states, m.LatestValue)
		out = append(out, m)
	}
	return out, rows.Err()
}

func invertStates(states map[string]float64) map[float64]string {
	if states == nil {
		return nil
	}
	out := make(map[float64]string, len(states))
	for name, value := range states {
		out[value] = name
	}
	return out
}

func stateName(states map[float64]string, value float64) *string {
	if name, ok := states[value]; ok {
		return &name
	}
	return nil
}

// ReadingMetric resolves a metric's key, so that a wrong one is a 400 before
// an export has written anything.
func (st *Store) ReadingMetric(ctx context.Context, key string) (ReadingMetric, error) {
	m := ReadingMetric{Metric: key}
	var states map[string]float64
	err := st.pool.QueryRow(ctx, `SELECT metric_id, name, kind, unit, daily_rule, states FROM metrics WHERE key = $1`, key).
		Scan(&m.id, &m.Name, &m.Kind, &m.Unit, &m.Daily, &states)
	if errors.Is(err, pgx.ErrNoRows) {
		return m, badRequestf("unknown metric %q (see /v1/readings/metrics)", key)
	}
	m.states = invertStates(states)
	return m, err
}

// StreamReadings calls fn once per reading that starts in [f.Start, f.End).
func (st *Store) StreamReadings(ctx context.Context, userID string, m ReadingMetric, f RecordFilters, fn func(Reading) error) error {
	rows, err := st.pool.Query(ctx, `
		SELECT r.start_ts, r.end_ts, r.value, c.record_uuid::text, `+sourceColumns+`
		FROM readings r
		JOIN records c ON c.record_id = r.record_id`+sourceJoins+`
		WHERE r.user_id = $1 AND r.metric_id = $2 AND r.start_ts >= $3 AND r.start_ts < $4
		ORDER BY r.start_ts, r.record_id, r.seq
		LIMIT $5 OFFSET $6`, userID, m.id, f.Start, f.End, nullableLimit(f.Limit), f.Offset)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var r Reading
		var start, end time.Time
		if err := rows.Scan(append([]any{&start, &end, &r.Value, &r.Record}, r.Source.dest()...)...); err != nil {
			return err
		}
		r.Start, r.End, r.State = start.UnixMilli(), end.UnixMilli(), stateName(m.states, r.Value)
		if err := fn(r); err != nil {
			return err
		}
	}
	return rows.Err()
}

const recordColumns = `r.record_uuid::text, e.name, r.start_ts, r.end_ts, r.start_offset_s, r.end_offset_s, r.revision, r.method,
	EXISTS (SELECT 1 FROM record_routes p WHERE p.record_id = r.record_id), r.detail, r.unmapped, ` + sourceColumns

const recordTables = `
	FROM records r
	JOIN external_types e ON e.external_type_id = r.external_type_id` + sourceJoins

func scanRecord(row pgx.Row, more ...any) (Record, error) {
	var r Record
	var start, end time.Time
	dest := append([]any{&r.UUID, &r.Type, &start, &end, &r.StartOffset, &r.EndOffset, &r.Revision, &r.Method,
		&r.HasRoute, &r.Detail, &r.Unmapped}, r.Source.dest()...)
	err := row.Scan(append(dest, more...)...)
	r.Start, r.End = start.UnixMilli(), end.UnixMilli()
	return r, err
}

// StreamRecords calls fn once per record that starts in [f.Start, f.End).
func (st *Store) StreamRecords(ctx context.Context, userID string, f RecordFilters, fn func(Record) error) error {
	rows, err := st.pool.Query(ctx, `SELECT `+recordColumns+recordTables+`
		WHERE r.user_id = $1 AND r.deleted_at IS NULL AND r.start_ts >= $2 AND r.start_ts < $3
		  AND ($4 = '' OR r.external_type_id IN (SELECT external_type_id FROM external_types WHERE name = $4))
		ORDER BY r.start_ts, r.record_id
		LIMIT $5 OFFSET $6`, userID, f.Start, f.End, f.Type, nullableLimit(f.Limit), f.Offset)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		r, err := scanRecord(rows)
		if err != nil {
			return err
		}
		if err := fn(r); err != nil {
			return err
		}
	}
	return rows.Err()
}

// Record returns one record with its readings and path, or nil.
func (st *Store) Record(ctx context.Context, userID, uuid string) (*RecordDetail, error) {
	var id int64
	var metricIDs []int32
	r, err := scanRecord(st.pool.QueryRow(ctx, `SELECT `+recordColumns+`, r.record_id, r.metric_ids`+recordTables+`
		WHERE r.record_uuid = $1 AND r.user_id = $2 AND r.deleted_at IS NULL`, uuid, userID), &id, &metricIDs)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	out := &RecordDetail{Record: r, Readings: make([]RecordReading, 0)}

	// The metrics and times are the record's own: they keep the scan to the
	// compressed batches it is in.
	rows, err := st.pool.Query(ctx, `
		SELECT m.key, m.unit, m.states, x.start_ts, x.end_ts, x.value
		FROM readings x JOIN metrics m USING (metric_id)
		WHERE x.user_id = $1 AND x.metric_id = ANY ($2) AND x.start_ts >= $3 AND x.start_ts <= $4 AND x.record_id = $5
		ORDER BY x.start_ts, x.seq`, userID, metricIDs, time.UnixMilli(r.Start), time.UnixMilli(r.End+1), id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var x RecordReading
		var states map[string]float64
		var start, end time.Time
		if err := rows.Scan(&x.Metric, &x.Unit, &states, &start, &end, &x.Value); err != nil {
			return nil, err
		}
		x.Start, x.End, x.State = start.UnixMilli(), end.UnixMilli(), stateName(invertStates(states), x.Value)
		out.Readings = append(out.Readings, x)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	if !r.HasRoute {
		return out, nil
	}
	points, err := st.pool.Query(ctx, `
		SELECT p.ts, p.lat, p.lon, p.alt, p.h, p.v
		FROM record_routes r, unnest(r.ts, r.lat, r.lon, r.altitude_m, r.h_acc_m, r.v_acc_m)
			WITH ORDINALITY AS p(ts, lat, lon, alt, h, v, n)
		WHERE r.record_id = $1 ORDER BY p.n`, id)
	if err != nil {
		return nil, err
	}
	defer points.Close()
	for points.Next() {
		var p RecordPoint
		var ts time.Time
		if err := points.Scan(&ts, &p.Latitude, &p.Longitude, &p.Altitude, &p.HorizontalAccuracy, &p.VerticalAccuracy); err != nil {
			return nil, err
		}
		p.Timestamp = ts.UnixMilli()
		out.Route = append(out.Route, p)
	}
	return out, points.Err()
}

// PlatformTotals returns the totals of the days from start's to end's in the
// user's calendar. A total that the source cleared is left out.
func (st *Store) PlatformTotals(ctx context.Context, userID string, start, end time.Time) ([]PlatformTotal, error) {
	rows, err := st.pool.Query(ctx, `
		SELECT t.day::text, e.name, t.field, m.key, m.unit, t.value, t.installation_id, t.time_zone, ds.platform
		FROM platform_totals t
		JOIN external_types e USING (external_type_id)
		JOIN data_stores ds ON ds.store_id = t.store_id
		LEFT JOIN metrics m USING (metric_id)
		WHERE t.user_id = $1 AND t.value IS NOT NULL
		  AND t.day >= ($2::timestamptz AT TIME ZONE puls_user_time_zone($1))::date
		  AND t.day <= (($3::timestamptz - interval '1 microsecond') AT TIME ZONE puls_user_time_zone($1))::date
		ORDER BY t.day, e.name, t.field, t.installation_id`, userID, start, end)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]PlatformTotal, 0)
	for rows.Next() {
		var t PlatformTotal
		if err := rows.Scan(&t.Date, &t.Type, &t.Field, &t.Metric, &t.Unit, &t.Value, &t.Installation, &t.TimeZone, &t.Platform); err != nil {
			return nil, err
		}
		out = append(out, t)
	}
	return out, rows.Err()
}

// PlatformAggregates returns those that begin in [f.Start, f.End).
func (st *Store) PlatformAggregates(ctx context.Context, userID string, f RecordFilters) ([]PlatformAggregate, error) {
	rows, err := st.pool.Query(ctx, `
		SELECT e.name, a.field, m.key, a.func, a.interval_value, a.interval_unit, a.start_ts, a.end_ts, a.day::text,
			a.value, CASE a.func WHEN 'duration' THEN 's' ELSE m.unit END, a.installation_id, a.time_zone, ds.platform
		FROM platform_aggregates a
		JOIN external_types e USING (external_type_id)
		JOIN data_stores ds ON ds.store_id = a.store_id
		LEFT JOIN metrics m USING (metric_id)
		WHERE a.user_id = $1 AND a.value IS NOT NULL AND a.start_ts >= $2 AND a.start_ts < $3
		  AND ($4 = '' OR e.name = $4)
		ORDER BY a.start_ts, e.name, a.field, a.func, a.interval_unit, a.interval_value, a.store_id, a.installation_id
		LIMIT $5 OFFSET $6`, userID, f.Start, f.End, f.Type, nullableLimit(f.Limit), f.Offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]PlatformAggregate, 0)
	for rows.Next() {
		var a PlatformAggregate
		var start, end time.Time
		if err := rows.Scan(&a.Type, &a.Field, &a.Metric, &a.Func, &a.IntervalValue, &a.IntervalUnit, &start, &end, &a.Date,
			&a.Value, &a.Unit, &a.Installation, &a.TimeZone, &a.Platform); err != nil {
			return nil, err
		}
		a.Start, a.End = start.UnixMilli(), end.UnixMilli()
		out = append(out, a)
	}
	return out, rows.Err()
}

func (s *Server) handlePlatformAggregates(w http.ResponseWriter, r *http.Request) {
	f, err := recordRange(r, maxExportRange)
	if err == nil {
		f.Type = strings.TrimSpace(r.URL.Query().Get("type"))
		if f.Limit, f.Offset, err = parseLimitOffsetBounds(r, defaultSampleLimit, maxSampleLimit); err != nil {
			err = asBadRequest(err)
		}
	}
	var page PlatformAggregatesPage
	if err == nil {
		page.Aggregates, err = s.store.PlatformAggregates(r.Context(), s.requestUser(r), f)
	}
	if err != nil {
		s.writeStoreError(w, err, "platform aggregates")
		return
	}
	page.NextOffset = f.Offset + len(page.Aggregates)
	writeJSON(w, http.StatusOK, page)
}

func (s *Server) handleReadingMetrics(w http.ResponseWriter, r *http.Request) {
	metrics, err := s.store.ReadingMetrics(r.Context(), s.requestUser(r))
	if err != nil {
		s.writeStoreError(w, err, "reading metrics")
		return
	}
	writeJSON(w, http.StatusOK, metrics)
}

// recordRange reads start and end, at most longest apart.
func recordRange(r *http.Request, longest time.Duration) (f RecordFilters, err error) {
	if f.Start, f.End, err = parseRange(r); err != nil {
		return f, asBadRequest(err)
	}
	return f, capExportRange(f.Start, f.End, longest)
}

func (s *Server) readingsRequest(r *http.Request) (ReadingMetric, RecordFilters, error) {
	f, err := recordRange(r, maxSampleRange)
	if err != nil {
		return ReadingMetric{}, f, err
	}
	key := strings.TrimSpace(r.URL.Query().Get("metric"))
	if key == "" {
		return ReadingMetric{}, f, badRequestf("missing metric (see /v1/readings/metrics)")
	}
	m, err := s.store.ReadingMetric(r.Context(), key)
	return m, f, err
}

func (s *Server) handleReadings(w http.ResponseWriter, r *http.Request) {
	m, f, err := s.readingsRequest(r)
	if err == nil {
		if f.Limit, f.Offset, err = parseLimitOffsetBounds(r, defaultSampleLimit, maxSampleLimit); err != nil {
			err = asBadRequest(err)
		}
	}
	page := ReadingsPage{Metric: m.Metric, Unit: m.Unit, Readings: make([]Reading, 0)}
	if err == nil {
		err = s.store.StreamReadings(r.Context(), s.requestUser(r), m, f, func(x Reading) error {
			page.Readings = append(page.Readings, x)
			return nil
		})
	}
	if err != nil {
		s.writeStoreError(w, err, "readings")
		return
	}
	page.NextOffset = f.Offset + len(page.Readings)
	writeJSON(w, http.StatusOK, page)
}

func (s *Server) handleRecords(w http.ResponseWriter, r *http.Request) {
	f, err := recordRange(r, maxExportRange)
	if err == nil {
		f.Type = strings.TrimSpace(r.URL.Query().Get("type"))
		if f.Limit, f.Offset, err = parseLimitOffsetBounds(r, defaultSampleLimit, maxSampleLimit); err != nil {
			err = asBadRequest(err)
		}
	}
	page := RecordsPage{Records: make([]Record, 0)}
	if err == nil {
		err = s.store.StreamRecords(r.Context(), s.requestUser(r), f, func(x Record) error {
			page.Records = append(page.Records, x)
			return nil
		})
	}
	if err != nil {
		s.writeStoreError(w, err, "records")
		return
	}
	page.NextOffset = f.Offset + len(page.Records)
	writeJSON(w, http.StatusOK, page)
}

func (s *Server) handleRecord(w http.ResponseWriter, r *http.Request) {
	uuid := r.PathValue("uuid")
	if !isUUID(uuid) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid record uuid"})
		return
	}
	record, err := s.store.Record(r.Context(), s.requestUser(r), uuid)
	if err != nil {
		s.writeStoreError(w, err, "record", "uuid", uuid)
		return
	}
	if record == nil {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "record not found"})
		return
	}
	writeJSON(w, http.StatusOK, record)
}

func (s *Server) handlePlatformTotals(w http.ResponseWriter, r *http.Request) {
	f, err := recordRange(r, maxExportRange)
	var totals []PlatformTotal
	if err == nil {
		totals, err = s.store.PlatformTotals(r.Context(), s.requestUser(r), f.Start, f.End)
	}
	if err != nil {
		s.writeStoreError(w, err, "platform totals")
		return
	}
	writeJSON(w, http.StatusOK, totals)
}

var sourceExportColumns = []string{"platform", "app", "deviceType", "manufacturer", "model"}

func (s RecordSource) cells() []any {
	return []any{s.Platform, s.App, s.DeviceType, s.Manufacturer, s.Model}
}

func (s *Server) exportReadings(r *http.Request) (*exportDataset, error) {
	m, f, err := s.readingsRequest(r)
	if err != nil {
		return nil, err
	}
	user := s.requestUser(r)
	return &exportDataset{
		Name: "readings", StartMS: f.Start.UnixMilli(), EndMS: f.End.UnixMilli(),
		Columns: append([]string{"metric", "unit", "start", "end", "value", "state", "record"}, sourceExportColumns...),
		Rows: func(ctx context.Context, emit func([]any) error) error {
			return s.store.StreamReadings(ctx, user, m, f, func(x Reading) error {
				return emit(append([]any{m.Metric, m.Unit, x.Start, x.End, x.Value, x.State, x.Record}, x.Source.cells()...))
			})
		},
	}, nil
}

func (s *Server) exportRecords(r *http.Request) (*exportDataset, error) {
	f, err := recordRange(r, maxExportRange)
	if err != nil {
		return nil, err
	}
	f.Type = strings.TrimSpace(r.URL.Query().Get("type"))
	user := s.requestUser(r)
	return &exportDataset{
		Name: "records", StartMS: f.Start.UnixMilli(), EndMS: f.End.UnixMilli(),
		Columns: slices.Concat([]string{"uuid", "type", "start", "end", "startOffset", "endOffset", "revision", "method", "hasRoute", "detail", "unmapped"}, sourceExportColumns),
		Rows: func(ctx context.Context, emit func([]any) error) error {
			return s.store.StreamRecords(ctx, user, f, func(x Record) error {
				return emit(append([]any{x.UUID, x.Type, x.Start, x.End, x.StartOffset, x.EndOffset, x.Revision, x.Method,
					x.HasRoute, x.Detail, x.Unmapped}, x.Source.cells()...))
			})
		},
	}, nil
}
