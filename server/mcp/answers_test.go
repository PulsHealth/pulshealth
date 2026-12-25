package main

import (
	"bytes"
	"context"
	"fmt"
	"net/http"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/modelcontextprotocol/go-sdk/mcp"
)

// What the answers carry beyond the rows: names, periods, figures, gaps.

func TestResolveTypes(t *testing.T) {
	f := newFakeAPI(t)
	f.respond("/v1/catalog/types", http.StatusOK, map[string]any{"types": []CatalogType{
		{Identifier: "HKQuantityTypeIdentifierStepCount"},
		{Identifier: "HKQuantityTypeIdentifierRunningPower"},
		{Identifier: "HKQuantityTypeIdentifierDietaryIron"},
	}})
	s := f.service(t, "UTC")
	ctx := context.Background()

	got, err := s.resolveTypes(ctx, s.api, []string{"HKQuantityTypeIdentifierUnheardOf", "steps", "Resting Heart Rate" /* not in the catalog */})
	if err == nil {
		t.Errorf("resting heart rate, which this person has no data for, resolved to %v", got)
	}
	for in, want := range map[string]string{
		"steps":         "HKQuantityTypeIdentifierStepCount",
		"StepCount":     "HKQuantityTypeIdentifierStepCount",
		"step_count":    "HKQuantityTypeIdentifierStepCount",
		"running power": "HKQuantityTypeIdentifierRunningPower",
		"weight":        "HKQuantityTypeIdentifierBodyMass",
		"blood pressure": "HKQuantityTypeIdentifierBloodPressureSystolic," +
			"HKQuantityTypeIdentifierBloodPressureDiastolic",
	} {
		got, err := s.resolveTypes(ctx, s.api, []string{in})
		if err != nil || strings.Join(got, ",") != want {
			t.Errorf("%q = %v, %v; want %s", in, got, err, want)
		}
	}
	_, err = s.resolveTypes(ctx, s.api, []string{"iron"})
	wantToolError(t, err, `"iron"`, "HKQuantityTypeIdentifierDietaryIron", "list_available_types")

	before := len(f.callsTo("/v1/catalog/types"))
	if _, err := s.resolveTypes(ctx, s.api, []string{"HKQuantityTypeIdentifierBodyMass", "hrv"}); err != nil {
		t.Fatal(err)
	}
	if len(f.callsTo("/v1/catalog/types")) != before {
		t.Error("full identifiers and everyday names should need no lookup")
	}
}

func TestSpans(t *testing.T) {
	// 2026-09-02 is a Wednesday; weeks start on Monday and are clipped.
	got := spans("2026-09-02", "2026-09-15", groupWeek)
	want := []span{{"2026-09-02", "2026-09-06"}, {"2026-09-07", "2026-09-13"}, {"2026-09-14", "2026-09-15"}}
	if !slices.Equal(got, want) {
		t.Errorf("weeks = %v, want %v", got, want)
	}
	// A Sunday belongs to the week before it.
	if got := spans("2026-09-06", "2026-09-07", groupWeek); len(got) != 2 {
		t.Errorf("Sunday and Monday = %v, want two weeks", got)
	}
	got = spans("2025-12-31", "2026-02-01", groupMonth)
	want = []span{{"2025-12-31", "2025-12-31"}, {"2026-01-01", "2026-01-31"}, {"2026-02-01", "2026-02-01"}}
	if !slices.Equal(got, want) {
		t.Errorf("months = %v, want %v", got, want)
	}
	if got := spans("2024-02-01", "2026-01-01", groupYear); len(got) != 3 || got[1] != (span{"2025-01-01", "2025-12-31"}) {
		t.Errorf("years = %v", got)
	}
}

func daily(identifier, aggregation string, values map[string]float64) DailyMetric {
	m := DailyMetric{Identifier: identifier, Aggregation: aggregation}
	for d, v := range values {
		m.Days = append(m.Days, DailyPoint{Date: d, Value: &v})
	}
	slices.SortFunc(m.Days, func(a, b DailyPoint) int { return strings.Compare(a.Date, b.Date) })
	return m
}

func TestDailyMetricsFiguresAndGaps(t *testing.T) {
	f := newFakeAPI(t)
	f.respond("/v1/metrics/daily", http.StatusOK, map[string]any{"metrics": []DailyMetric{
		daily("HKQuantityTypeIdentifierStepCount", "sum", map[string]float64{"2026-09-04": 9000, "2026-09-05": 5000, "2026-09-07": 1000}),
		daily("HKQuantityTypeIdentifierHeartRate", "average", map[string]float64{"2026-09-04": 60, "2026-09-05": 70}),
	}})
	s := f.service(t, "Europe/Berlin") // today is 2026-09-07

	call := func(in dailyInput) dailyOutput {
		t.Helper()
		in.Types = []string{"steps", "heart rate", "sleep"}
		f.respond("/v1/catalog/types", http.StatusOK, map[string]any{"types": []CatalogType{{Identifier: "HKQuantityTypeIdentifierHeartRate"}}})
		var out dailyOutput
		res, _, err := s.getDailyMetrics(context.Background(), nil, in)
		resultJSON(t, res, err, &out)
		return out
	}

	out := call(dailyInput{StartDate: "2026-09-04", EndDate: "2026-09-10"})
	steps, hr := out.Metrics[0], out.Metrics[1]
	if out.GroupBy != "day" || len(steps.Days) != 3 || steps.Periods != nil {
		t.Errorf("a week by default = %+v", out)
	}
	if steps.Summary.Total == nil || *steps.Summary.Total != 15000 || *steps.Summary.Average != 5000 ||
		*steps.Summary.Max != (datedValue{"2026-09-04", 9000}) || *steps.Summary.Min != (datedValue{"2026-09-07", 1000}) {
		t.Errorf("steps summary = %+v", steps.Summary)
	}
	// Days that have not happened are not missing.
	if steps.Summary.DaysWithoutData != 1 || !slices.Equal(steps.Summary.MissingDates, []string{"2026-09-06"}) {
		t.Errorf("steps gaps = %+v", steps.Summary.gaps)
	}
	if hr.Summary.Total != nil {
		t.Error("heart rate has a total: averages must not be added up")
	}
	if out.PartialDate != "2026-09-07" {
		t.Errorf("partial_date = %q", out.PartialDate)
	}
	if len(out.Hints) != 1 || !strings.Contains(out.Hints[0], "get_sleep") {
		t.Errorf("hints = %v, want get_sleep for sleep", out.Hints)
	}

	out = call(dailyInput{StartDate: "2026-08-31", EndDate: "2026-09-07", GroupBy: "Week"})
	if p := out.Metrics[0].Periods; len(p) != 2 || out.Metrics[0].Days != nil || *p[0].Total != 14000 || p[0].DaysWithData != 2 || p[1].StartDate != "2026-09-07" {
		t.Errorf("by week = %+v", p)
	}
	if out = call(dailyInput{StartDate: "2026-01-01", EndDate: "2026-09-07"}); out.GroupBy != "week" {
		t.Errorf("a long range is grouped by %q, want week", out.GroupBy)
	}
	if g := out.Metrics[0].Summary.gaps; g.DaysWithoutData != 247 || g.MissingDates != nil {
		t.Errorf("long gaps = %+v, want a count only", g)
	}
	_, _, err := s.getDailyMetrics(context.Background(), nil, dailyInput{Types: []string{"steps"}, StartDate: "2026-09-04", EndDate: "2026-09-05", GroupBy: "quarter"})
	wantToolError(t, err, "quarter", "day, week or month")
}

func TestSleepSummaryIgnoresNaps(t *testing.T) {
	night := func(date string, asleep, deep float64) SleepNight {
		n := SleepNight{Date: date, AsleepMinutes: asleep}
		if deep > 0 {
			n.Stages.Deep, n.Stages.Core = deep, asleep-deep
		}
		return n
	}
	f := newFakeAPI(t)
	f.respond("/v1/sleep/daily", http.StatusOK, map[string]any{"nights": []SleepNight{
		night("2026-09-04", 400, 60), night("2026-09-04", 30, 0), // and a nap
		night("2026-09-05", 480, 0), // no stages recorded
	}})
	s := f.service(t, "Europe/Berlin")
	var out sleepOutput
	res, _, err := s.getSleep(context.Background(), nil, sleepInput{StartDate: "2026-09-04", EndDate: "2026-09-06"})
	resultJSON(t, res, err, &out)
	if len(out.Nights) != 3 {
		t.Errorf("the nap should stay a row: %+v", out.Nights)
	}
	sum := out.Summary
	if sum.Nights != 2 || *sum.AvgAsleepMin != 440 || *sum.AvgDeepMin != 60 || sum.Shortest.Date != "2026-09-04" || sum.Longest.Date != "2026-09-05" {
		t.Errorf("summary = %+v", sum)
	}
	if !slices.Equal(sum.MissingDates, []string{"2026-09-06"}) {
		t.Errorf("missing = %v", sum.MissingDates)
	}
	if strings.Contains(textOf(t, res), "in_bed_min") {
		t.Error("in_bed_min reported as 0 although nothing recorded it")
	}
	res, _, err = s.getSleep(context.Background(), nil, sleepInput{StartDate: "2026-09-04", EndDate: "2026-09-06", GroupBy: "month"})
	out = sleepOutput{}
	resultJSON(t, res, err, &out)
	if len(out.Periods) != 1 || out.Nights != nil || *out.Periods[0].AvgAsleepMin != 440 {
		t.Errorf("by month = %+v", out)
	}
}

func TestSummarizeRings(t *testing.T) {
	p := func(v float64) *float64 { return &v }
	minutes := 2
	got := summarizeRings([]ActivityDay{
		{MoveKcal: p(500), MoveGoalKcal: p(500), ExerciseMin: p(30), ExerciseGoalMin: p(30), StandHours: p(12), StandGoalHours: p(12)},
		{MoveKcal: p(499), MoveGoalKcal: p(500), ExerciseMin: p(45), ExerciseGoalMin: p(30)},
		{MoveMode: &minutes, MoveTimeMin: p(60), MoveTimeGoalMin: p(60)},
		{MoveKcal: p(0), MoveGoalKcal: p(0)}, // no goal is not a closed ring
	})
	if got.DaysWithData != 4 || got.MoveClosed != 2 || got.ExerciseClosed != 2 || got.StandClosed != 1 || got.AllClosed != 1 {
		t.Errorf("summary = %+v", got)
	}
}

func TestGetWorkoutTotals(t *testing.T) {
	p := func(v float64) *float64 { return &v }
	w := func(id, activity, day string, seconds, metres float64) WorkoutSummary {
		at, err := time.Parse(time.RFC3339, day+"T08:00:00Z")
		if err != nil {
			t.Fatal(err)
		}
		out := WorkoutSummary{UUID: id, ActivityType: activity, Start: at.UnixMilli(), DurationS: p(seconds)}
		if metres > 0 {
			out.DistanceM = p(metres)
		}
		return out
	}
	f := newFakeAPI(t)
	f.respond("/v1/workouts", http.StatusOK, WorkoutsPage{Workouts: []WorkoutSummary{
		w("c", "yoga", "2026-09-05", 1800, 0),
		w("b", "running", "2026-09-01", 3000, 10000),
		w("a", "running", "2026-07-10", 1500, 5000),
	}})
	s := f.service(t, "Europe/Berlin")
	var out workoutTotalsOutput
	res, _, err := s.getWorkoutTotals(context.Background(), nil, workoutTotalsInput{GroupBy: "month"})
	resultJSON(t, res, err, &out)
	if out.StartDate != "2026-07-10" || out.EndDate != "2026-09-07" || out.Total.Workouts != 3 || out.Total.DistanceM != 15000 || out.Total.PaceSPerKm != nil {
		t.Errorf("total = %+v", out)
	}
	run := out.ByActivity[0]
	if run.ActivityType != "running" || run.Workouts != 2 || *run.PaceSPerKm != 300 || run.Longest.UUID != "b" || run.Longest.Date != "2026-09-01" {
		t.Errorf("running = %+v", run)
	}
	// August stays, with nothing in it.
	if len(out.Periods) != 3 || out.Periods[1].Workouts != 0 || out.Periods[2].Workouts != 2 {
		t.Errorf("periods = %+v", out.Periods)
	}
	if _, _, err := s.getWorkoutTotals(context.Background(), nil, workoutTotalsInput{ActivityType: "Strength Training"}); err != nil {
		t.Fatal(err)
	}
	if got := f.lastQuery(t, "/v1/workouts").Get("activityType"); got != "strength_training" {
		t.Errorf("activityType = %q", got)
	}
	_, _, err = s.getWorkoutTotals(context.Background(), nil, workoutTotalsInput{GroupBy: "day"})
	wantToolError(t, err, "week, month or year")
}

func TestClinicalTools(t *testing.T) {
	str := func(s string) *string { return &s }
	f := newFakeAPI(t)
	s := f.service(t, "Europe/Berlin")
	in := rangeInput{StartDate: "2026-09-01", EndDate: "2026-09-07"}
	ctx := context.Background()

	// An API from before the endpoints: an old server, not "no ECGs".
	for _, call := range []func(context.Context, *mcp.CallToolRequest, rangeInput) (*mcp.CallToolResult, any, error){s.getECGs, s.getMedications} {
		_, _, err := call(ctx, nil, in)
		wantToolError(t, err, "too old", "update the server")
	}

	at := fixedNow.UnixMilli()
	f.respond("/v1/ecg", http.StatusOK, map[string]any{"entries": []ECGEntry{{Timestamp: at, Classification: str("sinusRhythm")}}})
	var ecgs ecgsOutput
	res, _, err := s.getECGs(ctx, nil, in)
	resultJSON(t, res, err, &ecgs)
	if len(ecgs.Recordings) != 1 || *ecgs.Recordings[0].Classification != "sinusRhythm" || ecgs.Recordings[0].Timestamp != "2026-09-07T10:00:00+02:00" {
		t.Errorf("ecgs = %+v", ecgs)
	}

	doses := make([]MedicationDose, maxListedDoses+5)
	for i := range doses {
		doses[i] = MedicationDose{Timestamp: at, Medication: str("Vitamin D"), Status: str("taken")}
	}
	doses[0].Status = str("skipped") // the oldest is counted, not listed
	f.respond("/v1/medications", http.StatusOK, map[string]any{"doses": doses})
	var meds medicationsOutput
	res, _, err = s.getMedications(ctx, nil, in)
	resultJSON(t, res, err, &meds)
	if len(meds.Doses) != maxListedDoses || meds.DosesOmitted != 5 || meds.Doses[0].Status != "taken" {
		t.Errorf("listed %d, omitted %d", len(meds.Doses), meds.DosesOmitted)
	}
	if st := meds.ByMedication[0].Statuses; st["taken"] != maxListedDoses+4 || st["skipped"] != 1 {
		t.Errorf("counts = %v, want every dose", st)
	}
}

func TestSamplesPointAtTheRightTool(t *testing.T) {
	f := newFakeAPI(t)
	s := f.service(t, "UTC")
	in := samplesInput{StartDate: "2026-09-06", EndDate: "2026-09-06"}
	for name, want := range map[string]string{"workouts": "get_workout_totals", "ecg": "get_ecgs", "blood pressure": "one at a time"} {
		in.Type = name
		_, _, err := s.getSamples(context.Background(), nil, in)
		wantToolError(t, err, want)
	}
}

func TestCheck(t *testing.T) {
	f := newFakeAPI(t)
	env := map[string]string{"PULS_API_URL": f.client(t).BaseURL(), "PULS_API_TOKEN": f.token}
	run := func() (int, string) {
		var out bytes.Buffer
		code := runCheck(func(k string) string { return env[k] }, &out)
		if strings.Contains(out.String(), f.token) {
			t.Errorf("the token was printed: %s", out.String())
		}
		return code, out.String()
	}
	f.respond("/healthz", http.StatusOK, map[string]bool{"ok": true})
	f.respond("/v1/users", http.StatusOK, fixtureUsers)
	f.respond("/v1/catalog/types", http.StatusOK, fixtureCatalog)
	if code, out := run(); code != 0 || !strings.Contains(out, "Ready") {
		t.Errorf("a working server = %d\n%s", code, out)
	}
	f.respond("/v1/catalog/types", http.StatusOK, map[string]any{"types": []CatalogType{}})
	if code, out := run(); code != 0 || !strings.Contains(out, "no data yet") || !strings.Contains(out, "Ready") {
		t.Errorf("an empty server = %d\n%s", code, out)
	}
	f.respond("/v1/users", http.StatusUnauthorized, map[string]string{"error": "unauthorized"})
	if code, out := run(); code != 1 || !strings.Contains(out, "refused the token") {
		t.Errorf("a wrong token = %d\n%s", code, out)
	}
	env["PULS_API_URL"] = "http://127.0.0.1:1"
	if code, out := run(); code != 1 || !strings.Contains(out, "not answering") {
		t.Errorf("no API = %d\n%s", code, out)
	}
	delete(env, "PULS_API_TOKEN")
	if code, out := run(); code != 1 || !strings.Contains(out, "PULS_API_TOKEN") {
		t.Errorf("no token = %d\n%s", code, out)
	}
}

// Tool definitions are sent with every conversation, whether health comes up
// or not. This is a budget, not a measurement: raise it knowingly.
func TestToolDefinitionsStaySmall(t *testing.T) {
	const budget = 24_000
	s := newFakeAPI(t).service(t, "UTC")
	res, err := connectInMemory(t, s).ListTools(context.Background(), nil)
	if err != nil {
		t.Fatal(err)
	}
	total := 0
	for _, tool := range res.Tools {
		if len(tool.Description) > 900 {
			t.Errorf("%s: description is %d characters", tool.Name, len(tool.Description))
		}
		if tool.Title == "" {
			t.Errorf("%s has no title", tool.Name)
		}
		total += len(tool.Description) + len(fmt.Sprint(tool.InputSchema))
	}
	if total > budget {
		t.Errorf("tool definitions are %d characters, over %d", total, budget)
	}
	t.Logf("tool definitions: %d characters", total)
}
