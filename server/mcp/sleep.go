package main

import "slices"

// Figures over nights. A date can hold a night and a nap: the figures take
// the longest sleep of each date, so a nap neither counts as a night nor
// drags the average down. The nap stays visible as its own row.

type sleepStats struct {
	Nights       int         `json:"nights"`
	AvgAsleepMin *float64    `json:"average_asleep_min,omitempty"`
	AvgCoreMin   *float64    `json:"average_core_min,omitempty"`
	AvgDeepMin   *float64    `json:"average_deep_min,omitempty"`
	AvgREMMin    *float64    `json:"average_rem_min,omitempty"`
	AvgAwakeMin  *float64    `json:"average_awake_min,omitempty"`
	Shortest     *datedValue `json:"shortest,omitempty"`
	Longest      *datedValue `json:"longest,omitempty"`
}

type sleepSummary struct {
	sleepStats
	gaps
}

type sleepPeriod struct {
	StartDate string `json:"start_date"`
	EndDate   string `json:"end_date"`
	sleepStats
}

// mainNights keeps the longest sleep of each date, by date. A row with time
// in bed but no sleep is not a night slept.
func mainNights(nights []SleepNight) []SleepNight {
	best := map[string]SleepNight{}
	for _, n := range nights {
		if n.AsleepMinutes > 0 && n.AsleepMinutes > best[n.Date].AsleepMinutes {
			best[n.Date] = n
		}
	}
	out := make([]SleepNight, 0, len(best))
	for _, n := range best {
		out = append(out, n)
	}
	slices.SortFunc(out, func(a, b SleepNight) int {
		if a.Date < b.Date {
			return -1
		}
		return 1
	})
	return out
}

func sleepStatsOf(nights []SleepNight) sleepStats {
	st := sleepStats{Nights: len(nights)}
	if len(nights) == 0 {
		return st
	}
	mean := func(sum float64, n int) *float64 {
		v := round1(sum / float64(n))
		return &v
	}
	var asleep, core, deep, rem, awake float64
	staged := 0
	short, long := nights[0], nights[0]
	for _, n := range nights {
		asleep += n.AsleepMinutes
		// Stage averages are over the nights that recorded stages.
		if n.Stages.Core+n.Stages.Deep+n.Stages.REM > 0 {
			staged++
			core += n.Stages.Core
			deep += n.Stages.Deep
			rem += n.Stages.REM
			awake += n.Stages.Awake
		}
		if n.AsleepMinutes < short.AsleepMinutes {
			short = n
		}
		if n.AsleepMinutes > long.AsleepMinutes {
			long = n
		}
	}
	st.AvgAsleepMin = mean(asleep, len(nights))
	if staged > 0 {
		st.AvgCoreMin, st.AvgDeepMin = mean(core, staged), mean(deep, staged)
		st.AvgREMMin, st.AvgAwakeMin = mean(rem, staged), mean(awake, staged)
	}
	st.Shortest = &datedValue{Date: short.Date, Value: round1(short.AsleepMinutes)}
	st.Longest = &datedValue{Date: long.Date, Value: round1(long.AsleepMinutes)}
	return st
}

func groupNights(nights []SleepNight, start, end, group string) []sleepPeriod {
	out := []sleepPeriod{}
	for _, sp := range spans(start, end, group) {
		var in []SleepNight
		for _, n := range nights {
			if sp.has(n.Date) {
				in = append(in, n)
			}
		}
		if len(in) > 0 {
			out = append(out, sleepPeriod{StartDate: sp.start, EndDate: sp.end, sleepStats: sleepStatsOf(in)})
		}
	}
	return out
}
