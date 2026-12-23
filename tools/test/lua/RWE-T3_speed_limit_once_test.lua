--!load: utils/VehiclePhysics.lua
-- RWE-T3: an event's speed scale reaches the engine's speed limit exactly ONCE.
-- The engine's own getSpeedLimit (dataS/scripts/vehicles/Vehicle.lua:2844-2871, copied
-- below, damage reduction included) reads the raw limit self.speedLimit
-- (Vehicle.lua:2872-2874) and takes the minimum with every attached implement. RWE
-- scales the result through its getSpeedLimit overwrite (utils/VehiclePhysics.lua:114).
-- Before the fix RWE ALSO wrote vehicle.speedLimit = base * scale (enforce), so a
-- vehicle with a finite limit ran at base * scale * scale.
-- Rows: S single scaling through applyEventMods / enforce, R the field is left
-- untouched and a clear leaves nothing behind, G the terrain governor on the same
-- path, I implements, N neutral and edge cases.

local DAMAGE_REDUCTION = 0.3   -- Vehicle.DAMAGED_SPEEDLIMIT_REDUCTION (Vehicle.lua:11)

-- Vehicle type function table with the engine's functions, then RWE's overwrite
-- registered the way SpecializationUtil.registerOverwrittenFunction does it
-- (specialization/SpecializationUtil.lua:44-56, Utils.overwrittenFunction wraps).
local function engineGetSpeedLimit(self, onlyIfWorking)
    local limit = math.huge
    local doCheck = self:doCheckSpeedLimit()
    if onlyIfWorking == nil or onlyIfWorking and doCheck then
        limit = self:getRawSpeedLimit()
        local damage = self:getVehicleDamage()
        if 0 < damage then
            limit = limit * (1 - damage * DAMAGE_REDUCTION)
        end
    end
    for _, implement in pairs(self.implements or {}) do
        local speed, implDo = implement.object:getSpeedLimit(onlyIfWorking)
        if onlyIfWorking == nil or onlyIfWorking and implDo then
            limit = math.min(limit, speed)
        end
        doCheck = doCheck or implDo
    end
    return limit, doCheck
end

local function newVehicle(opts)
    opts = opts or {}
    local v = {
        speedLimit = opts.speedLimit or math.huge,
        damage = opts.damage or 0,
        working = opts.working ~= false,
        implements = {},
    }
    v.doCheckSpeedLimit = function(self) return self.working end
    v.getRawSpeedLimit  = function(self) return self.speedLimit end
    v.getVehicleDamage  = function(self) return self.damage end
    v.getSpeedLimit     = engineGetSpeedLimit
    -- RWE's overwrite, wired like the engine wires an overwritten function.
    local super = v.getSpeedLimit
    v.getSpeedLimit = function(self, ...) return RWEVehiclePhysics.getSpeedLimit(self, super, ...) end
    v.getMotor = function() return nil end
    RWEVehiclePhysics.getState(v)
    if opts.noSpec then
        v.getSpeedLimit = engineGetSpeedLimit     -- type without the spec: no overwrite
    else
        RWEVehiclePhysics.onLoad(v)               -- the spec's own onLoad marks the overwrite
    end
    return v
end

-- An attached implement carrying its own working limit (not a vehicle with the spec).
local function implement(limit)
    local o = { speedLimit = limit, implements = {} }
    o.doCheckSpeedLimit = function() return true end
    o.getRawSpeedLimit  = function(self) return self.speedLimit end
    o.getVehicleDamage  = function() return 0 end
    o.getSpeedLimit     = engineGetSpeedLimit
    return { object = o }
end

g_RandomWorldEvents = nil
g_localPlayer = nil

-- S: single scaling
do
    local v = newVehicle({ speedLimit = 20 })
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    T.near("S1 NAMED: ONCE, a slowdown 0.5 on a 20 km/h limit gives 10 (not 5)", (v:getSpeedLimit(true)), 10, 1e-9)

    v = newVehicle({ speedLimit = 20 })
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 1.5 })
    T.near("S2 a boost 1.5 on a 20 km/h limit gives 30 (not 45)", (v:getSpeedLimit(true)), 30, 1e-9)

    -- the per-frame path (onUpdate -> enforce) must not stack on a second frame either
    v = newVehicle({ speedLimit = 20 })
    v.isServer = true
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    for _ = 1, 5 do RWEVehiclePhysics.onUpdate(v, 16) end
    T.near("S3 five update frames later the limit is still 10", (v:getSpeedLimit(true)), 10, 1e-9)

    v = newVehicle({ speedLimit = 20, damage = 0.5 })
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    T.near("S4 damage reduction stays in: 20 x (1 - 0.5 x 0.3) x 0.5 = 8.5", (v:getSpeedLimit(true)), 8.5, 1e-9)
end

-- R: the raw field is the game's, never ours
do
    local v = newVehicle({ speedLimit = 20 })
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    T.eq("R1 NAMED: UNTOUCHED, vehicle.speedLimit still holds the stock 20 during the event", v.speedLimit, 20)
    RWEVehiclePhysics.clearEventMods(v)
    T.eq("R2 after the event the raw limit is the stock 20", v.speedLimit, 20)
    T.near("R3 and the engine limit is the stock 20", (v:getSpeedLimit(true)), 20, 1e-9)

    -- another mod or the game changes the limit during the event: ours must not undo it
    v = newVehicle({ speedLimit = 20 })
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    v.speedLimit = 12
    RWEVehiclePhysics.clearEventMods(v)
    T.eq("R4 a limit changed by someone else during the event survives the clear", v.speedLimit, 12)

    v = newVehicle({ speedLimit = 20 })
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    RWEVehiclePhysics.onDelete(v)
    T.eq("R5 deleting the vehicle leaves the raw limit alone", v.speedLimit, 20)
end

-- G: terrain governor (Arcade Physics on, the player's vehicle on ice)
do
    local v = newVehicle({ speedLimit = 20 })
    v.isServer = true
    v.spec_wheels = { wheels = { { physics = { hasGroundContact = true,
        getSurfaceSoundAttributes = function() return "ice" end } } } }
    g_RandomWorldEvents = { physics = { enabled = true, wheelGripMultiplier = 1.0 },
                            allowsArcadePhysics = function() return true end }
    g_localPlayer = { getCurrentVehicle = function() return v end }
    RWEVehiclePhysics.onUpdate(v, 16)
    local expected = 20 * (0.6 + 0.4 * 0.60)   -- ice grip 0.60 -> speed scale 0.84
    T.near("G1 governor on ice scales the 20 km/h limit once (16.8)", (v:getSpeedLimit(true)), expected, 1e-9)
    T.near("G2 the raw field carries the governor's share (16.8)", v.speedLimit, expected, 1e-9)
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    RWEVehiclePhysics.onUpdate(v, 16)
    T.near("G3 governor 0.84 and event 0.5 compose once: 8.4 (not 7.06)", (v:getSpeedLimit(true)), 8.4, 1e-9)
    RWEVehiclePhysics.clearEventMods(v)
    RWEVehiclePhysics.onUpdate(v, 16)
    T.near("G4 event over, governor still on: back to 16.8", (v:getSpeedLimit(true)), expected, 1e-9)
    g_localPlayer = { getCurrentVehicle = function() return nil end }   -- player leaves
    RWEVehiclePhysics.onLeaveVehicle(v)
    T.eq("G5 NAMED: RESTORED, leaving the vehicle puts the stock 20 back in the raw field", v.speedLimit, 20)
    v.speedLimit = 12
    RWEVehiclePhysics.restore(v)
    T.eq("G6 a second restore never overwrites a limit this mod no longer owns", v.speedLimit, 12)
    g_RandomWorldEvents, g_localPlayer = nil, nil
end

-- G7 to G9: the governor's share leaves when the ground turns neutral mid-event; delete restores
do
    local surface = "ice"
    local v = newVehicle({ speedLimit = 20 })
    v.isServer = true
    v.spec_wheels = { wheels = { { physics = { hasGroundContact = true,
        getSurfaceSoundAttributes = function() return surface end } } } }
    g_RandomWorldEvents = { physics = { enabled = true, wheelGripMultiplier = 1.0 },
                            allowsArcadePhysics = function() return true end }
    g_localPlayer = { getCurrentVehicle = function() return v end }
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    RWEVehiclePhysics.onUpdate(v, 16)
    T.near("G7 event 0.5 on ice: raw 16.8, engine limit 8.4", v.speedLimit, 16.8, 1e-9)
    surface = "asphalt"
    RWEVehiclePhysics.onUpdate(v, 16)
    T.eq("G8 NAMED: NEUTRAL, ground turns normal while the event runs: raw back to the stock 20", v.speedLimit, 20)
    T.near("G8b and the engine limit is the event's 10", (v:getSpeedLimit(true)), 10, 1e-9)
    surface = "ice"
    RWEVehiclePhysics.onUpdate(v, 16)
    RWEVehiclePhysics.onDelete(v)
    T.eq("G9 deleting the vehicle puts the raw limit back", v.speedLimit, 20)
    g_RandomWorldEvents, g_localPlayer = nil, nil
end

-- L: leaving the vehicle during an event drops the governor's share at once
do
    local v = newVehicle({ speedLimit = 20 })
    v.isServer = true
    v.spec_wheels = { wheels = { { physics = { hasGroundContact = true,
        getSurfaceSoundAttributes = function() return "ice" end } } } }
    g_RandomWorldEvents = { physics = { enabled = true, wheelGripMultiplier = 1.0 },
                            allowsArcadePhysics = function() return true end }
    g_localPlayer = { getCurrentVehicle = function() return v end }
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    RWEVehiclePhysics.onUpdate(v, 16)
    g_localPlayer = { getCurrentVehicle = function() return nil end }
    RWEVehiclePhysics.onLeaveVehicle(v)
    T.eq("L1 NAMED: LEAVE, getting out mid-event puts the raw 20 back", v.speedLimit, 20)
    T.near("L2 and the event still scales the engine limit once: 10", (v:getSpeedLimit(true)), 10, 1e-9)
    g_RandomWorldEvents, g_localPlayer = nil, nil
end

-- X: a vehicle without the spec (no overwrite) still gets the scale once, by the raw field
do
    local v = newVehicle({ speedLimit = 20, noSpec = true })
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    T.near("X1 NAMED: NO SPEC, the raw field carries the whole scale: 10", (v:getSpeedLimit(true)), 10, 1e-9)
    RWEVehiclePhysics.clearEventMods(v)
    T.near("X2 and a clear restores the stock 20", (v:getSpeedLimit(true)), 20, 1e-9)
end

-- I: implements
do
    local v = newVehicle({ speedLimit = math.huge })
    v.implements = { implement(15) }
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    T.near("I1 an implement's working limit 15 is scaled once to 7.5", (v:getSpeedLimit(true)), 7.5, 1e-9)

    v = newVehicle({ speedLimit = 20 })
    v.implements = { implement(15) }
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    T.near("I2 implement 15 under vehicle 20: min is 15, scaled once to 7.5", (v:getSpeedLimit(true)), 7.5, 1e-9)
end

-- N: neutral and edge cases
do
    local v = newVehicle({ speedLimit = math.huge })
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    T.eq("N1 a vehicle with no finite limit stays unlimited", (v:getSpeedLimit(true)), math.huge)
    T.eq("N2 and its raw field is still math.huge", v.speedLimit, math.huge)

    v = newVehicle({ speedLimit = 20 })
    T.near("N3 no event: the limit is the stock 20", (v:getSpeedLimit(true)), 20, 1e-9)
    local _, doCheck = v:getSpeedLimit(true)
    T.eq("N3b the engine's doCheck flag passes through untouched (working)", doCheck, true)
    v.working = false
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    _, doCheck = v:getSpeedLimit(true)
    T.eq("N3c and not working", doCheck, false)

    v = newVehicle({ speedLimit = 20 })
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    RWEVehiclePhysics.clearEventMods(v)
    RWEVehiclePhysics.clearEventMods(v)
    T.near("N4 clearing twice is harmless", (v:getSpeedLimit(true)), 20, 1e-9)

    v = newVehicle({ speedLimit = 20, working = false })
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0.5 })
    T.eq("N5 not working: the engine ignores the raw limit (onlyIfWorking), so does RWE", (v:getSpeedLimit(true)), math.huge)

    v = newVehicle({ speedLimit = 20 })
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 100 })
    T.near("N6 a scale past the clamp (5.0) is clamped once: 100", (v:getSpeedLimit(true)), 100, 1e-9)
    RWEVehiclePhysics.applyEventMods(v, { speedScale = 0 })
    T.near("N7 a scale below the clamp (0.05) is clamped once: 1", (v:getSpeedLimit(true)), 1, 1e-9)

    T.ok("N8 enforce on nil does not error", pcall(RWEVehiclePhysics.enforce, nil, nil))
end
