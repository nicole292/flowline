"""python tools/bench/test_phone_bench.py     checks of phone_bench.py that need no phone"""
import phone_bench as p

F = {"frame": {"fps": 60}}
CK = p.SCENES["cockpit"] + ["--car=vanta"]
assert "--cam=cockpit" in CK, "the cockpit scene asks for the real cockpit"
assert p.view_problem(CK, dict(F, view="cockpit"), []) is None
assert "measured 'near'" in p.view_problem(CK, dict(F, view="near"), [])
assert "without the view check" in p.view_problem(CK, F, [])
assert p.view_problem(p.SCENES["day"], dict(F, view="near"), []) is None
assert "measured 'cockpit'" in p.view_problem(p.SCENES["day"], dict(F, view="cockpit"), [])
assert p.view_problem(p.SCENES["garage"], F, []) is None
assert "--view" in p.view_problem(CK, {}, ["x", "BENCH FAIL unknown option --view"])
for name, args in p.SCENES.items():
    assert not any(a.startswith("--view") for a in args), name
print("phone_bench checks: all passed")
