-- PulsHealth for businesses: teammates, and the daily email about people who
-- need help (036_business.sql).
--
-- The account an administrator approved is the business's owner, and only the
-- owner adds or removes teammates. A teammate is an account made for the
-- business: it holds no health data, pairs no iPhone, and is deleted when it
-- is removed or when the business is.

ALTER TABLE business.staff
  ADD COLUMN owner boolean NOT NULL DEFAULT true,
  -- Where the owner said a teammate can be reached; the account has its own once there is one.
  ADD COLUMN email text CHECK (email = lower(btrim(email)) AND char_length(email) BETWEEN 3 AND 254);
CREATE UNIQUE INDEX staff_owner_idx ON business.staff (org_id) WHERE owner;

ALTER TABLE business.organizations
  ADD COLUMN alerts boolean NOT NULL DEFAULT true,
  ADD COLUMN alerted_at timestamptz NOT NULL DEFAULT now();
CREATE INDEX members_help_idx ON business.members (org_id, status_since)
  WHERE status IN ('check_access', 'quiet', 'server_refused', 'limited');

-- The business a session owns, while its plan runs. Granted to nobody.
CREATE FUNCTION business.require_owner(p_session bytea) RETURNS uuid
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE the_org uuid;
BEGIN
  SELECT f.org_id INTO the_org
    FROM business.org_for_session(p_session) f
    JOIN auth.session_owner(p_session) o ON true
    JOIN business.staff s ON s.user_id = o.user_id AND s.org_id = f.org_id AND s.owner
    JOIN business.organizations g ON g.id = f.org_id AND (g.ends_at IS NULL OR g.ends_at > now());
  IF the_org IS NULL THEN
    RAISE EXCEPTION 'only the owner of a business may do this' USING ERRCODE = '42501';
  END IF;
  RETURN the_org;
END $$;

CREATE FUNCTION business.team(p_session bytea)
RETURNS TABLE (user_id uuid, email text, owner boolean, you boolean, joined boolean, last_seen_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT s.user_id, coalesce(a.email, s.email, g.contact_email), s.owner, s.user_id = o.user_id, a.id IS NOT NULL,
         (SELECT max(x.last_seen_at) FROM auth.sessions x WHERE x.account_id = a.id)
    FROM business.org_for_session(p_session) f
    JOIN auth.session_owner(p_session) o ON true
    JOIN business.organizations g ON g.id = f.org_id
    JOIN business.staff s ON s.org_id = f.org_id
    LEFT JOIN auth.accounts a ON a.user_id = s.user_id
   ORDER BY s.owner DESC, s.created_at
$$;

-- Adds a teammate, or gives one who has not joined yet a new link. The viewer
-- shows the link to the owner, who sends it: nothing here emails anyone.
CREATE FUNCTION business.invite_teammate(p_session bytea, p_email text, p_token_hash bytea, p_days integer) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE the_org uuid; the_user uuid; caller record;
BEGIN
  the_org := business.require_owner(p_session);
  SELECT * INTO caller FROM auth.session_owner(p_session);
  IF octet_length(p_token_hash) IS DISTINCT FROM 32 OR p_days NOT BETWEEN 1 AND 30 THEN
    RAISE EXCEPTION 'malformed invite' USING ERRCODE = '22023';
  END IF;
  PERFORM 1 FROM business.organizations WHERE id = the_org FOR UPDATE;
  -- One account an address, whoever's it is.
  IF EXISTS (SELECT 1 FROM auth.accounts a WHERE a.email = p_email) THEN
    RAISE EXCEPTION 'that address has an account' USING ERRCODE = '23505';
  END IF;
  SELECT s.user_id INTO the_user FROM business.staff s WHERE s.org_id = the_org AND NOT s.owner AND s.email = p_email;
  IF the_user IS NULL THEN
    IF (SELECT count(*) FROM business.staff s WHERE s.org_id = the_org) >= 20 THEN
      RAISE EXCEPTION 'too many teammates' USING ERRCODE = '54000';
    END IF;
    the_user := gen_random_uuid();
    INSERT INTO public.users (id) VALUES (the_user);
    INSERT INTO auth.self_service_users (user_id) VALUES (the_user);
    INSERT INTO auth.business_users (user_id) VALUES (the_user);
    INSERT INTO business.staff (user_id, org_id, owner, email) VALUES (the_user, the_org, false, p_email);
  END IF;
  UPDATE auth.invites SET expires_at = now() WHERE user_id = the_user AND accepted_at IS NULL AND expires_at > now();
  INSERT INTO auth.invites (token_hash, user_id, email, created_by, expires_at)
  VALUES (p_token_hash, the_user, p_email, caller.account_id, now() + make_interval(days => p_days));
END $$;

-- Deletes a teammate's account. It holds no health data; if it ever did, a
-- foreign key would fail this instead of leaving any behind. Granted to nobody.
CREATE FUNCTION business.drop_teammate(p_user uuid) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM business.staff s JOIN auth.business_users b ON b.user_id = s.user_id WHERE s.user_id = p_user AND NOT s.owner)
     OR EXISTS (SELECT 1 FROM auth.accounts WHERE user_id = p_user AND is_admin) THEN
    RAISE EXCEPTION 'not a teammate' USING ERRCODE = '42501';
  END IF;
  -- So that restoring an older backup does not let them back in.
  INSERT INTO auth.deletion_tombstones (user_id) VALUES (p_user) ON CONFLICT DO NOTHING;
  DELETE FROM auth.invites WHERE user_id = p_user;
  DELETE FROM auth.accounts WHERE user_id = p_user;
  DELETE FROM public.users WHERE id = p_user;
END $$;

CREATE FUNCTION business.remove_teammate(p_session bytea, p_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE the_org uuid;
BEGIN
  the_org := business.require_owner(p_session);
  PERFORM 1 FROM business.staff s WHERE s.user_id = p_user AND s.org_id = the_org AND NOT s.owner FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'no such teammate' USING ERRCODE = 'P0002'; END IF;
  PERFORM business.drop_teammate(p_user);
END $$;

-- 036's functions, now that a business can have more than one account.
CREATE OR REPLACE FUNCTION business.admin_organizations(p_session bytea)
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
      LEFT JOIN business.staff s ON s.org_id = o.id AND s.owner
      LEFT JOIN auth.accounts a ON a.user_id = s.user_id
     ORDER BY o.created_at DESC;
END $$;

-- 036's, and a business whose email about people who need help is due: at most
-- one a day, and only when somebody newly does.
CREATE OR REPLACE FUNCTION business.due_organizations(p_quiet interval) RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT org_id FROM business.members
   WHERE state = 'joined' AND first_data_at IS NOT NULL AND status <> 'quiet' AND last_checkin_at < now() - p_quiet
  UNION SELECT org_id FROM business.collections WHERE status = 'open' AND ends_at <= now()
  UNION SELECT org_id FROM business.deliveries WHERE next_at <= now()
  UNION SELECT o.id FROM business.organizations o
   WHERE o.alerts AND o.alerted_at < now() - interval '1 day' AND (o.ends_at IS NULL OR o.ends_at > now())
     AND EXISTS (SELECT 1 FROM business.members m JOIN business.collections c ON c.id = m.collection_id AND c.status = 'open'
                  WHERE m.org_id = o.id AND m.status IN ('check_access', 'quiet', 'server_refused', 'limited') AND m.status_since > o.alerted_at)
$$;

-- 036's, by the owner's account: once that is gone, so are the business and its teammates.
CREATE OR REPLACE PROCEDURE business.prune(job_id integer, config jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE teammate uuid;
BEGIN
  INSERT INTO business.ended_members (token_hash, outcome)
  SELECT m.token_hash, CASE WHEN c.status = 'closed' OR m.state IN ('left', 'removed')
                                 OR NOT EXISTS (SELECT 1 FROM business.staff s WHERE s.org_id = o.id AND s.owner)
                              THEN 'closed' ELSE 'ended' END
    FROM business.members m
    JOIN business.collections c ON c.id = m.collection_id
    JOIN business.organizations o ON o.id = m.org_id
   WHERE c.closed_at < now() - interval '30 days' OR o.ends_at < now() - interval '30 days'
      OR m.ended_at < now() - interval '30 days'
      OR NOT EXISTS (SELECT 1 FROM business.staff s WHERE s.org_id = o.id AND s.owner)
  ON CONFLICT DO NOTHING;
  DELETE FROM business.members m USING business.ended_members e WHERE e.token_hash = m.token_hash;
  FOR teammate IN SELECT s.user_id FROM business.staff s
                   WHERE NOT s.owner AND NOT EXISTS (SELECT 1 FROM business.staff x WHERE x.org_id = s.org_id AND x.owner) LOOP
    PERFORM business.drop_teammate(teammate);
  END LOOP;
  DELETE FROM business.organizations o WHERE NOT EXISTS (SELECT 1 FROM business.staff s WHERE s.org_id = o.id AND s.owner);
  DELETE FROM business.invites i USING business.collections c
   WHERE c.id = i.collection_id AND c.closed_at < now() - interval '30 days';
  DELETE FROM business.member_days WHERE day < current_date - 60;
  DELETE FROM business.deliveries WHERE created_at < now() - interval '30 days';
  DELETE FROM business.events WHERE created_at < now() - interval '180 days';
  DELETE FROM business.sign_codes WHERE expires_at < now();
  DELETE FROM business.waitlist WHERE status = 'approved' AND decided_at < now() - interval '30 days';
  DELETE FROM business.ended_members WHERE ended_at < now() - interval '1 year';
END $$;

REVOKE ALL ON FUNCTION business.require_owner(bytea), business.team(bytea), business.invite_teammate(bytea, text, bytea, integer),
  business.drop_teammate(uuid), business.remove_teammate(bytea, uuid) FROM PUBLIC;
