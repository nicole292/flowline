# Dark headlight sources by day (B5)

Tested 2026-12-24 on PC. **Not measured on a phone.** Before: `4bdbf84`. After: `a5c88ed`.

## Cause
The player's car has four spot lights (a bike three) that light the road and the cars ahead. By day they stayed switched on at zero brightness, on purpose: on OpenGL a surface lit by a spot light uses another shader version, and building those when the first tunnel switched the lights on froze the game for 70-140 ms. But the renderer works through a light in every pixel it could reach, however dark it is.

The glowing lamp surfaces on the car are something else; they are unchanged.

## Change
- The four sources still exist from the start, but are hidden while fully dark. They are shown from the first moment of the fade to its last. Brightness, range, colour, direction and timing are unchanged; no light is created or removed while driving.
- The last, short stage of the shader warm-up behind the loading screen now runs with the headlights and, on OpenGL, a second time without spot lights. The lit pass is also needed for the brake lamp: with only the first change, the first braking by day froze for 450-490 ms on a cold start.

## Saving (PC)
One frozen moment of a real scene, V-Sync off, sources shown and hidden in alternating blocks inside one running program (20 blocks of 60 frames each). GPU median / p95 / p99 in ms:

| Scene, day | Shown, dark | Hidden | Saved | Control: three sets |
|---|---|---|---|---|
| OpenGL, chase with traffic | 0.822 / 0.848 / 0.885 | 0.761 / 0.787 / 0.824 | **7%** | 0.947 |
| OpenGL, cockpit (corrected 2026-12-25) | 0.858 / 0.889 / 0.933 | 0.809 / 0.838 / 0.885 | **6%** | 0.987 |
| OpenGL, garage | 0.728 / 0.739 / 0.775 | 0.665 / 0.674 / 0.712 | **9%** | 0.862 |
| OpenGL, chase, 2280x1080 | 1.374 / 1.397 / 1.622 | 1.257 / 1.276 / 1.338 | **9%** | 1.595 |
| iPhone type, chase with traffic | 0.903 / 0.908 / 0.913 | 0.731 / 0.735 / 0.742 | **19%** | 1.062 |
| iPhone type, cockpit (corrected 2026-12-25) | 1.375 / 1.429 / 1.437 | 1.116 / 1.141 / 1.153 | **19%** | 1.658 |
| iPhone type, garage | 0.776 / 0.782 / 0.785 | 0.635 / 0.637 / 0.642 | **18%** | 0.916 |
| iPhone type, chase, 2280x1080 | 1.733 / 1.770 / 1.784 | 1.378 / 1.409 / 1.419 | **20%** | 2.072 |

- The cockpit rows first showed the outside view by mistake; they were measured again with 10 blocks: [correction](GLOW_2026-12-25.md#correction-to-earlier-reports).
- Hidden was faster in every block of every scene, and more dark lights cost more, so the effect is real. It grows with the number of pixels.
- CPU render time was about 2-4% lower on OpenGL in the median (1.353 -> 1.321 ms, chase). Draw calls are the same.
- At night and in tunnels nothing is saved: the lights are needed there.

## Switching and start-up
OpenGL with empty shader caches, like a first launch after installing:

| | Before | After |
|---|---|---|
| Until ready, first launch (2 runs) | 25.6, 26.0 s | 26.5, 27.2 s (**about 1 s more**) |
| Until ready, normal launch (last 3 of 4 runs) | 4.44-4.46 s | 4.66 s (**0.2 s more**) |
| First menu frame, first launch | 421-427 ms, 8 shaders built | 35-36 ms, 1 shader built |
| Frame in which a tunnel switches the lights on | - (always on) | 3.8 ms, second time 4.1 ms, nothing built |
| Longest frame, day drive through a tunnel twice, 60 FPS | 148 ms | 146 ms |
| Longest frame, night switched on, shadows off and on, 30 FPS | 159 ms | 168 ms |
| Engine memory / video memory | 85-86 / 132-133 MB | 85-86 / 132-134 MB |

- The hitches of 130-170 ms while driving after a first launch exist before and after, in about the same number (16-23 late shaders before, 16-26 after). They come from other shader combinations. On a second launch nothing was built during the same tunnel drive, longest frame 8 ms.
- iPhone type: no frame over 28 ms after loading, before or after.
- Warming up a full extra round as well would avoid about 3 more late shaders, but costs 0.6 s on every launch and 2 s on the first. Not adopted.

## Appearance
- Daylight: pixel-identical on OpenGL in the chase, cockpit and garage views; at most 2 of 255 steps on the iPhone type.
- Tunnel: seven places before, inside and after it, eight steps of the fade each, compared with all sources forced on. At most 1 step of 255 on OpenGL, none on the iPhone type.

## Checks
117 automated tests pass. The three new ones cover repeated fades (car and bike), full strength when needed, changing the vehicle by night and by day, the cockpit view and the brake lamp. All three fail on the old code.

## Limits
1. No claim for the S10 or an iPhone. The iPhone type was run on a PC graphics card, not on Metal.
2. On a phone the longer first loading may be more than 1 s.
3. The cockpit's mirrors have pictures of their own and were not timed.
4. The emulator was not used for this change.
5. Two test runs stopped without a result. The one that was caught again with extra logging had its window minimised; the game had paused itself correctly.

Repeat: `PROBE=headlight bash tools/bench/traffic_check.sh a5c88ed --play --autopilot --seed=5 --env=day` (add `--cam=cockpit`, or `--road-at=1500 --hp-after=3 --hp-fade` for the tunnel pictures; `METHOD=mobile` for the iPhone type), and `bash tools/bench/startup_check.sh a5c88ed --play --autopilot --phone --bench --env=day --seed=5 --road-at=1850 --sp-again=14 --sp-quit=28`
