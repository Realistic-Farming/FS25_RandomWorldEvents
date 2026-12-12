# Mutation battery for the saved event cooldown (bar: RWE-cooldown_restore_spec_test.lua).
# Each mutation breaks one part, runs the whole suite and expects a named FAIL; the file is restored
# byte-identical (sha256-checked). Anchors must apply exactly once. Baseline must be green.
# Usage: python3 tools/test/mutate_rwe_cooldown_restore.py [id-prefix ...]
import hashlib, os, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

def one(old, new):
    def f(t):
        assert t.count(old) == 1, (old[:60], t.count(old))
        return t.replace(old, new, 1)
    return f

RS, BR = "RandomWorldEvents.lua", "integrations/RWEStateLedgerBridge.lua"
APPLY = "es.cooldownUntil = g_currentMission.time + savedCooldown"
MUTATIONS = [
    ("M1-apply-removed", RS, one("        " + APPLY + "\n", ""), "the cooldown is never restored"),
    ("M2-apply-only-with-event", RS, one("    if savedCooldown > 0 then\n        " + APPLY, "    if savedCooldown > 0 and self._savedActiveEvent ~= nil then\n        " + APPLY), "restored only when an event was active (the old defect)"),
    ("M3-apply-only-if-resumed", RS, one("    if savedCooldown > 0 then\n        " + APPLY, "    if savedCooldown > 0 and self.EVENTS[self._savedActiveEvent or ''] ~= nil and not self:isArcadeEvent(self.EVENTS[self._savedActiveEvent]) then\n        " + APPLY), "restored only when the saved event resumes"),
    ("M4-wrong-sign", RS, one(APPLY, "es.cooldownUntil = g_currentMission.time - savedCooldown"), "the cooldown ends in the past"),
    ("M5-ignores-time", RS, one(APPLY, "es.cooldownUntil = savedCooldown"), "the saved span is used as an absolute time"),
    ("M6-doubled", RS, one(APPLY, "es.cooldownUntil = g_currentMission.time + savedCooldown * 2"), "the span is doubled"),
    ("M7-threshold-high", RS, one("if savedCooldown > 0 then", "if savedCooldown > 40000 then"), "short cooldowns are dropped"),
    ("M8-never-positive", RS, one("if savedCooldown > 0 then", "if savedCooldown > 1e12 then"), "the guard never passes"),
    ("M9-negative-allowed", RS, one("if savedCooldown > 0 then", "if savedCooldown ~= 0 then"), "a negative saved span pushes cooldownUntil into the past"),
    ("M10-snapshot-zero", RS, one("cooldownRemainingMs = math.max(0, (es.cooldownUntil or 0) - now),", "cooldownRemainingMs = 0,"), "the snapshot never carries the cooldown"),
    ("M11-ledger-out-zero", BR, one("out.cooldownRemainingMs = snap.cooldownRemainingMs or 0", "out.cooldownRemainingMs = 0"), "the ledger block drops the cooldown"),
    ("M12-ledger-in-zero", BR, one("mgr._savedCooldownRemainingMs = tonumber(data.cooldownRemainingMs) or 0", "mgr._savedCooldownRemainingMs = 0"), "the ledger restore drops the cooldown"),
    ("M13-temp-not-cleared", RS, one("    self._savedCooldownRemainingMs = nil\n", ""), "the saved temp field is left behind"),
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
