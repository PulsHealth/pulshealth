# Google Play: submission drafts

**Status: drafts. Nothing is submitted and no Play Console account exists yet.**
The app is in `android/` (draft #560) and is not released. Every text here
describes the planned first release, so check it against the build that is
uploaded.

| File | What |
|---|---|
| [listing.md](listing.md) | Name, texts, pictures, category: a copy of the App Store listing, with every difference |
| [health-declaration.md](health-declaration.md) | The Health apps form, with a reason for each permission |
| [data-safety.md](data-safety.md) | The Data safety form and the other App content answers |
| [memberships.md](memberships.md) | Plans, free period, product setup |

The privacy text is in [`docs/privacy-policy.md`](../privacy-policy.md),
"PulsHealth for Android".

## Two choices, open until submission

Both are working assumptions, not decisions by the maintainer.

1. **The first version leaves out cycle tracking, sexual activity, symptoms and
   alcohol.** They come in an update. Google looks harder at these groups and
   names a "bulk list of permissions" as a reason for refusal.
2. **The store version connects only to `https://` servers, also at home.** Google
   asks for health data to be sent with modern cryptography, and only an
   https-only app can answer "encrypted in transit" with Yes.

## In order

1. The company exists and has its D-U-N-S number. Open the account as an
   **organization**: Google requires that for health apps. The name and address
   must match the D-U-N-S record exactly.
2. Verify the public email and phone. Declare trader status when asked.
3. The package name is `com.pulshealth.app`, decided by the maintainer. It can never
   change after the first upload.
4. Create the app: name, English (United States), app, free. A free app can sell
   plans later, but can never become a paid download.
5. Upload the signed bundle to internal testing. Add the signing fingerprint
   from Play Console to the websites' `assetlinks.json`, so links open the app.
6. Compare the permissions in the uploaded bundle with
   [health-declaration.md](health-declaration.md). They must be the same list.
7. Publish the server release that accepts Android data, and the website with the
   new privacy policy. The account deletion page has to explain itself to someone who
   is not signed in. Google reads the live policy.
8. Set up the review server and put its pairing link in "Sign-in details"
   ([data-safety.md](data-safety.md#sign-in-details-for-reviewers)).
9. Fill in every form from these files. Turn on managed publishing, so that an
   approval does not release the app by itself.
10. The maintainer says yes, then send for review.

Google publishes no review time for Health Connect access. Plan for weeks and at
least one round of questions.

## What the review will probably question

| Question | Answer |
|---|---|
| Why so many types? | The app's purpose is to show and keep a person's own health record. Every type has a page of its own in Explore, and the person picks each one. Reasons per type are in the declaration. |
| Which approved use is this? | Fitness and wellness: the person monitors and analyzes their own activity, sleep, nutrition and measurements. Never describe the app as only an export tool or a data pipe. Google's list does not mention export. The description opens with export and sync, like the App Store's; if review objects, move "Explore what you have" to the top. |
| Who receives the data? | The servers the person connects, and the people or businesses whose request they accept, each named on a page before anything is sent. The developer receives health data only through the PulsHealth server, which needs an account, or a request collected on it. It is not sold, and not used for ads, credit, insurance or employment. |
| Does the app run health research? | No. A study can invite people with a link, and is responsible for its own ethics approval. The app shows the study's consent text first and lists no studies. |
| How do people delete an account? | Settings → Delete account, or the same page on the website. |
| Why background access? | A chosen server stays up to date without opening the app. It is asked for separately and the app works without it. |
| Why more than 30 days? | Trends over months and years, and a full export. Asked for separately. |
| Is it a medical device? | No. The description says so in Google's words, and the app gives no diagnosis or advice. |
| The reviewer sees an empty app | Android counts steps by itself once an app may read them, so a phone in use has something to show. The notes say how to add a reading. |
| Plans are shown but cannot be bought | The Pro page says that everything is included and nothing is charged. No rule found forbids this, but no page allows it either. If it is refused, hide the prices until the plans are on sale. |

If access is refused for some types, take those permissions out of the build,
resubmit, and ask again in a later version. Do not answer with a longer version
of the same reason.

## Rules this is based on

Read on 2026-12-25, some as copies up to two weeks old. Check them again on the
day of submission.

- [Health permissions: guidance and FAQ](https://support.google.com/googleplay/android-developer/answer/12991134?hl=en)
- [Health content and services](https://support.google.com/googleplay/android-developer/answer/16679511?hl=en)
- [Permissions policy, Health Connect section](https://support.google.com/googleplay/android-developer/answer/9888170)
- [Publishing a Health Connect app](https://developer.android.com/health-and-fitness/health-connect/publish)
- [Health apps form](https://support.google.com/googleplay/android-developer/answer/14738291)
- [Data safety form](https://support.google.com/googleplay/android-developer/answer/10787469?hl=en)
- [User data policy](https://support.google.com/googleplay/android-developer/answer/10144311)
- [Store listing advice](https://support.google.com/googleplay/android-developer/answer/13393723?hl=en) and [pictures](https://support.google.com/googleplay/android-developer/answer/9866151?hl=en-GB)
- [Subscriptions](https://support.google.com/googleplay/android-developer/answer/9900533?hl=en) and [payments](https://support.google.com/googleplay/android-developer/answer/9858738?hl=en)
- [Account type](https://support.google.com/googleplay/android-developer/answer/13634885) and [account details shown in public](https://support.google.com/googleplay/android-developer/answer/13628312?hl=en)
