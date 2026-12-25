#!/usr/bin/env bash
# Cost of single traffic cars in a fixed scene on the PC, no phone needed:
#   bash tools/bench/traffic_check.sh REF [--tp-time] [--tp-out=C:/folder/prefix]
# Other probe:       PROBE=shadow bash tools/bench/traffic_check.sh REF --play --autopilot --seed=5 --sp-time   (or --sp-look)
# iPhone-type renderer: METHOD=mobile bash ...
# Runs a temporary copy of commit REF with its own save folder. Options: traffic_probe.gd, shadow_probe.gd, headlight_probe.gd, room_probe.gd, glow_probe.gd.
set -e
cd "$(dirname "$0")/../.."
REF=$(git rev-parse --short "$1"); shift
D="$(pwd -W)/build/bench/traffic_$REF"; N=FLOWLINE_TR_$REF
[ -d "$D/.godot" ] || { mkdir -p "$D"; cp -r .godot "$D/.godot"; }
git archive "$REF" -- . ':!docs' ':!previews' | tar -xf - -C "$D"
PROBE=${PROBE:-traffic}
cp tools/bench/${PROBE}_probe.gd tools/bench/view_guard.gd "$D/"
sed -i -e "s/config\/name=\"FLOWLINE\"/config\/name=\"$N\"/" -e 's/^\[debug\]/[autoload]\n\nBenchProbe="*res:\/\/'$PROBE'_probe.gd"\nViewGuard="*res:\/\/view_guard.gd"\n\n[debug]/' "$D/project.godot"
grep -q "$N" "$D/project.godot"
G=/c/dev/godot/Godot_v4.7.2-stable_win64_console.exe
grep -q ShaderWarmUp "$D/.godot/global_script_class_cache.cfg" || "$G" --headless --path "$D" --import > /dev/null 2>&1 || true
export __GL_SHADER_DISK_CACHE_PATH="$D/driver_cache"
[ "${WARM:-0}" = 1 ] || rm -rf "$D/driver_cache" "$HOME/AppData/Roaming/Godot/app_userdata/$N"
mkdir -p "$D/driver_cache"
R=(--rendering-method gl_compatibility --rendering-driver opengl3); [ "${METHOD:-}" = mobile ] && R=(--rendering-method mobile)
timeout 110 "$G" --path "$D" "${R[@]}" --resolution 1520x720 -- --phone --no-daily --uncapped "$@" > "$D/run.log" 2>&1 || echo "GAME EXIT CODE $?"
grep -E "^(BENCH|PARTS|COST|CASTER|LOOK|LIGHTS|FADE|TIME|PAIR)|ERROR" "$D/run.log" | grep -v "(loading)" || true
echo "full log: $D/run.log"
! grep -qE "^BENCH FAIL|SCRIPT ERROR" "$D/run.log" || { echo "NOT VALID: do not use these numbers"; exit 3; }
