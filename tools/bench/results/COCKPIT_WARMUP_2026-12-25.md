# Cockpit warm-up and view check (A3)

Tested 2026-12-25 on PC. **Not measured on a phone.** Baseline: `e923c0e`. The benchmark tools were changed. **The game was not changed:** the fix works, but makes the first launch clearly longer, so it is only proposed here.

**Update, same day:** the full version was approved provisionally and is in the game since `172f010`: [results](COCKPIT_WARMUP_INTEGRATED_2026-12-25.md).

## Result
- **Cause found.** The cockpit is only loaded when the view is first used (since `c94e0db`, because loading it at start froze fresh iPhone installs). So the shader warm-up behind the loading screen never sees it. The first look from the seat on a first launch builds 51 shader versions at once: **a freeze of 2.6-2.8 s**, then one of about 0.5 s.
- My earlier runs hid this: they started in the cockpit, and the probe counted that frame as loading. The 238 and 282 ms seen then are other, later versions (table below), not a sign that B5 or B3 made anything worse.
- **A fix without loading the cockpit exists.** All seven cockpits together use only a handful of surface types that the game does not show before. Small stand-ins with the same material settings, under the road, are enough. No cockpit, no texture and no iPhone change is needed.
- **Its price is loading time** on the first launch, for everyone, also for players who never use the cockpit.

## The two versions (OpenGL, Android type)
First launch with empty caches, chase view, then the camera button to the cockpit after 6 s. Three runs each:

| | Now | Full | Lean |
|---|---|---|---|
| Until ready, first launch | 26.8, 26.5, 26.5 s | 32.4, 32.5, 32.6 s (**+5.9 s**) | 30.9, 31.0, 31.2 s (**+4.4 s**) |
| Until ready, normal launch | 4.7, 4.7, 4.7 s | 5.0, 5.0, 5.1 s (**+0.3 s**) | 4.8, 4.8, 4.8 s (**+0.1 s**) |
| Longest frame of the drive | 2597, 2592, 2579 ms | 156, 165, 157 ms | 158, 167, 168 ms |
| Frame time p95 | 21.0-21.4 ms | 19.5-19.8 ms | 19.5-19.8 ms |
| Frame time p99 | 130-159 ms | 39-47 ms | 38-41 ms |
| Frames over 33 / over 100 ms | 6-7 / 4 | 5-6 / 2 | 4-5 / 2 |
| All frames over 33 ms together | 3.5 s | 0.4-0.5 s | 0.4 s |
| Shaders built while loading / later | 315 / 65 | 397 / 15 | 376 / 15 |
| Engine / video memory at the end | 90 / 145 MB | 91 / 146 MB | 91 / 146 MB |

On a normal launch the shaders come from the phone's storage: no frame over 26 ms in any version. So the freeze happens once per installation, and again whenever the stored shaders are lost.

**Full** covers the cabin with and without sun shadows. **Lean** leaves out the second part, which matters when automatic quality switches the shadows off while driving in the cockpit.

Other first launches, one run each. Longest frame, and all frames over 33 ms together:

| Drive | Now | Full | Lean |
|---|---|---|---|
| Cockpit from the start, braking, tunnel, second run | first frame 2837 ms, then 266 ms / 0.9 s | 79 ms, then 160 ms / 0.5 s | 85 ms, then 159 ms / 0.5 s |
| Cockpit, shadows off and on, then night | 2755 ms / 4.6 s | 171 ms / 0.7 s | 572 ms / 1.3 s |
| - of which: shadows switched off | 546 ms | 69 ms | 572 ms |
| Cockpit, then Vortex, then the Raptor bike | 2778 ms / 4.4 s | 584 ms / 1.0 s | 593 ms / 1.0 s |
| - of which: first frame in the Vortex | 852 ms | under 40 ms | under 40 ms |
| - of which: first frame on the bike | 597 ms | 584 ms | 593 ms |
| Bike selected from the start | 1967 ms / 2.9 s | 161 ms / 0.4 s | not run |
| 30 FPS setting | 2742 ms / 3.5 s | 159 ms / 0.4 s | not run |
| Chase view only, tunnel, second run | 162 ms / 0.5 s | 156 ms / 0.5 s | not run |

- Only the surfaces of the selected kind of vehicle are prepared. Changing from a car to the bike in the same session still costs about 0.6 s once, at the start of the run.
- **What remains in every version, also in the chase view:** a hitch of about 0.16 s some 1.5 s into the first run (one more surface type and its 6 versions), and one of 0.13-0.17 s a few seconds later. They existed before and are a separate task.

## iPhone type
The first cockpit view takes 749 and 757 ms there now, 769 and 737 ms with the full version: no difference, as the change is only active on OpenGL. 73 pipelines are made in that frame. They depend on the real models, and loading those at start is what froze fresh iPhone installs. Not attempted.

## Appearance and robustness (full version)
- 13 fixed pictures (menu; Vanta, Vortex and Raptor; day and night; chase and cockpit) on both renderers. Before and after differ in at most 0.07% of the picture, the same as two runs of one version (moving details such as the clock).
- Leaving and returning to the app in every frame of loading, and starting a run in the middle of loading: no errors, nothing left hidden.
- 124 automated tests pass with either version. One compares the stand-ins with every real cockpit, so a new material cannot be forgotten.

## The view check
`view_guard.gd` is now loaded with every probe, on PC and in the phone test app. It reads the view from what is on screen: active camera and its place, cabin of the right vehicle, car body, mirrors. It stops with exit code 3, and the scripts print NOT VALID, for
- an option that neither the game nor the loaded probe knows (`--view=cockpit`, the old mistake),
- an unknown view, or a view without a race,
- another view on screen than the one asked for.

Tried for real: a correct cockpit run and a correct glow run pass; three wrong commands are refused. `phone_bench.py` rejects a result whose view does not match its scene. That was checked without a phone (`python tools/bench/test_phone_bench.py`), and the test app was not rebuilt. 122 automated tests pass with the tools alone.

## Earlier results checked
| Result | State |
|---|---|
| S10 baseline, cockpit rows | **Valid.** The phone logs contain the lines written while the real cockpit is built in every cockpit run, and in no other run looked at |
| B5 and B3, cockpit rows | Wrong view; already measured again and corrected in [GLOW](GLOW_2026-12-25.md#correction-to-earlier-reports) |
| B1, "cockpit view" rows and pictures | Camera at the driver's eye, **without cabin and mirrors**. The probe now calls it "eye" |
| Vanta fixes B2 and B6, cockpit drives | Most likely the outside view. **Repeated now** in the verified cockpit, first launch, shadows off and on, night, second run: longest later frame 379 ms before, 379 ms with B2, 380 ms with B6; no errors |

## Limits
1. No claim for the S10, an iPhone or Metal. On a phone the freeze and the added loading time may both be longer than here.
2. The emulator was not used.
3. The second table is one run per cell. The first table shows how closely runs repeat (about 0.3 s, 12 ms).

## Repeat
`bash tools/bench/startup_check.sh e923c0e --phone --play --autopilot --seed=5 --env=day --no-daily --no-autopause --sp-view=cockpit@6 --sp-quit=10`, with `PATCH=tools/bench/proposals/A3_lean.patch` or `A3_full.patch` in front for a proposal, `WARM=1` for a normal launch, `METHOD=mobile` for the iPhone type. Also `--cam=cockpit`, `--sp-toggle=7,10`, `--sp-night=13`, `--sp-car=vortex@6,raptor@10`, `--sp-cap=30`, `--sp-keys` (names every late shader version).
