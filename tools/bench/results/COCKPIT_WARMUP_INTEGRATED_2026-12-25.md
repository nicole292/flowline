# Full cockpit warm-up in the game (A3)

Tested 2026-12-25 on PC. **Not measured on a phone.** Before: `470e1f7`. After: `172f010`, the reviewed [A3_full.patch](../proposals/A3_full.patch) and nothing else. Background and cause: [COCKPIT_WARMUP](COCKPIT_WARMUP_2026-12-25.md).

## Result
- The first look from the driver's seat after an install no longer freezes the race: **2.55-2.77 s before, at most 0.17 s after**.
- The shadow switch in the cockpit, a single run before, is now confirmed by three: **542-554 ms before, 68-70 ms after**.
- The first launch takes **5.9 s longer**, a normal launch 0.3 s. That is the cost reviewed.
- No regression found in pictures, camera, mirrors, quality, pause and resume, or the save.

## Repeated runs (OpenGL, Android type)
Three runs each, chase view, then the camera button to the cockpit after 6 s:

| | Before | After |
|---|---|---|
| Until ready, first launch | 26.8, 26.5, 26.3 s | 32.3, 32.4, 32.3 s |
| Until ready, normal launch | 4.7, 4.7, 4.7 s | 5.0, 5.0, 5.0 s |
| First picture on screen, first launch | 2.13-2.18 s | 2.14-2.15 s |
| Longest single frame while loading | 2.77-2.87 s | 2.79-2.82 s |
| Longest frame of the drive | 2586, 2551, 2558 ms | 157, 157, 156 ms |
| p95 / p99 | 20.9-21.4 / 129-157 ms | 19.5-20.1 / 40-41 ms |
| Frames over 33 / over 100 ms | 6-7 / 4 | 5-6 / 2 |
| All frames over 33 ms together | 3.4-3.5 s | 0.4-0.5 s |
| Shaders built while loading / later | 315 / 65 | 397 / 15 |
| Engine / video memory | 91 / 145 MB | 91 / 145-146 MB |

Normal launches have no frame over 25 ms, before or after.

Three first launches each: cockpit after 4 s, sun shadows off and on, then night:

| | Before | After |
|---|---|---|
| Longest frame | 2758, 2750, 2770 ms | 166, 160, 166 ms |
| Frame in which the shadows go | 554, 546, 542 ms | 68, 70, 68 ms |
| Longest frame around nightfall | 405, 407, 695 ms | 146, 118, 104 ms |
| p99 | 160-239 ms | 41-68 ms |
| All frames over 33 ms together | 4.7 s | 0.6-0.8 s |
| Engine / video memory | 91 / 145 MB | 91-93 / 146-147 MB |

## Other first launches, one run each
Longest frame, and all frames over 33 ms together:

| Drive | Before | After |
|---|---|---|
| Cockpit from the start, braking, tunnel, second run | first frame 2834 ms, then 268 ms / 0.9 s | 88 ms, then 166 ms / 0.5 s |
| Cockpit, then Vortex, then the Raptor bike | 2746 ms / 4.4 s | 591 ms / 1.0 s |
| Bike from the start | 2075 ms / 2.8 s | 162 ms / 0.4 s |
| 30 FPS setting | 2743 ms / 3.5 s | 171 ms / 0.5 s |
| Chase view only, braking, tunnel, second run | 160 ms / 0.5 s | 160 ms / 0.5 s |
| iPhone renderer, first cockpit view (2 runs) | 800, 785 ms | 784, 756 ms |

**Loading time checked again.** In this batch, three single runs with the car showed 6.3-7.1 s more loading instead of 5.9 s. Four alternating pairs then gave 25.9-26.4 s before and 31.8-32.2 s after: 5.9 s again. With the bike it is 4.5 s (one run). On the iPhone renderer it is unchanged (6.6-6.8 s).

## Against the reviewed limits
| | Reviewed | Now |
|---|---|---|
| First launch | +5.9 s | +5.9 s |
| Normal launch | +0.3-0.4 s | +0.3 s |
| Engine / video memory | +1 / +1 MB | 0 / +1 MB; **up to +2 / +2 MB** in the shadow and night drive |

The memory figure is slightly above the reviewed one, in that drive only.

## Nothing else changed
- **Scene and settings:** object counts by type, visibility, render layer and lamp masks after loading, then render scale, shadows, camera and cockpit state through a race, leaving the app, resuming, shadow drop, view changes and back to the menu. Four pairs: both renderers, high and low quality, Vanta, and the Raptor on OpenGL. Identical, except one line that caught the bike's mirror in the other half of its every-second-frame update.
- **Save:** a prepared save (cash, cars, paint, plate, settings) came out the same with both versions. The player's own save was not used.
- **Interrupted loading:** leaving and returning in every frame, and starting a run in the middle: no errors, nothing left hidden, same as before.
- **Cockpit loading:** no cockpit exists after loading; it is still built on first use.
- **Pictures:** 13 fixed pictures, two runs per version, both renderers. Before and after differ in at most 0.06% of the pixels on OpenGL and 0.14% on the iPhone renderer. Two runs of one version differ by the same amount.
  - A first round had shown up to 39% on the iPhone renderer. The test drive sometimes stops 6 mm further on, which shifts the whole road slightly. It also happened with the old version (31.5%). The final comparison records the position and uses only pictures from the same place.
- **Tests:** 124 pass, 0 fail. With one material removed on purpose, the new test fails as it should.

## What remains (not touched, as instructed)
- Hitches of 0.13-0.17 s early in the first run, also in the chase view.
- About 0.6 s once when changing from a car to the bike in the same session.
- About 0.8 s for the first cockpit view on the iPhone renderer.

## Limits
No claim for the S10, an iPhone, battery, heat or Metal. On a phone the added loading may be longer than here: to be measured before any release. The emulator was not used.

## Repeat
`bash tools/bench/startup_check.sh 172f010 --phone --play --autopilot --seed=5 --env=day --no-daily --no-autopause --sp-view=cockpit@6 --sp-quit=10`, and the same with `470e1f7`. Other options: see the [first report](COCKPIT_WARMUP_2026-12-25.md#repeat). To take the change out again: `git revert 172f010`.
