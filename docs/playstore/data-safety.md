# Data safety and the other App content answers

Draft for the first release. The answers assume an https-only store version
without purchases, analytics or crash reporting code, and with the requests of
#579. Without #579, the account answers still stand, because the app has a sign-in
to the PulsHealth server.

## Data safety

Google counts data as **collected** when the app sends it off the phone, no matter
who runs the server. The answer is **collected**: a person's own server is a case
Google's page does not settle, but the PulsHealth server receives health data from
people who sign in to it or accept a request collected on it. The store page will
therefore say that the app may collect health data. The description and the privacy
policy say where the data goes.

| Question | Answer |
|---|---|
| Does the app collect or share the listed data types? | Yes |
| Is all collected data encrypted in transit? | Yes, only if the store version refuses `http://` |
| Can people create an account in the app? | Yes. Create Account opens the website, and [Google counts that](https://support.google.com/googleplay/android-developer/answer/13327111?hl=en) |
| How do people sign in? | Username and password. Explore, Export and an own server need no account |
| Link to delete an account | `https://app.pulshealth.com/account#delete-account`. Google wants the page to work for someone who no longer has the app, and to say PulsHealth and how to delete. Today a signed-out visitor only sees the sign-in page, so it needs a short public page first |
| Can people ask for their data to be deleted? | Yes, by deleting the account, per request in the app, or through support@pulshealth.com. Deleting a record in Health Connect also deletes it on a connected server |
| Independent security review | No |

| Data type | Collected | Shared | Optional | Purpose | What it is |
|---|---|---|---|---|---|
| Health info | Yes | No | Yes | App functionality | Vitals, body measurements, sleep, nutrition |
| Fitness info | Yes | No | Yes | App functionality | Steps, workouts and other activity |
| Precise location | Yes | No | Yes | App functionality | Maps of past workouts, if the person allows them |
| User IDs | Yes | No | Yes | App functionality | The user ID from the server's pairing code |
| Name | Yes | No | Yes | App functionality, account management | Typed into Profile and switched on for a server, to join a business, to make a request, or for an account |
| Email address | Yes | No | Yes | App functionality, account management | The same |
| Other info | Yes | No | Yes | App functionality | Date of birth and biological sex, the same |
| Device or other IDs | Yes | No | Yes | App functionality | A random ID the app makes for itself |
| Other user-generated content | Yes | No | Yes | App functionality | The title and message of a request the person makes |
| App interactions | Yes | No | Yes | App functionality | For a business the person joined: when the app last sent, and how many records of each type |

Everything else: not collected. None is "processed ephemerally". Optional is right
because Explore and Export work without a server. "Shared: No" rests on Google's
exception for a transfer the person starts themselves after a clear in-app
explanation, so that explanation has to be in the app. This matters most for
requests: what a person agrees to give a business or an organizer reaches a third
party. The review page before sending names the recipient and every type.

The profile and the summaries people can sync are in the combined branch (#560). Summaries are Health info or Fitness info, like the readings.

Not collected, so not declared: **photos and videos**, because the camera picture of
a QR code is read on the phone and neither kept nor sent; **diagnostics**, because
the activity report leaves the phone only when the person shares it to someone they
pick, and holds times, counts and errors.

## The screen before Health Connect's question

Google requires it in the app, right before the permission sheet, with a button
the person taps. The app has it as the last of four pages at first start, and as a
sheet before every later question. Its words, with #579:

```
PulsHealth reads the health data you choose from Health Connect to show it to you, export it, and send it to the servers you connect and the people whose request you accept.

If you allow it, this also happens in the background, while the app is closed.
```

Below that it lists the types. Buttons: **Continue**, which opens Android's
question, and **Privacy Policy**. Closing the sheet is a no.

## Other answers

| Section | Answer |
|---|---|
| Ads | No |
| Advertising ID | Not used |
| Target age | 18 and over. The policy says the app is not for children |
| Content rating | Category: utility or other. No violence, sexual content, language, gambling or drugs. People cannot talk to each other in the app; a request carries one short message, shared as a link outside it. Location is not shared with other users. No digital purchases in the first version |
| Government app, financial features, news | No |
| Health | See [health-declaration.md](health-declaration.md) |
| Foreground service | None declared. Check the merged manifest |

## Sign-in details for reviewers

Explore and Export need no sign-in. Sync needs a server, and requests on the
PulsHealth server need an account there, so reviewers get both with made-up data, as for the App Store
([review-backend.md](../appstore/review-backend.md)). **It has to be set up, and
that needs the maintainer's yes.** The pairing link goes into Play Console, never
into this repository.

```
PulsHealth shows the user's own Health Connect data, exports it to files, and syncs it to a server the user chooses. It only reads Health Connect.

Explore and Export work without a server or sign-in. An account is needed only for the PulsHealth server and for requests collected on it:
1. Open the app and tap Continue on the four introduction pages. After the last one, Android asks which types to allow. Allow a few, such as Steps.
2. Open Explore and tap a type to see its chart.
3. Open Export, tap Raw Samples, choose a type, and tap Create Export.
If the phone has no health data, add an entry in any app that writes to Health Connect, then open Explore again.

To try sync, use this test server (made-up data only):
1. Open this link on the phone: [PAIRING LINK]
2. Tap Continue and allow access.
3. Tap Sync Now. The page shows how many records were sent.

To try a request for data on the PulsHealth server, sign in with this account (made-up data only): [EMAIL] / [PASSWORD]. Then open this link on the phone: [REQUEST LINK]

Background access, data older than 30 days and workout maps are separate, optional permissions. The camera is used only to scan a QR code, and notifications only to remind the user when a server stops getting data.

Everything is free in this version. The Pro page shows plans that are not on sale yet; nothing can be charged.
```

Check every button name against the final build.
