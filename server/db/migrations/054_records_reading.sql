-- Reading what Android and other platforms sent: a day's number, a night's
-- stages and what was measured during a workout. The product API and the web
-- viewer call the same functions, so they cannot disagree.
--
-- Every function runs with its caller's rights and names no schema, so for
-- web_app it reads the per-user views in schema `web` and for the others the
-- tables. The time zone is an argument because web_app cannot look one up.
--
-- One rule holds in all of them: two streams (one app writing for one device)
-- can hold the same walk, so a number comes from one stream, never from adding
-- several up.

-- Which of a phone's own functions makes the value of a day by a daily rule.
CREATE FUNCTION record_daily_func(p_rule text) RETURNS text
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
  SELECT CASE p_rule WHEN 'sum' THEN 'sum' WHEN 'mean' THEN 'average' WHEN 'last' THEN 'mostRecent' WHEN 'max' THEN 'max' END
$$;

-- One row per local day with data, by the metric's daily rule. For a sum, the
-- platform's own total wins where it sent one: it has already removed the
-- overlap between a phone and a watch. Otherwise the stream with the highest
-- total. For the other rules: the stream with the newest reading (last), the
-- highest one (max), the longest time in minutes (duration), or the most
-- readings (mean, and none, whose value is their number). A day's value that
-- the phone worked out is used where there is nothing else, and for a sum
-- before any stream, since the overlap is gone from it too.
CREATE FUNCTION record_days(p_user uuid, p_metric integer, p_from date, p_to date, p_zone text)
RETURNS TABLE (day date, value float8, low float8, high float8, readings bigint, stream_id integer, platform_total boolean)
LANGUAGE sql STABLE PARALLEL SAFE AS $$
  WITH rule AS (
    SELECT m.daily_rule AS name FROM metrics m WHERE m.metric_id = p_metric
  ), slots AS (
    -- Five minutes at a time, so that the thousand heart rates of a workout do
    -- not outweigh the rest of the day in its mean.
    SELECT (r.start_ts AT TIME ZONE p_zone)::date AS d, r.stream_id AS stream,
           count(*) AS n, min(r.value) AS lo, max(r.value) AS hi, sum(r.value) AS total, avg(r.value) AS mean,
           last(r.value, r.start_ts) AS newest, max(r.start_ts) AS newest_ts,
           sum(extract(epoch FROM r.end_ts - r.start_ts)) AS seconds
      FROM readings r
     WHERE r.user_id = p_user AND r.metric_id = p_metric
       AND r.start_ts >= (p_from::timestamp AT TIME ZONE p_zone)
       AND r.start_ts < ((p_to + 1)::timestamp AT TIME ZONE p_zone)
     GROUP BY 1, 2, time_bucket('5 minutes', r.start_ts)
  ), per_stream AS (
    SELECT d, stream, sum(n)::bigint AS n, min(lo) AS lo, max(hi) AS hi, sum(total) AS total, avg(mean) AS mean,
           last(newest, newest_ts) AS newest, max(newest_ts) AS newest_ts, (sum(seconds) / 60)::float8 AS minutes
      FROM slots GROUP BY d, stream
  ), chosen AS (
    SELECT DISTINCT ON (s.d) s.*, rule.name AS rule
      FROM per_stream s CROSS JOIN rule
     ORDER BY s.d,
              CASE rule.name WHEN 'sum' THEN s.total WHEN 'duration' THEN s.minutes WHEN 'max' THEN s.hi
                             WHEN 'last' THEN extract(epoch FROM s.newest_ts)::float8 ELSE s.n::float8 END DESC,
              s.stream
  ), totals AS (
    SELECT t.day AS d, max(t.value) AS total
      FROM platform_totals t CROSS JOIN rule
     WHERE t.user_id = p_user AND t.metric_id = p_metric AND rule.name = 'sum'
       AND t.day BETWEEN p_from AND p_to AND t.value IS NOT NULL
     GROUP BY 1
  ), worked_out AS (
    SELECT a.day AS d,
           last(a.value, a.updated_at) FILTER (WHERE a.func = record_daily_func(rule.name)) AS value,
           last(a.value, a.updated_at) FILTER (WHERE a.func = 'min') AS lo,
           last(a.value, a.updated_at) FILTER (WHERE a.func = 'max') AS hi
      FROM platform_aggregates a CROSS JOIN rule
     WHERE a.user_id = p_user AND a.metric_id = p_metric AND a.interval_unit = 'day' AND a.interval_value = 1
       AND a.day BETWEEN p_from AND p_to AND a.value IS NOT NULL
     GROUP BY 1
    HAVING bool_or(a.func = record_daily_func(rule.name))
  ), platform AS (
    SELECT coalesce(t.d, w.d) AS d, coalesce(t.total, w.value) AS value, w.lo, w.hi
      FROM totals t FULL JOIN worked_out w ON w.d = t.d
  ), days AS (
    SELECT coalesce(c.d, p.d) AS d, c.stream, c.n, coalesce(c.lo, p.lo) AS lo, coalesce(c.hi, p.hi) AS hi, p.value AS own,
           CASE c.rule WHEN 'sum' THEN c.total WHEN 'duration' THEN c.minutes WHEN 'max' THEN c.hi
                       WHEN 'last' THEN c.newest WHEN 'mean' THEN c.mean ELSE c.n::float8 END AS counted,
           p.d IS NOT NULL AND (c.d IS NULL OR c.rule = 'sum') AS from_platform
      FROM chosen c FULL JOIN platform p ON p.d = c.d
  )
  SELECT d, CASE WHEN from_platform THEN own ELSE counted END, lo, hi, coalesce(n, 0),
         CASE WHEN NOT from_platform THEN stream END, from_platform
    FROM days
$$;

-- The metrics that have readings, or days the phone worked out, and the newest
-- value of each.
CREATE FUNCTION record_metrics(p_user uuid)
RETURNS TABLE (metric_id integer, first_ts timestamptz, last_ts timestamptz, latest float8)
LANGUAGE sql STABLE PARALLEL SAFE AS $$
  SELECT m.metric_id, least(a.start_ts, g.first_ts), coalesce(z.start_ts, g.last_ts), coalesce(z.value, g.latest)
    FROM metrics m
    LEFT JOIN LATERAL (SELECT r.start_ts FROM readings r
      WHERE r.user_id = p_user AND r.metric_id = m.metric_id ORDER BY r.start_ts LIMIT 1) a ON true
    LEFT JOIN LATERAL (SELECT r.start_ts, r.value FROM readings r
      WHERE r.user_id = p_user AND r.metric_id = m.metric_id ORDER BY r.start_ts DESC LIMIT 1) z ON true
    LEFT JOIN LATERAL (SELECT min(x.start_ts) AS first_ts, max(x.start_ts) AS last_ts, last(x.value, x.start_ts) AS latest
      FROM platform_aggregates x
     WHERE x.user_id = p_user AND x.metric_id = m.metric_id AND x.interval_unit = 'day' AND x.interval_value = 1
       AND x.func = record_daily_func(m.daily_rule) AND x.value IS NOT NULL) g ON true
   WHERE a.start_ts IS NOT NULL OR g.first_ts IS NOT NULL
$$;

-- The stages of every sleep session that ends in [p_from, p_to), one row each.
-- A session without stages is one row of `asleep` for its whole length.
CREATE FUNCTION record_sleep(p_user uuid, p_from timestamptz, p_to timestamptz)
RETURNS TABLE (start_ts timestamptz, end_ts timestamptz, stage text, stream_id integer, end_offset_s integer)
LANGUAGE sql STABLE PARALLEL SAFE AS $$
  WITH sessions AS (
    SELECT r.record_id, r.start_ts, r.end_ts, r.stream_id, r.end_offset_s
      FROM records r
     WHERE r.user_id = p_user AND r.deleted_at IS NULL
       AND r.external_type_id IN (SELECT e.external_type_id FROM external_types e WHERE e.name = 'SleepSessionRecord')
       -- Bounded by the start for the index; no night is longer than two days.
       AND r.start_ts >= p_from - interval '2 days' AND r.start_ts < p_to
       AND r.end_ts >= p_from AND r.end_ts < p_to
  ), stages AS (
    SELECT x.record_id, x.start_ts, x.end_ts, x.value
      FROM readings x
     WHERE x.user_id = p_user
       AND x.metric_id = (SELECT m.metric_id FROM metrics m WHERE m.key = 'sleep_stage')
       AND x.start_ts >= p_from - interval '2 days' AND x.start_ts < p_to
  )
  SELECT coalesce(x.start_ts, s.start_ts), coalesce(x.end_ts, s.end_ts),
         CASE WHEN x.record_id IS NULL THEN 'asleep' ELSE coalesce((
           SELECT CASE v.key WHEN 'awake_in_bed' THEN 'awake' WHEN 'out_of_bed' THEN 'awake' ELSE v.key END
             FROM metrics m, jsonb_each_text(m.states) v
            WHERE m.key = 'sleep_stage' AND v.value::float8 = x.value), 'unknown') END,
         s.stream_id, s.end_offset_s
    FROM sessions s LEFT JOIN stages x ON x.record_id = s.record_id
$$;

-- What was measured from p_start to p_end, one row per metric with readings:
-- a workout's own record holds no numbers. From the app that wrote the workout
-- where it has any, else from the stream with the highest total (sums) or the
-- most readings.
CREATE FUNCTION record_span(p_user uuid, p_metrics integer[], p_start timestamptz, p_end timestamptz, p_stream integer)
RETURNS TABLE (metric_id integer, stream_id integer, total float8, mean float8, low float8, high float8, readings bigint)
LANGUAGE sql STABLE PARALLEL SAFE AS $$
  SELECT DISTINCT ON (x.metric_id) x.metric_id, x.stream_id,
         CASE WHEN m.daily_rule = 'sum' THEN x.total END,
         CASE WHEN m.daily_rule <> 'sum' THEN x.mean END,
         CASE WHEN m.daily_rule <> 'sum' THEN x.lo END,
         CASE WHEN m.daily_rule <> 'sum' THEN x.hi END,
         x.n
    FROM (
      SELECT r.metric_id, r.stream_id, sum(r.value) AS total, avg(r.value) AS mean,
             min(r.value) AS lo, max(r.value) AS hi, count(*) AS n
        FROM readings r
       WHERE r.user_id = p_user AND r.metric_id = ANY (p_metrics)
         -- Nine tenths of it inside: an app rarely starts both at the same
         -- moment, but the steps of a whole hour are not a workout's. So none
         -- can begin earlier than the workout's length before it.
         AND r.start_ts >= p_start - (p_end - p_start) AND r.start_ts <= p_end
         AND r.end_ts >= p_start
         AND least(r.end_ts, p_end) - greatest(r.start_ts, p_start) >= (r.end_ts - r.start_ts) * 0.9
       GROUP BY 1, 2
    ) x
    JOIN metrics m ON m.metric_id = x.metric_id AND m.kind = 'quantity'
    JOIN data_streams s ON s.stream_id = x.stream_id
   ORDER BY x.metric_id,
            (s.app_id = (SELECT o.app_id FROM data_streams o WHERE o.stream_id = p_stream)) DESC NULLS LAST,
            CASE WHEN m.daily_rule = 'sum' THEN x.total ELSE x.n::float8 END DESC,
            x.stream_id
$$;

-- The viewer's per-user views (015), now with these tables.
CREATE OR REPLACE FUNCTION puls_create_web_views() RETURNS void
LANGUAGE plpgsql AS $fn$
BEGIN
  -- No CASCADE: something unexpected that depends on these should stop the
  -- run loudly, not vanish with them.
  DROP VIEW IF EXISTS web.users, web.quantity_samples, web.category_samples,
    web.workouts, web.sources, web.workout_route_points, web.workout_series_points,
    web.activity_summaries, web.metric_daily,
    web.records, web.readings, web.record_routes, web.platform_totals,
    web.platform_aggregates,
    web.data_streams, web.data_stores, web.data_devices;

  CREATE VIEW web.users WITH (security_barrier) AS
    SELECT * FROM public.users WHERE id = (SELECT puls_viewer_user());

  CREATE VIEW web.quantity_samples WITH (security_barrier) AS
    SELECT * FROM public.quantity_samples WHERE user_id = (SELECT puls_viewer_user());

  CREATE VIEW web.category_samples WITH (security_barrier) AS
    SELECT * FROM public.category_samples WHERE user_id = (SELECT puls_viewer_user());

  CREATE VIEW web.workouts WITH (security_barrier) AS
    SELECT * FROM public.workouts WHERE user_id = (SELECT puls_viewer_user());

  -- `sources` has no user_id, but it is not a neutral lookup: its names are
  -- device names ("<name>'s Apple Watch") and its bundle ids name the apps
  -- someone uses, for everyone on the server. The viewer only joins it for a
  -- workout's source, so only the sources the viewer's own workouts name.
  -- (sample_types stays a plain grant: it is the list of HealthKit
  -- identifiers seen on this server, and the viewer's queries join it by
  -- identifier.)
  CREATE VIEW web.sources WITH (security_barrier) AS
    SELECT s.* FROM public.sources s
     WHERE EXISTS (SELECT 1 FROM public.workouts w
                    WHERE w.source_id = s.source_id
                      AND w.user_id = (SELECT puls_viewer_user()));

  CREATE VIEW web.workout_route_points WITH (security_barrier) AS
    SELECT * FROM public.workout_route_points WHERE user_id = (SELECT puls_viewer_user());

  CREATE VIEW web.workout_series_points WITH (security_barrier) AS
    SELECT * FROM public.workout_series_points WHERE user_id = (SELECT puls_viewer_user());

  CREATE VIEW web.activity_summaries WITH (security_barrier) AS
    SELECT * FROM public.activity_summaries WHERE user_id = (SELECT puls_viewer_user());

  -- metric_daily (009) reads the quantity_rollups continuous aggregate, which
  -- cannot be filtered per role any other way. 009 is re-runnable and
  -- replaces its view in place (CREATE OR REPLACE); that keeps working under
  -- this one while its column list only grows. A 009 change that drops or
  -- retypes a column has to DROP VIEW IF EXISTS web.metric_daily first (the
  -- next 099 run recreates it).
  CREATE VIEW web.metric_daily WITH (security_barrier) AS
    SELECT * FROM public.metric_daily WHERE user_id = (SELECT puls_viewer_user());

  -- What Android and other platforms sent (052).
  CREATE VIEW web.records WITH (security_barrier) AS
    SELECT * FROM public.records WHERE user_id = (SELECT puls_viewer_user());

  CREATE VIEW web.readings WITH (security_barrier) AS
    SELECT * FROM public.readings WHERE user_id = (SELECT puls_viewer_user());

  CREATE VIEW web.platform_totals WITH (security_barrier) AS
    SELECT * FROM public.platform_totals WHERE user_id = (SELECT puls_viewer_user());

  CREATE VIEW web.platform_aggregates WITH (security_barrier) AS
    SELECT * FROM public.platform_aggregates WHERE user_id = (SELECT puls_viewer_user());

  CREATE VIEW web.data_streams WITH (security_barrier) AS
    SELECT * FROM public.data_streams WHERE user_id = (SELECT puls_viewer_user());

  CREATE VIEW web.data_stores WITH (security_barrier) AS
    SELECT * FROM public.data_stores WHERE user_id = (SELECT puls_viewer_user());

  CREATE VIEW web.data_devices WITH (security_barrier) AS
    SELECT * FROM public.data_devices WHERE user_id = (SELECT puls_viewer_user());

  -- A path has no user_id of its own: it is its record's.
  CREATE VIEW web.record_routes WITH (security_barrier) AS
    SELECT p.* FROM public.record_routes p
     WHERE EXISTS (SELECT 1 FROM public.records r
                    WHERE r.record_id = p.record_id
                      AND r.user_id = (SELECT puls_viewer_user()));
END
$fn$;

