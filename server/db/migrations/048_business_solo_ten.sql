-- PulsHealth for businesses: Solo covers 10 people instead of 15, and the
-- waitlist form offers that size. 'up_to_15' stays for who already asked.
ALTER TABLE business.waitlist
  DROP CONSTRAINT waitlist_people_check,
  ADD CONSTRAINT waitlist_people_check CHECK (people IN ('up_to_10', 'up_to_15', 'up_to_50', '51_to_1000', 'more', 'not_sure'));

-- As in 042, with the new number (web/lib/business/plans.ts has the same).
CREATE OR REPLACE FUNCTION business.rebalance(p_org uuid) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE the_plan text; most integer;
BEGIN
  SELECT plan INTO the_plan FROM business.organizations WHERE id = p_org FOR UPDATE;
  most := CASE the_plan WHEN 'solo' THEN 10 WHEN 'team' THEN 50 END;
  WITH wanted AS (
    SELECT id, state IN ('joined', 'paused', 'done') AND (the_plan = 'organization' OR
             row_number() OVER (ORDER BY state IN ('joined', 'paused', 'done') DESC, covered DESC, joined_at, id) <= most) AS covered
      FROM business.members WHERE org_id = p_org
  )
  UPDATE business.members m SET covered = w.covered
    FROM wanted w WHERE m.id = w.id AND m.covered IS DISTINCT FROM w.covered;
END $$;
