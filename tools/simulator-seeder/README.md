# Simulator hand tests

A way to check PulsHealth by hand: Seeder adds made-up Health readings in the
iOS simulator, demo servers on this computer receive them, and the databases
show what really arrived.

Nothing depends on this folder. Change it, replace it or delete it whenever
something else works better.

Needs Xcode with an iOS simulator, `xcodegen`, Docker, Go and Python 3. `SIM`
below is the simulator's name. Use one of your own, not one another test uses.
If `xcrun simctl` is not found, run this first:

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

## 1. Servers

Docker must be running.

```bash
./servers.sh up 3      # three empty databases, about 4 s each
./servers.sh serve 3   # ingest on 127.0.0.1:4101 to 4103, Ctrl-C stops
./servers.sh rows 3    # what each was sent and holds
./servers.sh down 3    # deletes the databases with their rows
```

`FIRST=4 ./servers.sh up 1` starts at server 4, beside others already running;
give the other three commands the same `FIRST`.

The schema and server code are this checkout's; set `REPO` to use another one.
It never downloads the database image, so pull it once first if it is missing
(`x-db-image` in `server/docker-compose.yml`). In `rows`, "sent" counts repeats
and "holds" does not. Every reading should be held once per user: rows equal
times.

## 2. The app

Build PulsHealth for the simulator. It needs a signature for Health and the
Keychain, but no Apple account. Give the signing settings on the command line
only, and never empty the team in the project's own settings.

```bash
(cd ../../PulsHealth && xcodegen generate &&
  xcodebuild build -scheme PulsHealth -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath build ARCHS=arm64 -quiet \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
xcrun simctl boot SIM
xcrun simctl install SIM ../../PulsHealth/build/Build/Products/Debug-iphonesimulator/PulsHealth.app
xcrun simctl openurl SIM "$(./link.py 2 BodyMass,RestingHeartRate)"
```

The link opens the review page for demo server 2. Another number adds another
server. The free plan allows five different types over all servers together.

## 3. Seeder

```bash
xcrun simctl install SIM "$(./build.sh)"   # build: about 7 s
./seed.sh SIM first                        # a first set: weights, steps, heart, two workouts
./seed.sh SIM month                        # 28 days that look recorded, for pictures: also sleep, routes
./seed.sh SIM 71.5kg                       # one more weight, now
./seed.sh SIM delete-71.5kg                # deletes the weights of exactly that value
./seed.sh SIM heart                        # one resting heart rate
./seed.sh SIM run                          # one run with a route and heart rates
```

The first time, tap Open, then Select All and Allow on the Health page. Seeder's
only screen shows "done", or "failed" and why. It can only delete what it added.
Then bring PulsHealth to the front, because it syncs when it opens:

```bash
xcrun simctl terminate SIM test.puls.Seeder
xcrun simctl launch --terminate-running-process SIM com.pulsHealth.PulsHealth
```

For another kind of reading, add its type to `share` and a case to `run` in
`src/App.swift`, build and install again, and allow the new type.

## 4. Letting an assistant tap

A coding assistant's simulator tool asks for permission once per simulator, and
the question may appear only on the Mac itself. Tell the person that before
asking. If they say no or don't answer, stop there.

## What cost time

- Take a picture before every tap and before typing. A tap on an old picture is refused.
- Wait about 4 seconds after a relaunch, or the first tap is lost.
- In the type lists, tap the switch itself, not the middle of the row.
- With a server stopped, the app tries for over a minute before it shows the error.
  A type with nothing new never contacts the server, so add a reading first.
- To see "Syncing" for longer, pause a server with `kill -STOP PID`, then `kill -CONT PID`.
- An invitation from a demo business can be made once per person. Use another
  `ref` for the next one.
- Installing the app again in the middle of joining means starting the invitation again.
- The simulator app can't open `something.localhost`. For a long address, a name
  on this computer only works while this runs:
  `dns-sd -lo -P demo _demo._tcp local 4103 a-long-name.local 127.0.0.1`
- One database keeps a reading's ID once, even for two users. Give each user a
  database of their own unless that is what you are testing.
- Large text: `xcrun simctl ui SIM content_size accessibility-extra-large`, back with `large`.
- Never use real readings, tokens or accounts here.
