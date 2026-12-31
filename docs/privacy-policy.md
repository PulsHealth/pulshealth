# PulsHealth privacy policy

**Last updated: 2026-12-29**

This policy describes the iPhone app first; the Android app differs in some
points, described in [PulsHealth for Android](#pulshealth-for-android).

PulsHealth is an app that copies the health data on your phone to a
database — one **you** run, or, if you create a PulsHealth account, the
developer's own (the PulsHealth database) — or, if you have
no database, writes it to files you then save or send yourself. This policy
describes how the app and hosted service handle your data: it reads Apple Health, it uploads to the databases you set
up, it exports a file when you ask for one, and it can send a one-time export or collect data over time for a request you explicitly approve.

Settings → Profile also offers optional account sign-in independently of database
sync. It reads your account identity, name, date of birth and biological sex
from app.pulshealth.com, and sends changes there only when you save them.
Name, date of birth and biological sex remain optional. Changing your sign-in
email requires your current password; the app sends it over HTTPS for that
check and does not persist it. Signing in does not enable Health uploads or
change your sync destination. The account session credential stays in a
separate device-only Keychain item; the profile is held in memory while the app is running. If the same account is also your active sync destination,
saved edits update that destination's local profile. Signing out removes the
account credential from this iPhone and requests server-session revocation;
it does not disconnect an independently configured sync destination. The web
account page can revoke the iPhone account session too. Account handoff uses
a five-minute, one-use code bound to a verifier held by this iPhone. The server
stores only the code hash and verifier challenge, and ordinary session expiry,
password reset and account disabling apply to the account session.
Choosing PulsHealth managed hosting reuses this account session to request a
separate sync credential for your account over HTTPS. If you are signed out,
the app asks you to sign in first. Nothing is sent until you choose the data and
tap Apply; signing in alone uploads no Health data.

## The short version

- **Exploring and self-hosted sync do not send health data to the developer.**
  An ordinary export goes only where you share it; the developer receives a copy
  only if you deliberately send it to the developer, for example for support.
  A database you run is under your control. There is no telemetry endpoint, and no account is needed to use the
  app.
- **If you create a PulsHealth account and sync to the PulsHealth database,
  your data is stored there.** That is the developer's own database and
  viewer at `app.pulshealth.com`; the health data you choose to sync is kept
  in it under your account (see
  [If you use the developer's viewer](#if-you-use-the-developers-viewer)).
  Regular sync sends your data only to the database you set up. A one-time request can send an export to a separate destination you approve. The developer's addresses in it are web pages it
  opens when you tap a link or button: on `pulshealth.com` (the
  documentation and this policy) and, in versions that offer the PulsHealth
  database, on `app.pulshealth.com` (signing in, creating an account, managing
  or deleting your account). They open in Safari or in iOS's sign-in sheet,
  and handle the information you enter there. Regular health uploads go to the
  configured sync receiver, not to those account pages.
- **An AI assistant reads your data only if you connect one, and only
  from the database, never from the app.** If you use the PulsHealth
  database, you can connect an assistant such as Claude to your records by
  signing in and approving it (see
  [If you use the developer's viewer](#if-you-use-the-developers-viewer)).
  Its provider then receives what the assistant reads, under the
  provider's own terms. The app is not involved, and the developer sends
  your data to no AI provider on its own.
- **You choose each way health data leaves the phone.** Regular sync uploads
  to the database you configure and apply. The Export tab writes files for the
  iOS share sheet. A one-time Data Request writes a file and opens that
  share sheet, or an email you send from Mail, or, after you review the destination and tap **Continue**,
  uploads it directly to that HTTPS destination. A one-time link sends one copy
  to the server it names after you review it and tap **Continue**. Opening or
  scanning a request or a link alone reads and sends no health data.
- **No analytics, no advertising, no tracking, no third-party SDKs.** The app
  and its `PulsHealthSync` library have zero third-party dependencies. Nothing
  profiles you for advertising. Exports and sync contain the identifiers described below.
- **HealthKit access is read-only.** PulsHealth asks Apple Health for read
  permission and never writes, edits, or deletes anything in Apple Health.
- **You choose what is read.** Nothing is read until you pick the data types
  and iOS grants permission, and you can change or revoke that at any time.

## PulsHealth Pro purchases

The app offers optional monthly or yearly auto-renewing PulsHealth Pro
subscriptions and a one-time Lifetime Pro purchase through Apple's StoreKit
framework. Apple processes payments under the Apple Account
used for the App Store. The developer does not receive payment-card details.
The app reads Apple's verified purchase entitlements to decide which features
are available; it does not send health data, selections, exported files, or
server credentials to Apple to check a purchase. No third-party purchase
SDK or new PulsHealth account is used for this; the app does not upload receipts
to the developer. Separately, Apple can send signed purchase and subscription
events to the developer's server for operator email alerts. Those events include
the product, transaction identifiers, price, currency and subscription status,
without your payment-card details or health data. Alerts sent through Amazon SES
include the product, event time and associated transaction price, without buyer
identity, transaction identifiers or health data. The server keeps only an event
hash and delivery timestamps to prevent duplicate alerts, pruned after 90 days
when subsequent notifications arrive. Alert emails remain in the operator's
mailbox until deleted. These events are not linked to hosted health accounts
and do not control the app's verified purchase access.

For the existing-user thank-you, the app checks Apple's verified original app
build and keeps fixed gift start/end dates and a welcome acknowledgement in a
separate device-only Keychain item. These contain no health data, are not sent
to PulsHealth, and do not create an auto-renewing subscription. The expired
record remains so reopening the app does not restart the gift.

Free access includes Explore, unlimited manual exports of all health data types
and formats from the most recent 30 days, and automatic sync of up to five
health data types from the most recent 30 days. Pro removes these app limits;
Apple Health permissions still apply. Data Requests use the manual-export
history limit. A health type counts once across raw readings, enabled
aggregates and all the databases you sync to. Subscription expiry keeps saved selections and existing server
data; a selection over five types pauses syncing until reduced or upgraded.
Every Pro purchase includes current and future PulsHealth app features;
PulsHealth server, hosting and other services are separate. Lifetime has no
renewal or expiry, but a refunded or revoked purchase no longer grants access.
Buying Lifetime does not cancel an existing subscription; manage its renewal
separately with Apple. Restore Purchases and Manage Apple Subscriptions are
available from the plan row in Settings.

## App Store ratings and reviews

The app may ask Apple's StoreKit framework to show its standard review prompt
at a pause after a completed task. Apple decides whether to show it and
handles any rating or review you choose to submit under Apple's terms.
Settings → Support PulsHealth → Write a Review opens the App Store review page. Neither
path sends health data to Apple. StoreKit does not tell the app whether you
submitted a rating or review; any review you publish is visible on the App
Store. The timing counters described below remain in the app's own preferences.

The operator may check published App Store reviews through Apple's API and
receive email alerts containing the rating, review title and text, country or
region, and publication date. Review nicknames are not copied into these
alerts. A private delivery log stores review IDs and check timestamps to avoid
repeat alerts. This process does not access or link reviews to health records.
Alerts remain in the operator mailbox until deleted.

## What the app reads

Only the Apple Health data types you enable in the app, and only for the date
range you set. Depending on your selection this can include quantities (steps,
heart rate, energy, weight, blood oxygen, …), categories (sleep, mindfulness,
symptoms, …), workouts together with their GPS routes and per-second sensor
series, and daily activity-ring summaries. Some of the types you may enable are
particularly sensitive — ECG, State of Mind, symptoms, cycle tracking (which
includes pregnancy, contraception and sexual activity) and workout GPS routes
among them. None of these is read unless you turn it on and
iOS grants permission for it. The full catalogue is visible in the app's Data
Types screen and in [`docs/protocol/catalog.json`](protocol/catalog.json).

With Workouts and Enhanced Data enabled, PulsHealth requests read access to the
supported workout metrics, including heart rate, speed and power, to read samples
attached to workouts. You can choose which metrics to allow. Syncing or exporting
those metrics as standalone samples requires selecting them separately.

If you fill them in, the app also sends the identity fields you typed into it —
name, email address, date of birth, biological sex — to the database you choose, including PulsHealth hosting, so
your data is stored under a person rather than an anonymous row and so
heart-rate zones can be computed. Every one of those fields starts unset. You
type them into Settings → Profile; the app never reads them from Apple Health or
anywhere else, and leaving them blank is fully supported.

Each upload also carries a `deviceID` so your database can tell one phone from
another. It is a random UUID the app generates for itself on first run — not
the advertising identifier, not `identifierForVendor`, not a hardware identifier; on a hosted account it is associated with you — and it goes only to your database, and into the files of an
export you make yourself.

## Where it goes

To the database you configure — the PulsHealth backend you run, a receiver
you built from the protocol, or the PulsHealth database if you chose it and
signed in — over HTTPS, authenticated with a bearer token. One-time requests can send a ZIP to a separate HTTPS destination you explicitly approve; ordinary exports go through the share sheet. See [Data Requests](#data-requests).

**Signing in to the PulsHealth database.** Connections → + → PulsHealth server → Sign in & continue opens the phone connection page at
`app.pulshealth.com` in iOS's sign-in sheet, after iOS asks whether the app
may use that site to sign in. The sheet is a browser run by iOS: what you
type into it goes to the developer's viewer, not through the app, and it
shares Safari's website data, so a sign-in made in Safari (where the email
inviting you to choose a password opens) carries over, and the viewer's
cookie is kept by iOS with Safari's, not by the app. On that page, Connect
this iPhone hands the app a pairing code — the
database's address, a token for this iPhone and your user ID — which fills
in the database fields, and shows the database it points to. The app
accepts only a pairing code from that sheet and checks it like a scanned
one. A code whose database is not under `pulshealth.com` is filled in as
your own database, with a warning naming its address, never as the
PulsHealth database; and the PulsHealth database is always shown with its
address. Before you apply it the app does one thing with it: a connection
test, which asks that database what it supports, using the token, and
uploads no health data. Closing the sheet changes nothing. Create Account
opens the developer's sign-up form in the same sheet; What the Developer
Holds, Manage Account and Delete PulsHealth
Account open the developer's pages in Safari, outside the app. A pairing code from the account page
opened on the iPhone in Safari (where the invite email leads) instead
reaches the app as an ordinary pairing link, which the app asks you to
confirm and then treats like any database's. (Versions up to 1.6 have no
sign-in sheet: there, the account page's pairing code is scanned or opened
like any other.)

**Setup links.** Someone who runs a server can send you a link that connects
the app to it and lists the Health data it asks for. The app shows you the
server's address and each type before anything happens, and you can switch off
any of them. A name or message in the link is what its sender typed, and
PulsHealth does not check it. Until you tap Continue nothing is applied and the app does not
contact that server. Continue tests the connection, asks iOS for access to the
types you left on, and starts sending them. PulsHealth does not check who runs
the server. What it receives is held by whoever runs it, under their own
policies. The name, email address, date of birth and sex you may have entered
for another database are not sent to it. The link can lead through a page on
pulshealth.com, which reads it in your browser: the part with the server, token
and user ID follows a `#`, which browsers do not send, and that page loads no
analytics.

**Requesting data.** The app can make such a link for you to send to someone
else. For a server you run, it asks that server, and no one else, for a new user
and a token for that person. The link holds your server's address, that token and
user ID, the types you ask for, and the name and message you type, if any. You
choose how to share it. The app does not store the link. What people send you is
on your server, and you are responsible for it. If you choose the PulsHealth
server or a file instead, [Data Requests](#data-requests) describes it.

**One-time links.** A link can also ask for one copy of some of your Health data
for fixed dates. The app shows the server's address, each type and the dates, and
you can switch off any type. Nothing is read or sent until you tap Continue.
Continue tests the connection, asks iOS for access to the types you left on, and
sends that copy to that server. Nothing is sent after it, no connection is saved,
and your own sync and its database do not change. The copy goes under a
device ID made for that link, which does not tell the server which other links or
servers this iPhone has used, without the name, email address, date of birth and sex you
may have entered in the app. Readings include the name of the app or device that
recorded them. As with setup links, PulsHealth does not check who runs the
server, and what it receives is held by whoever runs it, under their own policies.
The app cannot take a copy back. The link can lead through a page on
pulshealth.com that works the same way as the one for setup links. The page there
that makes links works in the browser alone: what is typed into it is not sent to
the developer, and it loads no analytics.

**Invitations from a business or a study.** A link or QR code from a business or
a study asks to share some of your Health data with it, once or over time.
Opening it asks PulsHealth's server who is inviting you and what they ask for;
nothing about you or your health is sent. The app then shows the business, its
server's address, each type, how often and until when, and you can switch off
what it marks as optional. A study also shows its own consent form. Until your
last Continue nothing is joined, read or sent. That Continue asks iOS for access
to the types you left on and joins. From then on your readings go from your
iPhone **straight to the business's server**. PulsHealth does not receive them.

So that the business can see who is connected, the app also tells PulsHealth's
server: the name, email address or both that the business asks for (or only the code a study gave you),
that you agreed and are 18 or older, the types you left on, those your iPhone
does not have, and, about once a day, how many readings of each type were sent
and when, types with no readings, a date before which iOS lets the app read
nothing, an error from the business's server, whether Background App Refresh is
on, and the app and iOS versions. These messages never hold a reading. Your
readings carry the name of the app or device that recorded them. The name, email
address, date of birth and sex you may have entered for another database are not
sent. Your own sync, its database and your plan do not change.

You can switch off optional items, pause or leave at any time in Connections.
Leaving stops new data and removes the tokens from your iPhone. What the
business already has stays with it, under its own policies, and the app cannot
take it back: ask the business to delete it.

Plain `http://` is permitted **only** for hosts on your local network
(`localhost`, `*.local`, and the private IP ranges `10.x`, `172.16–31.x`,
`192.168.x`), because a self-hosted database commonly lives on a home network
where a public TLS certificate is awkward. Every other address must be `https://`;
the app refuses to save or use a plain-HTTP address for any host outside those
ranges. This is enforced both by the app's own validation and by iOS App
Transport Security (`NSAllowsLocalNetworking`).

## What stays on the device

Connections lists the databases you sync to. You can have several, and the app
sends to each one only the types you chose for it. Pausing one stops sending to
it. Removing one deletes its connection, credential and sync progress from this
phone; it does not delete already uploaded server data or revoke credentials on
the server. Databases that an earlier version of the app kept as inactive are
paused: the app sends them nothing until you resume them.

- **Saved database credentials.** Each paired database/user has its own bearer
  token in the iOS **Keychain**
  (`kSecClassGenericPassword`, accessibility
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` — readable after the first
  unlock following a restart so background syncs can run, and bound to this
  device so it is never restored onto another one from a backup). It is
  scrubbed out of logged error messages and anything the app exports.
  **One exception, and only when the Keychain refuses a write:** rather than
  lose the token — which would stall every sync until you typed it in again —
  the app keeps it in its own state file until the Keychain accepts it, then
  removes it. That file carries the same protection as the rest of the app's
  data: unreadable until the first unlock after a restart, and excluded from
  device and iCloud backups, so a parked token is never carried off the phone.
- **Copies you sent with a one-time link** — one file listing, for each copy, the
  server's address, the user ID in the link, when it was sent, its dates and its
  data types. It holds no readings and no token, is excluded from backups, and is
  not sent anywhere. You can remove an entry in Connections → Connection history.
  While a copy is being sent, a temporary file records how far it got; it holds no
  readings and is deleted when you close the link or at the next launch.
- **Connections to a business or a study** — for each one, the invitation as you
  accepted it (its wording, types and dates), the name, email address or code you
  gave, the server's address, when it last sent and how far it got, any pauses,
  and what is waiting to be reported. Its two tokens are in the Keychain, as
  above. It holds no readings, has the same file protection as the sync state and
  is excluded from backups. If joining got no answer, what you entered is kept
  until a later try gets one. A connection that ended stays in Connections →
  Connection history until you remove it.
- **Sync state** — for each database, one file, `sync-state.json`, in the app's
  private container, holding its configuration, its optional connection name, whether
  it is paused and its sync progress. Connection names stay on this iPhone and are never uploaded.
  The configuration includes the database URL, chosen types, start date, the
  identity fields if you filled them in, and — if you signed in to the
  PulsHealth database — the database address that sign-in delivered, so the
  app can tell that database from one you run. The state also includes opaque
  HealthKit query anchors,
  per-type counters, progress watermarks, and workout UUIDs paired with metric
  identifiers and SHA-256 content fingerprints of successfully uploaded workout
  streams. These fingerprints help skip unchanged uploads; they contain no
  individual point values or timestamps. It is written atomically with
  iOS file protection and is excluded from device backups. It holds **no health
  samples** — a sync streams those to your database and keeps none of them in
  the app. The one time health samples rest in the app's storage is an export you
  asked for, briefly, as described under [Exports](#exports); the analysis
  summaries below are derived numbers, not samples.
- **Earlier versions** may have left a protected, backup-excluded file of medication
  identifiers and local aliases in the app container. The current app does not read it.
- **Analysis summaries** — when you analyze a data type on the Explore tab,
  the app reads the past year of that type from Apple Health and keeps a
  *summary* of it, one
  small file per type (`profiles/<type>.json` in the app's private container),
  so the next visit does not repeat a read that can take minutes: how many
  samples there are, the first and last dates, how many fall on each day, the
  spread of values (minimum, maximum, average, a few percentiles and a
  histogram of at most a few dozen bins), the typical time between samples,
  and how many came from each source app or device, by name. It never holds
  an individual sample, a timestamp paired with a value, a sample identifier
  or any metadata. These files carry the same protection as the sync state
  (unreadable until the first unlock after a restart, excluded from backups),
  are rewritten when the type's data changes, and are removed when you delete
  the app.
- **Logs and background-activity telemetry** — an in-app event log and a record
  of each background wake (when it ran, how long, how many samples moved). They
  stay on the device unless *you* share them from the Activity
  screen, which writes them to the app's temporary directory for the share
  sheet and deletes them when you leave that screen (and at the next launch,
  if the app was closed first). They hold counts and timings, not health
  values.
- **App preferences and review timing** — `UserDefaults` holds Health-access,
  onboarding and background-scheduling flags, Explore display preferences,
  Export file options (such as the date format),
  and the counters used to space App Store review requests: active days,
  foreground visits, successful-upload days, the latest counted upload date,
  the date syncing first succeeded on three distinct days,
  and request-attempt dates, versions, sources (Explore, Export or Sync) and
  count. These contain no health values, type identifiers or account details,
  and are not sent to the developer or an analytics service. A request attempt
  does not indicate whether you rated or reviewed the app.

- **Saved exports** — if you save an export to make it again: the name you gave
  it and what it covers, which is the data types, the range and the file format.
  They hold no readings and are not sent anywhere. They are kept with the app's
  preferences, so a backup of your iPhone includes them, and up to three of the
  names appear in the menu of the app's icon on your Home Screen. Delete one in
  Export → Saved Exports.
- **Reminders** — your choices in Settings → Reminders, which business
  connections you want none for, the date the next one is due, and whether the
  app has asked you about more. See [Reminders](#reminders).

Deleting the app deletes all of this from the phone, a staged export included.
It does not delete anything already uploaded to your database, or any exported
file you saved or sent somewhere else — those are yours to manage.

## Maps of your workouts

When you open the page of a workout that has a route, the app shows the route on
a map from Apple. To load it, your iPhone asks Apple for the map of that area, so
Apple can tell which area you looked at. The app draws the route itself, on the
phone, and does not send it to Apple. To show the name of the town, the app sends
Apple the place where the route starts, rounded to about one kilometer. No heart
rate, time or other reading goes with it, and nothing goes to the developer.

This happens only when you open such a page. Apple handles these requests under
its own privacy policy.

## Exports

The Export tab writes the data types and series you choose for it, for the
time range you pick, to files on the phone: CSV, JSON, or JSONL (the same format the app
uploads), zipped into one file if you ask for that. It works with no database
configured and makes no network request. An export runs when you start it, on
the tab, from a saved export or from the menu of the app's icon, or when a
shortcut you made runs one of the app's actions in Apple's Shortcuts app. If you
let a shortcut run by itself, for example every Monday, the export runs then
too, also in the background. The app never starts one on its own.

A workout's page has a **Share Workout** button. It writes that one workout to a
file, made and shared on the phone like an export: a GPX file with the route,
heart rate, cadence and power for other training apps (TCX for a workout
without a route), or a ZIP file with everything recorded during it. An export of
several workouts can hold such a file for each of them. **These files show where
you were**, often including your home. The files are made without a network
request. The page itself shows an [Apple map](#maps-of-your-workouts).

- **Where the files are.** In the app's temporary directory, which iOS never
  includes in a device or iCloud backup. They carry iOS file protection
  (unreadable until the first unlock after a restart) and no other encryption.
- **How long they stay.** Until you have shared them: the app deletes its copy
  when the share sheet reports that the files were handed over. It also deletes
  it when you tap New Export (Delete Export before version 2.7), when you start
  another export, and every time the app launches — so an export you never
  shared, or one interrupted by a crash, does not outlive the next launch. A
  cancelled or failed export keeps nothing. A shared workout's file is deleted as
  soon as the share sheet closes, whether it was shared or not. Files made for a
  shortcut go to the next step of that shortcut. iOS does not tell the app when
  that step has them, so the app deletes its copy the next time it starts, or a
  shortcut asks it for files, an hour or more after they were made.
- **What is in them.** The health data you selected, as Apple Health holds it —
  which includes the name of the app or device that recorded each sample (for
  example the name you gave your Apple Watch). CSV can include source/device
  details and sample metadata when you enable those options; JSON and JSONL include them
  when available. CSV layout and splitting change how files are organized, not
  which health data you selected. A manifest file beside the data
  records your user ID, the app's random `deviceID`, the phone's time zone, the
  app version, the time range and the row counts — and, when Health access is
  limited to recent history (iOS 27), the date each limited type could be read
  from; a JSONL export repeats the
  `deviceID` and app version at the head of each batch, as an upload does. The files do **not** contain the bearer token,
  the database URL, or the name, email address, date of birth or sex from
  Settings → Profile.
- **Where they go.** Wherever you send them from the share sheet — Files,
  AirDrop, another app — or wherever the next steps of your shortcut put them. The app's Copy action is turned off for exports, so the
  files are not placed on the clipboard. Once a file has left the app it is an
  ordinary, unencrypted file: it is only as private as the place you put it,
  the app can no longer delete it, and the developer receives it only if you choose to send it to the developer.

## Data requests and ongoing sharing

Data requests are a separate, opt-in account feature. An organizer can
create a request for a person, group or study, with a purpose, contact, consent
text, specific quantity/category types, raw records or daily summaries, a start,
an end date or none, and a retention period or none. One with no end date keeps
collecting until you stop or the organizer closes it. One with no retention
period keeps what you sent until the organizer deletes it at your request or
either of you deletes the account. Both say so before you agree. Opening an invitation does not read or upload Health data. After you explicitly approve, the app sends only
the selected scope to the PulsHealth account server for that organizer.

Each enrollment has a separate upload credential in the device-bound Keychain
and protected, backup-excluded local consent, anchors and diagnostic state.
Uploads exclude account profiles, source/device names and arbitrary metadata.
They include health values, timestamps and record keys scoped to that enrollment;
these are sensitive health data, not a promise of anonymity. The server operator
can read contributions. The organizer sees a participant code and can download
contributions, without access to your personal database or account email.

You may participate in multiple requests. Pause or stop disables this iPhone’s
upload path immediately; an offline server update is retried when the app is
next opened online. Resume starts from now and does not fill the paused interval.
Signing out stops sharing on this iPhone. Existing uploaded records remain
subject to the request’s retention policy, and downloaded copies cannot be
recalled. Contact the organizer about their copies. Account deletion removes
your server contributions and any requests you own. Records beyond retention
are excluded from exports and removed by hourly cleanup; operator backups have
their separate retention. Background updates depend on iOS and Health access.

The app also keeps locally removed connection IDs in a protected,
backup-excluded file on this iPhone. It keeps nothing of a request you make for
others: the PulsHealth website lists it and lets you download what arrived.

You can request deletion for an individual collection contribution, with or
without withdrawing from future sharing. The organizer can stop further uploads
and delete server records and receipts before confirming. Deletion status and
request/completion timestamps remain until account deletion. Downloaded copies
and operator backups require separate handling. Removing a connection from this
iPhone also stops the sharing and hides its local entry; it does not erase
recipient data, and a deletion you requested stays requested.

Invitation links contain an access secret and should be shared only with intended
participants. Public directory listing is optional and reviewed, shows request
information only, and is not verification of identity or research approval.
[Data requests](collection-requests.md) describes the flows and safeguards.

## Data Requests

Asking for data once makes a self-contained link and QR code describing
requested data types, fixed inclusive dates, file options, purpose, contact and,
if you enter one, your email address or an HTTPS upload destination. The app does
not store the link. It leads through a page on pulshealth.com, which reads it in
the browser: the request follows a `#`, which browsers do not send, and that page
loads no analytics. It contains no health data or app sync
credentials. Anyone with the link can read and edit its details; requester
identity is not verified. Links expire after 30 days by default, can be reused
by multiple people, and cannot be remotely revoked. Request details appear in
the export manifest, so do not put participant secrets in them.

Opening a request shows its details before any health read, and you can switch
off any type it asks for, and the GPS routes of workouts on their own. **Create
File** creates the file and opens the share sheet. If the request names an email
address, it opens an email to that address instead, with the file attached. You
send it, or don't, from your own account in Apple's Mail; the app itself sends
nothing. For a request that names a server, **Continue** creates that ZIP and
uploads it directly to the displayed server in one action. A file with something
missing is sent only after a separate **Send What’s There** choice. Apple Health
can return no records when permission is denied; empty data does not prove
that access was granted. There is no study enrollment, participant account,
ongoing synchronization, or research consent process in this feature.

Request exports use fresh random export user and device IDs and exclude your
configured profile and sync credentials. Health records still contain source
names, sample identifiers and other potentially identifying information; the
files are not anonymized. Temporary files use the export protections described
above and are removed after confirmed delivery, successful share handoff,
an email you sent,
deleting or closing the request, or the next app launch. A failed upload keeps
the file only for retry in the current request session. Nothing is saved as a
scheduled job or a persistent request history.

Direct delivery uses HTTPS, with no app account cookie or bearer token and no
redirects. The endpoint receives the ZIP, request ID, random submission ID,
SHA-256 checksum and normal network information such as the IP address.
PulsHealth confirms delivery only when the endpoint returns a matching receipt;
this is not verification of the recipient's identity, retention practices, or
study participation. Trying again reuses the same submission ID and file. Stop ends
further work but cannot recall a copy already received. Manage received copies
with the recipient under their own policies.

## Camera

The app uses the camera to read QR codes for database pairing, Data Requests,
one-time links and invitations.
The camera runs only while the scanning screen is open. No photo or video frame
is recorded, stored, or transmitted. Only the decoded text leaves the scanner.
If you decline camera access you can enter or paste a link instead. A pairing
link asks for confirmation before filling database fields; a setup link shows
the server and the data it asks for before it applies anything; a one-time link
shows the server, the data and the dates before it sends anything; an invitation
shows the business, its server and the data before you join; a request link shows
its data, dates and destination before you choose to generate or send anything.

## Reminders

If a connection has had no data for a while, the app can show a notification.
By default that is one, after 7 days, delivered quietly to Notification Center;
iOS shows it with sound and banners only if you allow that. Settings → Reminders
changes it or turns it off. A business or study you joined sets its own; the
invitation says after how many days, and you can turn it off on the connection's
page.

The iPhone sets these notifications itself, ahead of time. They are not push
notifications: nothing is sent to us, to Apple or to a business, and nobody is
told whether you allow them. A reminder can name your server or the business and
the date data last arrived. It never names a health data type or a reading, and
it does not name a study.

## PulsHealth Share

PulsHealth Share is a separate, free app for people whom a coach, a team, a
business or a study invited. Everything here about
[businesses](#pulshealth-for-businesses), the camera, reminders and what stays on
the iPhone applies to it too. It has no export, no account and no server of your
own.

- **Before you join**, the app asks our server which businesses and studies chose
  to be listed on its first screen, and what the invitation you open says. It
  sends nothing about you.
- **Your readings and your answers to surveys** go from your iPhone straight to
  the server of the business or study. We never receive them. We learn that you
  answered a survey and when, not what you answered.
- **Questions after something happens.** A business can have the app ask you
  something after a workout, a short night, some days without a workout or a new
  reading, or give you a card to fill in at any time. Your iPhone notices these
  itself, only from data that you share with that business. Your answer goes to
  the business's server with the time and kind of what it is about, such as a run
  this morning. We are not told that you were asked, or that you answered.
- **Messages.** We store what a business writes to you, so that the app can fetch
  it. You can't reply in the app, and nobody is told whether you read a message.
- **On your iPhone**, the app keeps the messages and the questions. It keeps an
  answer only until the business's server has it. That file is protected and
  excluded from backups like the rest, and goes when you remove the connection.
  For a question about a workout, a night or a reading, it also keeps when that
  was and the kind of workout, until you answer or the question closes, a day or
  two later.
- **Notifications** say that something new is there, not what. The exception is a
  question that the business lets your iPhone show and take an answer to on the
  lock screen. In iOS's notification settings, Show Previews hides that text while
  the iPhone is locked. The iPhone makes
  them itself when it checks in, or ahead of time for a survey. They are not push
  notifications.

## PulsHealth for Android

PulsHealth for Android reads **Health Connect**, the place on your phone where
health and fitness apps save their data. This section says what the Android app
does. Where another section mentions Apple Health, an Apple Account, iOS or the
Keychain, it is about the iPhone app. PulsHealth Share is only for iPhone.

**What it reads, and what for.** Only the types you choose and allow, to show
them to you in Explore, to write the files you export, and to sync them to a
server you connect:

- activity and workouts: steps, distance, climb, floors, wheelchair pushes,
  energy burned, activity intensity, workouts with speed, power and cadence, and
  cardio fitness;
- body measurements: weight, height, body fat, lean, bone and water mass, and
  metabolic rate;
- vitals: heart rate, resting heart rate, heart rate variability, blood oxygen,
  breathing rate, blood pressure, blood glucose, and body and skin temperature;
- sleep, mindfulness, nutrition and water.

Three things are asked for separately, and the app works without them: data older
than 30 days, reading while the app is closed so that your server stays up to
date, and the maps of your workouts. The app never writes to Health Connect.

**Where it goes.** To the servers you connect, once or continuously, into the files
you export, and to the people or businesses whose request you accept. We, the
developer, receive your health data only if you choose the PulsHealth server, or
accept a request that is collected on it. We do not sell it, and nobody uses it
through us for advertising, or for decisions about credit, insurance or work. The
app has no advertising, analytics or tracking. Connections to a server are
encrypted with HTTPS.

An upload holds the records you chose, or summaries of them that you chose, such as
a day's average heart rate. Records come with their times, the app and the kind of
device that recorded them, Health Connect's ID for each record, and a workout's map if
you allowed it. An upload also names your phone's time zone, the app's version, the
user ID that belongs to your server, and a random ID the app made for itself. That ID is not your
advertising ID or a hardware number.

**Your profile is optional.** You can type in a name, an email address, a date of
birth and a biological sex. They stay on your phone until you switch on a server
that should get them; that is off for every server at first. Switching it off again
stops sending them, and the server keeps what it has.

Whoever runs the server holds what it receives, under their own policies. If you
run it, that is you: see
[What you are responsible for](#what-you-are-responsible-for-as-a-self-hoster).

**The PulsHealth server and your account.** Explore, Export and your own server need
no account. An account is needed only for the PulsHealth server, to have others'
data collected there, and to answer a request that is collected there. You create
it and sign in on our website, which the app opens in your browser. New accounts
wait on a list until we approve them. What we store for an account and how to
delete it is under
[If you use the developer's viewer](#if-you-use-the-developers-viewer).

**When someone asks you for data.** Opening a link sends no health data. You see who
asks and for what, and nothing is sent until you agree. The name in a request is
what the sender typed; we have not checked it.

- **A file.** The app makes a ZIP of what you leave switched on. You share it
  yourself, or it goes to the server that the request shows, with the request's ID
  and a random ID for that delivery. The app then deletes its copy. See
  [Data Requests](#data-requests).
- **A business or a study.** Your readings go straight to the server of the business
  or study, and never to us. We store for it your name and email address, or the
  code it gave you; a random ID for this connection; what you agreed to share and when; and how many records of each
  type were sent, on which days, with the app's and Android's version. See
  [PulsHealth for businesses](#pulshealth-for-businesses). Its messages and surveys
  are not in the Android app.
- **A request collected on the PulsHealth server.** Here we do receive the health
  data you agree to send, and keep it for the person who asked. They see a code
  instead of your name and email address, and can download what you sent. You can
  stop, and ask for what you sent to be deleted. See
  [Data requests and ongoing sharing](#data-requests-and-ongoing-sharing).

**When you ask others for data.** The app makes a link or a QR code, which you share
yourself. If the data is to be collected on the PulsHealth server, your request goes
there with what you typed, such as your name and message. The app keeps none of the
requests you make.

**What stays on your phone.** Your connections and your sign-in to our website, with
their tokens encrypted by a key in the Android Keystore; which types you chose and from which day; how far syncing
got, for each type and summary; when it ran, how many records it sent and what went
wrong; your reminder settings; your profile, if you typed one in; the IDs of workouts whose map was
not sent; for each business or request you share with, what you agreed to, and for a business
also the name, email address or code you gave it; for each record sent to a request
collected on the PulsHealth server, its ID, type, start time, when it was last
changed and how many values it had; and, for each copy you sent once through a
link, the server, the user ID in the link, the dates and the types. None of it is in Android's backup, and none of it is a health
reading. An export is written to the app's private temporary storage. It is deleted
when you start another export or tap New Export, and otherwise about a day later.
Copies you share or save stay where you put them.

**What is in an export.** The records you chose, with Health Connect's record IDs and
the names of the apps that recorded them, your time zone and the app's version.
JSON and JSONL also hold the model of the recording device and a random ID made
for that one export; CSV holds the model only if you ask for it. Workout maps are
included only if you switch them on. The files hold no name, user ID or ID of
this phone.

**Camera.** Used only to scan a QR code, while that page is open. The picture is read
on your phone and is neither kept nor sent. You can paste a link or type instead.

**Notifications.** Used only to remind you when a server stops getting data, if you
allow it. The app sets them itself, on your phone. They name the server and a day,
never a type of data.

**Activity report.** You can share a report of recent syncs with anyone you pick. It
holds times, counts and errors, and no readings, addresses or tokens.

**Changing and deleting.**

- Take access away at any time in Android's settings, under Health Connect. The
  app then stops reading those types.
- When you correct or delete a record in Health Connect, the next sync corrects or
  deletes it on your server too. Summaries you sync are worked out again as well,
  those more than a week old within about a month.
- Disconnecting a server stops sending and removes the connection from your phone.
  What the server already has stays there until you, or whoever runs it, deletes
  it.
- Removing the app deletes everything it kept on your phone.
- To delete what the PulsHealth server holds, delete your account: Settings → Delete
  account, or <https://app.pulshealth.com/account#delete-account>. You can also write
  to support@pulshealth.com, also for help with your own server.

**Purchases.** The Android app shows the PulsHealth Pro plans, but does not sell
anything yet. Everything is free for now.

**Google.** Google Play handles downloads and reviews. If you let Android share
usage and diagnostics, Google shows us crashes and errors with the phone model
and Android version. We add no health data to them.

PulsHealth's use of information received from Health Connect follows Google's
[Health Connect permissions policy](https://support.google.com/googleplay/android-developer/answer/9888170),
including its Limited Use requirements.

## Health data and Apple's rules

PulsHealth does not use HealthKit data for advertising, marketing, or
data-mining purposes, and does not sell HealthKit data. Uploads go to
the database you set up — your own, or the PulsHealth database if you chose
it, where the developer holds it for you as described
[below](#if-you-use-the-developers-viewer) — and an exported file or a one-time
copy goes only where you send it, including a destination you approve. Likewise, the only AI assistant that reads data from the
PulsHealth database is one you connected and approved yourself, and it can
be revoked at any time.

## Children

PulsHealth is not directed at children. Hosted accounts are approved individually.
Do not submit a child's health records to the hosted service without first
contacting support@pulshealth.com about eligibility and required consent.

## What you are responsible for as a self-hoster

Because you run the database, the parts of the system that would normally be a
provider's responsibility are yours:

- **Where your database runs and who can reach it.** Exposing the ingest endpoint
  to the internet, putting it behind a VPN, or keeping it on your LAN is your
  decision. The project's documentation binds every service to loopback by
  default.
- **TLS.** The app requires HTTPS for anything that is not a local-network
  host, but the certificate and the reverse proxy in front of the ingest
  endpoint are yours to provide.
- **The tokens that let a phone write.** While the shared `PULS_TOKEN` is
  enabled, anyone who has it can upload and delete data for any user in your
  database. A per-device token is bound to one user and can be revoked on its
  own; once every phone has one, turn the shared token off
  (`PULS_ALLOW_SHARED_TOKEN=false`). Rotate or revoke any token that leaks.
- **Data at rest, backups, and deletion.** Your database holds identifiable
  health data. Encryption at rest, retention, and honouring your own deletion
  requests are yours to arrange. The project ships a backup service, but it is
  opt-in and off until you turn it on — until then the Postgres volume is the
  only copy.
- **Anyone else you let use your database.** If you host other people's data, you
  are the data controller for it, and any obligations that come with that are
  yours.
- **Anything you connect to the database.** Grafana, the web viewer, the MCP
  server for AI assistants, notebooks, and your own queries all read the same
  database. What you point at it, and what those tools do with the data, is
  outside the app's control. An AI assistant connected to the MCP server —
  with its token, or through the viewer's sign-in and consent screen if you
  turn that on — hands what it reads to that assistant's provider, under
  the provider's terms.

## If you use the developer's viewer

Sean Wade operates the PulsHealth hosted service as an individual, with its
primary database and managed backups in the United States and the web viewer
at `app.pulshealth.com` — the **PulsHealth database** the app offers under
Connections → + → PulsHealth server. You create an account there (the app's Create Account
opens the form), or the developer invites you. What happens to your data:

- **Signing up.** The sign-up form stores your name, email address, an
  optional note, and your browser's IP address and name, and emails them to
  the developer. They are used only to set up your account and to contact
  you about it. Nothing else is created for you, and your iPhone cannot
  send anything, until your account is set up and you have chosen a
  password from the emailed link. You can ask for your sign-up to be
  removed at any time by writing to support@pulshealth.com.
- **The app still works exactly as described above.** Once your account is
  set up, you sign in from Connections → + → PulsHealth server (or open the account page's pairing code on
  the iPhone), and the app uploads only to the database address that code
  gives it — in this case the developer's. A one-time Data Request can separately
  send an export to a destination you review and approve.
- **The developer holds your data.** Everything the app uploads (the health
  data you chose to sync, and the identity fields if you filled them in) is
  stored in the developer's database under your own user ID. This includes
  precise GPS coordinates in workout routes if you enable route syncing. The
  operator can access it. The service processes records to display your
  history, calculate charts and summaries, maintain syncing, and answer requests
  from assistants you authorize. Health data is not sold or used for advertising,
  marketing, or unrelated profiling. Access is limited to providing, securing and
  supporting the service, the service providers described below, and recipients
  you authorize. Each signed-in viewer account is restricted to its own records.
- **How storage is protected.** Uploads use HTTPS. The database uses separate
  service credentials and per-account access controls. It stores readable health
  records so the service can query them; it is **not end-to-end encrypted**, and
  these controls do not prevent the operator from reading records. The current
  hosted database and backup files do not have an additional application-level
  encryption layer. Cloudflare terminates hosted HTTPS connections as described
  below. Do not treat a user ID, a compressed backup or a password hash as
  encryption or anonymization of your health records.
- **How long records stay.** Synced health records, profile information and
  successful-upload diagnostics stay until you delete your hosted account or
  applicable records are removed by sync. Disconnecting, disabling a data type,
  revoking Health access, or uninstalling the app stops future collection as
  applicable; it does not erase records already received. Account deletion is
  the way to request removal of all hosted records. Undecided signup requests
  stay until approved, declined or withdrawn; approved signup requests are
  removed from the database after 30 days. Account email and support copies are
  handled separately as described below.
- **Sync diagnostics.** Alongside health records, the database retains an
  operational record of each upload: device/user and batch identifiers, types
  and counts, byte size, export/receipt times, and whether sync was triggered
  by foreground use, a manual action or background delivery. Wake identifiers
  correlate related uploads; the server also records processing timings.
  Authenticated uploads that fail retain status, failure stage and a bounded
  diagnostic message, without the health-data request body, for 90 days.
  These records diagnose missing or delayed sync and support the service;
  they are not used for advertising or audience analytics. Deleting your
  account removes its upload and rejection records too.
- **Reporting time zone.** The syncing phone sends its current time-zone
  identifier with uploads. For a newly approved hosted account, its first
  upload initializes the account's reporting time zone. You can change that
  setting on the account page; travel does not silently change it. Older
  accounts use the server's default until you choose a setting. It determines
  how raw samples are grouped into days and displayed. Activity rings and
  phone-computed aggregates retain the calendar in which the phone recorded
  them, so changing this setting does not rewrite those records.
- **Your viewer account.** Signing in stores your email address, a one-way
  hash of your password (never the password), and, for each browser you sign
  in from, when it signed in and was last used, its browser and system name,
  and its IP address. The viewer sets one cookie, which keeps you signed in;
  it holds a random value and nothing else.
- **The demo.** "See the live demo" signs you into a shared demo account
  that shows de-identified sample data and lets you change nothing. That
  session records no IP address or browser name, and ends after two hours.
- **Connecting your iPhone.** If you signed up, the account page
  makes a pairing code that lets your iPhone upload to your records — the
  one the app's sign-in sheet receives (family members' iPhones are paired
  by the developer). It is shown once and only a hash
  of it is kept; the account page lists your connected iPhones and lets you
  disconnect each.
- **AI assistants you connect.** You can connect an AI assistant that
  speaks the Model Context Protocol (MCP) — the Claude app or claude.ai as a
  custom connector, Claude Code, or another MCP client — to your records.
  The assistant reaches the developer's MCP server, which sends it to sign
  in at `app.pulshealth.com`; there a consent screen names the assistant (by
  the name it gave itself, which the viewer cannot verify), where it will
  send you back, and the account it will read, and nothing is granted until
  you tap Allow. What it grants is **read-only** access to all the health
  data stored under your user ID and your profile (the identity fields the
  app uploaded, such as your name and date of birth) — it cannot
  upload, change or delete anything, and it cannot read anyone else's
  records. It lasts until you revoke it under AI assistants on the account
  page, which lists each connected assistant with when it was connected and
  last used. Revoking stops it from renewing at once; the short-lived
  access it already holds runs out within **30 minutes**. Changing or
  resetting your password, having your account disabled, or deleting it
  revokes every connection the same way, and a connection unused for 60
  days lapses on its own.
  **What the assistant reads goes to its provider** — for Claude,
  Anthropic — **under that provider's terms and privacy policy, not this
  one.** The developer does not choose, see or control what the provider
  keeps, and revoking a connection stops further reads but does not delete
  what the provider already received. The developer sends your data to no
  AI provider on its own; it answers only the requests your connected
  assistant makes.
  For the connection, the viewer stores each assistant's registration (the
  name it gave itself and the addresses it may send you back to), and for
  your connection a one-way hash of its renewal token and when it was
  created, last used and revoked; the five-minute sign-in code is likewise
  kept only as a hash and used once. The 30-minute access tokens are
  signed, not stored. Deleting your account deletes your connections;
  expired codes and dead connections are deleted automatically, as is a
  registration no connection has used for 30 days.
- **Password recovery.** Forgot password sends a single-use link to the
  account's email address. It expires after 30 minutes. The database keeps
  only the link's hash and a snapshot of the account's password hash and
  password-change time to reject stale links; successful reset removes all
  recovery links for that account. Expired records are cleaned up hourly.
  Short-lived counters keyed by hashed email and IP address limit abuse and
  are also cleaned up hourly. A completed reset signs out browsers and
  revokes connected assistants (their already-issued access expires within
  30 minutes); it does not disconnect your iPhone's sync token.
- **Email and support.** Messages about your account — invitations and password-
  recovery links — are sent through Amazon Simple Email Service from
  `noreply@pulshealth.com`. There is no account mailing list. Signup notifications
  also go to the operator's mailbox. Please do not send health records or
  credentials to support unless needed to resolve a specific issue. Voluntarily
  provided support material is used only for that issue. The operator removes
  resolved support material and signup notification emails within 30 days and
  checks for these copies when handling a deletion request. Automatic database
  deletion does not itself erase a mailbox or a copy held by an outside recipient.
- **Cloudflare carries the hosted database's traffic.** `app.pulshealth.com`,
  the sync receiver at `ingest.pulshealth.com`, and `mcp.pulshealth.com` that
  a connected AI assistant reads from are reached through Cloudflare, which
  terminates their TLS connections. It handles the pages you open, the
  health data your phone uploads and the answers an assistant receives, under
  [Cloudflare's privacy policy](https://www.cloudflare.com/privacypolicy/).
- **Maps.** A workout's route map is drawn by your browser fetching map tiles
  directly from the provider named on the map (Esri, OpenStreetMap or
  OpenTopoMap). Those requests carry no health data, but they do reveal to
  that provider which area the map shows, and the viewer's address.
- **Leaving.** **Delete my account and data** on the account page (the app's
  Delete account, under Settings → Profile → Advanced, opens it)
  disables your account, signs out browsers, disconnects iPhone uploads and
  revokes connected assistants. The service immediately attempts to remove
  your account, profile and stored health records, including derived database
  summaries and device names no other account uses. If interrupted, removal
  retries automatically; no email or operator approval is needed to finish it.
  A private status link tells you whether removal is pending or complete.
  Removal normally finishes within minutes, but a large history or service
  interruption can take longer. The operator checks delayed requests and aims
  to resolve them within 24 hours; contact support@pulshealth.com if your receipt
  is still pending then. The request alone is not a completion confirmation.
  Tap Disconnect under Connections → Database (or delete
  the app) to stop it trying to sync.
  This flow is available to approved signups and invited personal accounts
  designated by the operator. Administrator, shared demo and protected
  operator-managed accounts are not personal signups and are managed by the
  operator. If your personal hosted account is classified incorrectly, contact
  support@pulshealth.com to correct it.
- **Deletion records and backups.** The private completion receipt is stored
  as a hash with request/completion dates and status. It no longer refers to
  an account after removal and is cleared 30 days after completion by the
  cleanup worker. A minimal deletion record containing only the old internal
  user UUID and request date is retained indefinitely, including in a separate
  restore-protection ledger. It contains no name, email or health records;
  its purpose is to prevent an older database backup from restoring deleted
  data into service. A backup made before deletion can still contain the old
  data until that archive expires. Managed database backups are taken daily
  and expire after seven days, checked at least hourly while the backup service
  is running. Expiry runs even if a new backup fails. An outage can delay physical
  removal; overdue copies are removed when the service resumes and are not used
  to restore deleted accounts. There are currently no additional offsite database
  copies. Restoring an archive requires replaying
  the current deletion ledger before the restored service is opened. Copies
  you exported, or sent to another recipient or assistant, remain with those
  recipients and are not removed by deleting your PulsHealth account.

- **Operational logs.** Server security and operational logs can include network
  addresses, user/device/token and batch identifiers, health type names, counts,
  status codes and timings (not complete health-data request bodies). They are
  restricted to the operator and used for security and troubleshooting, not
  advertising. They are separate from the account database: account deletion
  does not selectively rewrite historical log files. Container logs rotate by
  size (up to five 50 MB files per service), rather than on a fixed age schedule.
  Do not send health data or credentials in URLs; infrastructure providers may
  also retain their own operational records under their policies.

## PulsHealth for businesses

Businesses can join a waitlist, and we approve each one by hand. Joining a
business's collection needs PulsHealth Share, version 2.7 or later of the
PulsHealth app for iPhone, or PulsHealth for Android.

- **The waitlist.** If you join the waitlist for PulsHealth's business plans, we
  store your email address, the name you give, the rough number of people, and
  your note if you write one. We use them only to tell you when you can start
  and to understand what you need. Please do not put health information in the
  note. A declined entry is deleted at once and an approved one after 30 days;
  one still waiting is kept until it is decided. Write to
  support@pulshealth.com to be removed at any time.
- **Businesses.** For an approved business we store its name, email address,
  logo, privacy notice, what it collects and its server's address, and the
  name, email address, time and version when it accepted the terms. If it adds
  teammates, we store their email addresses and when they last signed in, until
  the business removes them. We email the business when someone needs help, with
  numbers and no names, unless it turns that off. A message sent through the
  contact form on the business pages reaches us as an email. If it chooses to
  be listed in PulsHealth Share, anyone can see its name, logo and privacy notice
  and the title and data types of that collection.
- **Paying for a plan.** Paid plans are not open yet. When they are, a business
  pays on pages of Stripe, which receives its name, email address, billing
  address and payment details under
  [Stripe's privacy policy](https://stripe.com/privacy). We never receive the
  card number. We store Stripe's number for the business and its subscription,
  the plan and price, its dates and whether the last payment worked, until the
  business is deleted. Stripe learns nothing about the people who joined.
- **People who join a business's collection.** Your readings go from your
  phone straight to the business's server. PulsHealth does not receive them.
  We store, for the business, the name and email address you type, as far as it
  asks for them (or only the code it gave you), whether it approved you, its own ID for you, what you agreed to share and the text you
  agreed to, when your iPhone last connected and sent, how many records and
  bytes of each data type, which types stopped arriving, were turned off or are
  not on your iPhone, and your iOS and app
  versions. The business sees all of this. We also store the messages it
  sends you, the questions of its surveys, that you answered one and when (not for a question your iPhone
  asks after something happens, such as a workout, or one you log yourself), and
  whether you agreed when it asked for more data. Your answers to a survey go
  straight to the business's server, like your readings, and never to us. It is responsible for your data and
  for its server, and its own privacy notice applies there.
- **How long.** Those details are deleted 30 days after you leave, the business
  closes the collection or its plan ends. Counts for each day are deleted after
  60 days, and the history of events after 180. Messages, and the note that you
  answered a survey, are deleted after a year; a survey, a year after the
  business stops it.
- **Leaving.** You can leave at any time, and your iPhone stops sending. What
  the business already has stays with it: ask the business to delete it.

## Changes to this policy

This document is versioned in the project's public repository. Changes arrive
as commits, so the full history is visible at
<https://github.com/PulsHealth/pulshealth/commits/main/docs/privacy-policy.md>.

## Contact

- **Privacy, access, deletion and support:** contact Sean Wade, the individual
  operator, at support@pulshealth.com. Do not post health records, credentials
  or private account details in public GitHub issues.
- **General software questions:** <https://github.com/PulsHealth/pulshealth/issues>.
- **Security problems:** please use GitHub's private vulnerability reporting at
  <https://github.com/PulsHealth/pulshealth/security/advisories/new>, as
  described in [`SECURITY.md`](../SECURITY.md). Do not file a public issue for a
  security problem.

## The website

The preceding sections cover the app and the developer's own viewer. This section is about pulshealth.com,
which is a separate thing.

We use self-hosted Umami to understand page traffic, anonymous visitor and
session estimates, referring websites, browser/device characteristics, fixed
actions (such as App Store clicks and form results), button locations and
browser performance. Technical browser information and connection addresses
are processed to derive anonymous identifiers that rotate daily. Raw IP
addresses are not stored in the analytics database. Network providers can
process connection addresses to deliver and secure requests.

No analytics cookies, advertising identifiers, cross-site IDs, session recordings
or heatmaps are used. URL query strings and fragments, referrer paths, page
titles, identities, form contents and health data are excluded. You can exclude
this browser using the control below; it saves only an on/off preference until
you change it or clear site data. Do Not Track and Global Privacy Control are
respected. Old referral campaign cookies are removed. Previously collected
anonymous daily counters remain separate from Umami visitor/session reports;
periods when visitor tracking was disabled cannot be reconstructed.

When you open the App Store from this website, your browser can tell Apple that you
came from pulshealth.com. Apple gives us only totals of the resulting views,
downloads and purchases, never who made them.

Referral links count aggregate clicks before opening the normal homepage, without
remembering the campaign on your device. Separate, direct App Store campaign
links carry a shared campaign label to Apple. Apple may provide delayed,
privacy-thresholded download and purchase totals; these are not matched to
website visitors or health records. Clicks are not installations, and purchase
transactions are not necessarily new customers. A browser opt-out takes effect
on the page; a referral redirect can count before it opens.

Website statistics stay separate from the iPhone app and hosted health viewer.
Authorized AI assistants can read aggregate reports for the operator. The website's
sign-in links open the separate service at `app.pulshealth.com`, described above.

The interactive examples can open a health-data file you select. Its contents
are processed in memory in your browser, without uploading the file or storing
it in browser storage. The examples do not automatically send records to AI or map services.
Choosing Share opens your device’s sharing controls with the rendered image;
its destination depends on what you select.
Downloaded artwork is saved only when you choose to download it. Reloading or
resetting an example discards the loaded records.

Two forms on the site — "Sign up for updates" and the consulting contact
form — send exactly what you type into them (a name, an email address, and
for the consulting form an optional organisation and a message) to a form
endpoint the maintainer runs on Amazon Web Services, tagged with which form it
came from. Form contents are sent only when you press the button and are
never included in analytics. The updates list is used for the occasional
project announcement and nothing else.
