package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"math/rand/v2"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

type recordResult struct {
	Added            int              `json:"added"`
	Revised          int              `json:"revised"`
	Unchanged        int              `json:"unchanged"`
	Stale            int              `json:"stale"`
	Deleted          int              `json:"deleted"`
	UnknownDeletions int              `json:"unknownDeletions"`
	Routes           int              `json:"routes"`
	Totals           int              `json:"totals"`
	Aggregates       int              `json:"aggregates"`
	Readings         int              `json:"readings"`
	Rejected         []rejectedRecord `json:"rejected"`
}

type metricMapping struct {
	metricID int32
	scale    float64
	states   map[string]float64
}

// mappedReading is a reading in its metric's unit, ready for the table.
type mappedReading struct {
	metricID   int32
	seq        int32
	start, end time.Time
	value      float64
}

type mappedRecord struct {
	*incomingRecord
	uuid       string
	hash       []byte
	start, end time.Time
	modified   *time.Time
	streamID   int32
	typeID     int32
	readings   []mappedReading
	metricIDs  []int32
	unmapped   []recordReading
}

type storedRecord struct {
	id           int64
	hash         []byte
	modified     *time.Time
	deletedAt    *time.Time
	end          *time.Time
	installation string
}

// recordTime is epoch milliseconds to the nearest microsecond, so that a whole
// millisecond is read back as sent. msToTime cuts instead, which only Apple's
// rows need: 300 ms would be stored as 299.999.
func recordTime(ms float64) time.Time {
	return time.UnixMicro(int64(math.Round(ms * 1000))).UTC()
}

// recordUUID names a record by what identifies it at the source, so the same
// record has the same UUID after a restore and on every server. The user is in
// it: Health Connect derives some IDs from an app's own key, and two people can
// share those.
func recordUUID(userID string, store recordStoreKey, externalID string) string {
	name, _ := json.Marshal([]string{"puls-record", strings.ToLower(userID), store.Platform, store.Arrival, store.Instance, externalID})
	sum := sha256.Sum256(name)
	b := sum[:16]
	b[6] = b[6]&0x0f | 0x80 // version 8: made our own way
	b[8] = b[8]&0x3f | 0x80
	s := hex.EncodeToString(b)
	return s[:8] + "-" + s[8:12] + "-" + s[12:16] + "-" + s[16:20] + "-" + s[20:]
}

// contentHash covers what a record says, not when it was last written: some
// apps rewrite records without changing them.
func contentHash(r *incomingRecord) ([]byte, error) {
	c := *r
	c.Modified, c.ClientVersion = nil, nil
	data, err := json.Marshal(c) // map keys come out sorted
	if err != nil {
		return nil, err
	}
	sum := sha256.Sum256(data)
	return sum[:], nil
}

// StoreRecords applies one upload in one transaction, and again if it loses a
// race with another (see InsertBatch).
func (st *Store) StoreRecords(ctx context.Context, u *recordUpload, bodyBytes int64) (json.RawMessage, error) {
	for attempt := 0; ; attempt++ {
		result, err := st.storeRecordsOnce(ctx, u, bodyBytes)
		if err == nil || attempt >= maxInsertRetries || !isRetryableTxError(err) {
			return result, err
		}
		select {
		case <-ctx.Done():
			return nil, err
		case <-time.After(time.Duration(50<<attempt+rand.IntN(50)) * time.Millisecond):
		}
	}
}

func (st *Store) storeRecordsOnce(ctx context.Context, u *recordUpload, bodyBytes int64) (json.RawMessage, error) {
	tx, err := st.pool.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)
	if _, err := tx.Exec(ctx, `SET LOCAL timescaledb.max_tuples_decompressed_per_dml_transaction = 0`); err != nil {
		return nil, fmt.Errorf("set decompression limit: %w", err)
	}
	if err := lockUploader(ctx, tx, u); err != nil {
		return nil, err
	}

	// The lock on the store makes its uploads run in turn, so nothing below
	// has to expect a record appearing under it.
	h := &u.Header
	storeKey := []any{u.UserID, h.Store.Platform, h.Store.Arrival, h.Store.Instance}
	if _, err := tx.Exec(ctx, `
		INSERT INTO data_stores (user_id, platform, arrival, instance_key)
		SELECT $1::uuid, $2::text, $3::text, $4::text
		WHERE NOT EXISTS (SELECT 1 FROM data_stores
			WHERE user_id = $1::uuid AND platform = $2 AND arrival = $3 AND instance_key = $4)
		ON CONFLICT DO NOTHING`, storeKey...); err != nil {
		return nil, fmt.Errorf("ensure store: %w", err)
	}
	var storeID int32
	if err := tx.QueryRow(ctx, `SELECT store_id FROM data_stores
		WHERE user_id = $1 AND platform = $2 AND arrival = $3 AND instance_key = $4 FOR UPDATE`,
		storeKey...).Scan(&storeID); err != nil {
		return nil, fmt.Errorf("lock store: %w", err)
	}

	var tokenID any
	if u.DeviceTokenID != 0 {
		tokenID = u.DeviceTokenID
	}
	tag, err := tx.Exec(ctx, `
		INSERT INTO record_uploads (upload_id, user_id, store_id, installation_id, device_token_id, reason, client_version, bytes)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8) ON CONFLICT (upload_id) DO NOTHING`,
		h.UploadID, u.UserID, storeID, h.DeviceID, tokenID, h.Reason, h.ClientVersion, bodyBytes)
	if err != nil {
		return nil, fmt.Errorf("reserve upload: %w", err)
	}
	if tag.RowsAffected() == 0 {
		var earlier json.RawMessage
		err := tx.QueryRow(ctx, `SELECT result FROM record_uploads WHERE upload_id = $1 AND user_id = $2`,
			h.UploadID, u.UserID).Scan(&earlier)
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, errUploadIDTaken
		}
		return earlier, err
	}

	if err := initializeTimeZone(ctx, tx, u.UserID, h.TimeZoneID); err != nil {
		return nil, err
	}

	res := recordResult{Rejected: slices.Clone(u.Rejected)}
	if res.Rejected == nil {
		res.Rejected = []rejectedRecord{}
	}
	mapped, typeIDs, mappings, err := prepareRecords(ctx, tx, u, storeID, &res)
	if err != nil {
		return nil, err
	}
	if err := writeRecords(ctx, tx, u, storeID, mapped, &res); err != nil {
		return nil, err
	}
	if err := writeRecordRoutes(ctx, tx, u, &res); err != nil {
		return nil, err
	}
	if err := writePlatformTotals(ctx, tx, u, storeID, typeIDs, mappings, &res); err != nil {
		return nil, err
	}
	if err := deleteRecords(ctx, tx, u, &res); err != nil {
		return nil, err
	}
	if err := writePlatformAggregates(ctx, tx, u, storeID, typeIDs, mappings, &res); err != nil {
		return nil, err
	}
	if err := applyRecordProfile(ctx, tx, u); err != nil {
		return nil, err
	}

	answer, err := json.Marshal(res)
	if err != nil {
		return nil, err
	}
	if _, err := tx.Exec(ctx, `UPDATE record_uploads SET result = $2 WHERE upload_id = $1`, h.UploadID, string(answer)); err != nil {
		return nil, fmt.Errorf("save answer: %w", err)
	}
	return answer, tx.Commit(ctx)
}

var errUploadIDTaken = errors.New("uploadID was used by someone else")

// lockUploader holds the user, and the token if there is one, against a
// deletion while the upload is written; the same steps as insertBatchOnce.
func lockUploader(ctx context.Context, tx pgx.Tx, u *recordUpload) error {
	if u.DeviceTokenID == 0 {
		return ensureUser(ctx, tx, u.UserID)
	}
	var found bool
	if err := tx.QueryRow(ctx, `SELECT true FROM users WHERE id = $1 FOR KEY SHARE`, u.UserID).Scan(&found); err != nil {
		return fmt.Errorf("lock authenticated user: %w", err)
	}
	if u.Invited {
		if err := bindInvitation(ctx, tx, u.DeviceTokenID, u.Header.DeviceID); err != nil {
			return err
		}
	}
	if err := tx.QueryRow(ctx, `SELECT true FROM device_tokens
		WHERE id = $1 AND user_id = $2 AND status = 'active' FOR SHARE`,
		u.DeviceTokenID, u.UserID).Scan(&found); err != nil {
		return fmt.Errorf("revalidate device token: %w", err)
	}
	return nil
}

type fieldKey struct{ typ, field string }

func loadMappings(ctx context.Context, tx pgx.Tx, platform string) (map[fieldKey]metricMapping, error) {
	rows, err := tx.Query(ctx, `SELECT mm.external_type, mm.field, mm.metric_id, mm.scale, m.states
		FROM metric_mappings mm JOIN metrics m USING (metric_id) WHERE mm.platform = $1`, platform)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[fieldKey]metricMapping{}
	for rows.Next() {
		var k fieldKey
		var m metricMapping
		if err := rows.Scan(&k.typ, &k.field, &m.metricID, &m.scale, &m.states); err != nil {
			return nil, err
		}
		out[k] = m
	}
	return out, rows.Err()
}

// prepareRecords registers the types, devices and streams an upload names and
// puts every reading into its metric's unit.
func prepareRecords(ctx context.Context, tx pgx.Tx, u *recordUpload, storeID int32, res *recordResult) (
	[]*mappedRecord, map[string]int32, map[fieldKey]metricMapping, error) {
	platform := u.Header.Store.Platform
	mappings, err := loadMappings(ctx, tx, platform)
	if err != nil {
		return nil, nil, nil, fmt.Errorf("load mappings: %w", err)
	}

	var records []*mappedRecord
	types := map[string]int32{}
	for _, t := range u.Totals {
		types[t.Type] = 0
	}
	for _, a := range u.Aggregates {
		types[a.Type] = 0
	}
	for i := range u.Records {
		r, err := mapRecord(&u.Records[i], mappings)
		if err != nil {
			res.Rejected = append(res.Rejected, rejectedRecord{u.Records[i].ID, err.Error()})
			continue
		}
		r.uuid = recordUUID(u.UserID, u.Header.Store, r.ID)
		types[r.Type] = 0
		records = append(records, r)
	}
	if err := ensureExternalTypes(ctx, tx, platform, types); err != nil {
		return nil, nil, nil, fmt.Errorf("ensure types: %w", err)
	}

	type streamKey struct {
		app    string
		device recordDevice
		known  bool
	}
	streams := map[streamKey]int32{}
	for _, r := range records {
		key := streamKey{app: r.App}
		if r.Device != nil {
			key.device, key.known = *r.Device, true
		}
		id, ok := streams[key]
		if !ok {
			if id, err = ensureStream(ctx, tx, u.UserID, storeID, r.App, r.Device); err != nil {
				return nil, nil, nil, fmt.Errorf("ensure stream: %w", err)
			}
			streams[key] = id
		}
		r.streamID, r.typeID = id, types[r.Type]
	}
	return records, types, mappings, nil
}

func mapRecord(in *incomingRecord, mappings map[fieldKey]metricMapping) (*mappedRecord, error) {
	hash, err := contentHash(in)
	if err != nil {
		return nil, err
	}
	r := &mappedRecord{incomingRecord: in, hash: hash, start: recordTime(*in.Start), end: recordTime(*in.End), metricIDs: []int32{}}
	if in.Modified != nil {
		t := recordTime(*in.Modified)
		r.modified = &t
	}
	for i, x := range in.Readings {
		m, ok := mappings[fieldKey{in.Type, x.Field}]
		if !ok {
			r.unmapped = append(r.unmapped, x)
			continue
		}
		out := mappedReading{metricID: m.metricID, seq: int32(i), start: recordTime(x.Start), end: recordTime(x.End)}
		switch {
		case m.states != nil:
			v, known := m.states[x.State]
			if x.Number != nil || !known {
				return nil, fmt.Errorf("reading %d: %q is not a state of %s", i+1, x.State, x.Field)
			}
			out.value = v
		case x.Number == nil:
			return nil, fmt.Errorf("reading %d: %s needs a number", i+1, x.Field)
		default:
			out.value = *x.Number * m.scale
		}
		r.readings = append(r.readings, out)
		if !slices.Contains(r.metricIDs, m.metricID) {
			r.metricIDs = append(r.metricIDs, m.metricID)
		}
	}
	return r, nil
}

func ensureExternalTypes(ctx context.Context, tx pgx.Tx, platform string, types map[string]int32) error {
	names := make([]string, 0, len(types))
	for name := range types {
		names = append(names, name)
	}
	slices.Sort(names)
	if _, err := tx.Exec(ctx, `
		INSERT INTO external_types (platform, name)
		SELECT $1::text, v.name FROM unnest($2::text[]) AS v(name)
		WHERE NOT EXISTS (SELECT 1 FROM external_types e WHERE e.platform = $1::text AND e.name = v.name)
		ON CONFLICT DO NOTHING`, platform, names); err != nil {
		return err
	}
	rows, err := tx.Query(ctx, `SELECT name, external_type_id FROM external_types WHERE platform = $1 AND name = ANY ($2)`, platform, names)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var name string
		var id int32
		if err := rows.Scan(&name, &id); err != nil {
			return err
		}
		types[name] = id
	}
	return rows.Err()
}

func ensureStream(ctx context.Context, tx pgx.Tx, userID string, storeID int32, app string, device *recordDevice) (int32, error) {
	var deviceID *int32
	if device != nil {
		args := []any{userID, device.Type, device.Manufacturer, device.Model}
		if err := tx.QueryRow(ctx, `
			WITH found AS (SELECT device_id FROM data_devices
				WHERE user_id = $1::uuid AND type = $2 AND manufacturer = $3 AND model = $4),
			made AS (INSERT INTO data_devices (user_id, type, manufacturer, model)
				SELECT $1::uuid, $2, $3, $4 WHERE NOT EXISTS (SELECT 1 FROM found)
				ON CONFLICT DO NOTHING RETURNING device_id)
			SELECT device_id FROM found UNION ALL SELECT device_id FROM made`, args...).Scan(&deviceID); err != nil {
			return 0, err
		}
	}
	var id int32
	err := tx.QueryRow(ctx, `
		WITH found AS (SELECT stream_id FROM data_streams
			WHERE store_id = $2 AND app_id = $3 AND device_id IS NOT DISTINCT FROM $4::integer),
		made AS (INSERT INTO data_streams (user_id, store_id, app_id, device_id)
			SELECT $1::uuid, $2, $3, $4::integer WHERE NOT EXISTS (SELECT 1 FROM found)
			RETURNING stream_id)
		SELECT stream_id FROM found UNION ALL SELECT stream_id FROM made`,
		userID, storeID, app, deviceID).Scan(&id)
	return id, err
}

func loadStored(ctx context.Context, tx pgx.Tx, uuids []string) (map[string]storedRecord, error) {
	rows, err := tx.Query(ctx, `SELECT record_uuid::text, record_id, content_hash, source_modified, deleted_at, installation_id
		FROM records WHERE record_uuid = ANY ($1::uuid[])`, uuids)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[string]storedRecord{}
	for rows.Next() {
		var uuid string
		var s storedRecord
		if err := rows.Scan(&uuid, &s.id, &s.hash, &s.modified, &s.deletedAt, &s.installation); err != nil {
			return nil, err
		}
		out[uuid] = s
	}
	return out, rows.Err()
}

func writeRecords(ctx context.Context, tx pgx.Tx, u *recordUpload, storeID int32, records []*mappedRecord, res *recordResult) error {
	uuids := make([]string, len(records))
	for i, r := range records {
		uuids[i] = r.uuid
	}
	stored, err := loadStored(ctx, tx, uuids)
	if err != nil {
		return fmt.Errorf("load records: %w", err)
	}

	var live []int64 // records whose old readings go
	batch := &pgx.Batch{}
	written := make([]*mappedRecord, 0, len(records))
	for _, r := range records {
		old, exists := stored[r.uuid]
		if exists {
			older := old.modified != nil && r.modified != nil && r.modified.Before(*old.modified)
			newer := r.modified != nil && (old.modified == nil || r.modified.After(*old.modified))
			switch {
			case older, old.deletedAt != nil && !newer:
				res.Stale++
				continue
			case old.deletedAt == nil && bytes.Equal(old.hash, r.hash):
				res.Unchanged++
				if newer {
					batch.Queue(`UPDATE records SET source_modified = $2, client_version = $3 WHERE record_id = $1`,
						old.id, r.modified, r.ClientVersion)
				}
				if old.installation != u.Header.DeviceID {
					batch.Queue(`UPDATE records SET installation_id = $2 WHERE record_id = $1`, old.id, u.Header.DeviceID)
				}
				continue
			}
			if old.deletedAt == nil {
				live = append(live, old.id)
			}
			res.Revised++
		} else {
			res.Added++
		}
		written = append(written, r)
	}

	if err := dropReadings(ctx, tx, u.UserID, live); err != nil {
		return err
	}

	ids := map[string]int64{}
	for _, r := range written {
		var detail, unmapped any
		if len(r.Detail) > 0 {
			detail = r.Detail
		}
		if len(r.unmapped) > 0 {
			unmapped = r.unmapped
		}
		batch.Queue(`
			INSERT INTO records (record_uuid, start_ts, end_ts, source_modified, client_version, user_id, store_id,
				stream_id, external_type_id, start_offset_s, end_offset_s, method, external_id, client_id,
				content_hash, metric_ids, detail, unmapped, installation_id)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19)
			ON CONFLICT (record_uuid) DO UPDATE SET
				start_ts = excluded.start_ts, end_ts = excluded.end_ts, source_modified = excluded.source_modified,
				client_version = excluded.client_version, stream_id = excluded.stream_id,
				external_type_id = excluded.external_type_id, start_offset_s = excluded.start_offset_s,
				end_offset_s = excluded.end_offset_s, method = excluded.method, client_id = excluded.client_id,
				content_hash = excluded.content_hash, metric_ids = excluded.metric_ids, detail = excluded.detail,
				unmapped = excluded.unmapped, installation_id = excluded.installation_id, received_at = now(), deleted_at = NULL,
				revision = records.revision + 1
			RETURNING record_id`,
			r.uuid, r.start, r.end, r.modified, r.ClientVersion, u.UserID, storeID, r.streamID, r.typeID,
			r.StartOffset, r.EndOffset, r.Method, r.ID, r.ClientID, r.hash, r.metricIDs, detail, unmapped,
			u.Header.DeviceID,
		).QueryRow(func(row pgx.Row) error {
			var id int64
			err := row.Scan(&id)
			ids[r.uuid] = id
			return err
		})
	}
	if batch.Len() > 0 {
		if err := tx.SendBatch(ctx, batch).Close(); err != nil {
			return fmt.Errorf("write records: %w", err)
		}
	}

	var rows [][]any
	for _, r := range written {
		for _, x := range r.readings {
			rows = append(rows, []any{u.UserID, x.metricID, r.streamID, ids[r.uuid], x.seq, x.start, x.end, x.value})
		}
	}
	res.Readings = len(rows)
	return insertReadings(ctx, tx, rows)
}

func insertReadings(ctx context.Context, tx pgx.Tx, rows [][]any) error {
	if len(rows) == 0 {
		return nil
	}
	_, err := tx.CopyFrom(ctx, pgx.Identifier{"readings"},
		[]string{"user_id", "metric_id", "stream_id", "record_id", "seq", "start_ts", "end_ts", "value"},
		pgx.CopyFromRows(rows))
	if err != nil {
		return fmt.Errorf("insert readings: %w", err)
	}
	return nil
}

// recordSpan is what a statement on readings needs to open only the compressed
// batches one record is in.
type recordSpan struct {
	id         int64
	metricIDs  []int32
	start, end time.Time
}

func loadSpans(ctx context.Context, tx pgx.Tx, ids []int64) ([]recordSpan, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	rows, err := tx.Query(ctx, `SELECT record_id, metric_ids, start_ts, end_ts FROM records
		WHERE record_id = ANY ($1) AND deleted_at IS NULL ORDER BY record_id`, ids)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []recordSpan
	for rows.Next() {
		var s recordSpan
		if err := rows.Scan(&s.id, &s.metricIDs, &s.start, &s.end); err != nil {
			return nil, err
		}
		out = append(out, s)
	}
	return out, rows.Err()
}

func dropReadings(ctx context.Context, tx pgx.Tx, userID string, ids []int64) error {
	spans, err := loadSpans(ctx, tx, ids)
	if err != nil {
		return fmt.Errorf("load spans: %w", err)
	}
	batch := &pgx.Batch{}
	for _, s := range spans {
		for _, metric := range s.metricIDs {
			batch.Queue(`DELETE FROM readings WHERE user_id = $1 AND metric_id = $2
				AND start_ts >= $3 AND start_ts <= $4 AND record_id = $5`, userID, metric, s.start, s.end, s.id)
		}
	}
	return sendExecMode(ctx, tx, batch, "drop readings")
}

func sendExecMode(ctx context.Context, tx pgx.Tx, batch *pgx.Batch, what string) error {
	for _, q := range batch.QueuedQueries {
		args := append([]any{pgx.QueryExecModeExec}, q.Arguments...)
		if _, err := tx.Exec(ctx, q.SQL, args...); err != nil {
			return fmt.Errorf("%s: %w", what, err)
		}
	}
	return nil
}

func writeRecordRoutes(ctx context.Context, tx pgx.Tx, u *recordUpload, res *recordResult) error {
	for _, route := range u.Routes {
		n := len(route.Points)
		ts := make([]time.Time, n)
		lat, lon := make([]float64, n), make([]float64, n)
		rest := [3][]*float32{make([]*float32, n), make([]*float32, n), make([]*float32, n)}
		for i, p := range route.Points {
			ts[i], lat[i], lon[i] = recordTime(*p[0]), *p[1], *p[2]
			for j := range rest {
				if v := p[3+j]; v != nil {
					f := float32(*v)
					rest[j][i] = &f
				}
			}
		}
		tag, err := tx.Exec(ctx, `
			INSERT INTO record_routes (record_id, ts, lat, lon, altitude_m, h_acc_m, v_acc_m)
			SELECT record_id, $2, $3, $4, $5, $6, $7 FROM records
			WHERE record_uuid = $1 AND user_id = $8 AND deleted_at IS NULL
			ON CONFLICT (record_id) DO UPDATE SET ts = excluded.ts, lat = excluded.lat, lon = excluded.lon,
				altitude_m = excluded.altitude_m, h_acc_m = excluded.h_acc_m, v_acc_m = excluded.v_acc_m,
				received_at = now()`,
			recordUUID(u.UserID, u.Header.Store, route.ID), ts, lat, lon, rest[0], rest[1], rest[2], u.UserID)
		if err != nil {
			return fmt.Errorf("write route: %w", err)
		}
		if tag.RowsAffected() == 0 {
			res.Rejected = append(res.Rejected, rejectedRecord{route.ID, "route for a record that is not here"})
			continue
		}
		res.Routes++
	}
	return nil
}

func writePlatformTotals(ctx context.Context, tx pgx.Tx, u *recordUpload, storeID int32,
	types map[string]int32, mappings map[fieldKey]metricMapping, res *recordResult) error {
	batch := &pgx.Batch{}
	for _, t := range u.Totals {
		var metric *int32
		value := t.Value
		if m, ok := mappings[fieldKey{t.Type, t.Field}]; ok && m.states == nil {
			metric = &m.metricID
			if value != nil {
				v := *value * m.scale
				value = &v
			}
		}
		batch.Queue(`
			INSERT INTO platform_totals (user_id, store_id, installation_id, external_type_id, field, metric_id, day, time_zone, value)
			VALUES ($1, $2, $3, $4, $5, $6, $7::text::date, $8, $9)
			ON CONFLICT (user_id, external_type_id, field, day, store_id, installation_id) DO UPDATE SET
				metric_id = excluded.metric_id, time_zone = excluded.time_zone, value = excluded.value, updated_at = now()`,
			u.UserID, storeID, u.Header.DeviceID, types[t.Type], t.Field, metric, t.Date, u.Header.TimeZoneID, value)
	}
	if batch.Len() == 0 {
		return nil
	}
	res.Totals = batch.Len()
	if err := tx.SendBatch(ctx, batch).Close(); err != nil {
		return fmt.Errorf("write totals: %w", err)
	}
	return nil
}

func writePlatformAggregates(ctx context.Context, tx pgx.Tx, u *recordUpload, storeID int32,
	types map[string]int32, mappings map[fieldKey]metricMapping, res *recordResult) error {
	batch := &pgx.Batch{}
	for _, a := range u.Aggregates {
		var metric *int32
		value := a.Value
		if m, ok := mappings[fieldKey{a.Type, a.Field}]; ok && m.states == nil {
			metric = &m.metricID
			if value != nil && a.Func != "duration" {
				v := *value * m.scale
				value = &v
			}
		}
		// The two unique indexes of 052: a day is known by its date, an hour
		// by its moment.
		key := "day, store_id, installation_id) WHERE interval_unit IN ('day', 'week', 'month')"
		if a.byTime() {
			key = "start_ts, store_id, installation_id) WHERE interval_unit IN ('minute', 'hour')"
		}
		batch.Queue(`
			INSERT INTO platform_aggregates (user_id, store_id, installation_id, external_type_id, field, metric_id,
				func, interval_value, interval_unit, start_ts, end_ts, day, time_zone, value)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12::text::date, $13, $14)
			ON CONFLICT (user_id, external_type_id, field, func, interval_unit, interval_value, `+key+`
			DO UPDATE SET metric_id = excluded.metric_id, start_ts = excluded.start_ts, end_ts = excluded.end_ts,
				day = excluded.day, time_zone = excluded.time_zone, value = excluded.value, updated_at = now()`,
			u.UserID, storeID, u.Header.DeviceID, types[a.Type], a.Field, metric,
			a.Func, a.IntervalValue, a.IntervalUnit, recordTime(*a.Start), recordTime(*a.End), a.day, u.Header.TimeZoneID, value)
	}
	if batch.Len() == 0 {
		return nil
	}
	res.Aggregates = batch.Len()
	if err := tx.SendBatch(ctx, batch).Close(); err != nil {
		return fmt.Errorf("write aggregates: %w", err)
	}
	return nil
}

// applyRecordProfile changes only what differs from this platform's last
// profile. The person's profile in users may come from an iPhone, and an empty
// Android one must not clear it.
func applyRecordProfile(ctx context.Context, tx pgx.Tx, u *recordUpload) error {
	p := u.Profile
	if p == nil {
		return nil
	}
	args := []any{u.UserID, u.Header.Store.Platform, p.Name, p.Email, p.DateOfBirth, p.BiologicalSex}
	changed := func(column, sent string) string {
		return fmt.Sprintf(`%[1]s = CASE WHEN %[2]s IS NOT DISTINCT FROM p.%[1]s THEN u.%[1]s
			WHEN %[2]s IS NOT NULL THEN %[2]s
			WHEN u.%[1]s IS NOT DISTINCT FROM p.%[1]s THEN NULL ELSE u.%[1]s END`, column, sent)
	}
	if _, err := tx.Exec(ctx, `UPDATE users u SET updated_at = now(), `+
		changed("name", "$3::text")+", "+changed("email", "$4::text")+", "+
		changed("dob", "$5::text::date")+", "+changed("biological_sex", "$6::text")+`
		FROM (SELECT 1) one LEFT JOIN platform_profiles p ON p.user_id = $1 AND p.platform = $2
		WHERE u.id = $1 AND (p.name, p.email, p.dob, p.biological_sex)
			IS DISTINCT FROM ($3::text, $4::text, $5::text::date, $6::text)`, args...); err != nil {
		return fmt.Errorf("apply profile: %w", err)
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO platform_profiles (user_id, platform, name, email, dob, biological_sex)
		VALUES ($1, $2, $3, $4, $5::text::date, $6)
		ON CONFLICT (user_id, platform) DO UPDATE SET name = excluded.name, email = excluded.email,
			dob = excluded.dob, biological_sex = excluded.biological_sex, updated_at = now()`, args...); err != nil {
		return fmt.Errorf("save profile: %w", err)
	}
	return nil
}

// deleteRecords removes what the source deleted for good, as a deletion in
// Apple Health does. The row stays with its ID and time of change, so that an
// old page sent again cannot bring the record back.
func deleteRecords(ctx context.Context, tx pgx.Tx, u *recordUpload, res *recordResult) error {
	if len(u.Deletions) == 0 {
		return nil
	}
	uuids := make([]string, len(u.Deletions))
	for i, id := range u.Deletions {
		uuids[i] = recordUUID(u.UserID, u.Header.Store, id)
	}
	stored, err := loadStored(ctx, tx, uuids)
	if err != nil {
		return fmt.Errorf("load deletions: %w", err)
	}
	res.UnknownDeletions = len(uuids) - len(stored)
	var live []int64
	for _, s := range stored {
		if s.deletedAt == nil {
			live = append(live, s.id)
		}
	}
	res.Deleted = len(live)
	if err := dropReadings(ctx, tx, u.UserID, live); err != nil {
		return err
	}
	for _, sql := range []string{
		`DELETE FROM record_routes WHERE record_id = ANY ($1)`,
		`UPDATE records SET deleted_at = now(), revision = revision + 1, start_ts = NULL, end_ts = NULL,
			start_offset_s = NULL, end_offset_s = NULL, method = NULL, client_id = NULL, client_version = NULL,
			detail = NULL, unmapped = NULL, metric_ids = '{}', content_hash = '' WHERE record_id = ANY ($1)`,
	} {
		if _, err := tx.Exec(ctx, sql, live); err != nil {
			return fmt.Errorf("delete records: %w", err)
		}
	}
	return nil
}

// RecordIDs lists the records of one type that an installation sent last and
// that start in [from, to), as [id, modified in epoch ms or null], oldest first.
func (st *Store) RecordIDs(ctx context.Context, userID, platform, typ, deviceID string, from, to time.Time) ([][2]any, error) {
	rows, err := st.pool.Query(ctx, `
		SELECT r.external_id, r.source_modified
		FROM records r JOIN data_stores s USING (store_id)
		WHERE r.user_id = $1 AND s.platform = $2 AND r.installation_id = $4 AND r.deleted_at IS NULL
			AND r.external_type_id = (SELECT external_type_id FROM external_types WHERE platform = $2 AND name = $3)
			AND r.start_ts >= $5 AND r.start_ts < $6
		ORDER BY r.start_ts, r.external_id LIMIT $7`,
		userID, platform, typ, deviceID, from, to, maxRecordIDs+1)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := [][2]any{}
	for rows.Next() {
		var id string
		var modified *time.Time
		if err := rows.Scan(&id, &modified); err != nil {
			return nil, err
		}
		if len(out) == maxRecordIDs {
			return nil, errTooManyRecordIDs
		}
		var ms any
		if modified != nil {
			ms = modified.UnixMilli()
		}
		out = append(out, [2]any{id, ms})
	}
	return out, rows.Err()
}
