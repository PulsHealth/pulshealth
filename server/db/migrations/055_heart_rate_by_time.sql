-- A day's heart rate counts time, not readings, where metric_daily has to work
-- it out from raw samples. The phone's own daily average still comes first, and
-- Health already averages that over time. Only the view changes; no stored data
-- does. The rest of the function is 026's.
CREATE OR REPLACE FUNCTION public.puls_create_metric_daily() RETURNS void
LANGUAGE plpgsql
SET search_path = pg_catalog, public, pg_temp
AS $fn$
BEGIN
CREATE OR REPLACE VIEW public.metric_daily AS
WITH type_semantics AS (
  SELECT type_id,
         CASE WHEN bool_or(agg_func = 'sum') THEN 'cumulative'
              WHEN bool_or(agg_func = 'average') THEN 'discrete' END AS semantic
  FROM public.aggregate_series
  GROUP BY type_id
  HAVING bool_or(agg_func IN ('sum', 'average'))
),
candidates AS (
  SELECT t.identifier, s.type_id, b.user_id,
         calendar.local_start::date AS day,
         b.value,
         1 AS tier, b.updated_at, b.bucket_start
  FROM public.aggregate_samples b
  JOIN public.aggregate_series s USING (series_id)
  JOIN type_semantics ts USING (type_id)
  JOIN public.sample_types t ON t.type_id = s.type_id
  JOIN public.users u ON u.id = b.user_id
  LEFT JOIN public.temporal_contexts tc ON tc.temporal_context_id = b.bucket_start_temporal_context_id
  LEFT JOIN public.temporal_contexts ec ON ec.temporal_context_id = b.bucket_end_temporal_context_id
  CROSS JOIN LATERAL (
    SELECT
      CASE WHEN tc.temporal_context_id IS NOT NULL
           THEN (b.bucket_start AT TIME ZONE 'UTC') + make_interval(secs => tc.utc_offset_seconds)
           ELSE b.bucket_start AT TIME ZONE coalesce(u.time_zone, public.puls_time_zone()) END AS local_start,
      CASE WHEN ec.temporal_context_id IS NOT NULL
           THEN (b.bucket_end AT TIME ZONE 'UTC') + make_interval(secs => ec.utc_offset_seconds)
           WHEN tc.temporal_context_id IS NOT NULL THEN
             CASE WHEN EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = tc.time_zone_id)
                  THEN b.bucket_end AT TIME ZONE tc.time_zone_id
                  ELSE (b.bucket_end AT TIME ZONE 'UTC') + make_interval(secs => tc.utc_offset_seconds) END
           ELSE b.bucket_end AT TIME ZONE coalesce(u.time_zone, public.puls_time_zone()) END AS local_end
  ) calendar
  WHERE b.value IS NOT NULL
    AND s.interval_value = 1
    AND s.interval_unit = 'day'
    AND s.device_filter = 'all'
    -- Preserve deployed 023's recording-quality rule: a one-day series may
    -- retain clipped/misaligned buckets from an older anchor. Only complete
    -- local midnight-to-midnight days enter the headline, using recorded
    -- phone context for travel and the account zone for legacy buckets.
    -- Separate boundary offsets preserve 23/25-hour (and half-hour) DST days.
    AND calendar.local_start = calendar.local_start::date::timestamp
    AND calendar.local_end = (calendar.local_start::date + 1)::timestamp
    AND (tc.temporal_context_id IS NULL OR ec.temporal_context_id IS NULL
         OR tc.time_zone_id = ec.time_zone_id)
    AND ((ts.semantic = 'cumulative' AND s.agg_func = 'sum')
      OR (ts.semantic = 'discrete' AND s.agg_func = 'average'))
  UNION ALL
  SELECT t.identifier, ts.type_id, d.user_id, d.day, d.value,
         2, NULL::timestamptz, NULL::timestamptz
  FROM type_semantics ts
  JOIN public.sample_types t ON t.type_id = ts.type_id
  CROSS JOIN LATERAL (
    SELECT per_source.user_id, per_source.day,
           CASE WHEN ts.semantic = 'cumulative'
                THEN (array_agg(per_source.value ORDER BY per_source.value DESC))[1]
                ELSE sum(per_source.total) / nullif(sum(per_source.n), 0) END AS value
    FROM (
      SELECT r.user_id, r.source_id, parts.day,
             CASE WHEN ts.semantic = 'cumulative' THEN sum(parts.total)
                  ELSE sum(parts.total) / nullif(sum(parts.n), 0) END AS value,
             sum(parts.total) AS total, sum(parts.n) AS n
      FROM public.quantity_rollups r
      JOIN public.users u ON u.id = r.user_id
      CROSS JOIN LATERAL (
        SELECT coalesce(u.time_zone, public.puls_time_zone()) AS zone
      ) z
      CROSS JOIN LATERAL (
        SELECT (r.bucket AT TIME ZONE z.zone)::date AS first_day,
               ((r.bucket + interval '1 hour' - interval '1 microsecond') AT TIME ZONE z.zone)::date AS last_day
      ) bounds
      CROSS JOIN LATERAL (
        -- Most hourly rollups lie within one account day. Retain that cheap
        -- path. Fractional-offset midnight (e.g. Kathmandu at UTC18:15) can
        -- split an hour; only that hour is read from raw rows to avoid moving
        -- samples across days or inventing a proportional split.
        SELECT bounds.first_day AS day,
               CASE WHEN ts.semantic = 'cumulative' THEN r.sum_value ELSE r.avg_value * r.n END AS total, r.n
         WHERE bounds.first_day = bounds.last_day
        UNION ALL
        SELECT (q.start_ts AT TIME ZONE z.zone)::date AS day,
               CASE WHEN ts.semantic = 'cumulative' THEN sum(q.value) ELSE avg(q.value) * count(*) END AS total, count(*) AS n
          FROM public.quantity_samples q
         WHERE bounds.first_day <> bounds.last_day
           AND q.user_id = r.user_id AND q.type_id = r.type_id AND q.source_id IS NOT DISTINCT FROM r.source_id
           AND q.start_ts >= r.bucket AND q.start_ts < r.bucket + interval '1 hour'
         GROUP BY day
      ) parts
      WHERE r.type_id = ts.type_id
      GROUP BY r.user_id, r.source_id, parts.day
    ) per_source
    GROUP BY per_source.user_id, per_source.day
  ) d
  WHERE t.identifier <> 'HKQuantityTypeIdentifierHeartRate' OR ts.semantic <> 'discrete'
  UNION ALL
  -- Heart rate: the mean of the day's hours, not of its readings. A watch
  -- takes one every few seconds in a workout and every few minutes otherwise,
  -- so a mean of readings is mostly the workout's.
  SELECT t.identifier, ts.type_id, d.user_id, d.day, d.value,
         2, NULL::timestamptz, NULL::timestamptz
  FROM type_semantics ts
  JOIN public.sample_types t ON t.type_id = ts.type_id
  CROSS JOIN LATERAL (
    SELECT hours.user_id, hours.day, avg(hours.value) AS value
    FROM (
      SELECT r.user_id, parts.day, r.bucket, sum(parts.total) / nullif(sum(parts.n), 0) AS value
      FROM public.quantity_rollups r
      JOIN public.users u ON u.id = r.user_id
      CROSS JOIN LATERAL (
        SELECT coalesce(u.time_zone, public.puls_time_zone()) AS zone
      ) z
      CROSS JOIN LATERAL (
        SELECT (r.bucket AT TIME ZONE z.zone)::date AS first_day,
               ((r.bucket + interval '1 hour' - interval '1 microsecond') AT TIME ZONE z.zone)::date AS last_day
      ) bounds
      CROSS JOIN LATERAL (
        SELECT bounds.first_day AS day, r.avg_value * r.n AS total, r.n
         WHERE bounds.first_day = bounds.last_day
        UNION ALL
        SELECT (q.start_ts AT TIME ZONE z.zone)::date AS day, sum(q.value) AS total, count(*) AS n
          FROM public.quantity_samples q
         WHERE bounds.first_day <> bounds.last_day
           AND q.user_id = r.user_id AND q.type_id = r.type_id AND q.source_id IS NOT DISTINCT FROM r.source_id
           AND q.start_ts >= r.bucket AND q.start_ts < r.bucket + interval '1 hour'
         GROUP BY day
      ) parts
      WHERE r.type_id = ts.type_id
      GROUP BY r.user_id, parts.day, r.bucket
    ) hours
    GROUP BY hours.user_id, hours.day
  ) d
  WHERE t.identifier = 'HKQuantityTypeIdentifierHeartRate' AND ts.semantic = 'discrete'
),
ranked AS (
  SELECT *, row_number() OVER (
    PARTITION BY identifier, type_id, user_id, day
    ORDER BY tier, updated_at DESC, bucket_start DESC
  ) AS preference FROM candidates
)
SELECT identifier, type_id, user_id, day, value,
       CASE WHEN tier = 1 THEN 'aggregate' ELSE 'rollup' END AS source
FROM ranked WHERE preference = 1;
END
$fn$;
REVOKE ALL ON FUNCTION public.puls_create_metric_daily() FROM PUBLIC;
SELECT public.puls_create_metric_daily();
