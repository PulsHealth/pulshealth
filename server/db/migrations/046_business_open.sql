-- PulsHealth for businesses: a business may have a collection listed on
-- PulsHealth Share's first screen (GET /v1/open), either for anyone to join or
-- for people who have a code from the business.
ALTER TABLE business.collections
  ADD COLUMN listed text CHECK (listed IN ('anyone', 'code'));

-- Every listed collection that is open, across businesses. Ids only; what is
-- shown is read as each business (web/lib/business/open.ts). For `anyone` it
-- has to go on, have a link for everyone that works, and no participant codes.
CREATE FUNCTION business.find_open() RETURNS TABLE (org_id uuid, collection_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT c.org_id, c.id
    FROM business.collections c
    JOIN business.organizations o ON o.id = c.org_id AND (o.ends_at IS NULL OR o.ends_at > now())
   WHERE c.status = 'open' AND (c.ends_at IS NULL OR c.ends_at > now())
     AND (c.listed = 'code'
          OR c.listed = 'anyone' AND c.definition->>'known' IS DISTINCT FROM 'code' AND c.definition->>'cadence' = 'ongoing'
             AND EXISTS (SELECT 1 FROM business.invites i WHERE i.collection_id = c.id AND i.kind = 'group' AND i.revoked_at IS NULL))
   ORDER BY lower(o.name), lower(c.title), c.id
   LIMIT 200
$$;
REVOKE ALL ON FUNCTION business.find_open() FROM PUBLIC;
