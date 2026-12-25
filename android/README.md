# PulsHealth for Android

Reads Health Connect and sends it to a PulsHealth server. **Not released.** It
reads all 42 record types of Health Connect's library; the server side it needs
(`POST /v1/records`) ships together with it.

| Module | What |
|---|---|
| `core/` | Plain Kotlin, no Android: the upload format, the sync rules, links and addresses. Tested on any computer with a JDK |
| `sync/` | Health Connect, the database for progress, the encrypted token, hourly background work |
| `app/` | PulsHealth itself (Jetpack Compose). Android 14 or later |
| `madeup/` | Made-up records: one of every type, and the sample person of `scripts/demo-data`. For tests and the seeder only |
| `seeder/` | A separate app that adds, edits and deletes made-up records on an emulator. Never published |

## Build and test

```bash
./gradlew :core:test :sync:testDebugUnitTest :app:testDebugUnitTest lintDebug assembleDebug     # JDK 21 and the Android SDK
```

On an emulator with Android 14 or later, with a server on the same computer
(`scripts/bootstrap.sh --build` in the repository's root; the emulator reaches it
at `http://10.0.2.2:8080`):

```bash
adb install app/build/outputs/apk/debug/app-debug.apk
adb install seeder/build/outputs/apk/debug/seeder-debug.apk
adb shell am start -n com.pulshealth.seeder/.SeederActivity --es do weights   # or another action in that file
```

The pages can be looked at without a phone, light and dark, with a file of
made-up records in the format of `docs/protocol/records.md`:

```bash
PULS_SAMPLE_RECORDS=<file>.ndjson.gz PULS_PICTURES=<folder> ./gradlew :app:testDebugUnitTest --tests '*PicturesTest*'
```

`e2e/run.py` runs the real app this way and compares every record on the phone
with the server; the Android workflow does it on each change. Its steps
`signin`, `requests` and `collect` run apart from the rest: `e2e/website.sh` puts a
copy of the website and a made-up business beside the server, under the real
addresses. They sign in through the phone's browser, ask for data and answer it, and
join the business and leave it, with the app as the store gets it.

`e2e/requests.sh` tries asking for data and answering without a phone: it starts a
website, a database and an upload server from a checkout, and `RealServerTest` asks
and answers through all three ways a request can go.

`e2e/export.py` does the same for the Export tab: it fills Health Connect with
months of an invented person, exports through the screens and compares every value
in the files. It needs no server.

### Types

`core/Vocabulary.kt` is made from `docs/protocol/metrics.json` by
`scripts/gen-metrics-kotlin.py`; never edit it by hand. A new type then needs what
the compiler asks for: its record class (`HealthConnectSource`), its values
(`RecordMapper`), and its name, category and icon (`app/…/types/Types.kt`). Also
add its permission to `sync/src/main/AndroidManifest.xml` and a record to
`madeup/EveryType.kt`, which a test compares with the protocol's example.

**To leave a type out of the store build**, take its permission out in
`app/src/release/AndroidManifest.xml`. Android's permission screen, the picker and
the sync all follow the manifest. Out now: cycle tracking, sexual activity and
planned workouts.

Not read at all: symptoms, alcohol and cycle phases (new in Android 17, not in the
library yet) and medical records.

Before the release, look whether a stable `connect-client` has
`FEATURE_EXERCISE_SESSION_IMPROVEMENTS` (a set's weight and effort). Until then this
uses 1.2.0-alpha06.

### The bundle for Google Play

`./gradlew :app:bundleRelease` writes `app/build/outputs/bundle/release/app-release.aab`.
Make the upload key once, on the maintainer's computer, and keep a copy of it
and its password somewhere safe:

```sh
keytool -genkeypair -keystore ~/puls-upload.jks -alias upload -keyalg RSA -keysize 4096 -validity 10000
```

Then name it in `~/.gradle/gradle.properties`: `pulsUploadKey=/path/to/puls-upload.jks`
and `pulsUploadKeyPassword=…`. Google keeps the key that signs what people
install, so a lost upload key can be replaced. `versionCode` goes up with every
upload.

### Before a release, without owning a phone

1. **Emulators:** `e2e/run.py` on every Android version the app supports, from 14
   on, plus a night with the background job left alone.
2. **Rented real phones:** [Firebase Test Lab](https://firebase.google.com/docs/test-lab/usage-quotas-pricing)
   and [Android Device Streaming](https://developer.android.com/studio/run/android-device-streaming),
   at least one Pixel and one Samsung: install, permission screens, a sync, a
   deletion, and a sync with the screen off. Made-up records only, on a throwaway
   server with its own token. Not tried yet: Health Connect should be there,
   because it is part of Android since version 14.
3. **Only a phone in daily use can show** what a real watch or Samsung Health
   writes, and how background syncs hold up over days. That comes after the release.

## Who puts what where

The app has four tabs (`App.kt`). Each is a package with one function that adds
its pages, a strings file, and routes that begin with its name:

| Package in `app/` | Texts | What |
|---|---|---|
| `explore` | `strings_explore.xml` | Types, charts |
| `export` | `strings_export.xml` | Files without a server |
| `connections` | `strings.xml` | Servers, links, what each one gets |
| `requests` | `strings_requests.xml`, `strings_join.xml`, `strings_sharing.xml` | Request data, and the pages that answer: a file, a business, the PulsHealth server |
| `settings` | `strings.xml` | Pro, history, help, privacy |
| `reminders` | `strings_reminders.xml` | A notification when a server stops getting data |
| `introduction` | `strings_introduction.xml` | The pages of the first start |
| `types` | `strings_types.xml` | Every type's name and category, and the one `TypePicker` that all tabs use |
| `ui` | | Colors, `Screen`, `Group`, `Item`, `SwitchItem`, `MenuItem` |

Explore and Export read Health Connect themselves and never touch
`SyncController` or its database: what was exported was not sent.

Explore reads through `HealthReader` (in `sync/`) each time a page opens and
keeps nothing on the phone. Charts use Health Connect's own daily values where it
has them, because those count a walk once when the phone and a watch both recorded
it. Its daily average of the heart rate is not used: it weighs every reading the
same, and a watch takes hundreds in a workout, so the hours are averaged instead.
A year of that takes Health Connect long, so a chart draws its newest week first
and fills in, and past days are remembered while the app is open. Total
calories come from the records themselves: Health Connect's sum fills every gap
with an estimate.

## Reminders

The rules are the iPhone's (`core/Reminders.kt`): at 10 in the morning, once a
server has had nothing for 3, 7 or 14 days. Nothing comes from the internet.
`SyncController` tells `Reminders` after every sync and every change of a server,
and that moves the date; `ReminderWorker` runs on the date itself, tries to sync,
and only then speaks. A notification names a server and a day, never a type of data.

Android shows nothing before the person allowed notifications, so the app asks once,
after the first data has arrived, and after that only on the Reminders page.

## How a sync runs

For each type, `SyncEngine`:

1. takes a *changes token* from Health Connect, a bookmark for "now";
2. reads history newest first, one page per upload, and saves how far back it
   got after the server has confirmed each page;
3. follows changes from the bookmark, and saves the next bookmark after the
   server has confirmed them;
4. sends Health Connect's own total of each changed day, for the six types
   where it counts once what a phone and a watch both measured (`DayTotals.kt`).

Then come the aggregates the person chose for this server, by `AggregateSync.kt`:
values for each hour, day, week or month, with or without the records behind them.
They are the numbers of an export, read by the same code (`core/export`), and follow
the iPhone's rules: only stretches that are over, the last month first, the last week
again every time, and all of it every 30 days. A server that takes neither these nor
a profile says so in `GET /v1/capabilities`, and the app then doesn't offer them.
Last comes the profile, to the servers the person switched it on for, when it changed.

What to keep when changing it:

- **Progress is saved only after a 2xx answer.** A page sent twice is harmless; a
  page skipped is lost.
- **The bookmark comes before history**, so nothing written in between is missed.
- **A record is edited under the same ID.** The server compares `modified`; the
  app keeps no copy of what it sent.
- **An empty answer is not always "no data".** Without background access Health
  Connect answers a background read with nothing, so such a run is skipped and
  records nothing. A type whose access was off is read again from the start.
- **A bookmark dies after 30 days.** The type is then read again, and
  the server's list of IDs is compared with the phone, because deletions made in
  between can't be asked for any more. A record is deleted only when Health Connect
  says that its ID doesn't exist, and never when it may be older than the oldest
  record on the phone: Android can be set to delete old data by itself.
- **The Health Connect that Android 14 came with leaves things out**: records of a
  large page of changes (`WholeChanges.kt`), and every deletion by the day or of
  all data at once, so there the last 29 days are compared with the server each
  hour the app is open. It has no background access and no older data either;
  the app then offers Android's own update instead of Allow.
- **A deletion doesn't say which day it was on**, so the last 30 days are summed
  again at once and all days within a day. An empty day clears its total on the
  server only where empty can't mean "not allowed to read". Health Connect counts
  only apps that someone allowed to write on its own screen; after `pm grant`
  alone every total is empty.
- **Another app's workout map can be read only while ours is open**, and only if
  the person allowed it. Such workouts wait in `waiting_route`.
- **One upload at a time**, for all of the app: `SyncController` owns the engine,
  for the screen and for background work.
- **Send Everything Again** forgets a type's progress (`SyncDatabase.startOver`), but not
  that something was sent: the comparison with the server's IDs then follows.
- **`null` clears a value on the server**, so it is sent only for a stretch that had one
  or may have had, that may be read in full, and not before the oldest record.
- **The phone keeps no health reading**: bookmarks, dates, counts, and the IDs of
  workouts whose map is still to come. The profile is the one thing about a person in
  its database. Nothing is in Android's backup.
- **The token is encrypted with a key in the Android Keystore.** If the key is lost
  the person connects again; the token is never kept readable instead.
- **The store build speaks https only** (`PLAIN_HTTP` in `app/build.gradle.kts`).
  Test builds may use http on the local network; anywhere else `ServerAddress`
  refuses it, because Android's own setting can't express that.
- **Every page asks for Health Connect through `rememberHealthAccess`**, which first
  shows our own sheet. Google Play requires it.
- **A link does nothing until Continue** (`docs/setup-links.md`). `connections/Review.kt`
  holds a setup or one-time link while the person looks at it, in memory only. A
  one-time link (`OneCopy`) shares no progress with any server and saves no connection.
- **Each answer is a sync of its own.** A business (`core/member`, `docs/business.md`)
  and a request that PulsHealth collects (`core/sharing`, `docs/collection-requests.md`)
  have their own progress and token, share nothing with a server of the person's, and
  send only what was agreed to. IDs are made anew for each, so two receivers can't
  match them. Pause, stop and leave count on the phone before the server knows.
- **The PulsHealth server knows single values in Apple's words**, not records.
  `SharedServer` turns one into the other, and `sent_rows` remembers how many values a
  record became, so that a correction replaces them. A type that Android only has
  something near, such as distance without walking or cycling, is "Not available on
  this phone" rather than sent under a wrong name (`Metric.related`).
- **A request's weeks and months count from its first day**, as on the iPhone; those of
  a person's own server and of Export are the calendar's.
- **A pause, a type switched off and a removed server count at once**, also in the
  middle of a run: `SyncEngine` asks for the `Choice` before each upload.

Libraries: only Kotlin's and Android's own (JetBrains and Google). No analytics,
no Play Services, no third party. That is why the app reads QR codes itself
(`core/qr`); CameraX, which gives it the pictures, is part of Android's libraries.
