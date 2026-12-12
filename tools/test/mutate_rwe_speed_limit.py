# Mutation battery for the speed limit scaling (bar: RWE-T3_speed_limit_once_test.lua).
# Each mutation breaks one part, runs the whole suite and expects a named FAIL; the file is restored
# byte-identical (sha256-checked). Anchors must apply exactly once. Baseline must be green.
# Usage: python3 tools/test/mutate_rwe_speed_limit.py [id-prefix ...]
import hashlib, os, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

def one(old, new):
    def f(t):
        assert t.count(old) == 1, (old[:60], t.count(old))
        return t.replace(old, new, 1)
    return f

VP = "utils/VehiclePhysics.lua"
WRITE = "vehicle.speedLimit = state.baseSpeedLimit * rawScale"
MUTATIONS = [
    ("M1-write-composed", VP, one("local rawScale = state.hasSpeedLimitOverwrite and terrainSpeed or speedScale", "local rawScale = speedScale"), "the raw field takes the event scale too (the old defect)"),
    ("M2-override-removed", VP, one("limit = limit * s.eventSpeedScale", "limit = limit"), "the overwrite no longer scales"),
    ("M3-override-squared", VP, one("limit = limit * s.eventSpeedScale", "limit = limit * s.eventSpeedScale * s.eventSpeedScale"), "the overwrite scales twice"),
    ("M4-write-ignores-terrain", VP, one("local rawScale = state.hasSpeedLimitOverwrite and terrainSpeed or speedScale", "local rawScale = 1"), "the governor no longer lowers the raw limit"),
    ("M5-written-flag-dropped", VP, one("                state.speedLimitWritten = true\n", ""), "the raw field is never restored after the governor"),
    ("M6-restore-always", VP, one("if state.speedLimitWritten and state.baseSpeedLimit ~= nil then", "if state.baseSpeedLimit ~= nil then"), "restore overwrites a limit this mod never wrote"),
    ("M7-flag-not-cleared", VP, one("    state.speedLimitWritten = false\nend", "end"), "the written flag sticks"),
    ("M8-governor-threshold", VP, one("if math.abs(rawScale - 1) > 0.001 then", "if math.abs(rawScale - 1) > 0.5 then"), "a mild governor is ignored"),
    ("M9-always-write", VP, one("if math.abs(rawScale - 1) > 0.001 then", "if true then"), "the raw field is written even with no governor"),
    ("M10-no-neutral-restore", VP, one("            else\n                RWEVehiclePhysics.restoreSpeedLimit(vehicle, state)\n            end\n", "            end\n"), "the raw field stays low after the terrain turns neutral"),
    ("M11-override-flips-flag", VP, one("    return limit, doCheck\nend\n\n-- ====", "    return limit, not doCheck\nend\n\n-- ===="), "the overwrite changes the engine's doCheck flag"),
    ("M12-clear-keeps-scale", VP, one("    s.eventSpeedScale = 1\n    s.eventAccelScale = 1\n    RWEVehiclePhysics.restore(vehicle, s)", "    s.eventAccelScale = 1\n    RWEVehiclePhysics.restore(vehicle, s)"), "clearing the event keeps the speed scale"),
    ("M13-no-clamp", VP, one("s.eventSpeedScale = clamp(mods.speedScale, 0.05, 5.0)", "s.eventSpeedScale = mods.speedScale"), "the speed scale is not clamped"),
    ("M14-delete-no-restore", VP, one("    RWEVehiclePhysics.restore(self, self._rwePhysics)\nend", "end"), "a deleted vehicle is not restored"),
    ("M15-leave-no-restore", VP, one("    RWEVehiclePhysics.restoreSpeedLimit(self, s)\n    if (s.eventSpeedScale == 1)", "    if (s.eventSpeedScale == 1)"), "leaving the vehicle mid-event keeps the governor limit"),
    ("M16-spec-flag-never-set", VP, one("    s.hasSpeedLimitOverwrite = true\n", ""), "every vehicle is treated as spec-less (scale written twice)"),
    ("M17-spec-flag-always-set", VP, one("local rawScale = state.hasSpeedLimitOverwrite and terrainSpeed or speedScale", "local rawScale = terrainSpeed"), "a spec-less vehicle gets no event scale at all"),
]

def sha(p):
    with open(p, "rb") as f: return hashlib.sha256(f.read()).hexdigest()
def run_bar():
    t = os.path.join(ROOT, "tools", "test")
    r = subprocess.run(["node", os.path.join(t, "run-tests.mjs")], capture_output=True, text=True, encoding="utf-8", cwd=t)
    return r.returncode, (r.stdout + r.stderr).strip().splitlines()

only = sys.argv[1:]
rc, out = run_bar()
if rc != 0:
    print("BASELINE IS NOT GREEN"); [print("   " + l) for l in out[-8:]]; sys.exit(2)
print("baseline green")
killed = survived = bad = 0
for mid, rel, fn, why in MUTATIONS:
    if only and not any(mid.startswith(o) for o in only): continue
    path = os.path.join(ROOT, rel); before = sha(path); raw = open(path, "rb").read()
    try: t2 = fn(raw.decode("utf-8"))
    except AssertionError as e:
        print("  BAD EDIT %s (%s)" % (mid, e)); bad += 1; continue
    open(path, "wb").write(t2.encode("utf-8"))
    try: rc, out = run_bar()
    finally:
        open(path, "wb").write(raw); assert sha(path) == before
    named = [l.strip() for l in out if l.strip().startswith("FAIL ") and not l.strip().startswith("FAIL -")]
    if rc != 0 and named:
        killed += 1; print("  KILLED   %s  (%s)\n        %s" % (mid, why, named[0][:160]))
    elif rc != 0:
        bad += 1; print("  CRASHED  %s" % mid)
    else:
        survived += 1; print("  SURVIVED %s  (%s)" % (mid, why))
print("mutations: %d killed, %d survived, %d bad edit or crash" % (killed, survived, bad))
sys.exit(0 if survived == 0 and bad == 0 else 1)
