-- PulsHealth for businesses: Solo, a smaller plan that covers 15 people, and
-- that size on the waitlist form.
ALTER TABLE business.organizations
  DROP CONSTRAINT organizations_plan_check,
  ADD CONSTRAINT organizations_plan_check CHECK (plan IN ('solo', 'team', 'organization'));
ALTER TABLE business.waitlist
  DROP CONSTRAINT waitlist_people_check,
  ADD CONSTRAINT waitlist_people_check CHECK (people IN ('up_to_15', 'up_to_50', '51_to_1000', 'more', 'not_sure'));

-- As in 036, with each plan's number of people (web/lib/business/plans.ts has
-- the same numbers); Organization has none and covers everyone.
CREATE OR REPLACE FUNCTION business.rebalance(p_org uuid) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE the_plan text; most integer;
BEGIN
  SELECT plan INTO the_plan FROM business.organizations WHERE id = p_org FOR UPDATE;
  most := CASE the_plan WHEN 'solo' THEN 15 WHEN 'team' THEN 50 END;
  WITH wanted AS (
    SELECT id, state IN ('joined', 'paused', 'done') AND (the_plan = 'organization' OR
             row_number() OVER (ORDER BY state IN ('joined', 'paused', 'done') DESC, covered DESC, joined_at, id) <= most) AS covered
      FROM business.members WHERE org_id = p_org
  )
  UPDATE business.members m SET covered = w.covered
    FROM wanted w WHERE m.id = w.id AND m.covered IS DISTINCT FROM w.covered;
END $$;
