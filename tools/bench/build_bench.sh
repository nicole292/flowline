#!/usr/bin/env bash
# Builds "FLOWLINE Bench", a separate test app (com.elishakov.flowline.bench), from any commit:
#   bash tools/bench/build_bench.sh [commit]      (default HEAD)  -> build/bench/flowline-bench-<commit>.apk
#   X86=1 ...  also runs on the PC's Android emulator
# It is built like the Google Play version (release engine, Gradle, display plugin),
# from a temporary copy in build/bench/stage: nothing in the project changes. Signed
# with Android's debug key, never the store key. It installs beside the real game and has its own save.
set -e
cd "$(dirname "$0")/../.."
REF=$(git rev-parse --short "${1:-HEAD}")
G=/c/dev/godot/Godot_v4.7.2-stable_win64_console.exe
STAGE=build/bench/stage
OUT=build/bench/flowline-bench-$REF.apk
[ "${X86:-0}" = 1 ] && OUT=build/bench/emulator-$REF.apk
FREE=$(powershell -NoProfile -c '[int]((Get-CimInstance Win32_OperatingSystem).FreeVirtualMemory/1024)' | tr -d '\r')
[ "$FREE" -gt 6000 ] || { echo "Only $FREE MB of memory free, the build needs about 6000. Close some programs (Chrome, Blender, emulators) and try again."; exit 1; }
rm -rf "$STAGE" "$OUT"; mkdir -p "$STAGE"
git archive "$REF" -- . ':!docs' ':!previews' | tar -xf - -C "$STAGE"
[ -d .godot ] && cp -r .godot "$STAGE/.godot"          # imported assets: saves a full re-import
cp tools/bench/bench_probe.gd tools/bench/view_guard.gd "$STAGE/"
python -c "import zipfile,os; z=zipfile.ZipFile(os.path.expanduser('~/AppData/Roaming/Godot/export_templates/4.7.2.stable/android_source.zip')); [z.extract(n,'$STAGE/android/build') for n in z.namelist() if n.startswith('libs/release')]"
python - "$STAGE" "$REF" "${X86:-0}" <<'P'
import re, sys
stage, ref, x86 = sys.argv[1:]
p = stage + "/project.godot"; s = open(p, encoding="utf-8").read()
s = s.replace('config/name="FLOWLINE"', 'config/name="FLOWLINE_BENCH"')
s = re.sub(r'config/version="[^"]*"', 'config/version="%s"' % ref, s)
s = s.replace("[debug]", '[autoload]\n\nBenchProbe="*res://bench_probe.gd"\nViewGuard="*res://view_guard.gd"\n\n[debug]', 1)
assert "BenchProbe" in s
open(p, "w", encoding="utf-8", newline="\n").write(s)
p = stage + "/export_presets.cfg"; s = open(p, encoding="utf-8").read()
s = s.replace('package/unique_name="com.elishakov.flowline"', 'package/unique_name="com.elishakov.flowline.bench"')
s = s.replace('package/name="FLOWLINE"', 'package/name="FLOWLINE Bench"').replace("user_data_backup/allow=true", "user_data_backup/allow=false")
s = s.replace("gradle_build/export_format=1", "gradle_build/export_format=0")
if x86 == "1": s = s.replace("architectures/x86_64=false", "architectures/x86_64=true")
open(p, "w", encoding="utf-8", newline="\n").write(s)
P
sed -i 's/^org.gradle.jvmargs=.*/org.gradle.jvmargs=-Xms128m -Xmx4536m/' "$STAGE/android/build/gradle.properties"
# Lint (a code check, not part of the app) runs only for APKs and cannot run on Java 25.
printf '\nandroid { lint { checkReleaseBuilds false } }\n' >> "$STAGE/android/build/build.gradle"
grep -q 'com.elishakov.flowline.bench' "$STAGE/export_presets.cfg"
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$(cygpath -m ~/.android/debug.keystore)" GODOT_ANDROID_KEYSTORE_RELEASE_USER=androiddebugkey GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=android
"$G" --headless --path "$STAGE" --import > build/bench/import_log.txt 2>&1 || true
"$G" --headless --path "$STAGE" --export-release "Android Play" "$(pwd -W)/$OUT" > build/bench/build_log.txt 2>&1 || true
# Godot's last Gradle step (copying) fails on Windows paths: take Gradle's own output.
APK=$(find "$STAGE/android/build/build/outputs/apk" -name "*.apk" 2>/dev/null | head -1)
[ -n "$APK" ] && cp "$APK" "$OUT"
[ -f "$OUT" ] || { echo "BUILD FAILED"; tail -30 build/bench/build_log.txt; exit 1; }
ls -la "$OUT"
