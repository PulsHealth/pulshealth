# Records: uploads from Android and other platforms

**Status: draft, not in any released server.** It ships together with the
Android app.

[`README.md`](README.md) describes how the iPhone app sends Apple Health data.
Apple's samples never change once written. Records on other platforms do: Health
Connect edits a record under the same ID, one record can hold hundreds of
readings, and a deletion names only an ID. This document describes a second
upload path for such data. It changes nothing in the first one: an iPhone app
never uses it, and Android data never enters the tables that hold Apple data.

Either path works without the other: a server that has only ever seen this one
stores, reads and exports the data in full. Whatever later combines both reads
them, keeps its results in tables of its own that can be dropped and rebuilt,
and never changes what a phone sent.

## 1. When a sender may use it

`GET /v1/capabilities` lists `records` in `features`. A sender MUST check this
before it uploads, and MUST tell the person to update their server when it is
missing. It MUST NOT fall back to `POST /v1/batches`.

`recordAggregates` and `recordProfile` there say that the server also takes the lines of
[2.6](#26-aggregate) and [2.7](#27-profile). Without them a sender MUST NOT send those
lines, and hides the choice.

## 2. Request

`POST /v1/records`, with the same authentication, `X-User-ID`, gzip and size
rules as [`POST /v1/batches`](README.md#2-transport). The body is NDJSON: one
header line, then exactly as many lines of each kind as the header declares, in
this order: records, routes, totals, deletions, aggregates, profile. The JSON Schemas are
[`records-header`](schema/records-header.schema.json) and
[`records-line`](schema/records-line.schema.json); `tools/protocol-check` checks an
upload against them.

### 2.1 Header

```json
{"recordsVersion":1,"uploadID":"7e3c…","deviceID":"a91f…","clientVersion":"1.0 (1)","reason":"incremental","timeZoneID":"Europe/Rome","store":{"platform":"health_connect","arrival":"phone"},"recordCount":2,"routeCount":0,"totalCount":0,"deletionCount":1}
```

| Field | Required | Meaning |
|---|---|---|
| `recordsVersion` | yes | `1`. Any other number is a 400. |
| `uploadID` | yes | A UUID for this upload. The same upload sent again MUST reuse it: the server then changes nothing and repeats its first answer. |
| `deviceID` | yes | The sending installation, as in a batch. |
| `store.platform` | yes | Where the data was read: `health_connect`. |
| `store.arrival` | yes | `phone`, `provider_api` or `file`. |
| `store.instance` | no | Tells two stores of one platform apart, such as two accounts with one brand. MUST be absent for Health Connect, so that a reinstalled app or a new phone continues the same store. |
| `timeZoneID` | no | The phone's zone name. Required when there are totals or aggregates. |
| `recordCount`, `routeCount`, `totalCount`, `deletionCount`, `aggregateCount`, `profileCount` | no | 0 when absent. At most one profile, 10,000 of each other line, 100,000 readings and 100,000 route points in one upload. |

### 2.2 Record

```json
{"record":{"id":"0f6b…","type":"HeartRateRecord","start":1766570400000,"end":1766570520000,"startOffset":3600,"endOffset":3600,"modified":1766570530000,"app":"com.sec.android.app.shealth","device":{"type":"watch","manufacturer":"Samsung","model":"SM-R930"},"method":"automatic","readings":[["beatsPerMinute",1766570400000,1766570400000,61],["beatsPerMinute",1766570460000,1766570460000,63]]}}
```

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | The platform's ID for the record, 1 to 200 characters. An ID appears at most once in an upload, counting deletions too. |
| `type` | yes | The platform's own type name, from [`metrics.json`](metrics.json). An unknown name is stored. |
| `start`, `end` | yes | Epoch milliseconds. Equal for an instant. Every time is kept to the microsecond, so a whole millisecond is read back as sent. |
| `startOffset`, `endOffset` | no | Seconds east of UTC, as the platform recorded them. Absent when it recorded none: never the phone's present offset. |
| `modified` | no | When the platform last changed the record. Health Connect always has it. |
| `clientID`, `clientVersion` | no | The writing app's own ID and version for the record. |
| `app` | no | The package or program that wrote it. |
| `device` | no | `type`, `manufacturer`, `model`; each optional. |
| `method` | no | `unknown`, `active`, `automatic` or `manual`. |
| `readings` | no | An array of `[field, start, end, value]`. The value is a number in the field's `unit` from `metrics.json`, or a state's name (`"deep"`). Never an enumeration's number: Health Connect's two libraries number the same names differently. All readings lie between the record's `start` and `end`. |
| `detail` | no | An object with whatever else the record says: exercise type, title, laps, segments, meal name. |

The server converts each reading to its metric's unit. A field it does not know
is kept with the record as it came, so a newer app never loses data on an older
server.

Which readings a record has, by the `shape` in `metrics.json`:

- **An instant** has one per field, at the record's time. Blood pressure has two.
- **An interval** has one per field, over the record's whole time. A nutrient the
  record does not name is left out, never sent as 0.
- **A series** has one per measurement, `start` and `end` equal. Skin temperature's
  `baseline` is one more, at the record's start, when there is one.
- **A session** has one per stage (sleep) or one for the whole time (mindfulness).
  A workout, a planned workout and a menstruation period have none.

A choice that Health Connect gives a number is sent by its name, in lower case with
underscores, as in its constant: `EXERCISE_TYPE_ROWING_MACHINE` is `rowing_machine`.
For a reading, `metrics.json` lists the names. One it does not list is sent as
`unknown` where that is listed, and the reading is left out where it is not: a name
the server does not know rejects the whole record.

What goes in `detail`, each left out when unknown or empty:

| Type | `detail` |
|---|---|
| `ExerciseSessionRecord` | `exerciseType`, `title`, `notes`, `plannedExerciseSessionId`, `rateOfPerceivedExertion`; `segments` of `type`, `start`, `end`, `repetitions`, `weightKilograms`, `setIndex`, `rateOfPerceivedExertion`; `laps` of `start`, `end`, `lengthMeters` |
| `PlannedExerciseSessionRecord` | `exerciseType`, `title`, `notes`, `hasExplicitTime`, `completedExerciseSessionId`, `blocks` |
| `SleepSessionRecord`, `MindfulnessSessionRecord` | `title`, `notes` |
| `NutritionRecord` | `name`, `mealType`: `breakfast`, `lunch`, `dinner`, `snack` |
| `BloodPressureRecord` | `bodyPosition`: `standing_up`, `sitting_down`, `lying_down`, `reclining`; `measurementLocation`: `left_wrist`, `right_wrist`, `left_upper_arm`, `right_upper_arm` |
| `BloodGlucoseRecord` | `specimenSource`, `mealType`, `relationToMeal`: `general`, `fasting`, `before_meal`, `after_meal` |
| `BodyTemperatureRecord`, `BasalBodyTemperatureRecord`, `SkinTemperatureRecord` | `measurementLocation` |
| `Vo2MaxRecord` | `measurementMethod` |
| `CervicalMucusRecord` | `sensation`: `light`, `medium`, `heavy` |

A planned workout's `blocks` are a list of `repetitions`, `description` and `steps`.
A step has `type` (named like a segment's), `phase` (`warmup`, `rest`, `active`,
`cooldown`, `recovery`), `description`, one `goal` and a list of `targets`. Goals
and targets have a `type` and the numbers of that type:

| | `type` and its numbers |
|---|---|
| `goal` | `distance` with `meters`; `distance_and_duration` with `meters`, `seconds`; `duration` with `seconds`; `steps` with `steps`; `repetitions` with `repetitions`; `total_calories` or `active_calories` with `kilocalories`; `manual`; `unknown` |
| `targets` | `power` with `minWatts`, `maxWatts`; `speed` with `minMetersPerSecond`, `maxMetersPerSecond`; `cadence` or `heart_rate` with `minPerMinute`, `maxPerMinute`; `weight` with `kilograms`; `rate_of_perceived_exertion` with `rateOfPerceivedExertion`; `as_many_repetitions_as_possible`; `unknown` |

[`planned-workout.ndjson`](fixtures/records/planned-workout.ndjson) is an example.

[`fixtures/records/every-type.ndjson`](fixtures/records/every-type.ndjson) is one
upload with every type and field; its planned workout has no `blocks`. Android 17's symptoms, alcohol and cycle phase
are not in it: those can have a date without a time, which this version has no
place for.

### 2.3 Route

```json
{"route":{"id":"4c1d…","points":[[1766570400000,45.4642,9.19,120.5,4.0,null]]}}
```

The whole path of a workout record, replacing any path it had. Each point is
`[time, latitude, longitude, altitude, horizontal accuracy, vertical accuracy]`;
the last three may be `null`. The record may be in the same upload or an earlier
one. Android shows an app another app's path only while the person has the app
open, so paths often arrive later than their workouts.

### 2.4 Total

```json
{"total":{"type":"StepsRecord","field":"count","date":"2026-12-24","value":8421}}
```

The platform's own total for one local day, with the overlap between a phone and
a watch already removed. Sent again whenever it changes. `null` clears it. A
total belongs to the installation that sent it.

### 2.5 Deletion

```json
{"deleted":{"id":"0f6b…"}}
```

Health Connect names nothing but the ID, so nothing else is asked for.

### 2.6 Aggregate

```json
{"aggregate":{"type":"HeartRateRecord","field":"beatsPerMinute","func":"average","intervalValue":1,"intervalUnit":"hour","start":1766570400000,"end":1766574000000,"value":62.4}}
```

One value that the phone worked out for a stretch of time the person chose, such as
every hour or every month. It needs no records: someone can send only these.

| Field | Required | Meaning |
|---|---|---|
| `type`, `field` | yes | As in a record's readings. Only a field whose metric has a unit, not one with states. |
| `func` | yes | `sum`, `average`, `min`, `max`, `mostRecent` or `duration`, as on the iPhone. |
| `intervalValue`, `intervalUnit` | yes | A whole number from 1, and `minute`, `hour`, `day`, `week` or `month`. |
| `start`, `end` | yes | Epoch milliseconds: where the stretch begins, and where the next one does. A day, week or month begins at the first moment of its first day in the header's `timeZoneID`. |
| `value` | yes | In the field's `unit` from `metrics.json`, or seconds for `duration`. `null` clears it. |

Sent again, it replaces the value it had. What makes it the same one is the installation,
`type`, `field`, `func` and interval, and then `start` for minutes and hours, or the local
date of `start` for days, weeks and months. So a day worked out again in another time zone
replaces itself. A week is known by its first day: a sender picks a weekday to begin on
and keeps it.

A sender MUST NOT send a stretch that begins before the time it may read from, and sends
`null` only for one that it may read in full. Health Connect answers what it does not allow
with nothing, exactly like time without data.

A total ([2.4](#24-total)) stays what it is, and one does not replace the other.

### 2.7 Profile

```json
{"profile":{"name":"Alex","email":null,"dateOfBirth":"1990-05-17","biologicalSex":"female"}}
```

What the person filled in on this phone, always all four: one that is absent or `null` is
empty here. `dateOfBirth` is a date without a time, `biologicalSex` is `female`, `male` or
`other`, the others are at most 200 characters.

The person has one profile, whichever phones they use. The server compares each value with the
one Android sent before and touches only what changed: a new value is taken over, and an
emptied one is cleared if the profile still holds what Android had put there. So an empty
Android profile never clears what an iPhone sent, and sending the same one again does not
undo a later edit elsewhere. An iPhone's profile stays
what it was: the whole one, which also clears what it leaves out.

[`aggregates-profile.ndjson`](fixtures/records/aggregates-profile.ndjson) is an example of both.

## 3. Edits

The server finds a record by its user, store and `id`.

| What arrives | What happens |
|---|---|
| An unknown ID | Stored. |
| The same content | Nothing. |
| An older `modified` than the stored one | Ignored. |
| Different content, `modified` equal, newer or absent | The record is replaced. What it said before is not kept. |
| A deleted record, with a newer `modified` than before | It is back. |
| A deleted record, with the same or an older `modified` | Ignored, so a repeated old page cannot bring it back. |

## 4. Deletions

A deleted record is removed for good, as a deletion in Apple Health is: its
readings, its path and everything it said. Only its ID and
time of change stay, so that a repeated upload cannot bring it back.

An unknown ID is counted and otherwise ignored.

## 5. Order

A sender sends one upload at a time per store, in the order it read the data, and
moves its place forward only after a 2xx answer. It takes its change token
*before* it reads history, so nothing written in between is missed.

## 6. Answer

```json
{"added":1,"revised":1,"unchanged":0,"stale":0,"deleted":1,"unknownDeletions":0,"routes":0,"totals":0,"aggregates":0,"readings":14,"rejected":[]}
```

A malformed upload is a 400 and nothing of it is stored. A record that is
well formed but cannot be stored (a time outside the record, an unknown state
name) is listed in `rejected` as `{"id","error"}` while the others are stored: one
odd record from one app must not stop a phone. A sender logs those and goes on.
Other statuses are as in [section 7.2](README.md#72-errors).

### 6.1 Which records the server has

`GET /v1/records/ids?platform=health_connect&type=StepsRecord&deviceID=…&from=…&to=…`
lists the records of one type that start in `[from, to)` (epoch milliseconds, at most
35 days), each with its `modified` or `null`. Deleted ones are not in it. An unknown
type has none.

```json
{"ids":[["4c1d…",1766570530000],["9a2e…",null]]}
```

Only records that this installation (`deviceID`, as in the header) was the last to
send are listed. A person's phones share one store, so without that a new phone
would take the old phone's records for left over. More than 50,000 is a 400: ask for a
shorter range.

It is for what a sender could not follow, such as changes older than its change
token. A record the server lacks, or has with an older `modified`, is sent. One that
only the server has is **not** thereby deleted: an edit may have moved it to another
time, and a platform answers a read it does not allow with nothing. A sender looks up
each such ID by itself, and sends a deletion only when the platform says that the
record does not exist while the sender may read that type and that time.

## 7. Vocabulary

[`metrics.json`](metrics.json) is the only list of what PulsHealth calls each
measurement, independent of platform, and of which platform type and field
belongs to it. `scripts/gen-metrics-sql.py` renders it into
`server/db/migrations/051_metrics.sql`. IDs and keys never change and are never
reused.

A metric's `apple` names the Apple types for the same thing, and a platform type
without readings of its own names them itself (`ExerciseSessionRecord`). To find
the Android type for an Apple name, as a setup link needs, go from the identifier
to its metric and from there to the type with a field of that metric. Each leads
to one type; an identifier that is not there has none on Android.

`relation` says how an Apple type compares:

- `exact`: the same measurement.
- `convertible`: the same after a table of values.
- `related`: near, but not the same. Never shown or added together as one. Examples
  are Apple's walking distance and Android's distance by any movement.

A metric without `apple` has no Apple counterpart, and heart rate variability has
two metrics on purpose: Apple Watch history is SDNN, Android's is RMSSD, and no
formula turns one into the other.

## 8. One number from many apps

Several apps can hold the same walk, so a number shown to a person comes from one
place. The functions of `server/db/migrations/054_records_reading.sql` decide
which, and the product API and the web viewer both call them.

- **A day**, by the metric's `daily` rule in `metrics.json`: for a sum, the
  platform's own total where it sent one, else the app and device with the highest
  sum. For the other rules, one app and device as well. A mean gives every five
  minutes with readings the same weight, so a workout's dense heart rates do not
  outweigh the day.
- **A night** belongs to the day the person woke up, where they were then. Its
  minutes come from the app with the most sleep.
- **A workout** holds no numbers of its own on Android. They are the readings of
  its time, from the app that recorded it when that has any.
