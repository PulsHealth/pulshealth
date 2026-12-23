-- Invitations: someone who runs this server asks another person to send data to
-- it, from the app (POST /v1/invitations, server/ingest/invitations.go).
--
-- An invitation is an ordinary device token (014) for a user made just for it,
-- so nobody shares an ID and one person can be stopped without the others. Two
-- things differ. The first phone that uploads with it keeps it: a forwarded
-- link must not mix two people's readings under one user. And it can neither
-- invite anyone nor read routes back.
ALTER TABLE device_tokens
    ADD COLUMN invited         boolean NOT NULL DEFAULT false,
    -- The deviceID of the first batch uploaded with an invitation.
    ADD COLUMN bound_device_id text;
