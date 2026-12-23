-- Answers to a question a phone asked after something happened (a workout, a
-- short night), or that the person logged themselves: `about` says what it was,
-- and `round` is then "event-<UUID>" or "log-<UUID>" (docs/business.md).
ALTER TABLE survey_answers
  -- {kind, start, end, id, name}; all but kind may be missing. Times in ms.
  ADD COLUMN about jsonb CHECK (jsonb_typeof(about) = 'object');

CREATE OR REPLACE VIEW survey_results WITH (security_invoker = true) AS
SELECT s.user_id, s.person, s.survey, s.title, s.round, s.answered_at,
       a.position::int AS position, a.item ->> 'text' AS question, a.item ->> 'kind' AS kind,
       CASE jsonb_typeof(a.item -> 'value')
         WHEN 'array' THEN (SELECT string_agg(x, ', ') FROM jsonb_array_elements_text(a.item -> 'value') x)
         WHEN 'boolean' THEN CASE WHEN (a.item ->> 'value')::boolean THEN 'Yes' ELSE 'No' END
         ELSE a.item ->> 'value' END AS answer,
       CASE jsonb_typeof(a.item -> 'value')
         WHEN 'number' THEN (a.item ->> 'value')::float8
         WHEN 'boolean' THEN (a.item ->> 'value')::boolean::int::float8 END AS number,
       s.about ->> 'kind' AS about_kind, s.about ->> 'name' AS about_name,
       to_timestamp((s.about ->> 'start')::float8 / 1000) AS about_start,
       to_timestamp((s.about ->> 'end')::float8 / 1000) AS about_end,
       -- The workout's or reading's own row on this server.
       (s.about ->> 'id')::uuid AS about_id
  FROM survey_answers s, jsonb_array_elements(s.answers) WITH ORDINALITY AS a(item, position);
