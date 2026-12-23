package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"regexp"
	"time"
	"unicode/utf8"
)

// Answers to a business's survey: POST /v1/surveys (docs/business.md,
// "Answers to a survey"). The phone of someone in a business's collection
// sends them here, to the business's own server, with the token it sends
// readings with. Stored in survey_answers, read through survey_results.

const (
	maxSurveyBody      = 1 << 20
	maxSurveyQuestions = 100
	maxSurveyText      = 10_000
)

var (
	surveyRoundPattern = regexp.MustCompile(`^(\d{4}-\d{2}-\d{2}|joined)$`)
	// Asked after something happened, or logged by the person.
	surveyEventPattern = regexp.MustCompile(`^(event|log)-[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$`)
	surveyAboutPattern = regexp.MustCompile(`^[A-Za-z]{1,40}$`)
)

// SurveyAnswers is one person's answers to one round of a survey.
type SurveyAnswers struct {
	ID         string         `json:"id"`
	Survey     string         `json:"survey"`
	Title      string         `json:"title"`
	Round      string         `json:"round"`
	Person     string         `json:"person"`
	AnsweredAt int64          `json:"answeredAt"`
	About      *SurveyAbout   `json:"about"`
	Answers    []SurveyAnswer `json:"answers"`
}

// SurveyAbout is what a question was asked after: a workout, a short night.
type SurveyAbout struct {
	Kind  string `json:"kind"`
	Start *int64 `json:"start,omitempty"`
	End   *int64 `json:"end,omitempty"`
	// The workout's or reading's UUID, as this server has it.
	ID   string `json:"id,omitempty"`
	Name string `json:"name,omitempty"`
}

func (a *SurveyAbout) check(latest int64) error {
	switch {
	case !surveyAboutPattern.MatchString(a.Kind):
		return errors.New("about needs a kind")
	case a.ID != "" && !isUUID(a.ID):
		return errors.New("about's id is not a UUID")
	}
	for _, t := range []*int64{a.Start, a.End} {
		if t != nil && (*t <= 0 || *t > latest) {
			return errors.New("about has a time that is not in milliseconds")
		}
	}
	return surveyText(a.Name, "about's name", 200, false)
}

// SurveyAnswer carries its question's own words, so an answer still says what
// it answers after the survey changed.
type SurveyAnswer struct {
	ID    string          `json:"id"`
	Text  string          `json:"text"`
	Kind  string          `json:"kind"`
	Value json.RawMessage `json:"value"`
}

func surveyText(value, name string, max int, required bool) error {
	if n := utf8.RuneCountInString(value); n > max || (required && n == 0) {
		return fmt.Errorf("%s must be a text of up to %d characters", name, max)
	}
	if bytes.IndexByte([]byte(value), 0) >= 0 {
		return fmt.Errorf("%s has a character that cannot be stored", name)
	}
	return nil
}

func (a *SurveyAnswer) check() error {
	if err := errors.Join(surveyText(a.ID, "an answer's id", 40, true), surveyText(a.Text, "an answer's text", 500, true)); err != nil {
		return err
	}
	bad := fmt.Errorf("the value of answer %q does not fit its kind", a.ID)
	var v any
	if len(a.Value) == 0 || json.Unmarshal(a.Value, &v) != nil {
		return bad
	}
	ok := false
	switch a.Kind {
	case "scale", "number":
		_, ok = v.(float64)
	case "yesno":
		_, ok = v.(bool)
	case "text":
		var s string
		if s, ok = v.(string); ok {
			return surveyText(s, "an answer", maxSurveyText, false)
		}
	case "choice":
		var list []any
		if list, ok = v.([]any); ok {
			if len(list) > 50 {
				return bad
			}
			for _, x := range list {
				s, isText := x.(string)
				if !isText {
					return bad
				}
				if err := surveyText(s, "an answer", 500, true); err != nil {
					return err
				}
			}
		}
	default:
		return fmt.Errorf("answer %q has an unknown kind", a.ID)
	}
	if !ok {
		return bad
	}
	return nil
}

func (s *SurveyAnswers) check(now time.Time) error {
	// A phone's clock may run a little fast.
	latest := now.Add(24 * time.Hour).UnixMilli()
	isEvent := surveyEventPattern.MatchString(s.Round)
	switch {
	case !isUUID(s.ID):
		return errors.New("id is not a UUID")
	case !isUUID(s.Survey):
		return errors.New("survey is not a UUID")
	case !isEvent && !surveyRoundPattern.MatchString(s.Round):
		return errors.New("round is not a date, \"joined\", or event- or log- and a UUID")
	case !isEvent && s.About != nil:
		return errors.New("about goes with an event- or log- round only")
	case s.AnsweredAt <= 0 || s.AnsweredAt > latest:
		return errors.New("answeredAt is not a time in milliseconds")
	case s.Answers == nil || len(s.Answers) > maxSurveyQuestions:
		return fmt.Errorf("answers must be a list of up to %d", maxSurveyQuestions)
	}
	if err := errors.Join(surveyText(s.Title, "title", 200, true), surveyText(s.Person, "person", 200, false)); err != nil {
		return err
	}
	if s.About != nil {
		if err := s.About.check(latest); err != nil {
			return err
		}
	}
	seen := map[string]bool{}
	for i := range s.Answers {
		if err := s.Answers[i].check(); err != nil {
			return err
		}
		if seen[s.Answers[i].ID] {
			return fmt.Errorf("answer %q is there twice", s.Answers[i].ID)
		}
		seen[s.Answers[i].ID] = true
	}
	return nil
}

func (s *Server) handleSurvey(w http.ResponseWriter, r *http.Request) {
	userID, ok := readUserID(w, r)
	if !ok {
		return
	}
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxSurveyBody))
	if err != nil {
		writeJSON(w, http.StatusRequestEntityTooLarge, map[string]string{"error": "the answers are too large"})
		return
	}
	var answers SurveyAnswers
	if err := json.Unmarshal(body, &answers); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "send one JSON object of answers"})
		return
	}
	if err := answers.check(time.Now()); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": err.Error()})
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 15*time.Second)
	defer cancel()
	if err := s.store.StoreSurvey(ctx, userID, &answers); err != nil {
		// Never the answers themselves.
		s.log.Error("survey answers not stored", "survey", answers.Survey, "err", err.Error())
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "database error"})
		return
	}
	s.log.Info("survey answers stored", "survey", answers.Survey)
	writeJSON(w, http.StatusOK, map[string]bool{"stored": true})
}

// StoreSurvey keeps one set of answers per person, survey and round: sent
// again, the later replaces the earlier, and a delayed retry replaces nothing.
func (s *Store) StoreSurvey(ctx context.Context, userID string, a *SurveyAnswers) error {
	answers, err := json.Marshal(a.Answers)
	if err != nil {
		return err
	}
	var about *string
	if a.About != nil {
		b, err := json.Marshal(a.About)
		if err != nil {
			return err
		}
		text := string(b)
		about = &text
	}
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if err := ensureUser(ctx, tx, userID); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO survey_answers (user_id, survey, round, submission, title, person, answered_at, answers, about)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8::jsonb, $9::jsonb)
		ON CONFLICT (user_id, survey, round) DO UPDATE SET
			submission = EXCLUDED.submission, title = EXCLUDED.title, person = EXCLUDED.person,
			answered_at = EXCLUDED.answered_at, received_at = now(), answers = EXCLUDED.answers, about = EXCLUDED.about
		WHERE survey_answers.answered_at <= EXCLUDED.answered_at`,
		userID, a.Survey, a.Round, a.ID, a.Title, a.Person, time.UnixMilli(a.AnsweredAt), string(answers), about); err != nil {
		return err
	}
	return tx.Commit(ctx)
}
