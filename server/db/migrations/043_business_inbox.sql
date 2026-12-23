-- PulsHealth for businesses: what a business sends the people in a collection
-- (docs/business.md, "Messages, surveys and asking for more"). Messages, the
-- questions of a survey, and a request for more data. Never an answer: those
-- go from the phone to the business's own server (044_survey_answers.sql), and
-- here only who answered, and when.

ALTER TABLE business.collections
  -- When any of the below last changed; a phone asks again when it differs.
  ADD COLUMN inbox_at timestamptz;
-- A personal link made from now on has a code short enough to type. The code
-- is derived from the id (web/lib/business/tokens.ts), so older ones keep theirs.
ALTER TABLE business.invites ADD COLUMN short boolean NOT NULL DEFAULT false;

CREATE TABLE business.messages (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id        uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  collection_id uuid NOT NULL REFERENCES business.collections(id) ON DELETE CASCADE,
  text          text NOT NULL CHECK (char_length(text) BETWEEN 1 AND 2000),
  -- Members it is for; NULL for everyone who had joined when it was sent.
  people        uuid[] CHECK (cardinality(people) > 0),
  sent_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX messages_collection_idx ON business.messages (collection_id, sent_at DESC);

CREATE TABLE business.surveys (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id        uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  collection_id uuid NOT NULL REFERENCES business.collections(id) ON DELETE CASCADE,
  title         text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
  -- Both validated by the viewer (web/lib/business/surveys.ts).
  questions     jsonb NOT NULL CHECK (jsonb_typeof(questions) = 'array'),
  schedule      jsonb NOT NULL CHECK (jsonb_typeof(schedule) = 'object'),
  people        uuid[] CHECK (cardinality(people) > 0),
  created_at    timestamptz NOT NULL DEFAULT now(),
  stopped_at    timestamptz,
  reminded_at   timestamptz
);
CREATE INDEX surveys_collection_idx ON business.surveys (collection_id, created_at DESC);

CREATE TABLE business.survey_done (
  org_id      uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  survey_id   uuid NOT NULL REFERENCES business.surveys(id) ON DELETE CASCADE,
  member_id   uuid NOT NULL REFERENCES business.members(id) ON DELETE CASCADE,
  -- Which time it was asked: a date, or 'joined'.
  round       text NOT NULL CHECK (round ~ '^(\d{4}-\d\d-\d\d|joined)$'),
  answered_at timestamptz NOT NULL,
  PRIMARY KEY (survey_id, member_id, round)
);
CREATE INDEX survey_done_member_idx ON business.survey_done (member_id);

-- More data asked of people who already joined. What they agreed to grows only
-- by what they accept; new people are asked for it when they join.
CREATE TABLE business.requests (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id        uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  collection_id uuid NOT NULL REFERENCES business.collections(id) ON DELETE CASCADE,
  note          text NOT NULL DEFAULT '' CHECK (char_length(note) <= 300),
  -- The added items, by the names the phone and the API use.
  keys          jsonb NOT NULL CHECK (jsonb_typeof(keys) = 'array'),
  created_at    timestamptz NOT NULL DEFAULT now(),
  withdrawn_at  timestamptz
);
CREATE INDEX requests_collection_idx ON business.requests (collection_id, created_at DESC);
CREATE TABLE business.request_answers (
  org_id      uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  request_id  uuid NOT NULL REFERENCES business.requests(id) ON DELETE CASCADE,
  member_id   uuid NOT NULL REFERENCES business.members(id) ON DELETE CASCADE,
  -- What they said yes to; empty for no.
  accepted    jsonb NOT NULL CHECK (jsonb_typeof(accepted) = 'array'),
  answered_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (request_id, member_id)
);
CREATE INDEX request_answers_member_idx ON business.request_answers (member_id);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['messages','surveys','survey_done','requests','request_answers'] LOOP
    EXECUTE format('ALTER TABLE business.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY own_org ON business.%I USING (org_id = (SELECT business.current_org()))
                    WITH CHECK (org_id = (SELECT business.current_org()))', t);
  END LOOP;
END $$;

-- Beside business.prune, on its own clock: messages go after a year, a stopped
-- survey a year after it stopped, and all of it 30 days after the collection
-- closed or the plan ended, with the people it was for.
CREATE PROCEDURE business.prune_inbox(job_id integer, config jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE over uuid[];
BEGIN
  SELECT array_agg(c.id) INTO over
    FROM business.collections c JOIN business.organizations o ON o.id = c.org_id
   WHERE c.closed_at < now() - interval '30 days' OR o.ends_at < now() - interval '30 days';
  DELETE FROM business.messages WHERE sent_at < now() - interval '1 year' OR collection_id = ANY (over);
  DELETE FROM business.surveys WHERE stopped_at < now() - interval '1 year' OR collection_id = ANY (over);
  DELETE FROM business.requests WHERE collection_id = ANY (over);
  DELETE FROM business.survey_done WHERE answered_at < now() - interval '1 year';
END $$;
REVOKE ALL ON PROCEDURE business.prune_inbox(integer, jsonb) FROM PUBLIC;
SELECT add_job('business.prune_inbox', INTERVAL '1 hour', initial_start => now() + INTERVAL '20 minutes');
