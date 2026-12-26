# Health apps form

Draft for the suggested first version: 32 types, plus three access permissions.
Two rules when editing:

- **The list equals the merged manifest.** A permission without a reason, or a
  reason without a visible page in the app, is refused.
- **Each reason names the page, the data and what the person gets from it.**
  Google's own example of a bad reason is "Needed for app functionality".

Checked on 2026-12-25 against the store build's merged manifest (#560 at `8394591`,
with #578 and #579): exactly the 32 types and three access permissions below. Its other
permissions are `INTERNET`, `WAKE_LOCK`, `ACCESS_NETWORK_STATE`,
`RECEIVE_BOOT_COMPLETED`, `POST_NOTIFICATIONS` (reminders when data stops, asked
only for them) and `CAMERA` (scanning a QR code, only while that page is open). None
of these needs a form. Check again on the build that is uploaded.

## Health features to tick

Activity and Fitness; Nutrition and Weight Management; Sleep Management; Stress
Management, Relaxation, Mental Acuity. Add Period Tracking only when cycle types
are included. Tick nothing under Medical: the app shows recorded readings and does
not manage a condition, advise or diagnose.

**Research, open:** with #579 a study can invite people through a link. Google's
form has the feature "Research studies, clinical trials, and patient communities",
and for research with people it wants informed consent and the approval of an
independent ethics board, with
[proof on request](https://support.google.com/googleplay/android-developer/answer/12991134?hl=en).
PulsHealth runs no study and lists none in the Android app, so the suggestion is not
to tick it for the first version. A study that invites people needs its own approval;
the app shows its consent text before anything is sent.

## General explanation

For any field that asks what the app does:

```
PulsHealth lets people view and analyze their own fitness and wellness data. Each type of data has its own page in Explore with a chart of the user's values over time. The user chooses which types to allow. They can export the types they choose to a file, keep a copy on a server they connect, and share chosen types with a person or business whose request they accept.

PulsHealth only reads Health Connect. The developer receives data only from people who choose the PulsHealth server or accept a request collected on it. It is never sold or used for advertising, credit, insurance or employment decisions.
```

## Reason for each type

Add this sentence at the end of every reason:

```
The user sees it on its own page in Explore and can export it or sync it to a server they choose.
```

| Group | Permission | Reason |
|---|---|---|
| Activity | `READ_STEPS` | Shows steps per day and over weeks and months, so the user can see how active they are and whether that changes. |
|  | `READ_DISTANCE` | Shows distance covered per day and how it develops, next to steps and workouts, so the user can follow a walking, running or cycling goal. |
|  | `READ_ELEVATION_GAINED` | Shows the climb per day, which explains why two walks or runs of the same length differ in effort. |
|  | `READ_FLOORS_CLIMBED` | Shows floors climbed per day as a measure of everyday activity that steps alone miss. |
|  | `READ_WHEELCHAIR_PUSHES` | Shows pushes per day, so wheelchair users get the same view of their activity that others get from steps. |
|  | `READ_ACTIVE_CALORIES_BURNED` | Shows energy burned through activity per day, so the user can compare active and quiet days. |
|  | `READ_TOTAL_CALORIES_BURNED` | Shows total energy burned per day, which the user can compare with the energy in their food. |
|  | `READ_ACTIVITY_INTENSITY` | Shows minutes of moderate and vigorous activity, so the user can compare a week with their own activity goal. |
|  | `READ_EXERCISE` | Lists workouts with type, duration, laps and cadence, so the user can review their training and keep a training log. |
|  | `READ_SPEED` | Shows speed during a workout, so the user can see their pace and how it improves. |
|  | `READ_POWER` | Shows power during cycling and other workouts, which people who train with power use to judge effort. |
|  | `READ_VO2_MAX` | Shows cardio fitness over months, so the user can see whether their training has an effect. |
| Body | `READ_WEIGHT` | Shows weight over time, so the user can follow a trend instead of single readings. |
|  | `READ_HEIGHT` | Shows recorded height, so the user has it together with their weight and body composition history. |
|  | `READ_BODY_FAT` | Shows body fat percentage over time, so the user can tell whether a change in weight comes from fat. |
|  | `READ_LEAN_BODY_MASS` | Shows lean mass over time, so the user can see whether they keep or build muscle while their weight changes. |
|  | `READ_BONE_MASS` | Shows bone mass readings from the user's smart scale over time, as part of their body composition history. |
|  | `READ_BODY_WATER_MASS` | Shows body water readings from the user's smart scale, which help explain short-term changes in weight. |
|  | `READ_BASAL_METABOLIC_RATE` | Shows the energy the body uses at rest, so the user can put calories burned and eaten in context. |
| Vitals | `READ_HEART_RATE` | Shows heart rate through the day and during workouts, so the user can see effort, recovery and usual range. |
|  | `READ_RESTING_HEART_RATE` | Shows resting heart rate over weeks and months, a common sign of changes in fitness and recovery. |
|  | `READ_HEART_RATE_VARIABILITY` | Shows heart rate variability over time, which users follow to judge recovery between workouts. |
|  | `READ_OXYGEN_SATURATION` | Shows blood oxygen readings from the user's watch or oximeter over time, for example during sleep or at altitude. |
|  | `READ_RESPIRATORY_RATE` | Shows breathing rate, mostly measured at night, next to sleep, so the user can see their usual range. |
|  | `READ_BLOOD_PRESSURE` | Shows systolic and diastolic readings the user recorded, over time, so they have a clear record to look back on or share with their doctor. |
|  | `READ_BLOOD_GLUCOSE` | Shows glucose readings the user recorded, over time and in relation to meals, so they have a clear record to look back on or share with their doctor. |
|  | `READ_BODY_TEMPERATURE` | Shows temperature readings over time, so the user can look back on them. |
|  | `READ_SKIN_TEMPERATURE` | Shows how skin temperature differs from the user's own baseline from night to night, next to their sleep. |
| Sleep and mind | `READ_SLEEP` | Shows time asleep and sleep stages for each night, so the user can see their sleep pattern over weeks. |
|  | `READ_MINDFULNESS` | Shows meditation and breathing sessions, so the user can see how regularly they practice. |
| Nutrition | `READ_NUTRITION` | Shows energy, protein, carbohydrates, fat and other nutrients from meals the user logged, so they can review their diet over time. |
|  | `READ_HYDRATION` | Shows water intake per day, so the user can see whether they reach their own goal. |

## Access permissions

| Permission | Reason |
|---|---|
| `READ_HEALTH_DATA_HISTORY` | Charts and exports cover months and years. Without this, Health Connect shows only 30 days before the first permission, too short to see a trend in weight, resting heart rate or fitness. Asked for separately; the app works without it. |
| `READ_HEALTH_DATA_IN_BACKGROUND` | A user who connected a server expects it to stay up to date without opening the app. The app checks for new, corrected and deleted records about once an hour, only for types the user chose. Asked for separately; Sync Now works without it. |
| `READ_EXERCISE_ROUTES` | Shows the path of a workout, and sends it to the user's server only if they allow maps. Android asks for each workout, or the user allows all in Health Connect's settings. |

## Second group, for a later update

Suggested to leave out of the first version. Google gives reproductive health,
substance use and symptoms closer scrutiny and wants proof that a visible feature
needs them. Before asking, the app should have a real cycle page and a symptom
page, not only the general chart.

| Permission | Reason |
|---|---|
| `READ_MENSTRUATION` | Shows past periods and flow on a calendar and over time, so the user can see how regular their cycle is. |
| `READ_MENSTRUAL_CYCLE_PHASE` | Shows recorded cycle phases next to sleep, temperature and activity, as wellness context. No predictions. |
| `READ_INTERMENSTRUAL_BLEEDING` | Shows bleeding between periods in the user's cycle history, so they can look back on when it happened. |
| `READ_CERVICAL_MUCUS` | Shows cervical mucus entries in the user's cycle history, which people who chart their cycle record daily. |
| `READ_OVULATION_TEST` | Shows ovulation test results in the user's cycle history, next to their other entries. |
| `READ_BASAL_BODY_TEMPERATURE` | Shows basal body temperature as a daily curve, which people who chart their cycle use. |
| `READ_SEXUAL_ACTIVITY` | Shows entries the user logged as part of their cycle history. |
| `READ_ALCOHOL_CONSUMPTION` | Shows drinks the user logged over time, next to sleep and resting heart rate, so they can follow a habit. |
| READ_SYMPTOM_… (59 permissions) | One reason for each symptom, such as headache: "Shows when the user logged a headache and how strong it was, so they can see how often it happens and tell their doctor." |

Never planned: medical records (`READ_MEDICAL_DATA_…`), planned workouts
(`READ_PLANNED_EXERCISE`, a plan and not a measurement), and any `WRITE_`
permission.
