-- PulsHealth for businesses: who joined a business's collection, whether
-- their phone is sending, and the API and webhooks that report it
-- (docs/business.md). Used by the web viewer when WEB_BUSINESS=true.
--
-- No health reading is ever stored here. A person's phone sends its readings
-- straight to the business's own server; what reaches this schema is the
-- check-in: which data types were sent, when, how many records and how many
-- bytes. There is no column a reading could go in.
--
-- Two roles use it. web_app (the viewer's accounts role) may run the
-- functions that take a signed-in session: the waitlist, an administrator's
-- decisions, and "which organization is this session's". business_app
-- (103_business_roles.sh) reads and writes the tables, one organization at a
-- time: every table below has row-level security on business.org_id, a
-- transaction-local setting, so a query without its own WHERE still returns
-- one organization's rows and one without the setting returns none.

CREATE SCHEMA business;
REVOKE ALL ON SCHEMA business FROM PUBLIC;

-- Accounts made by approving a business. They manage a business and hold no
-- health data of their own, so they cannot connect a phone to this server:
-- approving a business must not open the hosted database to it.
CREATE TABLE auth.business_users (
  user_id    uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE auth.business_users FROM PUBLIC;

CREATE TABLE business.organizations (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- Shown to people as a verified name, so only an administrator sets it.
  name         text NOT NULL CHECK (name = btrim(name) AND char_length(name) BETWEEN 1 AND 80),
  plan         text NOT NULL CHECK (plan IN ('team', 'organization')),
  -- Where this server writes to the business: the address it was approved for.
  contact_email text NOT NULL CHECK (char_length(contact_email) BETWEEN 3 AND 254),
  privacy_url  text CHECK (char_length(privacy_url) <= 500),
  consent_text text NOT NULL DEFAULT '' CHECK (char_length(consent_text) <= 5000),
  logo         bytea CHECK (octet_length(logo) <= 262144),
  logo_type    text CHECK (logo_type IN ('image/png', 'image/jpeg')),
  -- Highest count of people a notice was sent for (40, then 50).
  notified_at_people integer NOT NULL DEFAULT 0,
  created_at   timestamptz NOT NULL DEFAULT now(),
  -- When the plan stops. Until then nothing changes.
  ends_at      timestamptz
);

CREATE TABLE business.staff (
  user_id    uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  org_id     uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX staff_org_idx ON business.staff (org_id);

CREATE TABLE business.waitlist (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email      text NOT NULL CHECK (email = lower(btrim(email)) AND char_length(email) BETWEEN 3 AND 254),
  name       text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80),
  people     text NOT NULL CHECK (people IN ('up_to_50', '51_to_1000', 'more', 'not_sure')),
  note       text NOT NULL DEFAULT '' CHECK (char_length(note) <= 2000),
  status     text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved')),
  created_at timestamptz NOT NULL DEFAULT now(),
  decided_at timestamptz,
  org_id     uuid REFERENCES business.organizations(id) ON DELETE SET NULL
);
CREATE UNIQUE INDEX waitlist_pending_email ON business.waitlist (email) WHERE status = 'pending';

-- What the business accepted, signed with a code sent to its own address.
CREATE TABLE business.agreements (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  org_id      uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  name        text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
  email       text NOT NULL,
  version     text NOT NULL,
  accepted_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX agreements_org_idx ON business.agreements (org_id);
CREATE TABLE business.sign_codes (
  org_id     uuid PRIMARY KEY REFERENCES business.organizations(id) ON DELETE CASCADE,
  code_hash  bytea NOT NULL CHECK (octet_length(code_hash) = 32),
  version    text NOT NULL,
  attempts   integer NOT NULL DEFAULT 0,
  sent_at    timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL
);

CREATE TABLE business.collections (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id       uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  public_id    text NOT NULL UNIQUE CHECK (public_id ~ '^col_[0-9A-Z]{12}$'),
  title        text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
  -- {types, daily, workouts, routes, cadence, history, known}; validated by
  -- the viewer (lib/business/definition.ts) and never changed once someone
  -- has joined, because it is what they agreed to.
  definition   jsonb NOT NULL CHECK (jsonb_typeof(definition) = 'object'),
  server_url   text NOT NULL CHECK (server_url ~ '^https?://' AND char_length(server_url) <= 500),
  -- The collection key is derived from this number (lib/business/tokens.ts);
  -- the key itself is never stored.
  key_version  integer NOT NULL DEFAULT 1,
  server_checked_at timestamptz,
  server_result text,
  ethics_ref   text NOT NULL DEFAULT '' CHECK (char_length(ethics_ref) <= 200),
  status       text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'closed')),
  ends_at      timestamptz,
  created_at   timestamptz NOT NULL DEFAULT now(),
  closed_at    timestamptz
);
CREATE INDEX collections_org_idx ON business.collections (org_id, created_at);

CREATE TABLE business.invites (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id        uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  collection_id uuid NOT NULL REFERENCES business.collections(id) ON DELETE CASCADE,
  kind          text NOT NULL CHECK (kind IN ('personal', 'group')),
  -- The link's code is derived from the row's id; only its hash is stored.
  code_hash     bytea NOT NULL UNIQUE CHECK (octet_length(code_hash) = 32),
  label         text NOT NULL DEFAULT '' CHECK (char_length(label) <= 120),
  ref           text CHECK (char_length(ref) BETWEEN 1 AND 80),
  -- The X-User-ID this person's phone sends to the business's server.
  person_id     uuid,
  created_at    timestamptz NOT NULL DEFAULT now(),
  opened_at     timestamptz,
  used_at       timestamptz,
  revoked_at    timestamptz,
  CHECK ((kind = 'personal') = (person_id IS NOT NULL))
);
CREATE INDEX invites_collection_idx ON business.invites (collection_id, created_at DESC);
-- One waiting link for each of the business's IDs.
CREATE INDEX invites_person_idx ON business.invites (person_id);
CREATE UNIQUE INDEX invites_waiting_ref ON business.invites (collection_id, ref)
  WHERE kind = 'personal' AND ref IS NOT NULL AND used_at IS NULL AND revoked_at IS NULL;

CREATE TABLE business.members (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id         uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  collection_id  uuid NOT NULL REFERENCES business.collections(id) ON DELETE CASCADE,
  invite_id      uuid REFERENCES business.invites(id) ON DELETE SET NULL,
  public_id      text NOT NULL UNIQUE CHECK (public_id ~ '^mem_[0-9A-Z]{12}$'),
  -- Chosen by the phone, so a repeated join is the same join.
  install_id     uuid NOT NULL,
  person_id      uuid NOT NULL,
  ref            text CHECK (char_length(ref) BETWEEN 1 AND 80),
  -- What the person typed, or empty when the collection uses codes.
  name           text NOT NULL DEFAULT '' CHECK (char_length(name) <= 120),
  token_hash     bytea NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
  fix_hash       bytea NOT NULL UNIQUE CHECK (octet_length(fix_hash) = 32),
  -- What they share now; what they agreed to when joining, which selection
  -- never goes beyond; and what their iPhone is too old to have.
  selection      jsonb NOT NULL,
  agreed         jsonb NOT NULL,
  unavailable    jsonb NOT NULL DEFAULT '[]',
  consent_version text NOT NULL,
  consent_text   text NOT NULL DEFAULT '',
  -- What the person or the business did; status is what that and the
  -- check-ins add up to (lib/business/status.ts).
  state          text NOT NULL DEFAULT 'joined' CHECK (state IN ('joined', 'paused', 'done', 'left', 'removed')),
  paused_by      text CHECK (paused_by IN ('person', 'business')),
  status         text NOT NULL DEFAULT 'waiting' CHECK (status IN
                   ('waiting', 'active', 'quiet', 'check_access', 'limited', 'server_refused', 'paused', 'done', 'left', 'removed')),
  status_since   timestamptz NOT NULL DEFAULT now(),
  covered        boolean NOT NULL DEFAULT false,
  joined_at      timestamptz NOT NULL DEFAULT now(),
  ended_at       timestamptz,
  first_data_at  timestamptz,
  last_checkin_at timestamptz,
  last_checkin_id uuid,
  last_sent_at   timestamptz,
  app_version    text CHECK (char_length(app_version) <= 40),
  ios_version    text CHECK (char_length(ios_version) <= 40),
  background_refresh boolean,
  readable_since timestamptz,
  server_error   text CHECK (char_length(server_error) <= 60),
  UNIQUE (collection_id, install_id)
);
CREATE INDEX members_collection_idx ON business.members (collection_id, joined_at);
CREATE UNIQUE INDEX members_person_idx ON business.members (collection_id, person_id);
CREATE INDEX members_org_idx ON business.members (org_id, joined_at);
CREATE INDEX members_quiet_idx ON business.members (last_checkin_at) WHERE state = 'joined';

CREATE TABLE business.member_types (
  org_id       uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  member_id    uuid NOT NULL REFERENCES business.members(id) ON DELETE CASCADE,
  type         text NOT NULL,
  last_sent_at timestamptz,
  -- HealthKit returned nothing at all for a type that used to have readings.
  empty_since  timestamptz,
  PRIMARY KEY (member_id, type)
);
CREATE TABLE business.member_days (
  org_id     uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  member_id  uuid NOT NULL REFERENCES business.members(id) ON DELETE CASCADE,
  day        date NOT NULL,
  type       text NOT NULL,
  records    bigint NOT NULL DEFAULT 0,
  bytes      bigint NOT NULL DEFAULT 0,
  PRIMARY KEY (member_id, day, type)
);
CREATE INDEX member_days_org_idx ON business.member_days (org_id, day);

CREATE TABLE business.events (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id        uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  collection_id uuid NOT NULL REFERENCES business.collections(id) ON DELETE CASCADE,
  member_id     uuid NOT NULL REFERENCES business.members(id) ON DELETE CASCADE,
  type          text NOT NULL,
  detail        text NOT NULL DEFAULT '',
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX events_member_idx ON business.events (member_id, created_at DESC);
CREATE INDEX events_org_idx ON business.events (org_id, created_at DESC);

CREATE TABLE business.api_keys (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id       uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  key_hash     bytea NOT NULL UNIQUE CHECK (octet_length(key_hash) = 32),
  last4        text NOT NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  last_used_at timestamptz,
  revoked_at   timestamptz
);
CREATE INDEX api_keys_org_idx ON business.api_keys (org_id);
CREATE TABLE business.webhooks (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id     uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  url        text NOT NULL CHECK (url ~ '^https?://' AND char_length(url) <= 500),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX webhooks_org_idx ON business.webhooks (org_id);
CREATE TABLE business.deliveries (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id       uuid NOT NULL REFERENCES business.organizations(id) ON DELETE CASCADE,
  webhook_id   uuid NOT NULL REFERENCES business.webhooks(id) ON DELETE CASCADE,
  event_id     uuid NOT NULL REFERENCES business.events(id) ON DELETE CASCADE,
  -- The member as it was when the event happened.
  payload      jsonb NOT NULL,
  attempts     integer NOT NULL DEFAULT 0,
  next_at      timestamptz DEFAULT now(),
  delivered_at timestamptz,
  last_result  text,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX deliveries_due_idx ON business.deliveries (next_at) WHERE next_at IS NOT NULL;
CREATE INDEX deliveries_org_idx ON business.deliveries (org_id, created_at DESC);

-- What a phone is told once its row is gone: nothing about the person is
-- kept, only the hash of a token and whether to stop.
CREATE TABLE business.ended_members (
  token_hash bytea PRIMARY KEY CHECK (octet_length(token_hash) = 32),
  outcome    text NOT NULL CHECK (outcome IN ('closed', 'ended')),
  ended_at   timestamptz NOT NULL DEFAULT now()
);

-- ── one organization at a time ──────────────────────────────────────────────
CREATE FUNCTION business.current_org() RETURNS uuid
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT nullif(current_setting('business.org_id', true), '')::uuid
$$;
DO $$
DECLARE t text;
BEGIN
  ALTER TABLE business.organizations ENABLE ROW LEVEL SECURITY;
  CREATE POLICY own_org ON business.organizations
    USING (id = (SELECT business.current_org())) WITH CHECK (id = (SELECT business.current_org()));
  FOREACH t IN ARRAY ARRAY['agreements','sign_codes','collections','invites','members','member_types',
                           'member_days','events','api_keys','webhooks','deliveries'] LOOP
    EXECUTE format('ALTER TABLE business.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY own_org ON business.%I USING (org_id = (SELECT business.current_org()))
                    WITH CHECK (org_id = (SELECT business.current_org()))', t);
  END LOOP;
END $$;
-- No policy: only the functions below reach these, whoever is granted what.
ALTER TABLE business.staff ENABLE ROW LEVEL SECURITY;
ALTER TABLE business.waitlist ENABLE ROW LEVEL SECURITY;
ALTER TABLE business.ended_members ENABLE ROW LEVEL SECURITY;

-- Team covers the first 50 people who are still connected, in the order they
-- joined; Organization covers everyone. Someone already covered stays so
-- while there is room, which is what lets a business move a place by hand.
CREATE FUNCTION business.rebalance(p_org uuid) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE the_plan text;
BEGIN
  SELECT plan INTO the_plan FROM business.organizations WHERE id = p_org FOR UPDATE;
  WITH wanted AS (
    SELECT id, state IN ('joined', 'paused', 'done') AND (the_plan = 'organization' OR
             row_number() OVER (ORDER BY state IN ('joined', 'paused', 'done') DESC, covered DESC, joined_at, id) <= 50) AS covered
      FROM business.members WHERE org_id = p_org
  )
  UPDATE business.members m SET covered = w.covered
    FROM wanted w WHERE m.id = w.id AND m.covered IS DISTINCT FROM w.covered;
END $$;

-- ── for web_app: steps that take a signed-in session ────────────────────────
CREATE FUNCTION business.join_waitlist(p_email text, p_name text, p_people text, p_note text) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  -- The same bounds as account sign-ups (lib/accounts/signups.ts): a flood
  -- cannot fill the list quickly or keep mailing the operator.
  IF (SELECT count(*) FROM business.waitlist WHERE status = 'pending') >= 10000
     OR (SELECT count(*) FROM business.waitlist WHERE created_at > now() - interval '1 day') >= 500 THEN
    RETURN 'full';
  END IF;
  INSERT INTO business.waitlist (email, name, people, note) VALUES (p_email, p_name, p_people, p_note)
  ON CONFLICT (email) WHERE status = 'pending' DO NOTHING;
  RETURN CASE WHEN FOUND THEN 'created' ELSE 'exists' END;
END $$;

CREATE FUNCTION business.require_admin(p_session bytea) RETURNS void
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM auth.session_owner(p_session) WHERE is_admin) THEN
    RAISE EXCEPTION 'only an administrator may do this' USING ERRCODE = '42501';
  END IF;
END $$;

CREATE FUNCTION business.admin_waitlist(p_session bytea)
RETURNS TABLE (id uuid, email text, name text, people text, note text, created_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  PERFORM business.require_admin(p_session);
  RETURN QUERY SELECT w.id, w.email, w.name, w.people, w.note, w.created_at
    FROM business.waitlist w WHERE w.status = 'pending' ORDER BY w.created_at LIMIT 500;
END $$;

CREATE FUNCTION business.admin_organizations(p_session bytea)
RETURNS TABLE (id uuid, name text, plan text, ends_at timestamptz, created_at timestamptz, email text,
               signed boolean, waiting_user uuid, people bigint, last_sent_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  PERFORM business.require_admin(p_session);
  RETURN QUERY
    SELECT o.id, o.name, o.plan, o.ends_at, o.created_at,
           coalesce(a.email, o.contact_email),
           EXISTS (SELECT 1 FROM business.agreements g WHERE g.org_id = o.id),
           CASE WHEN a.id IS NULL THEN s.user_id END,
           (SELECT count(*) FROM business.members m WHERE m.org_id = o.id AND m.state IN ('joined', 'paused', 'done')),
           (SELECT max(m.last_sent_at) FROM business.members m WHERE m.org_id = o.id)
      FROM business.organizations o
      LEFT JOIN business.staff s ON s.org_id = o.id
      LEFT JOIN auth.accounts a ON a.user_id = s.user_id
     ORDER BY o.created_at DESC;
END $$;

-- Approves a business: its organization, and the account that will run it.
-- An address that already signs in here gets the business on that account;
-- otherwise a user is made for it and the viewer sends the invite in the
-- same transaction, exactly as for an account request.
CREATE FUNCTION business.approve(p_session bytea, p_request uuid, p_name text, p_plan text)
RETURNS TABLE (user_id uuid, email text, has_account boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE req record; acct record; the_user uuid; the_org uuid;
BEGIN
  PERFORM business.require_admin(p_session);
  SELECT * INTO req FROM business.waitlist w WHERE w.id = p_request FOR UPDATE;
  IF NOT FOUND OR req.status <> 'pending' THEN
    RAISE EXCEPTION 'no pending request' USING ERRCODE = 'P0002';
  END IF;
  SELECT a.user_id, a.disabled_at INTO acct FROM auth.accounts a WHERE a.email = req.email;
  IF FOUND THEN
    IF acct.disabled_at IS NOT NULL
       OR EXISTS (SELECT 1 FROM auth.device_pairing_policy WHERE demo_user_id = acct.user_id) THEN
      RAISE EXCEPTION 'that account cannot run a business' USING ERRCODE = '42501';
    END IF;
    the_user := acct.user_id;
  ELSE
    the_user := gen_random_uuid();
    INSERT INTO public.users (id) VALUES (the_user);
    INSERT INTO auth.self_service_users (user_id, request_id) VALUES (the_user, p_request);
    INSERT INTO auth.business_users (user_id) VALUES (the_user);
  END IF;
  INSERT INTO business.organizations (name, plan, contact_email) VALUES (btrim(p_name), p_plan, req.email) RETURNING id INTO the_org;
  -- 23505 when the account already runs one.
  INSERT INTO business.staff (user_id, org_id) VALUES (the_user, the_org);
  UPDATE business.waitlist SET status = 'approved', decided_at = now(), org_id = the_org WHERE id = p_request;
  RETURN QUERY SELECT the_user, req.email::text, acct.user_id IS NOT NULL;
END $$;

CREATE FUNCTION business.decline(p_session bytea, p_requests uuid[]) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE n integer;
BEGIN
  PERFORM business.require_admin(p_session);
  DELETE FROM business.waitlist WHERE id = ANY (p_requests) AND status = 'pending';
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;

CREATE FUNCTION business.admin_update(p_session bytea, p_org uuid, p_name text, p_plan text, p_ends_at timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  PERFORM business.require_admin(p_session);
  UPDATE business.organizations SET name = btrim(p_name), plan = p_plan, ends_at = p_ends_at WHERE id = p_org;
  IF NOT FOUND THEN RAISE EXCEPTION 'no such business' USING ERRCODE = 'P0002'; END IF;
  PERFORM business.rebalance(p_org);
END $$;

-- The session's business, and whether its account was made for one (and so
-- has no health dashboard of its own).
CREATE FUNCTION business.org_for_session(p_session bytea) RETURNS TABLE (org_id uuid, business_only boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT s.org_id, EXISTS (SELECT 1 FROM auth.business_users b WHERE b.user_id = o.user_id)
    FROM auth.session_owner(p_session) o
    JOIN business.staff s ON s.user_id = o.user_id
   WHERE NOT EXISTS (SELECT 1 FROM auth.device_pairing_policy WHERE demo_user_id = o.user_id)
$$;

-- ── for business_app: which organization a credential belongs to ────────────
CREATE FUNCTION business.find_key(p_hash bytea) RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT org_id FROM business.api_keys WHERE key_hash = p_hash AND revoked_at IS NULL
$$;
CREATE FUNCTION business.find_invite(p_hash bytea) RETURNS TABLE (org_id uuid, invite_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT org_id, id FROM business.invites WHERE code_hash = p_hash
$$;
CREATE FUNCTION business.find_member(p_hash bytea) RETURNS TABLE (org_id uuid, member_id uuid, outcome text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT org_id, id, NULL::text FROM business.members WHERE token_hash = p_hash
  UNION ALL SELECT NULL, NULL, e.outcome FROM business.ended_members e WHERE e.token_hash = p_hash
$$;
CREATE FUNCTION business.find_fix(p_hash bytea) RETURNS TABLE (org_id uuid, member_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT org_id, id FROM business.members WHERE fix_hash = p_hash
$$;
CREATE FUNCTION business.find_logo(p_org uuid) RETURNS TABLE (logo bytea, logo_type text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT logo, logo_type FROM business.organizations WHERE id = p_org AND logo IS NOT NULL
$$;
-- Organizations the background worker has something to do for: a phone that
-- went quiet, a collection whose end date passed, or a webhook delivery due.
CREATE FUNCTION business.due_organizations(p_quiet interval) RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT org_id FROM business.members
   WHERE state = 'joined' AND first_data_at IS NOT NULL AND status <> 'quiet' AND last_checkin_at < now() - p_quiet
  UNION SELECT org_id FROM business.collections WHERE status = 'open' AND ends_at <= now()
  UNION SELECT org_id FROM business.deliveries WHERE next_at <= now()
$$;

-- ── keeping what the terms promise ──────────────────────────────────────────
-- Member details go 30 days after their collection closed or their plan
-- ended; a person who left or was removed, 30 days after that. Everything of
-- a business whose account is gone goes at once.
CREATE PROCEDURE business.prune(job_id integer, config jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  INSERT INTO business.ended_members (token_hash, outcome)
  SELECT m.token_hash, CASE WHEN c.status = 'closed' OR m.state IN ('left', 'removed')
                                 OR NOT EXISTS (SELECT 1 FROM business.staff s WHERE s.org_id = o.id)
                              THEN 'closed' ELSE 'ended' END
    FROM business.members m
    JOIN business.collections c ON c.id = m.collection_id
    JOIN business.organizations o ON o.id = m.org_id
   WHERE c.closed_at < now() - interval '30 days' OR o.ends_at < now() - interval '30 days'
      OR m.ended_at < now() - interval '30 days'
      OR NOT EXISTS (SELECT 1 FROM business.staff s WHERE s.org_id = o.id)
  ON CONFLICT DO NOTHING;
  DELETE FROM business.members m USING business.ended_members e WHERE e.token_hash = m.token_hash;
  DELETE FROM business.organizations o WHERE NOT EXISTS (SELECT 1 FROM business.staff s WHERE s.org_id = o.id);
  DELETE FROM business.invites i USING business.collections c
   WHERE c.id = i.collection_id AND c.closed_at < now() - interval '30 days';
  DELETE FROM business.member_days WHERE day < current_date - 60;
  DELETE FROM business.deliveries WHERE created_at < now() - interval '30 days';
  DELETE FROM business.events WHERE created_at < now() - interval '180 days';
  DELETE FROM business.sign_codes WHERE expires_at < now();
  DELETE FROM business.waitlist WHERE status = 'approved' AND decided_at < now() - interval '30 days';
  DELETE FROM business.ended_members WHERE ended_at < now() - interval '1 year';
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA business FROM PUBLIC;
REVOKE ALL ON PROCEDURE business.prune(integer, jsonb) FROM PUBLIC;
SELECT add_job('business.prune', INTERVAL '1 hour', initial_start => now() + INTERVAL '15 minutes');

-- 021's function, with business accounts refused as the demo is.
CREATE OR REPLACE FUNCTION auth.issue_device_token(p_session bytea, p_token_hash bytea, p_prefix text, p_name text)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  caller record;
  new_id bigint;
BEGIN
  SELECT * INTO caller FROM auth.session_owner(p_session);
  IF NOT FOUND OR EXISTS (SELECT 1 FROM auth.device_pairing_policy WHERE demo_user_id = caller.user_id)
     OR EXISTS (SELECT 1 FROM auth.business_users b WHERE b.user_id = caller.user_id) THEN
    RAISE EXCEPTION 'only a signed-in personal account may connect a phone here' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM auth.accounts WHERE id = caller.account_id AND disabled_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'account disabled' USING ERRCODE = '42501';
  END IF;
  IF octet_length(p_token_hash) <> 32 OR p_prefix !~ '^[0-9a-f]{8}$' THEN
    RAISE EXCEPTION 'malformed token' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM public.device_tokens WHERE user_id = caller.user_id AND status = 'active') >= 10 THEN
    RAISE EXCEPTION 'too many connected devices; disconnect one first' USING ERRCODE = '54000';
  END IF;
  INSERT INTO public.device_tokens (token_hash, token_prefix, user_id, name)
  VALUES (p_token_hash, p_prefix, caller.user_id, left(coalesce(p_name, ''), 100))
  RETURNING id INTO new_id;
  RETURN new_id;
END
$$;
REVOKE ALL ON FUNCTION auth.issue_device_token(bytea, bytea, text, text) FROM PUBLIC;
