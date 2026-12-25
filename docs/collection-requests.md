# Data requests

Data requests are account-backed invitations to contribute Apple Health
quantity or category data. They share the Data requests tools with one-time
[file exports](requests.md). Personal database sync remains separate.

## Flows

- **Organizer:** Settings → Request data, or the viewer's Data requests page. In
  the app, **Sync** to the **PulsHealth server** makes one that PulsHealth
  collects, from today until the person stops, and Create Link asks for a sign-in
  when there is none. Your name and a message are optional, and the person asked
  reads "No name given" where there is none
  ([what is stored](requests.md#link-format)). The app asks for raw samples or one
  value an hour, day, week or month, from all devices, Apple Watch or iPhone, up to
  30 of them, and sets no time for how long the data is kept.
  It makes the link and keeps nothing: the request, who joined and what they
  sent are on the website only. The website also collects
  once, sets an end date and retention, takes its own agreement text, and offers
  General request, Group program and Research study. Share the link.
- **Participant:** use Connections → + → Share with someone → Scan a code or Paste a link for either
  file-export links or hosted invitations. Hosted requests require sign-in:
  review the recipient, data use, period and retention, turn on any optional
  types, and tap Continue under what it agrees to. File requests need no account:
  review the data, dates and destination, then create the file. Both delivery
  methods require Health permissions; Free/Pro history/type limits still apply.
- **Connections:** the list has no general sign-in prompt. Only hosted request
  review or creation asks for a PulsHealth account. File requests, including
  compatible external receivers, remain account-free. Personal database setup
  starts with scanning, with manual details available as an alternative.
  Each enrollment has independent status, credentials and local
  anchors. Send available data, pause an ongoing request, resume with new data
  from now, or stop. One-time requests have a fixed data cutoff at approval;
  Finish contribution ends retries, including unsent records. Health permission
  denial can look like an empty data set and is never represented as full access.
- **Organizer website:** `/requests` lists your requests, also those made in the
  app: view participant codes and receipt timestamps, download
  contributions in pages of up to 1,000 NDJSON records, rotate invitation links,
  or close a request. Closing prevents further uploads for all participants.
- **Website directory:** website creators can submit a
  listing for administrator review. Only approved, open listings appear publicly.
  Review is not an endorsement, identity verification, or research ethics approval.

The iPhone has four tabs: Explore, Export, Connections and Settings. Connections
lists your servers and what you share with others, never requests you made. The plus
opens Your server, PulsHealth server and Share with someone (scan or paste).
Data requests are
invitation-only by default. Definitions cannot be edited after creation: a
changed scope needs a new request and new consent. The creator is the sole
organizer with access; organization labels do not create shared administrator
accounts or a multi-user organization workspace.

## From the command line

Whoever runs the server can make a request without the app or the website, and so
can an AI assistant with a shell on it:

```bash
make data-request ARGS='--user <uuid> --name Sam --days 62 --time-zone Europe/Rome \
  --ask StepCount:sum:hour --ask RestingHeartRate:average --ask HeartRate:average:month:watch'
```

It prints the link. The request belongs to `--user`'s viewer account, so only that
person sees what arrives, on `/requests`, and closes it there. `--ask` is
`type:function[:period][:device]`, once for each type: `raw` or a function the type
allows, `hour`, `day` (the default), `week` or `month`, and `watch` or `iphone`.
`--optional` asks for a type people may leave out, `--once` collects the last
`--days` once instead of going on, `--json` prints `{id, link}` for a script, and
`ARGS=--types` lists every type. It needs accounts mode and access to the server;
the read-only [AI connection](ai.md) cannot make requests.

## Joined requests and deletion

Someone who made a request joins it like anyone else, with its link. An
invitation to a request already joined opens the existing connection rather than
enrolling a second time.

Creation uses the existing PulsHealth collection service. Custom ongoing request servers are not supported; a compatible custom
receiver remains available through one-time file delivery. Only the selected
personal database receives automatic personal sync; other saved databases are
shown as Inactive and retain their independent sync progress.

Withdraw stops future contributions. Request deletion records a pending request,
optionally also withdrawing (selected by default). The organizer's Delete &
confirm action on the website stops uploads and deletes server contribution records/receipts
before recording confirmation. It cannot erase downloaded copies or backups.
The deletion status and request/completion timestamps remain until account
deletion. A pending request never appears as confirmed. Completed/withdrawn
entries appear in history; Remove from This iPhone hides a resolved entry locally,
without deleting recipient copies. Pending deletion requests cannot be hidden.

## Ongoing request dates

New ongoing requests specify an exact start and end, stored as epoch
milliseconds (`startAt`, `endAt`). The app asks for whole days in the creator's
time zone, from the first midnight to the one after the last day; the website
also takes a time. Either can have **no end date**.
The same instants apply to every participant, regardless of when or where they
join. A past start includes history (subject to plan and Health permissions);
a future start allows enrollment now and collection later. The end must follow
the start and be in the future when creating or joining. Fixed windows are not
limited to the previous 365-day relative duration.

Joining must acknowledge the exact dates shown in review; earlier clients that
do not support those dates cannot silently join a wider window. Both the phone
and server reject uploads before the start and records outside the approved
window. After the end, the existing seven-day retry allowance can deliver only
data from inside that window. Pausing and resuming starts at the later of now
or the original start, without extending the end. iOS controls delivery timing;
future scheduling is not a promise of an upload at an exact time. Older requests
without explicit dates retain their original history/duration behavior.

**No end date** is stored as `endAt: 253402300799999`, the last millisecond the
service accepts (`CollectionRequest.noEnd`, `NO_END`), so it needs no new field
and nothing changes for requests people already joined. The app and website say
"until you stop"; app versions from before it show the year 9999. It ends when
the person withdraws, the organizer closes the request, or either account goes.
An end date can't be added or removed later: that is a new request and a new
agreement.

## Isolation and collection protocol

Hosted delivery uses a separate JSON protocol at the viewer, not a change to Puls Sync v1.
It requires accounts mode and migrations 032–035, 040 and 050, privilege reset 098 and repeatable role grants 102.
The native client uses the existing PulsHealth account service. Custom personal
sync destinations do not affect it. A separate self-hosted native account/service
selector is not implemented.

- `POST /api/native/collections`: native account bearer session, no cookies.
- `GET|POST /api/collections`: browser session; mutations require the existing
  same-origin policy. Actions: list, create, invite, participants, export, close,
  join, pause, resume, stop, finish, credential, review-list and review.
- `GET /api/sharing`: public approved directory; `?id=<uuid>` with an
  `X-Collection-Invite` credential reviews a private invitation. Invitation
  secrets live in the link fragment, not the URL path or query on the server.
- `POST /api/sharing`: enrollment-specific bearer credential; accepts
  `{batchID, records, deletions}`. Each record has `key`, `type`, `function`
  (`raw` or catalog aggregate function), epoch-millisecond `start` and `end`,
  `value`/`category`, and canonical `unit`. An aggregate that is not of a day names
  its `interval` (`hour`, `week` or `month`), and one that is not of all devices its
  `devices` (`watch` or `iphone`), as the request's metric does; its key is
  `type:function[:interval][:devices]:start`. Both are left out for a day and for all
  devices, which is all that requests and apps from before 2.7 (43) have, so
  nothing changes for those. Weeks and months count from the first midnight after
  sharing began. Every bucket must fit entirely within the approved range. Deletions contain raw record keys.
  The receipt returns the exact `batchID` and SHA-256 of the submitted UTF-8
  body. The phone advances anchors only after validating both.

An enrollment credential cannot query data or upload to any other enrollment.
The database rechecks session ownership, approved metric representation, dates,
status and upload deadline. Pause/stop and ingestion serialize on the enrollment
row. Upload retries are accepted for up to seven days after the data cutoff;
receipts deduplicate batch IDs. Raw keys are derived separately per enrollment;
raw inserts do not overwrite, while aggregate recomputation updates its bucket.
The general ingest/API roles have no access to the private collections schema.

Only approved scalar values and times are transmitted. Profile, source names,
device names, arbitrary metadata, routes, ECG, medication and workout payloads
are excluded. Health records remain sensitive and can be identifying even without
names. Organizers see a request-specific participant code, not account email or
personal database access.

PulsHealth for Android answers with the same protocol and Apple's identifiers. It sends
the types Health Connect has under the same meaning and shows the others as "Not
available on this phone"; one that is required is still agreed to and never arrives.
A long record becomes one value per reading. Its credential is encrypted with a key
in the Android Keystore, and the phone keeps the ID, type and start of each sent
record, never a reading.

Each iPhone enrollment has a device-bound Keychain credential, protected and
backup-excluded sync state, and its own engine, anchors and logs. Signing out
stops local sharing; re-enabling requires an explicit action. Multiple ongoing
requests register independent HealthKit observers and catch up on foreground.
iOS controls background delivery, and HealthKit is unreadable while locked;
continuous collection means best-effort updates, not a guaranteed real-time feed.

## Retention and operation

Retention counts from when a record first arrives. A phone sends its aggregates
again about once a month; that corrects the ones still stored without restarting
their clock, and does not bring back deleted ones: one is no longer stored
once its period, or joining if later, is past retention (`035_collection_retention.sql`).

A request can set **no time**: "Not specified" under Kept for in the app, a
checkbox on the website. Everyone it is sent to reads that no time is set. It is
stored as `retentionDays: 36500` (`CollectionRequest.openRetention`,
`OPEN_RETENTION`), the only number over 365 the service takes, so exports and the
hourly job go on counting days; app versions from before it show the days.
Contributions then stay until the organizer deletes them at the participant's
request, or either account is deleted. Closing the request deletes nothing. A
server without `040_collection_open_retention.sql` refuses to create one.

Exports exclude records past the request's retention age. An hourly TimescaleDB
job removes those records; receipts are removed after 14 days and expired grants
are disabled. Account deletion cascades through its collection contributions
and owned requests. Pausing/stopping does not erase prior contributions or recall
organizer downloads. Backups follow the operator's backup retention, and any
restoration must preserve deletion/retention obligations.

Deploy the database migrations and viewer before distributing an app build that
uses data requests. This feature does not itself provision a host, deploy
services, publish an App Store update, or provide study-specific approval forms.
Before a pilot, verify TLS, account availability, backups, the retention job and
signed-device HealthKit/background behavior. Use synthetic participants for tests.

### Connection screen behavior

The active personal database opens directly into its data, activity and sync
controls. Inactive saved databases retain the explicit switch action. Removal
uses a full-screen confirmation and retains the engine’s sync-in-progress and
state-readability checks. Connection and setup pages use individual cards rather
than a settings-style list. Request/account metadata errors are scoped to known
request connections; they do not represent personal database sync health.

Personal database connections use their server address as a default name (or
PulsHealth database for the active hosted connection). Connection settings lets
you save an optional local name; clearing it restores the default. Names do not
change the destination, credentials, selected data or sync progress. Adding a
database and editing an existing connection are separate flows; connection
settings no longer repeats the saved-database list or destination chooser.
