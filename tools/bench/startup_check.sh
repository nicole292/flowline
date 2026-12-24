#!/usr/bin/env bash
# Start-up and shadow-switch test on the PC, no phone needed:
#   bash tools/bench/startup_check.sh REF [game and --sp- options]
#   e.g.  startup_check.sh HEAD --splash --phone --sp-quit=1
#         startup_check.sh HEAD --play --autopilot --phone --bench --env=day --seed=5 --sp-toggle=8,12 --sp-quit=14
# Runs a temporary copy of commit REF with its own save folder, an empty engine
# shader cache and an empty NVIDIA driver cache: like a first launch after install.
# WARM=1 keeps both caches (a normal relaunch). Options: startup_probe.gd.
set -e
cd "$(dirname "$0")/../.."
REF=$(git rev-parse --short "$1"); shift
D="$(pwd -W)/build/bench/startup_$REF"; N=FLOWLINE_ST_$REF
[ -d "$D/.godot" ] || { mkdir -p "$D"; cp -r .godot "$D/.godot"; }
git archive "$REF" -- . ':!docs' ':!previews' | tar -xf - -C "$D"
cp tools/bench/startup_probe.gd "$D/"
sed -i -e "s/config\/name=\"FLOWLINE\"/config\/name=\"$N\"/" -e 's/^\[debug\]/[autoload]\n\nStartupProbe="*res:\/\/startup_probe.gd"\n\n[debug]/' "$D/project.godot"
grep -q "$N" "$D/project.godot"
G=/c/dev/godot/Godot_v4.7.2-stable_win64_console.exe
grep -q ShaderWarmUp "$D/.godot/global_script_class_cache.cfg" || "$G" --headless --path "$D" --import > /dev/null 2>&1 || true
export __GL_SHADER_DISK_CACHE_PATH="$D/driver_cache"
[ "${WARM:-0}" = 1 ] || rm -rf "$D/driver_cache" "$HOME/AppData/Roaming/Godot/app_userdata/$N"
mkdir -p "$D/driver_cache"
timeout 110 "$G" --path "$D" --rendering-method gl_compatibility --rendering-driver opengl3 --resolution 1520x720 -- "$@" > "$D/run.log" 2>&1 || echo "GAME EXIT CODE $?"
grep -E "^PROBE|loading screen leaving|ERROR" "$D/run.log" | grep -v "(loading)" || true
echo "full log: $D/run.log"
