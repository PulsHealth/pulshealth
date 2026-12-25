package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"slices"
	"strings"
	"time"
	"unicode/utf8"
)

// The body of POST /v1/records (docs/protocol/records.md): data from Android
// and other platforms, whose records can be edited. Nothing here is shared
// with the iPhone app's batches but the time and UUID checks.

const (
	recordsVersion       = 1
	maxRecordLines       = 10_000
	maxRecordReadings    = 100_000
	maxRecordRoutePoints = 100_000
	// A route is one line whatever its length: 100,000 points of about 60 bytes.
	maxRecordLine = 8 * 1024 * 1024
	maxRecordID   = 200
	maxRecordIDs  = 50_000 // in one answer of /v1/records/ids, about 3 MB
)

type recordStoreKey struct {
	Platform string `json:"platform"`
	Arrival  string `json:"arrival"`
	Instance string `json:"instance"`
}

type recordHeader struct {
	RecordsVersion int            `json:"recordsVersion"`
	UploadID       string         `json:"uploadID"`
	DeviceID       string         `json:"deviceID"`
	ClientVersion  string         `json:"clientVersion"`
	Reason         string         `json:"reason"`
	TimeZoneID     string         `json:"timeZoneID"`
	Store          recordStoreKey `json:"store"`
	RecordCount    int            `json:"recordCount"`
	RouteCount     int            `json:"routeCount"`
	TotalCount     int            `json:"totalCount"`
	DeletionCount  int            `json:"deletionCount"`
	AggregateCount int            `json:"aggregateCount"`
	ProfileCount   int            `json:"profileCount"`
}

type recordDevice struct {
	Type         string `json:"type"`
	Manufacturer string `json:"manufacturer"`
	Model        string `json:"model"`
}

// recordReading is [field, start, end, value]. The value is a number, or the
// name of a state.
type recordReading struct {
	Field      string
	Start, End float64
	Number     *float64
	State      string
}

func (r *recordReading) UnmarshalJSON(data []byte) error {
	var parts []json.RawMessage
	if err := json.Unmarshal(data, &parts); err != nil {
		return err
	}
	if len(parts) != 4 {
		return fmt.Errorf("a reading is [field, start, end, value], got %d elements", len(parts))
	}
	var start, end *float64
	for i, target := range []any{&r.Field, &start, &end} {
		if err := json.Unmarshal(parts[i], target); err != nil {
			return err
		}
	}
	if start == nil || end == nil {
		return fmt.Errorf("a reading needs its start and end")
	}
	r.Start, r.End = *start, *end
	if bytes.HasPrefix(parts[3], []byte(`"`)) {
		return json.Unmarshal(parts[3], &r.State)
	}
	if err := json.Unmarshal(parts[3], &r.Number); err != nil {
		return err
	}
	if r.Number == nil {
		return fmt.Errorf("a reading needs a value")
	}
	return nil
}

func (r recordReading) MarshalJSON() ([]byte, error) {
	if r.Number != nil {
		return json.Marshal([]any{r.Field, r.Start, r.End, *r.Number})
	}
	return json.Marshal([]any{r.Field, r.Start, r.End, r.State})
}

type incomingRecord struct {
	ID            string          `json:"id"`
	Type          string          `json:"type"`
	Start         *float64        `json:"start"`
	End           *float64        `json:"end"`
	StartOffset   *int32          `json:"startOffset"`
	EndOffset     *int32          `json:"endOffset"`
	Modified      *float64        `json:"modified"`
	ClientID      *string         `json:"clientID"`
	ClientVersion *int64          `json:"clientVersion"`
	App           string          `json:"app"`
	Device        *recordDevice   `json:"device"`
	Method        *string         `json:"method"`
	Readings      []recordReading `json:"readings"`
	Detail        map[string]any  `json:"detail"`
}

type incomingRoute struct {
	ID     string        `json:"id"`
	Points [][6]*float64 `json:"points"`
}

type incomingTotal struct {
	Type  string   `json:"type"`
	Field string   `json:"field"`
	Date  string   `json:"date"`
	Value *float64 `json:"value"`
}

type incomingAggregate struct {
	Type          string   `json:"type"`
	Field         string   `json:"field"`
	Func          string   `json:"func"`
	IntervalValue int32    `json:"intervalValue"`
	IntervalUnit  string   `json:"intervalUnit"`
	Start         *float64 `json:"start"`
	End           *float64 `json:"end"`
	Value         *float64 `json:"value"`

	day string // the local date of Start
}

// byTime says that an aggregate is known by its moment, not by its local date.
func (a *incomingAggregate) byTime() bool {
	return a.IntervalUnit == "minute" || a.IntervalUnit == "hour"
}

type recordProfile struct {
	Name          *string `json:"name"`
	Email         *string `json:"email"`
	DateOfBirth   *string `json:"dateOfBirth"`
	BiologicalSex *string `json:"biologicalSex"`
}

type rejectedRecord struct {
	ID    string `json:"id"`
	Error string `json:"error"`
}

type recordUpload struct {
	Header     recordHeader
	Records    []incomingRecord
	Routes     []incomingRoute
	Totals     []incomingTotal
	Deletions  []string
	Aggregates []incomingAggregate
	Profile    *recordProfile
	Rejected   []rejectedRecord

	// Filled by the handler, as BatchHeader's are.
	UserID        string
	DeviceTokenID int64
	Invited       bool
}

func validText(s string, longest int) bool {
	return len(s) <= longest && utf8.ValidString(s) && !bytes.ContainsRune([]byte(s), 0)
}

func parseRecords(r io.Reader) (*recordUpload, error) {
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, scannerInitBuf), maxRecordLine)
	line, err := nextLine(sc)
	if err != nil {
		return nil, wrapParseErr(err, "header: %v", err)
	}
	var u recordUpload
	h := &u.Header
	if err := scanUnmarshal(sc, line, h); err != nil {
		return nil, wrapParseErr(err, "invalid header: %v", err)
	}
	if err := validateRecordHeader(h); err != nil {
		return nil, parseErrf("invalid header: %v", err)
	}

	// One appearance per ID, so that the order of lines never matters.
	seen := make(map[string]struct{}, h.RecordCount+h.DeletionCount)
	once := func(id string) error {
		if id == "" || !validText(id, maxRecordID) {
			return fmt.Errorf("id must be 1 to %d characters", maxRecordID)
		}
		if _, dup := seen[id]; dup {
			return fmt.Errorf("id %q appears twice", id)
		}
		seen[id] = struct{}{}
		return nil
	}

	readings := 0
	for i := range h.RecordCount {
		var l struct {
			Record *incomingRecord `json:"record"`
		}
		if err := readRecordLine(sc, &l, "record", i); err != nil {
			return nil, err
		}
		if l.Record == nil {
			return nil, parseErrf(`record %d: missing "record"`, i+1)
		}
		if err := once(l.Record.ID); err != nil {
			return nil, parseErrf("record %d: %v", i+1, err)
		}
		if readings += len(l.Record.Readings); readings > maxRecordReadings {
			return nil, parseErrf("record %d: more than %d readings", i+1, maxRecordReadings)
		}
		if err := validateRecord(l.Record); err != nil {
			u.Rejected = append(u.Rejected, rejectedRecord{l.Record.ID, err.Error()})
			continue
		}
		u.Records = append(u.Records, *l.Record)
	}

	points := 0
	routes := map[string]struct{}{}
	for i := range h.RouteCount {
		var l struct {
			Route *incomingRoute `json:"route"`
		}
		if err := readRecordLine(sc, &l, "route", i); err != nil {
			return nil, err
		}
		if l.Route == nil || l.Route.ID == "" {
			return nil, parseErrf("route %d: missing id", i+1)
		}
		if _, dup := routes[l.Route.ID]; dup {
			return nil, parseErrf("route %d: id %q appears twice", i+1, l.Route.ID)
		}
		routes[l.Route.ID] = struct{}{}
		if points += len(l.Route.Points); points > maxRecordRoutePoints {
			return nil, parseErrf("route %d: more than %d points", i+1, maxRecordRoutePoints)
		}
		for j, p := range l.Route.Points {
			if p[0] == nil || p[1] == nil || p[2] == nil || !validWireMS(*p[0]) {
				return nil, parseErrf("route %d: point %d needs a time, latitude and longitude", i+1, j+1)
			}
		}
		u.Routes = append(u.Routes, *l.Route)
	}

	totals := map[incomingTotal]struct{}{}
	for i := range h.TotalCount {
		var l struct {
			Total *incomingTotal `json:"total"`
		}
		if err := readRecordLine(sc, &l, "total", i); err != nil {
			return nil, err
		}
		t := l.Total
		if t == nil || t.Type == "" || !validText(t.Type, 200) || t.Field == "" || !validText(t.Field, 200) || !validLocalDate(t.Date) {
			return nil, parseErrf("total %d: needs a type, field and date", i+1)
		}
		key := incomingTotal{Type: t.Type, Field: t.Field, Date: t.Date}
		if _, dup := totals[key]; dup {
			return nil, parseErrf("total %d: appears twice", i+1)
		}
		totals[key] = struct{}{}
		u.Totals = append(u.Totals, *t)
	}

	for i := range h.DeletionCount {
		var l struct {
			Deleted struct {
				ID string `json:"id"`
			} `json:"deleted"`
		}
		if err := readRecordLine(sc, &l, "deletion", i); err != nil {
			return nil, err
		}
		if err := once(l.Deleted.ID); err != nil {
			return nil, parseErrf("deletion %d: %v", i+1, err)
		}
		u.Deletions = append(u.Deletions, l.Deleted.ID)
	}

	zone, err := time.LoadLocation(h.TimeZoneID)
	if err != nil {
		return nil, parseErrf("invalid timeZoneID")
	}
	type aggregateKey struct {
		typ, field, fn, unit, day string
		value                     int32
		start                     float64
	}
	aggregates := map[aggregateKey]struct{}{}
	for i := range h.AggregateCount {
		var l struct {
			Aggregate *incomingAggregate `json:"aggregate"`
		}
		if err := readRecordLine(sc, &l, "aggregate", i); err != nil {
			return nil, err
		}
		a := l.Aggregate
		if a == nil {
			return nil, parseErrf(`aggregate %d: missing "aggregate"`, i+1)
		}
		if err := validateRecordAggregate(a); err != nil {
			return nil, parseErrf("aggregate %d: %v", i+1, err)
		}
		a.day = recordTime(*a.Start).In(zone).Format(time.DateOnly)
		key := aggregateKey{typ: a.Type, field: a.Field, fn: a.Func, unit: a.IntervalUnit, value: a.IntervalValue}
		if a.byTime() {
			key.start = *a.Start
		} else {
			key.day = a.day
		}
		if _, dup := aggregates[key]; dup {
			return nil, parseErrf("aggregate %d: appears twice", i+1)
		}
		aggregates[key] = struct{}{}
		u.Aggregates = append(u.Aggregates, *a)
	}

	if h.ProfileCount == 1 {
		var l struct {
			Profile *recordProfile `json:"profile"`
		}
		if err := readRecordLine(sc, &l, "profile", 0); err != nil {
			return nil, err
		}
		if l.Profile == nil {
			return nil, parseErrf(`missing "profile"`)
		}
		if err := l.Profile.clean(); err != nil {
			return nil, parseErrf("profile: %v", err)
		}
		u.Profile = l.Profile
	}

	for sc.Scan() {
		if len(bytes.TrimSpace(sc.Bytes())) != 0 {
			return nil, parseErrf("more lines than the header declares")
		}
	}
	if err := sc.Err(); err != nil {
		return nil, wrapParseErr(err, "reading body: %v", err)
	}
	return &u, nil
}

func readRecordLine(sc *bufio.Scanner, v any, what string, i int) error {
	line, err := nextLine(sc)
	if err != nil {
		return wrapParseErr(err, "%s %d: %v", what, i+1, err)
	}
	if err := scanUnmarshal(sc, line, v); err != nil {
		return wrapParseErr(err, "%s %d: %v", what, i+1, err)
	}
	return nil
}

func validateRecordHeader(h *recordHeader) error {
	if h.RecordsVersion != recordsVersion {
		return fmt.Errorf("recordsVersion %d is not %d", h.RecordsVersion, recordsVersion)
	}
	if !isUUID(h.UploadID) {
		return fmt.Errorf("uploadID is not a UUID")
	}
	for name, s := range map[string]string{
		"deviceID": h.DeviceID, "store.platform": h.Store.Platform,
		"store.instance": h.Store.Instance, "reason": h.Reason, "clientVersion": h.ClientVersion,
	} {
		if !validText(s, 200) {
			return fmt.Errorf("invalid %s", name)
		}
	}
	if h.DeviceID == "" {
		return fmt.Errorf("missing deviceID")
	}
	switch h.Store.Platform {
	case "":
		return fmt.Errorf("missing store.platform")
	case "apple_health":
		return fmt.Errorf("apple_health data goes to /v1/batches")
	case "health_connect":
		if h.Store.Instance != "" {
			return fmt.Errorf("store.instance must be absent for health_connect")
		}
	}
	switch h.Store.Arrival {
	case "phone", "provider_api", "file":
	default:
		return fmt.Errorf("invalid store.arrival %q", h.Store.Arrival)
	}
	for _, n := range []int{h.RecordCount, h.RouteCount, h.TotalCount, h.DeletionCount, h.AggregateCount} {
		if n < 0 || n > maxRecordLines {
			return fmt.Errorf("a count must be 0 to %d", maxRecordLines)
		}
	}
	if h.ProfileCount < 0 || h.ProfileCount > 1 {
		return fmt.Errorf("profileCount must be 0 or 1")
	}
	if h.TimeZoneID == "" {
		if h.TotalCount > 0 || h.AggregateCount > 0 {
			return fmt.Errorf("totals and aggregates need timeZoneID")
		}
		return nil
	}
	if _, err := time.LoadLocation(h.TimeZoneID); err != nil || h.TimeZoneID == "Local" || len(h.TimeZoneID) > 100 {
		return fmt.Errorf("invalid timeZoneID")
	}
	return nil
}

func validateRecordAggregate(a *incomingAggregate) error {
	if a.Type == "" || !validText(a.Type, 200) || a.Field == "" || !validText(a.Field, 200) {
		return fmt.Errorf("needs a type and field")
	}
	if !validAggFunc(a.Func) {
		return fmt.Errorf("invalid func %q", a.Func)
	}
	if a.IntervalValue < 1 || !validIntervalUnit(a.IntervalUnit) {
		return fmt.Errorf("invalid interval")
	}
	if a.Start == nil || a.End == nil || !validWireMS(*a.Start) || !validWireMS(*a.End) || *a.End <= *a.Start {
		return fmt.Errorf("start and end must be epoch milliseconds, end the later")
	}
	return nil
}

// clean checks a profile and makes an empty text the same as a missing one.
func (p *recordProfile) clean() error {
	for _, field := range []**string{&p.Name, &p.Email, &p.DateOfBirth, &p.BiologicalSex} {
		if *field == nil {
			continue
		}
		s := strings.TrimSpace(**field)
		if !validText(s, 800) || utf8.RuneCountInString(s) > 200 {
			return fmt.Errorf("a value is longer than 200 characters or not text")
		}
		if *field = &s; s == "" {
			*field = nil
		}
	}
	if d := p.DateOfBirth; d != nil && (!validLocalDate(*d) || *d < "1900-01-01") {
		return fmt.Errorf("invalid dateOfBirth")
	}
	if s := p.BiologicalSex; s != nil && *s != "female" && *s != "male" && *s != "other" {
		return fmt.Errorf("invalid biologicalSex")
	}
	return nil
}

// validateRecord finds what makes one record impossible to store. It rejects
// that record, not the upload.
func validateRecord(r *incomingRecord) error {
	if r.Type == "" || !validText(r.Type, 200) {
		return fmt.Errorf("missing type")
	}
	if r.Start == nil || r.End == nil || !validWireMS(*r.Start) || !validWireMS(*r.End) {
		return fmt.Errorf("start and end must be epoch milliseconds")
	}
	if *r.End < *r.Start {
		return fmt.Errorf("end is before start")
	}
	if r.Modified != nil && !validWireMS(*r.Modified) {
		return fmt.Errorf("modified out of range")
	}
	for _, o := range []*int32{r.StartOffset, r.EndOffset} {
		if o != nil && (*o < -86400 || *o > 86400) {
			return fmt.Errorf("offset out of range")
		}
	}
	if !validText(r.App, 300) || r.ClientID != nil && !validText(*r.ClientID, 1000) {
		return fmt.Errorf("invalid app or clientID")
	}
	if d := r.Device; d != nil && !(validText(d.Type, 200) && validText(d.Manufacturer, 200) && validText(d.Model, 200)) {
		return fmt.Errorf("invalid device")
	}
	if hasNUL(r.Detail) {
		return fmt.Errorf("detail holds a zero byte")
	}
	if r.Method != nil {
		switch *r.Method {
		case "unknown", "active", "automatic", "manual":
		default:
			return fmt.Errorf("invalid method %q", *r.Method)
		}
	}
	for i, x := range r.Readings {
		if x.Field == "" || !validText(x.Field, 200) || !validText(x.State, 200) {
			return fmt.Errorf("reading %d: invalid field or value", i+1)
		}
		if x.End < x.Start || x.Start < *r.Start || x.End > *r.End {
			return fmt.Errorf("reading %d: outside the record's time", i+1)
		}
	}
	return nil
}

// hasNUL finds the one character that JSON allows and PostgreSQL does not.
func hasNUL(v any) bool {
	switch v := v.(type) {
	case string:
		return !validText(v, len(v))
	case []any:
		return slices.ContainsFunc(v, hasNUL)
	case map[string]any:
		for k, x := range v {
			if hasNUL(k) || hasNUL(x) {
				return true
			}
		}
	}
	return false
}
