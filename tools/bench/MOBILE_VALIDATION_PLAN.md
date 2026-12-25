# Mobile validation plan (draft for review, 2026-12-25)

**Nothing in this plan has been started or approved.** No phone was connected to write it. It uses existing logs, the code and public documentation only.

## Recommendation
1. **Do stage 0 first: everything that needs no phone.** It closes most of the open functional questions.
2. **Then decide on stage 1: about three minutes of ordinary play on the S10.** It checks that loading, cockpit and returning to the app work. It measures no speed.
3. **Do not plan stage 2 (a speed comparison on the phone) now.** Within safe limits it can only show differences of about 4% or more in the best driving scene. Whether the changes reach that on the S10 is unknown.
4. **Never repeat the 15-minute heat run**, and make no claim about battery, heat or phone speed. If safe evidence is not possible, these claims stay open.

## What our own data says about heat
| Fact from the S10 logs | Consequence |
|---|---|
| Unplugged, default 30 FPS setting, heavy traffic: 26.2 C at the start, 30 C after about 2 minutes, 31 C in under 3, 33 C after about 4 | Even normal play leaves a cautious range within minutes |
| Lowest battery temperature at which the phone was clearly slowing its GPU: about 33 C, while charging | The limit must be well below 33 C |
| Unplugged run: GPU slowed at 36.5 C, first Android warning at 39.5 C | Never go near these again |
| One 40 s driving run: +1.0 C (median), +1.5 C at most. Cooling: 0.4-0.5 C per minute | Each short run needs a pause of several minutes |
| 62 of the 63 old performance runs started above 28 C | The old test plan must not be reused |

Battery temperature is not the temperature of the surface or the chip. The limits below are deliberately cautious choices, not manufacturer values. Samsung gives 0-35 C as the range for the *surroundings*, and advises to stop and let a hot phone cool down ([Samsung](https://www.samsung.com/us/support/answer/ANS00076952/)).

## What is compared
| | A: original | B: current |
|---|---|---|
| Game code | `bc66700` = live version (Android code 74) | `760b2a5` (later commits change tests, tools and reports only) |
| Archived test app | `flowline-bench-1078f4f.apk`, same game files. SHA-256 `348c17bc18af6d6aecb7a238aa6db65ac071de9c732ba6322adb7cb6df23d1c7` | not built |
| Contains | - | A1, A2, A3, B2, B3, B5, B6, `building_night`, `road_lines` |

**The archived app is evidence, not a test partner.** It has no view check, so today's phone tool would reject its driving results. For any comparison, A and B must both be built again with the same tools and the same probe.

**New results may not be compared with the old S10 numbers.** The old runs were made while charging, with adaptive brightness and at about 60% charge.

### Matrix
| Question | A | B | Method without a phone | What only a phone can answer |
|---|---|---|---|---|
| Loading screen visible early (A1) | 17+ s of nothing on the S10 | expected: early | Emulator, PC with empty caches | Real loading time |
| Leaving during loading (A1) | black screen, 3 of 3 | expected: recovers | Emulator | S10 graphics driver |
| Shadow switch freeze (A2) | about 2.3 s on the S10 | expected: gone | PC, number of late shaders | Freeze length on the S10 |
| First cockpit look (A3) | 2.6 s on the PC | 0.16 s on the PC | PC, number of late shaders | Freeze length on the S10 |
| First launch time | 19 s on the S10 | **expected: longer.** PC: about 21 s before A1, about 32 s now, from separate test series | PC, same series | Real loading time |
| GPU work per frame | - | expected: less | PC timing, triangles, draw calls, Arm's offline tool | Real gain |
| Memory | about 560-620 MB on the S10 | PC: +1-2 MB for A3 | PC, emulator | Real app memory |
| Picture | - | the same on the PC | PC pictures | Phone screen and driver |
| Battery, heat, long play | 15 min, one run | - | none | **Not planned** |

## Stage 0: without a phone
Each step needs approval to start. No game code changes.

| | Step | Answers | Passes when |
|---|---|---|---|
| 0.1 | **A against B on the PC, all changes together.** They were only ever measured one by one. Both renderers, all scenes, start-up with empty and full caches | Total effect, and hidden losses between changes | No scene slower beyond noise. Savings are never added up from single reports |
| 0.2 | **Emulator with B.** It has not been used since A1, A2 and B2, so A3, B3, B5, B6 and the shader pair have never run on Android. First launch, leaving at several moments, cockpit, garage, night, pause | Does everything work on Android | No error, no black screen, right view |
| 0.3 | **Old save into new version**, in the emulator: a prepared save of A opened with B | Is progress safe in an update | Cash, cars, paint and settings unchanged |
| 0.4 | **Arm's Mali Offline Compiler** for the S10's chip family (Mali-G76). It estimates cycles per shader from the code. Needs a download, which is a separate approval | Direction of the shader changes on this GPU, and more on `building_full` | Report only. It assumes the simplest texture filtering, so it gives no frame times ([Arm](https://learn.arm.com/learning-paths/mobile-graphics-and-gaming/ams/malioc/)) |
| 0.5 | **Replay the recorded S10 frame rates** through the automatic quality logic, in a test | Would C1 react in time, without jumping back and forth | See gate Q |
| 0.6 | **Android vitals** in the Play Console, read by the owner: slow sessions of the *live* version | How A runs for real players | Information only. May show nothing with few players, and counts only after the first minute ([Google](https://developer.android.com/games/optimize/vitals/slow-session)) |

The emulator draws with the PC's graphics card. Its speed says nothing about a phone, and Android's own benchmark guide asks for real devices ([guide](https://android.googlesource.com/platform/frameworks/support/+/870f4590b5d3749d6275497c30a1520998372e42/benchmark/docs/macrobenchmark.md)).

## Stage 1: short check in ordinary use (separate approval)
**Purpose:** does version B load and work on a real S10? No speed measurement, no measuring tool, no load test.

**Conditions**
- A responsible adult is present the whole time.
- The phone is undamaged and not swollen, feels cool, is not charging and is at 30-80% charge.
- Normal room, at most about 25 C, no sun, on a table or in the hand. No other game before it.
- All phone settings stay as they are. Battery Saver or a game booster is noted, not changed.

**Course: at most 3 minutes with the app open, once**
1. Open **FLOWLINE Bench** for the first time. Note with a watch when the loading screen appears and when the menu appears.
2. Drive about 30 seconds, change to the cockpit once, look for a freeze.
3. Go to the home screen, return, look for a black screen.
4. Close the app. Finished. No second round on the same day.

**Stop at once** if the phone feels warmer than in everyday use, shows any warning, dims the screen by itself, stutters more and more, or loading takes over 60 seconds. Close the app and let the phone rest. A stop is a valid result and is not repeated.

**Two points the owner must know before approving**
- Installing a test app needs a phone permission: USB debugging, or "install unknown apps". That is a change to the phone's settings and is **not covered** by today's approval.
- Leaving *during* loading is tested in the emulator only.

**iPhone:** no check for now. There is no separate test app, so TestFlight would replace the live app.

## Stage 2: speed comparison on the S10 (deferred, not requested)
Written down only so that the limits are clear before anyone asks for it.

- **Limits:** start at 28 C or below. End the session at 31 C battery or case, after a rise of 3 C, at any Android warning, any Samsung power limit, or a GPU slowdown. At most 4 runs of 40 s per session, order A B B A, with pauses back to 28 C. One session, not charging.
- **Default 30 FPS setting only.** No uncapped or 60 FPS runs: they add load. A lower fixed resolution would be better still, because the GPU is then not full and its load can show a saving. That needs a new option in the test app.

**What it could show.** Smallest difference that stands out from the noise (95%), estimated from three old uncapped runs per scene. Real tests need more, because three runs are few and these limits differ:

| Scene | 2 runs per version | 3 runs per version |
|---|---|---|
| Garage | 3.8% | 2.0% |
| Dense traffic | 4.0% | 2.1% |
| Tunnel | 6.0% | 3.2% |
| Night | 8.6% | 4.5% |
| Day | 22% | 12% |

The day scene is this uncertain because its route and traffic differ from run to run. The 1-3% of the shader pair alone **cannot be shown safely** on the phone.

## What distorts a comparison
| Factor | Known effect | Handling |
|---|---|---|
| Heat and GPU speed | Slowed GPU halves the FPS | Record both, stop instead of continuing |
| Charging | Deep GPU cuts were seen only while charging; the cause is not proven | Never charge during a test. No charging experiments |
| Brightness | Adds heat and drain | Record it, do not change it |
| Caches | First launch 19 s, later about 2 s | Compare first with first, later with later |
| Automatic quality | Changes resolution and shadows during a run; in A the freeze also misleads it | Compare speed only at equal resolution and shadows |
| Scene and traffic | Same seed, but not the same traffic: 255,000-318,000 triangles in "day" | Fixed district, or a frozen scene |
| Player car | Vortex in the old runs, Vanta in most PC tests | Name it, use one car. B2 and B6 only count with Vantas in traffic |
| Test tool | The probe itself costs time, and differs between versions | Same probe in A and B |
| Order, time of day | Later runs are warmer | A B B A |

## What cannot be measured safely or reliably
- **Battery life, heat and speed in long play.** This needs exactly the long load that is ruled out. Short runs may not be projected onto it.
- **Whether 23 ms per frame prevents the heat warning.** It stays a hypothesis.
- **GPU milliseconds on the S10.** Its OpenGL driver does not report them; only load and clock are readable.
- **Savings of 1-3%**, and the share of each single change.
- **Other phones and iPhones.** One S10 says nothing about them.

## Saves and the live app
- The test app has its own package name, its own save and no cloud backup. It is installed beside the game and never over it.
- Never uninstall, clear or update the live app, and never install B under the live app's name or through a store test track.
- Before any installation: check that the package name ends in `.bench`, and note the live app's version. Afterwards: the live app opens with the same cash and cars.
- The old test app from December may still be on the S10. It would have to be removed first (the test app only), or stage 1 would not be a true first launch.
- The probe deletes the **test app's** save when it is started with a test name. The live save is out of its reach.

## Gates
"Fail" always means: stop, report, no wider testing.

| Gate | Needed | Then allowed |
|---|---|---|
| **S: safety** | Owner's approval for each stage, the conditions above, tool limits lowered (see below) | Stage 1, once |
| **Q1: automatic quality (C1, C2) on the PC** | 0.5 passes: reacts before 30 FPS is missed, at most one step at a time, never back and forth in the replay. The owner accepts pictures at 1573x745 enlarged to phone size, still and moving | Put C1 or C2 on the branch, off in releases |
| **Q2: automatic quality in a release** | Q1 and a passed stage 1 with that version | A release decision by the owner. Text may say "keeps the frame rate steadier" only if a phone has shown it |
| **C3: reacting to temperature** | Tested only with *simulated* warnings in the emulator. Android's test command for this exists, but whether our emulator follows it is not yet checked | Nothing on a phone. No heating to trigger it |
| **P1: Apex modelling** | The approved limits (52,000 triangles, 58,000 at most; 30 surfaces; 45 draw calls in the chase test). Compared with the Vortex on the PC: not slower beyond noise | Blockout and pictures for approval, if the owner wants it before phone tests |
| **P2: Apex in the garage list** | The owner's earlier rule: all quality **and performance** tests passed | **Stays closed while phone tests are deferred**, unless the owner changes the rule |
| **R: release and claims** | Stages 0 and 1 passed, or the owner accepts the open risk in writing | Release decision. No words about battery, heat or phone speed |

**Do not spend the PC savings on Apex.** Until a phone has confirmed them, its limits stay as approved. The heavy-traffic target needs 15-45% less work, and nothing so far shows that the changes deliver that.

## Reproducibility gaps
Nothing below has been changed yet. All of it is test tooling, not game code.

| Gap | Proposed remedy |
|---|---|
| **The phone tool allows too much:** it stops only at 42 C battery or 43 C case, or at a warning. It does not stop at a GPU slowdown or power limit, continues warm after 15 minutes of waiting, and still offers the 2.5-hour and 30-minute tests | Before any phone use: the limits of stage 2, stop on slowdown, no start while charging, both long tests removed. Test with recorded data, without a phone |
| [PHONE_TESTING.md](PHONE_TESTING.md) still describes those tests and asks to change settings | Mark parts 4-7 as withdrawn |
| Start-up series, behaviour check and picture check of separate builds used temporary scripts | Add them to `tools/bench`, with one command each |
| Today's comparison tools were never tried on version A | First step of 0.1. If they do not fit, adapt the tool, not the game |
| Phone scenes "day", "night" and "cockpit" have no fixed district | Fix it, or freeze the scene as on the PC |
| iPhone-type timing: identical copies differ by up to 16%, cause unknown. The older single-shader figures may contain it | Compare whole builds only. Do not quote the old figures for these two changes |
| Not settled on the PC: the OpenGL mirror, dense traffic on the iPhone type, one 45 ms frame in the first normal launch | Keep as open. Repeat normal launches in 0.1 |
| Reviews are based on reports, not on independent runs | Commands and commit in every report; raw logs stay private |

## Decisions for the reviewer and the owner
1. Is stage 0 approved, and which steps? My suggestion: 0.1 to 0.3 and 0.5, with the tool fixes first.
2. May Arm's free offline tool be downloaded for 0.4?
3. Stage 1 is **not** requested now. Decide after stage 0.
4. Does gate P2 stay as it is, although it keeps Apex out of the garage list while phone tests are deferred?
