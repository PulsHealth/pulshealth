-- Health data from Android and other platforms, beside the Apple tables.
--
-- Apple's samples never change; these records do, so they get tables that can
-- replace a record's readings and remember what was there before. Nothing here
-- is read by, or changes, anything that existed before it. The upload format
-- and the rules for edits and deletions are in docs/protocol/records.md; the
-- measurements' names are in 051_metrics.sql.

-- Platform type names seen on this server, such as HeartRateRecord.
CREATE TABLE external_types (
    external_type_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    platform         text NOT NULL,
    name             text NOT NULL,
    UNIQUE (platform, name)
);

-- One way data arrives for one person: their Health Connect, or later one
-- account with a brand. Locked by an upload, so a store's uploads run in turn.
CREATE TABLE data_stores (
    store_id     integer     GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id      uuid        NOT NULL REFERENCES users (id),
    platform     text        NOT NULL,
    arrival      text        NOT NULL CHECK (arrival IN ('phone', 'provider_api', 'file')),
    instance_key text        NOT NULL DEFAULT '',
    created_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, platform, arrival, instance_key)
);

CREATE TABLE data_devices (
    device_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id      uuid    NOT NULL REFERENCES users (id),
    type         text    NOT NULL DEFAULT '',
    manufacturer text    NOT NULL DEFAULT '',
    model        text    NOT NULL DEFAULT '',
    UNIQUE (user_id, type, manufacturer, model)
);

-- One app writing for one device into one store. Two streams can hold the same
-- walk, so nothing may ever be added up across streams.
CREATE TABLE data_streams (
    stream_id  integer     GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id    uuid        NOT NULL REFERENCES users (id),
    store_id   integer     NOT NULL REFERENCES data_stores,
    app_id     text        NOT NULL DEFAULT '',
    device_id  integer     REFERENCES data_devices,
    first_seen timestamptz NOT NULL DEFAULT now(),
    UNIQUE NULLS NOT DISTINCT (store_id, app_id, device_id)
);
CREATE INDEX data_streams_user_idx ON data_streams (user_id);

-- One item as the platform has it: a night, a workout, a weight, two minutes of
-- heart rate. Its numbers are in readings.
CREATE TABLE records (
    record_id        bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    -- Made by ingest from user, store and external_id: the same record always
    -- gets the same one, also after a restore or on another server.
    record_uuid      uuid        NOT NULL UNIQUE,
    -- NULL only once the record has been erased.
    start_ts         timestamptz,
    end_ts           timestamptz,
    source_modified  timestamptz,
    received_at      timestamptz NOT NULL DEFAULT now(),
    -- Gone at the source. Its readings are out of the readings table then; with
    -- deletions 'keep' its last content is the newest row of record_versions.
    deleted_at       timestamptz,
    client_version   bigint,
    user_id          uuid        NOT NULL REFERENCES users (id),
    store_id         integer     NOT NULL REFERENCES data_stores,
    stream_id        integer     NOT NULL REFERENCES data_streams,
    external_type_id integer     NOT NULL REFERENCES external_types,
    revision         integer     NOT NULL DEFAULT 1,
    -- Seconds east of UTC as recorded; NULL when the source gave none.
    start_offset_s   integer,
    end_offset_s     integer,
    method           text        CHECK (method IN ('unknown', 'active', 'automatic', 'manual')),
    external_id      text        NOT NULL,
    client_id        text,
    content_hash     bytea       NOT NULL,
    -- The metrics its readings are in: with start_ts and end_ts, what a delete
    -- needs to touch only this record's part of the compressed readings.
    metric_ids       integer[]   NOT NULL DEFAULT '{}',
    detail           jsonb,
    -- Readings in fields metrics.json did not know yet, as they came.
    unmapped         jsonb,
    CHECK (deleted_at IS NOT NULL OR (start_ts IS NOT NULL AND end_ts IS NOT NULL))
);
CREATE INDEX records_user_type_idx ON records (user_id, external_type_id, start_ts DESC);

-- What a record said before it was corrected or deleted at the source.
CREATE TABLE record_versions (
    record_id   bigint      NOT NULL REFERENCES records ON DELETE CASCADE,
    revision    integer     NOT NULL,
    replaced_at timestamptz NOT NULL DEFAULT now(),
    content     jsonb       NOT NULL,
    PRIMARY KEY (record_id, revision)
);

CREATE TABLE readings (
    user_id   uuid        NOT NULL REFERENCES users (id),
    metric_id integer     NOT NULL REFERENCES metrics,
    stream_id integer     NOT NULL REFERENCES data_streams,
    record_id bigint      NOT NULL,
    seq       integer     NOT NULL,
    start_ts  timestamptz NOT NULL,
    end_ts    timestamptz NOT NULL,
    value     float8      NOT NULL,
    PRIMARY KEY (user_id, metric_id, start_ts, record_id, seq)
);
SELECT create_hypertable('readings', 'start_ts',
    chunk_time_interval => INTERVAL '1 month', create_default_indexes => false);
ALTER TABLE readings SET (
    timescaledb.enable_columnstore = true,
    timescaledb.segmentby = 'user_id, metric_id',
    timescaledb.orderby = 'start_ts, record_id, seq');
CALL add_columnstore_policy('readings', after => INTERVAL '30 days');

-- A workout's whole path in one row, since it is always replaced as a whole.
CREATE TABLE record_routes (
    record_id   bigint           PRIMARY KEY REFERENCES records ON DELETE CASCADE,
    ts          timestamptz[]    NOT NULL,
    lat         float8[]         NOT NULL,
    lon         float8[]         NOT NULL,
    altitude_m  real[]           NOT NULL,
    h_acc_m     real[]           NOT NULL,
    v_acc_m     real[]           NOT NULL,
    received_at timestamptz      NOT NULL DEFAULT now()
);

-- A platform's own total for a local day, per installation that sent it.
CREATE TABLE platform_totals (
    user_id          uuid        NOT NULL REFERENCES users (id),
    store_id         integer     NOT NULL REFERENCES data_stores,
    installation_id  text        NOT NULL,
    external_type_id integer     NOT NULL REFERENCES external_types,
    field            text        NOT NULL,
    metric_id        integer     REFERENCES metrics,
    day              date        NOT NULL,
    time_zone        text        NOT NULL,
    value            float8,
    updated_at       timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, external_type_id, field, day, store_id, installation_id)
);

-- The upload log. Apart from batches, which the "last sync" answers and the
-- alerts for the iPhone app count.
CREATE TABLE record_uploads (
    upload_id       uuid        PRIMARY KEY,
    user_id         uuid        NOT NULL REFERENCES users (id),
    store_id        integer     REFERENCES data_stores,
    installation_id text        NOT NULL,
    device_token_id bigint,
    reason          text,
    client_version  text,
    bytes           bigint      NOT NULL,
    received_at     timestamptz NOT NULL DEFAULT now(),
    -- The answer given, repeated when the same upload arrives again.
    result          jsonb
);
CREATE INDEX record_uploads_user_idx ON record_uploads (user_id, received_at DESC);
