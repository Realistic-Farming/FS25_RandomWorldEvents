--!load: tools/test/lua/f201_model_binding.lua, tools/test/lua/ec6_harness.lua, utils/RWEClock.lua, utils/RWEContextInput.lua, RandomWorldEvents.lua, integrations/RWEStateLedgerBridge.lua, integrations/RWEMarketBridge.lua, utils/RWESettlement.lua, events/RWEEventStateEvent.lua, events/RWESettlementNoticeEvent.lua, utils/economicEvents.lua, utils/vehicleEvents.lua, utils/fieldEvents.lua, utils/animalEvents.lua, utils/specialEvents.lua, api/RWEBaseAPI.lua, api/EconomicAPI.lua
-- RandomWorldEvents clock contract (Class A theme 1; RWE-A4 duration, RWE-E6 interest).
-- Event length, cooldown and the loan surcharge run on the GAME CALENDAR, never on
-- g_currentMission.time (real milliseconds). Every row drives the mod through its own
-- entry (Mission00.load, FSBaseMission update via mgr:update, triggerNamedEvent,
-- restoreFromSave) and moves ONLY the clock the row names: the calendar (the
-- environment's day and day time) or real time (mission.time).
-- No Time Guard is present in this world: the mod states what it does without it
-- (it runs, from the game's own environment).
-- Authored unit: one authored minute is 60 game minutes in a 15 day month.
-- Groups: A real time moves nothing, B the calendar moves it, C same share of a month
-- at every days per month, D a skip, E time scale (dt) does nothing, F cooldown,
-- G loan surcharge, H restore, I progress, J edges.

local noop = function() end
F201Model.installEngine({ "RWE_TOGGLE_HUD", "RWE_TOGGLE_SETTINGS", "RWE_HUD_DRAG" })
RWEEventHUD = { new = function() return { visible = true, editMode = false, saveLayout = noop, delete = noop,
    toggleVisibility = noop, enterEditMode = noop, exitEditMode = noop, update = noop, draw = noop,
    pushFlash = noop } end }
RWESettingsPanel = { new = function() return { delete = noop, toggle = noop, isOpen = false, update = noop, draw = noop } end }
FIELDS = { {} }
g_fieldManager = { getFields = function() return FIELDS end }
g_TimeGuard, g_currentMission_TimeGuard = nil, nil

local DAY = 86400000.0
local w = EC6.world({ farms = { {1, 50000}, {2, 0} }, day = 10 })
g_MarketDynamics = EC6.market({ version = 1, calls = w.calls })
Mission00.load(w.mission)
local mgr = g_RandomWorldEvents
local ES = mgr.EVENT_STATE
mgr.events.enabled = false
Mission00.loadMission00Finished(w.mission)
T.ok("A0 no Time Guard in this world", g_TimeGuard == nil and w.mission.timeGuard == nil)

--- A fresh world at a days-per-month setting; the mod is booted again on it.
local realMathRandom = math.random
local function boot(dpp, day)
    w = EC6.world({ farms = { {1, 50000}, {2, 0} }, day = day or 10, daysPerPeriod = dpp })
    g_MarketDynamics = EC6.market({ version = 1, calls = w.calls })
    Mission00.load(w.mission)
    mgr = g_RandomWorldEvents
    ES = mgr.EVENT_STATE
    ES.activeEvent, ES.activeIntensity, ES.activeCategory, ES.cooldownUntil = nil, nil, nil, 0
    ES.eventData, ES.customPriceModifiers = {}, nil
    mgr.events.enabled = false
    RWESettlement.reset()
    Mission00.loadMission00Finished(w.mission)
    mgr.events.enabled = false
    w.mission.time = 1000
    math.random = realMathRandom
end
--- Move the calendar by game milliseconds; real time stays put.
local function calendar(gameMs)
    local env = w.mission.environment
    local total = env.currentMonotonicDay * 86400000.0 + (env.dayTime or 0) + gameMs
    env.currentMonotonicDay = math.floor(total / 86400000.0)
    env.currentDay = env.currentMonotonicDay
    env.dayTime = total - env.currentMonotonicDay * 86400000.0
end
--- Move real time only (milliseconds the engine reports as g_currentMission.time).
local function realTime(ms) w.mission.time = w.mission.time + ms end
--- An event start with a fixed length (the longest authored length, 60 minutes).
local function startFixed(name, intensity)
    math.random = function(a, b) if b ~= nil then return b end; return 0.99 end
    local r = mgr:triggerNamedEvent(name, intensity or 2)
    math.random = realMathRandom
    return r
end
local function frame() mgr:update(16) end

-- =====================================================================
-- A: real time moves nothing
-- =====================================================================
boot(15)
startFixed("market_boom", 2)
local D = ES.eventDuration
T.eq("A1 [reached: an event is running with the longest authored length]", ES.activeEvent, "market_boom")
T.eq("A2 the authored length is 60 minutes", D, 3600000)
realTime(10 * DAY)       -- ten real days pass, the calendar does not
frame()
T.eq("A3 ten real days later the event is still running", ES.activeEvent, "market_boom")
T.near("A4 progress does not move with real time", mgr:getProgress(), 0, 1e-9)
T.eq("A5 remaining seconds do not move with real time", mgr:getRemainingTime(), 3600)

-- =====================================================================
-- B: the calendar moves it
-- =====================================================================
calendar(D * 60 - 1000)  -- just under the end: 60 authored minutes = 60 game hours = 2.5 days
frame()
T.eq("B1 one second before the end it is running", ES.activeEvent, "market_boom")
calendar(2000)
frame()
T.eq("B2 after its length of calendar time it ends", ES.activeEvent, nil)

-- =====================================================================
-- C: the same SHARE of a month at 1, 3, 15 and 28 days per month
-- =====================================================================
for _, dpp in ipairs({ 1, 3, 15, 28 }) do
    boot(dpp)
    startFixed("market_boom", 2)
    local d = ES.eventDuration
    local lengthMs = d * 60.0 * dpp / 15          -- game milliseconds the event should last
    local share = lengthMs / (dpp * DAY)        -- of a game month
    T.near("C0 share of a month at " .. dpp .. " days a month", share, 3600000 * 60.0 / (15 * DAY), 1e-9)
    calendar(lengthMs - 1000)
    frame()
    T.eq("C1 " .. dpp .. " days a month: running just before its share of a month", ES.activeEvent, "market_boom")
    calendar(2000)
    frame()
    T.eq("C2 " .. dpp .. " days a month: ended after its share of a month", ES.activeEvent, nil)
end

-- =====================================================================
-- D: a skip (sleeping) crosses the whole event in ONE frame
-- =====================================================================
boot(15)
startFixed("market_boom", 2)
calendar(3 * DAY)
frame()
T.eq("D1 a three day skip ends a 2.5 day event in one frame", ES.activeEvent, nil)
boot(15)
startFixed("market_boom", 2)
calendar(1 * DAY)
frame()
T.eq("D2 a one day skip leaves a 2.5 day event running", ES.activeEvent, "market_boom")

-- =====================================================================
-- E: time scale (what dt is) does nothing; only the calendar counts
-- =====================================================================
boot(15)
startFixed("market_boom", 2)
for _ = 1, 50 do mgr:update(5000000) end     -- huge frames: a fast time scale, calendar still
T.eq("E1 fifty huge frames, calendar still: running", ES.activeEvent, "market_boom")
calendar(D * 60 + 1000)
mgr:update(1)                                -- a tiny frame carries the calendar jump
T.eq("E2 one tiny frame after the calendar passed the end: ended", ES.activeEvent, nil)

-- =====================================================================
-- F: the cooldown is calendar time
-- =====================================================================
boot(15)
mgr.events.enabled = true
mgr.events.frequency = 5
mgr.events.cooldown = 30
ES.cooldownUntil = 0
math.random = function(a, b) if b ~= nil then return a end; return 0 end   -- every roll triggers
RWEClock.now()    -- the first frame of a session reads the clock
realTime(5 * DAY) -- the cooldown deadline must not pick up this real time
calendar(60000)   -- the clock has moved off 0
frame()
local first = ES.activeEvent
T.ok("F0 [reached: a random event started and set a cooldown]", first ~= nil and ES.cooldownUntil > 0)
mgr:_endActiveEvent("test")
realTime(10 * DAY)
frame()
T.eq("F1 ten real days later the cooldown still holds", ES.activeEvent, nil)
local cooldownGameMs = 30 * 60000 * ((11 - 5) / 10) * 60   -- authored 18 minutes = 18 game hours
calendar(cooldownGameMs - 2000)
frame()
T.eq("F2 just inside the cooldown no event starts", ES.activeEvent, nil)
calendar(4000)
frame()
T.ok("F3 after the cooldown in calendar time an event starts", ES.activeEvent ~= nil)
math.random = realMathRandom

-- =====================================================================
-- G: the loan surcharge is an annual rate over the event's share of a year
-- =====================================================================
local amounts = {}
for _, dpp in ipairs({ 1, 15, 28 }) do
    boot(dpp)
    startFixed("loan_interest", 3)
    local l = RWESettlement.pending[1] and RWESettlement.pending[1][1]
    amounts[dpp] = l and l.amount
end
-- 3 x 2% a year, 60 authored minutes = 60 game hours at a 15 day month; a year is 4320 such hours
T.eq("G1 loan_interest: 50000 x 0.02 x 3 x 60/4320 (floored)", amounts[15], -41)
T.eq("G2 the same charge at 1 day a month", amounts[1], amounts[15])
T.eq("G3 the same charge at 28 days a month", amounts[28], amounts[15])
boot(15)
startFixed("economic_crisis", 4)
local c = RWESettlement.pending[1] and RWESettlement.pending[1][1]
T.eq("G4 economic_crisis: 50000 x 0.05 x 4 x 60/4320 (floored)", c and c.amount, -138)
T.ok("G5 a loan surcharge is far below the old one-hit 2% x intensity of the loan", amounts[15] ~= nil and amounts[15] > -300)

-- =====================================================================
-- H: restore: the saved remaining time runs on the calendar
-- =====================================================================
boot(15)
mgr._savedActiveEvent, mgr._savedActiveIntensity = "harvest_bonus", 2
mgr._savedSummaryKey = "rwe_summary_price_rise"
mgr._savedRemainingMs, mgr._savedCooldownRemainingMs = 600000, 0
mgr._savedMidpointFired, mgr._savedSummaryArgs, mgr._savedSettlement = false, {}, {}
mgr:restoreFromSave()
T.eq("H1 [reached: the saved event resumed]", ES.activeEvent, "harvest_bonus")
realTime(10 * DAY)
frame()
T.eq("H2 real time does not end a resumed event", ES.activeEvent, "harvest_bonus")
calendar(600000 * 60 + 1000)
frame()
T.eq("H3 the saved remaining event time ends it on the calendar", ES.activeEvent, nil)

-- =====================================================================
-- I: progress and remaining read the same clock
-- =====================================================================
boot(15)
startFixed("market_boom", 2)
calendar(D * 60 / 2)
T.near("I1 half the calendar length is progress 0.5", mgr:getProgress(), 0.5, 1e-6)
T.eq("I2 remaining seconds are half the authored length", mgr:getRemainingTime(), 1800)
T.near("I3 the companion read agrees", mgr:getActiveEvent().remainingMs, D / 2, 1)

-- =====================================================================
-- J: edges
-- =====================================================================
boot(0)                                   -- days per month 0 (bad value): treated as 1, no divide by zero
startFixed("market_boom", 2)
frame()
T.eq("J1a days per month 0: the event is not ended at once (no zero scale)", ES.activeEvent, "market_boom")
calendar(D * 60 / 15 / 2)
T.near("J1b days per month 0: progress is half after half the length", mgr:getProgress(), 0.5, 1e-6)
calendar(D * 60 / 15 / 2 + 1000)          -- 1 day a month: 4 game minutes per authored minute
frame()
T.eq("J1 days per month 0 behaves as 1", ES.activeEvent, nil)

boot(15)
startFixed("market_boom", 2)
local before = mgr:getProgress()
calendar(D * 60 / 2)
local half = mgr:getProgress()
calendar(-5 * DAY)                        -- a different save's calendar: the clock never runs backwards
local after = mgr:getProgress()
T.ok("J2 [reached: progress advanced]", half > before)
T.ok("J3 the clock never runs backwards", after >= half - 1e-9)

boot(15)
startFixed("market_boom", 2)
calendar(D * 60 / 2)
mgr:getProgress()
Mission00.load(w.mission)                 -- a savegame is loaded: a fresh clock
T.near("J4 a new mission starts the clock at 0", RWEClock.now(), 0, 1e-9)

boot(15)
local env = w.mission.environment
w.mission.environment = nil               -- before the environment exists
local ok = pcall(function() frame(); return RWEClock.now() end)
T.ok("J5 no environment: the update does not throw", ok)
w.mission.environment = env

-- =====================================================================
-- K: the third-party price hook's duration is game minutes on the calendar
-- =====================================================================
boot(15)
g_fillTypeManager = { getFillTypeIndexByName = function(_, n) if n == "MAIZE" then return 8 end end,
                      getFillTypeByIndex = function(_, i) if i == 8 then return {} end end }
startFixed("market_boom", 2)
T.eq("K1 [reached: the hook set a 120 game minute term]", RWEEconomicAPI:setPriceModifier("MAIZE", 1.2, 120), true)
realTime(10 * DAY)
T.eq("K2 ten real days later the term is still set", RWEEconomicAPI:getPriceModifier("MAIZE"), 1.2)
T.near("K2b the price bridge still multiplies the term in (1.2 event x 1.2 term)", RWEMarketBridge.modifier({ fillTypeIndex = 8 }), 1.44, 1e-9)
calendar(119 * 60000)
T.eq("K3 119 game minutes: still set", RWEEconomicAPI:getPriceModifier("MAIZE"), 1.2)
calendar(2 * 60000)
T.eq("K4 121 game minutes: expired", RWEEconomicAPI:getPriceModifier("MAIZE"), nil)
T.near("K4b the price bridge drops the expired term (event term only)", RWEMarketBridge.modifier({ fillTypeIndex = 8 }), 1.2, 1e-9)
g_fillTypeManager = nil

-- =====================================================================
-- L: days per month changes in the middle of a save (the engine applies the planned
--    length at a season change and rescales currentDay, never currentMonotonicDay)
-- =====================================================================
boot(15)
startFixed("market_boom", 2)
calendar(D * 60 / 2)                      -- half the event at 15 days a month
local half2 = mgr:getProgress()
w.mission.environment.daysPerPeriod = 1   -- the setting changes; the calendar does not jump
frame()
T.near("L1 the clock does not jump when days per month changes", mgr:getProgress(), half2, 1e-6)
calendar(D * 60 / 15 / 2 - 1000)          -- the rest of the event at the NEW rate (4 game minutes per authored minute)
frame()
T.eq("L2 the rest runs at the new rate, just before its end it is still running", ES.activeEvent, "market_boom")
calendar(2000)
frame()
T.eq("L3 and it ends at the new rate (no stall, no jump)", ES.activeEvent, nil)
w.mission.environment.daysPerPeriod = 15

-- =====================================================================
-- M: a client counts the synced remainder down on the calendar
-- =====================================================================
boot(15)
local savedServer = g_server
g_server = nil
mgr:applySyncedState({ activeEvent = "market_boom", activeIntensity = 2, activeCategory = "economic", remainingMs = 600000 })
realTime(10 * DAY)
T.near("M1 a client's progress does not move with real time", mgr:getProgress(), 0, 1e-9)
calendar(300000 * 60)
T.near("M2 half the synced remainder on the calendar is progress 0.5", mgr:getProgress(), 0.5, 1e-6)
g_server = savedServer

-- =====================================================================
-- N: the price hook at 28 days a month (game minutes, not authored minutes)
-- =====================================================================
boot(28)
g_fillTypeManager = { getFillTypeIndexByName = function(_, n) if n == "MAIZE" then return 8 end end,
                      getFillTypeByIndex = function(_, i) if i == 8 then return {} end end }
startFixed("market_boom", 2)
RWEEconomicAPI:setPriceModifier("MAIZE", 1.2, 120)
calendar(119 * 60000)
T.eq("N1 28 days a month: 119 game minutes, still set", RWEEconomicAPI:getPriceModifier("MAIZE"), 1.2)
calendar(2 * 60000)
T.eq("N2 28 days a month: 121 game minutes, expired", RWEEconomicAPI:getPriceModifier("MAIZE"), nil)
g_fillTypeManager = nil

-- =====================================================================
-- O: a loan too small for the surcharge: no loan part, no zero charge
-- =====================================================================
boot(15)
w.byId[1].loan = 100
mgr:triggerNamedEvent("economic_crisis", 4)
T.eq("O1 [reached: the crisis started on the price part]", ES.activeEvent, "economic_crisis")
T.eq("O2 no loan part is announced for a loan whose charge rounds to 0", ES.eventData.crisisHasLoan, false)
T.eq("O3 and no zero line is queued", RWESettlement.pending[1], nil)
w.byId[1].loan = 50000
