-- =========================================================
-- Event clock (Class A theme 1, clock contract)
-- =========================================================
-- Event length, cooldown, ambient timing and price-modifier expiry used to run on
-- g_currentMission.time, which is REAL milliseconds. The same event therefore lasted
-- a different share of a game month at every time scale and every days-per-month
-- setting. RWEClock.now() is the one clock they all read now. It advances with the
-- game calendar (the environment's monotonic day and day time, so a sleep or a skip
-- advances it too) and is stated per calendar unit:
--   one authored minute (the unit event durations and cooldowns are written in)
--   is one game hour in a month of REFERENCE_DAYS_PER_PERIOD days, and it scales
--   with daysPerPeriod, so an event is the same SHARE of a month on every setting.
-- Works without Time Guard: it reads only the game's own environment.
-- The reference month is the suite's decision (Time Guard #11, 2026-12-10: 15 days).
RWEClock = RWEClock or {}
RWEClock.REFERENCE_DAYS_PER_PERIOD = 15
RWEClock.GAME_MINUTES_PER_AUTHORED_MINUTE = 60   -- at the reference month
RWEClock.MS_PER_DAY = 86400000.0   -- a float on purpose: integer maths would wrap in a 32 bit test runtime
RWEClock._acc  = 0     -- event clock, in authored milliseconds
RWEClock._last = nil   -- calendar milliseconds at the last read

--- Days per game month, never below 1.
function RWEClock.daysPerPeriod()
    local env = g_currentMission ~= nil and g_currentMission.environment or nil
    local d = env ~= nil and tonumber(env.daysPerPeriod) or nil
    if d == nil or d ~= d or d < 1 then return 1 end
    return d
end

--- Game milliseconds that pass for one authored millisecond.
function RWEClock.gameMsPerAuthoredMs()
    return RWEClock.GAME_MINUTES_PER_AUTHORED_MINUTE * RWEClock.daysPerPeriod() / RWEClock.REFERENCE_DAYS_PER_PERIOD
end

--- Calendar milliseconds, or nil before the environment exists.
function RWEClock.calendarMs()
    local env = g_currentMission ~= nil and g_currentMission.environment or nil
    if env == nil then return nil end
    local day = tonumber(env.currentMonotonicDay)
    if day == nil then return nil end
    return day * RWEClock.MS_PER_DAY + (tonumber(env.dayTime) or 0)
end

--- The event clock, in authored milliseconds. Never goes backwards.
function RWEClock.now()
    local cal = RWEClock.calendarMs()
    if cal == nil then return RWEClock._acc end
    local last = RWEClock._last
    RWEClock._last = cal
    if last ~= nil and cal > last then
        RWEClock._acc = RWEClock._acc + (cal - last) / RWEClock.gameMsPerAuthoredMs()
    end
    return RWEClock._acc
end

--- Start a fresh clock (a savegame is loaded or closed).
function RWEClock.reset()
    RWEClock._acc, RWEClock._last = 0, nil
end

--- The share of a game year that `authoredMs` of event time covers. A game year is
--- 12 months of daysPerPeriod days, and an authored minute is a fixed fraction of a
--- month, so the result does not depend on days per month or time scale.
function RWEClock.yearShare(authoredMs)
    local gameMs = RWEClock.toGameMs(authoredMs)
    return gameMs / (12 * RWEClock.daysPerPeriod() * RWEClock.MS_PER_DAY)
end

--- Authored milliseconds as game milliseconds, for display.
function RWEClock.toGameMs(authoredMs)
    return (tonumber(authoredMs) or 0) * RWEClock.gameMsPerAuthoredMs()
end
