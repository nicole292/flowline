# Testing FLOWLINE on an Android phone

These tests use a separate app called **FLOWLINE Bench**. It installs beside your
real FLOWLINE and has its own save, so your game, cash and cars are not touched.
It drives by itself; you only start it and leave the phone alone.

You need: the phone, a USB cable that can carry data (not charge-only), and Wi-Fi.

## Part 1: Prepare the phone (once)

1. Open **Settings > About phone**.
2. Find **Build number** and tap it **7 times**, until it says you are a developer.
   - Samsung: About phone > Software information > Build number
   - Xiaomi / Redmi / POCO: About phone > tap **OS version** (or MIUI version) 7 times
3. Go back and open **Developer options**.
   - Samsung, at the bottom of Settings
   - Pixel: System > Developer options
   - Xiaomi: Additional settings > Developer options
4. Turn on **USB debugging**.
   - Xiaomi only: also turn on **Install via USB**
5. Plug the phone into the PC and unlock it.
6. The phone asks **Allow USB debugging?** Tick **Always allow** and tap **Allow**.
   No question? Swipe down, tap the USB notification, choose **File transfer**.

## Part 2: Check the connection

On the PC, open the project in VS Code, then **Terminal > New Terminal**. Type:

    python tools\bench\phone_bench.py check

Good result: `CONNECTED:` and your phone's name. Otherwise it tells you what to fix.

## Part 3: Install the test app

    python tools\bench\phone_bench.py install

If the phone asks to allow the installation, tap **Install**.

## Part 4: Set the phone the same way every time

- Battery between **80% and 90%**.
- **Adaptive brightness off**, slider in the middle.
- **Battery Saver off**, and any game booster off.
- **Airplane mode on**, then turn **Wi-Fi back on**.
- Close all other apps. Take off a thick case.
- Lay it on a table, not in the sun, not on a blanket.

## Part 5: Quick test (about 6 minutes)

    python tools\bench\phone_bench.py quick

The app opens and closes 8 times. Do not touch the phone.
It should end with `Done: 8 of 8 runs worked`. **Send me that text before going on.**

## Part 6: Performance test (about 2.5 hours, with cooling breaks)

    python tools\bench\phone_bench.py performance

It drives by day, in dense traffic, through tunnels, at night, in the cockpit view and
shows the garage. Everything is repeated 3 times. It pauses when the phone gets warm.

## Part 7: Battery and heat test (two runs of 35 minutes, unplugged)

30 FPS and 60 FPS are separate runs, so that both start from the same charge and temperature.

**Prepare the phone (the same for every run):**

1. Turn **adaptive brightness** off and set the slider to the middle. Do not move it again
   until all battery runs are done; the test stops if the brightness has changed.
2. Turn **Battery Saver** off. Turn **airplane mode** on, then **Wi-Fi** back on.
3. Charge to **80-85%**. Let the phone rest until it feels cool.
4. Put it on a hard table, not on fabric, out of the sun. Turn the volume down.

**Run 1**, cable still plugged in, phone unlocked:

    python tools\bench\phone_bench.py wifi

When it says connected, **unplug the cable**, then:

    python tools\bench\phone_bench.py battery --fps 30

Leave the phone alone for 35 minutes. It may first wait for the phone to cool to 30 C.

**Run 2:** plug in, charge to 80-85% again, let it cool, unplug, then:

    python tools\bench\phone_bench.py battery --fps 60

If the phone was restarted in between, do the `wifi` step again. Afterwards plug the
cable in and close the Wi-Fi connection:

    python tools\bench\phone_bench.py cable

To see how repeatable the numbers are, repeat both on another day, 60 FPS first.

The test stops by itself on an Android heat warning, at 42 C battery or 43 C case; what
was measured until then is saved. Some phones slow their graphics chip down without any
warning. The results keep those parts, listed apart as "slowed by the phone".

## Part 8: See the results

    python tools\bench\phone_bench.py report

## When you are finished

    python tools\bench\phone_bench.py uninstall

Then turn **USB debugging** off again in Developer options, and airplane mode off.
Restarting the phone also closes the Wi-Fi connection from part 7.

## If something goes wrong

| It says | Do this |
|---|---|
| no phone found | Try another cable or USB port. Unlock the phone. Check part 1, step 4. |
| no phone found, although it charges (Samsung) | Install the current Samsung USB driver: https://developer.samsung.com/android-usb-driver . Old versions are blocked by Windows. Restart the PC. |
| the phone has not allowed this PC yet | Unlock the phone, tap **Allow**. |
| more than one device | Unplug other phones. |
| install failed ... USER_RESTRICTED | Xiaomi: turn on **Install via USB**. |
| not on Wi-Fi / could not connect | Phone and PC must use the same Wi-Fi, not a guest network. |
| the app closed before finishing | Run it once more. If it happens again, send me the text. |

## Good to know

- `Logic CPU` and `render CPU` are times per frame inside the game. Android's OpenGL does not
  give us GPU milliseconds. `GPU load` appears only if the phone lets us read its own meter.
- `freezes` are frames longer than 50 ms.
- Frame times are measured in the game, not at the screen itself.
- The automatic quality drop is on in the 30 / 60 FPS tests, as for players, and off in
  the "no frame cap" test, so that every phone draws the same picture.
- Results stay on this PC, in `build\bench\results`.
