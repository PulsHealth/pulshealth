# Data safety and the other App content answers

Draft for the first release. The answers assume an https-only store version
without accounts, purchases, analytics or crash reporting code.

## Data safety

Google counts data as **collected** when the app sends it off the phone, no matter
who runs the server. Its page does not say what holds for a server the person
runs. PulsHealth's developer receives nothing, but the suggested answer is still
**collected**, because it cannot be called wrong. The cost: the store page will
say that the app may collect health data. A comparable app,
[Health Connect Webhook](https://play.google.com/store/apps/details?id=com.hcwebhook.app),
declares "no data collected" and is on the store, so that answer is possible, but
riskier. The description and the privacy policy say where the data goes.

| Question | Answer |
|---|---|
| Does the app collect or share the listed data types? | Yes |
| Is all collected data encrypted in transit? | Yes, only if the store version refuses `http://` |
| Can people create an account in the app? | No |
| Can people ask for their data to be deleted? | Yes, through support@pulshealth.com. The developer holds no readings; the answer explains how to delete on one's own server. Deleting a record in Health Connect also deletes it there |
| Independent security review | No |

| Data type | Collected | Shared | Optional | Purpose | What it is |
|---|---|---|---|---|---|
| Health info | Yes | No | Yes | App functionality | Vitals, body measurements, sleep, nutrition |
| Fitness info | Yes | No | Yes | App functionality | Steps, workouts and other activity |
| Precise location | Yes | No | Yes | App functionality | Maps of past workouts, if the person allows them |
| User IDs | Yes | No | Yes | App functionality | The user ID from the server's pairing code |
| Name | Yes | No | Yes | App functionality | Only if typed into Profile and switched on for a server |
| Email address | Yes | No | Yes | App functionality | The same |
| Other info | Yes | No | Yes | App functionality | Date of birth and biological sex, the same |
| Device or other IDs | Yes | No | Yes | App functionality | A random ID the app makes for itself |

Everything else: not collected. None is "processed ephemerally". Optional is right
because Explore and Export work without a server. "Shared: No" rests on Google's
exception for a transfer the person starts themselves after a clear in-app
explanation, so that explanation has to be in the app.

The profile and the summaries people can sync come with #578; check both on the
final build. Summaries are Health info or Fitness info, like the readings.

Not collected, so not declared: **photos and videos**, because the camera picture of
a QR code is read on the phone and neither kept nor sent; **diagnostics**, because
the activity report leaves the phone only when the person shares it to someone they
pick, and holds times, counts and errors.

## The screen before Health Connect's question

Google requires it in the app, right before the permission sheet, with a button
the person taps. Suggested text:

```
PulsHealth reads the health data you choose from Health Connect to show it to you, export it, and send it to a server you connect.

With a server connected, it also sends new data in the background while the app is closed.

Nothing is sent before you connect a server. We never receive it.
```

Buttons: **Continue**, and **Not now**. Link: **Privacy Policy**.

## Other answers

| Section | Answer |
|---|---|
| Ads | No |
| Advertising ID | Not used |
| Target age | 18 and over. The policy says the app is not for children |
| Content rating | Category: utility or other. No violence, sexual content, language, gambling or drugs. People cannot talk to each other. Location is not shared with other users. No digital purchases in the first version |
| Government app, financial features, news | No |
| Health | See [health-declaration.md](health-declaration.md) |
| Foreground service | None declared. Check the merged manifest |

## Sign-in details for reviewers

Explore and Export need no sign-in. Sync needs a server, so reviewers get one with
made-up data, as for the App Store
([review-backend.md](../appstore/review-backend.md)). **It has to be set up, and
that needs the maintainer's yes.** The pairing link goes into Play Console, never
into this repository.

```
PulsHealth shows the user's own Health Connect data, exports it to files, and syncs it to a server the user chooses. It only reads Health Connect.

Explore and Export work without a server or sign-in:
1. Open the app, tap Continue, and allow a few types, such as Steps.
2. Open Explore and tap a type to see its chart.
3. Open Export, choose a type and dates, and tap Export.
If the phone has no health data, add an entry in any app that writes to Health Connect, then open Explore again.

To try sync, use this test server (made-up data only):
1. Open this link on the phone: [PAIRING LINK]
2. Tap Connect, choose types, and allow access.
3. Tap Sync Now. The page shows how many records were sent.

Background access, data older than 30 days and workout maps are separate, optional permissions.

Everything is free in this version. The Pro page shows plans that are not on sale yet; nothing can be charged.
```

Check every button name against the final build.
