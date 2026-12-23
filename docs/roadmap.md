# Roadmap — what is left

This page tracks outstanding work and deliberate exclusions. To install or use
PulsHealth, start with [Server setup](setup.md), not this backlog. The
[October 2026 review](deep-review-2026-10.md) records detailed findings and their
status; [the release record](appstore/README.md#release-record) holds dated app
submission evidence. Neither establishes the current App Store state.

The priorities and exclusions below were reviewed on 2026-10-01. Requirement
IDs (OSS-4, APP-11, …) refer to [the open-source plan](open-source-plan.md).

## 1. The next app release

**2.6 (39)** is on the store, released on 2026-12-12; read
[its entry](appstore/README.md#26-39-released-2026-12-12) for source, review
and release evidence. `PulsHealth/project.yml` still says 2.6 (39): the
version and build are bumped in the pull request that prepares the next
candidate, as in #483 and #493. Verify App Store Connect before claiming
approval, public availability or choosing another build number.

- **The next upload must use build 40 or higher.** Builds through 39 have all
  been uploaded.
- The sandbox purchase on a physical device listed in
  [2.6-copy.md](appstore/2.6-copy.md#acceptance-before-submitting) (buy
  Monthly, Yearly and Lifetime at $2/$12/$24, relaunch, Restore, Redeem code)
  was not recorded before release. Do it on the released build, or before the
  next one.
- The early-user Pro gift's retirement review (#290) falls due within 90 days
  of the first public 2.2 release, which was showing Ready for Distribution on
  2026-10-22: by about 2027-01-20. See § 2.
- The unspecific sync crash report
  [#210](https://github.com/PulsHealth/pulshealth/issues/210) still needs the
  reporter's build and stack before it can be attributed or closed.
- After Apple approves the next version, verify public availability and add it
  to the release record and its "Version | Released" table. Source, archive,
  test and device evidence are in
  [`appstore/README.md`](appstore/README.md#release-record); the older
  [`release-readiness-2026-10-08.md`](release-readiness-2026-10-08.md) is historical.

## 2. Standing maintenance

Not backlog — things that come due on someone else's schedule.

| Trigger | Do this |
|---|---|
| Within 90 days of the first public 2.2 release | Review retirement of the temporary early-user Pro gift in [#290](https://github.com/PulsHealth/pulshealth/issues/290); follow the [staged cleanup plan](appstore/subscriptions.md#retiring-the-gift) and honor active gifts before removing code. |
| A new iOS runtime | Re-run the app-hosted `AggregateMatrixTests` (714 type×function combos): the legal set is HealthKit's, not ours. |
| A major Xcode/iOS SDK update | Refresh `010_category_labels.sql` from `HKCategoryValues.h` and check the seed shape (`server/README.md`). |
| Before relying on an installation's backups, and after backup changes | Run a restore drill on a separate scratch stack using that installation's dump. CI's synthetic restore test does not verify your backups. See [server operations](../server/README.md#the-restore-drill). |
| Publishing images from a new organization or a fork | A package `release.yml` creates starts private, and it can be made public only once the organization's package-creation policy allows public packages. Change the policy first, then flip each of the four in its package settings. |
| Dependabot re-proposes eslint 10 or TypeScript 7 for `web`/`site` | Check upstream, then close against [#37](https://github.com/PulsHealth/pulshealth/issues/37). Both blockers are `eslint-config-next`'s own dependencies: `typescript-eslint` refuses TS >= 6.1 ([typescript-eslint#10940](https://github.com/typescript-eslint/typescript-eslint/issues/10940)), and `eslint-plugin-react` still calls `context.getFilename()`, which ESLint 10 removed. Still true against `eslint-config-next` 16.3.8 (2026-10-01). |
| A red `advisories` workflow run | Bump the dependency in its own pull request. `advisories.yml` is separate from `ci.yml` so it can go red without blocking a merge or a release; its header says when it runs and why. |

## 3. Deferred from the October 2026 deep review

Waiting for a Swift toolchain or a test to land first
(`docs/deep-review-2026-10.md` §5 and §6): splitting the engine file,
`SyncKey`/`withClaim`, `FullPassSchedule`, splitting `AppModel` (its
seam is in), merging the two type pickers and the duration formatters, the
seven ingest `unnest` inserts.

- **One iPhone as two users of one server.** Samples are keyed on their
  HealthKit UUID across all users (`001_schema.sql`), so the second user's
  copy of a reading is dropped. The app says so before it adds such a
  connection, and a business's collection avoids it with IDs of its own
  (`SyncBatch.withIDs`). Keeping both needs `user_id` in the keys of the
  sample tables, compressed chunks included, and in what refers to them.

## Not planned

Decided 2026-10-01.

- **Leaving out a new aggregate series' leading empty buckets** (PR #70,
  closed). It saves only the first backfill, because the 30-day full
  recompute resends those nulls anyway. And a series that is new to the phone
  is not necessarily new to the server: a reinstall, or an aggregate deleted
  and added again with the same series identity, would leave stale server
  values until the next full pass.
- **A reinstall that sends only what the server lacks.** A reinstall re-reads
  its whole sync window and re-sends it; the server ignores what it has (one
  re-sent about 1.3M samples, 98% already there). Avoiding that means a first
  sync that drains the anchored query without uploading, reconciles against
  `GET /v1/digest`, then stores the anchor and marks the backfill complete —
  new anchor handling in the code with the most invariants, plus an
  upload-only reconcile, for a one-time saving on a rare event.
- **Device tokens by default, and phone-side enrollment** (SRV-8). Per-device
  tokens are there for whoever wants a revocable token per phone (`make
  devices`, `scripts/bootstrap.sh --issue-device`). As the default they would
  cost `make pairing` its re-print, since only a hash is stored, for no gain
  on a one-phone install. Enrollment (`POST /v1/devices/enroll`, approved on
  the server) would add an unauthenticated endpoint and an app release to
  replace pairing by QR code, which already works.
- **A per-user read token for the product API** (SRV-11). Multi-user reads are
  off by default (`PULS_MULTI_USER`), and no household has asked for one.
- **Alternative sinks** (APP-11). `HealthSyncEngine.buildTransport` hardcodes
  `HTTPSyncTransport`, and a transport set with `setTransport` lives only in
  memory, so a cold background launch rebuilds HTTP from the persisted URL
  and token. Persisting the sink choice and putting the read side behind a
  protocol is worth doing only once a second sink exists.
- **Scheduled or automatic export.** An export runs only when the user taps
  Export, in the foreground, with the phone unlocked, and always reads its
  whole range. An App Intent (which Shortcuts automations could run) would
  first have to answer three things: HealthKit is unreadable while the phone
  is locked, which is when automations tend to fire; an intent needs a
  durable place for the files, which the share sheet decides today and the
  privacy policy promises the app does not keep; and the staging directory's
  clear-at-launch rule must not delete an export an intent is writing.
- **A real-device screenshot set with real data** (OSS-4). Simulator shots
  from the demo fixtures show the same screens without anyone's health data.
