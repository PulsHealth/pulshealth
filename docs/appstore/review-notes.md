# App Review notes

Two things live here: the text to paste into **App Store Connect → App Review
Information → Notes** (limit 4000 characters), and the background a maintainer
needs to answer follow-up questions without inventing anything.

## Before you submit

The notes walk the reviewer through a sync to the **PulsHealth database**
with a demo account, the app's account-based path, which App Review signs
in to. A second, optional block covers the your-own-database path against
the throwaway review backend of [`review-backend.md`](review-backend.md).
(The first run and the export path in WITHOUT A SERVER need neither.)

**The demo account** (maintainer only, at submission time):

- Create it the way a stranger would, so it is a *self-service* account:
  create an account at `https://app.pulshealth.com/signup` (the app's Create
  Account) with an address you control, approve it on `/admin` (a new
  sign-up lands on the waitlist and cannot pair until approved, so the
  reviewer needs this pre-approved account), and choose its password from the invite
  email. An invited personal account can also pair, but use a self-service
  review account so the reviewer can exercise account deletion too.
- Put its email and password in App Store Connect's **Sign-in required**
  fields and in the two placeholders below. Never commit them.
- Its data goes into the production database under its own user ID, so
  delete it after review (see [After approval](#after-approval)).

| Placeholder | What it is |
|---|---|
| `<<<DEMO_ACCOUNT_EMAIL>>>` | The demo account's email address. |
| `<<<DEMO_ACCOUNT_PASSWORD>>>` | Its password. Change it, or delete the account, after review: it ends up in Apple's notes. |
| `<<<REVIEW_INVITATION_URL>>>` | A sample business's link **for everyone** (`https://app.pulshealth.com/join/…`), so that it works more than once. The business and its people are made up, and its server accepts the data ([Invitations](#an-invitation-from-a-business-or-a-study)). |
| `<<<REVIEW_SERVER_URL>>>` | Optional block only: the HTTPS URL of the review instance, e.g. `https://review.example.net`. Must be HTTPS and reachable from anywhere. |
| `<<<REVIEW_TOKEN>>>` | Optional block only: its `PULS_TOKEN`. Never reuse it after review. |

For 2.7, delete the YOUR OWN SERVER block before pasting: with it the text is
over the limit. Nothing else refers to it.

The field's limit is 4,000 characters. Measure the filled copy, including
line breaks. The optional backend block can be removed to leave more room.
Before submission, verify the deployed deletion and backup checks in README.md.
The notes describe this candidate, not a claim that it is live.

Do not paste a QR image into the notes — the reviewer cannot scan a picture on
the same screen they are reading. The typed path below is the one they will
use; the QR scanner is offered for completeness.

---

## Paste into the Review Notes field

```
WHAT THIS APP IS

PulsHealth explores and exports Apple Health and syncs it to the user's server or the developer-hosted PulsHealth server. New accounts need approval; use the approved account below. Explore, Export and one-time file requests need no account. Hosted data requests require sign-in.

DEMO ACCOUNT (PulsHealth server)

  Email:    <<<DEMO_ACCOUNT_EMAIL>>>
  Password: <<<DEMO_ACCOUNT_PASSWORD>>>

It is approved and holds only test data.

HOW TO EXERCISE THE APP (about 5 minutes)

1. Launch the app. Swipe through Welcome, Export and Always in sync.
2. On the final Health access page, tap Continue. Answer the Health permissions sheet (iOS 27 also asks which history to share; any choice works), then continue into the app.
3. Open Connections > + > PulsHealth server > Sign in & continue.
4. Sign in with the approved review account and tap Connect this iPhone. The app opens the connection review.
5. Choose types and history, then tap Apply to start syncing. The connection shows its server address and status.

ACCOUNT DELETION: Settings > Profile > Advanced > "Delete account" > "Delete my account and data". Access stops immediately; records are erased automatically. A private status link confirms completion.

WHAT YOU SHOULD SEE

On an empty device, add a Weight entry in Apple Health, then open its connection and pull down. Samples sent rises.

YOUR OWN SERVER (optional)

Connections > + > Your server > Enter details manually: enter Server URL <<<REVIEW_SERVER_URL>>> and Token <<<REVIEW_TOKEN>>>, then Continue. Review types and history, then Apply.

WITHOUT A SERVER

Open Export to create CSV, JSON or JSONL files for the share sheet. No network request is made; temporary files are deleted after sharing and at launch. A workout's page (Explore > Workouts) shares that workout as a GPX, TCX or ZIP file the same way. That page shows the route on an Apple map (MapKit).

PRO (optional in-app purchase)

Plans: Yearly (preselected), Lifetime, Monthly at US $12/year, $24 once, $2/month. Without Pro, Settings > PulsHealth Free opens the paywall: Continue buys the selected plan; renewal terms, Restore, Redeem Code, Terms (standard EULA) and Privacy are below it. Sandbox installs may get a 30-day early-user gift (Settings > Complimentary Pro); Your plan then lists the same plans under Choose billing. Free needs no purchase; hosting is separate.

WHY WE DECLARE NSAllowsLocalNetworking

HTTP is allowed only for local-network servers (localhost, *.local, unqualified names, private IPs), enforced in app validation. All others require HTTPS.

HEALTHKIT (Guideline 5.1.3)

- Read-only. The app never calls a HealthKit write API.
- Health data is not used for advertising, marketing or data mining, and is not sold. It leaves the app as sync to the servers the user sets up, exports the user shares, or one-time request delivery explicitly approved by the user. A workout's page with a route loads an Apple map of that area and looks up the town's name from the start, rounded to about 1 km; no health reading goes with it.
- Health samples are staged only for requested exports, in temporary storage excluded from backup. Analysis summaries stay on-device and are also backup-excluded.

CAMERA

Reads QR codes for servers, requests and invitations. No frame is stored or sent.

URL SCHEME (puls://)

Every link opens a review of who receives the data, what and which dates. Nothing is read or sent before Continue or Apply.

DATA REQUESTS

Settings > Request data. Choose One time and a type, then Create Link. The destination starts at They choose. Opening the link shows a review; Create File makes a ZIP to share. With Your email as the destination, it opens an email to that address in Apple's Mail sheet, or the share sheet if Mail is not set up. Sync to the PulsHealth server needs an account.

INVITATIONS

Businesses and studies can invite people to share with their own server. On the iPhone, open <<<REVIEW_INVITATION_URL>>> and tap Open in PulsHealth. The app shows who asks for what; Continue joins. Connections lists it, with Pause and Leave. It can include more types and dates than Free, for that connection only. The app sells nothing for this.

REMINDERS

If data stops arriving, the app can show a local notification (Settings > Reminders). By default it uses provisional, quiet delivery; no push server is used.

BACKGROUND MODES

"fetch", "processing" and HealthKit background delivery upload new samples.

Source (Apache-2.0): https://github.com/PulsHealth/pulshealth
Privacy policy: https://pulshealth.com/privacy
```

---

## Background for follow-up questions

### "Why does the app need an external database at all?"

It does not, for a one-off: the Export tab writes the selected Health
data to CSV, JSON or JSONL files on the device and hands them to the share sheet,
with no database and no network request, and the Explore tab shows what Apple
Health holds without either. The database is for the thing a file
cannot do — *continuous* sync into a database the user controls, so they can
query it with SQL, chart it in Grafana, or feed it to their own tools as new
data arrives. This is the same shape as other HealthKit exporters on the store;
the difference is that the destination is the user's own machine rather than a
vendor's cloud, which is the feature, not a limitation. For someone who wants
continuous sync without running a database, the app also offers the
developer's own instance, the PulsHealth database, with a PulsHealth account.

### "Is the app usable without a database?"

Yes, since 1.5 added the on-device export, and since 1.6 the first-run
flow does not ask for a database at all. Its four pages are "Unlock your
Health Data" (Explore, Export, Sync), Health access, one-time exports ("No
account and no database needed"), and "Always in sync" (the PulsHealth
database or your own), which says it is optional and can be set up any time
from the Connections tab, and links to pulshealth.com/#ways in Safari. The Connections tab
of an install with no database explains syncing and offers the two choices
(each opens the Database screen) instead of looking broken. The App Store description says the same.

What such an install does *not* do is anything in the background on its own:
exports run when the user taps Export, or when a shortcut the user made runs one
of the app's Shortcuts actions.

### "Why an account, and how is it deleted?"

The PulsHealth database holds health data for people the developer does not
know, so new accounts are let in by hand: the person creates an account on
`app.pulshealth.com/signup` (Create Account in the app), the developer
approves it, and an email invites them to choose a password. Signing in happens on that website, in iOS's
`ASWebAuthenticationSession`, and the app never sees the password; what it
receives is the pairing code the connection page makes for this iPhone. There
is no third-party or social login, so Sign in with Apple is not required
(4.8). Creating an account happens in the same sheet (Create Account), not in
Safari. Deletion (5.1.1(v)): Delete account under Settings → Profile → Advanced, whether or not the iPhone is connected, opens the account page's deletion
section directly (`/account#delete-account`). Delete my account and data signs
the person out and disconnects their iPhones, then automatically erases the
account and records, with retry if interrupted. A private receipt page distinguishes
pending from completed removal. Approved signups and operator-designated invited
personal accounts use this flow. No support email or manual approval is needed.
The minimal UUID/date restore-suppression ledger is retained indefinitely;
receipt hashes expire 30 days after completion. Older backups are subject to
retention and must have deletions replayed before being reopened. Confirm the
hosted retention configuration before submission. Disconnect in the app only
stops syncing.

### "The setup link screen has a Cancel button before the Health sheet"

A setup link (`docs/setup-links.md`) comes from someone who runs a server, and
the screen it opens is the choice of whether to connect to that server: it
names the address and lists the types, each with a switch. Cancel turns the
server down. It is not a pre-permission screen (5.1.1(iv)): it does not mention
or argue for Health access, and Continue always leads to iOS's sheet when a
type has not been asked about. The link unlocks nothing. The Free and Pro
limits are the same as for a server set up by hand.

A one-time link (`puls://once`) opens the same kind of screen for one copy of
the data on fixed dates, and the same holds for its Cancel button. It follows
the export limits: on Free, any types from the last 30 days. After the server
confirms the copy nothing more is sent.

### An invitation from a business or a study

`docs/business.md` describes it. For review, an approved business on
`app.pulshealth.com` needs a collection that asks for a name (not a participant
code), a few types with one marked optional, and a server that has the
collection's key in `PULS_COLLECTION_KEYS`: the review instance of
[`review-backend.md`](review-backend.md) will do. `docs/business.md`, "A made-up
business to try", makes both. Send the connection test from
its page first. The reviewer needs no account and no approval to join.

- **Who sees what.** Readings go from the iPhone to the business's server. The
  developer's server gets the name or code, the types, and when and how much was
  sent (`docs/privacy-policy.md`, "Invitations from a business or a study").
- **"Not Now" on the first screen** turns the business down. Like Cancel on a
  setup link, it is not a pre-permission screen (5.1.1(iv)); Continue always
  leads to iOS's sheet when a type has not been asked about.
- **Consent (5.1.3).** A study's own consent form comes before the last screen,
  and the person can share a copy of it. "Verified" means that the developer
  approved the business by hand and chose the name shown. The ethics approval
  number is the study's own statement and stands apart from it.
- **Free and Pro.** Nothing else in the app changes for someone who joins. The
  business's plan covers its own connection, and is not offered or mentioned as
  something to buy in the app.

### "Where do exported files go, and what is in them?"

Into the app's temporary directory (never backed up), then to the iOS share
sheet. The app deletes its copy when the share sheet reports completion, on
New Export, when another export starts, and at every launch. Files made by a
Shortcuts action go to the shortcut's next step; the app deletes its copy at the
next launch or action an hour or more later. The files hold
the selected health data plus a manifest with the user ID, the app's random
device ID, the time zone and row counts — no token, no database URL, and none of
the name/e-mail/date-of-birth fields from Settings → Profile. The share sheet's
Copy action is excluded. CSV offers dataset, per-type, combined and daily-summary
layouts, category labels, and collapsed optional source/device, metadata and
row-splitting controls. These do not change JSONL or where data is sent.
`docs/privacy-policy.md` § Exports is the public
statement of all this.

### "The permission sheet asked how much data to share"

That is iOS 27's second page. *Past 30 Days and Future Data* works too: the app
then reads, syncs and exports only from 30 days back, says so on the Connections tab,
an analysis and an export result, never treats the older history as deleted
or empty in the database, and reads the rest by itself if access is widened
later under Settings → Privacy & Security → Health → PulsHealth. *Don't Allow*
on that page is taken as the user's answer: no error, nothing read. The notes
ask for All Recorded Data only so the reviewer sees a whole history arrive.

### "Does the app read the clipboard?"

Only when the user taps Paste Pairing Code, which is the system paste button
(`PasteButton`): iOS shows no paste prompt, and nothing is read otherwise.

### "Prove the local-network exception is narrow"

`PulsHealthSync/Sources/PulsHealthSync/Transport/ServerURLValidation.swift` is
the whole rule, and
`PulsHealthSync/Tests/PulsHealthSyncTests/` covers it, including the case where
a scanned pairing code carries plain HTTP to a public host — it is rejected
rather than saved. `Info.plist` sets only `NSAllowsLocalNetworking`;
`NSAllowsArbitraryLoads` is absent.

### "What about the health data you can read — ECG, State of Mind, symptoms, cycle tracking?"

They are in the catalogue and are off unless the user turns them on, exactly
like every other type. Enabling one triggers the iOS permission sheet for it.
The app does not interpret any of them; it copies them.

### If review asks for a video

Record the six steps above on a device with a little Health data in it, using
the demo account. Show the sign-in sheet, the Test Connection success row and
the connection's counter moving, then Delete account opening the
account page (without deleting), and the Export tab through to the share
sheet. Do not use a real person's health history.

### After approval

Delete the demo account and everything synced to it: on `/admin`, disable it
(which revokes its tokens) and **Purge** its data (`web/README.md`, "Access
requests"). If the review instance was stood up, take it down
([`review-backend.md`](review-backend.md) § 6).

### Native App Store review requests (next submission)

Settings → Support PulsHealth → Write a Review permanently opens the App Store review
page. Automatic requests use Apple's native prompt after a complete shared
export, a return from a populated analysis, or the next foreground visit
after successful uploads on three distinct days (including background sync),
once the local usage thresholds are met and app work settles. Sync requests
do not require three foreground-use days or opening the Sync tab. Navigation, backgrounding,
modals and unfinished work suppress requests. Attempts are spaced at least
120 days apart and occur at most once per app version; Apple controls whether
a prompt is shown. There is no satisfaction pre-prompt, reward or filtering by
an expressed rating. The on-device timing counters contain no health values
and are not sent to the developer. This flow does not appear in TestFlight.

### Data Requests (next release)

Settings > Request data, on One time with They choose as the destination, builds a
self-contained link and QR code without a HealthKit read. Choose data types, past
dates and CSV, JSON or JSONL. No receiver is needed. Open the link, review the request,
switch off anything, then tap Create File. Requests that name a compatible HTTPS
server create and send the file in one explicit action, Continue. A file with
something missing requires Send What's There; an unconfirmed receipt allows Try
Again with the same submission ID. Ongoing requests are collected by PulsHealth,
need an approved account on both sides, and say before Continue when they end or
that they run until the person stops. No institutional verification or study
approval is implemented.
See docs/requests.md for the receiver contract. Use synthetic data for review.

## Pro purchases

### 2.6: redesigned paywall and new prices

Build 2.6 (39) replaces the Free/Pro comparison with a short paywall (#491):
the app icon, the headline "All your health history. Every data type.", three
benefits and plan cards in the order Yearly, Lifetime, Monthly. Yearly is
preselected and shows its saving and per-month price, computed from StoreKit
prices. A pinned Continue button buys the selected plan. One line under it
states the price and whether it renews, followed by Restore, Redeem Code,
Terms and Privacy. Pro, Lifetime and gift users still see Your plan.

A reviewer will probably not see the new paywall first. App Review installs use
the sandbox, where `AppTransaction` reports original version 1.0. That is below
build 23, so the install qualifies for the 30-day early-user gift (issue #290).
Settings then reads Complimentary Pro, and Your plan offers the same three
products under Choose billing. The PRO block in the notes describes both paths.

US base prices are $2.00/month, $12.00/year and $24.00 Lifetime (previously
$1.99, $9.99 and $20.00); see [subscriptions.md](subscriptions.md#us-prices).
If review asks about prices: they are set in App Store Connect, and the app
shows StoreKit's localized prices without hard-coding any.

The notes no longer mention medications: 2.5 retired medication collection
from the app (#482).

### 2.2: first Pro release

Build 2.2 (28) and its Monthly, Yearly and Lifetime products were submitted on
2026-10-19. See [2.2-copy.md](2.2-copy.md) for the submitted review notes and
the [release record](README.md#release-record) for current release evidence.

See [subscriptions.md](subscriptions.md) for product identifiers and release
gates. The PulsHealth Free/Pro row in Settings opens the plan page. Free exports include all types and
formats for the most recent 30 days; free automatic sync supports five distinct
types for that period. Pro unlocks unlimited types and all available history.
Monthly/yearly subscriptions and a one-time Lifetime purchase include all
current and future app features. PulsHealth server, hosting and other services
are separate. Lifetime has no renewal; buying it does not cancel an existing
subscription. Restore Purchases, subscription
management, renewal terms, privacy and standard EULA links are on the paywall.
Purchase is optional; Explore and the Free features remain available. Test
older dates and a sixth sync type to see contextual upgrade explanations.

Existing App Store users whose verified original download build is below 23
receive 30 complimentary days of Pro from their first foreground opening of
the update. This gift requires no subscription and has no automatic charge.
The plan page shows its expiry. New production downloads receive Free; sandbox
app transactions report original build 1.0 and therefore qualify for testing.
Verified paid purchases take priority over the gift; subscriptions retain their
own renewal terms.
