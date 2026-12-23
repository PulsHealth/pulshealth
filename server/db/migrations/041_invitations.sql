-- Invitations: someone who runs this server asks another person to send data to
-- it, from the app (GET/POST /v1/invitations, server/ingest/invitations.go).
--
-- An invitation is an ordinary device token (014) for a user made just for it,
-- so nobody shares an ID and one person can be stopped without the others. Two
-- things differ. The first phone that uploads with it keeps it: a forwarded
-- link must not mix two people's readings under one user. And it can neither
-- invite anyone nor read routes back.
ALTER TABLE device_tokens
    ADD COLUMN invited         boolean NOT NULL DEFAULT false,
    -- The deviceID of the first batch uploaded with an invitation, and when.
    ADD COLUMN bound_device_id text,
    ADD COLUMN bound_at        timestamptz;

-- "Last data" of each invited person. A token's last_seen_at also moves for a
-- connection test, which brings nothing.
CREATE INDEX batches_device_token_idx ON batches (device_token_id, received_at DESC)
    WHERE device_token_id IS NOT NULL;
