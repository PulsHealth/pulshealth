package main

import (
	"context"
	"fmt"
	"strings"
	"time"
)

// SummaryRecords is the summary's part about Android and other platforms. It
// stands apart: no figure mixes it with Apple data.
type SummaryRecords struct {
	Steps            *SummaryStat     `json:"steps,omitempty"`
	Distance         *SummaryStat     `json:"distance,omitempty"`
	ActiveEnergy     *SummaryStat     `json:"activeEnergy,omitempty"`
	RestingHeartRate *SummaryStat     `json:"restingHeartRate,omitempty"`
	HRVRMSSD         *SummaryStat     `json:"hrvRMSSD,omitempty"`
	Sleep            *SummarySleep    `json:"sleep,omitempty"`
	Workouts         *SummaryWorkouts `json:"workouts,omitempty"`
	Weight           *SummaryReading  `json:"weight,omitempty"`
	BodyFat          *SummaryReading  `json:"bodyFat,omitempty"`
	Coverage         SummaryCoverage  `json:"coverage"`
}

const summarySourceRecords = "readings"

// summaryRecords returns nil for someone no other platform ever sent data for.
func (st *Store) summaryRecords(ctx context.Context, userID string, start, end time.Time, lastSync *int64) (*SummaryRecords, error) {
	if lastSync == nil {
		return nil, nil
	}
	out := &SummaryRecords{Coverage: SummaryCoverage{LastSync: lastSync}}
	covered := map[string]bool{}
	for _, m := range []struct {
		key  string
		sum  bool
		stat **SummaryStat
	}{
		{"steps", true, &out.Steps}, {"distance", true, &out.Distance}, {"active_energy", true, &out.ActiveEnergy},
		{"resting_heart_rate", false, &out.RestingHeartRate}, {"hrv_rmssd", false, &out.HRVRMSSD},
	} {
		metric, err := st.ReadingMetric(ctx, m.key)
		if err != nil {
			return nil, err
		}
		days, err := st.ReadingDays(ctx, userID, []ReadingMetric{metric}, start, end)
		if err != nil {
			return nil, err
		}
		var values []float64
		for _, d := range days[0].Days {
			if d.Value != nil {
				values = append(values, *d.Value)
				covered[d.Date] = true
			}
		}
		*m.stat = newSummaryStat(derefString(metric.Unit), summarySourceRecords, values, m.sum)
	}

	nights, err := st.RecordSleep(ctx, userID, start, end)
	if err != nil {
		return nil, err
	}
	asleep := make([]SleepNight, len(nights))
	for i, n := range nights {
		asleep[i] = SleepNight{Date: n.Date, AsleepMinutes: n.AsleepMinutes}
		if n.AsleepMinutes > 0 {
			covered[n.Date] = true
		}
	}
	out.Sleep = summarizeSleep(asleep)

	workouts, err := st.RecordWorkouts(ctx, userID, RecordFilters{Start: start, End: end})
	if err != nil {
		return nil, err
	}
	if len(workouts) > 0 {
		w := &SummaryWorkouts{Count: len(workouts)}
		types := map[string]int{}
		var distance float64
		for _, x := range workouts {
			w.TotalMinutes += float64(x.End-x.Start) / 60000
			name := derefString(x.ActivityType)
			if name == "" {
				name = "workout"
			}
			types[name]++
			if x.DistanceM != nil {
				distance += *x.DistanceM
				w.TotalDistanceM = &distance
			}
			covered[time.UnixMilli(x.Start).In(start.Location()).Format(time.DateOnly)] = true
		}
		w.ByActivityType = topActivityTypes(types, summaryTopActivityTypes)
		out.Workouts = w
	}

	if out.Weight, err = st.latestReading(ctx, userID, "weight"); err == nil {
		out.BodyFat, err = st.latestReading(ctx, userID, "body_fat")
	}
	out.Coverage.DaysWithData = len(covered)
	return out, err
}

func derefString(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

func (st *Store) latestReading(ctx context.Context, userID, metric string) (*SummaryReading, error) {
	var r SummaryReading
	rows, err := st.pool.Query(ctx, `
		SELECT r.value, m.unit, (extract(epoch FROM r.start_ts) * 1000)::bigint
		FROM readings r JOIN metrics m ON m.metric_id = r.metric_id
		WHERE r.user_id = $1 AND r.metric_id = (SELECT metric_id FROM metrics WHERE key = $2)
		ORDER BY r.start_ts DESC LIMIT 1`, userID, metric)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	if !rows.Next() {
		return nil, rows.Err()
	}
	return &r, rows.Scan(&r.Value, &r.Unit, &r.Timestamp)
}

func renderSummaryRecords(b *strings.Builder, d *SummaryRecords, days int, loc *time.Location) {
	b.WriteString("\n## Android (Health Connect)\n")
	sum := func(name, unit string, scale float64, decimals int, s *SummaryStat) {
		if s != nil {
			fmt.Fprintf(b, "- %s: %s%s per day on average (%s%s in total; %s)\n", name,
				fmtNumber(s.Mean*scale, decimals), unit, fmtNumber(deref64(s.Total)*scale, decimals), unit, summaryDays(s.Days))
		}
	}
	mean := func(name, unit string, s *SummaryStat) {
		if s != nil {
			fmt.Fprintf(b, "- %s: %s %s on average (lowest day %s, highest day %s; %s)\n", name,
				fmtNumber(s.Mean, 0), unit, fmtNumber(s.Min, 0), fmtNumber(s.Max, 0), summaryDays(s.Days))
		}
	}
	sum("Steps", "", 1, 0, d.Steps)
	sum("Distance", " km", 0.001, 1, d.Distance)
	sum("Active calories", " kcal", 1, 0, d.ActiveEnergy)
	mean("Resting heart rate", "bpm", d.RestingHeartRate)
	mean("Heart rate variability (RMSSD, not comparable with Apple's SDNN)", "ms", d.HRVRMSSD)
	if s := d.Sleep; s != nil {
		fmt.Fprintf(b, "- Asleep: %s per night on average (shortest %s, longest %s; %d %s with data)\n",
			fmtMinutes(s.MeanAsleepMinutes), fmtMinutes(s.MinAsleepMinutes), fmtMinutes(s.MaxAsleepMinutes), s.Nights, plural(s.Nights, "night", "nights"))
	}
	if w := d.Workouts; w != nil {
		fmt.Fprintf(b, "- Workouts: %d, %s in total", w.Count, fmtMinutes(w.TotalMinutes))
		if w.TotalDistanceM != nil {
			fmt.Fprintf(b, ", %s km", fmtNumber(*w.TotalDistanceM/1000, 1))
		}
		parts := make([]string, 0, len(w.ByActivityType))
		for _, t := range w.ByActivityType {
			parts = append(parts, fmt.Sprintf("%s (%d)", t.ActivityType, t.Count))
		}
		fmt.Fprintf(b, "; most frequent: %s\n", strings.Join(parts, ", "))
	}
	day := func(r *SummaryReading) string { return time.UnixMilli(r.Timestamp).In(loc).Format(time.DateOnly) }
	if r := d.Weight; r != nil {
		fmt.Fprintf(b, "- Weight: %s %s (latest reading, %s)\n", fmtNumber(r.Value, 1), r.Unit, day(r))
	}
	if r := d.BodyFat; r != nil {
		fmt.Fprintf(b, "- Body fat: %s %% (latest reading, %s)\n", fmtNumber(r.Value*100, 1), day(r))
	}
	fmt.Fprintf(b, "- Last sync from Android: %s. %d of %d days have data. Each daily figure is Android's own total or comes from one app and device; "+
		"it is never added to Apple Health figures.\n", time.UnixMilli(*d.Coverage.LastSync).In(loc).Format("2006-01-02 15:04"), d.Coverage.DaysWithData, days)
}
