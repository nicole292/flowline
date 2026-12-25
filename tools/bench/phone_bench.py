"""Phone performance tests for FLOWLINE, using the separate "FLOWLINE Bench" app.
Step-by-step guide: tools/bench/PHONE_TESTING.md

    python tools/bench/phone_bench.py check         is the phone connected and ready?
    python tools/bench/phone_bench.py install       install the newest test app
    python tools/bench/phone_bench.py quick         every scene for a short time (does it all work?)
    python tools/bench/phone_bench.py performance   all scenes: free-running cost, then 30 and 60 FPS
    python tools/bench/phone_bench.py wifi          switch from the cable to Wi-Fi
    python tools/bench/phone_bench.py battery --fps 30    30 min of driving on battery (then recharge, and --fps 60)
    python tools/bench/phone_bench.py cable         close the Wi-Fi connection again after the battery test
    python tools/bench/phone_bench.py report        summary of everything measured
    python tools/bench/phone_bench.py uninstall     remove the test app

Options: --car vortex  --apk FILE  --serial ID (more than one phone)  --minutes 30  --repeats 3
Only ever touches the package PKG below: never the real game, never phone settings.
"""
import argparse
import datetime
import glob
import json
import os
import re
import statistics as st
import subprocess
import sys
import threading
import time

PKG = "com.elishakov.flowline.bench"
ACT = PKG + "/com.godot.game.GodotAppLauncher"
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "build", "bench")
RES = os.path.join(OUT, "results")
SDK = os.environ.get("ANDROID_HOME") or os.path.expanduser("~/AppData/Local/Android/Sdk")
ADB = os.path.join(SDK, "platform-tools", "adb.exe" if os.name == "nt" else "adb")

DRIVE = ["--autopilot", "--restart", "--seed=7", "--no-autopause"]
SCENES = {
    "day": DRIVE + ["--env=day"],
    "dense": DRIVE + ["--env=day", "--district=city", "--bp-dense"],
    "tunnel": DRIVE + ["--env=day", "--road-at=1800", "--bp-loop=14"],
    "night": DRIVE + ["--env=night", "--bp-dense"],
    "cockpit": DRIVE + ["--env=day", "--cam=cockpit", "--bp-dense"],
    "garage": ["--menu", "--screen=garage"],
    "garage_swap": ["--menu", "--screen=garage", "--bp-swap=3"],
}
serial = None
RAW = os.path.join(OUT, "raw")           # full logs of the test app, one file per run
HOT_BATTERY, HOT_SKIN = 42.0, 43.0       # C: the tests stop here (provisional), or at any Android heat warning


class TooHot(Exception):
    pass


def heat_check(s):
    """Any thermal warning from Android, or a hot battery / case, ends the tests."""
    if (s["thermal_status"] or 0) >= 1 or (s["temp_c"] or 0) >= HOT_BATTERY or (s["skin_c"] or 0) >= HOT_SKIN:
        raise TooHot("heat status %s, battery %s C, case %s C" % (s["thermal_status"], s["temp_c"], s["skin_c"]))


def locked():
    return "isKeyguardShowing=true" in sh("dumpsys window | grep isKeyguardShowing")


def wait_unlocked(minutes=15):
    """The lock screen is the owner's: ask, never bypass."""
    t0 = time.time()
    while locked():
        if time.time() - t0 > minutes * 60:
            die("the phone is locked. Unlock it and start again.")
        print("   the phone is locked: please unlock it ...")
        time.sleep(10)


def die(msg):
    print("\nSTOPPED: " + msg)
    sys.exit(1)


def adb(*a, check=False, timeout=20):
    cmd = [ADB] + (["-s", serial] if serial else []) + list(a)
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=timeout)
    except subprocess.TimeoutExpired:   # a busy phone or weak Wi-Fi: no answer this time, not a crash
        if check:
            die("the phone did not answer. Unlock it, check the connection and try again.")
        return ""
    if check and r.returncode:
        die((r.stderr or r.stdout).strip())
    return r.stdout.strip() if r.returncode == 0 else ""


def sh(cmd, **k):
    return adb("shell", cmd, **k)


def connect(want=None):
    """Finds the one phone to use, or explains what is wrong."""
    global serial
    if not os.path.exists(ADB):
        die("adb not found at " + ADB)
    subprocess.run([ADB, "start-server"], capture_output=True)
    rows = [l.split() for l in adb("devices").splitlines()[1:] if l.strip()]
    # emulators on this PC are not phones: ignored unless asked for by name
    rows = [r for r in rows if (r[0] == want if want else not r[0].startswith("emulator-"))]
    if not rows:
        die("no phone found. Plug it in, unlock it, and check USB debugging is on (guide, part 1).")
    if any(r[1] == "unauthorized" for r in rows):
        die("the phone has not allowed this PC yet. Unlock it and tap ALLOW on the 'USB debugging' question.")
    ok = [r[0] for r in rows if r[1] == "device"]
    if not ok:
        die("the phone is connected but not ready (%s). Unplug it, plug it in again." % rows[0][1])
    if len(ok) > 1:
        wifi = [s for s in ok if ":" in s]
        if len(wifi) == 1 and len(ok) == 2 and want is None:
            ok = wifi     # the same phone by cable and Wi-Fi
        else:
            die("more than one device. Unplug the others, or add --serial with one of: " + ", ".join(ok))
    serial = ok[0]


def num(pat, text, scale=1.0):
    m = re.search(pat, text)
    return float(m.group(1)) * scale if m else None


def phone_state():
    b = sh("dumpsys battery")
    t = sh("dumpsys thermalservice")
    cur = t.split("Current temperatures from HAL:")[-1]
    skin = [float(v) for v, n in re.findall(r"mValue=([-\d.]+), mType=\d+, mName=([^,]*)", cur) if "skin" in n.lower()]
    cc = num(r"Charge counter: (\d+)", b)
    return {"time": round(time.time(), 1), "level": num(r"\n\s*level: (\d+)", b), "temp_c": num(r"\n\s*temperature: (-?\d+)", b, 0.1),
            "charge_mah": cc / 1000.0 if cc else None,
            "plugged": bool(re.search(r"(AC|USB|Wireless|Dock) powered: true", b)),
            "thermal_status": num(r"Thermal Status: (\d+)", t), "skin_c": max(skin) if skin else None}


def phone_info():
    p = lambda k: sh("getprop " + k)
    ram = num(r"MemTotal:\s+(\d+)", sh("cat /proc/meminfo"))
    gl = re.search(r"GLES: (.*)", sh("dumpsys SurfaceFlinger"))
    return {"ram_gb": round(ram / 1048576.0, 1) if ram else None, "gpu": gl.group(1).strip() if gl else "?",
            "cpu_max_ghz": round(max([int(x) for x in sh("cat /sys/devices/system/cpu/cpu*/cpufreq/cpuinfo_max_freq 2>/dev/null").split() if x.isdigit()] or [0]) / 1e6, 2),
            "model": (p("ro.product.manufacturer") + " " + p("ro.product.model")).strip(), "android": p("ro.build.version.release"),
            "chip": p("ro.soc.model") or p("ro.board.platform"), "abi": p("ro.product.cpu.abi"),
            "screen": sh("wm size").split(":")[-1].strip(),
            "brightness": sh("settings get system screen_brightness"), "auto_brightness": sh("settings get system screen_brightness_mode"),
            "power_saver": sh("settings get global low_power"), "airplane": sh("settings get global airplane_mode_on")}


def installed():
    return ("package:" + PKG) in sh("pm list packages " + PKG).split()


def newest_apk(path):
    if path:
        return path
    apks = sorted(glob.glob(os.path.join(OUT, "flowline-bench-*.apk")), key=os.path.getmtime)
    if not apks:
        die("no test app has been built yet (tools/bench/build_bench.sh).")
    return apks[-1]


def install(path):
    f = newest_apk(path)
    print("Installing %s ... (allow it on the phone if asked)" % os.path.basename(f))
    r = subprocess.run([ADB, "-s", serial, "install", "-r", f], capture_output=True, text=True, timeout=600)
    if "Success" not in r.stdout:
        die("install failed: " + (r.stdout + r.stderr).strip()[-400:])
    print("Installed. The phone now has a second icon, 'FLOWLINE Bench'. Your real FLOWLINE is untouched.")


GPU_FILES = ["/sys/class/kgsl/kgsl-3d0/gpu_busy_percentage", "/sys/class/misc/mali0/device/utilization",
             "/sys/kernel/gpu/gpu_busy"]


def gpu_file():
    for f in GPU_FILES:
        if re.match(r"\s*\d+", sh("cat %s 2>/dev/null" % f)):
            return f
    return None


METERS = "cat /sys/kernel/gpu/gpu_clock /sys/devices/system/cpu/cpu%d/cpufreq/scaling_cur_freq 2>/dev/null | tr '\\n' ' '"


TRACE = ("while true; do echo $(date +%H:%M:%S) $(cat /sys/class/misc/mali0/device/utilization 2>/dev/null || echo x) "
         "$(cat /sys/kernel/gpu/gpu_clock 2>/dev/null || echo x) $(cat /sys/class/power_supply/battery/siop_level 2>/dev/null || echo x) "
         "$(cat /sys/class/power_supply/battery/temp 2>/dev/null || echo x) $(cat /sys/class/power_supply/battery/current_now 2>/dev/null || echo x) "
         "$(cat /sys/devices/system/cpu/cpu6/cpufreq/scaling_cur_freq 2>/dev/null || echo x); sleep SECS; done")
SLOW_MHZ = 600    # S10 GPU: 702 MHz at full speed; the phone's own slowdown holds it near 377


def clock_s(t):
    h, m, x = t.split(":")
    return int(h) * 3600 + int(m) * 60 + float(x)


def trace_rows(lines):
    """Phone meters, one row per line: time, GPU %, GPU MHz, Samsung power limit (100 = none), battery C, mA, big CPU MHz."""
    rows = []
    for l in lines:
        v = l.split()
        if len(v) == 7 and v[0].count(":") == 2:
            n = [float(x) if re.fullmatch(r"-?\d+(\.\d+)?", x) else None for x in v[1:]]
            rows.append([v[0], n[0], n[1] / 1000.0 if n[1] is not None else None, n[2], n[3] / 10.0 if n[3] is not None else None, n[4],
                         n[5] / 1000.0 if n[5] is not None else None])
    return rows


def tag_windows(raw_path, rows, target):
    """Every 10 s window of the run with the meters of the same 10 s. slowed = the phone held the GPU down AND the
    target was missed (a low GPU speed at full FPS is only the phone saving power)."""
    out = []
    for l in open(raw_path, encoding="utf-8", errors="replace"):
        m = re.match(r"\d\d-\d\d (\S+).*BENCHWIN (\d+) fps=([\d.]+) p95=([\d.]+) p99=([\d.]+) scale=([\d.]+) shadows=(\w+)", l)
        if not m:
            continue
        end = clock_s(m[1])
        near = [r for r in rows if 0 <= (end - clock_s(r[0])) % 86400 <= 10.5]
        med = lambda k: st.median([r[k] for r in near if r[k] is not None]) if any(r[k] is not None for r in near) else None
        mhz, limit, fps = med(2), med(3), float(m[3])
        out.append({"t": int(m[2]), "fps": fps, "p95": float(m[4]), "p99": float(m[5]), "scale": float(m[6]), "shadows": m[7],
                    "gpu_pct": med(1), "gpu_mhz": mhz, "power_limit": limit, "temp_c": med(4), "ma": med(5), "cpu_big_mhz": med(6),
                    "limited": limit is not None and limit < 100,
                    "slowed": None if mhz is None else mhz < SLOW_MHZ and fps < 0.95 * target})   # None: no meter reading
    return out


def split_summary(wins):
    """Slowed and full-speed windows apart; both are kept."""
    def one(ws):
        return {"seconds": 10 * len(ws)} | ({k: round(st.median(w[k] for w in ws), 1) for k in ("fps", "p95", "p99")} if ws else {})
    lim = [w["t"] for w in wins if w["limited"]]
    slow = [w["t"] for w in wins if w["slowed"]]
    return {"full_speed": one([w for w in wins if w["slowed"] is False]), "unknown": one([w for w in wins if w["slowed"] is None]), "slowed": one([w for w in wins if w["slowed"]]),
            "first_power_limit_s": lim[0] if lim else None, "first_slowed_s": slow[0] if slow else None}


def keep_awake():
    """A key press that does nothing: stops the unlocked screen from switching off (WAKEUP does not)."""
    sh("input keyevent KEYCODE_SHIFT_LEFT")


def raw_log(name):
    """Everything the test app (only this app) writes to the phone log, with times."""
    os.makedirs(RAW, exist_ok=True)
    uid = re.search(r"userId=(\d+)", sh("dumpsys package " + PKG))
    path = os.path.join(RAW, "%s_%s.log" % (datetime.datetime.now().strftime("%Y%m%d_%H%M%S"), name))
    f = open(path, "w", encoding="utf-8", errors="replace")
    p = subprocess.Popen([ADB, "-s", serial, "logcat", "-v", "threadtime"] + (["--uid=" + uid.group(1)] if uid else ["-s", "godot"]),
                         stdout=f, stderr=subprocess.STDOUT)
    return p, f, path


def quality_steps(raw_path):
    """The game's own 'auto quality' lines: [seconds after the measured part began, text]; and app interruptions."""
    steps, t_json, pauses, warm = [], None, 0, None
    for l in open(raw_path, encoding="utf-8", errors="replace"):
        m = re.match(r"\d\d-\d\d (\d\d):(\d\d):(\d\d\.\d+)", l)
        if not m:
            continue
        t = int(m[1]) * 3600 + int(m[2]) * 60 + float(m[3])
        if "warm-up done" in l:
            warm = t
        elif "auto quality:" in l:
            steps.append([t, l.split("auto quality:")[1].strip()])
        elif "BENCHJSON " in l:
            t_json = t
        elif "OnPause: Godot" in l and t_json is None:
            pauses += 1
    return [[round(t - warm, 1) if warm is not None else None, x] for t, x in steps], pauses


def view_problem(args, found, lines):
    """Why a result does not show what was asked for, or None (see view_guard.gd)."""
    for l in lines:
        if l.startswith("BENCH FAIL "):
            return "not valid: " + l[11:]
    if "frame" not in found or "--menu" in args:
        return None
    asked = ([a[6:] for a in args if a.startswith("--cam=")] or ["near"])[-1]
    if found.get("view") != asked:
        return "not valid: asked for the view '%s', measured '%s'" % (asked, found.get("view", "unknown: test app without the view check"))
    return None


def run(scene, car, mode, secs, warm=10, every=10.0, gpu=None, cold=False, trace_s=2):
    """One launch of the test app. mode: 'free' (no cap, no auto quality), '30' or '60'."""
    args = SCENES[scene] + ["--car=" + car, "--bp-name=%s_%s" % (scene, mode), "--bp-secs=%d" % secs, "--bp-warm=%d" % warm,
                            "--bp-cap=" + ("60" if mode == "free" else mode)]
    if mode == "free":
        args += ["--uncapped", "--bench"]
    sh("am force-stop " + PKG)
    if cold:
        sh("pm clear " + PKG)       # the test app's own data only: a first launch after install
    sh("input keyevent KEYCODE_WAKEUP")
    wait_unlocked()
    before = phone_state()
    heat_check(before)
    adb("logcat", "-c")
    rawp, rawf, raw_path = raw_log("%s_%s%s" % (scene, mode, "_cold" if cold else ""))
    log = subprocess.Popen([ADB, "-s", serial, "logcat", "-v", "raw", "-s", "godot"], stdout=subprocess.PIPE,
                           stderr=subprocess.DEVNULL, text=True, encoding="utf-8", errors="replace")
    lines, found = [], {}

    def reader():
        for l in log.stdout:
            lines.append(l.rstrip())
            if l.startswith("BENCHJSON "):
                try:
                    found.update(json.loads(l[10:]))
                except ValueError:
                    found["error"] = "unreadable result"
    threading.Thread(target=reader, daemon=True).start()
    trace, stop = [], threading.Event()

    def tracer():                       # starts again if a weak Wi-Fi drops it
        while not stop.is_set():
            q = subprocess.Popen([ADB, "-s", serial, "shell", TRACE.replace("SECS", str(trace_s))], stdout=subprocess.PIPE,
                                 stderr=subprocess.DEVNULL, text=True)
            tr_proc[:] = [q]
            for l in q.stdout:
                trace.append(l)
            stop.wait(2)
    tr_proc = []
    threading.Thread(target=tracer, daemon=True).start()
    sh("am start -W -n %s --es bench '%s'" % (ACT, " ".join(args)), check=True)
    t0, samples, pss, busy, next_s = time.time(), [], None, [], time.time() + warm
    limit, gone, hot, polls = secs + warm + 120, 0, None, []
    clocks, mem_at = [], t0 + (warm * 0.5 if not cold else 1e9)
    while not found and time.time() - t0 < limit:
        time.sleep(2 if gpu else 3)
        if gpu and time.time() - t0 > warm + 8:
            v = num(r"(\d+)", sh("cat " + gpu))
            if v is not None:
                busy.append(v)
                c = [float(x) for x in sh(METERS % 6).split() if x.isdigit()]
                if len(c) == 2:
                    clocks.append([c[0] / 1000.0, c[1] / 1000.0])
        if time.time() >= mem_at:      # reading memory is heavy: only during warm-up, never while measuring
            mem_at = 1e18
            pss = (num(r"TOTAL PSS:\s+(\d+)", sh("dumpsys meminfo " + PKG)) or 0) / 1024.0 or None
        if time.time() >= next_s:
            next_s = time.time() + every
            polls.append(round(time.time(), 1))
            samples.append(phone_state())
            try:
                heat_check(samples[-1])
            except TooHot as e:
                hot = str(e)
                break
            if every >= 30 and len(samples) % 10 == 0:      # long runs: memory every 5 minutes (watching for leaks)
                v = num(r"TOTAL PSS:\s+(\d+)", sh("dumpsys meminfo " + PKG)) or num(r"TOTAL\s+(\d+)", sh("dumpsys meminfo " + PKG))
                pss = max(pss or 0, (v or 0) / 1024.0)
        up = sh("echo up; pidof " + PKG).split()
        gone = gone + 1 if up == ["up"] else 0       # no answer at all is a lost connection, not a closed app
        if log.poll() is not None:                   # the live log broke off: look in the phone's own copy
            if ":" in serial:
                subprocess.run([ADB, "connect", serial], capture_output=True, timeout=30)
            for l in adb("logcat", "-d", "-v", "raw", "-s", "godot").splitlines():
                if l.startswith("BENCHJSON "):
                    found.update(json.loads(l[10:]))
        if gone >= 3 and not found:
            break
    after = phone_state()
    stop.set()
    for q in tr_proc:
        q.kill()
    saved = adb("logcat", "-d", "-v", "raw", "-s", "godot", timeout=60)
    if not found and not hot:            # the live log broke off (Wi-Fi): the phone still has the lines
        for l in saved.splitlines():
            if l.startswith("BENCHJSON "):
                found.update(json.loads(l[10:]))
    log.kill()
    time.sleep(0.5)
    rawp.kill()
    rawf.close()
    if saved.count("BENCHWIN ") > open(raw_path, encoding="utf-8", errors="replace").read().count("BENCHWIN "):
        full = adb("logcat", "-d", "-v", "threadtime", "-s", "godot", timeout=60)
        raw_path = raw_path[:-4] + "_phone_copy.log"     # the broken-off log is kept beside it
        open(raw_path, "w", encoding="utf-8").write(full)
    sh("am force-stop " + PKG)
    steps, pauses = quality_steps(raw_path)
    r = dict(found)
    if hot:
        r = {"error": "stopped, too hot: " + hot}
    elif pauses:
        r["error"] = "interrupted: the app was sent to the background"
    wrong = view_problem(args, r, lines)
    if wrong:
        r["error"] = wrong
        r.pop("frame", None)      # numbers of the wrong view are worse than none
    if "frame" not in r:
        r["error"] = r.get("error") or ("the app closed before finishing" if gone >= 3 else "no result in time")
        tail = [l for l in lines if l][-6:]
        print("   FAILED: %s\n     %s" % (r["error"], "\n     ".join(tail)))
    boot = [int(m.group(1)) for l in lines for m in [re.match(r"\[startup\]\s+(\d+) ms\s+warm-up done", l)] if m]
    if clocks:
        r["gpu_mhz"], r["cpu_big_mhz"] = [round(st.mean(c[k] for c in clocks)) for k in (0, 1)]
    if r.get("frame"):
        r["low1_fps"] = round(1000.0 / r["frame"]["p99"], 1)      # the speed of the slowest 1% of frames
        w, h = [int(x) for x in r["window"].split("x")]
        r["res_end"] = "%dx%d" % (round(w * r["scale_end"]), round(h * r["scale_end"]))
    rows = trace_rows(trace)
    # the garage and menus are always limited to 30 FPS by the game
    wins = tag_windows(raw_path, rows, 30 if scene.startswith("garage") or mode == "30" else 60)
    r.update(trace=rows, tagged=wins, split=split_summary(wins))
    r.update(raw_log=os.path.basename(raw_path), quality_steps=steps, polls=polls, hot=hot)
    r.update(scene=scene, mode=mode, cold=cold, car=car, before=before, after=after, samples=samples,
             pss_mb=round(pss, 1) if pss else None, gpu_busy_pct=round(st.mean(busy), 1) if busy else None,
             warmup_done_ms=boot[0] if boot else None, windows=[l[9:] for l in lines if l.startswith("BENCHWIN ")],
             errors=[l for l in lines if "SCRIPT ERROR" in l][:5])
    return r


def show(r):
    if "frame" not in r or not r["frame"]:
        return
    f = r["frame"]
    print("   3D %s | 1%% low %.1f FPS | GPU %s%% at %s MHz | quality steps %d | %s MB | freezes %s" % (r.get("res_end"), r.get("low1_fps", 0),
          r.get("gpu_busy_pct"), r.get("gpu_mhz"), len(r.get("quality_steps", [])), r.get("pss_mb"), " ".join(r["hitch_list"]) or "none"))
    print("   %5.1f FPS | frame p95 %5.1f  p99 %5.1f ms | CPU logic %4.1f + render %4.1f ms | %d freezes | %d draws | battery %.1f C" % (
        f["fps"], f["p95"], f["p99"], r["logic_cpu"]["avg"], r["render_cpu"]["avg"], r["hitches"], r["draws"], r["after"]["temp_c"] or 0))


def save(kind, info, runs):
    os.makedirs(RES, exist_ok=True)
    f = os.path.join(RES, "%s_%s.json" % (datetime.datetime.now().strftime("%Y%m%d_%H%M%S"), kind))
    json.dump({"kind": kind, "phone": info, "runs": runs}, open(f, "w", encoding="utf-8"), indent=1)
    return f


def cool(limit, wait_min=15):
    """Waits until the battery is cool enough that every run starts alike."""
    t0 = time.time()
    while True:
        c = phone_state()["temp_c"]
        if c is None or c <= limit:
            return True
        if time.time() - t0 > wait_min * 60:
            print("   still %.1f C after %d min: carrying on (noted in the results)" % (c, wait_min))
            return False
        print("   cooling down: %.1f C, waiting for %.1f C ..." % (c, limit))
        for _ in range(2):          # keeps the unlocked screen from switching off and locking
            keep_awake()
            time.sleep(14)


def warnings(info, battery=False):
    w = []
    if info["auto_brightness"] == "1":
        w.append("Adaptive brightness is ON: turn it off and set the slider to the middle.")
    if info["power_saver"] == "1":
        w.append("Battery Saver is ON: turn it off, it slows the phone down.")
    if battery and info["airplane"] != "1":
        w.append("Airplane mode is off: turn it on, then turn Wi-Fi back on.")
    for x in w:
        print("  ! " + x)
    return w


def suite(kind, plan, car):
    info = phone_info()
    print("Phone: %(model)s, Android %(android)s, chip %(chip)s, screen %(screen)s" % info)
    if not installed():
        die("the test app is not installed: run  install  first.")
    warnings(info)
    base = phone_state()["temp_c"] or 30.0
    limit = max(base + 2.0, 30.0)
    gpu = gpu_file()
    print("GPU load readable on this phone: %s" % ("yes" if gpu else "no"))
    print("%d runs, about %d minutes. Leave the phone alone, screen on, not covered.\n" % (
        len(plan), sum(p[2] + 25 for p in plan) / 60 + 1))
    runs, path, last = [], None, None
    for i, (scene, mode, secs) in enumerate(plan):
        if mode != last:            # between groups; inside a group the runs follow each other like real play
            cool(limit)
        last = mode
        cold = scene == "day" and mode == "first"
        print("[%d/%d] %s, %s" % (i + 1, len(plan), scene, {"free": "no frame cap", "first": "first launch"}.get(mode, mode + " FPS")))
        for attempt in (1, 2):
            try:
                r = run(scene, car, "60" if cold else mode, secs, gpu=gpu, cold=cold)
            except TooHot as e:
                r = {"scene": scene, "mode": mode, "error": "not started, too hot: %s" % e, "hot": str(e)}
            if not str(r.get("error", "")).startswith("interrupted"):
                break
            print("   interrupted (the app went to the background)%s" % (": trying once more" if attempt == 1 else ""))
        if cold and "before" in r:
            r["mode"] = "first"
            print("   ready to drive after %s ms" % r["warmup_done_ms"])
        show(r)
        runs.append(r)
        path = save(kind, info, runs) if path is None else path
        json.dump({"kind": kind, "phone": info, "runs": runs}, open(path, "w", encoding="utf-8"), indent=1)
        if r.get("hot"):
            die("TOO HOT (%s). Results so far are in %s" % (r["hot"], path))
    bad = [r for r in runs if "frame" not in r or r.get("error")]
    print("\nDone: %d of %d runs worked. Saved in %s" % (len(runs) - len(bad), len(runs), path))
    if bad:
        sys.exit(1)


def wifi():
    global serial
    if ":" in serial:
        print("Already on Wi-Fi (%s)." % serial)
        return
    m = re.search(r"inet (\d+\.\d+\.\d+\.\d+)", sh("ip -f inet addr show wlan0"))
    if not m:
        die("the phone is not on Wi-Fi. Turn Wi-Fi on (same network as this PC) and try again.")
    ip = m.group(1) + ":5555"
    adb("tcpip", "5555", check=True)
    time.sleep(3)
    r = subprocess.run([ADB, "connect", ip], capture_output=True, text=True, timeout=30)
    if "connected" not in r.stdout or "cannot" in r.stdout or "failed" in r.stdout:
        die("could not connect over Wi-Fi: " + r.stdout.strip() + "\nPC and phone must be on the same Wi-Fi network (not a guest network).")
    print("Connected over Wi-Fi. Now UNPLUG the cable, then run the battery test.")


START_CHARGE = (80, 85)      # %: every battery run starts here
START_TEMP = 30.0            # C, or cooler


def battery(car, minutes, fps):
    """One long unplugged drive. 30 and 60 FPS are separate runs, so both start from the same charge and temperature."""
    info = phone_info()
    s = phone_state()
    print("Phone: %(model)s, Android %(android)s" % info)
    if not installed():
        die("the test app is not installed.")
    if s["level"] is None:
        die("the phone did not answer. Unlock it, check the connection and try again.")
    if s["plugged"]:
        die("the phone is charging. Run  wifi  first, then unplug the cable.")
    if not START_CHARGE[0] <= s["level"] <= START_CHARGE[1]:
        die("battery is at %d%%. Every run must start at %d-%d%%." % (s["level"], *START_CHARGE))
    if warnings(info, battery=True):
        die("fix the points above, then run it again.")
    old = [json.load(open(f, encoding="utf-8")) for f in sorted(glob.glob(os.path.join(RES, "*_battery.json")))]
    old = [d for d in old if d["phone"].get("brightness") != info["brightness"] and d["phone"]["model"] == info["model"]]
    if old:
        die("brightness is %s, but an earlier battery test used %s. Set the same brightness." % (info["brightness"], old[-1]["phone"]["brightness"]))
    if not cool(START_TEMP, 40):
        die("the phone did not cool to %.0f C. Try again in a cooler place." % START_TEMP)
    limit = sh("cat /sys/class/power_supply/battery/siop_level 2>/dev/null")
    if limit.isdigit() and int(limit) < 100:
        die("the phone is still limiting its power (%s%%). Let it cool longer." % limit)
    print("Driving %d minutes at the %s FPS setting. Do not touch the phone or plug it in ..." % (minutes, fps))
    r = run("dense", car, fps, minutes * 60, every=30.0, trace_s=5)
    show(r)
    a, b = r["before"], r["after"]
    if a["charge_mah"] and b["charge_mah"]:
        r["used_mah"] = round(a["charge_mah"] - b["charge_mah"], 1)
        r["mah_per_hour"] = round(r["used_mah"] * 3600.0 / max(b["time"] - a["time"], 1.0))
    print("   battery %s%% -> %s%%, used %s mAh (%s per hour); %.1f -> %.1f C; worst Android heat status %s" % (a["level"], b["level"],
          r.get("used_mah", "?"), r.get("mah_per_hour", "?"), a["temp_c"] or 0, b["temp_c"] or 0,
          max([x["thermal_status"] or 0 for x in r["samples"]] or [0])))
    print("   full speed: %(full_speed)s\n   slowed by the phone: %(slowed)s\n   no meter reading: %(unknown)s\n   power limit after %(first_power_limit_s)s s, slowed after %(first_slowed_s)s s" % r["split"])
    if any(x["plugged"] for x in r["samples"]):
        r["error"] = "charging during the test"
        print("   NOT VALID: the phone was charging.")
    print("Saved in " + save("battery", info, [r]))
    if r.get("hot"):
        die("TOO HOT (%s). The results up to that point are saved." % r["hot"])


def report():
    groups, phones = {}, set()
    for f in sorted(glob.glob(os.path.join(RES, "*.json"))):
        d = json.load(open(f, encoding="utf-8"))
        if d["kind"] == "quick":
            continue
        phones.add(d["phone"]["model"])
        for r in d["runs"]:
            if r.get("frame") and not r.get("error"):
                groups.setdefault((d["phone"]["model"], r["build"], r["car"], d["kind"], r["scene"], r["mode"]), []).append(r)
    if not groups:
        die("no results yet (quick runs are not counted).")
    out = ["# FLOWLINE phone results", "", "Median of the repeats; +/- is the spread between repeats (how repeatable the test is).",
           "GPU ms is not reported by OpenGL on most phones; 'GPU load' is the phone's own meter, when it lets us read it.", "",
           "| Phone | Build | Car | Test | Scene | Mode | Runs | FPS | p95 ms | p99 ms | Late % | Freezes | Logic CPU ms | Render CPU ms | GPU load % | Draws | App memory MB | Battery C | mAh |",
           "|" + "---|" * 19]

    def med(rs, fn, d=1):
        v = [x for x in (fn(r) for r in rs) if x is not None]
        if not v:
            return "-"
        m = st.median(v)
        s = "%.*f" % (d, m)
        return s + (" +/-%.0f%%" % (100 * (max(v) - min(v)) / 2 / m) if len(v) > 1 and m else "")
    for k, rs in sorted(groups.items()):
        f = rs[0]["frame"] if k[4] != "tunnel" or not rs[0]["tunnel"] else None
        fr = (lambda r: r["frame"]) if f else (lambda r: r["tunnel"] or r["frame"])   # tunnel: only frames inside
        out.append("| %s | %s | %s | %s | %s | %s | %d | " % (*k, len(rs)) + " | ".join([
            med(rs, lambda r: fr(r)["fps"]), med(rs, lambda r: fr(r)["p95"]), med(rs, lambda r: fr(r)["p99"]),
            med(rs, lambda r: r["late_pct"]), str(sum(r["hitches"] for r in rs)), med(rs, lambda r: r["logic_cpu"]["avg"], 2),
            med(rs, lambda r: r["render_cpu"]["avg"], 2), med(rs, lambda r: r["gpu_busy_pct"], 0), med(rs, lambda r: r["draws"], 0),
            med(rs, lambda r: r["pss_mb"], 0), med(rs, lambda r: r["after"]["temp_c"]), med(rs, lambda r: r.get("used_mah"), 0)]) + " |")
    f = os.path.join(OUT, "report.md")
    open(f, "w", encoding="utf-8").write("\n".join(out) + "\n")
    print("\n".join(out[5:]) + "\n\nSaved in " + f)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("command", choices=["check", "install", "quick", "performance", "wifi", "cable", "battery", "report", "uninstall"])
    p.add_argument("--car", default="vortex")
    p.add_argument("--apk")
    p.add_argument("--serial")
    p.add_argument("--minutes", type=int, default=30)
    p.add_argument("--fps", choices=["30", "60"])
    p.add_argument("--repeats", type=int, default=3)
    a = p.parse_args()
    if a.command == "report":
        return report()
    connect(a.serial)
    if a.command == "check":
        i, s = phone_info(), phone_state()
        print("CONNECTED: %(model)s\n  Android %(android)s, chip %(chip)s (%(abi)s), screen %(screen)s" % i)
        print("  GPU %(gpu)s\n  RAM %(ram_gb)s GB, fastest CPU core %(cpu_max_ghz)s GHz" % i)
        print("  Real FLOWLINE on this phone: %s (never touched by these tests)" % ("yes" if "package:com.elishakov.flowline" in sh("pm list packages com.elishakov.flowline").split() else "no"))
        print("  Battery %s%%, %s C, %s; heat status %s (0 = cool)" % (s["level"], s["temp_c"], "charging" if s["plugged"] else "not charging", s["thermal_status"]))
        print("  Test app: %s" % ("installed" if installed() else "not installed yet"))
        warnings(i)
    elif a.command == "install":
        install(a.apk)
    elif a.command == "quick":
        suite("quick", [("day", "first", 15)] + [(s, "60", 15) for s in SCENES], a.car)
    elif a.command == "performance":
        plan = [("day", "first", 20)] * a.repeats        # cold starts, kept apart from the warmed-up runs
        order = ["30", "60", "free"]
        for k in range(a.repeats):       # each round begins with another group, so warming does not favour one
            for m in order[k % 3:] + order[:k % 3]:
                plan += [(s, m, 40) for s in SCENES if m != "free" or s != "garage_swap"]
        suite("performance", plan, a.car)
    elif a.command == "wifi":
        wifi()
    elif a.command == "battery":
        if not a.fps:
            die("add --fps 30 or --fps 60.")
        battery(a.car, a.minutes, a.fps)
    elif a.command == "cable":
        print(adb("usb") or "Wi-Fi connection closed.")
    elif a.command == "uninstall":
        print(adb("uninstall", PKG) or "was not installed")


if __name__ == "__main__":
    main()
