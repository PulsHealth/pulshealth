-- Changes to how a business accepts the terms (036_business.sql).
--
-- A business's privacy notice as text, for one that has no page of its own to
-- link to. The viewer shows it at /business/notice/<organization>, and every
-- invitation links there (docs/business.md). One or the other is set: saving
-- the text clears privacy_url, saving a link clears privacy_text.

ALTER TABLE business.organizations
  ADD COLUMN privacy_text text CHECK (char_length(privacy_text) BETWEEN 1 AND 50000);

-- Who is signing, typed with the agreement and kept until their code comes back.
ALTER TABLE business.sign_codes
  ADD COLUMN name text NOT NULL DEFAULT '' CHECK (char_length(name) <= 120);

-- Public, like the logo: people read it before they join.
CREATE FUNCTION business.find_notice(p_org uuid) RETURNS TABLE (name text, privacy_text text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT name, privacy_text FROM business.organizations WHERE id = p_org AND privacy_text IS NOT NULL
$$;
REVOKE ALL ON FUNCTION business.find_notice(uuid) FROM PUBLIC;
