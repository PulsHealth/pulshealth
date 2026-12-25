package main

import (
	"fmt"
	"strings"
	"time"
)

// Arithmetic the model should not have to do. Averages, totals, weeks and
// months over a long list of days are where an assistant gets a health
// question wrong, so the tools that return days also return the figures.

const (
	groupDay   = "day"
	groupWeek  = "week"
	groupMonth = "month"
	groupYear  = "year"

	// Without group_by, a range longer than this comes back by week: a year
	// of ten types by day is over 100 KB, more than most clients accept.
	maxDaysUngrouped = 92
	// Gaps are listed date by date up to this many, and counted beyond.
	maxListedGaps = 31
)

// parseGroupBy validates group_by for a range of days; empty picks by length.
func parseGroupBy(raw string, days int) (string, error) {
	switch g := strings.ToLower(strings.TrimSpace(raw)); g {
	case groupDay, groupWeek, groupMonth:
		return g, nil
	case "":
		if days > maxDaysUngrouped {
			return groupWeek, nil
		}
		return groupDay, nil
	}
	return "", fmt.Errorf("group_by %q is not day, week or month", raw)
}

// civil parses a YYYY-MM-DD as midnight UTC, for calendar arithmetic only.
func civil(date string) time.Time {
	t, _ := time.Parse(dateLayout, date)
	return t
}

// periodStart is the first day of the calendar week (Monday), month or year
// t is in.
func periodStart(t time.Time, group string) time.Time {
	switch group {
	case groupWeek:
		return t.AddDate(0, 0, -(int(t.Weekday())+6)%7)
	case groupMonth:
		return time.Date(t.Year(), t.Month(), 1, 0, 0, 0, 0, time.UTC)
	case groupYear:
		return time.Date(t.Year(), 1, 1, 0, 0, 0, 0, time.UTC)
	}
	return t
}

func nextPeriod(t time.Time, group string) time.Time {
	switch group {
	case groupWeek:
		return t.AddDate(0, 0, 7)
	case groupMonth:
		return t.AddDate(0, 1, 0)
	case groupYear:
		return t.AddDate(1, 0, 0)
	}
	return t.AddDate(0, 0, 1)
}

// span is one period of a range, clipped to it, both ends inclusive.
type span struct{ start, end string }

// spans cuts start..end into calendar periods. ISO dates order as text, so
// membership is a string comparison.
func spans(start, end, group string) []span {
	var out []span
	last := civil(end)
	for p := periodStart(civil(start), group); !p.After(last); p = nextPeriod(p, group) {
		s := span{p.Format(dateLayout), nextPeriod(p, group).AddDate(0, 0, -1).Format(dateLayout)}
		if s.start < start {
			s.start = start
		}
		if s.end > end {
			s.end = end
		}
		out = append(out, s)
	}
	return out
}

func (s span) has(date string) bool { return date >= s.start && date <= s.end }

// datedValue is one day's figure, and how the extremes are reported.
type datedValue struct {
	Date  string  `json:"date"`
	Value float64 `json:"value"`
}

// dayStats are the figures of a set of days. Average is per day with data;
// Total is set only where adding days up means something.
type dayStats struct {
	DaysWithData int         `json:"days_with_data"`
	Average      *float64    `json:"average,omitempty"`
	Total        *float64    `json:"total,omitempty"`
	Min          *datedValue `json:"min,omitempty"`
	Max          *datedValue `json:"max,omitempty"`
}

func statsOf(days []datedValue, additive bool) dayStats {
	st := dayStats{DaysWithData: len(days)}
	if len(days) == 0 {
		return st
	}
	sum, lo, hi := 0.0, days[0], days[0]
	for _, d := range days {
		sum += d.Value
		if d.Value < lo.Value {
			lo = d
		}
		if d.Value > hi.Value {
			hi = d
		}
	}
	avg := round4(sum / float64(len(days)))
	lo.Value, hi.Value = round4(lo.Value), round4(hi.Value)
	st.Average, st.Min, st.Max = &avg, &lo, &hi
	if additive {
		total := round4(sum)
		st.Total = &total
	}
	return st
}

type periodStats struct {
	StartDate string `json:"start_date"`
	EndDate   string `json:"end_date"`
	dayStats
}

// groupDays is the stats of each period of start..end that has data.
func groupDays(days []datedValue, start, end, group string, additive bool) []periodStats {
	out := []periodStats{}
	for _, sp := range spans(start, end, group) {
		var in []datedValue
		for _, d := range days {
			if sp.has(d.Date) {
				in = append(in, d)
			}
		}
		if len(in) > 0 {
			out = append(out, periodStats{StartDate: sp.start, EndDate: sp.end, dayStats: statsOf(in, additive)})
		}
	}
	return out
}

// gaps are the days of a range, up to today, that nothing was recorded on.
type gaps struct {
	DaysWithoutData int      `json:"days_without_data"`
	MissingDates    []string `json:"missing_dates,omitempty"`
}

func gapsIn(start, end, today string, have map[string]bool) gaps {
	if end > today {
		end = today
	}
	var missing []string
	for t, last := civil(start), civil(end); !t.After(last); t = t.AddDate(0, 0, 1) {
		if d := t.Format(dateLayout); !have[d] {
			missing = append(missing, d)
		}
	}
	g := gaps{DaysWithoutData: len(missing)}
	if len(missing) <= maxListedGaps {
		g.MissingDates = missing
	}
	return g
}

// partialToday is today's date when the range reaches it: that day's figures
// are still growing. Empty otherwise.
func partialToday(end, today string) string {
	if end >= today {
		return today
	}
	return ""
}

func round1(v float64) float64 {
	return float64(int64(v*10+0.5)) / 10
}
