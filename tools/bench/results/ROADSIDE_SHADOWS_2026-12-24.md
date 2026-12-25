# Roadside shadows (B1): no change made

Tested 2026-12-24 on PC, baseline `3a4a6d6`. **Not measured on a phone.** The game is unchanged; only the measuring tool is new.

**Result:** the 38,000 unnecessary-looking triangles are real, and most could be left out without a visible difference. But on PC all of them together cost about 0.005 ms of a 0.8 ms frame. The safe cut would save 0.000-0.003 ms on the GPU and nothing measurable on the CPU or in p95/p99. By the agreed rule that is a no-change outcome.

## What happens now
- Guardrail posts are one batch of 386 boxes (12 triangles each), lamp columns one batch of 13 (1,104 each). Each batch follows the car and covers 120 m behind to 650 m ahead.
- Sun shadows reach 60 m from the camera, in two layers (split at 15 m). Because a batch is submitted whole or not at all, both go completely into both layers: 2 x 18,984 = **37,968 triangles** per frame, confirmed by switching them off (64,290 -> 26,322).
- The sun stands 48 degrees high by day and 16.5-17.3 at sunset and night, so an 11-13 m column throws a shadow of up to about 43 m.

## The cut that was tried (in the measuring tool only)
The coloured batches stay as they are but cast nothing; a second, shadow-only batch holds the same objects from 120 m behind to 180 m ahead of the car. 180 m covers the shadow distance, the picture's corners in turned views, the longest shadow and the camera's offset. It does not depend on speed, light or camera, so nothing can pop while driving.

| Per frame (day, chase) | Now | Cut | None of them |
|---|---|---|---|
| Shadow triangles | 60,924 | 39,852 | 22,956 |
| Visible triangles | 159,876 | 159,876 | 159,876 |
| Draw calls, colour + shadow (OpenGL reports them together) | 419 | 419 | 413 |
| Shadow draw calls (iPhone-type renderer) | 11 | 11 | 9 |

## Timing
One frozen moment of a real drive with its traffic, 1520x720, V-Sync off. The variants alternate in blocks inside one running program, 20 blocks of 60 frames each. GPU median / p95 / p99 in ms:

| Scene | Now | Cut | None of them | Control: 20 times as many | Control: sun shadows off |
|---|---|---|---|---|---|
| OpenGL, day, chase | 0.804 / 0.833 / 0.850 | 0.802 / 0.830 / 0.846 | 0.802 / 0.829 / 0.846 | 0.896 | 0.707 |
| OpenGL, day, cockpit view | 0.763 / 0.787 / 0.807 | 0.763 / 0.791 / 0.808 | 0.762 / 0.787 / 0.807 | 0.863 | 0.671 |
| OpenGL, night, chase | 0.800 / 0.828 / 0.843 | 0.798 / 0.825 / 0.845 | 0.796 / 0.825 / 0.839 | 0.892 | 0.705 |
| OpenGL, night, cockpit view | 0.758 / 0.786 / 0.803 | 0.758 / 0.787 / 0.802 | 0.755 / 0.784 / 0.802 | 0.854 | 0.669 |
| iPhone type, day, chase | 0.871 / 0.875 / 0.879 | 0.869 / 0.874 / 0.879 | 0.868 / 0.873 / 0.877 | 0.956 | 0.671 |
| iPhone type, night, chase | 0.846 / 1.104 / 1.265 | 0.845 / 0.917 / 1.101 | 0.846 / 0.858 / 0.872 | 0.930 | 0.649 |

- **The method can see shadow work:** 20 times as many casters (721,000 more triangles) add 0.09-0.10 ms. That puts the present 38,000 at about 0.005 ms.
- Compared block by block, the cut is 0.000-0.003 ms faster (median). In the OpenGL cockpit view it was faster in only 9 of 20 (day) and 6 of 20 (night) blocks.
- A second, shorter OpenGL run did not repeat the order: 0.000-0.001 ms, with the cut faster in only 2 of 10 blocks at night in the chase view, where the first run had 17 of 20.
- CPU render time (OpenGL, day, chase): 1.320 now, 1.328 with the cut. Whole-frame times also show no consistent difference. The high p95/p99 of the iPhone type at night are outliers of that run: its medians agree.
- Sun shadows as a whole cost 0.09-0.10 ms on OpenGL and 0.20-0.23 ms on the iPhone type. Hardly any of that comes from these triangles; it is the layers themselves and reading them for every pixel.

## Appearance
Now against the cut, compared pixel by pixel: day, sunset and night, nine cameras (chase, cockpit, mirror, six round the car), 16 places 173 m apart with bends and one tunnel, plus 12 places on the iPhone type.
- Seven of the nine cameras: identical everywhere, apart from one chase picture that differed by 1 step of 255. One view round the car differs by up to 2 steps in some pictures, but so do two pictures of the same variant. Removing all these shadows changes nearly every picture, so the comparison is sensitive.
- In the first run the first chase picture after a change of light differed strongly, also between two pictures of the same variant: the scene was still settling. With 60 frames of waiting this is gone.
- **A tighter cut is not safe:** ending at 60 m, the shadow distance itself, visibly changed 10 of 12 sunset pictures in one view round the car.

## Limits
1. **A phone may differ.** The S10's GPU sorts all triangles into screen tiles first, so triangles can weigh more there than on this PC. Only a phone test can answer that.
2. The mirrors' own shadow layers were compared in pictures but not timed; the real game draws them in turn, not every frame.
3. Tried on fixed places, not in a moving sequence, garage or quality change, and without start-up and memory numbers, because the change was not adopted.
4. The emulator was not used: its speed says nothing about a phone.

114 automated tests pass (game unchanged, no new test needed).

Repeat: `PROBE=shadow bash tools/bench/traffic_check.sh 3a4a6d6 --play --autopilot --seed=5 --sp-time --sp-blocks=10`, and the same without `--play --autopilot --seed=5` and with `--sp-look --sp-places=16 --sp-env=day` for the pictures. `METHOD=mobile` selects the iPhone type.

Note 2026-12-25: "cockpit view" here means the camera at the driver's eye, without cabin and mirrors: [check](COCKPIT_WARMUP_2026-12-25.md#earlier-results-checked).
