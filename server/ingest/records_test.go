package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func (f *fakeStore) StoreRecords(_ context.Context, u *recordUpload, _ int64) (json.RawMessage, error) {
	if f.insertErr != nil {
		return nil, f.insertErr
	}
	return json.RawMessage(fmt.Sprintf(`{"added":%d}`, len(u.Records))), nil
}

const recUpload = "6b1c7a52-1f0e-4a3e-9d58-0f6f1d3b7a10"

// recBody builds an upload; its counts come from the lines.
func recBody(uploadID, extra string, lines ...string) string {
	n := map[string]int{}
	for _, l := range lines {
		n[l[2:strings.Index(l[2:], `"`)+2]]++
	}
	return fmt.Sprintf(`{"recordsVersion":1,"uploadID":%q,"deviceID":"phone-1","timeZoneID":"America/Los_Angeles","store":{"platform":"health_connect","arrival":"phone"}%s,"recordCount":%d,"routeCount":%d,"totalCount":%d,"deletionCount":%d}`+"\n",
		uploadID, extra, n["record"], n["route"], n["total"], n["deleted"]) + strings.Join(lines, "\n")
}

func recSteps(id string, start int64, modified int64, count string) string {
	return fmt.Sprintf(`{"record":{"id":%q,"type":"StepsRecord","start":%d,"end":%d,"modified":%d,"app":"com.example.watch","device":{"type":"watch","manufacturer":"Example","model":"W1"},"method":"automatic","readings":[["count",%d,%d,%s]]}}`,
		id, start, start+3_600_000, modified, start, start+3_600_000, count)
}

func TestParseRecords(t *testing.T) {
	const t0 = 1_760_000_000_000
	good := recSteps("a", t0, t0, "1200")
	u, err := parseRecords(strings.NewReader(recBody(recUpload, "", good,
		`{"route":{"id":"a","points":[[1760000000000,37.1,-122.1,null,5,null]]}}`,
		`{"total":{"type":"StepsRecord","field":"count","date":"2025-10-09","value":1200}}`,
		`{"deleted":{"id":"b"}}`)))
	if err != nil {
		t.Fatal(err)
	}
	if len(u.Records) != 1 || len(u.Routes) != 1 || len(u.Totals) != 1 || len(u.Deletions) != 1 || u.Header.Deletions != "keep" {
		t.Fatalf("parsed %+v", u)
	}

	// One impossible record is refused by itself.
	u, err = parseRecords(strings.NewReader(recBody(recUpload, "", good,
		`{"record":{"id":"backwards","type":"StepsRecord","start":1760000000000,"end":1750000000000,"readings":[]}}`)))
	if err != nil || len(u.Records) != 1 || len(u.Rejected) != 1 || u.Rejected[0].ID != "backwards" {
		t.Fatalf("got %+v, %v", u, err)
	}

	for name, body := range map[string]string{
		"apple data":         strings.Replace(recBody(recUpload, "", good), "health_connect", "apple_health", 1),
		"instance":           strings.Replace(recBody(recUpload, "", good), `"arrival":"phone"`, `"arrival":"phone","instance":"x"`, 1),
		"newer format":       strings.Replace(recBody(recUpload, "", good), `"recordsVersion":1`, `"recordsVersion":2`, 1),
		"deletion mode":      recBody(recUpload, `,"deletions":"maybe"`, good),
		"same id twice":      recBody(recUpload, "", good, good),
		"changed and gone":   recBody(recUpload, "", good, `{"deleted":{"id":"a"}}`),
		"too many lines":     recBody(recUpload, "", good) + "\n" + good,
		"cut short":          strings.Replace(recBody(recUpload, "", good), `"recordCount":1`, `"recordCount":2`, 1),
		"reading shape":      recBody(recUpload, "", strings.Replace(good, `"count",`, ``, 1)),
		"point without time": recBody(recUpload, "", `{"route":{"id":"a","points":[[null,1,1,null,null,null]]}}`),
		"negative count":     strings.Replace(recBody(recUpload, "", good), `"routeCount":0`, `"routeCount":-1`, 1),
	} {
		if _, err := parseRecords(strings.NewReader(body)); err == nil {
			t.Errorf("%s: accepted", name)
		}
	}
}

func TestRecordUUID(t *testing.T) {
	store := recordStoreKey{Platform: "health_connect", Arrival: "phone"}
	a := recordUUID(defaultUserID, store, "x")
	// Pinned: another value would store everyone's records a second time.
	if a != "d62af224-5a2e-8598-b913-dbb0ec309d0f" {
		t.Errorf("recordUUID = %s", a)
	}
	if !isUUID(a) || a == recordUUID("6b1c7a52-1f0e-4a3e-9d58-0f6f1d3b7a10", store, "x") {
		t.Error("two people's records must differ")
	}
}

func TestHandleRecords(t *testing.T) {
	s := newTestServer(&fakeStore{})
	for _, c := range []struct {
		token, body string
		status      int
	}{
		{"secret", recBody(recUpload, "", recSteps("a", 1_760_000_000_000, 1, "5")), http.StatusOK},
		{"secret", "{}", http.StatusBadRequest},
		{"wrong", "{}", http.StatusUnauthorized},
	} {
		r := httptest.NewRequest(http.MethodPost, "/v1/records", strings.NewReader(c.body))
		r.Header.Set("Authorization", "Bearer "+c.token)
		w := httptest.NewRecorder()
		s.routes().ServeHTTP(w, r)
		if w.Code != c.status {
			t.Errorf("%q: %d %s", c.body[:2], w.Code, w.Body)
		}
	}
}
