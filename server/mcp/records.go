package main

import (
	"context"
	"errors"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/modelcontextprotocol/go-sdk/mcp"
)

// Data from Android and other platforms. It has tools of its own because it is
// stored apart from Apple Health, with other names and other rules, and because
// someone may have either without the other.

func (s *service) addRecordTools(server *mcp.Server) {
	mcp.AddTool(server, readOnlyTool("list_android_data", "Android: available data", descListAndroidData), s.listAndroidData)
	mcp.AddTool(server, readOnlyTool("get_android_daily", "Android: daily values", descGetAndroidDaily), s.getAndroidDaily)
	mcp.AddTool(server, readOnlyTool("get_android_sleep", "Android: sleep", descGetAndroidSleep), s.getAndroidSleep)
	mcp.AddTool(server, readOnlyTool("list_android_workouts", "Android: workouts", descListAndroidWorkouts), s.listAndroidWorkouts)
	mcp.AddTool(server, readOnlyTool("get_android_workout", "Android: workout detail", descGetAndroidWorkout), s.getAndroidWorkout)
	mcp.AddTool(server, readOnlyTool("get_android_readings", "Android: raw readings", descGetAndroidReadings), s.getAndroidReadings)
}

const descListAndroidData = `Lists every metric this person has from Android (Health Connect): its key such as steps, heart_rate, hrv_rmssd or weight, ` +
	`its unit, the rule behind its daily value, its first and newest reading and the newest value. An empty list means no data from Android. ` +
	`These keys are what the other get_android_ tools take. Android data is stored apart from Apple Health data and the other tools never ` +
	`include it: someone may have either or both. NEVER add an Android figure to an Apple Health one, since a phone or watch may have recorded ` +
	`the same walk for both; report them side by side. ` + descUserSuffix

const descGetAndroidDaily = `One value per calendar day for each requested Android metric over an inclusive date range (YYYY-MM-DD, at most 366 days ` +
	`and 10 metrics per call). daily says how the value is made: sum, mean, last (the day's last reading), max, duration (minutes) or none (the ` +
	`number of readings). Each value is Android's own total for the day (platform_total true) or comes from one app and device, so nothing is ` +
	`counted twice; never add readings up yourself. low and high are the smallest and largest single reading. "%" is a fraction. Days without ` +
	`data are omitted, not zero. For sleep use get_android_sleep. ` + descUserSuffix

const descGetAndroidSleep = `Sleep from Android for each night in an inclusive date range (YYYY-MM-DD, at most 366 days per call), dated by the day the ` +
	`person WOKE UP. Durations are MINUTES: asleep_min is light + deep + rem + unspecified; awake_min is not part of it. Light is what Apple ` +
	`calls core. A nap more than three hours from the night is a row of its own. When several apps recorded a night (sources), the numbers come ` +
	`from the one with the most sleep. Nights with no data are absent. ` + descUserSuffix

const descListAndroidWorkouts = `Workouts from Android, newest first, that started in an inclusive date range (YYYY-MM-DD, at most 366 days per call): ` +
	`activity_type as Health Connect names it (running, biking, strength_training, ...), title, start, end, duration_s, distance_m, energy_kcal, ` +
	`average and highest heart rate, has_route, and the app and device that recorded it. Several apps can record the same workout: two rows that ` +
	`overlap are most likely one. limit defaults to 50 and is capped at 200; when next_offset is present, pass it as offset for more. ` + descUserSuffix

const descGetAndroidWorkout = `One Android workout by uuid (from list_android_workouts), with everything measured during it by metric key: a total for ` +
	`steps, distance or energy, and mean, low and high for heart rate, speed, power or cadence. ` + descUserSuffix

const descGetAndroidReadings = `The single readings of ONE Android metric in an inclusive date range (YYYY-MM-DD, at most 31 days per call), oldest ` +
	`first, each with its app and device. Only for questions about individual readings. Several apps can hold the same reading, so never add ` +
	`or average them: use get_android_daily. limit defaults to 500 and caps at 5000; when next_offset is present, pass it as offset for more. ` + descUserSuffix

type androidDailyInput struct {
	Metrics   []string `json:"metrics" jsonschema:"1 to 10 metric keys from list_android_data, e.g. steps or heart_rate"`
	StartDate string   `json:"start_date" jsonschema:"First day, YYYY-MM-DD"`
	EndDate   string   `json:"end_date" jsonschema:"Last day, YYYY-MM-DD, inclusive"`
	User      string   `json:"user,omitempty" jsonschema:"A user_id from list_users. Optional: omit for the default person (the signed-in person on a signed-in connector)"`
}

type androidWorkoutsInput struct {
	StartDate string `json:"start_date" jsonschema:"First day, YYYY-MM-DD"`
	EndDate   string `json:"end_date" jsonschema:"Last day, YYYY-MM-DD, inclusive"`
	Limit     int    `json:"limit,omitempty" jsonschema:"Workouts to return, 1 to 200; default 50"`
	Offset    int    `json:"offset,omitempty" jsonschema:"next_offset from the previous page"`
	User      string `json:"user,omitempty" jsonschema:"A user_id from list_users. Optional: omit for the default person (the signed-in person on a signed-in connector)"`
}

type androidReadingsInput struct {
	Metric    string `json:"metric" jsonschema:"One metric key from list_android_data"`
	StartDate string `json:"start_date" jsonschema:"First day, YYYY-MM-DD"`
	EndDate   string `json:"end_date" jsonschema:"Last day, YYYY-MM-DD, inclusive"`
	Limit     int    `json:"limit,omitempty" jsonschema:"Readings to return, 1 to 5000; default 500"`
	Offset    int    `json:"offset,omitempty" jsonschema:"next_offset from the previous page"`
	User      string `json:"user,omitempty" jsonschema:"A user_id from list_users. Optional: omit for the default person (the signed-in person on a signed-in connector)"`
}

// What the product API answers; its instants are epoch milliseconds.

type recordSource struct {
	Platform     string  `json:"platform"`
	App          string  `json:"app"`
	DeviceType   *string `json:"deviceType"`
	Manufacturer *string `json:"manufacturer"`
	Model        *string `json:"model"`
}

// String is "app (device)", for a model to read.
func (r recordSource) String() string {
	var device []string
	for _, part := range []*string{r.Manufacturer, r.Model} {
		if part != nil && *part != "" {
			device = append(device, *part)
		}
	}
	if len(device) == 0 && r.DeviceType != nil {
		device = append(device, *r.DeviceType)
	}
	if len(device) == 0 {
		return r.App
	}
	return strings.TrimSpace(r.App + " (" + strings.Join(device, " ") + ")")
}

type readingMetric struct {
	Metric      string  `json:"metric"`
	Name        string  `json:"name"`
	Unit        *string `json:"unit"`
	Daily       string  `json:"daily"`
	First       int64   `json:"first"`
	Last        int64   `json:"last"`
	LatestValue float64 `json:"latestValue"`
	LatestState *string `json:"latestState"`
}

type recordWorkout struct {
	UUID         string       `json:"uuid"`
	ActivityType *string      `json:"activityType"`
	Title        *string      `json:"title"`
	Start        int64        `json:"start"`
	End          int64        `json:"end"`
	Source       recordSource `json:"source"`
	HasRoute     bool         `json:"hasRoute"`
	DistanceM    *float64     `json:"distanceM"`
	ActiveKcal   *float64     `json:"activeKcal"`
	AvgHeartRate *float64     `json:"avgHeartRate"`
	MaxHeartRate *float64     `json:"maxHeartRate"`
	Statistics   map[string]struct {
		Unit  *string  `json:"unit"`
		Total *float64 `json:"total"`
		Mean  *float64 `json:"mean"`
		Low   *float64 `json:"low"`
		High  *float64 `json:"high"`
	} `json:"statistics"`
}

// What the tools answer.

type androidMetric struct {
	Metric      string   `json:"metric"`
	Name        string   `json:"name"`
	Unit        *string  `json:"unit,omitempty"`
	Daily       string   `json:"daily"`
	Earliest    string   `json:"earliest"`
	Latest      string   `json:"latest"`
	LatestValue *float64 `json:"latest_value,omitempty"`
	LatestState *string  `json:"latest_state,omitempty"`
}

type androidDay struct {
	Date          string   `json:"date"`
	Value         *float64 `json:"value"`
	State         *string  `json:"state,omitempty"`
	Low           *float64 `json:"low,omitempty"`
	High          *float64 `json:"high,omitempty"`
	PlatformTotal bool     `json:"platform_total,omitempty"`
}

type androidDaily struct {
	Metric string       `json:"metric"`
	Unit   *string      `json:"unit,omitempty"`
	Daily  string       `json:"daily"`
	Days   []androidDay `json:"days"`
}

type androidNight struct {
	Date           string  `json:"date"`
	Start          string  `json:"start"`
	End            string  `json:"end"`
	AsleepMin      float64 `json:"asleep_min"`
	LightMin       float64 `json:"light_min"`
	DeepMin        float64 `json:"deep_min"`
	REMMin         float64 `json:"rem_min"`
	UnspecifiedMin float64 `json:"unspecified_min"`
	AwakeMin       float64 `json:"awake_min"`
	Sources        int     `json:"sources"`
}

type androidStat struct {
	Unit  *string  `json:"unit,omitempty"`
	Total *float64 `json:"total,omitempty"`
	Mean  *float64 `json:"mean,omitempty"`
	Low   *float64 `json:"low,omitempty"`
	High  *float64 `json:"high,omitempty"`
}

type androidWorkout struct {
	UUID         string                 `json:"uuid"`
	ActivityType *string                `json:"activity_type,omitempty"`
	Title        *string                `json:"title,omitempty"`
	Start        string                 `json:"start"`
	End          string                 `json:"end"`
	DurationS    float64                `json:"duration_s"`
	DistanceM    *float64               `json:"distance_m,omitempty"`
	EnergyKcal   *float64               `json:"energy_kcal,omitempty"`
	AvgHeartRate *float64               `json:"avg_heart_rate,omitempty"`
	MaxHeartRate *float64               `json:"max_heart_rate,omitempty"`
	HasRoute     bool                   `json:"has_route"`
	Source       string                 `json:"source"`
	Statistics   map[string]androidStat `json:"statistics,omitempty"`
}

type androidReading struct {
	Start  string   `json:"start"`
	End    string   `json:"end"`
	Value  *float64 `json:"value"`
	State  *string  `json:"state,omitempty"`
	Source string   `json:"source"`
}

// androidOutput is the envelope of every tool here; one list is set.
type androidOutput struct {
	UserID     string           `json:"user_id,omitempty"`
	TimeZone   string           `json:"time_zone"`
	Today      string           `json:"today,omitempty"`
	StartDate  string           `json:"start_date,omitempty"`
	EndDate    string           `json:"end_date,omitempty"`
	Available  []androidMetric  `json:"available,omitzero"`
	Metrics    []androidDaily   `json:"metrics,omitzero"`
	Nights     []androidNight   `json:"nights,omitzero"`
	Workouts   []androidWorkout `json:"workouts,omitzero"`
	Workout    *androidWorkout  `json:"workout,omitempty"`
	Metric     string           `json:"metric,omitempty"`
	Unit       *string          `json:"unit,omitempty"`
	Readings   []androidReading `json:"readings,omitzero"`
	NextOffset *int             `json:"next_offset,omitempty"`
}

// androidCall settles whose data a call reads and, with days > 0, its range.
func (s *service) androidCall(req *mcp.CallToolRequest, user, start, end string, days int) (*APIClient, url.Values, androidOutput, error) {
	api, userID, err := s.scope(req, user)
	out := androidOutput{UserID: userID, TimeZone: s.location().String()}
	q := url.Values{}
	if err == nil && days > 0 {
		var win dayWindow
		if win, err = newDayWindow(start, end, s.location(), days); err == nil {
			out.StartDate, out.EndDate = win.StartDate, win.EndDate
			q.Set("start", strconv.FormatInt(win.StartMS, 10))
			q.Set("end", strconv.FormatInt(win.EndMS, 10))
		}
	}
	return api, q, out, err
}

// androidPage sets a page's limit (fallback when 0) and offset.
func androidPage(q url.Values, limit, fallback, most, offset int) (int, error) {
	if limit < 0 {
		return 0, errors.New("limit must be at least 1")
	}
	if offset < 0 {
		return 0, errors.New("offset must be at least 0")
	}
	if limit == 0 {
		limit = fallback
	}
	limit = min(limit, most)
	q.Set("limit", strconv.Itoa(limit))
	q.Set("offset", strconv.Itoa(offset))
	return limit, nil
}

func (s *service) listAndroidData(ctx context.Context, req *mcp.CallToolRequest, in userInput) (*mcp.CallToolResult, any, error) {
	s = s.forContext(ctx)
	api, _, out, err := s.androidCall(req, in.User, "", "", 0)
	if err != nil {
		return nil, nil, err
	}
	var resp struct {
		Metrics []readingMetric `json:"metrics"`
	}
	if err := api.get(ctx, "/v1/readings/metrics", nil, &resp); err != nil {
		return nil, nil, err
	}
	out.Today = s.localNow().Format(dateLayout)
	out.Available = make([]androidMetric, 0, len(resp.Metrics))
	for _, m := range resp.Metrics {
		row := androidMetric{Metric: m.Metric, Name: m.Name, Unit: m.Unit, Daily: m.Daily,
			Earliest: formatInstant(m.First, s.location()), Latest: formatInstant(m.Last, s.location()), LatestState: m.LatestState}
		if m.LatestState == nil {
			row.LatestValue = round4Ptr(&m.LatestValue)
		}
		out.Available = append(out.Available, row)
	}
	return jsonResult(out)
}

func (s *service) getAndroidDaily(ctx context.Context, req *mcp.CallToolRequest, in androidDailyInput) (*mcp.CallToolResult, any, error) {
	s = s.forContext(ctx)
	metrics, err := normalizeTypes(in.Metrics)
	if err != nil {
		return nil, nil, errors.New("metrics must name 1 to 10 keys from list_android_data, e.g. steps")
	}
	api, q, out, err := s.androidCall(req, in.User, in.StartDate, in.EndDate, maxDaysPerCall)
	if err != nil {
		return nil, nil, err
	}
	q.Set("metrics", strings.Join(metrics, ","))
	var resp struct {
		Metrics []struct {
			Metric string  `json:"metric"`
			Unit   *string `json:"unit"`
			Daily  string  `json:"daily"`
			Days   []struct {
				Date          string   `json:"date"`
				Value         *float64 `json:"value"`
				State         *string  `json:"state"`
				Low           *float64 `json:"low"`
				High          *float64 `json:"high"`
				PlatformTotal bool     `json:"platformTotal"`
			} `json:"days"`
		} `json:"metrics"`
	}
	if err := api.get(ctx, "/v1/readings/daily", q, &resp); err != nil {
		return nil, nil, err
	}
	out.Metrics = make([]androidDaily, 0, len(resp.Metrics))
	for _, m := range resp.Metrics {
		row := androidDaily{Metric: m.Metric, Unit: m.Unit, Daily: m.Daily, Days: make([]androidDay, 0, len(m.Days))}
		for _, d := range m.Days {
			row.Days = append(row.Days, androidDay{Date: d.Date, Value: round4Ptr(d.Value), State: d.State,
				Low: round4Ptr(d.Low), High: round4Ptr(d.High), PlatformTotal: d.PlatformTotal})
		}
		out.Metrics = append(out.Metrics, row)
	}
	return jsonResult(out)
}

func (s *service) getAndroidSleep(ctx context.Context, req *mcp.CallToolRequest, in rangeInput) (*mcp.CallToolResult, any, error) {
	s = s.forContext(ctx)
	api, q, out, err := s.androidCall(req, in.User, in.StartDate, in.EndDate, maxDaysPerCall)
	if err != nil {
		return nil, nil, err
	}
	var resp struct {
		Nights []struct {
			Date          string             `json:"date"`
			Start         int64              `json:"start"`
			End           int64              `json:"end"`
			AsleepMinutes float64            `json:"asleepMinutes"`
			Stages        map[string]float64 `json:"stages"`
			Sources       int                `json:"sources"`
		} `json:"nights"`
	}
	if err := api.get(ctx, "/v1/records/sleep", q, &resp); err != nil {
		return nil, nil, err
	}
	out.Nights = make([]androidNight, 0, len(resp.Nights))
	for _, n := range resp.Nights {
		out.Nights = append(out.Nights, androidNight{Date: n.Date, Start: formatInstant(n.Start, s.location()), End: formatInstant(n.End, s.location()),
			AsleepMin: round4(n.AsleepMinutes), LightMin: round4(n.Stages["light"]), DeepMin: round4(n.Stages["deep"]), REMMin: round4(n.Stages["rem"]),
			UnspecifiedMin: round4(n.Stages["unspecified"]), AwakeMin: round4(n.Stages["awake"]), Sources: n.Sources})
	}
	return jsonResult(out)
}

func (s *service) androidWorkout(w recordWorkout) androidWorkout {
	out := androidWorkout{UUID: w.UUID, ActivityType: w.ActivityType, Title: w.Title,
		Start: formatInstant(w.Start, s.location()), End: formatInstant(w.End, s.location()),
		DurationS: (time.Duration(w.End-w.Start) * time.Millisecond).Seconds(), DistanceM: round4Ptr(w.DistanceM), EnergyKcal: round4Ptr(w.ActiveKcal),
		AvgHeartRate: round4Ptr(w.AvgHeartRate), MaxHeartRate: round4Ptr(w.MaxHeartRate), HasRoute: w.HasRoute, Source: w.Source.String()}
	if len(w.Statistics) > 0 {
		out.Statistics = make(map[string]androidStat, len(w.Statistics))
		for key, x := range w.Statistics {
			out.Statistics[key] = androidStat{Unit: x.Unit, Total: round4Ptr(x.Total), Mean: round4Ptr(x.Mean), Low: round4Ptr(x.Low), High: round4Ptr(x.High)}
		}
	}
	return out
}

func (s *service) listAndroidWorkouts(ctx context.Context, req *mcp.CallToolRequest, in androidWorkoutsInput) (*mcp.CallToolResult, any, error) {
	s = s.forContext(ctx)
	api, q, out, err := s.androidCall(req, in.User, in.StartDate, in.EndDate, maxDaysPerCall)
	if err != nil {
		return nil, nil, err
	}
	limit, err := androidPage(q, in.Limit, defaultWorkoutLimit, maxWorkoutLimit, in.Offset)
	if err != nil {
		return nil, nil, err
	}
	var resp struct {
		Workouts   []recordWorkout `json:"workouts"`
		NextOffset int             `json:"nextOffset"`
	}
	if err := api.get(ctx, "/v1/records/workouts", q, &resp); err != nil {
		return nil, nil, err
	}
	out.Workouts = make([]androidWorkout, 0, len(resp.Workouts))
	for _, w := range resp.Workouts {
		out.Workouts = append(out.Workouts, s.androidWorkout(w))
	}
	if len(resp.Workouts) == limit {
		out.NextOffset = &resp.NextOffset
	}
	return jsonResult(out)
}

func (s *service) getAndroidWorkout(ctx context.Context, req *mcp.CallToolRequest, in workoutInput) (*mcp.CallToolResult, any, error) {
	s = s.forContext(ctx)
	uuid := strings.TrimSpace(in.UUID)
	if !isUUID(uuid) {
		return nil, nil, errors.New("uuid must be a workout uuid from list_android_workouts")
	}
	api, _, out, err := s.androidCall(req, in.User, "", "", 0)
	if err != nil {
		return nil, nil, err
	}
	var resp recordWorkout
	if err := api.get(ctx, "/v1/records/workouts/"+url.PathEscape(uuid), nil, &resp); err != nil {
		return nil, nil, err
	}
	w := s.androidWorkout(resp)
	out.Workout = &w
	return jsonResult(out)
}

func (s *service) getAndroidReadings(ctx context.Context, req *mcp.CallToolRequest, in androidReadingsInput) (*mcp.CallToolResult, any, error) {
	s = s.forContext(ctx)
	metric := strings.TrimSpace(in.Metric)
	if metric == "" {
		return nil, nil, errors.New("metric must be a key from list_android_data, e.g. heart_rate")
	}
	api, q, out, err := s.androidCall(req, in.User, in.StartDate, in.EndDate, maxSampleDays)
	if err != nil {
		return nil, nil, err
	}
	limit, err := androidPage(q, in.Limit, defaultSampleLimit, maxSampleLimit, in.Offset)
	if err != nil {
		return nil, nil, err
	}
	q.Set("metric", metric)
	var resp struct {
		Unit     *string `json:"unit"`
		Readings []struct {
			Start  int64        `json:"start"`
			End    int64        `json:"end"`
			Value  *float64     `json:"value"`
			State  *string      `json:"state"`
			Source recordSource `json:"source"`
		} `json:"readings"`
		NextOffset *int `json:"nextOffset"`
	}
	if err := api.get(ctx, "/v1/readings", q, &resp); err != nil {
		return nil, nil, err
	}
	out.Metric, out.Unit = metric, resp.Unit
	out.Readings = make([]androidReading, 0, len(resp.Readings))
	for _, r := range resp.Readings {
		out.Readings = append(out.Readings, androidReading{Start: formatInstant(r.Start, s.location()), End: formatInstant(r.End, s.location()),
			Value: round4Ptr(r.Value), State: r.State, Source: r.Source.String()})
	}
	if len(resp.Readings) == limit {
		out.NextOffset = resp.NextOffset
	}
	return jsonResult(out)
}
