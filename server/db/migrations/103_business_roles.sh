#!/usr/bin/env bash
# Who may use schema business (036_business.sql):
#
#   web_app       only the functions that check a signed-in session (and the
#                 waitlist form's, and those that store what Stripe says),
#                 re-granted here because 099 clears the role
#   business_app  the business pages, the phone's check-in and the API. Its
#                 tables are limited to one organization by row-level security.
#                 It can read no health table, no account and no session.
#
# business_app is created only when BUSINESS_DB_PASSWORD is set; unset, an
# existing one can no longer log in. Runs on every migrate, so rotating the
# password is "edit .env, docker compose up -d".
set -euo pipefail

if [[ "${BUSINESS_DB_PASSWORD:-}" == change-me ]]; then
  echo "103_business_roles.sh: BUSINESS_DB_PASSWORD is still 'change-me' in server/.env; set it (openssl rand -hex 32)" >&2
  exit 1
fi

run() { psql -X -q -v ON_ERROR_STOP=1 --username "${POSTGRES_USER:-postgres}" --dbname "${POSTGRES_DB:-postgres}" "$@"; }

run <<'EOSQL'
DO $$ BEGIN
  IF to_regnamespace('business') IS NOT NULL AND EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'web_app') THEN
    GRANT USAGE ON SCHEMA business TO web_app;
    GRANT EXECUTE ON FUNCTION
      business.join_waitlist(text, text, text, text),
      business.admin_waitlist(bytea),
      business.admin_organizations(bytea),
      business.approve(bytea, uuid, text, text),
      business.decline(bytea, uuid[]),
      business.admin_update(bytea, uuid, text, text, timestamptz),
      business.org_for_session(bytea),
      business.team(bytea),
      business.invite_teammate(bytea, text, bytea, integer),
      business.remove_teammate(bytea, uuid),
      business.approve(bytea, uuid, text, text, text),
      business.set_billing(bytea, uuid, text),
      business.admin_billing(bytea),
      business.my_customer(bytea, boolean, text),
      business.apply_subscription(text, timestamptz, text, text, text, boolean, integer, timestamptz, timestamptz, timestamptz, boolean),
      business.due_billing(boolean),
      business.forget_customer(text)
    TO web_app;
  END IF;
END $$;
EOSQL

if [[ -z "${BUSINESS_DB_PASSWORD:-}" ]]; then
  run <<'EOSQL'
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'business_app') THEN
    ALTER ROLE business_app NOLOGIN;
  END IF;
END $$;
EOSQL
  exit 0
fi

run -v password="$BUSINESS_DB_PASSWORD" <<'EOSQL'
BEGIN;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'business_app') THEN
    CREATE ROLE business_app LOGIN;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_shdepend WHERE refclassid = 'pg_authid'::regclass
               AND refobjid = 'business_app'::regrole AND deptype = 'o') THEN
    RAISE EXCEPTION 'business_app owns database objects; refusing automatic reconciliation';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_auth_members WHERE member = 'business_app'::regrole OR roleid = 'business_app'::regrole) THEN
    RAISE EXCEPTION 'business_app has role memberships; revoke them';
  END IF;
END $$;
DROP OWNED BY business_app;
ALTER ROLE business_app
  LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS
  CONNECTION LIMIT -1 VALID UNTIL 'infinity' PASSWORD :'password';
ALTER ROLE business_app RESET ALL;
ALTER ROLE business_app SET search_path = business;

GRANT CONNECT ON DATABASE :"DBNAME" TO business_app;
GRANT USAGE ON SCHEMA business TO business_app;
GRANT SELECT ON business.organizations, business.billing TO business_app;
GRANT SELECT, INSERT ON business.agreements TO business_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON
  business.sign_codes, business.collections, business.invites, business.members, business.member_types,
  business.member_days, business.events, business.api_keys, business.webhooks, business.deliveries,
  business.messages, business.surveys, business.survey_done, business.requests, business.request_answers
TO business_app;
GRANT EXECUTE ON FUNCTION
  business.current_org(), business.rebalance(uuid), business.find_key(bytea), business.find_invite(bytea),
  business.find_member(bytea), business.find_fix(bytea), business.find_logo(uuid), business.find_notice(uuid), business.find_open(), business.due_organizations(interval)
TO business_app;
-- An organization's name and plan are the administrator's to change
-- (business.admin_update), or Stripe's (business.apply_subscription), so a flaw in the business pages cannot upgrade one
-- or rename it to somebody else.
GRANT UPDATE (privacy_url, privacy_text, consent_text, logo, logo_type, notified_at_people, alerts, alerted_at) ON business.organizations TO business_app;

DO $$
DECLARE bad text;
BEGIN
  -- Nothing outside schema business, however it was granted.
  SELECT string_agg(c.oid::regclass::text, ', ') INTO bad
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f') AND n.nspname IN ('public', 'auth', 'web', 'collections')
     AND (has_any_column_privilege('business_app', c.oid, 'SELECT') OR has_any_column_privilege('business_app', c.oid, 'INSERT')
          OR has_any_column_privilege('business_app', c.oid, 'UPDATE') OR has_table_privilege('business_app', c.oid, 'DELETE'))
     AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0
                    AND (n.nspname <> 'public' OR a.attname = 'user_id'));
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'business_app can reach tables outside schema business: %', bad;
  END IF;
  SELECT string_agg(c.relname, ', ') INTO bad
    FROM pg_class c WHERE c.relnamespace = 'business'::regnamespace AND c.relkind = 'r' AND NOT c.relrowsecurity;
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'schema business has a table without row-level security: %', bad;
  END IF;
  -- A definer function that takes a session is web_app's, never this role's.
  SELECT string_agg(p.proname, ', ') INTO bad
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE p.prosecdef AND n.nspname IN ('public', 'auth', 'web', 'collections', 'business')
     AND has_function_privilege('business_app', p.oid, 'EXECUTE') AND has_schema_privilege('business_app', n.oid, 'USAGE')
     AND NOT (n.nspname = 'business' AND p.proname IN ('find_key', 'find_invite', 'find_member', 'find_fix', 'find_logo', 'find_notice', 'find_open', 'due_organizations'));
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'business_app can run functions it should not: %', bad;
  END IF;
END $$;
COMMIT;
EOSQL
