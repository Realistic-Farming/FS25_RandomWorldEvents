-- =========================================================
-- Random World Events - Event HUD Overlay
-- =========================================================
-- Shows active event info, cooldown status, category badge,
-- time-remaining progress bar, and flash notifications.
-- RMB on panel → drag/resize (IncomeMod/NPCFavor pattern).
-- Position/scale persisted to savegame XML.
-- Toggle: RWE_TOGGLE_HUD action (no default key, player-assigned in Controls).
-- =========================================================
-- Author: TisonK
-- =========================================================

---@class RWEEventHUD
-- BUILD 17:57 (Wizard hot-reload law 2026-08-21, FS25-HotReload-Guide.md Part 1):
-- reuse the existing class table on Ctrl+R reload so updated methods land on the
-- table live metatables already reference, instead of orphaning it.
RWEEventHUD = RWEEventHUD or {}
local RWEEventHUD_mt = Class(RWEEventHUD)

local function getHUDRenderer()
    local masterHUD = (g_currentMission and g_currentMission.masterHUD) or g_masterHUD
    return masterHUD and masterHUD.renderer or nil
end

-- ── Category metadata ─────────────────────────────────────
RWEEventHUD.CATEGORY = {
    economic = { color = {0.90, 0.75, 0.20, 1.00}, label = "ECO" },
    vehicle  = { color = {0.30, 0.60, 1.00, 1.00}, label = "VEH" },
    field    = { color = {0.30, 0.85, 0.30, 1.00}, label = "FLD" },
    wildlife = { color = {0.90, 0.55, 0.15, 1.00}, label = "WLD" },
    special  = { color = {0.70, 0.40, 1.00, 1.00}, label = "SPL" },
}

RWEEventHUD.MIN_SCALE        = 0.60
RWEEventHUD.MAX_SCALE        = 1.80
RWEEventHUD.RESIZE_HANDLE_SIZE = 0.008
-- Wizard 2026-08-21 width wave: left/right edge drag adjusts a width multiplier,
-- independent of corner-scale (NPCFavor/Workplace pattern, suite-wide).
RWEEventHUD.MIN_WIDTH_MULT = 0.7
RWEEventHUD.MAX_WIDTH_MULT = 2.5
RWEEventHUD.EDGE_BAND_W    = 0.008
RWEEventHUD.EDGE_SENS      = 3.0
RWEEventHUD.FLASH_DURATION   = 5000  -- ms a flash notification stays visible

-- =========================================================
-- Constructor
-- =========================================================

function RWEEventHUD.new(rweInstance)
    local self = setmetatable({}, RWEEventHUD_mt)

    self.rwe = rweInstance

    -- Visibility (RWE_TOGGLE_HUD toggle — not persisted)
    self.visible = true

    -- Panel anchor: top-left text origin
    -- BUILD 17:10 (Sam DESIGN 17:08): factory home splits WE off the Income box -
    -- both mods shipped (0.77, 0.90) and stacked. WE takes the top of the 0.550-0.750
    -- band (posY is the panel TOP edge per the clamp below): 0.86-0.98 tall.
    -- Saved hudLayout XML still wins on load.
    -- Wizard 2026-08-21: factory home is the suite layout Wizard arranged
    -- in-game (bottom-center lane). A saved hudLayout XML still wins on load.
    self.posX       = 0.420312
    self.posY       = 0.980000
    self.panelWidth = 0.20

    -- Layout constants at scale 1.0
    self.LINE_H      = 0.018
    self.PAD         = 0.007
    self.TEXT_TITLE  = 0.013
    self.TEXT_NORMAL = 0.011
    self.TEXT_SMALL  = 0.0095
    self.BAR_H       = 0.005556 -- 6 px at 1080p, base fill-level height

    -- Scale & edit state (IncomeMod pattern)
    self.scale            = 1.065217   -- factory suite layout (Wizard 2026-08-22)
    self.editMode         = false
    self.dragging         = false
    self.resizing         = false
    self.dragOffsetX      = 0
    self.dragOffsetY      = 0
    self.resizeStartX     = 0
    self.resizeStartY     = 0
    self.resizeStartScale = 1.0
    self.hoverCorner      = nil
    self.animTimer        = 0

    -- Width state (edge-drag, NPCFavor/Workplace pattern)
    self.widthMult          = 0.857812   -- factory suite layout (Wizard 2026-08-22)
    self.edgeDragging       = nil   -- nil | "left" | "right"
    self.edgeDragStartX     = 0
    self.edgeDragStartWidth = 1.0

    -- Camera freeze during edit mode
    self.savedCamRotX = nil
    self.savedCamRotY = nil
    self.savedCamRotZ = nil

    -- Cached panel bounds for hit-testing
    self.lastBgX = 0
    self.lastBgY = 0
    self.lastBgW = 0
    self.lastBgH = 0

    -- Deferred layout load flag (savegame directory may not be ready at construction time)
    self.layoutLoaded = false

    -- Flash notification queue
    -- Each entry: { text, categoryKey, isPositive, timer }
    self.flashQueue  = {}
    self.activeFlash = nil

    -- 1×1 pixel overlay for colored rectangles
    self.bgOverlay = nil
    if createImageOverlay then
        self.bgOverlay = createImageOverlay("dataS/menu/base/graph_pixel.dds")
    end

    -- Color palette (neutral dark base, semantic colors for status)
    self.COLORS = {
        BG           = {0.05, 0.05, 0.05, 0.82},
        BORDER       = {0.20, 0.20, 0.20, 0.45},
        DIVIDER      = {0.25, 0.25, 0.25, 0.85},
        SHADOW       = {0.00, 0.00, 0.00, 0.35},
        HEADER       = {1.00, 1.00, 1.00, 1.00},
        ENABLED      = {0.30, 0.90, 0.30, 1.00},
        DISABLED     = {0.90, 0.30, 0.30, 1.00},
        LABEL        = {0.72, 0.72, 0.72, 1.00},
        VALUE        = {1.00, 1.00, 1.00, 1.00},
        DIM          = {0.55, 0.55, 0.55, 1.00},
        READY        = {0.30, 0.85, 0.30, 1.00},
        COOLDOWN     = {0.90, 0.75, 0.20, 1.00},
        BAR_BG       = {0.15, 0.15, 0.15, 1.00},
        BAR_FILL     = {0.30, 0.75, 1.00, 1.00},
        HINT         = {0.52, 0.52, 0.52, 0.75},
        EDIT_BORDER  = {1.00, 0.60, 0.10, 0.90},
        EDIT_HANDLE  = {1.00, 0.70, 0.20, 0.85},
        FLASH_BG     = {0.12, 0.12, 0.18, 0.92},
    }

    return self
end

-- =========================================================
-- Cleanup
-- =========================================================

function RWEEventHUD:delete()
    if self.editMode then self:exitEditMode() end
    if self.bgOverlay then
        delete(self.bgOverlay)
        self.bgOverlay = nil
    end
end

-- =========================================================
-- Visibility toggle (RWE_TOGGLE_HUD)
-- =========================================================

function RWEEventHUD:toggleVisibility()
    self.visible = not self.visible
    local msg = self.visible and g_i18n:getText("rwe_hud_shown") or g_i18n:getText("rwe_hud_hidden")
    if g_currentMission and g_currentMission.hud and g_currentMission.hud.showBlinkingWarning then
        g_currentMission.hud:showBlinkingWarning(msg, 2000)
    end
end

-- =========================================================
-- Flash notification queue
-- =========================================================

--- Push an event notification to the flash queue.
-- @param text        Display text (event name / short description)
-- @param categoryKey Event category string (e.g. "economic")
-- @param isPositive  true = good event, false = bad event
function RWEEventHUD:pushFlash(text, categoryKey, isPositive)
    table.insert(self.flashQueue, {
        text        = text or "",
        categoryKey = categoryKey or "special",
        isPositive  = isPositive ~= false,
        timer       = RWEEventHUD.FLASH_DURATION,
    })
end

-- =========================================================
-- Edit mode (RMB toggle)
-- =========================================================

function RWEEventHUD:enterEditMode()
    self.editMode = true
    self.dragging = false
    if g_inputBinding and g_inputBinding.setShowMouseCursor then
        g_inputBinding:setShowMouseCursor(true)
    end
end

function RWEEventHUD:exitEditMode()
    self.editMode     = false
    self.dragging     = false
    self.resizing     = false
    self.edgeDragging = nil
    self.hoverCorner  = nil
    if g_inputBinding and g_inputBinding.setShowMouseCursor then
        g_inputBinding:setShowMouseCursor(false)
    end
    self:saveLayout()
end

-- =========================================================
-- Persistence
-- =========================================================

-- 2026-08-22 (Wizard "fix the bug so they save"): HUD layout now persists in
-- modSettings, not the savegame directory.
--
-- The old path wrote <savegameDirectory>/FS25_RandomWorldEvents_hud.xml. That file is present in savegame0,
-- 5, 6 and 8 but never appeared in savegame1, so the write is not reliable in the
-- savegame directory. SoilFertilizer already persists its HUD under modSettings and
-- its hud.xml carried the live position, scale and width through every save and
-- restart, so that is the pattern that demonstrably survives and this now matches it.
--
-- modSettings is also global rather than per-savegame, which is the right scope for a
-- HUD layout: the player arranges their screen once, not once per save.
-- getUserProfileAppPath and createFolder are engine functions, both already used by
-- SoilFertilizer, FarmTablet and MarketDynamics in this suite.
function RWEEventHUD:getLayoutPath()
    local ok, profilePath = pcall(getUserProfileAppPath)
    if ok and profilePath ~= nil and profilePath ~= "" then
        if profilePath:sub(-1) ~= "/" and profilePath:sub(-1) ~= "\\" then
            profilePath = profilePath .. "/"
        end
        local base = profilePath .. "modSettings/FS25_RandomWorldEvents"
        createFolder(profilePath .. "modSettings")
        createFolder(base)
        createFolder(base .. "/HUD")
        return base .. "/HUD/hud.xml"
    end
    -- Dedicated server or any environment with no user profile path: keep the old
    -- savegame-dir file rather than losing the layout entirely.
    if g_currentMission ~= nil and g_currentMission.missionInfo ~= nil
    and g_currentMission.missionInfo.savegameDirectory ~= nil then
        return g_currentMission.missionInfo.savegameDirectory .. "/FS25_RandomWorldEvents_hud.xml"
    end
end

--- The pre-2026-08-22 location. Read once on load so an arrangement saved before the
--- move is migrated instead of lost; the next save writes it to the new path.
function RWEEventHUD:getLegacyLayoutPath()
    if g_currentMission ~= nil and g_currentMission.missionInfo ~= nil
    and g_currentMission.missionInfo.savegameDirectory ~= nil then
        return g_currentMission.missionInfo.savegameDirectory .. "/FS25_RandomWorldEvents_hud.xml"
    end
end

function RWEEventHUD:saveLayout()
    local path = self:getLayoutPath()
    if not path then return end
    local xml = XMLFile.create("rwe_hud", path, "hudLayout")
    if xml then
        xml:setFloat("hudLayout.posX",   self.posX)
        xml:setFloat("hudLayout.posY",   self.posY)
        xml:setFloat("hudLayout.scale",  self.scale)
        xml:setFloat("hudLayout.widthMult", self.widthMult or 1.0)
        xml:setBool("hudLayout.visible", self.visible)
        xml:save()
        xml:delete()
    end
end

function RWEEventHUD:loadLayout()
    local path = self:getLayoutPath()
    if path == nil or not fileExists(path) then
        -- First run after the move: migrate the old savegame-dir sidecar.
        path = self:getLegacyLayoutPath()
        if path == nil or not fileExists(path) then return end
    end
    local xml = XMLFile.load("rwe_hud", path)
    if xml then
        self.posX    = xml:getFloat("hudLayout.posX",   self.posX)
        self.posY    = xml:getFloat("hudLayout.posY",   self.posY)
        self.scale   = xml:getFloat("hudLayout.scale",  self.scale)
        self.widthMult = math.max(RWEEventHUD.MIN_WIDTH_MULT, math.min(RWEEventHUD.MAX_WIDTH_MULT,
            xml:getFloat("hudLayout.widthMult", self.widthMult or 1.0)))
        self.visible = xml:getBool("hudLayout.visible", self.visible)
        xml:delete()
    end
end

-- =========================================================
-- Geometry helpers
-- =========================================================

function RWEEventHUD:isPointerOverHUD(posX, posY)
    return posX >= self.lastBgX and posX <= self.lastBgX + self.lastBgW
       and posY >= self.lastBgY and posY <= self.lastBgY + self.lastBgH
end

function RWEEventHUD:getResizeHandleRects()
    local hs = RWEEventHUD.RESIZE_HANDLE_SIZE
    local bx, by, bw, bh = self.lastBgX, self.lastBgY, self.lastBgW, self.lastBgH
    return {
        bl = {x = bx,           y = by,           w = hs, h = hs},
        br = {x = bx + bw - hs, y = by,           w = hs, h = hs},
        tl = {x = bx,           y = by + bh - hs, w = hs, h = hs},
        tr = {x = bx + bw - hs, y = by + bh - hs, w = hs, h = hs},
    }
end

function RWEEventHUD:hitTestCorner(posX, posY)
    for key, r in pairs(self:getResizeHandleRects()) do
        if posX >= r.x and posX <= r.x + r.w
        and posY >= r.y and posY <= r.y + r.h then
            return key
        end
    end
    return nil
end

function RWEEventHUD:hitTestEdge(posX, posY)
    local band = RWEEventHUD.EDGE_BAND_W
    local bx, by, bw, bh = self.lastBgX, self.lastBgY, self.lastBgW, self.lastBgH
    if posY >= by and posY <= by + bh then
        if posX >= bx - band / 2 and posX <= bx + band / 2 then return "left" end
        if posX >= bx + bw - band / 2 and posX <= bx + bw + band / 2 then return "right" end
    end
    return nil
end

function RWEEventHUD:clampPosition()
    local bw  = self.lastBgW
    local bh  = self.lastBgH
    local pad = self.PAD * self.scale
    self.posX = math.max(pad + 0.01,      math.min(1.0 - bw + pad - 0.01, self.posX))
    self.posY = math.max(bh - pad + 0.01, math.min(0.98,                  self.posY))
end

-- =========================================================
-- Mouse event
-- =========================================================

function RWEEventHUD:onMouseEvent(posX, posY, isDown, isUp, button)
    if not self.visible then return end

    -- RMB: exit edit mode only. Edit mode is entered exclusively via the
    -- RWE_HUD_DRAG key binding — never via right-click — so RMB is never
    -- consumed during normal play, preserving CoursePlay, AutoDrive, etc.
    if isDown and button == 3 then
        if self.editMode then
            self:exitEditMode()
            return true
        end
        return false
    end

    if not self.editMode then return false end

    if isDown and button == 1 then
        local corner = self:hitTestCorner(posX, posY)
        if corner then
            self.resizing         = true
            self.dragging         = false
            self.edgeDragging     = nil
            self.resizeStartX     = posX
            self.resizeStartY     = posY
            self.resizeStartScale = self.scale
            return
        end
        local edge = self:hitTestEdge(posX, posY)
        if edge then
            self.edgeDragging       = edge
            self.dragging           = false
            self.resizing           = false
            self.edgeDragStartX     = posX
            self.edgeDragStartWidth = self.widthMult or 1.0
            return
        end
        if self:isPointerOverHUD(posX, posY) then
            self.dragging    = true
            self.resizing    = false
            self.edgeDragging = nil
            self.dragOffsetX = posX - self.posX
            self.dragOffsetY = posY - self.posY
        end
        return
    end

    if isUp and button == 1 then
        if self.dragging or self.resizing or self.edgeDragging then
            self.dragging     = false
            self.resizing     = false
            self.edgeDragging = nil
            self:clampPosition()
        end
        return
    end

    -- Mouse movement
    if self.dragging then
        local bw = self.lastBgW
        self.posX = math.max(0.0, math.min(1.0 - bw, posX - self.dragOffsetX))
        self.posY = math.max(0.05, math.min(0.98, posY - self.dragOffsetY))
    end

    if self.resizing then
        local cx = self.lastBgX + self.lastBgW * 0.5
        local cy = self.lastBgY + self.lastBgH * 0.5
        local startDist = math.sqrt((self.resizeStartX - cx)^2 + (self.resizeStartY - cy)^2)
        local currDist  = math.sqrt((posX - cx)^2            + (posY - cy)^2)
        local delta     = (currDist - startDist) * 2.5
        self.scale = math.max(RWEEventHUD.MIN_SCALE,
            math.min(RWEEventHUD.MAX_SCALE, self.resizeStartScale + delta))
        self:clampPosition()
    end

    -- Edge width drag: dx scaled by EDGE_SENS, left edge inverted so pulling
    -- outward always widens (NPCFavor/Workplace pattern).
    if self.edgeDragging then
        local dx = posX - self.edgeDragStartX
        if self.edgeDragging == "left" then dx = -dx end
        self.widthMult = math.max(RWEEventHUD.MIN_WIDTH_MULT,
            math.min(RWEEventHUD.MAX_WIDTH_MULT, self.edgeDragStartWidth + dx * RWEEventHUD.EDGE_SENS))
        self:clampPosition()
    end

    if not self.dragging and not self.resizing and not self.edgeDragging then
        self.hoverCorner = self:hitTestCorner(posX, posY)
    end
end

-- =========================================================
-- Update (called every frame)
-- =========================================================

function RWEEventHUD:update(dt)
    self.animTimer = self.animTimer + dt

    -- Tick active flash
    if self.activeFlash then
        self.activeFlash.timer = self.activeFlash.timer - dt
        if self.activeFlash.timer <= 0 then
            self.activeFlash = nil
        end
    end

    -- Promote next flash from queue
    if not self.activeFlash and #self.flashQueue > 0 then
        self.activeFlash = table.remove(self.flashQueue, 1)
    end

    -- Edit mode upkeep
    if self.editMode then
        if g_inputBinding and g_inputBinding.setShowMouseCursor then
            g_inputBinding:setShowMouseCursor(true)
        end
        if g_gui and (g_gui:getIsGuiVisible() or g_gui:getIsDialogVisible()) then
            self:exitEditMode()
        end
        if not self.dragging and not self.resizing then
            if g_inputBinding and g_inputBinding.mousePosXLast then
                self.hoverCorner = self:hitTestCorner(
                    g_inputBinding.mousePosXLast, g_inputBinding.mousePosYLast)
            end
        end
    else
        self.hoverCorner = nil
    end
end

-- =========================================================
-- Draw (called every frame from FSBaseMission.draw hook)
-- =========================================================

function RWEEventHUD:draw()
    if not g_currentMission or not g_currentMission:getIsClient() then return end

    -- Deferred layout load: savegame directory is not available during loadMission00Finished,
    -- so we wait until the first draw call when missionInfo.savegameDirectory is ready.
    if not self.layoutLoaded then
        self.layoutLoaded = true
        if self:getLayoutPath() then
            self:loadLayout()
        end
    end

    if not self.editMode then
        if g_gui and (g_gui:getIsGuiVisible() or g_gui:getIsDialogVisible()) then return end
        if g_currentMission.hud and g_currentMission.hud.ingameMap then
            if g_currentMission.hud.ingameMap.state == IngameMap.STATE_LARGE_MAP then return end
        end
    end

    local rwe = self.rwe
    if not rwe then return end

    if not self.visible then return end
    if not rwe.events.showHUD then return end
    if not self.bgOverlay then return end

    self:drawPanel()
end

-- =========================================================
-- Panel rendering
-- =========================================================

--- EC-6: split a line of text into at most maxLines lines that fit width, breaking at
--- a space where one exists; the last line is trimmed with "..." when text remains.
local function wrapText(text, size, width, maxLines)
    local lines = {}
    local rest = text or ""
    setTextBold(false)
    while rest ~= "" and #lines < maxLines do
        if #lines == maxLines - 1 or getTextWidth(size, rest) <= width then
            lines[#lines + 1] = Utils.limitTextToWidth(rest, size, width, false, "...")
            break
        end
        local n = getTextLineLength(size, rest, width)
        if n == nil or n <= 0 then
            lines[#lines + 1] = Utils.limitTextToWidth(rest, size, width, false, "...")
            break
        end
        local head = utf8Substr(rest, 0, n)
        local space = head:match("^.*() ")
        if space ~= nil and space > 1 then
            lines[#lines + 1] = head:sub(1, space - 1)
            rest = rest:sub(space + 1)
        else
            lines[#lines + 1] = head
            rest = rest:sub(#head + 1)
        end
    end
    return lines
end

function RWEEventHUD:drawPanel()
    local sc  = self.scale
    local rwe = self.rwe

    local x   = self.posX
    local w   = self.panelWidth * (self.widthMult or 1.0) * sc
    local pad = self.PAD  * sc
    local lh  = self.LINE_H * sc

    -- Determine content rows
    local state      = rwe.EVENT_STATE
    local hasEvent   = state.activeEvent ~= nil
    local hasFlash   = self.activeFlash ~= nil
    local nRows      = 5  -- title + divider-row + status + divider-row + hint
    if hasEvent then nRows = nRows + 3 end  -- category badge + name + progress bar row
    if hasFlash then nRows = nRows + 1 end

    -- EC-6: the shared event's figure-free summary beneath the title (up to two lines).
    local summaryLines = {}
    if hasEvent then
        local d = type(state.eventData) == "table" and state.eventData or nil
        if d ~= nil and type(d.summaryKey) == "string" and d.summaryKey ~= "" and type(rwe.noticeText) == "function" then
            local text = rwe:noticeText({ key = d.summaryKey, args = d.summaryArgs })
            if type(text) == "string" and text ~= "" then
                summaryLines = wrapText(text, self.TEXT_SMALL * sc, w, 2)
            end
        end
    end
    nRows = nRows + #summaryLines

    local nDividers = 2
    local bgH = pad * 2 + nRows * lh + nDividers * (0.004 * sc)
        + (hasEvent and self.BAR_H * sc or 0)
        + (hasFlash and (self.LINE_H * sc * 0.6) or 0)

    local bgX = x - pad
    local bgY = self.posY - bgH + pad
    local bgW = w + pad * 2

    self.lastBgX = bgX
    self.lastBgY = bgY
    self.lastBgW = bgW
    self.lastBgH = bgH

    local renderer = getHUDRenderer()
    local renderedNativePanel = renderer ~= nil and type(renderer.renderPanel) == "function"
        and renderer:renderPanel(bgX, bgY, bgW, bgH, self.COLORS.BG[4])

    if not renderedNativePanel then
        -- ── Drop shadow ────────────────────────────────────
        self:rect(bgX + 0.002, bgY - 0.002, bgW, bgH, self.COLORS.SHADOW)

        -- ── Background ────────────────────────────────────
        self:rect(bgX, bgY, bgW, bgH, self.COLORS.BG)

        -- ── Permanent border ──────────────────────────────
        local bw = 0.0012
        self:rect(bgX,            bgY + bgH - bw, bgW, bw, self.COLORS.BORDER)
        self:rect(bgX,            bgY,            bgW, bw, self.COLORS.BORDER)
        self:rect(bgX,            bgY,            bw, bgH, self.COLORS.BORDER)
        self:rect(bgX + bgW - bw, bgY,            bw, bgH, self.COLORS.BORDER)
    end

    -- ── Edit mode chrome ──────────────────────────────────
    if self.editMode then
        local pulse = 0.55 + 0.45 * math.sin(self.animTimer * 0.004)
        local ebw   = 0.002
        local ec    = self.COLORS.EDIT_BORDER
        self:rectA(bgX,             bgY,              bgW, ebw, ec, pulse)
        self:rectA(bgX,             bgY + bgH - ebw,  bgW, ebw, ec, pulse)
        self:rectA(bgX,             bgY,              ebw, bgH, ec, pulse)
        self:rectA(bgX + bgW - ebw, bgY,              ebw, bgH, ec, pulse)
        for key, r in pairs(self:getResizeHandleRects()) do
            local isHover = (self.hoverCorner == key)
            self:rectA(r.x, r.y, r.w, r.h, self.COLORS.EDIT_HANDLE, isHover and 1.0 or 0.65)
        end

        -- Left/right edge width handles (suite width vocabulary)
        local ehW   = 0.004
        local inset = bgH * 0.15
        self:rectA(bgX - ehW / 2,       bgY + inset, ehW, bgH - inset * 2,
            self.COLORS.EDIT_HANDLE, self.edgeDragging == "left" and 1.0 or 0.65)
        self:rectA(bgX + bgW - ehW / 2, bgY + inset, ehW, bgH - inset * 2,
            self.COLORS.EDIT_HANDLE, self.edgeDragging == "right" and 1.0 or 0.65)
    end

    -- ── Content ───────────────────────────────────────────
    local tsTitle  = self.TEXT_TITLE  * sc
    local tsNormal = self.TEXT_NORMAL * sc
    local tsSmall  = self.TEXT_SMALL  * sc

    local cy = self.posY - pad

    -- Flash notification strip (top)
    if hasFlash then
        local flash  = self.activeFlash
        local frac   = flash.timer / RWEEventHUD.FLASH_DURATION
        local alpha  = math.min(1.0, frac * 4.0)  -- fade in fast, fade out slow
        local fh     = lh * 0.75
        local cat    = RWEEventHUD.CATEGORY[flash.categoryKey] or RWEEventHUD.CATEGORY.special
        local fc     = cat.color
        -- Flash background strip
        self:rectA(bgX, cy - fh, bgW, fh, self.COLORS.FLASH_BG, alpha * 0.92)
        -- Left accent bar (category color)
        self:rectA(bgX, cy - fh, 0.003, fh, fc, alpha)
        -- Badge text
        setTextBold(true)
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextColor(fc[1], fc[2], fc[3], alpha)
        renderText(x, cy - fh + (fh - tsSmall) * 0.5, tsSmall, "[" .. cat.label .. "]")
        -- Flash text
        local signColor = flash.isPositive and self.COLORS.READY or self.COLORS.DISABLED
        setTextBold(false)
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextColor(signColor[1], signColor[2], signColor[3], alpha)
        renderText(x + 0.035 * sc, cy - fh + (fh - tsSmall) * 0.5, tsSmall, flash.text)
        setTextBold(false)
        cy = cy - fh
    end

    -- Title row: "WORLD EVENTS" + [ON/OFF]
    setTextBold(true)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextColor(self.COLORS.HEADER[1], self.COLORS.HEADER[2], self.COLORS.HEADER[3], 1)
    renderText(x, cy - tsTitle, tsTitle, g_i18n:getText("rwe_hud_title"))

    local evEnabled  = rwe.events.enabled
    local statusColor = evEnabled and self.COLORS.ENABLED or self.COLORS.DISABLED
    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextColor(statusColor[1], statusColor[2], statusColor[3], 1)
    renderText(x + w, cy - tsTitle, tsTitle, evEnabled and g_i18n:getText("rwe_hud_status_on") or g_i18n:getText("rwe_hud_status_off"))
    setTextBold(false)
    cy = cy - lh

    -- Divider
    self:divider(bgX, cy, bgW, sc)
    cy = cy - 0.004 * sc

    -- ── Active event section ──────────────────────────────
    if hasEvent then
        local eventId  = state.activeEvent
        local event    = rwe.EVENTS[eventId]
        local catKey   = event and event.category or "special"
        local cat      = RWEEventHUD.CATEGORY[catKey] or RWEEventHUD.CATEGORY.special
        local catColor = cat.color

        -- Category badge + event name row
        setTextBold(true)
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextColor(catColor[1], catColor[2], catColor[3], 1)
        renderText(x, cy - tsNormal, tsNormal, "[" .. cat.label .. "]")

        -- EC-6: the translated title key, never a name built from the raw id.
        local displayName = type(rwe.eventTitle) == "function" and rwe:eventTitle(eventId) or tostring(eventId)
        setTextBold(false)
        displayName = Utils.limitTextToWidth(displayName, tsNormal, w - 0.038 * sc, false, "...")
        setTextColor(self.COLORS.VALUE[1], self.COLORS.VALUE[2], self.COLORS.VALUE[3], 1)
        renderText(x + 0.038 * sc, cy - tsNormal, tsNormal, displayName)
        cy = cy - lh

        for _, line in ipairs(summaryLines) do
            setTextAlignment(RenderText.ALIGN_LEFT)
            setTextColor(self.COLORS.LABEL[1], self.COLORS.LABEL[2], self.COLORS.LABEL[3], 1)
            renderText(x, cy - tsSmall, tsSmall, line)
            cy = cy - lh
        end

        -- Time remaining row
        local elapsed   = RWEClock.now() - (state.eventStartTime or 0)
        local duration  = state.eventDuration or 1
        local remaining = math.max(0, duration - elapsed)
        local remMin    = math.ceil(RWEClock.toGameMs(remaining) / 3600000)  -- game hours
        local progress  = duration > 0 and math.max(0, math.min(1, elapsed / duration)) or 0

        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextColor(self.COLORS.LABEL[1], self.COLORS.LABEL[2], self.COLORS.LABEL[3], 1)
        renderText(x, cy - tsSmall, tsSmall, g_i18n:getText("rwe_hud_ends_in"))
        setTextAlignment(RenderText.ALIGN_RIGHT)
        setTextColor(self.COLORS.COOLDOWN[1], self.COLORS.COOLDOWN[2], self.COLORS.COOLDOWN[3], 1)
        renderText(x + w, cy - tsSmall, tsSmall, remMin .. "h")
        cy = cy - lh

        -- Progress bar
        local barW  = w
        local barH  = self.BAR_H * sc
        local barX  = x
        local barY  = cy - barH
        -- Fill (category color, fades as time runs out)
        local fillAlpha = 0.5 + 0.5 * (1.0 - progress)
        local fillColor = {catColor[1], catColor[2], catColor[3], fillAlpha}
        local renderedNativeBar = renderer ~= nil and type(renderer.renderProgressBar) == "function"
            and renderer:renderProgressBar(barX, barY, barW, barH, progress, fillColor)
        if not renderedNativeBar then
            -- Background track
            self:rect(barX, barY, barW, barH, self.COLORS.BAR_BG)
            self:rectA(barX, barY, barW * progress, barH, catColor, fillAlpha)
        end
        cy = cy - barH - (lh * 0.25)

    else
        -- No active event — show cooldown or ready status
        local now         = RWEClock.now()
        local coolUntil   = state.cooldownUntil or 0
        local isReady     = now >= coolUntil or coolUntil == 0

        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextColor(self.COLORS.LABEL[1], self.COLORS.LABEL[2], self.COLORS.LABEL[3], 1)
        renderText(x, cy - tsNormal, tsNormal, g_i18n:getText("rwe_hud_no_active_event"))
        cy = cy - lh

        if isReady then
            setTextAlignment(RenderText.ALIGN_LEFT)
            setTextColor(self.COLORS.READY[1], self.COLORS.READY[2], self.COLORS.READY[3], 1)
            renderText(x, cy - tsSmall, tsSmall, g_i18n:getText("rwe_hud_ready_to_trigger"))
        else
            local waitMs  = math.max(0, coolUntil - now)
            local waitMin = math.ceil(RWEClock.toGameMs(waitMs) / 3600000)  -- game hours
            setTextAlignment(RenderText.ALIGN_LEFT)
            setTextColor(self.COLORS.COOLDOWN[1], self.COLORS.COOLDOWN[2], self.COLORS.COOLDOWN[3], 1)
            renderText(x, cy - tsSmall, tsSmall, string.format(g_i18n:getText("rwe_hud_next_in"), waitMin))
        end
        cy = cy - lh
    end

    -- Stats row: frequency / intensity (effective values, spine-scaled when
    -- the Option-Scaling Spine is present so the HUD never disagrees with the
    -- actual trigger logic).
    local freq = rwe.getEffectiveFrequency ~= nil and rwe:getEffectiveFrequency() or (rwe.events.frequency or 5)
    local inten = rwe.getBaseIntensity ~= nil and rwe:getBaseIntensity() or (rwe.events.intensity or 2)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextColor(self.COLORS.DIM[1], self.COLORS.DIM[2], self.COLORS.DIM[3], 1)
    renderText(x, cy - tsSmall, tsSmall,
        string.format(g_i18n:getText("rwe_hud_freq_intensity"), freq, inten))
    cy = cy - lh

    -- Divider
    self:divider(bgX, cy, bgW, sc)
    cy = cy - 0.004 * sc

    -- Hint row
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextColor(self.COLORS.HINT[1], self.COLORS.HINT[2], self.COLORS.HINT[3], 1)
    if self.editMode then
        renderText(x + w * 0.5, cy - tsSmall, tsSmall, g_i18n:getText("rwe_hud_hint_edit"))
    else
        renderText(x + w * 0.5, cy - tsSmall, tsSmall, g_i18n:getText("rwe_hud_hint_normal"))
    end

    -- Reset text state
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(false)
    setTextColor(1, 1, 1, 1)
end

-- =========================================================
-- Rendering helpers
-- =========================================================

function RWEEventHUD:rect(rx, ry, rw, rh, color)
    setOverlayColor(self.bgOverlay, color[1], color[2], color[3], color[4])
    renderOverlay(self.bgOverlay, rx, ry, rw, rh)
end

function RWEEventHUD:rectA(rx, ry, rw, rh, color, alpha)
    setOverlayColor(self.bgOverlay, color[1], color[2], color[3], alpha)
    renderOverlay(self.bgOverlay, rx, ry, rw, rh)
end

function RWEEventHUD:divider(dx, bandTopY, dw, sc)
    local dividerH = g_pixelSizeY or (1 / 1080)
    local bandH = 0.004 * (sc or 1.0)
    self:rect(dx, bandTopY - (bandH + dividerH) * 0.5,
        dw, dividerH, self.COLORS.DIVIDER)
end

-- =========================================================

-- BUILD 17:57 (Wizard hot-reload law, FS25-HotReload-Guide.md Part 2): after a

-- Ctrl+R reload the metatable chain does not reliably deliver updated methods to

-- live instances, so copy them on directly. The manager is a file-local in

-- RandomWorldEvents.lua, so the reachable live path is the mission handle it

-- publishes (mission.randomWorldEvents), holding the HUD as .eventHUD.

-- Functions only; state fields untouched.

if g_currentMission ~= nil and g_currentMission.randomWorldEvents ~= nil

    and g_currentMission.randomWorldEvents.eventHUD ~= nil then

    local inst = g_currentMission.randomWorldEvents.eventHUD

    for k, v in pairs(RWEEventHUD) do

        if type(v) == "function" then

            inst[k] = v

        end

    end

end

-- Width-wave delivery (Wizard 2026-08-21): default the new field on a
-- pre-wave live instance, and prove delivery in log.txt.
if g_currentMission ~= nil and g_currentMission.randomWorldEvents ~= nil
    and g_currentMission.randomWorldEvents.eventHUD ~= nil then
    local inst = g_currentMission.randomWorldEvents.eventHUD
    if inst.widthMult == nil then inst.widthMult = 1.0 end
    print("[RWE] RWEEventHUD hot-patched onto live instance")
end
