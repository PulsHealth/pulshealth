# App Store listing copy

Everything that goes into the App Store Connect record for the iOS app, ready
to paste. Character limits are Apple's; the counts in brackets are the current
text's, so an edit that overruns is obvious.

Locale: **English (U.S.)**. Since 2.8 the record has 30 more: English for the
U.K., Australia and Canada with the same text, and 27 translations of it. They
are kept in App Store Connect, not here; a change to the English text needs all
of them changed.

---

## Name

Limit 30.

```
PulsHealth
```

`[10/30]`

> The name is reserved to the maintainer; a fork must not publish under it. See
> [`TRADEMARK.md`](../../TRADEMARK.md).

## Subtitle

Limit 30. Chosen by the maintainer for 2.7 on 2026-12-22.

```
Sync & Export Your Health Data
```

`[30/30]`

## Promotional text

Limit 170. Approved for 2.7 on 2026-12-23.

```
Export Apple Health data to CSV or JSON in a few taps, or keep it synced to your own database. Then chart it, query it, or ask AI about it.
```

`[139/170]`

## Description

Limit 4000. Approved for 2.8 on 2026-12-29.

```
Export your Apple Health data to CSV or JSON in a few taps, or automatically sync it to your own database.

Your data stays under your control. No ads, no tracking, and no account required.

EASY EXPORT
Choose measurements and dates, then export CSV, JSON or JSONL. Open the file in Excel, Numbers, Google Sheets or Python, or attach it to an AI chat. No account or database needed. Share workouts as GPX or TCX, and save exports you repeat.

AUTOMATIC DATABASE SYNC
Connect a database and PulsHealth keeps your data flowing in the background as Apple Health records it. Raw readings, or hourly, daily, weekly and monthly summaries. Sync to your own server or any compatible receiver.

AUTOMATE WITH SHORTCUTS
Use PulsHealth in your own shortcuts and automations. Export the data you choose, get a workout, start a sync, or pause it, all from Apple's Shortcuts app.

WHAT SYNC MAKES POSSIBLE
• Ask ChatGPT, Claude and other AI assistants about your real data, through your database
• Self-host the open-source PulsHealth server with Docker: PostgreSQL, a web viewer and Grafana dashboards
• Query years of history with SQL, or build your own apps and charts on top

EXPLORE WHAT YOU HAVE
Browse more than 170 types of health data, from sleep, heart rate and HRV to workouts, nutrition and more. See how far back each goes, and read what every measurement means.

PRIVATE AND OPEN SOURCE
PulsHealth reads Apple Health and never changes it. Your data goes only where you send it, and every line of code is on GitHub.

FREE AND PRO
Free: full Explore, unlimited exports of the last 30 days, and automatic sync of up to five types from the last 30 days. Pro unlocks your full history and syncs any number of types. Subscribe monthly or yearly, or pay once for Lifetime. Subscriptions renew automatically unless canceled at least 24 hours before the period ends. Hosting is separate.

Learn more: https://pulshealth.com
Privacy: https://pulshealth.com/privacy/
Terms: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
```

`[2028/4000]`

> The hosted PulsHealth database is not offered here: it has a waitlist and is
> not letting anyone in yet.
>
> "More than 170" replaced "80" when #527 added 115 types. By `docs/protocol/catalog.json` the app offers 178 types
> on iOS 17, 190 on iOS 18, 191 from iOS 26.2, 194 on iOS 27.0 and 195 on iOS
> 27.3. Recount after a catalog change.

## Keywords

Limit 100. Approved for 2.7 on 2026-12-22; "pulse" replaced "exporter" on
2026-12-23, and "gpx" was added for 2.8 on 2026-12-29. The subtitle already
covers sync, export, health and data. Other apps’ names stay out of this field
(guideline 2.3.7).

```
apple,healthkit,csv,json,database,backup,mcp,ai,workout,fitness,sql,self-hosted,pulse,excel,api,gpx
```

`[99/100]`

## URLs

| Field | Value |
|---|---|
| Support URL | `https://pulshealth.com/support` |
| Marketing URL | `https://pulshealth.com` |
| Privacy Policy URL | `https://pulshealth.com/privacy` |

All three are pages of the marketing site (`site/`). The privacy page renders
[`docs/privacy-policy.md`](../privacy-policy.md), which stays the source of
truth for the text; its GitHub page is the fallback URL if the site is ever
down. The "Privacy policy:" line in the description has to match whichever URL
is on the record.

## Category

| Field | Value |
|---|---|
| Primary | Health & Fitness |
| Secondary | Utilities |

Health & Fitness is where a HealthKit app belongs and is what reviewers expect
from the entitlement. Utilities as secondary because the app is a data pipe
rather than a coach or a tracker — nobody browses Health & Fitness looking for
a sync tool, and Utilities catches the people who are.

## Age rating

The 2.0 questionnaire was completed in App Store Connect on 2026-10-08.
Apple calculates **13+** (regional exceptions apply), and **12+** on operating
systems earlier than version 26. No override was selected. The answers below
reflect the short descriptions, category definitions and numeric reference ranges
actually shown by the app, not the full website knowledge-base articles.
See [current definitions](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/).

| Question | Answer | Why |
|---|---|---|
| Cartoon or fantasy violence, realistic violence, prolonged graphic violence | None | No such content. |
| Sexual content or nudity | None | — |
| Profanity or crude humour | None | — |
| Alcohol, tobacco or drug use or references | Infrequent | A small number of type descriptions reference alcoholic drinks and intoxication. This is educational health reference content, not encouragement. |
| Mature or suggestive themes | None | — |
| Horror or fear themes | None | — |
| Simulated gambling, contests | None | — |
| Medical or treatment information | Infrequent | A few category definitions contain guidance: pregnancy-test confirmation by a healthcare provider and lower-back-pain descriptions mentioning medication or intervention. These are occasional reference descriptions among 178 types, not personalized diagnosis. |
| Health or wellness topics | Yes | Hearing-exposure category descriptions provide safe-listening thresholds, and the app presents health reference ranges. |
| Social media, social media disabled under 13, parental controls, age assurance | No | The app has none of these features. No broad social feed or public discovery. |
| Unrestricted web access | No | There is no browser and no web view of the app's own. Its one in-app web page is the PulsHealth database's sign-in sheet: Connections → + → PulsHealth server → Sign in & continue opens `app.pulshealth.com/connect/iphone` (or `/signup`) in iOS's `ASWebAuthenticationSession`, which has no address bar and serves the account flow on that site (sign in or create an account, then Connect this iPhone), and closes when that page hands back the pairing code or the person closes it. The app has a fixed handful of links that open in Safari, outside the app: Settings → Help & About (the GitHub repository, its issue tracker, the privacy policy and the documentation, all on pulshealth.com or github.com), the last first-run page’s "Learn more" (pulshealth.com/#ways), and the PulsHealth database's What the Developer Holds, Manage Account and Delete Account (app.pulshealth.com and pulshealth.com/privacy). It *opens* iOS Settings after camera access is declined, from Connections → Connection settings → Sync settings → Health Access, from the Explore tab's "Open Health Settings" and from an export's Health-access notice. It receives `puls://request?data=…` links that show a one-time request for review, and a `puls://pair?…` pairing link, through its registered `puls` scheme — which opens nothing: it raises a confirmation naming the address it points to and, if accepted, fills in the database fields; a link that also names data types shows the address and each type for review, and applies them on Continue. The sign-in sheet returns the same kind of link straight to the screen that opened it, which fills in the fields the same way; a new connection is reviewed before Apply starts syncing. |
| User-generated content, chat or messaging | No | No public feed, chat or messaging. Account signup sends details to the developer; request links contain creator-supplied text that recipients review. |
| Gambling and contests | No | — |
| Shared location | No | Answered by the maintainer on 2026-12-24, in the 2.8 draft. The app never shares a live location. It can send the GPS maps of past workouts to a server the person chose, when they agree to it. |
| Dating and relationships | No | Answered on 2026-12-24. No such feature. |
| In-app purchases | Yes for 2.2 | Optional monthly/yearly Pro subscriptions and one-time Lifetime Pro through StoreKit; see `subscriptions.md` for product setup and `2.2-copy.md` for the submitted copy. Native rating/review requests also use StoreKit. |
| Advertising | No | No ad SDK, no ad network. |

For China mainland, both App Compliance questions (security assessment, AI-generated
or synthetic content) were answered No on 2026-12-24 and show as Active.

## App Privacy — "Data Linked to You"

On 2026-10-08, the App Store Connect privacy label was updated and published
with these eleven data types. All are **used for App Functionality only,
linked to the user's identity, and not used for tracking**. The app's prepared
2.0 privacy manifest matches this declaration. The prior label declared six
types from 2026-10-02; the label is app-wide and can change before a new binary.

| Category | Data type | What it is in PulsHealth |
|---|---|---|
| Contact Info | Name | The optional name field the app uploads with the identity snapshot |
| Contact Info | Email Address | The optional email field, the same way |
| Health & Fitness | Health | Synced HealthKit samples, symptoms and cycle tracking included, plus date of birth and sex from the identity snapshot |
| Health & Fitness | Fitness | Workouts and activity rings |
| Location | Precise Location | GPS coordinates in workout routes, when enabled |
| Identifiers | User ID | The user UUID sent with every upload (`X-User-ID`) |
| Identifiers | Device ID | The per-install UUID the app generates for itself (`deviceID`) |
| User Content | Other User Content | Optional free-text note in the in-app hosted signup flow |
| Sensitive Info | Sensitive Info | Pregnancy and sexual-activity records, when the user turns those types on, and the optional biological-sex field in the synced health profile; disclosed in addition to Health |
| Usage Data | Product Interaction | Foreground and manual sync trigger recorded with an upload |
| Diagnostics | Other Diagnostic Data | Upload metadata, wake correlation and authenticated ingestion failure diagnostics |

Before that date the answer was **"No, we do not collect data from this
app"**, and for anyone using their own database it still describes what
happens. Apple defines "collect" as transmitting data off the device *in a
way that lets you or your third-party partners access it for longer than is
necessary to service the request*. The label is per app, not per user, so it
now declares what the developer collects from the people who use the
developer's own database:

1. **The app sends data to no developer server unless the person chooses
   the PulsHealth database or accepts an invitation from a business or a
   study.** An invitation sends the developer's server the name, email or code
   the person types, the types they share, and when and how much was sent, never
   a reading: those go to the business's own server. The types above cover it
   (Name, Email Address, User ID, Other Diagnostic Data). The developer runs one database and viewer of
   their own (`app.pulshealth.com`) for people they invite and, since
   2026-10-02, for people whose access request they approve. The app offers
   it under Connections → + as the **PulsHealth server**, next to your own.
   The developer addresses in the app are web pages it opens on a tap:
   `pulshealth.com` (documentation, the privacy policy) and
   `https://app.pulshealth.com` (`PulsHealth/Sources/PulsHealthDatabase.swift`),
   whose account and sign-up pages open in an `ASWebAuthenticationSession`
   when the person taps Sign In to PulsHealth or Create Account.
   The database's own address, a token and the user ID come back from that
   page as an ordinary pairing code, and no health data is uploaded until
   the person taps Apply (before that, only a connection test). (1.6 and earlier have no sign-in sheet and
   reach that database only through the pairing code the account page
   shows, like anyone's database.) The source is public, so this is
   checkable rather than a promise. **For the people who choose it, it is
   collection by the developer,** which is what the eleven types above
   declare. The privacy policy's "If you use the developer's viewer" section
   says what happens to that data. Connecting an AI assistant to that
   database (the viewer's OAuth consent, since 2026-10-04) changes none of
   this: it happens on the website, not in the app, which gains no request,
   permission or store for it; it adds no data type the app sends; and the
   assistant's provider receives what it reads at the person's own
   direction, revocably, not as the developer's partner — so it is neither
   new collection by the app nor tracking. If the developer's instance ever stops
   taking anyone outside the household, and the app no longer offers it,
   the answer can go back to "Data Not Collected".
2. **Other destinations are chosen by the user.** The database URL is typed in by the user or scanned from a QR
   code their own backend printed. It is their infrastructure, not a
   third-party partner of the developer's, and the developer has no access
   to it. The same goes for an on-device export (the Export tab): the app
   makes no network request for it at all. It writes files and hands them
   to the iOS share sheet, and the user picks where they go. A one-time request can open Apple's email sheet with the file for the address it names; the user sends it. One-time Data Requests additionally upload directly to a recipient the user
   reviews and approves. The recipient receives and controls that copy under
   their own policies; the developer is not automatically a recipient.
3. **There is no analytics, advertising, attribution, or crash-reporting SDK,
   and no third-party dependency at all.** The map on a workout's page is
   Apple's own MapKit, and nothing from it reaches the developer. See `PulsHealthSync/Package.swift`,
   which declares none. So no data type is declared for any purpose but App
   Functionality.
4. **Nothing is used for tracking.** `PrivacyInfo.xcprivacy` declares
   `NSPrivacyTracking = false` with an empty `NSPrivacyTrackingDomains`, and
   there is no advertising identifier and no `identifierForVendor` use. The
   `deviceID` that rides an upload is a UUID the app generates for itself.

The app's privacy manifest (`PulsHealth/PrivacyInfo.xcprivacy`) lists the
same eleven types in `NSPrivacyCollectedDataTypes`, linked, not tracking, for
App Functionality, from the first build after 1.6 (19). The `PulsHealthSync`
package's own manifest keeps that list empty: the library sends data only
where its host app points it, so what counts as collection is the app's to
declare. Both declare no tracking and no tracking domains, and one
required-reason API, `NSPrivacyAccessedAPICategoryUserDefaults` with reason
`CA92.1`, for the app's own flags.

Apple explicitly assigns generic free-text fields to Other User Content and
requires disclosure for collection in embedded account web flows. The signup
note supports the hosted account feature, so this submission declares it rather
than relying on the optional-disclosure exception. Retained GPS routes are
Precise Location. The optional biological-sex profile field is health data;
this submission additionally declares Sensitive Info conservatively. Apple's
examples do not specifically name biological sex, and this is not a claim that
sex and sexual orientation are the same category. The cycle tracking types
include pregnancy records, which belong under Sensitive Info as well. All eleven types are linked,
used only for App Functionality and not tracking. Hashed emails/IPs used for
account recovery and security remain within the declared contact/identifier
collection; they are not used to infer location or track advertising.
Foreground/manual sync triggers disclose app interaction even though their
purpose is diagnosing sync, so Product Interaction is declared alongside Other
Diagnostic Data for retained upload/rejection metadata. This is App Functionality,
not audience or advertising analytics. Server-generated parsing/insertion times
are operational diagnostics; the app does not transmit client launch/hang/energy
measurements. The reporting time-zone preference is used for calendar grouping,
not to infer location. The live App Store Connect label was published separately from the manifest
on 2026-10-08; the page confirmed all eleven types with no unfinished setup.
[Apple App Privacy details](https://developer.apple.com/app-store/app-privacy-details/).

## Other App Store Connect answers

| Field | Answer |
|---|---|
| Encryption (`ITSAppUsesNonExemptEncryption`) | `false`, already in `Info.plist`. The app uses only HTTPS through the OS, which is exempt. No compliance documentation is needed. |
| Content rights | The app contains no third-party content. |
| Sign in with Apple | Not required (guideline 4.8 applies to third-party or social login, and there is none). The PulsHealth database's account is the developer's own email-and-password account, created on its website (Create Account opens its sign-up page; the developer lets new accounts in by hand); the app opens its sign-in page and never sees the password. |
| Made for Kids | No. |
| Price | Free. |
| Availability | All territories. |
| App Review contact | The maintainer fills this in — App Store Connect asks for a name, phone number and e-mail address, which are personal details and are deliberately not stored in this repository. |
| Demo account | Yes: a self-service demo account on the PulsHealth database, which the maintainer creates and approves at submission time (a new sign-up waits on the waitlist until approved, so the reviewer cannot make one) and purges after review. Its email and password go in App Store Connect's sign-in fields and the notes' placeholders, never in this repository. See [`review-notes.md`](review-notes.md); the throwaway database of [`review-backend.md`](review-backend.md) is now optional, for the your-own-database path. (Explore and Export work without either, and the notes say so.) |

## Version information

| Field | Value |
|---|---|
| App Store | [id6757657354](https://apps.apple.com/us/app/pulshealth/id6757657354) |
| Bundle ID | `com.pulsHealth.PulsHealth` — the identifier on the store record, and what `PulsHealth/project.yml`'s `bundleIdPrefix` (`com.pulsHealth`) produces |
| Version / build | `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `PulsHealth/project.yml`. Current release: 2.7 (43), released 2026-12-24 with automatic release; 2.8 (53) was submitted on 2026-12-29; the next upload needs build 54 or higher. Recheck build uniqueness before another upload — see the [Release record](README.md#release-record) |
| Minimum iOS | 17.0 in `project.yml` |
| Devices | iPhone and iPad (`TARGETED_DEVICE_FAMILY = "1,2"`). The store record has been universal since 1.3, and App Store Connect refuses an update that drops a device family the previous version supported ([QA1623](https://developer.apple.com/library/ios/#qa/qa1623/_index.html)); the listing carries an iPad screenshot for the same reason |

"What's New in This Version" — 2.1:

```
Save your databases
Keep multiple database connections and switch between them. Each database keeps its own sync progress.

More ways to export
Export your health data as CSV, JSON, or JSONL. Choose separate datasets, one file per data type, a combined table, or daily summaries.

Make exports your own
Include source and device details, add sample metadata, and split large CSV tables into smaller files. Clearer category labels make your data easier to work with.
```

## Screenshots

Required: 6.9" iPhone (1320 × 2868 or 1290 × 2796). Apple scales those down for
the smaller sizes, so one set is enough.

**The store files are not kept in this repository** (the README carries four
of them at 600 px). The screens worth showing — Explore with data behind it,
a Type page's charts — are only meaningful with Health data behind them. An
empty simulator has none: every count is zero and every type says "No
data", and shipping that would misrepresent the app. Two honest ways to get
data behind them: a real device with real data, from a build signed with the
maintainer's team; or the simulator with the app's built-in demo fixtures
(`-PulsFixtureProfiles 1`, `ExploreFixtures.swift`: synthetic profiles for
Sleep, Heart Rate, Steps, Cycling Distance and Workouts — nobody's real health
data), which is how 1.6's set was made. The order below tells the story a
browser needs:

1. **Unlock your Health Data** — the first onboarding page: Explore, Export
   and Sync. This one *is* honest from the simulator if a device is
   unavailable.
2. **Explore with data** — the catalog by category, each row with its sample
   count over the past year and when its last sample arrived. Real data, or
   the demo fixtures.
3. **A Type page** — the one-line description, the analysis charts (the
   histogram with its typical range, samples over time) and the aggregate
   preview for one type (Heart Rate or Body Weight). Real data, or the demo
   fixtures (Heart Rate).
4. **Export builder** — types, a series, a custom range, CSV or JSONL. Fine
   from the simulator if the selection is realistic.
5. **Sync status** — the status card after a backfill: real totals and
   per-type rows. Device only.
6. **Background Activity** — the wake log after a few days of real background
   delivery. Device only, and it needs the days.

For 2.7, the six cards and their order are in
[`2.7-copy.md`](2.7-copy.md#screenshots).

For 2.1, use the approved Style A advertising compositions in
[`concepts/README.md`](concepts/README.md), with synthetic app captures.
Never use another person's health data.

**The current store set** (1.6, all dark mode, demo fixtures): 6.9" slot
(1320 × 2868, iPhone 17 Pro Max simulator on iOS 26.5, status bar at 9:41) —
1 Unlock your Health Data (first-run page 1), 2 Explore, 3 Heart Rate's Type
page, 4 the same page scrolled to the value histogram and samples over time,
5 the Export builder, 6 Sync to your own database (first-run page 4; the
page now reads "Always in sync", so retake shot 6 for the next
submission). iPad 13"
slot (2064 × 2752): Unlock your Health Data and Explore. Shots 5 and 6 of the
order above (Sync status after a backfill, Background Activity) need a real
device and days of wakes; they can join the set in a later version.

### Native review requests (next submission)

StoreKit requests a rating or review after completed exports or analyses, or
on the next foreground visit after successful syncing on three distinct days,
including background sync. Each request waits for a pause, with a shared
120-day cooldown and one attempt per app version. Settings →
About → Write a Review opens Apple's review page. Usage-day counters and
attempt metadata stay in UserDefaults; no health values, identifiers or
review responses are collected for this feature. It introduces no analytics
SDK or additional App Privacy data collection. The existing UserDefaults
required-reason declaration covers the app's own review timing preferences.

## Pro purchase copy for 2.2

Build 2.2 (28) and its purchase products were submitted on 2026-10-19.
The submitted text is in [2.2-copy.md](2.2-copy.md); see the
[release record](README.md#release-record) for submission and release status.

PulsHealth Free includes full Explore, unlimited file exports of all types in
CSV, JSON and JSONL from the most recent 30 days, and automatic sync of up to
five health data types from the most recent 30 days. Each health type counts
once across raw readings and aggregates. PulsHealth Pro unlocks unlimited types
and all available history, subject to Apple Health permissions. Available as
auto-renewing monthly or yearly subscriptions, or a one-time Lifetime purchase.
Every option includes all current and future app features; PulsHealth server,
hosting and other services are separate. Lifetime has no renewal. Buying
Lifetime does not cancel an existing subscription; manage its renewal separately.

Privacy: https://pulshealth.com/privacy/
Terms: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/

Apple handles payment and the app checks verified StoreKit entitlements locally.
There is no developer purchase database or third-party purchase SDK. Reassess
App Privacy answers for the release's actual behavior; do not claim purchases
are linked to a hosted health account, since no such linkage is implemented.
