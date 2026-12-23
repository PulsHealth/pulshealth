-- Answers to a business's surveys, on the business's own server: a phone in
-- its collection sends them to POST /v1/surveys (server/ingest/surveys.go).
-- PulsHealth's server learns only that somebody answered (docs/business.md).
CREATE TABLE survey_answers (
  user_id     uuid        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  survey      uuid        NOT NULL,
  -- Which time it was asked: a date, or 'joined'.
  round       text        NOT NULL,
  submission  uuid        NOT NULL,
  title       text        NOT NULL,
  -- What the person joined as: their name, or their code.
  person      text        NOT NULL DEFAULT '',
  answered_at timestamptz NOT NULL,
  received_at timestamptz NOT NULL DEFAULT now(),
  -- [{id, text, kind, value}], in the survey's order.
  answers     jsonb       NOT NULL CHECK (jsonb_typeof(answers) = 'array'),
  PRIMARY KEY (user_id, survey, round)
);
CREATE INDEX survey_answers_survey_idx ON survey_answers (survey, answered_at DESC);

-- One row for each answer, to read and to chart. `number` is set for a scale,
-- a number and yes or no (1 or 0). security_invoker: it shows a role nothing
-- the table would not.
CREATE VIEW survey_results WITH (security_invoker = true) AS
SELECT s.user_id, s.person, s.survey, s.title, s.round, s.answered_at,
       a.position::int AS position, a.item ->> 'text' AS question, a.item ->> 'kind' AS kind,
       CASE jsonb_typeof(a.item -> 'value')
         WHEN 'array' THEN (SELECT string_agg(x, ', ') FROM jsonb_array_elements_text(a.item -> 'value') x)
         WHEN 'boolean' THEN CASE WHEN (a.item ->> 'value')::boolean THEN 'Yes' ELSE 'No' END
         ELSE a.item ->> 'value' END AS answer,
       CASE jsonb_typeof(a.item -> 'value')
         WHEN 'number' THEN (a.item ->> 'value')::float8
         WHEN 'boolean' THEN (a.item ->> 'value')::boolean::int::float8 END AS number
  FROM survey_answers s, jsonb_array_elements(s.answers) WITH ORDINALITY AS a(item, position);
