package main

import (
	"context"
	"errors"
	"fmt"
	"sort"
	"strings"

	"github.com/modelcontextprotocol/go-sdk/mcp"
)

// get_workout_totals: "how far did I run this year" without the model paging
// through every workout and adding them up.

const (
	// The product API pages at 200; this many pages is far more than anyone's
	// history and still bounds one call.
	maxTotalsPages   = 50
	maxTotalsPeriods = 120
)

type workoutTotalsInput struct {
	StartDate    string `json:"start_date,omitempty" jsonschema:"First day, inclusive, YYYY-MM-DD. Optional; omit to start at the first workout"`
	EndDate      string `json:"end_date,omitempty" jsonschema:"Last day, inclusive, YYYY-MM-DD. Optional; omit to end today"`
	ActivityType string `json:"activity_type,omitempty" jsonschema:"Only this activity, e.g. running, cycling, strength_training. Optional; omit for all"`
	GroupBy      string `json:"group_by,omitempty" jsonschema:"Also give the totals per week, month or year. Optional"`
	User         string `json:"user,omitempty" jsonschema:"A user_id from list_users. Optional; omit for the default person"`
}

type workoutSums struct {
	Workouts   int     `json:"workouts"`
	DurationS  float64 `json:"duration_s"`
	DistanceM  float64 `json:"distance_m,omitempty"`
	EnergyKcal float64 `json:"energy_kcal,omitempty"`
	// Only for one activity, over the workouts that recorded a distance.
	PaceSPerKm *float64 `json:"average_pace_s_per_km,omitempty"`

	paceS, paceM float64
}

func (t *workoutSums) add(w WorkoutSummary) {
	t.Workouts++
	duration, distance := deref(w.DurationS), deref(w.DistanceM)
	t.DurationS += duration
	t.DistanceM += distance
	t.EnergyKcal += deref(w.EnergyKcal)
	if duration > 0 && distance > 0 {
		t.paceS += duration
		t.paceM += distance
	}
}

func (t workoutSums) rounded(withPace bool) workoutSums {
	t.DurationS, t.DistanceM, t.EnergyKcal = round1(t.DurationS), round1(t.DistanceM), round1(t.EnergyKcal)
	if withPace && t.paceM > 0 {
		pace := round1(t.paceS / (t.paceM / 1000))
		t.PaceSPerKm = &pace
	}
	return t
}

type activitySums struct {
	ActivityType string `json:"activity_type"`
	workoutSums
	Longest *workoutRef `json:"longest,omitempty"`
}

// workoutRef points at one workout, for get_workout.
type workoutRef struct {
	UUID      string   `json:"uuid"`
	Date      string   `json:"date"`
	DurationS *float64 `json:"duration_s,omitempty"`
	DistanceM *float64 `json:"distance_m,omitempty"`
}

type workoutPeriod struct {
	StartDate string `json:"start_date"`
	EndDate   string `json:"end_date"`
	workoutSums
}

type workoutTotalsOutput struct {
	UserID     string          `json:"user_id,omitempty"`
	TimeZone   string          `json:"time_zone"`
	StartDate  string          `json:"start_date,omitempty"`
	EndDate    string          `json:"end_date"`
	Total      workoutSums     `json:"total"`
	ByActivity []activitySums  `json:"by_activity"`
	GroupBy    string          `json:"group_by,omitempty"`
	Periods    []workoutPeriod `json:"periods,omitempty"`
}

func deref(v *float64) float64 {
	if v == nil {
		return 0
	}
	return *v
}

// longer orders workouts by distance where both have one, else by time.
func longer(a, b WorkoutSummary) bool {
	if da, db := deref(a.DistanceM), deref(b.DistanceM); da != db {
		return da > db
	}
	return deref(a.DurationS) > deref(b.DurationS)
}

func (s *service) getWorkoutTotals(ctx context.Context, req *mcp.CallToolRequest, in workoutTotalsInput) (*mcp.CallToolResult, any, error) {
	s = s.forContext(ctx)
	group := strings.ToLower(strings.TrimSpace(in.GroupBy))
	switch group {
	case "", groupWeek, groupMonth, groupYear:
	default:
		return nil, nil, fmt.Errorf("group_by %q is not week, month or year", in.GroupBy)
	}
	f := WorkoutFilters{Limit: maxWorkoutLimit, ActivityType: activityName(in.ActivityType)}
	start, end, err := s.workoutRange(in.StartDate, in.EndDate, &f)
	if err != nil {
		return nil, nil, err
	}
	api, userID, err := s.scope(req, in.User)
	if err != nil {
		return nil, nil, err
	}
	workouts, err := api.AllWorkouts(ctx, f)
	if err != nil {
		return nil, nil, err
	}

	loc := s.location()
	day := func(w WorkoutSummary) string { return formatInstant(w.Start, loc)[:len(dateLayout)] }
	if start == "" && len(workouts) > 0 {
		start = day(workouts[len(workouts)-1]) // newest first
	}
	if end == "" {
		end = s.localNow().Format(dateLayout)
	}
	out := workoutTotalsOutput{UserID: userID, TimeZone: loc.String(), StartDate: start, EndDate: end, GroupBy: group}

	var total workoutSums
	sums := map[string]*workoutSums{}
	longest := map[string]WorkoutSummary{}
	for _, w := range workouts {
		total.add(w)
		t := sums[w.ActivityType]
		if t == nil {
			t = &workoutSums{}
			sums[w.ActivityType] = t
			longest[w.ActivityType] = w
		}
		t.add(w)
		if longer(w, longest[w.ActivityType]) {
			longest[w.ActivityType] = w
		}
	}
	oneActivity := len(sums) == 1
	out.Total = total.rounded(oneActivity)
	out.ByActivity = make([]activitySums, 0, len(sums))
	for name, t := range sums {
		l := longest[name]
		out.ByActivity = append(out.ByActivity, activitySums{
			ActivityType: name,
			workoutSums:  t.rounded(true),
			Longest:      &workoutRef{UUID: l.UUID, Date: day(l), DurationS: round4Ptr(l.DurationS), DistanceM: round4Ptr(l.DistanceM)},
		})
	}
	sort.Slice(out.ByActivity, func(i, j int) bool {
		a, b := out.ByActivity[i], out.ByActivity[j]
		if a.Workouts != b.Workouts {
			return a.Workouts > b.Workouts
		}
		return a.ActivityType < b.ActivityType
	})

	if group != "" && start != "" {
		cut := spans(start, end, group)
		if len(cut) > maxTotalsPeriods {
			return nil, nil, fmt.Errorf("%s to %s is %d %ss; at most %d — use a longer group_by or a shorter range", start, end, len(cut), group, maxTotalsPeriods)
		}
		for _, sp := range cut {
			var t workoutSums
			for _, w := range workouts {
				if sp.has(day(w)) {
					t.add(w)
				}
			}
			// A period with no workouts stays, as a zero: nothing was
			// recorded, which for workouts is the answer.
			out.Periods = append(out.Periods, workoutPeriod{StartDate: sp.start, EndDate: sp.end, workoutSums: t.rounded(oneActivity)})
		}
	}
	return jsonResult(out)
}

// activityName accepts "Strength Training" for strength_training.
func activityName(raw string) string {
	return strings.Join(strings.FieldsFunc(strings.ToLower(raw), func(r rune) bool {
		return r == ' ' || r == '-' || r == '_'
	}), "_")
}

// workoutRange parses the optional inclusive days into f and returns them
// normalised ("" where omitted).
func (s *service) workoutRange(startDate, endDate string, f *WorkoutFilters) (start, end string, err error) {
	if startDate != "" {
		t, err := parseDate(startDate, "start_date", s.location())
		if err != nil {
			return "", "", err
		}
		ms := t.UnixMilli()
		f.StartMS, start = &ms, t.Format(dateLayout)
	}
	if endDate != "" {
		t, err := parseDate(endDate, "end_date", s.location())
		if err != nil {
			return "", "", err
		}
		ms := dayAfter(t).UnixMilli()
		f.EndMS, end = &ms, t.Format(dateLayout)
	}
	if start != "" && end != "" && end < start {
		return "", "", fmt.Errorf("end_date %s is before start_date %s", end, start)
	}
	return start, end, nil
}

// AllWorkouts follows GET /v1/workouts to its end, newest first.
func (c *APIClient) AllWorkouts(ctx context.Context, f WorkoutFilters) ([]WorkoutSummary, error) {
	var all []WorkoutSummary
	seen := map[string]bool{}
	for range maxTotalsPages {
		page, err := c.Workouts(ctx, f)
		if err != nil {
			return nil, err
		}
		for _, w := range page.Workouts {
			// A sync between two pages shifts the offsets: count each once.
			if !seen[w.UUID] {
				seen[w.UUID] = true
				all = append(all, w)
			}
		}
		if len(page.Workouts) < f.Limit {
			return all, nil
		}
		f.Offset += len(page.Workouts)
	}
	return nil, errors.New("too many workouts for one call; ask for a shorter date range")
}
