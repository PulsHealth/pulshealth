package main

import "testing"

// Answers of the product API, field for field.
var androidFixtures = map[string]string{
	"/v1/readings/metrics": `{"metrics":[
		{"metric":"steps","name":"Steps","kind":"quantity","unit":"count","daily":"sum","first":1788645600000,"last":1788732000000,"latestValue":12},
		{"metric":"menstruation_flow","name":"Flow","kind":"state","unit":null,"daily":"max","first":1788645600000,"last":1788732000000,"latestValue":3,"latestState":"heavy"}]}`,
	"/v1/readings/daily": `{"metrics":[{"metric":"steps","name":"Steps","unit":"count","daily":"sum",
		"days":[{"date":"2026-09-06","value":9000.00004,"low":3,"high":900,"platformTotal":true}]}]}`,
	"/v1/records/sleep": `{"nights":[{"date":"2026-09-06","start":1788645600000,"end":1788674400000,"asleepMinutes":440,
		"stages":{"light":240,"deep":90,"rem":100,"unspecified":10,"awake":40},"sources":2}]}`,
	"/v1/records/workouts":                `{"nextOffset":1,"workouts":[` + androidWorkoutFixture + `}]}`,
	"/v1/records/workouts/" + workoutUUID: androidWorkoutFixture + `,"statistics":{"distance":{"name":"Distance","unit":"m","total":5000,"readings":9}}}`,
	"/v1/readings": `{"metric":"weight","unit":"kg","nextOffset":1,"readings":[{"start":1788645600000,"end":1788645600000,"value":76.5,
		"record":"c13f6de8-c364-8a99-a163-7cfebd1b5327","source":{"platform":"health_connect","app":"com.withings.wiscale2","deviceType":"scale","manufacturer":"Withings","model":"Body+"}}]}`,
}

const androidWorkoutFixture = `{"uuid":"` + workoutUUID + `","activityType":"running","title":null,"start":1788645600000,"end":1788649200000,
	"source":{"platform":"health_connect","app":"com.example.run","deviceType":"watch","manufacturer":null,"model":null},
	"hasRoute":true,"distanceM":5000,"activeKcal":null,"avgHeartRate":150,"maxHeartRate":170`

func TestAndroidTools(t *testing.T) {
	s := fakeAPIWithEveryRoute(t).service(t, "Europe/Berlin")
	workout := `{"uuid":"` + workoutUUID + `","activity_type":"running","start":"2026-09-06T00:00:00+02:00","end":"2026-09-06T01:00:00+02:00",` +
		`"duration_s":3600,"distance_m":5000,"avg_heart_rate":150,"max_heart_rate":170,"has_route":true,"source":"com.example.run (watch)"`
	head := `{"time_zone":"Europe/Berlin",`
	days := `"start_date":"2026-09-06","end_date":"2026-09-06",`
	want := map[string]string{
		"get_android_daily": head + days + `"metrics":[{"metric":"steps","unit":"count","daily":"sum","days":[{"date":"2026-09-06","value":9000,"low":3,"high":900,"platform_total":true}]}]}`,
		"get_android_sleep": head + days + `"nights":[{"date":"2026-09-06","start":"2026-09-06T00:00:00+02:00","end":"2026-09-06T08:00:00+02:00",` +
			`"asleep_min":440,"light_min":240,"deep_min":90,"rem_min":100,"unspecified_min":10,"awake_min":40,"sources":2}]}`,
		"list_android_workouts": head + days + `"workouts":[` + workout + `}]}`,
		"get_android_workout":   head + `"workout":` + workout + `,"statistics":{"distance":{"unit":"m","total":5000}}}}`,
		"get_android_readings": head + days + `"metric":"weight","unit":"kg","readings":[{"start":"2026-09-06T00:00:00+02:00","end":"2026-09-06T00:00:00+02:00",` +
			`"value":76.5,"source":"com.withings.wiscale2 (Withings Body+)"}]}`,
	}
	for _, tc := range perUserCalls() {
		expected, ok := want[tc.tool]
		if !ok {
			continue
		}
		res, err := tc.call(s, "")
		if err != nil {
			t.Fatalf("%s: %v", tc.tool, err)
		}
		if got := textOf(t, res); got != expected {
			t.Errorf("%s:\n%s\nwant\n%s", tc.tool, got, expected)
		}
	}
}
