# How the engine works, and why it changed

Notes started on 2026-11-02 and added to since. They cover `Engine`, `Domain`, `Library` and `Data` in `AdaptiveRIR/AdaptiveRIR`.

## Before the November rewrite

Two progression systems lived side by side:

| Style | Load rule | Volume rule | Deload |
|---|---|---|---|
| Strength · RIR | % of training max from a 21-week SBS-style table | fixed 5 sets | weeks 7, 14, 21 at 60% |
| Hypertrophy · Volume | double progression per exercise | RP-style weekly set ramp from MEV toward MRV, steered by a soreness/pump/workload survey | week 6 at half sets |

### Strength engine

**Faithful to the SBS "Last Set RIR" program.** Three 7-week blocks, intensity climbs
inside each block, reps drop as intensity rises, the last set's RIR versus target drives
the training max (+0.5% per RIR over target up to +3%, −2% when under target or one set
short, −5% when two or more sets short). This is the right core for a powerlifting app,
so it stayed.

**Problems and fixes**

1. *Ten 1RMs required to start.* Every main and auxiliary slot referenced its own
   training max (squat, bench, deadlift, OHP, incline, close grip, front squat, paused
   squat, sumo, push press). Nobody knows ten maxes. Fix: the user picks their core lifts and enters only those. Variation
   lifts seed their training max as a ratio of the parent lift (front squat ≈ 85% of squat,
   close grip ≈ 90% of bench, etc.) and then auto-regulate independently, which is exactly
   how the SBS spreadsheet seeds auxiliaries.
2. *Layout was hard-coded for exactly four lifts.* A lifter who does not overhead press,
   or who only wants squat and bench, could not build a sensible plan. Fix: the
   day layout is generated from the chosen lifts and the days per week.
3. *Week never rolls over if a day is skipped.* `completedDayIDsThisWeek` had to reach
   `days.count`. A missed session froze the plan on that week forever. Fix: a
   "skip this day" action on Today that marks the day done without a log.
4. *Auxiliary table deload intensity was 50%, main was 60%.* Fine. Kept.
5. *Duplicate helpers.* `AutoRegulationEngine` carried an e1RM, rounding and projection
   API that nothing used; `E1RM` and `LoadRounding` in `PlanModels` duplicated them.
   Removed; one implementation each.
6. *Training-max adjustment used the planned set count from the log entry.* Correct, but
   a user who adds an extra set in-session would raise `entry.sets.count` and be
   penalised for "missing" a set. Fix: compare against the prescription's planned sets,
   which the log now stores per entry.

### Hypertrophy engine

Internally coherent (volume split across slots, feedback-driven ±sets, MRV cap), but it is
a second product: its own config, survey, split catalog, and volume-landmark table, and
none of it touches the RIR auto-regulation that names the app. One plan style
done well came before extra features, so the RP-style engine was removed. Accessories in
the strength plan keep double progression, which is the right rule for them.

### Data layer

- SwiftData records hold the domain objects as JSON payloads; the same shape syncs to
  Supabase. Simple and resilient; kept.
- Legacy `StoredWorkoutSession` models exist only to import pre-overhaul history once.
  Kept so workouts logged in the first version still come across.
- Settings asked end users for a Supabase project URL and anon key. A consumer app cannot
  ship that. The config now lives in `Info.plist`, and the account section only appears
  when the build is configured.

### Removed

- `backend/` (Vapor server), `shared/CloudAPIContracts.swift`, `DEPLOY_RAILWAY.md`:
  superseded by Supabase per `SUPABASE_SETUP.md`.
- `scripts/generate_app_summary_pdf.swift`, `site-template/`: unrelated to the app.

## Testing

The November rewrite was made without a Swift toolchain, so its math was only checked by hand
at first. It has since been built and tested in Xcode, and the December review at the end of
this page added the edge-case tests.

## Why the estimated 1RM dipped on deload weeks

The first Trends screen fed every logged set through Epley with RIR capped at 4. A
deload set (60 % × 7 reps, RIR left at the prefilled target of 3) therefore read as
60 % × (1 + 10/30) = 80 % of the training max, and the "prediction" fell by a fifth
every seventh week. Lighter weeks inside each block had the same effect in miniature.
Nothing about the lifter changed; the estimator was being asked about sets that carry
no information.

What changed:

- **The headline number is now the training max.** It is the engine's actual
  prediction of the lifter's 1RM and the only thing the loads are computed from. Each
  log entry records the max in effect, so Trends plots it over time. Deloads never
  move it.
- **e1RM uses the RTS reps-to-failure chart** instead of Epley: `weight ÷ %1RM(reps +
  RIR)`. Sets more than 12 reps from failure return no estimate at all instead of a
  bad one. Deload sessions are excluded, and the chart shows the best estimate in the
  trailing six weeks, because a percent-based block is *designed* to spend most weeks
  below max and a per-session value would always wave with the block.
- **Deload sets now prescribe RIR 4**, not the table value, so the default-logged RIR
  on a deload says what a deload is.
- **Adjustments are visible.** Trends shows the per-session training-max change the
  last-set RIR produced, with a one-line read on whether the maxes are calibrated,
  running hot, or too conservative. This is the feedback loop the program runs on, and
  it was previously invisible.
- **Consistency** (sessions per week against the planned count, current streak) and a
  21-week cycle strip on the Plan tab replace the bare progress bar.

## Alignment with the SBS "last set RIR" spreadsheet

The reference workbook (`SBS_Strength_Program_last_set_RIR.xlsx`) was read cell by cell
and the engine checked against it.

**Already identical:** the 21-week intensity tables for main and auxiliary lifts, the
reps-per-set table (8 up to 57.5 %, 7 at 60–62.5 %, 6 at 65–67.5 %, 5 at 70–72.5 %, 4 at
75–77.5 %, 3 at 80–82.5 %, 2 at 85–87.5 %, 1 from 90 %), the last-set RIR table (3 up to
72.5 %, 2 at 75–82.5 %, 1 at 85–95 %, 0 above), five sets, rounding to the plate
increment, and the adjustment table (−5 / −2 / 0 / +0.5 / +1 / +1.5 / +2 / +3 %).
`SheetTableTests` pins all 42 week rows.

**Changed to match the sheet:**

- *The RIR rating belongs to the last set only.* The sheet logs one row per lift per
  week: sets completed and "RIR on last set". The app now shows the RIR control only on
  the final set of each exercise; the other sets are straight sets at the same weight
  and reps. The engine always read only the last completed set, but the UI implied
  otherwise.
- *Deload weeks adjust the max too.* The week-8 training-max formula reads week 7's sets
  and last-set RIR through the same table. The earlier app skipped the adjustment on
  deloads and asked for RIR 4; both are reverted to the sheet (RIR 3 at 60 %). In
  practice a deload usually ends with several reps in reserve, so the max tends to tick
  up going into the next block, which is what the sheet does.
- *Single @ RPE 8.* The sheet lets you enter a single at RPE 8 instead of a max and
  divides by 0.9. The builder offers the same choice.
- *Classic layouts.* Splits named "Classic ×2…×6" reproduce the sheet's structure: one
  core lift per day with variations, days titled by their lift. Variation seeds were
  moved closer to the sheet's example ratios (front squat 85 %, close grip 92 %, push
  press 120 %, …) while staying on the low side, as the sheet advises.

## Later additions

- **Rest alerts.** One time-sensitive local notification at the end of the rest
  timer; cancelled on skip, finish, discard or close.
- **Exercise detail.** Muscles, equipment, family and seed ratio, plus the lifter's
  own history for that exercise.
- **Weekday scheduling.** A plan day may carry a weekday. `suggestedDay(on:)` offers
  the unfinished day scheduled for that weekday, else the next unfinished day, and
  `isRestDay(on:)` flags the latter so Today can say so. The engine's own notion of a
  week (all days done → next week) is unchanged; weekdays only steer which day is
  offered first.
- **Rep-max table.** `TM × percent(reps)` from the same RTS chart as the e1RM
  estimate, shown as "what you could lift" — never prescribed.
- **Ordering invariant.** `AppStore.logs` is newest-first. `chronological` /
  `newestFirst` detect that and reverse in O(n) instead of sorting; prescriptions are
  memoized per day on (plan, day, log count, newest log id).

## Edge-case review (December 2026)

A pass over rounding, boundaries and unit handling, with tests in
`AdaptiveRIRTests/EngineEdgeCaseTests.swift` and the files beside it. The
methodology (tables, adjustment rules, deloads) is unchanged.

- **Half-way loads round up.** `LoadRounding.round` snaps the quotient to nine
  decimals first, so 70 % of 87.5 kg is 62.5 kg (as the sheet's MROUND gives),
  not 60 kg. 0.7 is not exact in binary and the product arrived as 61.2499….
- **Barbell lifts never go under the bar.** `PlanEngine.prescription(…, bar:)`
  holds main and variation lifts at the empty-bar weight (Profile setting, else
  the unit's standard bar); a lift with no max still reads 0, "pick a weight".
- **Unit switches keep maxes to hundredths** (`UnitConversion.convertMax`)
  instead of the nearest half unit, so kg → lb → kg no longer moves a max.
- **Bodyweight accessories progress.** Pull-ups, dips and push-ups climb the rep
  range at weight 0; topping the range adds one increment of external load.
- **Hand-edited maxes are validated** (`PlanEngine.settingMax`): finite, above
  zero, at most 99,999.
- **Plate numbers keep their quarter**: a 1.25 kg plate reads "1.25", not "1.2".

Known and left alone: a main lift with no completed sets (a partial session that
skipped it entirely) produces no adjustment, rather than the sheet's −5 %.

## A lighter last set raised the max (9 November 2026)

Found while training with the app. Added to this repository on 27 December 2026.

**What happened.** The planned last set was 160 lb × 7 with 3 reps in reserve. The set
done was 135 lb × 7 with 4 in reserve, and the training max went up 0.5%. The
calculator compared only the two RIR numbers (4 against 3) and ignored that the
weight had dropped by 25 lb.

**The conversion now used.** When the weight or reps of the last set differ from the
plan, `PlanEngine.effectiveRIR` first restates the set at the planned weight and reps,
using Epley:

- e1RM = weight lifted × (1 + (reps done + RIR) / 30)
- effective RIR = 30 × (e1RM / planned weight − 1) − planned reps, rounded to a whole rep

The adjustment table then reads the effective RIR. For the set above, e1RM is
135 × (1 + 11/30) = 184.5 lb. At 160 lb that is 4.6 reps to failure against 7 planned,
an effective RIR of −2. That is below the target of 3, so the max goes down 2%.

A set done as planned is read exactly as before. So is a set with no planned weight.
The conversion is an addition to the program; the adjustment table is unchanged. The
e1RM shown in History and Trends still comes from the RTS chart.

**Limits.**

- The top chip is "5+" and is read as 5, so a much lighter set that was very easy can
  still be converted below target.
- Training maxes already saved are not recalculated. History and Trends compute their
  adjustment figures from the logged sets, so for an earlier session with a changed
  weight or reps they can differ from the change applied at the time.

The same day's fixes also keep a main or variation lift open until its last set is
rated, ask before finishing with unticked sets, label the rest timer, and show RIR
only on the last set in History.
