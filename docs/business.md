# PulsHealth for businesses

A business, study or team invites people to share Apple Health data with **the
business's own server**. Readings go from each iPhone straight there. The
viewer (`web/`) holds only the connection: who joined, what they agreed to,
which data types arrive, and when a phone last sent and how much. It also
passes on the business's messages, surveys and requests for more data. Answers
to a survey go to the business's server, like readings.

It is part of the web viewer, off unless the operator turns it on
(`WEB_BUSINESS=true`, accounts mode only). Off, every page and call below is a
404. **Businesses are approved by hand from a waitlist.** The PulsHealth iPhone app
joins a collection from version 2.7. The section
[For the iPhone app](#for-the-iphone-app) is what an app has to do.

A business without a page for its privacy notice can give the text instead.
The viewer then shows it at `/business/notice/<id>` and `privacyUrl` is that
address, so the app needs nothing new.

## Try it

```bash
scripts/business-demo.sh
```

Needs only Docker. It starts a throwaway copy with a gym, a sleep study and a
waitlist entry to approve, prints the addresses and the password, and deletes
everything on Ctrl+C.

## How it works

1. Someone joins the waitlist at `/business/waitlist`. That stores an email
   address, a name, a rough number of people and a note, and creates nothing.
2. An administrator approves on `/admin/businesses`, choosing the verified name
   and the plan: **Solo** covers 10 people,
   **Team** 50, **Organization** any number. The
   business gets an invitation to set a password. It uses its plan free, unless
   the administrator chose that it pays ([Payments](#payments)).
3. The business accepts the terms with a code sent to its email address, then
   makes a collection: which data types, how often, how far back, its server.
4. It puts the collection's key on its server, tests the connection, and sends
   people links: one for each person, or one for everyone.
5. People join in the app. The business sees who is connected and who needs
   help, on its pages, through the API and by webhook.

What a collection asks for cannot be changed once someone has joined, because it
is what they agreed to. It can only grow: the business asks for more, each person
says yes or no, and what is added is always optional. Ending a plan closes the pages and the API; each phone is
told, and goes on within its person's own limits.

## The pages

Someone signed in to a business lands on `/business/home`: how many people are
connected, who needs help, and what happened lately, across every open
collection. People, collections, developers and settings sit beside it.

- **Team.** The owner, whose account was made at approval, adds up to 20
  teammates in Settings and sends each a link that works once, for 7 days.
  They can do everything except change the team. Removing one deletes their
  account.
- **Email alerts.** At most once a day, an email to the business when somebody
  has newly needed help since the last one. It gives numbers, never a name.
  Settings turns it off.
- **Reminders.** An ongoing collection's Setup page says when a phone reminds its
  person that their data stopped: after 7 days and once, unless changed, or
  never. It can change at any time. The iPhone does it, so the business sees
  when one is due, not whether it was shown.
- **Invite codes.** Every link ends in a code that can also be typed: 8
  characters for the link for everyone, 12 for a personal one. Case and dashes
  do not matter, O reads as 0, and I and L as 1. Wrong codes are limited per
  address.
- **Who people are.** For each collection the business chooses what the app
  asks for: name and email, name, email, or a participant code (Organization).
  After someone has joined it can still change for whoever joins next, except
  to or from codes. A typed email is not checked.
- **Approve each person first.** A switch on the Invite page, off at first, for
  people who join by the link for everyone. They wait, and their phone gets no
  token for the business's server, until someone approves them on Home or
  People, or through the API. Turning them down works like removing them. The
  daily email counts them too.
- **Show in PulsHealth Share.** On the Invite page, off at first: the first
  screen of PulsHealth Share can list a collection, either for anyone to join by
  its link for everyone, or for people who need a code from the business. The
  list holds the business's name, logo and privacy notice, the collection's title
  and its data types. A collection with participant codes, or that takes one
  delivery, can only be listed as needing a code.
- **Messages.** Text to everyone in a collection or to some people. No replies.
  A message can be removed, and is deleted after a year.
- **Surveys.** Team and Organization only. Questions are a scale, a number, a
  text, a choice, or yes or no. A survey is asked once, every day, week or
  month, or when someone joins. The page shows who answered and when, never what they
  answered, and can remind those who have not.
- **After something happens.** A survey can also be asked after a workout, a
  short night, days without a workout or a new reading, or be a card people fill
  in whenever they like. The iPhone notices it, so only data the collection asks
  for can set one off, and not a type that arrives all day. When the first
  question takes one tap (yes or no, or one of at most 4 choices) and the others
  are optional, the business may allow answering on the lock screen. PulsHealth
  does not learn that one was asked or answered, so its page shows no names.
- **Ask for more data.** On an open, ongoing collection, one request at a time.
- **Contact.** `/business/contact` emails the operator and stores nothing.

## The business's server

The [PulsHealth server](../server/README.md) needs one line in `.env`:

```
PULS_COLLECTION_KEYS=pck_…
```

Several keys are separated by commas: for several collections, or while one is
being replaced. Any other receiver of the [sync protocol](protocol/README.md)
checks each request itself. A phone sends

```
X-User-ID: <the person's UUID>
Authorization: Bearer pcm_<base64url(HMAC-SHA256(key, lowercase UUID))>
```

with no padding, where the HMAC's key is the whole text of the collection key,
`pck_` included. A test vector:

| | |
|---|---|
| Key | `pck_` followed by 43 times `A` |
| `X-User-ID` | `5ea4d000-0000-4000-8000-000000000001` |
| Token | `pcm_aZgYdOJg0mU30fY4RyzJNypYnU0Ga9GblguYxNw8etQ` |

The IDs of samples and workouts are not HealthKit's: the app makes them from
HealthKit's ID and the person's UUID (`SyncBatch.withIDs`). They stay the same
every time a reading is sent again or deleted, and are different in every
collection. So a server that already has this iPhone's data under another user
keeps both, and two businesses cannot compare IDs to find the same person.

A token works for one person only, and the server keeps no list. Replacing the
key on the collection's page cuts off the old one: phones get their new token
at their next check-in, so keep both keys until they have.

### Answers to a survey

A phone sends them to the business's server with the same two headers as
readings: `POST /v1/surveys`

```json
{ "id": "<UUID made once for this round's answers>", "survey": "<survey id>", "title": "Weekly reflection",
  "round": "2026-12-18", "person": "Rosa Klein", "answeredAt": 1797857280000,
  "answers": [{ "id": "q1", "text": "How hard did training feel this week?", "kind": "scale", "value": 7 },
              { "id": "q4", "text": "How did you sleep?", "kind": "choice", "value": ["Well"] }] }
```

`value` is a number for `scale` and `number`, text for `text`, true or false for
`yesno`, and a list of texts for `choice`. A skipped question is left out.
`person` is the name or code the person joined with. Answer 200 with
`{"stored": true}`. The same user, survey and round sent again replaces the
earlier answers. A server that takes them names `surveys` in the `features` of
`GET /v1/capabilities`; the website checks that before it lets a survey start.

A survey asked after something happened has a `round` of `event-<UUID>`, one the
person logged `log-<UUID>`, and both may say what it is about. All but `kind` may
be missing; `id` is the workout's, as this server has it:

```json
{ "round": "event-5b0c…", "about": { "kind": "workout", "start": 1797850000000, "end": 1797853600000, "id": "<UUID>", "name": "running" } }
```

`kind` is `workout`, `shortSleep`, `noWorkout`, `reading` or `anytime`. A server
that takes these also names `surveyEvents`, which is checked in the same way.

The PulsHealth server keeps them in `survey_answers`. The view `survey_results`
has one row for each answer, and Grafana's **Survey answers** dashboard shows it.

The API and webhooks are documented on the viewer at `/business/docs`
(`web/app/business/docs/page.tsx`).

## Members with Android

PulsHealth for Android joins by the same links. It uploads Health Connect records to
`POST /v1/records` on the business's server (`docs/protocol/records.md`), with the
person's `X-User-ID` and the collection's key, so the server must have that address.
Record IDs are made anew for each business, as on the iPhone. An item that Android has
nothing for is named in `unavailable`. Messages and surveys need PulsHealth Share.

## For the iPhone app

Base address: the host of the invitation link. JSON in and out, times in
milliseconds since 1970, errors as `{"error": code, "message": text for a person}`.
`web/scripts/pretend-iphone.mjs` is a complete client.

An invitation link is `https://<viewer>/join/<code>`; the page also opens
`puls://join?code=<code>&host=<viewer host>`. An app must accept only a host it
trusts, because the page's verified name and logo come from there.

**Who can be joined:** `GET /v1/open`, without a token and the same for everyone:

```json
{ "open": [{ "code": "7KQ2M4XY", "business": { "name": "Northside Strength", "verified": true, "logoUrl": null, "privacyUrl": "https://…" },
             "title": "Share your training with your coach", "detail": "Workouts, body weight and steps" }] }
```

At most 50, by name, up to a minute old. `code` opens like a typed one; without
it, people need a code from the business, which is never in the answer. `detail`
has at most 60 characters. A collection whose plan has no place left is not
listed for anyone to join.

**Read it:** `GET /v1/join/{code}`

```json
{
  "business": { "name": "Northside Strength", "verified": true, "logoUrl": null, "privacyUrl": "https://…" },
  "collection": {
    "id": "col_…", "title": "Share your training with your coach",
    "items": [{ "key": "HKWorkoutTypeIdentifier", "name": "Workouts", "detail": "With heart rate and splits", "optional": false },
              { "key": "routes", "name": "Workout routes", "detail": "GPS maps", "optional": true }],
    "types": ["HKWorkoutTypeIdentifier"], "daily": ["HKQuantityTypeIdentifierStepCount"], "workouts": ["enhanced"],
    "cadence": "ongoing", "history": "12m", "historyStart": 1766361600000, "endsAt": null, "ethicsRef": null, "server": "sync.example.com",
    "reminders": { "afterDays": 7, "repeatDays": null }
  },
  "known": "name", "asksName": true, "asksEmail": true, "code": null, "covered": true, "consentText": null, "consentVersion": "9f2c…"
}
```

`types`, `daily`, `aggregates` and `workouts` mean what they do in a setup link. An
item's `key` is a type for its readings as recorded, `daily:<type>` for its usual
value a day, `aggregate:<type>:<function>:<period>` for any other one, or `routes`.
An app that does not know a key reports it as `unavailable`. `cadence` is
`ongoing` or `once`. `known` is `name` or `code` (ask for the participant code,
unless `code` is filled in). With `name`, `asksName` and `asksEmail` say which
fields to show, and every one shown must be filled in; an app that does not know
them asks for "name or email" in one line. `covered` says whether
the business's plan still has a place: a covered person shares everything asked
for, past the free plan's limits, **for this connection only**. Anyone else
joins within their own limits.

**Join:** `POST /v1/join/{code}`

```json
{ "installId": "<UUID made once for this connection>", "consentVersion": "9f2c…", "adult": true,
  "name": "Rosa Klein", "email": "rosa@example.com",
  "selection": ["HKWorkoutTypeIdentifier", "daily:HKQuantityTypeIdentifierStepCount"] }
```

Send `name` and `email` only when asked for. A missing `email` is accepted, for
apps that do not know the field; one that cannot be an address gets a 400 whose
`message` is for the person. Nobody checks that it is theirs, and no answer
sends it back.

`selection` is every item's `key` that the person left on. When this iPhone is too
old to have an item, name it in `"unavailable": ["…"]` instead, required or not:
the person joins without it, and the business sees "Not available on this
iPhone". At least one item must be left. The answer (201) is
the invitation again plus `memberToken` and the connection below. If the answer
is lost, send the same request with the same `installId`: it returns the same
person. Keep the `memberToken` in the Keychain.

**The connection:** `GET /v1/connection` with `Authorization: Bearer <memberToken>`

```json
{ "status": "active", "waiting": false, "sending": true, "pausedBy": null, "covered": true, "selection": ["…"], "agreed": ["…"],
  "historyStart": 1766361600000, "endsAt": null, "reminders": { "afterDays": 7, "repeatDays": null },
  "inboxAt": 1797857280000,
  "server": { "url": "https://sync.example.com", "user": "<X-User-ID>", "token": "pcm_…" } }
```

**Waiting for approval:** a business can choose to approve each person who joins
by its one link for everyone. Until it does, `waiting` is true, `status` is
`asked`, `sending` is false, `server.token` is empty and `covered` is false,
which says nothing about the plan yet. `pausedBy` stays null, because a pause
would skip the readings of that time. Keep checking in; once `waiting` is false,
send everything from `historyStart`. Turned down is 410 `closed`. The inbox is
empty meanwhile, pausing has no effect, and leaving works. A personal link or a
participant code never waits.

Ask before sending, at most once a minute, so that a pause or a removal is heard
before the next reading goes. Without an answer, go on.
PulsHealth Share also asks every 15 seconds while it is open on the screen, so that a
message shows up without reopening it.

Send readings to `server` with the sync protocol, only while `sending` is true,
only what `selection` names, and nothing recorded before `historyStart`.

**Remind the person:** `reminders` says when the phone itself tells its person
that their data stopped: `afterDays` after it last sent to the business's
server or checked in here, so that a failing server reminds nobody, then every
`repeatDays`, or once when that is null. `null` means the business turned them
off; an older viewer leaves the field out, and the app uses its own default. It
can change at any check-in. The person can always turn reminders off, and
nothing here turns them back on.

**Turn an optional item off or on:** `POST /v1/connection/selection` with the full
list, `{"selection": ["…"]}`. The answer is the connection. It must keep every
required item, and stay within `agreed`, which is what the person chose when they
joined or accepted since. Anything else needs a new invitation: one left off at
first, or an unavailable one after an iOS update.

**Check in:** `POST /v1/connection` after a sync, and about once a day when
there was nothing to send. The answer is the connection, which may have changed.

```json
{ "id": "<new UUID; the same one when retrying>",
  "types": [{ "type": "HKWorkoutTypeIdentifier", "records": 2, "bytes": 48211, "lastSent": 1797857280000 },
            { "type": "HKQuantityTypeIdentifierBodyMass", "empty": true }],
  "appVersion": "2.8", "iosVersion": "27.0", "backgroundRefresh": true, "readableSince": null, "serverError": null, "finished": false }
```

- Count only what the business's server acknowledged since the last check-in, and
  each reading, day and route once, however often it is sent.
- `empty: true` means a query for the type returned nothing **at all**, not only
  nothing new. A type that used to have readings then shows as probably off.
- `readableSince` is the earliest date iOS lets the app read, when it is limited.
- `appVersion` is the app's own version. PulsHealth Share puts its name first,
  `Share 1.0`, so that a help link opens the app the person joined in.
- `serverError` is `unauthorized`, `unreachable` or `error`.
- `finished: true` ends a `once` collection.
- Report no `empty` for an item that is turned off.
- An unknown field is refused, so a reading can never be stored here by mistake.

**The inbox:** `inboxAt` in the connection changes whenever a message, a survey or
a request for more data is added, changed or withdrawn; null means there is
nothing. When it differs from the last one seen, ask
`GET /v1/connection/inbox`:

```json
{ "inboxAt": 1797857280000,
  "messages": [{ "id": "<uuid>", "text": "New plan from Monday.", "sentAt": 1797857280000 }],
  "request": { "id": "<uuid>", "note": "Your sleep helps me plan your rest days.",
    "items": [{ "key": "HKCategoryTypeIdentifierSleepAnalysis", "name": "Sleep", "detail": "Each reading", "optional": true }],
    "types": ["HKCategoryTypeIdentifierSleepAnalysis"], "daily": [], "workouts": [] },
  "surveys": [{ "id": "<uuid>", "title": "Weekly reflection", "repeats": "Every Friday", "remindedAt": null,
    "questions": [{ "id": "q1", "kind": "scale", "text": "How hard did training feel this week?", "required": true,
                    "min": 1, "max": 10, "minLabel": "very easy", "maxLabel": "all I had" }],
    "rounds": [{ "round": "2026-12-18", "opens": "2026-12-18T17:00", "due": "2026-12-20", "answeredAt": null }] }] }
```

- `messages` are newest first, at most 100, from after the person joined.
- `request` is null when nothing is asked. `workouts` is `["enhanced"]` when
  workouts are asked for with their details.
- A question's `kind` is `scale`, `number`, `text`, `choice` or `yesno`. Skip a
  survey with a kind the app does not know, and say that it needs an update.
- `rounds` holds the answered ones of the last 90 days, the open ones and those
  of the next 60. A repeating survey starts with the day the person joined.
  `opens` and `due` are wall-clock times for the phone's own
  zone; a round is open until the end of the day `due`. The phone can set its
  notifications ahead from this list. Fetch it at least once a week.
- A survey with `when` has no `rounds`: the phone notices the moment itself, asks
  until the end of the next day, and names the round. `when` is
  `{"kind": "workout"}`, `{"kind": "shortSleep", "hours": 6}`,
  `{"kind": "noWorkout", "days": 5}`, `{"kind": "reading", "type": "HK…"}` or
  `{"kind": "anytime"}`. `workout` and `noWorkout` may also have `minutes` (only
  workouts at least this long) and `activities` (only these, by the names workouts
  are sent with). `lockScreen` says whether its first question may be shown
  and answered on the lock screen.
- A `remindedAt` newer than the last one shown means: remind the person once.

**Answer a request:** `POST /v1/connection/request` with
`{"id": "<request id>", "accept": true, "selection": ["<key>"]}`. The answer is the
connection, with `selection` and `agreed` grown. History for the new types starts
at `historyStart`. 410 `closed` means the business withdrew it.

**After answering a survey** on the business's server:
`POST /v1/connection/surveys/<survey id>/done` with
`{"round": "2026-12-18", "answeredAt": 1797857280000}`. Any other field is refused,
so an answer can never be stored here. Not for a survey with `when`: that would say
what happened to the person.

`POST /v1/connection/pause`, `/resume` and `/leave` do what the person taps.
Leaving works even after the plan ended. Whoever paused resumes: neither the business nor the person can undo the other's
pause.

| Answer | What the app does |
|---|---|
| 409 `changed` | The invitation changed. Read it again and ask again. |
| 410 `used` | A personal link that someone used. Ask the business for another. |
| 404 `unknown_code` | The participant code is not on the list. |
| 410 `closed` | Stop sending. The business removed the person or closed the collection. |
| 409 `not_agreed` | The person did not choose this item when they joined. |
| 410 `ended` | The business's plan ended. Keep the connection, within the person's own limits. For 30 days the answer also has `connection`, as above: use its `server` from then on, since the key may have been replaced while the phone was away. After that there is none; keep the last one. |
| 429, 503 | Wait for `Retry-After`, then try again. |

## Payments

Off unless `WEB_STRIPE_KEY` is set, and **for now in Stripe's test mode only**: a
live key is refused until `LIVE_PAYMENTS` in `web/lib/business/stripe.ts` is
turned on. Every business is free unless an administrator chooses **Pays for its
plan** on `/admin/businesses`, at approval or later.

- **Before paying**, a business can sign, make its collection and connect its
  server. Nobody can join until it chose a plan in Settings → Plan and paid on
  Stripe's page, monthly or for a year at the price of ten months. Only the owner
  can pay.
- **Changing** happens on Stripe's pages: a bigger plan starts at once for the
  difference, a smaller one at the next renewal, and cancelling leaves the time
  that was paid for.
- **A failed payment** leaves 30 days from the first failure, whatever Stripe
  does with the subscription meanwhile. Then the plan ends like any other, and
  paying again opens it again.
- **A free business asked to pay** keeps its plan for 30 days to choose one.
- **A deleted business** has its subscription cancelled within about an hour.
- People who join are never told about a plan, a price or a payment.

Stripe is the only judge of a subscription. An event, a return from one of its
pages and a daily check all make the viewer ask Stripe and store the answer in
`business.billing` (`049_business_billing.sql`): the customer and subscription
number, plan, price, dates and whether paying works. Card details are typed on
Stripe's pages and never reach this server.

**Try it without an account:** `scripts/business-demo.sh` has a stand-in for
Stripe. With `WEB_STRIPE_KEY=sk_test_…` before it, it uses the test mode of that
account.

**Set it up** on a server (Stripe's test mode needs no activated account):

```bash
# Makes the products, prices, portal settings and webhook, and prints the
# webhook's secret. Run it again after changing a price in web/lib/business/plans.ts.
docker run --rm -e WEB_STRIPE_KEY=sk_test_… -v "$PWD/web:/web:ro" node:24-alpine \
  node /web/scripts/stripe-setup.mjs https://<viewer>
```

Then set `WEB_STRIPE_KEY` and `WEB_STRIPE_WEBHOOK_SECRET` in `server/.env`. In
Stripe's own settings, let it email customers about failed payments and cancel a
subscription when its retries are used up.

**Before real payments:** the seller exists and its Stripe account is activated;
`terms.ts` names it and says what a plan costs, how it renews, how to cancel and
what happens after a failed payment (every business then signs again); the
privacy policy no longer says that paid plans are not open; then `LIVE_PAYMENTS`,
the live key and the setup above with it. Customers of test mode are ignored
from then on.

**Sales tax** is not collected. Stripe can be the seller instead and handle it for
a fee ([Managed Payments](https://docs.stripe.com/payments/managed-payments)). It is
turned off for these payments even where the account has it on, because it does not
allow every invoice that changing a plan in the middle of a period makes; decide
this before real payments.

## A made-up business to try

For trying the apps against a real viewer, and for App Review:
`web/scripts/sample-business.mjs` makes "Sample Studio", with one collection for
PulsHealth (it asks for a name) and one for PulsHealth Share (a name and an
email, a survey, a daily check-in, a question after each workout that the lock
screen can answer, a card to log pain, and seconds after joining a message and a
request for sleep, which the invitation leaves out). Both links work for any number of
people, without approval. Its server is a second, small copy of the stack, so
nothing a stranger sends lands beside real data:

```bash
# On the viewer's server, in server/. The script prints SQL and changes nothing itself.
sample() { docker run --rm --env-file .env -v "$PWD/../web:/web:ro" node:24-alpine node /web/scripts/sample-business.mjs "$@"; }

# 1. The test server: its own project, volume and .env (other passwords than the stack's).
cp .env.example .env.sample    # then fill it in, and set PULS_INVITATIONS=false
sample key >> .env.sample
docker compose -p puls-sample --env-file .env.sample -f docker-compose.yml -f compose.sample.yml up -d ingest
# 2. Give 127.0.0.1:8090 a public https address, then the business. The links are printed.
sample create --server https://<test server> --url https://<viewer> | docker compose exec -T db psql -U postgres
# 3. A sign-in link for it. --email is the address the script printed.
make -C .. web-invite ARGS='--user 5a3b1e00-0000-4000-8000-000000000001 --email sample-studio@example.com'
```

Open each collection's Setup page and test the connection. After a change of the
terms or of the script, run step 2 again: it signs the current version, updates
what is asked, and keeps the links and
everyone who joined. When done:

```bash
sample remove | docker compose exec -T db psql -U postgres
docker compose -p puls-sample --env-file .env.sample -f docker-compose.yml -f compose.sample.yml down -v
```

Whatever someone had sent is gone with the volume. Remove the public address too.

## Running it

For the operator of an accounts-mode viewer ([`web/README.md`](../web/README.md)).
In `server/.env`:

```
BUSINESS_DB_PASSWORD=…           # openssl rand -hex 32
WEB_BUSINESS=true
WEB_BUSINESS_DATABASE_URL=postgres://business_app:${BUSINESS_DB_PASSWORD}@db:5432/postgres?sslmode=disable
WEB_BUSINESS_SECRET=…            # openssl rand -hex 32
```

`WEB_PUBLIC_URL` and email (`WEB_SES_*`) must be set too: the agreement is
signed with an emailed code.

`WEB_SHARE_APP_URL` (the App Store address of PulsHealth Share) makes the
invitation and help pages name and open that app instead of PulsHealth.
`WEB_SHARE_APP_ID` (`TEAMID.bundle.id`) serves the file that lets iOS open those
links in it. `WEB_APP_ID` does the same for PulsHealth: data requests
(`/collect/`) open in it, and invitations too until PulsHealth Share is set.

The switch changes only where new invitations lead. Whoever joined stays
connected, and a help link opens the app that person uses: PulsHealth Share
checks in with `"appVersion": "Share 1.0"`, PulsHealth with its number alone.
`WEB_APP_INVITES` names invitation codes, with commas, that go on opening
PulsHealth, such as the one an App Review of PulsHealth uses.

- **The secret matters as much as the database.** Every link, member token,
  collection key and webhook secret is derived from `WEB_BUSINESS_SECRET` and a
  row's id; the database holds only hashes. Changing it cuts off everyone who
  joined. Back it up apart from the database.
- **Isolation.** The pages use the role `business_app`, which can reach schema
  `business` and nothing else: no reading, account or session. Row-level
  security shows it one business at a time (`inOrg` in `web/lib/business/db.ts`).
  `103_business_roles.sh` asserts the grants on every run, and
  `web/lib/business.integration.test.ts` checks both.
- **Calls to addresses a business types** (its webhook, the connection test) go
  only over https to a public address, resolved once and without redirects
  (`web/lib/business/outbound.ts`).
- **Deletion.** `business.prune` runs hourly. People's details go 30 days after
  they leave, the collection closes or the plan ends; daily counts after 60
  days; events after 180. `business.prune_inbox` deletes messages after a year, a
survey a year after it was stopped, the note that someone answered after a year, and all of
it 30 days after the collection closes or the plan ends.
