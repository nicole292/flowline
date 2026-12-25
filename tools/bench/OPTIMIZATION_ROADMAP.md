# FLOWLINE optimization roadmap (updated 2026-12-25)

**Status: stage A (fixes 1 and 2) is implemented on `vehicle-upgrade` and tested on PC and emulator, not yet on a phone: [results](results/A1_A2_STARTUP_2026-12-24.md). Stage B is measured, and what was worth it is on the branch (PC only). Stage C is a proposal. Phone tests are on hold: [plan](MOBILE_VALIDATION_PLAN.md).** `main`, the live game and all car models are unchanged.

Evidence: [performance baseline](results/S10_BASELINE_2026-12-23.md), [battery baseline](results/S10_BATTERY30_2026-12-24.md), and the PC experiment below.

## The core problem
At the default 30 FPS setting the S10's GPU is close to fully loaded in heavy traffic (median 100%) and still misses 30 FPS. The likely chain: with no idle time the GPU stays at full speed and power, heats up, is slowed down, and then has even less in reserve.

**So the goal is headroom, not more FPS.** Proposed target for the heavy traffic scene:

> **At most 23 ms per frame at 702 MHz.** That is about 28 ms at the reduced 572 MHz, which still fits 30 FPS (33.3 ms) with some 15% to spare.

| Heavy traffic by day, S10 | Frame time | Reduction needed |
|---|---|---|
| Full phone resolution, 2120x1004 | 42 ms | 45% |
| Resolution during the battery test, 1892x896 | about 35 ms | 34% |
| Lowest automatic resolution, 1573x745 | about 27 ms | 15% |

Even the lowest automatic resolution is not enough in heavy traffic. Resolution and real savings are both needed. Whether 23 ms also prevents the heat warning is unknown, and no sustained test is planned.

## Where the GPU time goes
**On the S10 (night, same road and traffic, no frame cap):** 38 ms at full resolution, 25 ms at half the pixels, 22 ms at a quarter. Roughly 60% depends on pixels, 40% (about 15 ms) does not: triangles, draw calls, shadows, CPU.

**On the PC (throwaway copy, one frozen frame, one effect switched at a time, OpenGL).** Read this as relative cost only: a desktop GPU is not a phone GPU, and phone chips are usually more sensitive to triangles and to extra full-screen passes.

| Switched off or simplified | Day | Night | Cockpit | Garage | Visible? |
|---|---|---|---|---|---|
| Glow (bloom) | 10% | 10% | 9% | 11% | Yes: lamps lose their bloom, and on OpenGL everything brighter than white is cut (B4) |
| Building material -> flat | 7% | 8% | 3% | 20% | Yes (cost check only) |
| Road material -> flat | 7% | 7% | 4% | 22% | Yes (cost check only) |
| Terrain material -> flat | 3% | 3% | 2% | 0% | Yes (cost check only) |
| Car paint -> flat | 2% | 2% | 1% | 2% | Yes (cost check only) |
| All scenery hidden | - | 53% | 29% | 53% | Yes (cost check only) |
| Colour adjustment | 3% | 2% | 2% | 2% | Yes at night |
| Room interiors by day | 1% | 0% | 0% | 1% | No |
| Texture filtering 8x -> 4x | 0% | 0% | 0% | 0% | Not in these frames |
| Shadow map 2048 -> 1024 | 2% | 2% | 2% | 2% | Shadow edges |
| View distance 900 -> 600 m | 2% | 1% | 1% | 1% | Far objects |

Rows overlap and do not add up. Drawing either cockpit mirror in a frame made that frame about 18% longer on the PC, mostly outside the GPU time measured here.

**Triangles in a typical city frame: about 260,000-275,000 (PC)**

| Part | Triangles |
|---|---|
| Traffic, 15 cars | 97,000 |
| Player car, shadow included | 51,000 |
| Guardrail posts and lamp poles | 57,000, of which **38,000 only for shadows** |

The posts and poles are two objects of 770 m each. Both are drawn again for each of the two shadow ranges, although shadows end 60 m ahead. Drawing shadows only for the near ones should look the same. On the PC this saved nothing measurable (0.1%); the S10 has to decide.

## Proposed order

### Stage A: correctness (implemented 2026-12-24, awaiting review and a phone test)
| | Change | Heat benefit | Risk | Look |
|---|---|---|---|---|
| A1 | Fix 1: shader warm-up spread over frames, visible loading screen | None directly | Low-medium | Same |
| A2 | Fix 2: prepare the shadows-off shaders | Indirect: automatic quality stops making wrong decisions after the freeze | Low | Same |
| A3 | **Done on PC, provisional until a phone test**: prepare the cockpit's shaders too (full version). View check for all benchmarks: done | None directly | Low; first launch 5.9 s longer on PC: [results](results/COCKPIT_WARMUP_INTEGRATED_2026-12-25.md) | Same |

A2 should come before any change to automatic quality, because the freeze falsifies its measurements.

### Stage B: savings that should not be visible
| | Change | Expected benefit | Risk |
|---|---|---|---|
| B1 | **Measured, not adopted**: roadside shadows only near the car | 21,000 fewer triangles, invisible, but at most 0.003 ms of 0.8 ms on PC: [results](results/ROADSIDE_SHADOWS_2026-12-24.md). Worth one comparison on the S10 | Low |
| B2 | **Done** (`6c1f1af`): Vanta traffic body drawn twice | 18,038 fewer triangles per Vanta near, about 13,000 far: [results](results/VANTA_2026-12-24.md). Phone effect unknown | Low |
| B6 | **Done** (`a31349a`): traffic Vanta gets lighter with distance | 12,679 fewer triangles per Vanta at 45 m: [results](results/VANTA_LOD_2026-12-24.md). Phone effect unknown | Low |
| B3 | **Done** (`68e21eb`): rooms worked out only behind their glass, not skipped by day (they are faintly visible) | About 1% less GPU time in the city on PC, nothing in the countryside: [results](results/ROOMS_2026-12-25.md). Phone effect unknown | Low |
| B5 | **Done** (`a5c88ed`): headlight sources hidden while dark | 7-9% less GPU time by day on PC with OpenGL, 18-20% on the iPhone type: [results](results/HEADLIGHTS_2026-12-24.md). Phone effect unknown | Low-medium: loading about 0.2 s longer, first launch about 1 s |
| B4 | **Measured, nothing changed**: cheaper glow | OpenGL offers no cheaper glow. iPhone type: at most 0.7%, visible at night: [results](results/GLOW_2026-12-25.md) | - |
| Road and building shaders | **Done** (`760b2a5`): night lighting of buildings and hidden lane lines are no longer worked out where nobody sees them. Two further candidates are only proposed | Same picture. On PC 0.6-2.1% less GPU time with OpenGL, 0.7-3.6% on the iPhone type, nothing in the countryside: [results](results/SHADERS_INTEGRATED_2026-12-25.md), [all candidates](results/SHADERS_2026-12-25.md). Phone effect unknown | Low |

### Stage C: use the GPU less when it is overloaded
| | Change | Expected benefit | Risk | Look |
|---|---|---|---|---|
| C1 | Fix 3: with the 30 setting, lower the resolution before 30 FPS is missed, not at 24 | **Largest proven lever**: 42 -> 27 ms in heavy traffic | Low | Softer 3D picture on phones that need it, HUD stays sharp |
| C2 | Fix 4: the same in the garage and menus | Garage reached 60 FPS at a quarter of the pixels | Low | Softer, more noticeable on a slow close-up |
| C3 | React to rising temperature before the phone slows itself down | Could avoid sudden drops; needs research into what Android reports | Medium | As C1 |
| C4 | Fix 5: update cockpit mirrors less often | Cockpit only; the cause still needs confirming on the S10 | Low-medium | Mirrors less fluid |

**C1 and C2 are not free visually.** The S10 would often show 745 lines of 3D detail instead of 1004, stretched without sharpening. They need side-by-side phone pictures and the owner's approval.

### Not worth doing now
Lower texture filtering, smaller shadow maps, shorter view distance, simpler car paint: 0-3% on the PC, with a visible cost.

## Phone tests: on hold
**The earlier list (switch tests, and a repeat of the unplugged 30 FPS run) is withdrawn.** The S10 gave a heat warning in that run. It will not be reproduced, and no test may come near it. The [mobile validation plan](MOBILE_VALIDATION_PLAN.md) replaces the list: first everything that needs no phone, then at most a short check in ordinary use, with separate approval. Until then nothing is claimed about phone speed, battery or heat.

Known limits of the evidence so far:
- All savings are PC measurements, made one change at a time. Original and current version were never compared as a whole.
- CPU time did not measurably improve with the road and building shaders, and the countryside gains nothing from them.
- Not settled on the PC: the OpenGL mirror, dense traffic on the iPhone type, and one 45 ms frame in a normal launch.
- On the iPhone type, identical shader copies differed by up to 16% in some runs. For the shader pair, [the comparison of whole builds](results/SHADERS_INTEGRATED_2026-12-25.md) replaces the older figures.
- The scripts for the start-up series, the behaviour check and the pictures of separate builds are not in the repository yet.
- The reviews rest on these reports, not on independent runs.

Reviewer notes adopted: 23 ms is a provisional target (frequency scaling is not exactly linear); the 27 ms estimate and the 60/40 pixel split are hypotheses; percentage savings are never added together.

The baseline detects about 5% in short runs, so savings of 1-2% must be judged together.

## Rules
One commit per change, each measured alone and together with the others. All raw runs are kept, including slowed and failed ones. No merge to `main`, no release, no Apex modelling without approval.
