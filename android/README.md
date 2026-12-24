# PulsHealth for Android

Reads Health Connect and sends it to a PulsHealth server. **Not released.** It
reads weights and workouts so far; the server side it needs
(`POST /v1/records`) ships together with it.

| Module | What |
|---|---|
| `core/` | Plain Kotlin, no Android: the upload format, the sync rules, links and addresses. Tested on any computer with a JDK |
| `sync/` | Health Connect, the database for progress, the encrypted token, hourly background work |
| `app/` | PulsHealth itself (Jetpack Compose). Android 14 or later |
| `seeder/` | A separate app that adds, edits and deletes made-up records on an emulator. Never published |

## Build and test

```bash
./gradlew :core:test lintDebug assembleDebug     # JDK 21 and the Android SDK
```

On an emulator with Android 14 or later, with a server on the same computer
(`scripts/bootstrap.sh --build` in the repository's root; the emulator reaches it
at `http://10.0.2.2:8080`):

```bash
adb install app/build/outputs/apk/debug/app-debug.apk
adb install seeder/build/outputs/apk/debug/seeder-debug.apk
adb shell am start -n com.pulshealth.seeder/.SeederActivity --es do weights   # or old, runs, edit, delete, auto
```

## How a sync runs

For each type, `SyncEngine`:

1. takes a *changes token* from Health Connect, a bookmark for "now";
2. reads history newest first, one page per upload, and saves how far back it
   got after the server has confirmed each page;
3. follows changes from the bookmark, and saves the next bookmark after the
   server has confirmed them.

What to keep when changing it:

- **Progress is saved only after a 2xx answer.** A page sent twice is harmless; a
  page skipped is lost.
- **The bookmark comes before history**, so nothing written in between is missed.
- **A record is edited under the same ID.** The server compares `modified`; the
  app keeps no copy of what it sent.
- **An empty answer is not always "no data".** Without background access Health
  Connect answers a background read with nothing, so such a run is skipped and
  records nothing. A type whose access was off is read again from the start.
- **A bookmark dies after 30 days.** The type is then read again. Deletions made in
  between can't be asked for any more and stay on the server; closing that gap
  needs the server to list the IDs it has.
- **Another app's workout map can be read only while ours is open**, and only if
  the person allowed it. Such workouts wait in `waiting_route`.
- **One upload at a time**, for all of the app: `SyncController` owns the engine,
  for the screen and for background work.
- **The phone keeps no health reading**: bookmarks, dates, counts, and the IDs of
  workouts whose map is still to come. Nothing is in Android's backup.
- **The token is encrypted with a key in the Android Keystore.** If the key is lost
  the person connects again; the token is never kept readable instead.
- **Plain http is refused outside the local network** by `ServerAddress`. Android's
  own setting can't express that, so nothing else does.

Libraries: only Kotlin's and Android's own (JetBrains and Google). No analytics,
no Play Services, no third party.
