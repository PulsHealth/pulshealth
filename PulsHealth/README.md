# PulsHealth (iOS app)

SwiftUI front end for the `PulsHealthSync` library — all sync logic lives in the
package; this app is configuration, visibility, and lifecycle wiring. See
[`PulsHealthSync/README.md`](../PulsHealthSync/README.md) for the engine and
`CLAUDE.md` for the invariants.

Sync, export, and control Apple Health data: explore on the phone, export CSV,
JSON or JSONL without an account, and sync to a self-managed database or a
compatible receiver. Sync setup lists Your Own Server first and PulsHealth Managed Server second.
Selecting managed hosting immediately shows its checkmark and opens the browser
connection page. Sign in there and tap Connect this iPhone to return a pairing
code directly to the app. An existing browser session is reused. This flow does
not depend on the newer native account/profile endpoints being deployed.
The app tests the connection. Continue adds the server and opens its page, with
the staged types, existing edit pickers and a backfill
start date. Nothing is uploaded until Apply on the review page, which can also discard the setup. Apply
shows brief guidance about longer backfills, keeping the app open and the phone
unlocked and plugged in; Apply & Start Sync then saves and starts syncing.
A server already connected keeps its progress and offers Save changes. Any number
of servers sync at the same time, each with its own types and progress.
Closing the browser without pairing explains that this iPhone is not yet connected. Create Account explains that hosting is currently full and opens the
signup waitlist; users are notified by email after approval.

Published as
[PulsHealth](https://apps.apple.com/us/app/pulshealth/id6757657354) on the App
Store (free). The listing material and the record of what shipped are in
[`docs/appstore/`](../docs/appstore/README.md).

## PulsHealth Share

`Share/` is a second app in this project, for people whom a coach, a team or a
study invited: free, no account, joined with a code, a QR code or a
`pulsshare://join` link. It shows whether data arrives, messages, surveys and
requests for more data, and lets the person pause, change what they share or
leave. The website's side is in [`docs/business.md`](../docs/business.md), the
App Store record in [`docs/appstore/share.md`](../docs/appstore/share.md).

<p>
  <img src="../docs/images/share/01-invitation.jpg" width="200" alt="The invitation: who asks, what they get, and what Continue agrees to">
  <img src="../docs/images/share/02-home.jpg" width="200" alt="Inbox: a question after a workout, a survey to answer, and things to log anytime">
  <img src="../docs/images/share/03-survey.jpg" width="200" alt="A survey question with answers from 1 to 10">
</p>

It compiles the membership, reminder, scanner and design files of `Sources/`
rather than copies. Where the two differ, each app has its own `AppModel`,
`MemberPlan`, `MemberPlanLink` and `IncomingCode`.

```bash
python3 scripts/test-ios.py --ios 27.0 --suite share
```

To look at it without a server, run the scheme `PulsHealthShare` with
`-PulsPreviewBusiness YES` and enter the code `PREVIEWGYM` or `PREVIEWSTUDY`
(debug builds only).

## Adaptive layouts

Explore uses one selection-driven `NavigationSplitView`: the type catalog and
selected analysis appear together when space allows, and collapse into normal
push navigation in a compact window. The selected type survives resizing;
choosing another type resets its nested detail navigation. Layout decisions
use available space rather than device model. Onboarding clips adjacent pages
to the safe viewport so they cannot appear under Duo’s vertical status area.
At accessibility text sizes, stats stack into one column and category labels
use the full sidebar width; supporting captions wrap instead of truncating.
Build release candidates with
Xcode 27.1 or later and verify folded/unfolded Duo layouts, including vertical
system bars. See [Duo acceptance and store assets](../docs/appstore/iphone-duo.md).

Explore gives each category its own card. Space between cards makes each
group’s boundary clear; parent and child rows use the same background, alignment
and icon size. Search results show each type’s category. Workouts has its own
card between Sleep and Vitals.

The type page’s **Export** menu selects data for a one-time export. **Add to Export**
selects the type in the current multi-type draft without creating files.
Export starts with no types or aggregates selected each launch; Sync never
preselects its export data. Its
confirmation can be dismissed or used to open Export; the tab badge counts
selected types. Export’s Clear removes draft choices, Cancel Export
stops a running export, and an earlier completed file remains available until
it is shared, deleted or replaced by a new export.

Explore never changes a connection’s data selection. Configure ongoing sync
inside **Connections → your database**; data requests use the scope you review
when joining. The export selection sheet offers raw readings, aggregates, or
both. Cancel leaves the draft unchanged; adding data does not start an export.

## Free and Pro access

The subscription implementation is prepared in source; product creation and
release acceptance are tracked in [the subscription setup guide](../docs/appstore/subscriptions.md).
The shipped release record remains authoritative for public availability.

Free includes full Explore, unlimited manual CSV/JSON/JSONL exports of all types
from the most recent 30 days, and automatic sync of up to five distinct types
from the most recent 30 days. Enabled aggregates and raw readings of the same
type count once. Pro includes unlimited types and all available history, at
US base prices of $2/month, $12/year or $24 once for Lifetime. Hosting is not
included. Apple Health permissions always apply.

`SubscriptionStore` uses verified StoreKit current entitlements, observes
transaction updates, and restores through `AppStore.sync()`. The app's engine
receives a live `SyncAccessPolicy` provider so observer and scheduled launches
check entitlements too. The standalone package remains unrestricted by default.
App limits combine with HealthKit readable-history limits internally; Explore
only receives HealthKit's own dates. Widened access reopens raw backfills and
aggregate/ring/enrichment passes, preserving existing server data.

An over-limit saved selection pauses in full; the app never picks five types
on someone's behalf. The Export tab and Data Requests check history before
Health permission prompts, file generation or delivery. The paywall uses
localized App Store prices, separates billing selection from purchase, and
explains renewal. It includes native offer-code redemption, restore, subscription
management, privacy and Apple's standard EULA. Verified renewal metadata supplies
active-plan dates; unavailable details are never guessed. A free code is described
as complimentary without automatic charges only when verified renewal is off.
Contextual upgrade prompts keep the person's draft for explicit review afterward. No purchase analytics or
third-party SDK is added.

## User settings and account identity

Settings shows the signed-in account’s saved name and email; its Profile page offers optional PulsHealth account sign-in without enabling
Health sync or changing the chosen database. Signed out, identity and
characteristics stay optional local settings and Advanced permits editing the
UUID. Signed in, the page loads the account's identity and optional profile,
saves edits to that account, and displays its fixed UUID. Changing the sign-in
email requires the current password. Signing out returns to the local settings.
The account session is a separate device-only Keychain credential. Deploy the
viewer and migrations 029/100 before shipping this screen.

## Project generation

`PulsHealth.xcodeproj` is **generated** from `project.yml` by
[XcodeGen](https://github.com/yonaskolb/XcodeGen) and is **not tracked** in git
(XcodeGen copies the signing team from `Config/Local.xcconfig` into the pbxproj,
so tracking it would leak every developer's team ID). Install XcodeGen once
(`brew install xcodegen`), then generate before the first build and again after
adding/removing/renaming files:

```bash
xcodegen && xcodebuild build -scheme PulsHealth \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

Key settings (`project.yml`, `Info.plist`, `PulsHealth.entitlements`):

- Bundle ID `com.pulsHealth.PulsHealth`, iOS 17.0 target, Swift 6. It is the
  App Store record's identifier, which cannot change, so `bundleIdPrefix` is
  fixed and only an archive carrying it can update the app.
- Entitlements: `healthkit` + `healthkit.background-delivery` (device builds need a
  paid developer team).
- Signing is per-developer and untracked. `DEVELOPMENT_TEAM` lives in
  `Config/Local.xcconfig` (gitignored), which both targets pull in via
  `configFiles`; `xcodegen` (2.43+) seeds it from the tracked
  `Config/Local.xcconfig.example` on first run, or copy it yourself. Put your
  team ID there for device builds — simulator builds need none, so the empty
  template works as-is. Forks distributing their own build must also change
  `bundleIdPrefix` in `project.yml` and must not ship under the PulsHealth name
  (see `TRADEMARK.md` at the repo root).
- `UIBackgroundModes: fetch, processing`, in both apps; the permitted BG task
  IDs are `$(PRODUCT_BUNDLE_IDENTIFIER).healthsync.catchup`,
  `$(PRODUCT_BUNDLE_IDENTIFIER).healthsync.refresh` and the
  `$(PRODUCT_BUNDLE_IDENTIFIER).backfill.*` wildcard, which covers the iOS 26
  continued-processing task `….backfill.run`. `BackgroundSyncScheduler`
  derives the same strings from `Bundle.main.bundleIdentifier`, so a fork with
  its own bundle ID changes nothing here.
- App Transport Security: `NSAllowsLocalNetworking` only — plain `http://` is
  reachable for local-network hosts (unqualified names, `*.local`, private IP
  ranges), everything else stays HTTPS-only — with the matching
  `NSLocalNetworkUsageDescription`. Settings enforces the same rule before a
  URL can be saved or tested.
- `PrivacyInfo.xcprivacy` (bundle root, listed as a resource in `project.yml`):
  no tracking; the eleven data types the next submission declares for people who
  use the developer's own database (`docs/appstore/listing.md` § App Privacy),
  linked, for App Functionality; and the one required-reason API the app uses
  — `UserDefaults` (CA92.1, the app's own flags). The `PulsHealthSync` package
  ships its own manifest for the same API (background-task schedule status),
  with no collected data: the library sends only where its host app points.
- Usage strings declare read-only HealthKit access (the app never writes health
  data) and camera access for one purpose only — reading the pairing QR code
  (`NSCameraUsageDescription`).
- One URL scheme, `puls` (`CFBundleURLTypes`), for `puls://pair?…` pairing
  links — which is also what the iOS Camera app opens when it reads the
  server's QR code. An incoming link is never acted on directly; see "Pairing"
  under Behavior notes. The same scheme is the callback of the PulsHealth
  database's sign-in sheet (`ASWebAuthenticationSession`, a system framework,
  no entitlement); see "The PulsHealth database" under Behavior notes.

## Source map

Explore categories start collapsed and use full category rows matching the Export
data-type selector. Tap a category to expand it; View Options can expand or
collapse all categories. Category choices are remembered, and search covers all types.

Four tabs, each its own `NavigationStack`: **Explore** (the catalog, with the
Health-access cards), **Export** (files, no server needed), **Sync** (the
database — the PulsHealth database or your own — status, Raw Samples and
Aggregates, activity) and **Settings**.

```
Sources/
├── PulsHealthApp.swift   @main. Registers BG tasks before launch finishes; scenePhase
│                         hooks: foreground → syncNow, background → schedule + persist.
│                         onOpenURL → AppModel.handleIncomingURL (puls:// links).
├── ServerModel.swift     One server the person syncs to: its HealthSyncEngine,
│                         statuses, events, server stats and the edits waiting for
│                         Apply; sync, pause, resume, reset. Every server runs
│                         beside the others and knows nothing of them.
├── AppModel.swift        @MainActor @Observable coordinator. Keeps the servers
│                         (`servers`, and `server`, the one on screen, whose
│                         members it forwards), the BackgroundSyncScheduler, the
│                         plan limit across all of them, and
│                         HealthKit authorization. `connect` adds or changes a
│                         server; `removeConnection` forgets one.
│                         Turns an incoming puls:// link into a prompt and, once
│                         accepted, a one-shot hand-off (confirmedPairing) to the
│                         Database screen. Decides whether the first run's
│                         Health page still has a sheet to show
│                         (onboardingHealthAccessPending). Clears the export
│                         staging directory at launch, and runs the export's
│                         Health-access step (applied selection, never the draft).
├── RootView.swift        TabView (Explore / Export / Sync / Settings). Owns the
│                         Connections tab's path so an accepted pairing link lands on
│                         Connections → Database; hosts the pairing and
│                         new-server prompts and presents OnboardingView on a
│                         first run.
├── Design/               The design system: TypeIcon (Health-style tile),
│                         CardSection, StatTile + StatusDot, TileRow (a
│                         Settings row), DetailsButton (the ⓘ that holds what
│                         would be small print), ProgressBanner, EmptyState,
│                         and the Formatting helpers (byteString,
│                         compactString, shortDuration, relativeString, a
│                         type's plainUnit: "bpm", not "count/min").
├── ExploreView.swift     Home: the Health-access / reads-look-blocked cards
│                         (the latter with "Open Health Settings"), then
│                         every catalog type by category with search —
│                         types with data first, each row a name and how
│                         recent its latest reading is. Categories collapse from their header;
│                         the toolbar menu expands/collapses all, hides
│                         types without data and sorts (Data First / Name /
│                         Most Recent), kept in UserDefaults; pull to
│                         refresh re-reads every type's facts. Every row
│                         opens its Type page
│                         (ExploreRoute.type), synced or not. Workouts, a
│                         category of one type, opens it from the category's row.
├── Explore/
│   ├── ExploreModel.swift  @MainActor @Observable, owned by AppModel: the
│   │                       per-type quick facts and TypeProfiles, read through
│   │                       the library's HealthExplorer (no engine, no sync
│   │                       state), the analyses in flight (one per type, over
│   │                       the past year, started the first time its page is
│   │                       opened; kept until Refresh), and
│   │                       deleteAll — what Settings → Advanced → Delete
│   │                       Analysis calls. Profiles persist in TypeProfileStore.
│   ├── TypePageView.swift  The Type page. Before an analysis: what the type
│   │                       is, its values over time when there is a reading
│   │                       from the past year, its latest and first reading, and
│   │                       Analyze. Once analyzed: the values over
│   │                       time (quantity types; its menu picks value,
│   │                       interval and device, and has Add to Export), four
│   │                       facts with Update, the range, readings per day,
│   │                       and How it's recorded (cadence, sources, devices).
│   │                       Values are in the units of the phone's region (miles
│   │                       or kilometers), on this page only: `DisplayUnit`.
│   │                       An analysis that found nothing says so in one card.
│   │                       Limits and errors show only when there are any.
│   │                       Connection settings stay in Connections.
│   ├── ExploreCharts.swift The page's Swift Charts: the values, the
│   │                       histogram (over the middle of the data), daily
│   │                       counts, share bars. A touched value is read out
│   │                       in the card's title.
│   ├── ActivityRingsView.swift  The Activity Rings page's own cards: a
│   │                       day's rings with the week around it, then Move,
│   │                       Exercise or Stand against its goal over 30 days or
│   │                       a year. Read live, never stored
│   │                       (`HealthExplorer.activityRings`).
│   ├── LiveReadings.swift  Shared by the five pages below, which draw the
│   │                       readings themselves: a year of one type read live
│   │                       each time the page opens, never stored.
│   ├── SleepNightsView.swift  Sleep Stages: each night stacked by stage, by
│   │                       the server's rule for a night (`SleepNight`).
│   ├── WorkoutsView.swift  Workouts: time per week, and the newest ones.
│   ├── AllWorkoutsView.swift  Every workout by month, with a filter by activity.
│   ├── WorkoutPageView.swift  One workout: its route on Apple's map, numbers,
│   │                       heart rate, splits, laps, and Share Workout
│   │                       (GPX/TCX, or a ZIP of it all).
│   ├── WorkoutMap.swift    The map, its full-screen page and the town's name.
│   ├── WorkoutCards.swift  Heart rate with zones, recovery, curves, splits.
│   ├── MoodView.swift      State of Mind: how pleasant, and which feelings.
│   ├── ECGView.swift       ECG: the newest recordings with Apple's own
│   │                       result; PulsHealth adds no reading of its own.
│   ├── BloodPressureView.swift  Blood pressure: both numbers in one chart, on
│   │                       the Systolic and the Diastolic page.
│   ├── TypeDescriptions.swift  The sentence under each type's title, one
│   │                       per catalog type (`TypeDescriptionTests`).
│   └── TypeKnowledge.swift The slice of a knowledge-base article the page
│                           uses (category value names and descriptions),
│                           decoded from the
│                           bundled knowledge.json (rendered from
│                           knowledge-base/ by scripts/gen-knowledge-json.py).
├── ExportView.swift      The Export tab as a builder: Raw Samples (data types,
│                         a picker of its own), Aggregates (Sync's
│                         Aggregates picker over the draft), Workouts (one page:
│                         include them, routes, heart rate and laps), a range (7
│                         days / 30 days / a year / all time, or a number of
│                         days or a start and end date), CSV, JSON or JSONL, zipped or not, then
│                         running → result (totals, per-dataset rows, an
│                         "incomplete" section, what CSV left out) → a
│                         UIActivityViewController share sheet, whose
│                         completion is what deletes the staged copy.
├── Design/DataPicker.swift  Choosing types, the same everywhere: categories
│                         open in place, a tap chooses, search and quick
│                         choices on top. RawSamplesPicker and
│                         AggregatesPicker are it over a server's staged
│                         config or the export's draft (AggregateScope); a
│                         chosen type in Aggregates has a menu of what
│                         HealthKit allows for it (several may be ticked;
│                         More Options… opens its page). Request data uses
│                         both too (scope .request).
├── ExportModel.swift     @MainActor @Observable, owned by AppModel: the draft
│                         (types, aggregates, workout switches, range, format,
│                         zip — with an initially empty selection), the run
│                         in flight (progress, cancel, idle-timer and background-task assertion),
│                         the finished export, and the lifetime of its staged
│                         files. A run outlives the screen that started it.
├── Export/               File options; saved exports (SavedExport, in
│                         UserDefaults: a name and a draft, never a reading),
│                         their drawer, and the app icon's menu.
├── ConnectionsView.swift The Connections tab: a card per server, joined
│                         request and business, + to add one, and Connection history. A
│                         server's card selects it and opens SyncView.
├── SyncView.swift        One server's page: the status card (paused, sending
│                         history with an ETA, failing types, or when it last
│                         synced; a server out of reach or refusing the token
│                         is said once, here, and the types it stops read
│                         "waiting"; the host unless it is the title; samples
│                         sent and uploaded; Sync Now, Resume or the plan's
│                         two ways forward), the iOS 27 "Limited Health
│                         history" card while any applied type is readable only
│                         from a recent date, then two sections, each with
│                         Edit in its header for its picker: Raw Samples (the
│                         applied raw types, TypeRow → TypeDetailView) and
│                         Aggregates (the applied aggregated types, what each
│                         has and how far it got → AggregateTypeView; when
│                         empty, Match Raw Samples), each showing five rows
│                         until Show All; pull-to-refresh and the error alert;
│                         then rows to Connection settings and Activity, and
│                         Pause and Remove Connection at the end. The
│                         PendingChangesBar sits on this tab.
├── ServerSettingsView.swift  Connections → Database: Your Own Server first, then
│                         PulsHealth Managed Server (none checked until
│                         authenticated). Managed: restores the Settings account or
│                         opens sign-in; Use PulsHealth Server pairs with its native credential.
│                         Create Account explains full capacity and the waitlist.
│                         Pairing returns a code — its database named
│                         — tested above Continue (Save changes for a server
│                         already connected); once applied, Manage
│                         Account (in Safari). Account deletion stays
│                         under Settings → Profile. Your own: the Database
│                         URL and Token fields (validated: https, or http for
│                         local-network hosts only; held in a
│                         ServerFieldsDraft until then, with Scan /
│                         Paste Pairing Code filling all three values) with
│                         Test Connection — runs against the entered, unsaved
│                         values and reports ok / no capabilities / token
│                         rejected / unsupported protocol / unreachable /
│                         server error. Collects an accepted puls:// link's
│                         payload (which selects Your Own Database).
├── DatabaseSetup.swift   The Database screen's decisions, out of the view:
│                         it starts from the *applied* configuration (not the
│                         staged draft), which fields it commits, and which
│                         server they lead to (`identity(in:)`): one of the
│                         connections there are, or a new one.
├── PulsHealthDatabase.swift  The PulsHealth database's one fixed address
│                         (https://app.pulshealth.com) and the pages derived
│                         from it (account, its #delete-account section,
│                         sign-up), the privacy-policy
│                         link, the sign-in callback scheme, and what a
│                         sign-in sheet's callback or error means.
├── ActivityView.swift    Connections → Activity: segmented Log / Background over
│                         LogView and BackgroundActivityView, with a shared
│                         diagnostics Export button on both segments.
├── LogView.swift         Live filterable event stream (level + type filters).
├── BackgroundActivityView.swift  Field-study screen: per-wake telemetry from the
│                         library's WakeLog — wakes/24h & /7d, median background
│                         gap, expired/interrupted count, per-trigger rollups, a
│                         recent-wakes list. ActivityView exports wakes
│                         (CSV+JSON) + the event log (JSON) for offline analysis.
├── RawSamplesPickerView.swift  TypePresets (the Common Set) and the
│                         PendingChangesBar ("2 raw types · 1 aggregated
│                         type").
├── Aggregates/           Built once, over an AggregateScope: Sync's staged
│   │                     config or the export's draft (AppModel.editAggregates).
│   │                     The daily default, labels, suggestions and Match Raw
│   │                     Samples are the library's (AggregateChoices.swift).
│   ├── AggregateScope.swift  The scope, the edit helper, and Sync's status
│   │                       line per aggregate (Waiting for Apply, Up to date,
│   │                       Catching up, an error that lasted).
│   ├── AggregateTypeView.swift  A type's aggregates: one row each, its menu
│   │                       Value / Every / Devices (checkmarks; only legal
│   │                       functions; choices that would duplicate another
│   │                       are disabled; an older odd interval stays listed),
│   │                       Options… (Sync: start date, wait for late Apple
│   │                       Watch data, status, Recompute) and Remove. Add
│   │                       Aggregate suggests common ones and ends with
│   │                       Custom…. In Sync, changing one that has sent values
│   │                       asks first (the old one stays in the database), and
│   │                       a type without its daily default says it is left
│   │                       out of daily metrics. A changed aggregate keeps its
│   │                       id, so Apply resets its watermark.
│   └── CustomAggregateSheet.swift  Custom…: Value and Every (segmented),
│                           Devices, a live preview (AggregatePreviewPane over
│                           HealthExplorer.aggregatePreview, shared with the
│                           Type page) and how many values it makes. Nothing
│                           is added until Add.
├── TypeDetailView.swift  Connections → type: under the type's name,
│                         TypeSyncDetailsSections — four numbers, the last
│                         error, Sync Now and Send Everything Again (the anchor
│                         reset), then Technical details: counters, server-side
│                         counts (GET /v1/stats) and the reconcile action, both
│                         shown only when the server's capabilities advertise
│                         `stats` / `digest` + `uuids`.
│                         A type cooling down after a refused upload
│                         (`TypeSyncStatus.cooldownUntil`) reads "Paused until
│                         <time>" here, in its TypeRow and on the status card,
│                         next to its error, and Sync Now is the way out.
├── SettingsView.swift    Profile and plan; Connection history, Performance and
│                         optional Developer tools; help, problem reports,
│                         review and the introduction; privacy and source
│                         links, with the version (no build number) under them.
│                         Performance is one tap away; technical controls stay
│                         on that page. Data requests live in Connections and
│                         staged export deletion stays on Export. Account deletion
│                         is under Profile, including when not signed in.
│                         Connection settings owns Sync settings for the active
│                         destination (history, backfill, reset and Health access).
│                         Tap Version seven times to enable developer tools.
│                         Also UserView and ServerChangePrompt.
├── OnboardingView.swift  First run: four pages swiped in a paging ScrollView,
│                         no database asked for. "Unlock your Health Data"
│                         (Explore, Export, Sync); one-time exports; "Always
│                         in sync" (database setup is later in the Connections tab);
│                         then "Which Health data would you like to use?"
│                         (iOS's sheet for TypePresets.common). The final
│                         Health page cannot be skipped: its neutral Continue
│                         button or a swipe past the end presents the sheet,
│                         then applies the selection and finishes only after
│                         an answer (root CLAUDE.md). A puls:// link during the
│                         flow waits until it ends, then Connections → Database
│                         opens with the fields filled. Settings →
│                         "Show the introduction" replays it
│                         (with a Close button) for testing.
├── SyncIntro.swift       The Connections tab with no database applied: "Always in
│                         Sync" (automatic, whole history, use it your way,
│                         you stay in control), then two cards — PulsHealth
│                         Database (Sign In or Create Account) and Your Own
│                         Database (Connect Your Database; How to Set One Up →
│                         pulshealth.com/docs/server/#setup in Safari). Each
│                         opens the Database screen with that option chosen;
│                         nothing is applied from here.
├── IncomingCode.swift    What a scanned or pasted code is for: a data request, a
│                         pairing code, a setup link, a one-time link or a
│                         business's invitation. Every scanner and
│                         paste field reads through it, so any of them takes
│                         any kind; AppModel.open sends a code that is not
│                         for the current screen to its own.
├── CodeScannerView.swift  The one AVFoundation QR sheet, presented with
│                         codeScanner(isPresented:onCode:) by Connections →
│                         Database (its Scan Pairing Code, or a route with
│                         scan: true) and Share with someone → Scan a code.
│                         Handles not-yet-asked, denied, and no-camera, each
│                         with a "Paste It Instead" way out; no frame is ever
│                         stored.
├── PairingLinkPrompt.swift  The "Pair with <host>?" alert an incoming puls://
│                         link has to get through (attached to RootView and to
│                         OnboardingView, which covers it), and the "Paste
│                         Pairing Code" row built on the system PasteButton.
├── LinkReviewParts.swift  What the reviews of a setup link, a one-time link and
│                         a data request share: who asks, the rows, Continue.
├── Sharing/RequestDataView.swift, RequestDraft.swift, RequestLinkView.swift
│                         Settings → Request data: asking someone for their
│                         data, and the link to send them.
├── Requests/FileRequestReview.swift, RequestReviewParts.swift
│                         A request for a file: its review, the file being made,
│                         and what became of it.
├── Sharing/CollectionReviewView.swift  An invitation to share through
│                         PulsHealth: its review and what it agrees to.
├── Requests/OneTimeModel.swift, OneTimeViews.swift
│                         A one-time link: its review, the copy on its way, what
│                         the server confirmed, and the list of copies sent.
├── Reminders/            Notifications for a connection that stopped getting
│                         data. ReminderPlan decides, ReminderModel sets them
│                         with iOS, ReminderViews has Settings → Reminders and
│                         the two questions about notifications
├── Memberships/          Sharing with a business or a study: MembershipModel
│                         (the invitation being looked at and every connection),
│                         MemberInvitationView (the sheet up to joining),
│                         MemberConnectionView (what is shared, Pause, Leave,
│                         Fix Health access), and PreviewBusiness, a made-up gym
│                         and study for simulator tests, DEBUG only.
├── SetupLinkReviewView.swift  The review of a setup link, a pairing link that
│                         also names the data to send: the server, a switch per
│                         type, what continuing replaces, a small link to the
│                         privacy details, and Continue under what it agrees
│                         to. Attached to the same two views, as a sheet.
├── TypeStyle.swift       Category colours and per-type SF Symbols.
└── BenchmarkView.swift   Throughput test: reads real HealthKit data through a
                          discarding transport with temporary state — touches no
                          real sync state.

HostedTests/              XCTest bundle hosted in the app (HealthKit entitlement
                          required to execute statistics queries): probes all 714
                          aggregate type×function combos behind an ObjC exception
                          catcher and fails on any mismatch with the library's
                          allowedAggregateFunctions — run on every new iOS runtime.
                          Also PulsHealthDatabaseTests (the hosted address and
                          its pages, the callback scheme against the shipped
                          Info.plist, the sign-in sheet's outcomes) and
                          DatabaseSetupTests (the Database screen's start, what
                          it commits and to which server), and AppModelTests
                          (whether the first-run flow shows, its Health page,
                          Start Exploring, Apply gating, pairing links) over
                          AppModel's init(engine:scheduler:defaults:healthAccess:)
                          seam — a temporary engine, a defaults suite and a
                          stand-in for permission sheets, observers, readable
                          history and Apply's backfill work. Tests with several
                          servers exercise adding, pausing and removing one beside
                          another, the update from one active server, repeated
                          actions, connection probes and real-screen layout with synthetic
                          state; scoped Keychain checks explicitly skip hosts
                          without the required access.
```

## Behavior notes

- A fresh install opens straight into the first-run flow; an install that
  already has a database, enabled types, or a previous Apply never sees it (the
  decision is `AppModel.showsOnboarding` — see the invariant in the root
  `CLAUDE.md`). What the app promises the user on that first screen is stated
  formally in [`docs/privacy-policy.md`](../docs/privacy-policy.md), and the
  App Store material that repeats it is in
  [`docs/appstore/`](../docs/appstore/README.md).
- **Pairing.** A database's pairing code (`puls://pair?url=&token=&user=`)
  reaches the app four ways: **Scan Pairing Code** (in-app camera), **Paste
  Pairing Code** (the system `PasteButton`, so iOS shows no paste banner and the
  clipboard is only read on that tap), the whole string put into the Database
  URL field, or a `puls://` link — tapped, or offered by the iOS Camera app when it
  reads the QR code. Each screen has one function that takes a `PairingPayload`
  (`applyPairing`), whatever the source: it fills the URL, token and user ID
  into the screen's `ServerFieldsDraft` and runs Test Connection. It applies
  nothing — the Database screen still ends with Continue, or Save changes.
  **A link is untrusted input**, because any web page or app can fire one, so
  `AppModel.handleIncomingURL` only ever raises a prompt: "Pair with
  \<host\>?", which says when the server is one more or one already connected
  and when the URL is unencrypted `http://`; Cancel is the emphasized
  button. A link that does not parse gets "This Link Can’t Be Used" and
  changes nothing. The handler waits for `start()`, so on a cold launch the
  answer comes from the stored connections and the prompt from
  the right host view (the first-run flow or the tabs). The first pending link
  wins, so the prompt on screen always describes the payload accepting it
  delivers. Only the host is logged, never the link or token. Accepting during
  the first run parks the payload in `confirmedPairing` and the flow's last
  page says a link is waiting; when the flow ends, and at any other time, the
  app switches to the Connections tab and pushes Connections → Database, popping anything
  pushed there.
- **Setup links.** A pairing code that also names the data to send
  ([`docs/setup-links.md`](../docs/setup-links.md)) is a whole setup, so it
  skips the prompt and the Database screen. Tapped, scanned or pasted, it goes
  to `AppModel.offerSetup`, which shows `SetupLinkReviewView`. Until Continue
  nothing is applied and the server is not contacted. `acceptSetup` then tests
  the connection, adds the server, or changes the one the link already leads to
  (`SetupLinkReview.commit`), asks for Health
  access and starts the backfill; a failure leaves every connection and any
  edits as they were, with the reason on the screen. During first run it also
  ends the flow. A link and a pairing prompt share one "first link wins" rule.
- **Requesting data.** Settings → Request data, Export → Send a Request (filled in
  with the export's data, dates and format, never GPS routes), or Connections → + → Share with
  someone → Ask someone for their data (both `RequestDataView`), makes a link
  for someone else: **Sync** or **One time**, the data, the destination, and
  optionally a name and a message. The draft (`RequestDraft`) lives in memory
  until there is a link, and the app keeps nothing after that: no list, no
  status, no reminder. One that PulsHealth collects is managed on the website. The destination decides what kind of link it is:

  | Destination | Sync | One time |
  |---|---|---|
  | A server of theirs that advertises `invitations` (`ServerModel.canInvite`) | setup link | one-time link |
  | PulsHealth server | an ongoing [data request](../docs/collection-requests.md); needs an account | not offered |
  | They choose, Your email or A web address | not offered | a [`pulshealth.com/request/`](../docs/requests.md) link to a file, with the Export tab's format section (`ExportFormatSection`); no server is asked |

  For their own server it makes a user and a token first
  (`ServerAPIClient.invite()`), so the phone's own token is never in a link. GPS
  routes are off until switched on. If the owner revokes the token, the other
  phone's page reads "No longer accepted" (`ServerModel.isRefused`). Launch with
  `-PulsPreviewRequestData YES` in a debug simulator build to see the screens over
  a made-up server.
- **One-time links.** `puls://once?…` ([`docs/setup-links.md`](../docs/setup-links.md#one-time-links))
  asks for one copy for fixed dates. `OneTimeModel` holds it from the review to
  the end and knows neither the app's engine nor its configuration, so the
  person's own sync cannot change. Continue tests the connection, asks for Health
  access and runs a `OneTimeSender` under a background-task assertion; after a
  stop or a lost connection the same sender goes on where it was. It counts only
  what the server acknowledged. Each copy leaves a line on Connections →
  Connection history (`SentCopies`: server, dates and types, no readings). It can
  be sent during first run and does not end it. The "first link wins" rule covers
  all kinds of link.
- **Invitations from a business.** `puls://join?host=…&code=…` or its web page
  (`docs/business.md`). `MembershipModel` reads the invitation from the
  PulsHealth server in the link, which must be under `pulshealth.com`, and shows
  it as a sheet; nothing about the person leaves the iPhone before the last
  Continue. A study's own consent form comes before what it asks for, and a
  study gets a code instead of a name. Each connection is a `MemberSync` of its
  own beside the person's database: it starts at launch, catches up on
  foreground, with Health updates and in the background task. Apart from Health
  access, nothing here reads or writes the app's configuration. `-PulsPreviewBusiness YES` on a
  simulator answers with `PreviewBusiness`; `localhost:4000`
  (`scripts/business-demo.sh`) is accepted there too, and only there.
- **The PulsHealth database.** The developer's own instance, which anyone may
  ask to join (`web/README.md`, "Access requests"), offered on Connections →
  Database next to your own. The app holds one address for it,
  `PulsHealthDatabase.viewerURL`; the database's own URL, the token and the
  user ID come back from the viewer's account page as an ordinary pairing
  code, so they are the operator's to change. **Sign In to PulsHealth** opens
  `/connect/iphone` in an `ASWebAuthenticationSession` (shared browser session, so a
  sign-in made in Safari, where the invite email opens, carries over; iOS
  asks first), and **Create Account** opens `/signup` in the same sheet
  (App Review expects registration in the app, not in Safari). The person signs in and taps Connect this iPhone; the sheet returns that `puls://pair?…` link to the app. It
  gets the same checks as a scanned code, fills a `ServerFieldsDraft`
  (`fill(fromSignIn:domain:)`) and is tested, and the screen names its database
  and puts Continue first, because nothing is applied until it is
  tapped. The test asks the database for its capabilities with the token
  and uploads no health data. There is no "Pair
  with…?" alert, because the person started the flow and the sheet only
  returns what that page sent. Closing Create Account says nothing. Closing
  the connection sheet before
  the callback explains that the phone is still unconnected. Every enabled
  personal account can connect, including invited and administrator accounts;
  the public demo instead offers personal sign-in. Which database is applied is derived:
  `PulsHealthDatabase.isSignedIn`: `SyncConfiguration.isSignedInDatabase`,
  true only while the applied URL is the one the sign-in delivered, *and*
  that URL's host under the viewer's registrable domain
  (`PulsHealthDatabase.domain`). The sheet is a browser, so any page it
  reached could send a `puls://pair` link: a code for a host outside the
  domain is filled into Your Own Database with a warning naming the host,
  and is never called the PulsHealth database. Where it is, the Connections tab
  and the Database screen show its host beside the name. A code opened from the account page in
  Safari (the invite email leads there) is an ordinary incoming link instead:
  confirmed, filled into Your Own Database and, to the app, any database —
  the safety rule is that only the sheet can mark one. Delete account (App Review 5.1.1(v)) opens the
  account page's `#delete-account` section from Settings → Profile → Advanced, whose Delete my account does the
  rest. It remains under Settings → Profile whether or not this iPhone
  is connected, since an iPhone
  paired through Safari is not marked.
- **Several servers at once.** `AppModel.servers` holds a `ServerModel` for each
  server and user, and every one syncs: on foreground, with Health updates and in
  the background task. Each has its own engine, folder, types, start date, profile,
  Keychain item and progress. The first keeps the files the app always had, and
  every other has a folder of its own beside them. Another server, or another user
  on the same one, is always one more connection; nothing replaces one.
  `appliedTypes` across all that are not paused is what Free's five types are
  counted over, so a selection that goes past them pauses every server in full, and
  pausing or removing one brings the others back.
  Before several could sync, the app kept one active and the others inactive. The
  update leaves the active one as it was and moves each inactive one to a folder of
  its own, **paused**: nothing goes to a server that was not being sent to until
  the person taps Resume. Removing one deletes its local connection, credential and
  progress. Already uploaded data remains on the server.
- **Without a database.** The first-run flow never asks for one: it asks for
  Health access for the starter set, and Start Exploring applies it. Nothing
  syncs (`AppModel.configured` needs a database URL in the applied
  configuration), the Connections tab shows its first-time screen (`SyncIntro`) instead
  of a status, and the Explore and Export tabs work regardless.
- **The Export tab** writes a selection of its own — `ExportDraft`: types,
  aggregates, workout switches, a preset or custom range, the format
  and whether to zip it —
  with no types or aggregates preselected each launch. Selections are added
  explicitly on the tab or from Explore, never written back to Sync (an
  aggregate added here is the export's alone). It goes to
  CSV, JSON or JSONL through the package's `HealthExporter`, which runs on a
  throwaway engine and never touches the app's sync state (root `CLAUDE.md`,
  "Export never shares sync state"). Before a run the app requests Health
  access for any type in the draft iOS still reports as undetermined — the
  draft can hold types no Apply has asked about — skipping types iOS refuses to list,
  then holds the screen awake and a background-task assertion until it ends.
  A partial export (`isComplete == false`) is shown as
  **Export incomplete** with the types that failed, and says so when the app
  left the foreground during the run, since a locked phone is the usual cause.
  The finished screen has Share, New Export (after a partial export Try Again,
  which keeps the selection) and a Details page with the numbers. A complete
  export empties the selection, so the next one starts fresh.
  An export never waits for a sync or a backfill. They share no state, and
  syncs step back while it runs (`ExportPriority`): each upload waits up to 10
  seconds for its turn, so the history goes on slowly and catches up afterwards.
  **The staged files are short-lived by construction**, which the privacy
  policy relies on: they live under `HealthExporter.stagingRoot` in the
  temporary directory, and are deleted at every launch (`AppModel.init`), when
  another export starts, on New Export, and when the share sheet's
  completion handler reports `completed` (those of a shortcut are apart, see
  "Shortcuts") — which is why the screen uses
  `UIActivityViewController` rather than `ShareLink`, which has no callback.
  A dismissed sheet deletes nothing. Copy is excluded from the sheet: it would
  report success for a file that is then deleted, and it is the one activity
  that would put health data on a shared clipboard.
  CSV's Layout picker offers dataset files (default), files per health type,
  one combined table, or a daily aggregate summary (raw selections remain separate).
  A More options page (`Export/ExportOptionsView.swift`), remembered between
  launches, adds readable dates and type names, record IDs, source/device
  details, sample metadata,
  and optional 100k/1m-row file splitting. Category enum labels come from the bundled
  knowledge base; unknown values stay numeric. JSONL stays the protocol format.

- The most reliable sync trigger iOS offers is app-open: every foregrounding runs a
  full incremental pass, and re-reads the server's `GET /v1/capabilities` (kept
  in memory only) to decide which server-dependent controls to show.
- A newly enabled type with no anchor auto-backfills from the configured start date;
  a newly added aggregate config with no watermark does the same.
- Aggregates are independent of raw sync (a type can sync only its daily sum, no raw
  samples), which is why the Connections tab gives each its own section and picker —
  authorization and observer registration cover the union of both. Nothing
  adds aggregates by itself: a type switched on under Raw Samples sends raw
  samples only, an update leaves an install's aggregates as they were (the
  empty Aggregates section offers Match Raw Samples), and onboarding applies
  the raw common set alone. A
  bucket inside its settle delay uploads on the next trigger after it settles;
  recent buckets are recomputed each run, so late Watch data self-corrects.
- Backfill on iOS 26 runs as a `BGContinuedProcessingTask` (system progress UI,
  survives backgrounding): Send History Now, and a whole-history Apply
  (the first one for a server).
  Adding a type in either picker backfills inline; earlier iOS keeps backfill
  foreground-resumable. From submission until the task shows up (a type
  backfilling, or its wake ending) `AppModel.continuedBackfillPending` counts
  as `backfillActive`, so Sync Now and a second Send History Now wait.
  The task checks for a locked device first, like the catch-up task, and
  stops once HealthKit reports its database locked mid-run; either way the
  wake is `skippedLocked` and the task still completes successfully. Every sync the app starts itself holds a
  background-task assertion, so leaving the app mid-sync gives it iOS's grace
  period and then stops it cleanly (`BackgroundExecution`) instead of freezing
  it.
- Save & Apply sends the profile (Settings → Profile) only when there is one, or
  when the user has just emptied a filled one: the line replaces the server's
  copy, so an empty one sent by, say, a reinstall pairing with its old server
  would erase it.
- Types the permission sheet can't determine (blood pressure on iOS 26,
  FB22735935; fixed in iOS 27) are remembered per session and skipped from
  auth requests, with a hint on the Explore tab pointing at Settings → Privacy
  & Security → Health. The hint names the iOS 26 bug only below iOS 27.
- **Limited history (iOS 27).** The permission sheet's second page asks how
  much history to share, and Settings → Privacy & Security → Health →
  PulsHealth → (type) can change it per type later. With *Past 30 Days* a type
  is readable only from a date, and the package keeps every overwriting pass
  inside it and re-reads a type's history when access widens (root
  `CLAUDE.md`, "Limited history access"). The app's part: it re-reads the dates
  at launch (without holding up the launch), on every foreground (where a
  change made in Settings shows up) and after every permission sheet — Apply's,
  an analysis's, an export's (`AppModel.refreshReadableHistory`); the Connections tab shows a
  "Limited Health history" card naming the types, the date and the Settings
  path, with the existing Open Health Settings button; the Type page says an
  analysis covers only from that date, and the aggregate preview why its
  series starts late; an export lists the limited types under "Not exported"
  and is incomplete. **Don't Allow on that second page** throws, where the
  first page's does not; it is treated as the user's answer — no error,
  access marked as requested, and those types are not asked about again this
  session (`AppModel.declinedTypes`).
- Live logs from a Mac: `log stream --predicate 'subsystem == "com.pulsHealth.healthsync"'`.
- **Wake telemetry.** Every entry point that gives the engine execution time
  (observer delivery, the hourly-at-most `BGAppRefreshTask`, the catch-up
  `BGProcessingTask`, the iOS 26
  continued-processing backfill, foregrounding, manual sync) opens a *wake*.
  The library's `WakeLog` (separate from the fast-rolling event log) keeps one
  durable record per wake — trigger, start/end, duration, inter-wake gap, work
  done, Low Power Mode, thermal state, and outcome
  (`completed`/`expired`/`failed`/`skippedLocked`/`interrupted`; a record still
  "running" at the next launch means the app was killed mid-wake) — about 10k
  wakes, months of them. Each wake's id and trigger ride the upload as
  `X-Wake-ID`/`X-Wake-Trigger` headers, so the server's `batches` rows join
  back to the device records. **Connections → Activity → Log or Background → Export** shares
  the wakes (CSV and JSON) and the event log (JSON).

## Reminders when data stops

There is no push server. Whenever a connection's data moves on, `ReminderPlan`
sets local notifications for days later, replacing the earlier ones, so one is
seen only if nothing has worked for that long. It still arrives when iOS no
longer starts the app (force quit, or not opened for weeks), but not once the
app is deleted.

- The person's own servers follow Settings → Reminders: once after 7 days by
  default, set with provisional authorization, so iOS asks nothing and delivers
  to Notification Center only. After one came due, the app asks once, ever,
  whether to remind sooner and weekly.
- A business sets its own (`ReminderPolicy`, the invitation's `reminders`) and
  the personal settings do not touch it. Joining asks for notifications first if
  they are not allowed; either answer joins. The connection's page has a switch.
- Only what the person can fix: nothing while the PulsHealth server or a
  business's server is failing, and nothing for a connection that is paused,
  over, one-time or past the plan's limits.
- No notification names a data type, and a study is not named.

## Shortcuts

Six App Intents in the app target (`Sources/Shortcuts/`), for Apple's Shortcuts
app and its automations. No extension: iOS starts the app in the background and
the actions use the same `AppModel`.

| Action | What it does |
|---|---|
| Export Health Data | Raw samples, aggregates or both, with every option of the Export tab. Options show only where they matter (`parameterSummary`) |
| Run Saved Export | An export saved on the Export tab, as it is there now |
| Get Workout | The latest workout, or all of a date range, as GPX/TCX or with all its data |
| Sync Now | One connection or all of them; returns their status |
| Get Sync Status | Name, status, last sync, up to date, paused, needs attention |
| Pause Sync | One server or one share. Resuming is only in the app |

- The three about connections (`Shortcuts/Connections/`) are in PulsHealth Share too.
- HealthKit can be read until ten minutes after the iPhone was locked. The
  export actions ask for an unlocked iPhone; Sync Now says when it can't read.
- iOS stops an action after 30 seconds. On iOS 27 the export
  actions ask for more (`LongRunningIntent`) and iOS shows their progress. Before
  that, a longer one stops with a reason, also with the app open.
- Reading iOS's question about Health access counts as well, with the app open
  too, so after 15 seconds the action ends and says to run the shortcut again.
- An export that could not read everything fails, unless Allow Incomplete Files
  is on. Less history, as set in iOS's Settings, is not a failure.
- Files are in `ShortcutFiles.root` and deleted at the next launch or action an
  hour or more later.

## App Store reviews

Settings → Support PulsHealth → Write a Review permanently opens Apple's review page.
Automatic requests use Apple's native StoreKit prompt, with no custom prompt
or satisfaction question. Requests are offered at these pauses:

- A complete, nonempty export has been successfully shared or saved, and the
  person used the app in a previous foreground session.
- On the next foreground visit after acknowledged uploads on three distinct
  days, including background uploads. No extra foreground-use days or new
  upload is required, and any tab can present the request once startup and
  sync work settle. A third successful day reached during the current visit
  waits for another visit. A cancelled return opportunity is not reoffered
  during the same visit.
- The person returns to Explore from a complete, populated analysis, after
  three active days.

`ReviewRequests` shares a 120-day cooldown and one attempt per marketing
version across all tabs. A two-second pause precedes the API call. Navigation,
interaction, backgrounding, an inactive scene or a presented sheet/alert
cancels it. A passive UIKit touch observer rejects every touch after notifying
the timing policy, so it never competes with list navigation or scrolling. Onboarding, permission/setup issues, pending edits, failed types,
and running sync/backfill/export work suppress it. Cancelled opportunities
consume no cooldown. Apple controls whether its prompt appears; an API call
records an **attempt**, never a submitted rating or review. TestFlight does
not show the native prompt.

Only day/session counters, the latest recorded successful-upload date, the
date of the third successful sync day, and request-attempt metadata persist
in the app's own UserDefaults. No health
values or type identifiers are stored there, and nothing is sent to analytics.

## Data Requests

Settings → Request data makes these too: see "Requesting data" above.
A `puls://request` link, or its `pulshealth.com/request/` address, opens
`FulfillDataRequestView`: a switch per type, the dates and where the file goes,
then Create File (share sheet, or `RequestEmail` to the address the request
names) or Continue (sends it to the server the request
names). A file with something missing is sent only on Send What's There. See
[the request format](../docs/requests.md) and
[ongoing requests](../docs/collection-requests.md).

Export range controls remain fully editable. Selecting history beyond Free's
latest 30 days presents Pro immediately and preserves the draft. Sync pickers
reject additions beyond five distinct types, counting raw and enabled aggregates
once per type; unavailable additions appear gray and open Pro when tapped.
Existing selections can still be removed. Onboarding explains Export and Sync
before its final, required Health permission step.
An older saved selection over Free's limit stays visible. The top of its server's
page says Sync paused and why, and offers raw/aggregate editing and Pro where Sync
Now would be, so a connected database is not mistaken for an actively syncing
selection.

Existing users whose verified original App Store build predates Pro (build 23)
receive 30 complimentary days starting on their first foreground opening of the
update. No subscription is started or charged. The fixed dates and welcome
acknowledgement live in a separate device-only Keychain item, and the gift
expires through the same access checks as a subscription. Paid subscriptions
take priority. See [subscription setup](../docs/appstore/subscriptions.md).

Pro is available monthly, yearly or as a $24 US lifetime non-consumable purchase.
Every option unlocks all current and future app features. PulsHealth server,
hosting and other services are separate. Lifetime has no renewal, restores through
the Apple Account and takes priority over subscription status. An existing
subscription must be cancelled separately through Apple subscription management.
Production setup and device acceptance: [Pro purchases](../docs/appstore/subscriptions.md).
