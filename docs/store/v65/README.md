# FLOWLINE update 1.1 (build 67): every text and file for both stores

Copy each grey box exactly as it is. Every text fits the store's length limit.
Work through the two parts in order; nothing else needs to be filled in.

---

## PART 1: GOOGLE PLAY (play.google.com/console → FLOWLINE)

### 1A. New release (Test and release → Production → Create new release)

1. **App bundles** → Upload → choose `C:\dev\flowline\build\flowline.aab`
   (version code 67, version name 1.1).
   If Google says "version code 67 has already been used", ask Claude for a build 68.
2. **Release name**: it fills in by itself as `67 (1.1)`. Leave it.
3. **Release notes**: delete what is in the box and paste:

```
<en-US>
Big look and driving update:
• New opening screen with music
• Full-width digital display across the dashboard
• Headlights that light up the road at night
• New BOOST button for a burst of speed
• New app icon
• More natural paint, less plastic shine
• Bike riders lean into the ride
• Real brake lights and headlights
• Tunnels with real entrances
• Leaving a race from Pause still pays your coins
• Smoother and easier on the battery
</en-US>
```

4. **Next** → **Save**. (Don't send yet; the store listing is next, then everything goes together.)

### 1B. Store listing (Grow users → Store presence → Main store listing)

**App name** (unchanged):
```
FLOWLINE: Highway Racer
```

**Short description** (unchanged):
```
Weave through highway traffic, pass close and build Flow for double points.
```

**Full description** (replace all of it):
```
Thread your car through rush-hour traffic at 250 km/h. Every close pass fills your Flow meter. Fill it and Flow Drive doubles your points, until you bump into something.

HOW IT PLAYS
• Near misses, overtakes and streaks score points. The closer, the more.
• Fill the Flow meter for Flow Drive: double points until your next bump.
• Bumps dent your car instead of ending the run. Keep driving, keep scoring.
• Watch for crash sites ahead: police, cones and smoke close a lane.

A ROAD THAT CHANGES
• Long sweeping bends, city stretches and tunnels with their own lighting.
• Day, sunset and night highways.
• Real brake lights, turn signals and headlights on every car.

THREE WAYS TO DRIVE
• Endless: how far and how fast can you go?
• Two-way: oncoming traffic in the left lanes. Pass on the wrong side for big points.
• Time trial: race the clock from checkpoint to checkpoint.

YOUR GARAGE
• Cars and motorbikes to unlock, from a nimble starter to a hypercar.
• Upgrade engine, brakes and handling.
• Paint, rims and your own number plate.

MADE FOR PHONES
• Steering wheel, arrows or gyro (tilt) steering, with gas and brake pedals and a BOOST button.
• Chase, top and cockpit cameras. In the cockpit: your hands on the wheel and a full-width digital display.
• Battery saver mode for long drives.
• Missions, daily rewards and levels.

No ads. No accounts. No data collected. Plays offline.
```

**Graphics** (delete the old ones first, then upload; all files are in `C:\dev\flowline\docs\store\v65\`):

| Box in Play Console | File |
|---|---|
| App icon | `icon-512.png` |
| Feature graphic | `feature-graphic.png` |
| Video | Leave empty, OR a YouTube link (see note below) |
| Phone screenshots | `google\phone-1.png`, `phone-2.png` … `phone-6.png`, in that order |

**About the video on Google Play**: Google does not accept a video file, only a YouTube link.
If you want a video there: on YouTube press Create → Upload video → choose
`C:\dev\flowline\docs\store\v65\video\trailer-1080p.mp4` → "No, it's not made for kids" →
Visibility **Unlisted** (it won't show on your channel or in YouTube search, only on the store) →
copy the link and paste it into the Video box. If you skip it, the store simply shows the pictures.

Press **Save**.

### 1C. Send everything

Left menu → **Publishing overview** → **Send changes for review** (this sends the new release and
the new pictures and texts together).

Google review: usually a few hours, at most 1-3 days. Then players get the update automatically.

---

## PART 2: APP STORE (appstoreconnect.apple.com → Apps → FLOWLINE)

### 2A. Make the iPhone build (Codemagic)

**First:** the newest code must be on GitHub, or Codemagic builds the old version.
Ask Claude to commit and push build 67 (Claude will not do it without your OK). Then go to codemagic.io → FLOWLINE → **Start new build** →
branch `main` → workflow **iOS release (TestFlight)** → Start.
About 30 minutes later the build appears in App Store Connect → TestFlight (as version 1.1).
You can do 2B-2D while it builds.

### 2B. New version

On the app page, left column, next to "iOS App" press **+** (or "+ Version") → type `1.1` → Create.

### 2C. Texts on the 1.1 page

**Promotional Text** (can be changed any time later, no review needed):
```
New: full-width cockpit display, headlights that light the road, a BOOST button and a new look. Pass close, fill your Flow, score double. No ads.
```

**What's New in This Version**:
```
A big update to how FLOWLINE looks and drives:
• New opening screen with music
• New app icon
• New BOOST button: a few seconds of extra speed when you need it
• A full-width digital display across the dashboard: clock, gauges behind the wheel and a map
• Headlights that really light up the road at night
• More natural car paint with less plastic shine
• Vanta: new tail lights and a bigger rear wing
• Cars light up like real ones: brake lights, turn signals and headlights
• Night driving: the cars ahead are easier to see and your headlights no longer dazzle off them
• Calmer camera: it follows the car without tilting the whole road
• Motorbikes: steadier, riders lean into the ride, and a soft small shadow
• Tunnels with real entrances and a wall between the two roads
• The car sits higher on screen so you see more of the road ahead
• Leaving a race from the Pause menu still pays the coins you earned
• New players start with the steering wheel (change it any time in Settings)
• Smoother on older phones and easier on the battery
```

**Description** (replace all of it):
```
FLOWLINE is a driving game about one thing: the close pass.

Every time you slip past a car with centimetres to spare, your Flow meter fills. Fill it and Flow Drive starts: every point counts double until the next time you touch another car. So you're not just driving fast, you're choosing how close to cut it.

FLOW, NOT GAME OVER
• Near misses fill the Flow meter. The closer the pass, the more it fills.
• Flow Drive doubles every point until your next bump.
• Bumps dent your car and break your Flow, but the run goes on. A full wreck ends it.

A ROAD THAT CHANGES
• Long sweeping bends, city stretches and tunnels with their own lighting.
• Crash sites ahead: police, cones and smoke close a lane, and traffic squeezes over.
• Day, sunset and night.
• Real brake lights, turn signals and headlights on every car.

SIT INSIDE THE CAR
• A full cockpit view: a digital display across the whole dashboard, your hands turning the wheel.
• A working rear-view mirror that shows the traffic behind you.
• Choose your hands' skin tone in Settings.

THREE WAYS TO PLAY
• Endless: how long can you keep the Flow going?
• Two-way: oncoming traffic on the left. Pass on the wrong side for big points.
• Time trial: race the clock from checkpoint to checkpoint.

CARS AND MOTORBIKES
• Cars and motorbikes, each with its own handling. Bikes lean into the turns.
• Upgrade engine, brakes and handling. Paint, rims and your own number plate.
• Steering wheel, arrows or gyro steering. Chase, top and cockpit cameras.

No ads. No purchases. No accounts. No data collected. Plays offline.
```

**Keywords** (unchanged; only paste if the box is empty):
```
flow,traffic,car,driving,motorbike,cockpit,tunnel,arcade,offline,endless,overtake,racing,highway
```

**Support URL** and **Marketing URL** (unchanged):
```
https://nicole292.github.io/flowline/
```

### 2D. Video and pictures (same 1.1 page, "App Previews and Screenshots")

Apple takes the video file directly, no YouTube needed. It plays first on the store page.
All files are in `C:\dev\flowline\docs\store\v65\`.

**iPhone 6.9" Display** tab:
1. Delete the old screenshots (hover → ✕).
2. Drag in `video\preview-iphone.mp4` first.
3. Then drag in `apple\iphone-69-1.png` … `iphone-69-6.png`, in that order.
4. If Apple asks for a poster frame for the video, leave the default.

**iPhone 6.5" Display** tab: only if it shows its own old pictures (not "uses 6.9"" text):
delete them and drag in `apple\iphone-65-1.png` … `iphone-65-6.png`.

**iPhone 6.3" Display** tab (Apple may call it 6.1" or 6.3"):
1. Drag in `video\preview-iphone.mp4` first (it is 1920 x 886, which this box accepts).
2. Then `apple\iphone-63-1.png` … `iphone-63-6.png`, in that order (2622 x 1206).

**iPad 13" Display** tab:
1. Delete the old screenshots.
2. Drag in `video\preview-ipad.mp4` first.
3. Then `apple\ipad-13-1.png` … `ipad-13-6.png`, in order.

The video takes a few minutes to "process" after upload; you can keep working meanwhile.

### 2E. Build

Scroll to **Build** → **Add Build** (+) → choose the new 1.1 build from Codemagic → Done.
If it asks about encryption it was already answered inside the app; choose "None of the algorithms mentioned above" if it ever shows.

### 2F. App Review Information → Notes (replace the old notes with this)

```
This is update 1.1 of FLOWLINE: Near-Miss Drive (an offline arcade driving game).

WHAT CHANGED IN 1.1
- New app icon and a loading screen with music at launch.
- Visual update: a full-width digital display in the cockpit view, working brake lights, turn signals and headlights on the cars; the camera no longer tilts with the car; more realistic tunnels.
- New installs start with the on-screen steering wheel (Settings can switch to arrows or gyro).
- Performance and battery improvements.

HOW TO USE THE APP
No account, login or setup is needed. Launch the app and tap PLAY. Steer with the on-screen wheel (or arrows / gyro in Settings), gas and brake pedals are on screen. Bumping into traffic dents the car but does not end the run; to finish a run tap Pause, then End run. Coins earned while driving are spent in the Garage.

NOTHING ELSE CHANGED
Still no ads, no in-app purchases, no accounts, no network requests, no third-party SDKs and no data collected. The only device permission is the motion sensor, used for optional gyro steering. The app works the same in all regions, in English.
```

Sign-in required: **No** (unchanged). Contact details: unchanged.

### 2G. Release and submit

- **Version Release**: "Automatically release this version" (goes live as soon as Apple approves)
  or "Manually release" if you want to press the button yourself.
- **Reset rating**: choose **Keep** (keep your existing ratings).
- Top right: **Add for Review** → **Submit to App Review**.

Apple review: usually about 1-2 days. After approval it is in the App Store within a few hours.

---

## Files in this folder

| File | Size | Where |
|---|---|---|
| `icon-512.png` | 512 × 512 | Google: App icon |
| `feature-graphic.png` | 1024 × 500 | Google: Feature graphic |
| `google\phone-1..6.png` | 1920 × 1080 | Google: Phone screenshots |
| `apple\iphone-69-1..6.png` | 2868 × 1320 | Apple: iPhone 6.9" |
| `apple\iphone-65-1..6.png` | 2778 × 1284 | Apple: iPhone 6.5" (only if needed) |
| `apple\iphone-63-1..6.png` | 2622 × 1206 | Apple: iPhone 6.1" / 6.3" |
| `apple\ipad-13-1..6.png` | 2752 × 2064 | Apple: iPad 13" |
| `video\preview-iphone.mp4` | 1920 × 886, 28.5 s | Apple: iPhone 6.9" App Preview |
| `video\preview-ipad.mp4` | 1600 × 1200, 28.5 s | Apple: iPad 13" App Preview |
| `video\trailer-1080p.mp4` | 1920 × 1080, 28.5 s | YouTube (Unlisted) for Google, optional |

The pictures were re-made on 17 December 2026 with the latest look (softer paint, full-width cockpit display).
The videos are older (16 December): they show the shinier paint and the shorter cockpit screen. They are still fine to use;
ask Claude if you want new ones.

Picture order in both stores: 1 Flow Drive near miss, 2 night city, 3 cockpit, 4 tunnel, 5 motorbike, 6 garage.
The cars in the pictures and videos are the Vortex and the Solstice (no Vanta); the icon is a red Vortex. The videos are recorded with a steady camera and blend from clip to clip.

The videos are only on this PC (they are too big for GitHub). They can be remade with
`tools/art/make_store_video.py`. The pictures with `tools/art/make_store_shots.py`, the icon and
feature graphic with `tools/art/make_brand.py`. The app icon inside the game is `assets/brand/icon_1024.png`.
