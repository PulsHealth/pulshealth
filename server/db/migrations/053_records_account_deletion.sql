-- Deleting an account also deletes its records from Android and other platforms.
-- The whole function from 027_account_deletion.sql with those tables added.
CREATE OR REPLACE FUNCTION auth.purge_user_data(p_user uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  caller  record;
  counts  jsonb := '{}'::jsonb;
  n       bigint;
  lo      timestamptz;
  hi      timestamptz;
  types   smallint[];
  srcs    smallint[];
  used    smallint[];
  wks     uuid[];
  mat     text;
BEGIN
  IF p_user = '5ea4d000-0000-4000-8000-000000000001'::uuid
     OR EXISTS (SELECT 1 FROM auth.deletion_policy WHERE default_user_id = p_user)
     OR EXISTS (SELECT 1 FROM auth.device_pairing_policy WHERE demo_user_id = p_user)
     OR EXISTS (SELECT 1 FROM auth.accounts WHERE user_id = p_user AND is_admin) THEN
    RAISE EXCEPTION 'protected account' USING ERRCODE = '42501';
  END IF;
  -- Lock the user row: every insert that names this user (an account from
  -- an invite, a sync token, a batch) checks its foreign key with a lock
  -- that waits on this one, then fails once the row is gone. NOWAIT, so a
  -- second purge of the same user (an administrator retrying after the page
  -- timed out) fails at once instead of holding a connection while it waits.
  PERFORM 1 FROM public.users WHERE id = p_user FOR UPDATE NOWAIT;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'no user %', p_user USING ERRCODE = 'P0002';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.accounts WHERE user_id = p_user AND disabled_at IS NULL) THEN
    RAISE EXCEPTION 'disable the account first' USING ERRCODE = '55000';
  END IF;

  UPDATE public.device_tokens SET status = 'revoked', revoked_at = now()
   WHERE user_id = p_user AND status = 'active';
  -- Same as ingest's InsertBatch: deleting from compressed chunks may
  -- decompress more tuples than the default per-transaction cap.
  PERFORM set_config('timescaledb.max_tuples_decompressed_per_dml_transaction', '0', true);

  SELECT min(start_ts), max(start_ts), array_agg(DISTINCT type_id), array_agg(DISTINCT source_id)
    INTO lo, hi, types, srcs FROM public.quantity_samples WHERE user_id = p_user;
  -- Every source the user's rows name, for the scrub at the end.
  SELECT coalesce(array_agg(DISTINCT s), '{}') INTO srcs FROM (
    SELECT unnest(srcs) AS s
    UNION SELECT source_id FROM public.category_samples       WHERE user_id = p_user
    UNION SELECT source_id FROM public.workouts               WHERE user_id = p_user
    UNION SELECT source_id FROM public.heartbeat_series       WHERE user_id = p_user
    UNION SELECT source_id FROM public.ecg_samples            WHERE user_id = p_user
    UNION SELECT source_id FROM public.state_of_mind          WHERE user_id = p_user
    UNION SELECT source_id FROM public.medication_dose_events WHERE user_id = p_user
  ) x WHERE s IS NOT NULL;
  IF lo IS NOT NULL THEN
    DELETE FROM public.quantity_samples
     WHERE user_id = p_user AND type_id = ANY (types) AND start_ts BETWEEN lo AND hi;
    GET DIAGNOSTICS n = ROW_COUNT;
  ELSE
    n := 0;
  END IF;
  counts := counts || jsonb_build_object('quantity_samples', n);

  -- workout_series_points is segmented by workout, so naming the workouts
  -- opens only their batches. Taken from the points themselves, not from
  -- workouts: ingest stores points whose workout row is missing or another
  -- user's, and one left behind would stop the user row's delete below.
  SELECT coalesce(array_agg(DISTINCT workout_uuid), '{}') INTO wks
    FROM public.workout_series_points WHERE user_id = p_user;
  DELETE FROM public.workout_series_points WHERE workout_uuid = ANY (wks) AND user_id = p_user;
  GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('workout_series_points', n);
  DELETE FROM public.workout_route_points  WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('workout_route_points', n);
  DELETE FROM public.category_samples      WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('category_samples', n);
  DELETE FROM public.workouts              WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('workouts', n);
  DELETE FROM public.heartbeat_series      WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('heartbeat_series', n);
  DELETE FROM public.ecg_samples           WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('ecg_samples', n);
  DELETE FROM public.state_of_mind         WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('state_of_mind', n);
  DELETE FROM public.medication_dose_events WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('medication_dose_events', n);
  DELETE FROM public.aggregate_samples     WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('aggregate_samples', n);
  DELETE FROM public.activity_summaries    WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('activity_summaries', n);
  DELETE FROM public.deleted_samples       WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('deleted_samples', n);

  -- The continuous aggregate's own rows for this user, which a refresh
  -- would only clear on its next run (and Grafana reads meanwhile).
  SELECT format('%I.%I', materialization_hypertable_schema, materialization_hypertable_name)
    INTO mat FROM timescaledb_information.continuous_aggregates
   WHERE view_schema = 'public' AND view_name = 'quantity_rollups';
  IF mat IS NOT NULL THEN
    EXECUTE format('DELETE FROM %s WHERE user_id = $1', mat) USING p_user;
    GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('quantity_rollups', n);
  END IF;

  -- Device and app names are personal ("Pat's iPhone"), but `sources` is
  -- shared and has no user: blank the name of each source no one else's
  -- records still use. A rename, not a delete, so no table has to check its
  -- foreign keys. The new name is random, so no uploaded source can already
  -- hold it and fail the unique key. The rows are locked first (renaming a
  -- uniquely indexed column conflicts with a foreign-key check), so an
  -- upload starting to use one of them waits the second or two this takes
  -- rather than slipping in between the check and the rename.
  PERFORM 1 FROM public.sources WHERE source_id = ANY (srcs) FOR UPDATE;
  SELECT coalesce(array_agg(DISTINCT u), '{}') INTO used FROM (
    SELECT source_id AS u FROM public.quantity_samples WHERE source_id = ANY (srcs)
    UNION SELECT source_id FROM public.category_samples       WHERE source_id = ANY (srcs)
    UNION SELECT source_id FROM public.workouts               WHERE source_id = ANY (srcs)
    UNION SELECT source_id FROM public.heartbeat_series       WHERE source_id = ANY (srcs)
    UNION SELECT source_id FROM public.ecg_samples            WHERE source_id = ANY (srcs)
    UNION SELECT source_id FROM public.state_of_mind          WHERE source_id = ANY (srcs)
    UNION SELECT source_id FROM public.medication_dose_events WHERE source_id = ANY (srcs)
  ) x;
  UPDATE public.sources SET name = 'removed-' || gen_random_uuid()
   WHERE source_id = ANY (srcs) AND NOT source_id = ANY (used);
  GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('sources_blanked', n);

  -- Records from Android and other platforms (052_records.sql). readings is
  -- segmented by user, so naming the user opens only their batches; routes
  -- go with their records.
  DELETE FROM public.readings              WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('readings', n);
  DELETE FROM public.platform_totals       WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('platform_totals', n);
  DELETE FROM public.platform_aggregates   WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('platform_aggregates', n);
  DELETE FROM public.platform_profiles     WHERE user_id = p_user;
  DELETE FROM public.records               WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('records', n);
  DELETE FROM public.record_uploads        WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('record_uploads', n);
  DELETE FROM public.data_streams          WHERE user_id = p_user;
  DELETE FROM public.data_devices          WHERE user_id = p_user;
  DELETE FROM public.data_stores           WHERE user_id = p_user;

  DELETE FROM public.batches               WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('batches', n);
  DELETE FROM public.ingest_rejections     WHERE user_id = p_user::text; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('ingest_rejections', n);
  DELETE FROM public.device_tokens         WHERE user_id = p_user; GET DIAGNOSTICS n = ROW_COUNT; counts := counts || jsonb_build_object('device_tokens', n);
  DELETE FROM auth.invites                 WHERE user_id = p_user;
  DELETE FROM auth.signup_requests         WHERE user_id = p_user;
  DELETE FROM auth.accounts                WHERE user_id = p_user;
  -- Last (self_service_users goes with it, by cascade): a table holding this
  -- user that the list above missed keeps its foreign key and fails this
  -- loudly instead of leaving data behind.
  DELETE FROM public.users                 WHERE id = p_user;
  RETURN counts;
END
$$;
REVOKE ALL ON FUNCTION auth.purge_user_data(uuid) FROM PUBLIC;
