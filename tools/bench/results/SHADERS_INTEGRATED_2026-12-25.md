# `building_night` and `road_lines` in the game: combined result

Tested 2026-12-25 on PC. **Not measured on a phone.** Game change: `760b2a5`, on top of `1f5199c` (game code the same as `50e39d9`). Only [building.gdshader](../../../shaders/building.gdshader) and [road.gdshader](../../../shaders/road.gdshader) changed, exactly as in the two approved patches. `building_full` and `road_rough_packed` are not in the game.

## Result
- **Together they save about 0.6-2.1% GPU time with OpenGL (Android) and 0.7-3.6% on the iPhone type.** The countryside gains nothing. CPU time and draw calls do not change.
- **The picture is the same**: at most 2 of 255 steps (OpenGL) or 3 (iPhone type), in single pixels.
- **Nothing else changed**: start-up, shaders built, memory, saves, pause, cameras and quality settings behave as before. All 126 automated tests pass.
- The gain is real but small, and will not be felt on its own.

## Time: old build against new build
Two complete builds started in turn (old, new, new, old, old, new), each with only its own shaders, 1500 frames per run. Median of three runs, in ms. "Clear" means that every run of the new build was faster than every run of the old one.

**OpenGL**

| Scene | GPU before | after | Saving | Clear | p95 | p99 | Whole frame |
|---|---|---|---|---|---|---|---|
| City, day | 0.752 | 0.742 | **1.3%** | yes | 0.776 > 0.764 | 0.816 > 0.803 | 1.775 > 1.758 |
| City, sunset | 0.750 | 0.744 | 0.8% | no | 0.773 > 0.765 | 0.809 > 0.805 | 1.811 > 1.796 |
| City, night | 0.807 | 0.799 | **1.0%** | yes | 0.831 > 0.822 | 0.869 > 0.861 | 1.863 > 1.865 |
| Tunnel | 0.708 | 0.703 | 0.7% | no | 0.727 > 0.720 | 0.751 > 0.748 | 1.305 > 1.298 |
| Cockpit, day | 0.820 | 0.812 | **1.0%** | yes | 0.845 > 0.835 | 0.914 > 0.911 | 1.835 > 1.838 |
| Cockpit, night | 0.863 | 0.858 | 0.6% | no | 0.886 > 0.878 | 0.957 > 0.957 | 1.921 > 1.945 |
| Countryside, day | 0.761 | 0.761 | 0.0% | no | 0.782 > 0.782 | 0.825 > 0.826 | 1.643 > 1.659 |
| Garage | 0.655 | 0.641 | **2.1%** | yes | 0.668 > 0.654 | 0.703 > 0.687 | 1.100 > 1.089 |
| City, day, 2280x1080 | 1.233 | 1.214 | **1.5%** | yes | 1.255 > 1.238 | 1.303 > 1.286 | 1.770 > 1.771 |

**iPhone type**

| Scene | GPU before | after | Saving | Clear | p95 | p99 | Whole frame |
|---|---|---|---|---|---|---|---|
| City, day | 0.762 | 0.740 | **2.9%** | yes | 0.765 > 0.743 | 0.775 > 0.756 | 1.045 > 1.023 |
| City, sunset | 0.776 | 0.767 | **1.2%** | yes | 0.779 > 0.769 | 0.783 > 0.780 | 1.059 > 1.048 |
| City, night | 0.924 | 0.906 | **1.9%** | yes | 0.931 > 0.910 | 0.938 > 0.915 | 1.211 > 1.189 |
| Tunnel | 0.807 | 0.801 | **0.7%** | yes | 0.812 > 0.805 | 0.818 > 0.811 | 1.098 > 1.085 |
| Cockpit, day | 1.133 | 1.100 | **2.9%** | yes | 1.153 > 1.134 | 1.160 > 1.136 | 1.427 > 1.402 |
| Cockpit, night | 1.340 | 1.315 | **1.9%** | yes | 1.379 > 1.354 | 1.399 > 1.360 | 1.639 > 1.609 |
| Countryside, day | 0.660 | 0.660 | 0.0% | no | 0.663 > 0.663 | 0.670 > 0.668 | 0.944 > 0.951 |
| Garage | 0.629 | 0.612 | **2.7%** | yes | 0.631 > 0.613 | 0.643 > 0.615 | 0.919 > 0.904 |
| City, day, 2280x1080 | 1.377 | 1.328 | **3.6%** | yes | 1.401 > 1.363 | 1.408 > 1.370 | 1.705 > 1.654 |

- Render CPU time stays within 2% either way with OpenGL (1.460 > 1.444 ms by day) and within 0.007 ms on the iPhone type: noise.
- The whole frame follows the GPU on the iPhone type. With OpenGL the CPU sets the pace here, so the GPU saving does not show in the frame.
- The cars stop within 15 cm of each other in all runs, so a few draw calls differ (540 against 541).

## The same shaders compared inside one program
Frozen game, exactly the same position, 6 blocks with three identical copies of each version. This is the stricter method for OpenGL, and the only valid one for dense traffic.

| OpenGL | Saving | Faster in | Noise* | | OpenGL | Saving | Faster in | Noise* |
|---|---|---|---|---|---|---|---|---|
| City, day | 1.4% | 18/18 | 0.0% | | Cockpit, night | 0.4% | 17/18 | 0.0% |
| City, sunset | 0.5% | 18/18 | 0.0% | | **Dense traffic** | 1.5% | 18/18 | 0.0% |
| City, night | 1.3% | 18/18 | 0.1% | | Countryside | 0.2% | 13/18 | 0.0% |
| Tunnel | 0.7% | 18/18 | 0.0% | | Garage | 2.2% | 18/18 | 0.1% |
| Cockpit, day | 0.7% | 18/18 | 0.0% | | 2280x1080 | 2.0% | 18/18 | 0.1% |

*Difference between two sets of identical copies. Draw calls are equal within each comparison (424 by day, 597 in dense traffic).

**On the iPhone type this method is not reliable for the pair.** In most scenes, the first of the three identical copies ran up to 16% slower for the whole run, for the old and the new shaders alike. Making other versions first did not help, and the cause is not known. That is why the two builds were compared directly. In dense traffic the pair saved 0.1% over all three copies, and 2.4% over the two copies that agree (0.841 > 0.820 ms). Separate builds do not work there: they stop up to 90 m apart, in different traffic.

## Mirrors
The mirror picture is too small to time, so it was enlarged six times and drawn in every frame. That is far more than in the game: it shows a direction, not a real cost.

| | By day | By night |
|---|---|---|
| iPhone type, 3 runs each | 0.440 > 0.426 ms, 3.2%, clear | 0.533 > 0.523 ms, 1.9%, clear |
| OpenGL, first series, 3 runs each | **1.9% slower** in all runs | **2.6% slower** in all runs |
| OpenGL, repeated, 8 runs each | 1.2% faster, runs overlap | 0.2% faster, runs overlap |

**The OpenGL mirror cannot be judged on this PC.** Single runs of the same build differ by 5-7%, and even a shader without any work of its own shows no gain there. The slowdown of the first series did not come back with more runs.

## Start-up
Old and new build in turn, empty caches for a first launch. The drive includes braking, a tunnel, the change to the cockpit, shadows off and on, and night.

| | Before | After |
|---|---|---|
| First picture, first launch, OpenGL | 2.13-2.22 s | 2.17-2.23 s |
| Ready to drive, first launch, OpenGL (3 runs) | 31.8, 31.9, 32.0 s | 31.9, 32.0, 32.1 s |
| Ready to drive, normal launch, OpenGL (2 runs) | 4.8, 5.0 s | 4.8, 5.1 s |
| Ready to drive, first launch, iPhone type (2 runs) | 6.7, 6.8 s | 6.6, 6.6 s |
| Shaders built while loading / later, OpenGL | 392 / 21-22 | 392 / 21-22 |
| Longest frame after loading, first launch, OpenGL | 158-164 ms | 158-169 ms |
| Longest frame after loading, normal launch, OpenGL | 21, 25 ms | 22, 45 ms |
| Longest frame after loading, first launch, iPhone type | 707, 710 ms | 687, 698 ms |
| Engine / video memory, OpenGL | 90-91 / 145 MB | 90 / 145 MB |
| Engine / video memory, iPhone type | 147-149 / 225 MB | 149 / 225 MB |

The 45 ms frame is one late shader in the first normal launch, so the warm-up steps (A1, A2, A3, B5) still cover the changed shaders. Leaving and returning to the app in every frame of loading works on both builds (ready after 33.3 s, no errors).

## Picture
- **Stills**, same position, both renderers: day, sunset, night, lamps at 10% and 50%; chase, low over the road, 35 and 90 degrees to both sides, tunnel; several places, two-way road, countryside, real cockpit. At most 2 of 255 steps with OpenGL, 3 on the iPhone type.
- **Moving**: 0.4 m steps past lane edges and facades, and 1.5 m steps through a tunnel entrance, day and night. Same limits, and the change from picture to picture is the same: no new flicker at lines, edges or seams.
- **Two separate builds**, 13 views each (menu; Vanta, Vortex and Raptor; day and night; chase and cockpit), same save: the old and new build differ in at most 0.14% of the pixels. Two runs of the same build differ just as much. These are mostly distant billboards, whose drawing order changes from run to run.

## Behaviour
Old and new build with the same save, on both renderers: high quality with the Vanta, low quality with the Raptor (OpenGL) and the Vortex (iPhone type). Menu, race, leaving and returning to the app, pause, automatic shadow drop, camera changes and the written save are the same. One line differed in two of the four pairs: whether the mirror was drawing in that very frame, which alternates by design.

Two new tests guard what the shortcuts rely on: night lighting only when something is lit, and four lanes for the two-way lines. They were not part of the patches.

## Limits
- No claim for the S10, an iPhone, Metal, battery or heat. The iPhone type ran on a PC graphics card.
- 1-3% on a PC says little about the size of the gain on a phone. The heavy-traffic scene on the S10 needs 15-45% less.
- On the iPhone type, the figures in the [earlier report](SHADERS_2026-12-25.md) came from the one-program method and may contain the same copy effect. The table above replaces them for these two changes.

## Repeat
Nothing else may run on the PC. Old against new, `METHOD=mobile` for the iPhone type:

`for r in 1f5199c 760b2a5 760b2a5 1f5199c 1f5199c 760b2a5; do bash tools/bench/material_check.sh $r --play --autopilot --seed=5 --env=day --district=city --cam=near --mp-after=4 --mp-mat=pair --mp-own=day,sunset,night,tunnel; done`

- Cockpit: `--cam=cockpit --mp-own=day,night,mirror-day,mirror-night`. Countryside: `--district=country --mp-own=day`. Garage: `--screen=garage` without `--play --autopilot`. Size: `RES=2280x1080`.
- In one program: `bash tools/bench/material_check.sh 1f5199c --play --autopilot --seed=5 --env=day --district=city --cam=near --mp-blocks=6 --mp-mat=pair --mp-set=pair`, for dense traffic with `--mp-dense --mp-after=20`.
- Pictures: the same with `--no-hud --mp-look`, moving with `--mp-move=0.4`, through the tunnel entrance with `--mp-tunnel --mp-move=1.5`.

The start-up, behaviour and separate-build picture checks used temporary scripts that are not in the repository.

Undo: `git revert 760b2a5`, together with the two tests in `tests/test_road_building_shaders.gd`.
