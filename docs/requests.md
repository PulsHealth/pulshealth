# PulsHealth Requests v1

Requests can collect once or on an ongoing basis for a person, group or study.
This page documents requests for a file. For hosted
contributions and ongoing sharing, see [data requests](collection-requests.md). For your own files, use [Export](export.md#on-device-export-no-server).
For ongoing database sync, use [server setup](setup.md).

Create file requests in **Settings → Request data**: choose **One time**, the
data, the first and last day, and **A file** as the destination. Your name and a
message are optional. **Sent to** starts at *They choose*, which is the iOS share
sheet; *A web address* takes the address of a compatible HTTPS receiver. **Create
Link** shows the QR code and shares either. A request made this way holds up to 30
entries: raw samples of a type, or one of its aggregates.

The participant opens the link or scans it with Connections → + → Share with someone → Scan a code or Paste a link,
reviews who asks, the data and the dates, and can switch off any type. Then
**Create File** opens the share sheet, or, for a request that names a server,
**Continue** makes the file and sends it there in one step, under a sentence
that says so. The manifest's `dataRequest` lists only the types left on. A file
with something missing says what, and is sent only with **Send What's There**; a
failed upload offers **Try Again** with the same file. No data is sent just by
opening a link. Requests wait through onboarding.

Defaults: CSV in a ZIP, the last 30 days through yesterday, 30-day link expiry,
no selected metrics, no destination, no workout routes or extra streams. Dates resolve in the participant's time zone, including daylight saving changes.
Today is necessarily partial. Aggregates include completed periods only: a
request through today omits today’s aggregate, records that limitation in the
ZIP summary, and requires **Send What's There** before uploading.
HealthKit may return no records for denied access; completeness describes
extraction, not proof of available permissions or expected records.

## Link format

`puls://request?data=<base64url-json>` uses unpadded UTF-8 JSON encoded as base64url.
Only this one query parameter is accepted. Maximum encoded link: 2,800 bytes.
The custom scheme requires a compatible installed app. Install PulsHealth and
reopen the link if necessary; there is no hosted landing page or deferred link.
These instructions describe the app in this checkout. The participant needs
a released version that supports Requests and the requested export format.

Example decoded payload (UUIDs and dates are illustrative):

```json
{
  "version": 1,
  "id": "fc4060c4-3049-4656-aa4a-85f4c50c7c87",
  "title": "Monthly activity",
  "requester": "Example study team",
  "purpose": "Compare daily activity",
  "contact": "study@example.org",
  "startDay": "2026-09-01",
  "endDay": "2026-09-30",
  "expiresAt": 1793491200000,
  "metrics": [{"type": "HKQuantityTypeIdentifierStepCount", "function": "sum"}],
  "format": "csv",
  "destination": {"name": "Example study", "url": "https://example.org/requests/upload"}
}
```

Omit `destination` for share-sheet delivery. Omit a metric's `function` for raw
records. The Swift catalog defines types and legal functions. Version 1 allows
1–30 unique types, validates support on the participant's OS, and rejects ECG
and heartbeat series in CSV. Text is bounded; a request with many long type
names may reach the QR size limit before 30 types. Expired, future-dated,
unsupported or malformed requests are rejected before any health read. JSON
requests require a build with JSON export support; older builds reject that format.

Version 2 adds two optional fields to a metric that has a `function`: `interval`
(`hour`, `week` or `month`; a day without it) and `devices` (`watch` or `iphone`;
all without it). It also allows a type more than once, as long as no two entries
are the same. The app writes version 2 only for a request that needs it, because
an app that knows only version 1 refuses it instead of sending daily values.
Weeks and months count from `startDay`.

PulsHealth for Android reads and writes the same links. What only Android has goes in
one more list, `android`, whose entries look like those of `metrics` and use Health
Connect's type names. An iPhone ignores the list. A request made on Android whose
data an iPhone has none of has an empty `metrics`, which an iPhone refuses.

Links are reusable templates, not single-use enrollment credentials. Anyone
with a link can read or alter it. Names are not verified.
`title`, `requester`, `purpose` and `contact` are always there and never empty,
which every version checks. For a field its author left empty, the app writes
`No name given` or `Not given` and the title `Request for health data`; reviews
then show that no name was given and leave out the rest. There is no hosted
revocation, participant roster, scheduled collection or persistent request
history. Research consent and institutional review are outside this feature.

## Receiver contract

This is a **ZIP upload contract**, separate from Puls Sync Protocol `/v1/batches`
and the read-only product API. A folder link, email address, or existing ingest
endpoint will not work. A compatible receiver must be provided by the requester.

The app POSTs the archive itself to the exact reviewed HTTPS URL:

```http
Content-Type: application/zip
Accept: application/json
X-Puls-Request-ID: <lowercase request UUID>
Idempotency-Key: <lowercase submission UUID>
X-Puls-SHA256: <lowercase hex SHA-256 of ZIP bytes>
```

There are no cookies, sync bearer tokens, or configured identity headers. URL
credentials, query parameters and fragments are prohibited; redirects are not
followed. Request timeout is 60 seconds, total resource timeout 10 minutes.

After durably accepting the exact bytes, return HTTP 200 or 201 and JSON:

```json
{"submissionID":"<submission UUID>","sha256":"<ZIP checksum>","receipt":"<short receipt reference>"}
```

The body must be at most 16 KiB and the receipt 1–200 UTF-8 bytes without control
characters. The echoed submission and checksum must match. Anything else is
**not confirmed**, not evidence that the upload failed to arrive.

Receivers must stream and verify the checksum, bound file sizes, and atomically
store an idempotency record keyed by request and submission ID. Repeating the
same ID and checksum must return the original receipt without duplicating the
submission. Reusing an ID for different bytes must fail. Do not acknowledge
before durable storage. Avoid extracting untrusted ZIP paths. Request IDs are
not secrets or authentication; do not use them as proof of patient identity.
Receiver access controls, enrollment, abuse prevention, retention, deletion and
any organizational obligations are the receiver operator's responsibility.

The manifest includes `dataRequest`, `submissionID` and `requestWarnings` alongside dates, time zone,
counts and extraction limitations. Request exports mint fresh user/device IDs,
omit configured profile and sync credentials, and use throwaway export state.
They still contain health/sample/source information and are not anonymous.

Retry is manual and uses the same file and submission ID for the current
session. Regenerating creates a new submission. Files disappear on confirmed
receipt, completed share handoff, deletion, closing the request or next launch.
Closing after an unconfirmed upload cannot recall a received copy.

## Verification

`DataRequestTests` validates link round-trips, scope, malformed input, dates/DST,
expiry, unsupported types, CSV limitations and receipts. `RequestUploadIntegrationTests`
exercises URLSession upload and oversized response rejection using a synthetic
URLProtocol receiver. Hosted `DataRequestModelTests` covers combined generation
and delivery, partial review, retry identity, isolated credentials, cancellation,
first-request-wins and temporary-file cleanup. Physical camera scanning and real
HealthKit extraction still require an unlocked device with representative data.
