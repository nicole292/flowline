#!/usr/bin/env bash
# What the road or building material costs, and whether a cheaper version looks the same,
# on the PC, no phone needed. The candidates are patches in tools/bench/proposals.
#   bash tools/bench/material_check.sh REF --play --autopilot --seed=5 --env=day --district=city --mp-mat=building --mp-set=night,full
#   ... --mp-mat=road --mp-set=lines,packed,both     pictures instead of timing: --mp-look
#   ... --mp-mat=pair --mp-set=pair                  both materials changed together
# Two real builds instead of candidates in one build, each with only its own shaders (start them in turn):
#   for r in OLD NEW NEW OLD OLD NEW; do bash tools/bench/material_check.sh $r --play --autopilot --seed=5 \
#     --env=day --district=city --cam=near --mp-mat=pair --mp-own=day,sunset,night,tunnel; done
# iPhone-type renderer: METHOD=mobile bash ...       other size: RES=2280x1080 bash ...
# Runs a temporary copy of commit REF with its own save folder. Options: material_probe.gd.
# Timing: nothing else may run on the PC. The first run prepares the copy (a minute or so).
set -e
cd "$(dirname "$0")/../.."
REF=$(git rev-parse --short "$1"); shift
D="$(pwd -W)/build/bench/material_$REF"; N=FLOWLINE_MT_$REF
G=/c/dev/godot/Godot_v4.7.2-stable_win64_console.exe
[ -d "$D/.godot" ] || { mkdir -p "$D"; cp -r .godot "$D/.godot"; }
git archive "$REF" -- . ':!docs' ':!previews' | tar -xf - -C "$D"
cp tools/bench/material_probe.gd tools/bench/view_guard.gd "$D/"
case " $* " in *" --mp-own="*) ;; *) python tools/bench/material_versions.py "$D" ;; esac   # a build is compared as it is
[ -f "$D/assets/env/textures/asphalt_albedo_rough.png" ] || python tools/bench/material_versions.py --pack "$D/assets/env/textures"
sed -i -e "s/config\/name=\"FLOWLINE\"/config\/name=\"$N\"/" -e 's/^\[debug\]/[autoload]\n\nBenchProbe="*res:\/\/material_probe.gd"\nViewGuard="*res:\/\/view_guard.gd"\n\n[debug]/' "$D/project.godot"
grep -q "$N" "$D/project.godot"
[ -f "$D/imported" ] || { "$G" --headless --path "$D" --import > /dev/null 2>&1 || true; touch "$D/imported"; }
R=(--rendering-method gl_compatibility --rendering-driver opengl3); [ "${METHOD:-}" = mobile ] && R=(--rendering-method mobile)
timeout 110 "$G" --path "$D" "${R[@]}" --resolution "${RES:-1520x720}" -- --phone --no-daily --no-autopause --uncapped "$@" > "$D/run.log" 2>&1 || echo "GAME EXIT CODE $?"
grep -E "^(BENCH|LOOK|PAIR|OWN|LIGHTS)|ERROR" "$D/run.log" || true
echo "full log: $D/run.log"
! grep -qE "^BENCH FAIL|SCRIPT ERROR|SHADER ERROR" "$D/run.log" || { echo "NOT VALID: do not use these numbers"; exit 3; }
