# Google Play listing

Draft, not approved. English (United States). A copy of the approved
[App Store listing](../appstore/listing.md), text and pictures. It differs only
where Android does something else or Google asks for it; every difference is
listed below the text. When the App Store text changes, change this one too.

## App name

Limit 30. Same as the App Store.

```
PulsHealth
```

## Short description

Limit 80. The App Store subtitle.

```
Sync & Export Your Health Data
```

## Full description

Limit 4000, used 1391.

```
Export your Health Connect data in a few taps and keep it synced to the database you choose.

EASY EXPORT
Choose measurements and dates, then export CSV, JSON or JSONL. Open the file in Excel, Google Sheets or Python, or attach it to an AI chat. No account or database needed.

AUTOMATIC DATABASE SYNC
Connect a database and PulsHealth keeps your data flowing in the background as Health Connect records it. Raw readings, with daily totals. Sync to your own server or any compatible receiver.

WHAT SYNC MAKES POSSIBLE
• Ask ChatGPT, Claude and other AI assistants about your real data, through your database
• Self-host the open-source PulsHealth server with Docker: PostgreSQL, a web viewer and Grafana dashboards
• Query years of history with SQL, or build your own apps and charts on top

EXPLORE WHAT YOU HAVE
Browse more than 30 types of health data, from sleep, heart rate and HRV to workouts, nutrition and more. See when each was last recorded, and read what every measurement means.

PRIVATE AND OPEN SOURCE
PulsHealth reads Health Connect and never changes it. No ads, no tracking. Your data goes only where you send it, and every line of code is on GitHub.

GOOD TO KNOW
Needs Android 14 or later. PulsHealth is not a medical device and does not diagnose, treat, cure, or prevent any medical condition.

Learn more: https://pulshealth.com
Privacy: https://pulshealth.com/privacy/
```

### Where it differs from the App Store

| App Store | Google Play | Why |
|---|---|---|
| Apple Health | Health Connect | Android's own store of health data |
| Excel, Numbers, Google Sheets | Excel, Google Sheets | Numbers doesn't exist on Android |
| Raw readings, or hourly, daily, weekly and monthly summaries | Raw readings, with daily totals | What Android syncs. An export can have all of those summaries |
| More than 170 types | More than 30 types | 32 types in the first version. Recount on the final build |
| See how far back each goes | See when each was last recorded | What Android's Explore shows |
| Free and Pro | Left out | Nothing is sold at first, and Google wants no prices or "free for now" in a listing |
| Terms: Apple's license | Left out | Applies to the App Store only |
| | Good to know | Google requires the medical sentence in these words; Android 14 is the oldest version the app runs on |
| Promotional text | Left out | Google Play has no such field |

Once plans are sold, take the App Store's "Free and Pro" text over, with Google
Play's renewal rules. The hosted PulsHealth server is not offered: it has a
waitlist and is letting nobody in.

## Details

| Field | Value |
|---|---|
| Category | Health & Fitness |
| Email | support@pulshealth.com |
| Website | https://pulshealth.com |
| Privacy policy | https://pulshealth.com/privacy/ |
| Countries | All |
| Contains ads | No |

## Pictures

The files are in the maintainer's project folder `play-store/`, not in this
repository, with the script that makes them from the App Store cards.

| Picture | Size | State |
|---|---|---|
| Icon | 512 × 512 PNG | Drafted |
| Banner (feature graphic) | 1024 × 500, no transparency | Drafted |
| Phone screenshots | 1080 × 1920, 2 to 8 | Six drafted |
| Tablet screenshots | 1080 × 1920 or larger, 4 suggested | Only if the app is offered for tablets |

The App Store 2.7 cards, in the same order, with the same words, colors and
drawings, and the Android app's screens with invented data:

1. Export all your health data. *CSV, JSON and more.*
2. Keep your database in sync. *New health data arrives automatically.*
3. Bring your health data to AI. *Your database. Your AI tools. Your choice.*
4. See it all in Grafana. *Self-host with Docker and Postgres.*
5. Share with your group. *A coach, a team or family. Everyone picks what they share.*
6. Your health. In every detail. *All your types. Raw data or custom summaries.*

Differences:

- **Shape:** 1080 × 1920. Google allows at most twice as tall as wide, and the
  App Store cards are 2.17 times.
- **Phone:** an Android screen with an Android status bar. Google advises
  against phone frames, because they date; that is advice, not a rule, so the
  frame of the App Store cards stays, without any maker's look.
- **Card 7, "Ask for data with a link", is left out:** the Android app can answer
  such a request but not make one.
- Take the screens again from the final build before the submission.
- **Card 4 shows the "PulsHealth Android" dashboard**, with daily steps where the
  App Store card has resting heart rate. That dashboard is part of the server
  update for Android (#559): release it before the listing goes live.
  It is off until someone sets `GRAFANA_ANDROID=true` in `server/.env`, so the
  Android setup help must say so.

## Release notes, first version

Limit 500.

```
The first PulsHealth for Android. Explore your Health Connect data, export it to files, and keep it synced to your own server.
```
