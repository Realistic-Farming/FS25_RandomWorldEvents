# RWE clock contract (Class A theme 1): does the bar catch the versions that would
# ship the clock wrong? Each mutant edits ONE file and must make
# tools/test/lua/RWE-clock_contract_test.lua fail.
#
#   M01 event end back on real time           M10 calendar ignores the day time (no skip inside a day)
#   M02 cooldown gate back on real time       M11 mission load does not reset the clock
#   M03 cooldown set on real time             M12 loan line ignores the share of a year
#   M04 event start on real time              M13 share uses the shortest event, not the active one
#   M05 no days-per-month scaling             M14 clock advance not divided by the scale
#   M06 reference month 30 instead of 15      M15 progress back on real time
#   M07 days-per-month scaling inverted       M16 restore start on real time
#   M08 year share with a fixed 15 day month  M17 zero days per month not clamped
#   M09 the clock can run backwards           M18 price hook expiry on real minutes
#   M19 crisis loan line ignores the share    M20 price-modifier expiry not on the event clock
#
# Every anchor must apply EXACTLY once; restore is proved by sha256. "ANCHOR
# MISMATCH" never counts as a kill.
# Run from the repo root:  python3 tools/test/mutate_rwe_clock.py [id-prefix ...]
import hashlib, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
def p(rel): return os.path.join(ROOT, rel)

MAIN = "RandomWorldEvents.lua"
CLK = "utils/RWEClock.lua"
ECO = "utils/economicEvents.lua"
API = "api/EconomicAPI.lua"
BRG = "integrations/RWEMarketBridge.lua"

MUTATIONS = [
 ("M01-event-end-on-real-time", MAIN,
  [("and RWEClock.now() > (self.EVENT_STATE.eventStartTime + (self.EVENT_STATE.eventDuration or 0)) then",
    "and g_currentMission.time > (self.EVENT_STATE.eventStartTime + (self.EVENT_STATE.eventDuration or 0)) then", 1)],
  "the event ends by real milliseconds again"),
 ("M02-cooldown-gate-on-real-time", MAIN,
  [("if RWEClock.now() > (self.EVENT_STATE.cooldownUntil or 0) then", "if g_currentMission.time > (self.EVENT_STATE.cooldownUntil or 0) then", 1)],
  "the cooldown gate reads real time"),
 ("M03-cooldown-set-on-real-time", MAIN,
  [("self.EVENT_STATE.cooldownUntil = RWEClock.now() + (cooldownMs * frequencyFactor)", "self.EVENT_STATE.cooldownUntil = g_currentMission.time + (cooldownMs * frequencyFactor)", 1)],
  "the cooldown deadline is real time"),
 ("M04-event-start-on-real-time", MAIN,
  [("self.EVENT_STATE.eventStartTime  = RWEClock.now()", "self.EVENT_STATE.eventStartTime  = g_currentMission.time", 1)],
  "the event starts on the real clock"),
 ("M05-no-days-per-month-scaling", CLK,
  [("RWEClock.GAME_MINUTES_PER_AUTHORED_MINUTE * RWEClock.daysPerPeriod() / RWEClock.REFERENCE_DAYS_PER_PERIOD",
    "RWEClock.GAME_MINUTES_PER_AUTHORED_MINUTE", 1)],
  "an event is the same number of game days at every month length"),
 ("M06-reference-month-30", CLK,
  [("RWEClock.REFERENCE_DAYS_PER_PERIOD = 15", "RWEClock.REFERENCE_DAYS_PER_PERIOD = 30", 1)],
  "the old reference month"),
 ("M07-scaling-inverted", CLK,
  [("RWEClock.GAME_MINUTES_PER_AUTHORED_MINUTE * RWEClock.daysPerPeriod() / RWEClock.REFERENCE_DAYS_PER_PERIOD",
    "RWEClock.GAME_MINUTES_PER_AUTHORED_MINUTE * RWEClock.REFERENCE_DAYS_PER_PERIOD / RWEClock.daysPerPeriod()", 1)],
  "a longer month makes events shorter"),
 ("M08-year-share-fixed-month", CLK,
  [("(12 * RWEClock.daysPerPeriod() * RWEClock.MS_PER_DAY)", "(12 * RWEClock.REFERENCE_DAYS_PER_PERIOD * RWEClock.MS_PER_DAY)", 1)],
  "the share of a year depends on days per month"),
 ("M09-clock-runs-backwards", CLK,
  [("if last ~= nil and cal > last then", "if last ~= nil then", 1)],
  "a calendar that steps back rewinds the clock"),
 ("M10-calendar-ignores-day-time", CLK,
  [("return day * RWEClock.MS_PER_DAY + (tonumber(env.dayTime) or 0)", "return day * RWEClock.MS_PER_DAY", 1)],
  "the clock moves only at midnight"),
 ("M11-load-does-not-reset", MAIN,
  [("local function load(mission)\n    RWEClock.reset()\n", "local function load(mission)\n", 1)],
  "a new savegame keeps the old clock"),
 ("M12-loan-line-ignores-year-share", ECO,
  [("local line = RWESettlement.loanLine(farm, 0.02, i, loanYearShare(true))", "local line = RWESettlement.loanLine(farm, 0.02, i)", 1)],
  "the one-hit interest charge again"),
 ("M13-share-uses-shortest-event", ECO,
  [("if active and m ~= nil and (m.EVENT_STATE.eventDuration or 0) > 0 then", "if false and m ~= nil and (m.EVENT_STATE.eventDuration or 0) > 0 then", 1)],
  "the charge ignores the length of the event that runs"),
 ("M14-advance-not-scaled", CLK,
  [("RWEClock._acc = RWEClock._acc + (cal - last) / RWEClock.gameMsPerAuthoredMs()", "RWEClock._acc = RWEClock._acc + (cal - last)", 1)],
  "game milliseconds counted as authored milliseconds"),
 ("M15-progress-on-real-time", MAIN,
  [("    local elapsed = RWEClock.now() - (s.eventStartTime or 0)\n    return math.max(0, math.min(1, elapsed / s.eventDuration))",
    "    local elapsed = (g_currentMission and g_currentMission.time or 0) - (s.eventStartTime or 0)\n    return math.max(0, math.min(1, elapsed / s.eventDuration))", 1)],
  "progress reads real time"),
 ("M16-restore-start-on-real-time", MAIN,
  [("es.eventStartTime       = RWEClock.now()", "es.eventStartTime       = g_currentMission.time", 1)],
  "a resumed event starts on the real clock"),
 ("M17-zero-days-not-clamped", CLK,
  [("if d == nil or d ~= d or d < 1 then return 1 end", "if d == nil or d ~= d then return 1 end", 1)],
  "days per month 0 gives a zero scale"),
 ("M18-price-hook-real-minutes", API,
  [("expiresAt = RWEClock.now() + (durationMin * 60000) / RWEClock.gameMsPerAuthoredMs()", "expiresAt = RWEClock.now() + (durationMin * 60000)", 1)],
  "the hook's game minutes counted as authored minutes"),
 ("M19-crisis-loan-line-ignores-share", ECO,
  [("local line = RWESettlement.loanLine(farm, 0.05, i, loanYearShare(true))", "local line = RWESettlement.loanLine(farm, 0.05, i)", 1)],
  "the crisis one-hit charge again"),
 ("M20-price-expiry-on-real-time", BRG,
  [("entry.expiresAt ~= nil and RWEClock.now() > entry.expiresAt", "entry.expiresAt ~= nil and g_currentMission ~= nil and g_currentMission.time > entry.expiresAt", 1)],
  "a custom price term expires on real time"),
 ("M21-absolute-clock", CLK,
  [("    local last = RWEClock._last\n", "    local last = RWEClock._last\n    RWEClock._origin = RWEClock._origin or cal\n", 1),
   ("RWEClock._acc = RWEClock._acc + (cal - last) / RWEClock.gameMsPerAuthoredMs()", "RWEClock._acc = (cal - RWEClock._origin) / RWEClock.gameMsPerAuthoredMs()", 1)],
  "the clock is calendar time over the CURRENT month length, so it jumps when days per month changes"),
 ("M22-client-start-real-time", MAIN,
  [("        es.eventStartTime  = RWEClock.now()\n        es.eventDuration   = tonumber(p.remainingMs) or 0", "        es.eventStartTime  = g_currentMission.time\n        es.eventDuration   = tonumber(p.remainingMs) or 0", 1)],
  "a client counts the synced remainder on real time"),
]

BAR = "RWE-clock_contract_test.lua"

def sha(b): return hashlib.sha256(b).hexdigest()

def run_suite():
    r = subprocess.run(["node", "run-tests.mjs"], cwd=os.path.join(ROOT, "tools", "test"),
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    out = r.stdout + r.stderr
    bar_failed = any(l.startswith("✗") and BAR in l for l in out.splitlines())
    fails = [l.strip() for l in out.splitlines() if "FAIL" in l]
    return r.returncode, bar_failed, fails

only = sys.argv[1:]
rc, bar_failed, fails = run_suite()
if rc != 0:
    print("BASELINE IS NOT GREEN; fix that before trusting any mutation result.")
    for l in fails[:10]: print("   " + l)
    sys.exit(2)
print("baseline green")

killed, survived, badedit = [], [], []
for mid, rel, edits, why in MUTATIONS:
    if only and not any(mid.startswith(o) for o in only): continue
    path = p(rel)
    with open(path, "rb") as f: original = f.read()
    ok, mutated = True, original
    for old, new, want in edits:
        ob, nb = old.encode("utf-8"), new.encode("utf-8")
        n = mutated.count(ob)
        if n != want:
            badedit.append((mid, "anchor matched %dx, expected %d" % (n, want)))
            print("  !! %s: ANCHOR MISMATCH (%d != %d), mutation NOT applied" % (mid, n, want))
            ok = False; break
        mutated = mutated.replace(ob, nb, want)
    if not ok: continue
    with open(path, "wb") as f: f.write(mutated)
    try:
        rc, bar_failed, fails = run_suite()
    finally:
        with open(path, "wb") as f: f.write(original)
    with open(path, "rb") as f:
        if sha(f.read()) != sha(original):
            print("  !! %s: RESTORE FAILED, stopping" % mid); sys.exit(3)
    if rc != 0 and bar_failed:
        killed.append(mid); tag = "KILLED  "
    elif rc != 0:
        killed.append(mid); tag = "KILLED* "   # killed by another file only
    else:
        survived.append((mid, why)); tag = "SURVIVED"
    print("  %s %s" % (tag, mid)); print("        (%s)" % why)
    for l in [x for x in fails if "clock" in x.lower() or "RWE-clock" in x][:2]:
        print("        " + l[:170].encode("ascii", "replace").decode("ascii"))

print("\nkilled %d, survived %d, bad anchors %d" % (len(killed), len(survived), len(badedit)))
for mid, why in survived: print("  SURVIVED: %s (%s)" % (mid, why))
sys.exit(1 if survived or badedit else 0)
