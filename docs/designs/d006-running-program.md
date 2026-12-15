# d006 — Running program

Status: **implemented** (time, steps, GPS distance, route, recovery) · Date: 2026-12-15

A run lives on Workout → Programs as program 1. Subscribed timed programs follow it, so 7 Minutes Workout is program 2 when it is the first subscribed program. The run is an open session: the user starts, then stops. It is not a countdown inside `workoutOrder`. The run screen uses the same layout as a timed program: exit, a large mark, the name, a primary-color clock, interval bars, and tap to start or pause.

## Goal

The run always has a duration from start to end, including when:

- GPS or the map cannot be used
- the app is in the background
- the system kills the app
- the phone will not keep the app alive in the background

Distance, steps, and a map appear when that source works. They are not required to start or finish.

## Time

Elapsed time is wall-clock math, not a ticking timer.

On Start, before the clock is shown, Hive stores:

| Field | Role |
|---|---|
| `startedAt` | Wall-clock start |
| `startedElapsedRealtimeMs` | Monotonic time since boot, when the phone exposes it |
| `lastAliveAt` | Last moment the app confirmed the run was still open |
| `pausedMs`, `pauseStartedAt` | Explicit pauses only |
| `status` | `active`, `paused`, `completed`, `interrupted`, `discarded` |

Elapsed = `(endedAt or now) − startedAt − pauses`.

Leaving the screen, locking the phone, or the OS suspending the app does not pause the run. Only Pause does. `lastAliveAt` is written about every 15 seconds and again when the app goes to the background.

`Timer.periodic` only repaints the clock. `wakelock_plus` only keeps the screen on while the run screen is in front.

## When the process was not alive

On the next open, an `active` or `paused` run is recovered.

- **Phone rebooted** (monotonic clock went backwards): finish at `lastAliveAt`. The step counter has reset, so steps from before the reboot are kept and new steps start over.
- **Otherwise** the user chooses:
  - Still running — the gap stays in the duration
  - I stopped — `endedAt` is `lastAliveAt`
  - Discard — nothing is written to workout history

That sheet is the one case wall-clock time cannot see: the user stopped while the process was dead. It is shown once per process, after a cold start. Backgrounding inside the same process keeps the clock going without asking.

## Distance, steps, map

Each source fails on its own.

| Situation | Time | Steps | Distance | Map |
|---|---|---|---|---|
| Screen on, GPS fix | Wall clock | Live | Sum of accepted GPS segments | Street map if tiles load; route shape always |
| App backgrounded and the OS keeps the process | Wall clock | Keeps updating when the sensor can | GPS if the OS still delivers fixes | On return |
| App suspended, no background mode | Exact on resume | Android counter includes the gap. iOS asks the pedometer for steps since `startedAt`, which includes the gap | Hole in the GPS track. No straight line invented across it | Partial route |
| Process killed | `startedAt` still on disk | Same as the row above, read on the next open | Points flushed at the last heartbeat or background | Partial route |
| No GPS, no signal, map offline | Wall clock | If the phone has a counter | Step estimate (0.78 m per step), or none | Route hidden; street map hidden |
| Reboot mid-run | Ends at last heartbeat | Counter reset handled | Track until the last point | Partial route |

GPS points are dropped when accuracy is worse than 30 m, the implied speed is over 8 m/s, or the move is under 3 m (jitter). A gap over 30 seconds starts a new segment and adds no distance.

Distance source is `gps` when any GPS distance exists, otherwise `steps`, otherwise `none`. Step distance is not added on top of GPS.

Android uses the hardware step counter (cumulative since boot): the baseline is stored at the first reading, and the delta survives a killed app. Steps during Pause are removed by moving the baseline forward. iOS uses `CMPedometer.queryPedometerData(from:to:)`, which can answer for the interval even if the app was not running. iOS step totals include steps taken during Pause.

The street map is a summary view of stored points (OpenStreetMap tiles, same template as Chrono Atlas). It is not required during the run. The route shape is drawn from the points on the phone, so it still shows when tiles cannot load. A GPS gap is a break in the line.

Location and motion permissions are requested when a run starts. Denial skips that sensor. Start still works.

A foreground service (Android) or background location (iOS) is a later upgrade. It would only shrink GPS holes while the screen is off.

## Where it is stored

- Active run: Hive box `runSessions`, id pointer `activeRunSessionId` in `app_init_flags`. Same idea as `ActiveWorkoutPersistence`.
- Finished run: a `WorkoutSessionModel` named Run (`additionalData.kind = run`) with `elapsedSeconds`, `distanceMeters`, `distanceSource`, and `steps`. The route stays in `runSessions` and is not copied into the synced workout snapshot.

## Code

| Piece | File |
|---|---|
| Clock, track filter, step math | `lib/models/run_session.dart` |
| Hive read/write and history row | `lib/utils/run_session_store.dart` |
| Heartbeat while a run is acknowledged | `lib/utils/run_session_keeper.dart` |
| Monotonic clock and iOS step query | `lib/utils/run_platform.dart` |
| GPS stream and Android step stream | `lib/utils/run_sensors.dart` |
| Run screen | `lib/screens/run_session_screen.dart` |
| Programs tab, chip 1 | `lib/screens/programs_screen.dart` |
| History duration for a run | `lib/screens/workout_history_screen.dart` |
