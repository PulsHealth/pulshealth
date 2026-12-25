# Google Play listing

Draft, not approved. English (United States). Based on the approved
[App Store text](../appstore/listing.md).

## App name

Limit 30.

```
PulsHealth
```

## Short description

Limit 80.

```
Export your health data to files or keep it synced to your own server.
```

## Full description

Limit 4000.

```
See the health data your phone and watch already record, take it with you as files, and keep a copy on a server you choose.

PulsHealth reads Health Connect, the place on your phone where health and fitness apps save their data.

EXPLORE
Every type of data has its own page, with a chart of your values over time. Browse more than 30 types, from steps, sleep, heart rate and HRV to workouts, weight, blood pressure and nutrition.

EASY EXPORT
Choose what you want and the dates, then export CSV, JSON or JSONL. Open the file in Excel, Google Sheets or Python, or attach it to an AI chat. No account or server needed.

AUTOMATIC SYNC
Connect a server and PulsHealth keeps it up to date in the background. New readings are sent, and corrections and deletions follow.

WHAT SYNC MAKES POSSIBLE
• Ask ChatGPT, Claude and other AI assistants about your real data, through your server
• Host the open-source PulsHealth server yourself with Docker: PostgreSQL, a web viewer and Grafana dashboards
• Query years of history with SQL, or build your own apps and charts on top

PRIVATE AND OPEN SOURCE
You choose each type of data. PulsHealth reads Health Connect and never changes it. No ads and no tracking. Your data goes only where you send it, and every line of code is on GitHub.

GOOD TO KNOW
Needs Android 14 or later. Sync needs a PulsHealth server you run or one you were invited to. Android decides when apps may work in the background, so new data usually arrives within hours, not seconds. Workout maps are sent only if you allow it.

PulsHealth is not a medical device and does not diagnose, treat, cure, or prevent any medical condition.

Learn more: https://pulshealth.com
Privacy: https://pulshealth.com/privacy/
```

- **The medical sentence is Google's own wording** and is required in the
  description.
- **Nothing about price.** Google tells developers to keep prices and phrases
  such as "free for a limited time" out of the listing, so "free for now" is only
  in the app. Once plans are sold, add: "PulsHealth Pro is an optional purchase.
  Without it, exports cover the last 30 days and sync covers up to five types
  from the last 30 days."
- "More than 30 types" is the 32 types of the suggested first version. Recount
  on the final build.
- The hosted PulsHealth server is not offered: it has a waitlist and is letting
  nobody in.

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

The drafted files are in the maintainer's project folder `play-store/`, not in this
repository.

| Picture | Size | State |
|---|---|---|
| Icon | 512 × 512 PNG | Drafted |
| Banner (feature graphic) | 1024 × 500, no transparency | Drafted |
| Phone screenshots | 1080 × 1920, 2 to 8 | Wait for the finished app |
| Tablet screenshots | 1080 × 1920 or larger, 4 suggested | Only if the app is offered for tablets |

The iPhone cards cannot be reused: they are taller than Google allows (the long
side may be at most twice the short one) and show an iPhone. Google also advises
against phone frames, "New", "Free" and "Best" in pictures.

Suggested cards, in the order already approved for the App Store, with app
pictures from an emulator and made-up data:

1. Export all your health data. *CSV, JSON and more.*
2. Keep your server in sync. *New health data arrives automatically.*
3. Bring your health data to AI. *Your server. Your AI tools. Your choice.*
4. See it all in Grafana. *Self-host with Docker and Postgres.*
5. Your health. In every detail. *A page for every type.*

## Release notes, first version

Limit 500.

```
The first PulsHealth for Android. Explore your Health Connect data, export it to files, and keep it synced to your own server.
```
