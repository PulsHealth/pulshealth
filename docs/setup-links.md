# Setup links

A setup link connects the PulsHealth app to your server and asks for the data
you need, so the person who opens it does not look for each type in a list of
eighty. They see one screen with your server's address and everything the link
asks for, switch off what they do not want to send, and tap **Continue**. iOS
then asks for Health access and the sync starts.

If you need the data once and not every day, use a
[one-time link](#one-time-links) instead. The
[link builder](https://pulshealth.com/link-builder/) makes both kinds in your
browser.

It is for anyone who receives Health data on a server of their own: a coach or
clinic with an app, a study, or a household setting up a second phone. For data
collected through PulsHealth's own server, see
[data requests](collection-requests.md).

> Setup links need an app version that supports them. An older version ignores
> the part that names the data: it pairs as usual, and the person chooses the
> types by hand.

## The link

Send people this address. It opens in PulsHealth where the app is installed
(after 2.7; earlier versions show the page), and otherwise on a page that leads
to the App Store and then opens the link in the app:

```
https://pulshealth.com/setup/#url=…&token=…&user=…&types=…&daily=…&aggregates=…&workouts=…
```

The same items also work as a link that opens the app directly, for a page or
QR code shown to people who already have it. The iPhone's camera reads the code,
and so does any scanner in the app. This one is the
[pairing link](setup.md#4-pair-the-app-and-choose-what-to-sync) with the data added:

```
puls://pair?url=…&token=…&user=…&types=…&daily=…&aggregates=…&workouts=…
```

| Item | Required | Value |
|---|---|---|
| `url` | yes | Your server's address, the one the app adds `/v1/batches` to. `https://`; plain `http://` only for a host on the local network. |
| `token` | yes | The bearer token the app sends with every request. |
| `user` | yes | A UUID you choose for this person. The app sends it as `X-User-ID`. |
| `types` | no | Type identifiers, separated by commas. Each reading is sent as it was recorded. |
| `daily` | no | Type identifiers, separated by commas. Each is sent as one value a day: a total for types that add up, such as steps, and an average for the rest, such as weight. |
| `aggregates` | no | Other values of a type, separated by commas, each as `type:function:period`. See [below](#other-aggregates). |
| `workouts` | no | `enhanced` for heart rate, pace, splits and the rest of a workout's detail, `routes` for GPS routes, or both separated by a comma. Only with `HKWorkoutTypeIdentifier` in `types`. |
| `name` | no | Who is asking, up to 60 characters. The screen's title uses it. |
| `message` | no | A line for the person, up to 300 characters. Shown in quotation marks. |

Percent-encode every value. A link with none of `types`, `daily` and
`aggregates` is an ordinary pairing link.

Type identifiers are the ones in [`catalog.json`](protocol/catalog.json), such
as `HKQuantityTypeIdentifierBodyMass`. An identifier the phone cannot send is
left out, and the screen says how many were. That happens when one is
misspelled, needs a newer iOS, or is in `daily` but has no daily value, such as
sleep.

### Other aggregates

`daily` asks for the usual value of a day. For another kind of value or another
period, use `aggregates`:

```
aggregates=HKQuantityTypeIdentifierHeartRate:max:hour,HKQuantityTypeIdentifierStepCount:sum:week:watch
```

| Part | Value |
|---|---|
| function | `sum`, `average`, `min`, `max` or `mostRecent`, if [`catalog.json`](protocol/catalog.json) allows it for the type |
| period | `hour`, `day`, `week` or `month` |
| device | Left out for all devices, or `watch` or `iphone` |

A type may be there more than once, and in `types` and `daily` too. Weeks and
months count from the first day the link covers. Anything else is left out and
counted like an unknown identifier.

### Example

Body weight, body fat and workouts with their detail and routes, plus daily
steps:

```
https://pulshealth.com/setup/#url=https%3A%2F%2Fsync.example.com&token=REPLACE_WITH_TOKEN&user=5ea4d000-0000-4000-8000-000000000001&types=HKQuantityTypeIdentifierBodyMass,HKQuantityTypeIdentifierBodyFatPercentage,HKWorkoutTypeIdentifier&daily=HKQuantityTypeIdentifierStepCount&workouts=enhanced,routes
```

### On Android

PulsHealth for Android opens the same links. It reads Apple's identifiers and sends
what Health Connect has for them, to `POST /v1/records`. Health Connect's own type
names, such as `ElevationGainedRecord`, work in `types` too, and an iPhone counts them
as left out. A value for one device is left out, because Android does not tell a watch
from a phone, and weeks and months are the calendar's. A one-time link sends records
and no aggregates.

## One link for each person

Give every person their own `user` and their own `token`, and make the link for
them. Two people with the same `user` become one person's data. With a token of
their own, you can stop one phone without touching the others.

- **Your own receiver.** Any server that speaks the
  [sync protocol](protocol/README.md) works. Create the UUID and the token when
  you invite someone, and answer 403 when a token arrives with another
  `X-User-ID`.
- **From the app.** In **Settings → Request data**, choose the data and your
  server, and tap **Create Link**. The app has the server make the user and the
  token, and shows a QR code and a link to share. The link works for the first
  iPhone that sends data with it. To stop it, revoke its token on the server. It
  needs a server that offers it ([server README](../server/README.md#tokens),
  "Invitations").
- **The PulsHealth server stack.** Issue a
  [device token](../server/README.md#tokens) for a new UUID and add the data to
  the link it prints:

  ```bash
  make devices ARGS='issue --user <uuid> --name "Client 1042" --no-qr'
  ```

  Or paste what it prints into the [link builder](https://pulshealth.com/link-builder/)
  and choose the data there.

Treat the link like a password. Send it to that person only, and make a new one
if it goes astray. On the page's address everything after the `#` stays in the
browser: it is not sent to pulshealth.com, and that page loads no analytics.

## What the person sees

- Your server's address, marked "Not verified", because PulsHealth does not
  check who runs it. If the link has a `name`, the screen asks "Send your data to
  Sam?", still with the address below it: anyone can write a name, so tell people
  the address to expect. A `message` is shown in quotation marks. Both are cut to
  one line of plain text.
- Each type, with how much of it is sent, and a switch to leave it out. GPS
  routes have a switch of their own.
- The start date: 30 days back for a new server.
- Whether it is one more connection or changes one they already have. Your server
  is always added next to the ones they sync to, which go on as before.
- Above Continue: "By tapping Continue, you agree to share this with whoever runs
  this server, who is responsible for your data."
- **Privacy details**, a link right below that. It says that the data goes
  straight to your server, that PulsHealth can’t get it back, to continue only
  if they know who sent the link, that readings carry the name of the app or device
  that recorded them, that their name, email and other profile details are not
  sent, and how to stop.

Nothing is applied, and your server is not contacted, until they tap Continue.

## What your server receives

1. The connection test: `GET /v1/capabilities`, or an empty batch if your server
   does not have that endpoint
   ([protocol, section 8.3](protocol/README.md#83-connection-probe)). If it fails,
   nothing is applied and the person is told to ask for a new link or try again.
2. The last 30 days, then new data as iOS lets the app run in the background.

Readings carry the name of the app or device that recorded them. The person's
PulsHealth profile (name, email, date of birth, sex) is not sent to a new
server.

Allow for four things:

- **They may send less than you asked for.** They can switch types off, now or
  later, and choose in iOS what the app may read. iOS does not tell an app that
  access was refused, so the data is simply missing.
- **The Free plan sends up to five types** to all of a person's servers together,
  counting a type once however and wherever it is sent, and the last 30 days. A
  link that goes past that opens with five types switched on. They can choose
  others, or upgrade to send them all.
- **Sending a link again changes the selection.** For a server and user they
  already have, Continue replaces the token and the chosen data, and keeps the
  progress so far. A link with another user ID is a connection of its own, even
  on the same server.
- **Try a link on another iPhone than your own.** A server keeps each reading
  once, for the user it came from first. If your iPhone already sends to your
  server and you open a link for a second user on it, neither of the two has
  everything. The app says so before Continue.

## One-time links

A one-time link asks for one copy of someone's data for fixed dates. The app
sends it and is done: no connection is saved, nothing is sent later, and
whatever the person already syncs, and where, stays as it is.

```
https://pulshealth.com/once/#url=…&token=…&user=…&types=…&daily=…&aggregates=…&workouts=…&from=…&to=…
puls://once?url=…&token=…&user=…&types=…&daily=…&aggregates=…&workouts=…&from=…&to=…
```

It is a link of its own kind, not a setup link with an option, so that an older
version of the app refuses it instead of starting an ongoing sync.

The items are the same as above, with two differences. One of `types`, `daily`
and `aggregates` is required, and there are two more:

| Item | Required | Value |
|---|---|---|
| `from` | no | The first day, as `YYYY-MM-DD`. Without it, the copy starts 30 days before its end. |
| `to` | no | The last day, as `YYYY-MM-DD`, included. Without it, the copy ends with yesterday. |

- Days are whole days in the time zone of the phone. A day that is not over yet
  is not sent, so `to` never reaches past yesterday.
- Only whole periods are sent. A copy of 30 days has four weekly values, and none
  for a month of 31 days.
- A link with a date the app cannot read, or a `from` after its `to`, is refused
  as a whole.
- On the Free plan a copy may have any number of types and reaches back 30 days.
  If the link asks for older days, the person sees which dates will be sent. If
  all of them are older, they cannot continue without Pro.

### What your server receives from it

1. The same connection test as for a setup link.
2. Ordinary batches ([protocol](protocol/README.md)), under a device ID made up
   for this link. The same iPhone has the same one if it opens the link again. They hold no `profile` line and no deletions.

**The protocol has no "finished" message.** The app shows the person when your
server has confirmed everything. If the upload is interrupted, they can continue
from the last confirmed batch. If they open the link again later, the app says
when it last sent a copy and sends another if they continue. A reading arrives
under the same ID each time, so a receiver that follows the protocol stores it
once.

Use a separate token for each link and switch it off when you have the copy.
Until then the link works for anyone who holds it, unless it came from
**Settings → Request data**: such a link works only on the first iPhone that
sends data with it.

The person keeps a line in the app's connection history: your server's address,
the date, the days and the types. Removing it there does not delete anything from
your server, so tell people how to ask you for that.
