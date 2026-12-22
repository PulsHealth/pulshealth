-- PulsHealth for businesses: when a phone in a collection reminds its person
-- that their data stopped (docs/business.md). The phone does the reminding and
-- learns this at its next check-in, so it can change after people joined.

ALTER TABLE business.collections
  -- Days without sending before the first reminder; NULL turns reminders off.
  ADD COLUMN remind_after smallint DEFAULT 7 CHECK (remind_after IN (2, 3, 5, 7, 14)),
  -- Days between the ones after that; NULL for a single reminder.
  ADD COLUMN remind_every smallint CHECK (remind_every IN (3, 7));
