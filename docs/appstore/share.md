# PulsHealth Share: App Store record

Everything for the App Store Connect record of **PulsHealth Share**
(`PulsHealth/Share/`, bundle ID `com.pulsHealth.PulsHealthShare`), the app for
people whom a coach, a team, a business or a study invited. A record of its own
next to [PulsHealth's](listing.md), prepared for 1.0 (1). Nothing here has been
submitted. Counts in brackets are the text's length and Apple's limit.

## Listing

**Name** `[16/30]`

```
PulsHealth Share
```

**Subtitle** `[29/30]`

```
Automatic health data sharing
```

**Promotional text** `[146/170]`

```
Share your Apple Health data automatically with a coach, study, team or business. Join with a code, see exactly what you share, and leave anytime.
```

**Description**

```
Share your Apple Health data automatically with the coach, study, team or business that invited you.

JOIN WITH A CODE
Type it, scan the QR code or tap the link. You see who is asking and exactly what you share before anything is sent. Switch off what’s optional.

IT SENDS BY ITSELF
New data goes straight from your iPhone to their server. The app shows that it arrives, and reminds you if it stops.

MESSAGES AND SURVEYS
Read their messages and answer their questions in one inbox: how a workout felt, a weekly check-in, a measurement.

ALWAYS YOUR CHOICE
Pause or leave anytime. Your health data and answers never pass through PulsHealth.

No account. No ads. No tracking. Open source.

PulsHealth Share gives no medical advice. In an emergency, call your local emergency number.

Collect data from others: pulshealth.com/collect-data
Privacy: pulshealth.com/privacy
```

**Keywords** `[96/100]`

```
coach,client,trainer,healthkit,sync,team,training,survey,research,study,workout,wellness,fitness
```

**What's New**: not asked for a first version.

| Field | Value |
|---|---|
| Support URL | `https://pulshealth.com/support` |
| Marketing URL | `https://pulshealth.com` |
| Privacy Policy URL | `https://pulshealth.com/privacy` |
| Category | Health & Fitness. No second one: Medical would promise what the app does not do |
| Price | Free, no in-app purchase |
| Availability | All territories |
| Release | Manual |
| Devices | iPhone, iOS 17 and later |
| Encryption | `ITSAppUsesNonExemptEncryption = false`: only HTTPS through iOS |
| Sign in | None. No account exists in the app, so the account deletion rule (5.1.1(v)) has nothing to apply to; Leave stops the connection |

## Age rating

None or No to every question, with these two worth a word:

- **Messaging and Chat: No.** Apple means users who "directly communicate with
  one another". Here an approved business writes to the people it invited, and
  they cannot reply or see each other.
- **Medical or Treatment Information, Health or Wellness Topics: No.** The app
  itself holds neither. Messages and questions come from the business. If App
  Review sees it otherwise, answer Infrequent for the first and Yes for the
  second, as PulsHealth does.

## App Privacy

Declare the same eleven data types as [PulsHealth](listing.md#app-privacy--data-linked-to-you),
all linked, for App Functionality only, never for tracking. The manifest
(`PulsHealth/Share/PrivacyInfo.xcprivacy`) lists them too.

What reaches PulsHealth is less: the name and email, or the code, that the person types, an ID,
which types they share, and when and how much was sent. Readings and survey
answers go to the business's own server. They are declared all the same, because
the business can be seen as a partner that collects through the app, and a label
that says too much is better than one that says too little. Survey answers are
Other User Content.

## Review notes

Sign-in required: **No**. Before pasting, replace the placeholder with the code of
an invitation **for everyone** (8 characters), so that it works more than once.
The sample business needs the following, all made up:

- a plan with surveys, a name as the identity, a few types with one optional;
- a server that has the collection's key, with the connection test passed;
- one message, one survey with an open round, one request for more data.

```
WHAT THIS APP IS

PulsHealth Share is for people invited by a coach, a team or a study to share Apple Health data with them. It is one app for all of them and for the public: anyone with an invitation can use it, and any business or study can apply at pulshealth.com/business. It is not made for one company.

It differs from our app PulsHealth, which is a tool for exploring, exporting and syncing your own data to your own server. PulsHealth Share has none of that. It has what a person who shares with a business needs: the invitation, the state of the connection, messages, and surveys.

HOW TO TRY IT (about 3 minutes, no account)

1. Open the app and enter the code <<<REVIEW_CODE>>>. The business and its data are made up.
2. The app shows who asks, for what, and where it goes. Tap Continue and type any name and email address.
3. Answer the notification question and the Health sheet. Any answer works.
4. The Sharing tab shows the connection. The Inbox tab shows a message, a survey and a request for more data. Answer the survey and tap Send. "Log anytime", if the business has one, opens a short form; a question can also come after a workout.
5. "What you share" has Pause, the optional types, and Leave.

On a device with no Health data, add a Weight entry in Apple Health and pull down on the Sharing tab.

WHERE DATA GOES (5.1.1, 5.1.3)

- Readings and survey answers go from the iPhone straight to the server of the business or study, over HTTPS. We never receive them.
- We receive the name and email, or the code, the person types, which types they share, and when and how much was sent, to show the business that the connection works.
- Nothing is sent before the person has seen the full list and tapped Continue. They can pause, switch types off and leave at any time.
- HealthKit is read only. Data is not used for advertising, marketing or data mining, and is not sold.
- We approve every business and study by hand. A study must state its ethics approval and show its consent form before anyone can join.

COST

The app is free and has no purchases. It mentions no plan or price. "Collect data from others" on the first screen opens a page for coaches and studies that names no price and sells nothing.

NOTIFICATIONS

Local only: when the business sent something, when there is a question to answer, or when data stopped arriving. A question that takes one tap can be answered on the notification itself, if the business allows that. Joining works without them.

CAMERA

Reads an invitation's QR code. No picture is kept or sent.

BACKGROUND

HealthKit background delivery and "processing" send new readings.
```

## What App Review may object to

- **4.3, two versions of one app.** The notes answer it: another audience and
  another job, one app for all businesses and never one for each. Don't call it a
  smaller version or a subset of PulsHealth, in the listing or in a reply.
- **4.2, too little in it.** The survey and the message must be there when the
  reviewer joins.
- **5.1.1(ix), an individual developer account.** Apple prefers a company for apps
  that handle sensitive data. If that is the objection, the answer is to move the
  account to the company, not to argue.
- **Only for certain businesses.** Apple sends apps made for one company to Apple
  Business Manager. This one is open to any business and to the public.

## Before a submission

1. The website's side is live: short codes, messages, surveys, requests
   (`docs/business.md`), the privacy policy with "PulsHealth Share", and
   `pulshealth.com/collect-data/`, which the app and the description link to. That
   page must never show a price: outside the United States an app and its listing
   may not lead to other ways to pay (3.1.1).
2. Make the sample business, and join it once with the build that goes to Apple.
3. Create the App ID with HealthKit, background delivery and associated domains,
   and the record.
4. Select the scheme `PulsHealthShare`, archive, and note commit, version and
   build in the [Release record](README.md#release-record).
5. Screenshots: five cards, iPhone 6.9 inch only (the app is not made for iPad), from
   a simulator with `-PulsPreviewBusiness YES`, a made-up gym.
6. Release by hand. Then, on the live viewer, set `WEB_SHARE_APP_URL` (the App
   Store address), `WEB_SHARE_APP_ID` (`TEAMID.bundle.id`) and `WEB_APP_INVITES` (the
   code of the invitation in PulsHealth's own review notes, which has to go on
   opening PulsHealth), and restart it. From then on invitations open this app.
