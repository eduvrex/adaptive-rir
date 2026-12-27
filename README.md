# Adaptive RIR

Adaptive RIR is an iOS strength-training planner built with SwiftUI and SwiftData.
You pick the core barbell lifts you train, enter a max for each, and choose a
weekly split. The app then runs a 21-week program in which every working weight is
a percentage of a training max, and each training max adjusts itself from the reps
in reserve (RIR) you report on the last set of a lift. It works fully offline; cloud
backup through Supabase is optional and off unless you configure it.

I use it for my own progressive weightlifting. It is based on an old Excel spreadsheet.
I wanted to keep its math but make it easy to edit, so I put the math in an app.

The first version was a Python notebook in October 2025. The iPhone app started in March 2026.

## Who did what

The training rules are Stronger By Science's ([credits](#credits)). Claude, an AI assistant, wrote the
code. My part is deciding what the app does and training with it. After logging sessions on my phone
in November 2026, I reported three things that were wrong:

- I had to drop the weight on a last set and had more reps left, and the app **raised** my training max.
  A lighter set with 4 left is a worse day than the planned set with 3 left. It now works out what that
  set means at the planned weight first, so 135 × 7 with 4 left, against a planned 160 × 7 with 3 left,
  lowers the max by 2% where it used to raise it by 0.5%.
- A chest workout ended before I had logged my last set. The app now asks first.
- The history showed a reps-in-reserve rating on every set. You only rate the last one.

[`docs/ENGINE.md`](docs/ENGINE.md) has the details.

**Status:** 1.0 candidate, not yet on the App Store. The remaining release steps are
in [`docs/APP_STORE_CHECKLIST.md`](docs/APP_STORE_CHECKLIST.md).

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/screenshots/adaptive-rir-today.jpg" alt="Today tab: the next session with its prescribed loads, and this week's tiles"></td>
    <td align="center" width="33%"><img src="docs/screenshots/adaptive-rir-trends.jpg" alt="Trends tab: training max over time and last-set RIR adjustments"></td>
    <td align="center" width="33%"><img src="docs/screenshots/adaptive-rir-plan.jpg" alt="Plan tab: week 15 of 21, this week's sessions and training maxes"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Today</b></sub></td>
    <td align="center"><sub><b>Trends</b></sub></td>
    <td align="center"><sub><b>Plan</b></sub></td>
  </tr>
</table>

<sub>iOS Simulator screenshots using the app's built-in demo data: a week-15
Upper / Lower plan replayed through the real engine (debug builds, launched
with `-seedDemoWeek 15`).</sub>

## Features

- **Plan builder.** Any subset of squat, bench press, deadlift and overhead press.
  Enter a 1RM or a single at RPE 8. Splits: Classic ×2–×6 (the original program's
  layout), Full Body ×2/×3, Upper/Lower, Push/Pull/Legs,
  Upper/Lower + PPL, a body-part split, and a ready-made Arms & Chest week.
- **Prescribed sessions.** Percent-based loads for core and variation lifts, double
  progression for accessories, warm-up ramps, and plates per side for barbell lifts.
- **Auto-regulation.** Training maxes move after every session based on last-set RIR;
  a summary sheet shows what changed and any new records.
- **Trends** (Swift Charts). Training max over time, per-session adjustments with a
  one-line read on calibration, best recent estimated 1RM, a "what you could lift"
  rep-max table, consistency and streak, tonnage, and weekly sets per muscle.
- **Gym-floor tools.** Rest timer with an optional local notification, weekday
  scheduling with rest days, skip-a-day, freestyle sessions, exercise swaps,
  132-exercise library plus custom exercises, kg/lb with plan conversion.
- **Apple Health (optional).** Saves each session as a strength-training workout and
  shows live heart rate during a session when a source is streaming it.
- **Data and backups.** SwiftData store, an automatic JSON mirror after every
  save, full JSON export/import, CSV export (one row per set), undo on delete,
  archived plans you can reactivate.
- **Optional cloud backup.** Email sign-in, push-then-pull sync, in-app account
  deletion.

## How the engine works

The model lives in [`Engine/PlanEngine.swift`](AdaptiveRIR/AdaptiveRIR/Engine/PlanEngine.swift).

1. **Three 7-week blocks.** Intensity climbs inside each block and the seventh week is
   a deload (60% for core lifts). Each percent-based lift gets five sets; reps per set
   and the target RIR for the last set are both looked up from the week's intensity.
2. **Last-set RIR drives the training max.** After a session, the RIR you logged on the
   final set is compared with the target: 1 / 2 / 3 / 4 / 5+ reps above target raises
   the max by 0.5 / 1 / 1.5 / 2 / 3%; on target leaves it alone; below target or one
   set short lowers it 2%; two or more sets short lowers it 5%. Deload weeks use the
   same table. If the weight or reps of that set differ from the plan, the RIR is first
   converted (through Epley) to what it would have been at the planned weight and reps.
3. **Variations seed from their parent lift.** Front squat, close-grip bench, push
   press and the rest start at a fixed ratio of the parent 1RM (for example front
   squat at 85% of squat), run on a table 10 points lighter, and then adjust on their
   own.
4. **Accessories use double progression.** Add reps at a weight until every set reaches
   the top of the range, then add load and start again at the bottom.

[`docs/ENGINE.md`](docs/ENGINE.md) covers the design decisions in detail: why the
training max (not a per-set e1RM) is the headline number, how the e1RM estimate
avoids deload artifacts, and how the tables were checked against the original
program.

## Architecture

```
AdaptiveRIR/
  AdaptiveRIR.xcodeproj
  AdaptiveRIR/
    AdaptiveRIRApp.swift       app entry, ModelContainer setup
    Domain/PlanModels.swift    plan, day, slot, log and prescription types; e1RM
    Engine/PlanEngine.swift    percent tables, RIR auto-regulation, double progression
    Engine/GymMath.swift       warm-ups, plates, session summary, unit conversion, CSV
    Engine/RestNotifier.swift  rest-timer local notification
    Library/                   exercise catalog (132 entries) and split templates
    Data/                      SwiftData records, AppStore (single source of truth), JSON backup
    Sync/                      Supabase client and sync engine, HealthKit manager
    Views/                     SwiftUI screens (Today, Plan, Trends, Profile, live workout, ...)
    Debug/DemoSeeder.swift     debug-only synthetic training history
    Theme.swift                colors, cards, buttons
  AdaptiveRIRTests/            unit tests (Swift Testing)
  AdaptiveRIRUITests/          end-to-end UI test (XCTest)
docs/                          engine notes, privacy policy, support page, App Store checklist
supabase/migrations/           schema with row-level security, account-deletion function
```

Plans and logs are plain `Codable` structs. SwiftData records store them as JSON
payloads, and the same payloads sync to Supabase as `jsonb`. The engine is a set of
pure functions over those structs, so it is straightforward to unit test.

## Tech stack

- Swift, SwiftUI, SwiftData, Swift Charts
- HealthKit (`HKWorkoutSession`, `HKLiveWorkoutBuilder`), UserNotifications
- Swift Testing for unit tests, XCTest for the UI test
- Optional backend: Supabase (Postgres with row-level security), called directly over
  `URLSession` with no SDK
- No third-party dependencies

## Build and run

Requirements: Xcode 27 and the iOS 27 SDK (the deployment target is iOS 27; iPhone and
iPad).

1. Open `AdaptiveRIR/AdaptiveRIR.xcodeproj`.
2. Select the `AdaptiveRIR` scheme and an iOS Simulator.
3. Run (⌘R).

To run on a device, change the signing team and bundle identifier under
Signing & Capabilities. Live heart rate needs a real device with a streaming source
(Apple Watch or compatible AirPods).

**Demo data.** In Debug builds, launching a fresh install with the argument
`-seedDemoWeek 15` (Edit Scheme → Run → Arguments Passed On Launch) fills the app with a synthetic
14-week history replayed through the real engine, so Today, Plan, History and Trends
have something to show.

## Tests

In Xcode: ⌘U. From the command line:

```bash
xcodebuild test \
  -project AdaptiveRIR/AdaptiveRIR.xcodeproj \
  -scheme AdaptiveRIR \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

The unit tests pin the engine to the program: every week's intensity, reps and RIR
target, the adjustment table, variation seeding, split layouts, double progression,
the e1RM chart, scheduling, plates and warm-ups, CSV export, and an in-memory
SwiftData round trip through `AppStore`. The UI test walks from onboarding to a
first logged workout and checks it appears in History.

## Optional: cloud backup with Supabase

The app ships with `SupabaseURL` and `SupabaseAnonKey` empty in
`AdaptiveRIR/AdaptiveRIR/Info.plist`, which hides all account UI. To enable sync
against your own project:

1. Create a Supabase project.
2. Run `supabase/migrations/001_init.sql`, then `002_account_deletion.sql`, in the SQL
   editor.
3. Put the project URL and the **anon (public)** key in `Info.plist`.

Only the anon key belongs in the app; every table has row-level security so users can
only touch their own rows. Never put a `service_role` key in the app or the repository.
Full steps: [`SUPABASE_SETUP.md`](SUPABASE_SETUP.md).

## Experiments

[`docs/experiments/`](docs/experiments/) holds the template and build scripts for
Lift Lab, a standalone Three.js page that animates the core lifts on an anatomical
figure. It is separate from the app. The built page and its 3D model (about 16 MB
together) are not included in this repository; that folder's README explains how to
rebuild them.

## Credits

- **Programming model.** The plan structure, intensity tables and RIR-based
  training-max adjustments follow Stronger By Science's RIR-based strength program
  ("last set RIR" variant) by Greg Nuckols. Adaptive RIR is an independent, unofficial
  implementation and is not affiliated with or endorsed by Stronger By Science. The
  program's own materials are not included here; buy them from Stronger By Science.
- **e1RM estimate.** Uses the RTS (Reactive Training Systems) reps-to-failure
  percentage chart.
- **Lift Lab experiment.** The scripts in `docs/experiments` process models from
  [Z-Anatomy](https://www.z-anatomy.com), licensed
  [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). No Z-Anatomy model
  files are included in this repository.

## Docs

- [`docs/ENGINE.md`](docs/ENGINE.md): engine evaluation and design notes
- [`docs/APP_STORE_CHECKLIST.md`](docs/APP_STORE_CHECKLIST.md): release checklist
- [`docs/privacy-policy.md`](docs/privacy-policy.md) and [`docs/support.md`](docs/support.md):
  pages linked from the app's About section
- [`SUPABASE_SETUP.md`](SUPABASE_SETUP.md): optional cloud backup
