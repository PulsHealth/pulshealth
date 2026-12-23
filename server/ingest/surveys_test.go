package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

func (f *fakeStore) StoreSurvey(_ context.Context, userID string, a *SurveyAnswers) error {
	f.gotUserID, f.gotSurvey = userID, a
	return f.insertErr
}

const surveyPerson = "5ea4d000-0000-4000-8000-000000000001"

func surveyBody(answers, round string) string {
	return fmt.Sprintf(`{"id":"0b7f4c1e-0000-4000-8000-000000000001","survey":"0b7f4c1e-0000-4000-8000-000000000002","title":"Weekly reflection",
		"round":%q,"person":"Rosa Klein","answeredAt":%d,"answers":%s}`, round, time.Now().UnixMilli(), answers)
}

func postSurvey(s *Server, token, user, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, "/v1/surveys", strings.NewReader(body))
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("X-User-ID", user)
	rec := httptest.NewRecorder()
	s.routes().ServeHTTP(rec, req)
	return rec
}

func TestSurveyAnswers(t *testing.T) {
	fs := &fakeStore{}
	s := newTestServer(fs)
	key := "pck_" + strings.Repeat("A", 43)
	s.collectionKeys = []string{key}
	token := personToken(key, surveyPerson)
	good := `[{"id":"q1","text":"How hard?","kind":"scale","value":7},{"id":"q2","text":"Sore?","kind":"text","value":""},
		{"id":"q3","text":"Sleep?","kind":"choice","value":["Well"]},{"id":"q4","text":"Trained?","kind":"yesno","value":false}]`

	if rec := postSurvey(s, token, surveyPerson, surveyBody(good, "2026-12-18")); rec.Code != http.StatusOK || strings.TrimSpace(rec.Body.String()) != `{"stored":true}` {
		t.Fatalf("answers: %d %s", rec.Code, rec.Body)
	}
	if fs.gotUserID != surveyPerson || len(fs.gotSurvey.Answers) != 4 {
		t.Fatalf("stored for %q: %+v", fs.gotUserID, fs.gotSurvey)
	}
	workout := `{"kind":"workout","start":1797850000000,"end":1797857000000,"id":"0B7F4C1E-0000-4000-8000-000000000009","name":"running"}`
	about := func(round, about string) string {
		return strings.Replace(surveyBody(good, round), `"person"`, `"about":`+about+`,"person"`, 1)
	}
	const event = "event-0b7f4c1e-0000-4000-8000-000000000003"
	for _, body := range []string{about(event, workout), about("log-0b7f4c1e-0000-4000-8000-000000000003", `{"kind":"anytime"}`), surveyBody(good, event)} {
		if rec := postSurvey(s, token, surveyPerson, body); rec.Code != http.StatusOK {
			t.Fatalf("after an event: %d %s", rec.Code, rec.Body)
		}
	}
	// Another person's token is not this person's.
	if rec := postSurvey(s, token, "5ea4d000-0000-4000-8000-000000000002", surveyBody(good, "joined")); rec.Code != http.StatusUnauthorized {
		t.Fatalf("someone else's: %d", rec.Code)
	}
	for name, body := range map[string]string{
		"kind":     surveyBody(`[{"id":"q1","text":"x","kind":"photo","value":1}]`, "joined"),
		"value":    surveyBody(`[{"id":"q1","text":"x","kind":"scale","value":"7"}]`, "joined"),
		"no value": surveyBody(`[{"id":"q1","text":"x","kind":"text"}]`, "joined"),
		"choice":   surveyBody(`[{"id":"q1","text":"x","kind":"choice","value":[1]}]`, "joined"),
		"twice":    surveyBody(`[{"id":"q1","text":"x","kind":"yesno","value":true},{"id":"q1","text":"x","kind":"yesno","value":true}]`, "joined"),
		"round":    surveyBody(`[]`, "last week"),
		"answers":  surveyBody(`null`, "joined"),
		"zero":     surveyBody(`[{"id":"q1","text":"x","kind":"text","value":"a\u0000b"}]`, "joined"),
		"event":    surveyBody(good, "event-1"),
		"about":    about("2026-12-18", workout),
		"no kind":  about(event, `{"start":1}`),
		"about id": about(event, `{"kind":"workout","id":"1"}`),
		"seconds":  about(event, `{"kind":"workout","start":-1}`),
		"json":     `[`,
	} {
		if rec := postSurvey(s, token, surveyPerson, body); rec.Code != http.StatusBadRequest {
			t.Errorf("%s: %d %s", name, rec.Code, rec.Body)
		}
	}
	if rec := postSurvey(s, token, surveyPerson, strings.Repeat(" ", maxSurveyBody+1)); rec.Code != http.StatusRequestEntityTooLarge {
		t.Errorf("too large: %d", rec.Code)
	}
}

func TestIntegration_SurveyAnswers(t *testing.T) {
	url := integrationDatabaseURL(t)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	pool, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	st := &Store{pool: pool}
	var user, survey string
	if err := pool.QueryRow(ctx, `SELECT gen_random_uuid()::text, gen_random_uuid()::text`).Scan(&user, &survey); err != nil {
		t.Fatal(err)
	}
	at := time.Now().UnixMilli()
	send := func(value string, at int64) {
		t.Helper()
		if err := st.StoreSurvey(ctx, user, &SurveyAnswers{ID: survey, Survey: survey, Title: "Weekly", Round: "2026-12-18", Person: "Rosa", AnsweredAt: at,
			Answers: []SurveyAnswer{{ID: "q1", Text: "How hard?", Kind: "scale", Value: json.RawMessage(value)}}}); err != nil {
			t.Fatal(err)
		}
	}
	send("7", at)
	send("8", at+1000) // answered again
	send("7", at)      // a late retry of the first
	var n int
	var value string
	if err := pool.QueryRow(ctx, `SELECT count(*) OVER (), answers -> 0 ->> 'value' FROM survey_answers WHERE survey = $1`, survey).Scan(&n, &value); err != nil {
		t.Fatal(err)
	}
	if n != 1 || value != "8" {
		t.Fatalf("%d rows, value %s; want one row with 8", n, value)
	}
	start := at - 3_600_000
	if err := st.StoreSurvey(ctx, user, &SurveyAnswers{ID: survey, Survey: survey, Title: "How did it feel?", Round: "event-" + survey, AnsweredAt: at,
		About:   &SurveyAbout{Kind: "workout", Start: &start, ID: survey, Name: "running"},
		Answers: []SurveyAnswer{{ID: "q1", Text: "How did it feel?", Kind: "choice", Value: json.RawMessage(`["Great"]`)}}}); err != nil {
		t.Fatal(err)
	}
	var name, id string
	var started time.Time
	// As postgres: ingest writes the answers and never reads the view.
	if err := adminPool(t, ctx).QueryRow(ctx, `SELECT about_name, about_id::text, about_start FROM survey_results WHERE survey = $1 AND about_kind = 'workout' AND about_end IS NULL AND answer = 'Great'`, survey).Scan(&name, &id, &started); err != nil {
		t.Fatal(err)
	}
	if name != "running" || id != survey || started.UnixMilli() != start {
		t.Fatalf("about %s %s %v", name, id, started)
	}
}
