-- PulsHealth for businesses: how people say who they are. A business chooses
-- per collection whether the app asks for a name, an email address, both or a
-- code (`known` in the definition, web/lib/business/definition.ts), and may
-- approve each person who joins by the one link for everyone before their
-- phone gets anything to send with.
ALTER TABLE business.collections
  -- Not part of what people agree to, so it may change at any time.
  ADD COLUMN approve boolean NOT NULL DEFAULT false;

ALTER TABLE business.members
  -- What the person typed; nobody checked that it is theirs.
  ADD COLUMN email text NOT NULL DEFAULT '' CHECK (char_length(email) <= 254),
  DROP CONSTRAINT members_state_check,
  -- `asked`: waits for the business to approve or remove them.
  ADD CONSTRAINT members_state_check CHECK (state IN ('asked', 'joined', 'paused', 'done', 'left', 'removed')),
  DROP CONSTRAINT members_status_check,
  ADD CONSTRAINT members_status_check CHECK (status IN
    ('asked', 'waiting', 'active', 'quiet', 'check_access', 'limited', 'server_refused', 'paused', 'done', 'left', 'removed'));

-- As in 038, and the daily email also goes out for someone who waits for approval.
CREATE OR REPLACE FUNCTION business.due_organizations(p_quiet interval) RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT org_id FROM business.members
   WHERE state = 'joined' AND first_data_at IS NOT NULL AND status <> 'quiet' AND last_checkin_at < now() - p_quiet
  UNION SELECT org_id FROM business.collections WHERE status = 'open' AND ends_at <= now()
  UNION SELECT org_id FROM business.deliveries WHERE next_at <= now()
  UNION SELECT o.id FROM business.organizations o
   WHERE o.alerts AND o.alerted_at < now() - interval '1 day' AND (o.ends_at IS NULL OR o.ends_at > now())
     AND EXISTS (SELECT 1 FROM business.members m JOIN business.collections c ON c.id = m.collection_id AND c.status = 'open'
                  WHERE m.org_id = o.id AND m.status IN ('asked', 'check_access', 'quiet', 'server_refused', 'limited') AND m.status_since > o.alerted_at)
$$;
