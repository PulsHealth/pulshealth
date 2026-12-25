-- Invoked by test-migrate.sh against its throwaway database: a day's heart
-- rate worked out from raw samples counts hours, not readings
-- (055_heart_rate_by_time.sql). Rolled back at the end.
BEGIN;
DO $$
DECLARE
  person uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  tid smallint;
  sid smallint;
  strap smallint;
  observed record;
BEGIN
  INSERT INTO users (id, time_zone) VALUES (person, 'UTC'), (other, 'Asia/Kathmandu');
  INSERT INTO sample_types (identifier, kind, unit) VALUES ('HKQuantityTypeIdentifierHeartRate', 'quantity', 'count/min')
    ON CONFLICT (identifier) DO NOTHING;
  SELECT type_id INTO tid FROM sample_types WHERE identifier = 'HKQuantityTypeIdentifierHeartRate';
  INSERT INTO aggregate_series (type_id, agg_func, interval_value, interval_unit, device_filter, unit)
    VALUES (tid, 'average', 1, 'day', 'all', 'count/min') RETURNING series_id INTO sid;
  INSERT INTO sources (name, bundle_id) VALUES ('test-strap', 'test.strap') RETURNING source_id INTO strap;
  -- 23 hours at 60, a reading every 5 minutes, and an hour at 156, one every 5 seconds.
  INSERT INTO quantity_samples (uuid, type_id, start_ts, end_ts, value, user_id)
    SELECT gen_random_uuid(), tid, t, t, 60, person
      FROM generate_series('2100-01-02 00:00Z'::timestamptz, '2100-01-02 23:55Z', '5 minutes') t
     WHERE extract(hour FROM t AT TIME ZONE 'UTC') <> 18;
  INSERT INTO quantity_samples (uuid, type_id, start_ts, end_ts, value, user_id)
    SELECT gen_random_uuid(), tid, t, t, 156, person
      FROM generate_series('2100-01-02 18:00Z'::timestamptz, '2100-01-02 18:59:55Z', '5 seconds') t;
  -- A second device in the same hour does not make that hour count twice.
  INSERT INTO quantity_samples (uuid, type_id, start_ts, end_ts, value, source_id, user_id)
    SELECT gen_random_uuid(), tid, t, t, 156, strap, person
      FROM generate_series('2100-01-02 18:00Z'::timestamptz, '2100-01-02 18:59Z', '1 minute') t;
  SELECT value, source INTO observed FROM metric_daily WHERE type_id = tid AND user_id = person AND day = '2100-01-02';
  IF observed.source <> 'rollup' OR abs(observed.value - 64) > 1e-9 THEN
    RAISE EXCEPTION 'heart rate over time: % (%), want 64', observed.value, observed.source;
  END IF;
  -- The phone's own average still wins.
  INSERT INTO aggregate_samples (series_id, bucket_start, bucket_end, value, user_id)
    VALUES (sid, '2100-01-02 00:00Z', '2100-01-03 00:00Z', 66, person);
  SELECT value, source INTO observed FROM metric_daily WHERE type_id = tid AND user_id = person AND day = '2100-01-02';
  IF observed.source <> 'aggregate' OR observed.value <> 66 THEN
    RAISE EXCEPTION 'phone average: % (%), want 66', observed.value, observed.source;
  END IF;
  -- Kathmandu's midnight splits an hour: each part goes to its own day.
  INSERT INTO quantity_samples (uuid, type_id, start_ts, end_ts, value, user_id) VALUES
    (gen_random_uuid(), tid, '2100-01-02 18:10Z', '2100-01-02 18:10Z', 50, other),
    (gen_random_uuid(), tid, '2100-01-02 18:20Z', '2100-01-02 18:20Z', 90, other);
  IF (SELECT array_agg(value ORDER BY day) FROM metric_daily WHERE type_id = tid AND user_id = other) <> ARRAY[50, 90]::float8[] THEN
    RAISE EXCEPTION 'heart rate at a split hour went to the wrong day';
  END IF;
END
$$;
ROLLBACK;
