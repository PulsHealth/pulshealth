-- PulsHealth for businesses: paying for a plan through Stripe
-- (web/lib/business/billing.ts, docs/business.md "Payments").
--
-- Every business so far was approved to use its plan free, and stays so:
-- nothing here changes the plan or the end date of a business whose `billing`
-- is 'free'. An administrator chooses at approval, or later, who pays.
--
-- What Stripe says is stored, never a card: which customer and subscription,
-- the plan, the period and whether the last payment worked. business_app may
-- read its own business's row. Only the functions below write it, as web_app,
-- so a flaw in the business pages still cannot upgrade a plan.

ALTER TABLE business.organizations
  ADD COLUMN billing text NOT NULL DEFAULT 'free' CHECK (billing IN ('free', 'paid'));

CREATE TABLE business.billing (
  customer_id     text PRIMARY KEY CHECK (customer_id ~ '^cus_[A-Za-z0-9_]{1,80}$'),
  -- NULL once the business is gone: the viewer then cancels in Stripe, so
  -- that nobody is charged for a business that no longer exists.
  org_id          uuid REFERENCES business.organizations(id) ON DELETE SET NULL,
  -- False for Stripe's test mode, whose customers do not exist in live mode.
  live            boolean NOT NULL,
  subscription_id text,
  -- Stripe's word for it, or NULL before the first payment.
  status          text CHECK (status IN ('active', 'trialing', 'past_due', 'unpaid', 'paused', 'canceled')),
  plan            text CHECK (plan IN ('solo', 'team', 'organization')),
  yearly          boolean NOT NULL DEFAULT false,
  -- What a period costs, in cents: a price may have changed since for others.
  amount          integer CHECK (amount >= 0),
  period_end      timestamptz,
  cancel_at       timestamptz,
  -- When paying stopped working, until it works again.
  failed_at       timestamptz,
  -- When Stripe was asked for what is stored here. An older answer never
  -- replaces a newer one, in whatever order Stripe's events arrive.
  read_at         timestamptz NOT NULL DEFAULT '-infinity',
  checked_at      timestamptz NOT NULL DEFAULT now(),
  created_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (org_id, live)
);
ALTER TABLE business.billing ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_org ON business.billing USING (org_id = (SELECT business.current_org()))
  WITH CHECK (org_id = (SELECT business.current_org()));

-- Has a subscription in Stripe that is not over. Granted to nobody.
CREATE FUNCTION business.is_subscribed(p_org uuid) RETURNS boolean
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT EXISTS (SELECT 1 FROM business.billing WHERE org_id = p_org AND status <> 'canceled')
$$;

-- ── an administrator's choice ───────────────────────────────────────────────
-- 036's approve, and whether the business pays.
CREATE FUNCTION business.approve(p_session bytea, p_request uuid, p_name text, p_plan text, p_billing text)
RETURNS TABLE (user_id uuid, email text, has_account boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  RETURN QUERY SELECT * FROM business.approve(p_session, p_request, p_name, p_plan);
  UPDATE business.organizations o SET billing = p_billing FROM business.waitlist w WHERE w.id = p_request AND o.id = w.org_id;
END $$;

-- A free business that is to pay from now on keeps everything for 30 days,
-- which is the notice the terms promise; subscribing before then ends that.
CREATE FUNCTION business.set_billing(p_session bytea, p_org uuid, p_billing text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE now_is text;
BEGIN
  PERFORM business.require_admin(p_session);
  SELECT billing INTO now_is FROM business.organizations WHERE id = p_org FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'no such business' USING ERRCODE = 'P0002'; END IF;
  IF now_is = p_billing THEN RETURN; END IF;
  IF p_billing = 'free' AND business.is_subscribed(p_org) THEN
    RAISE EXCEPTION 'cancel the subscription in Stripe first' USING ERRCODE = '55000';
  END IF;
  UPDATE business.organizations
     SET billing = p_billing,
         ends_at = CASE WHEN p_billing = 'paid' THEN least(ends_at, now() + interval '30 days') END
   WHERE id = p_org;
END $$;

-- 036's, except that Stripe decides the plan and the end of a subscribed one.
CREATE OR REPLACE FUNCTION business.admin_update(p_session bytea, p_org uuid, p_name text, p_plan text, p_ends_at timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  PERFORM business.require_admin(p_session);
  UPDATE business.organizations o
     SET name = btrim(p_name),
         plan = CASE WHEN business.is_subscribed(o.id) THEN o.plan ELSE p_plan END,
         ends_at = CASE WHEN business.is_subscribed(o.id) THEN o.ends_at ELSE p_ends_at END
   WHERE o.id = p_org;
  IF NOT FOUND THEN RAISE EXCEPTION 'no such business' USING ERRCODE = 'P0002'; END IF;
  PERFORM business.rebalance(p_org);
END $$;

CREATE FUNCTION business.admin_billing(p_session bytea)
RETURNS TABLE (org_id uuid, billing text, customer_id text, live boolean, status text, failed_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  PERFORM business.require_admin(p_session);
  RETURN QUERY SELECT DISTINCT ON (o.id) o.id, o.billing, b.customer_id, b.live, b.status, b.failed_at
    FROM business.organizations o LEFT JOIN business.billing b ON b.org_id = o.id ORDER BY o.id, b.live DESC;
END $$;

-- ── the owner paying ────────────────────────────────────────────────────────
-- The Stripe customer of the business this session owns, if it is one that
-- pays; with p_customer, that one from now on, unless there is one already.
-- Unlike require_owner (038), also after the plan ended: paying again is how
-- a business comes back.
CREATE FUNCTION business.my_customer(p_session bytea, p_live boolean, p_customer text) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE the_org uuid; the_customer text;
BEGIN
  SELECT g.id INTO the_org
    FROM business.org_for_session(p_session) f
    JOIN auth.session_owner(p_session) o ON true
    JOIN business.staff s ON s.user_id = o.user_id AND s.org_id = f.org_id AND s.owner
    JOIN business.organizations g ON g.id = f.org_id AND g.billing = 'paid';
  IF the_org IS NULL THEN
    RAISE EXCEPTION 'only the owner of a business that pays may do this' USING ERRCODE = '42501';
  END IF;
  IF p_customer IS NOT NULL THEN
    INSERT INTO business.billing (customer_id, org_id, live) VALUES (p_customer, the_org, p_live) ON CONFLICT (org_id, live) DO NOTHING;
  END IF;
  SELECT customer_id INTO the_customer FROM business.billing WHERE org_id = the_org AND live = p_live;
  RETURN the_customer;
END $$;

-- ── what Stripe says ────────────────────────────────────────────────────────
-- Stores a customer's subscription as Stripe described it at p_read_at, and
-- what follows for the plan:
--   paid                    runs, or until the date it was cancelled for
--   a payment failed        runs for 30 days from the first failure, whatever
--                           Stripe does with the subscription meanwhile
--   cancelled by choice     ends with the time that was paid for
-- False when the customer is not one of ours, or something newer is stored.
CREATE FUNCTION business.apply_subscription(p_customer text, p_read_at timestamptz, p_subscription text, p_status text, p_plan text,
  p_yearly boolean, p_amount integer, p_period_end timestamptz, p_cancel_at timestamptz, p_ended_at timestamptz, p_failed boolean) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE b business.billing; the_failure timestamptz; the_end timestamptz;
BEGIN
  -- The business before its billing, in the order everything else locks them.
  PERFORM 1 FROM business.organizations WHERE id = (SELECT org_id FROM business.billing WHERE customer_id = p_customer) FOR UPDATE;
  SELECT * INTO b FROM business.billing WHERE customer_id = p_customer AND read_at < p_read_at FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  the_failure := CASE WHEN p_failed THEN coalesce(CASE WHEN b.subscription_id = p_subscription THEN b.failed_at END, p_ended_at, p_read_at) END;
  the_end := CASE WHEN the_failure IS NOT NULL THEN least(the_failure + interval '30 days', CASE WHEN p_status <> 'canceled' THEN p_cancel_at END)
                  WHEN p_status = 'canceled' THEN coalesce(p_ended_at, p_read_at)
                  ELSE p_cancel_at END;
  UPDATE business.billing
     SET subscription_id = p_subscription, status = p_status, plan = p_plan, yearly = p_yearly, amount = p_amount, period_end = p_period_end,
         cancel_at = p_cancel_at, failed_at = the_failure, read_at = p_read_at, checked_at = now()
   WHERE customer_id = p_customer;
  -- Never a business that was approved to pay nothing.
  UPDATE business.organizations SET plan = p_plan, ends_at = the_end WHERE id = b.org_id AND billing = 'paid';
  IF FOUND THEN PERFORM business.rebalance(b.org_id); END IF;
  RETURN true;
END $$;

-- Customers to ask Stripe about again, in case an event never arrived: once a
-- day, and each hour while a deleted business still has one. Claimed by this.
CREATE FUNCTION business.due_billing(p_live boolean) RETURNS TABLE (customer_id text, gone boolean)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  UPDATE business.billing b SET checked_at = now()
   WHERE b.live = p_live AND ((b.org_id IS NOT NULL AND b.checked_at < now() - interval '1 day')
                           OR (b.org_id IS NULL AND b.checked_at < now() - interval '1 hour'))
  RETURNING b.customer_id, b.org_id IS NULL
$$;
-- After the last subscription of a deleted business was cancelled in Stripe.
CREATE FUNCTION business.forget_customer(p_customer text) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  DELETE FROM business.billing WHERE customer_id = p_customer AND org_id IS NULL
$$;

REVOKE ALL ON FUNCTION business.is_subscribed(uuid), business.approve(bytea, uuid, text, text, text), business.set_billing(bytea, uuid, text),
  business.admin_billing(bytea), business.my_customer(bytea, boolean, text), business.due_billing(boolean), business.forget_customer(text),
  business.apply_subscription(text, timestamptz, text, text, text, boolean, integer, timestamptz, timestamptz, timestamptz, boolean) FROM PUBLIC;
