--!load: tools/test/lua/f201_model_binding.lua, tools/test/lua/ec6_harness.lua, utils/RWEClock.lua, utils/RWEContextInput.lua, RandomWorldEvents.lua, integrations/RWEStateLedgerBridge.lua, integrations/RWEMarketBridge.lua, utils/RWESettlement.lua, events/RWEEventStateEvent.lua, events/RWESettlementNoticeEvent.lua, utils/economicEvents.lua, utils/vehicleEvents.lua, utils/fieldEvents.lua, utils/animalEvents.lua, utils/specialEvents.lua, api/RWEBaseAPI.lua, api/EconomicAPI.lua
-- D12: the event cooldown must survive a save and reload whether or not an event
-- was active at save time. restoreFromSave used to apply the saved cooldown only
-- inside the "event resumed" branch, so a save with no active event (the common
-- case) reloaded with cooldownUntil = 0 and a roll could fire at once.
-- Through the real RandomWorldEvents.lua, its own restoreFromSave, update and
-- currentStateSnapshot, and the StateLedger bridge. Logic evidence only.
local noop = function() end
F201Model.installEngine({ "RWE_TOGGLE_HUD", "RWE_TOGGLE_SETTINGS", "RWE_HUD_DRAG" })
local flashes = {}
RWEEventHUD = { new = function() return { visible = true, editMode = false, saveLayout = noop, delete = noop,
    toggleVisibility = noop, enterEditMode = noop, exitEditMode = noop, update = noop, draw = noop,
    pushFlash = function(_, text, cat, pos) flashes[#flashes + 1] = { text = text, cat = cat, pos = pos } end } end }
RWESettingsPanel = { new = function() return { delete = noop, toggle = noop, isOpen = false, update = noop, draw = noop } end }

FIELDS = { {} }
g_fieldManager = { getFields = function() return FIELDS end }

local w = EC6.world({ farms = { {1, 50000}, {2, 0} }, day = 10 })
local md = EC6.market({ version = 1, calls = w.calls })
g_MarketDynamics = md

local function clear(t) for k in pairs(t) do t[k] = nil end end

Mission00.load(w.mission)
local mgr = g_RandomWorldEvents
local ES = mgr.EVENT_STATE

local function reset()
    ES.activeEvent, ES.activeIntensity, ES.activeCategory = nil, nil, nil
    ES.eventData, ES.customPriceModifiers = {}, nil
    ES.midpointFired, ES.ambientMsgIndex, ES.nextAmbientTime = false, 1, 0
    for k in pairs(ES) do
        if k ~= "activeEvent" and k ~= "eventData" and k ~= "history" and type(ES[k]) ~= "table" and k:match("Bonus$") or (type(k) == "string" and k:match("Malus$")) then ES[k] = nil end
    end
    ES.economicCrisis, ES.durabilityBoost, ES.durabilityMalus = nil, nil, nil
    RWESettlement.reset()
    clear(w.money); clear(w.broadcasts); clear(w.calls); clear(flashes); clear(w.farmBroadcasts)
    w.husbandries[1], w.husbandries[2] = nil, nil
    clear(w.vehicles)
    md.settings.pricesEnabled = true
    g_MarketDynamics = md
    RWEMarketBridge.bind()
    RWEMarketBridge.lastPriceStatus = "available"
    mgr.events.arcadePhysics = false
    mgr.events.enabled = false
    g_localPlayer = nil
    g_server = { broadcastEvent = function(_, event) w.calls[#w.calls + 1] = "broadcastEvent"; w.broadcasts[#w.broadcasts + 1] = event end }
    w.mission.time = 1000
    EC6.setDay(w, 10)
    FIELDS = { {} }
    EC6.log = {}
end

local function lastBroadcast() return w.broadcasts[#w.broadcasts] end


mgr.events.enabled = true
mgr.events.frequency = 5
local fired = 0
local origTrigger = mgr.triggerRandomEvent
mgr.triggerRandomEvent = function() fired = fired + 1 return false end
local realRandom = math.random
math.random = function() return 0 end

-- The event clock follows the game calendar (RWEClock), never g_currentMission.time:
-- a row moves the clock by moving the calendar, in authored milliseconds.
local function advanceClock(authoredMs)
    local env = w.mission.environment
    local total = env.currentMonotonicDay * 86400000.0 + (env.dayTime or 0) + authoredMs * RWEClock.gameMsPerAuthoredMs()
    env.currentMonotonicDay = math.floor(total / 86400000.0)
    env.currentDay = env.currentMonotonicDay
    env.dayTime = total - env.currentMonotonicDay * 86400000.0
end

local function clearSaved()
    mgr._savedActiveEvent, mgr._savedActiveIntensity, mgr._savedRemainingMs = nil, nil, nil
    mgr._savedCooldownRemainingMs, mgr._savedMidpointFired = nil, nil
    mgr._savedSummaryKey, mgr._savedSummaryArgs, mgr._savedSettlement = nil, nil, nil
    mgr._savedCrisisHasPrice, mgr._savedCrisisHasLoan = nil, nil
end

-- (A) no active event at save, 30 s of cooldown left.
do
    reset(); mgr.events.enabled = true; ES.cooldownUntil = 0; fired = 0; clearSaved()
    w.mission.time = 1000
    mgr._savedCooldownRemainingMs = 30000
    local base = RWEClock.now()
    mgr:restoreFromSave()
    T.eq("A1 the saved cooldown is applied with no event to resume", ES.cooldownUntil, base + 30000)
    mgr:update(16)
    T.eq("A2 no roll fires during the restored cooldown", fired, 0)
    advanceClock(30001)
    mgr:update(16)
    T.eq("A3 a roll can fire once the cooldown has passed", fired, 1)
    T.eq("A4 the saved temp field is cleared", mgr._savedCooldownRemainingMs, nil)
end

-- (B) an event is resumed: the cooldown still applies (control, worked before).
do
    reset(); mgr.events.enabled = true; ES.cooldownUntil = 0; clearSaved()
    w.mission.time = 1000
    mgr._savedActiveEvent, mgr._savedActiveIntensity, mgr._savedRemainingMs = "market_boom", 2, 600000
    mgr._savedCooldownRemainingMs = 45000
    local base = RWEClock.now()
    mgr:restoreFromSave()
    T.eq("B1 the event resumed", ES.activeEvent, "market_boom")
    T.eq("B2 the cooldown is applied", ES.cooldownUntil, base + 45000)
end

-- (C) the saved event is not resumed (arcade event): the cooldown is kept.
do
    reset(); mgr.events.enabled = true; ES.cooldownUntil = 0; clearSaved()
    w.mission.time = 1000
    mgr._savedActiveEvent, mgr._savedActiveIntensity, mgr._savedRemainingMs = "vehicle_speed_boost", 2, 600000
    mgr._savedCooldownRemainingMs = 20000
    local base = RWEClock.now()
    mgr:restoreFromSave()
    T.eq("C1 the arcade event did not resume", ES.activeEvent, nil)
    T.eq("C2 the cooldown is still applied", ES.cooldownUntil, base + 20000)
end

-- (D) nothing saved, zero saved, an old save: no cooldown, no error.
do
    reset(); mgr.events.enabled = true; ES.cooldownUntil = 0; clearSaved()
    w.mission.time = 1000
    mgr:restoreFromSave()
    T.eq("D1 no saved value (new game or old save): cooldown stays 0", ES.cooldownUntil, 0)
    mgr._savedCooldownRemainingMs = 0
    mgr:restoreFromSave()
    T.eq("D2 a saved 0 leaves the cooldown at 0", ES.cooldownUntil, 0)
    mgr._savedCooldownRemainingMs = -5000
    mgr:restoreFromSave()
    T.eq("D3 a negative saved value never moves the cooldown (the clock is not at 0 here)", ES.cooldownUntil, 0)
end

-- (E) full round trip through the snapshot and the StateLedger block.
do
    reset(); mgr.events.enabled = true; clearSaved()
    w.mission.time = 5000
    ES.activeEvent = nil
    local base = RWEClock.now()
    ES.cooldownUntil = base + 60000
    local snap = mgr:currentStateSnapshot()
    T.eq("E1 the snapshot has no active event", snap.activeEvent, nil)
    T.eq("E2 the snapshot carries the cooldown left", snap.cooldownRemainingMs, 60000)
    local state = RWEStateLedgerBridge.buildState(mgr)
    T.eq("E3 the ledger block carries it", state.cooldownRemainingMs, 60000)
    -- Reload: new session clock.
    w.mission.time = 2000
    ES.cooldownUntil = 0
    RWEStateLedgerBridge.pendingState = state
    RWEStateLedgerBridge.applyState(mgr)
    mgr:restoreFromSave()
    T.eq("E4 after a ledger reload the cooldown is back", ES.cooldownUntil, RWEClock.now() + 60000)
end

math.random = realRandom
mgr.triggerRandomEvent = origTrigger
