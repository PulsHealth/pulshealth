package main

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// The records fixture is what a sender's author copies from, so it has to hold
// every type and every field of metrics.json, with values the list knows.
func TestRecordsFixtureHasEveryTypeAndField(t *testing.T) {
	body, err := os.ReadFile(filepath.Join(fixturesDir, "records", "every-type.ndjson"))
	if err != nil {
		t.Fatal(err)
	}
	if _, errs := newValidator(t).ValidateBatch(strings.NewReader(string(body))); len(errs) > 0 {
		t.Fatal(errors.Join(errs...))
	}

	raw, err := os.ReadFile(filepath.Join(fixturesDir, "..", "metrics.json"))
	if err != nil {
		t.Fatal(err)
	}
	var list struct {
		Metrics []struct {
			Key    string
			Values map[string]int
		}
		Platforms map[string]struct {
			Types map[string]struct {
				Shape  string
				Fields map[string]struct{ Metric string }
			}
		}
	}
	if err := json.Unmarshal(raw, &list); err != nil {
		t.Fatal(err)
	}
	states := map[string]map[string]int{}
	for _, m := range list.Metrics {
		states[m.Key] = m.Values
	}

	seen := map[string]map[string]bool{}
	for _, line := range strings.Split(strings.TrimSpace(string(body)), "\n")[1:] {
		var l struct {
			Record *struct {
				Type       string
				Start, End float64
				Readings   [][4]any
			}
		}
		if err := json.Unmarshal([]byte(line), &l); err != nil {
			t.Fatal(err)
		}
		if l.Record == nil {
			continue
		}
		spec, ok := list.Platforms["health_connect"].Types[l.Record.Type]
		if !ok {
			t.Errorf("%s is not in metrics.json", l.Record.Type)
			continue
		}
		if instant := l.Record.Start == l.Record.End; instant != (spec.Shape == "instant") {
			t.Errorf("%s is %s in metrics.json", l.Record.Type, spec.Shape)
		}
		seen[l.Record.Type] = map[string]bool{}
		for _, r := range l.Record.Readings {
			field := r[0].(string)
			seen[l.Record.Type][field] = true
			values := states[spec.Fields[field].Metric]
			state, isState := r[3].(string)
			if _, known := values[state]; isState != (values != nil) || isState && !known {
				t.Errorf("%s.%s: unexpected value %v", l.Record.Type, field, r[3])
			}
		}
	}
	for name, spec := range list.Platforms["health_connect"].Types {
		if seen[name] == nil {
			t.Errorf("%s is missing", name)
		}
		for field := range spec.Fields {
			if !seen[name][field] {
				t.Errorf("%s.%s is missing", name, field)
			}
		}
	}
}

func TestRecordsUploadRejects(t *testing.T) {
	const header = `{"recordsVersion":1,"uploadID":"7e3c0000-0000-4000-8000-000000000001","deviceID":"d","store":{"platform":"health_connect","arrival":"phone"},"recordCount":1}`
	const record = `{"record":{"id":"a","type":"WeightRecord","start":1000,"end":1000,"readings":[["weight",1000,1000,71.5]]}}`
	v := newValidator(t)
	check := func(h, l string) error {
		_, errs := v.ValidateBatch(strings.NewReader(h + "\n" + l + "\n"))
		return errors.Join(errs...)
	}
	if err := check(header, record); err != nil {
		t.Fatal(err)
	}
	for name, c := range map[string][2]string{
		"another version":         {strings.Replace(header, `Version":1`, `Version":2`, 1), record},
		"Apple data":              {strings.Replace(header, "health_connect", "apple_health", 1), record},
		"an instance":             {strings.Replace(header, `"arrival"`, `"instance":"x","arrival"`, 1), record},
		"totals without a zone":   {strings.Replace(header, `"recordCount":1`, `"totalCount":1`, 1), `{"total":{"type":"StepsRecord","field":"count","date":"2025-12-24","value":1}}`},
		"a deletion for a record": {header, `{"deleted":{"id":"a"}}`},
		"a sample":                {header, `{"uuid":"a"}`},
		"end before start":        {header, strings.Replace(record, `"end":1000`, `"end":999`, 1)},
		"a reading outside":       {header, strings.Replace(record, `1000,1000,71.5`, `1000,1001,71.5`, 1)},
		"a short reading":         {header, strings.Replace(record, `,71.5`, ``, 1)},
		"an unknown method":       {header, strings.Replace(record, `"id"`, `"method":"guess","id"`, 1)},
	} {
		if check(c[0], c[1]) == nil {
			t.Errorf("%s was accepted", name)
		}
	}
}
