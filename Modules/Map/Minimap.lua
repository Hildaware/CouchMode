local addon_name = ...

---@class CouchMode: AceAddon
local addon = LibStub('AceAddon-3.0'):GetAddon(addon_name)

---@class MapModule: AceModule
local map = addon:GetModule('Minimap')

local _G = _G
local math_min = math.min
local math_max = math.max
local math_ceil = math.ceil
local unpack = unpack
local Animations = addon.Animations

local CreateFrame = _G.CreateFrame
local Minimap = _G.Minimap
local UIParent = _G.UIParent
local InCombatLockdown = _G.InCombatLockdown
local MinimapCluster = _G.MinimapCluster ---@type Frame

local ConsolePort = _G['ConsolePort'] ---@type any

local GROW_DURATION = 0.5

local RECT_MASK = "Interface\\AddOns\\CouchMode\\Resources\\Media\\3-2.blp"

--#region ── Shape & masking ──────────────────────────────────────────────────


local function mask_for_shape(shape)
    if shape == "square" then
        return "Interface\\BUTTONS\\WHITE8X8"
    elseif shape == "rectangle" then
        return RECT_MASK
    end
    return nil -- circle: pass nil to restore Blizzard's native circular mask
end

local function apply_minimap_shape(shape, w, h)
    Minimap:SetMaskTexture(mask_for_shape(shape))

    if shape == "rectangle" then
        local half_diff = math_ceil((w - h) / 2)
        Minimap:SetHitRectInsets(0, 0, half_diff, half_diff)
    else
        Minimap:SetHitRectInsets(0, 0, 0, 0)
    end
end

--#endregion

--#region ── Border & settings ────────────────────────────────────────────────

function map.applyBorder()
    if not map.borders then return end
    local db = addon.db.profile.minimap ---@type MinimapDB
    local show = db.borderEnabled
    local r, g, b, a = db.borderR, db.borderG, db.borderB, db.borderA
    local size = addon.Components.Metal.BORDER_SIZE
    local outset = addon.Components.Metal.BORDER_OUTSET

    if map.borderFrame then
        addon.Components.Metal.PositionBorderFrame(map.borderFrame, map.container, outset)
    end
    addon.Components.Metal.ApplyBorderTextures(map.borders, show, r, g, b, a, size)
end

function map.createZoneText()
    local f = CreateFrame("Button", nil, map.container)
    f:SetSize(map.container:GetWidth(), 16)
    f:RegisterEvent("ZONE_CHANGED")
    f:RegisterEvent("ZONE_CHANGED_INDOORS")
    f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function() map.updateZoneText() end)
    map.zoneTextFrame = f

    local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetAllPoints(f)
    t:SetJustifyH("CENTER")
    t:SetJustifyV("MIDDLE")
    map.zoneText = t
end

function map.updateZoneText()
    if map.zoneText then
        map.zoneText:SetText(_G.GetMinimapZoneText()) ---@diagnostic disable-line: undefined-global
    end
end

function map.applyZoneText()
    if not map.zoneTextFrame then return end
    local db = addon.db.profile.minimap ---@type MinimapDB
    if not db.zoneTextEnabled then
        map.zoneTextFrame:Hide()
        return
    end
    map.zoneTextFrame:Show()
    map.zoneText:SetFont(map.GetZoneTextFont(db.zoneTextFont), db.zoneTextSize, "OUTLINE") ---@diagnostic disable-line: need-check-nil
    map.zoneText:SetTextColor(db.zoneTextR, db.zoneTextG, db.zoneTextB, db.zoneTextA) ---@diagnostic disable-line: need-check-nil
    map.zoneTextFrame:ClearAllPoints()
    map.zoneTextFrame:SetPoint("CENTER", map.container, "CENTER", db.zoneTextX, db.zoneTextY)
    map.updateZoneText()
end

function map.applyZoom()
    if not map.container then return end
    local db = addon.db.profile.minimap ---@type MinimapDB
    local target = map.grown and db.growZoom or db.zoom
    local max_zoom = Minimap:GetZoomLevels() - 1
    -- Minimap:SetZoom(math_min(target, max_zoom))
end

function map.applySettings()
    if not map.container then return end
    local db = addon.db.profile.minimap ---@type MinimapDB
    local size = map.grown and db.growSize or db.size
    local shape = map.grown and db.growShape or db.shape
    local w, h = map.MapUtils.size_for_shape(shape, size)

    map.container:SetSize(w, h)
    map.container:SetAlpha(db.alpha)
    local offset = math_ceil((w - h) / 2)
    map.container:SetClampedToScreen(true)
    map.container:SetClampRectInsets(0, 0, offset, offset)
    Minimap:ClearAllPoints()
    Minimap:SetPoint('TOPRIGHT', map.container, 'TOPRIGHT', 0, offset)
    Minimap:SetSize(w, w)
    apply_minimap_shape(shape, w, h)
    map.applyBorder()
    map.applyZoneText()
end

function map.startGrowTransition()
    local gt = map.growTransition
    Animations.Progress(map.container, GROW_DURATION, Animations.Smoothstep,
        function(ts, _, elapsed)
            gt.elapsed = elapsed
            local cw = gt.fromW + (gt.toW - gt.fromW) * ts
            local ch = gt.fromH + (gt.toH - gt.fromH) * ts
            local off = math_ceil((cw - ch) / 2)
            map.container:SetSize(cw, ch)
            map.container:SetClampRectInsets(0, 0, off, off)
            Minimap:ClearAllPoints()
            Minimap:SetPoint('TOPRIGHT', map.container, 'TOPRIGHT', 0, off)
            Minimap:SetSize(cw, cw)
            apply_minimap_shape(gt.animShape, cw, ch)
            if (elapsed - gt.lastZoomAt) >= 0.005 then
                gt.lastZoomAt = elapsed
                local cz = Minimap:GetZoom()
                local mz = Minimap:GetZoomLevels() - 1
                if cz < mz then
                    Minimap:SetZoom(cz + 1); Minimap:SetZoom(cz)
                else
                    Minimap:SetZoom(cz - 1); Minimap:SetZoom(cz)
                end
            end
        end,
        function()
            gt.active = false
            local cur_zoom = Minimap:GetZoom()
            local max_zoom = Minimap:GetZoomLevels() - 1
            if cur_zoom < max_zoom then
                Minimap:SetZoom(cur_zoom + 1); Minimap:SetZoom(cur_zoom)
            else
                Minimap:SetZoom(cur_zoom - 1); Minimap:SetZoom(cur_zoom)
            end
            map.applySettings()
            map.applyZoom()
            if map.pendingWorldMapOpen then
                map.pendingWorldMapOpen = false
                map.openWorldMapFresh()
            end
        end)
end

function map.zoomMinimap(delta)
    local zoom = Minimap:GetZoom()
    local max_zoom = Minimap:GetZoomLevels() - 1
    if delta > 0 then
        Minimap:SetZoom(math_min(zoom + 1, max_zoom))
    else
        if zoom == 0 and map.grown then
            map.openWorldMap()
        else
            Minimap:SetZoom(math_max(zoom - 1, 0))
        end
    end
end

function map.onShowMinimap()
    map.setToolbarType(TOOLBAR_BUTTON_TYPE.MINIMAP)

    Minimap:SetAlpha(0)
    Minimap:Show()
    Minimap:SetZoom(0)
    if Minimap.ZoomIn and Minimap.ZoomOut then
        Minimap.ZoomIn:Click()
        Minimap.ZoomOut:Click()
    end

    map.startFrameFade(Minimap, map.minimapFade, 1)
end

function map.onHideMinimap()
    map.startFrameFade(Minimap, map.minimapFade, 0)
end

--#endregion

--#region ── Frame setup ──────────────────────────────────────────────────────

local queueStatus
local hookedQueueButton

local function anchorQueueButton()
    if not queueStatus then return end
    local button = queueStatus.button
    -- Keep the eye beside the drag handle, including when the handle is hidden.
    button:ClearAllPoints()
    button:SetPoint("TOPRIGHT", map.dragHandle, "TOPLEFT", -2, -2)
end

function map.attachQueueButton()
    local button = _G.QueueStatusButton ---@diagnostic disable-line: undefined-global
    if not button or queueStatus or Minimap:GetParent() ~= map.container then return end

    local points = {}
    for i = 1, button:GetNumPoints() do
        points[i] = { button:GetPoint(i) }
    end
    queueStatus = {
        button = button,
        parent = button:GetParent(),
        strata = button:GetFrameStrata(),
        level = button:GetFrameLevel(),
        points = points,
    }

    -- The native button owns the clicks and menu. Put its hit area above
    -- the map canvas and its artwork above the minimap border.
    button:SetParent(map.container)
    button:SetFrameStrata("HIGH")
    button:SetFrameLevel(map.borderFrame:GetFrameLevel() + 2)
    anchorQueueButton()

    if hookedQueueButton ~= button then
        hookedQueueButton = button
        button:HookScript("OnShow", anchorQueueButton)
        if type(button.UpdateDefaultAnchor) == "function" then
            hooksecurefunc(button, "UpdateDefaultAnchor", anchorQueueButton)
        elseif type(button.UpdatePosition) == "function" then
            hooksecurefunc(button, "UpdatePosition", anchorQueueButton)
        end
    end

    -- Blizzard registers the original method by reference for scale updates.
    -- Reapply our anchor after all callbacks for the event have run.
    EventRegistry:RegisterCallback("Minimap.OnScaleUpdated", function()
        C_Timer.After(0, anchorQueueButton)
    end, map)
end

function map.restoreQueueButton()
    if not queueStatus then return end
    local state = queueStatus
    queueStatus = nil
    EventRegistry:UnregisterCallback("Minimap.OnScaleUpdated", map)

    local button = state.button
    button:SetParent(state.parent)
    button:SetFrameStrata(state.strata)
    button:SetFrameLevel(state.level)
    button:ClearAllPoints()
    for _, point in ipairs(state.points) do button:SetPoint(unpack(point)) end
end

function map.createFrame()
    local db = addon.db.profile.minimap ---@type MinimapDB

    -- Save Blizzard state so we can restore on disable
    map.origParent = Minimap:GetParent()
    map.origW, map.origH = Minimap:GetSize()
    map.origPoints = { Minimap:GetPoint(1) }

    Minimap:SetArchBlobRingScalar(0)
    Minimap:SetArchBlobRingAlpha(0)
    Minimap:SetQuestBlobRingScalar(0)
    Minimap:SetQuestBlobRingAlpha(0)

    local w, h = map.MapUtils.size_for_shape(db.shape, db.size)
    map.createContainer(w, h)

    -- Reparent the Blizzard Minimap widget into our container
    Minimap:SetParent(map.container)
    Minimap:ClearAllPoints()
    Minimap:SetPoint("CENTER", map.container, "CENTER")
    Minimap:SetFrameLevel(map.container:GetFrameLevel() + 1)
    Minimap:SetSize(w, w)
    apply_minimap_shape(db.shape, w, h)
    Minimap:Show()

    -- Rescue tracking button before hiding MinimapCluster so its menu stays functional
    map.blizzTracking = MinimapCluster.Tracking ---@diagnostic disable-line: undefined-field
    map.blizzTracking:SetParent(UIParent)

    -- Rescue addon compartment button before hiding MinimapCluster
    map.blizzCompartment = _G.AddonCompartmentFrame ---@diagnostic disable-line: undefined-global
    map.blizzCompartment:SetParent(UIParent)

    -- Rescue calendar button before hiding MinimapCluster
    map.blizzCalendar = _G.GameTimeFrame ---@diagnostic disable-line: undefined-global
    map.blizzCalendar:SetParent(UIParent)

    -- Rescue instance difficulty badge before hiding MinimapCluster.
    -- Blizzard now creates this frame lazily (MinimapClusterMixin:CreateInstanceDifficultyFrame)
    -- and omits it entirely on WoW: Forever, so it can legitimately be missing.
    map.blizzInstanceDifficulty = MinimapCluster.InstanceDifficulty ---@diagnostic disable-line: undefined-field
    if map.blizzInstanceDifficulty then
        map.blizzInstanceDifficulty:SetParent(map.container)
        map.blizzInstanceDifficulty:ClearAllPoints()
        map.blizzInstanceDifficulty:SetPoint("TOPLEFT", map.container, "TOPLEFT", 4, -4)
    end

    -- Rescue zone text button before hiding MinimapCluster
    map.blizzZoneText = MinimapCluster.ZoneTextButton ---@diagnostic disable-line: undefined-field
    map.blizzZoneText:SetParent(UIParent)
    map.blizzZoneText:Hide()

    -- Hide all Blizzard chrome
    MinimapCluster:Hide()
    -- Explicitly hide sub-frames that respond to events and can resurface independently
    -- (BorderTop is the NineSlice header; IndicatorFrame hosts mail + crafting-order icons)
    if MinimapCluster.BorderTop then MinimapCluster.BorderTop:Hide() end ---@diagnostic disable-line: undefined-field
    if MinimapCluster.IndicatorFrame then MinimapCluster.IndicatorFrame:Hide() end ---@diagnostic disable-line: undefined-field

    if _G.MinimapBackdrop then _G.MinimapBackdrop:Hide() end ---@diagnostic disable-line: undefined-global
    if Minimap.ZoomHitArea then Minimap.ZoomHitArea:Hide() end ---@diagnostic disable-line: undefined-field

    if Minimap.ZoomIn then ---@diagnostic disable-line: undefined-field
        Minimap.ZoomIn:SetAlpha(0)
        Minimap.ZoomIn:Hide()
        Minimap.ZoomIn.IsMouseOver = function() return true end
    end
    if Minimap.ZoomOut then ---@diagnostic disable-line: undefined-field
        Minimap.ZoomOut:SetAlpha(0)
        Minimap.ZoomOut:Hide()
        Minimap.ZoomOut.IsMouseOver = function() return true end
    end

    -- Suppress HybridMinimap: MinimapMixin:OnEvent(PLAYER_ENTERING_WORLD) calls
    -- HybridMinimap:Enable() on every zone transition for supported maps. Wrap the
    -- Minimap's OnEvent so we can immediately disable it again after.
    map.hybridMinimap = _G['HybridMinimap'] ---@diagnostic disable-line: undefined-global
    if map.hybridMinimap then map.hybridMinimap:Disable() end ---@diagnostic disable-line: undefined-field
    local orig_minimap_on_event = Minimap:GetScript("OnEvent")
    if orig_minimap_on_event then
        Minimap:SetScript("OnEvent", function(self, event, ...)
            orig_minimap_on_event(self, event, ...)
            if event == "PLAYER_ENTERING_WORLD" then
                -- HybridMinimap may have been loaded and enabled by the original handler
                local hmm = map.hybridMinimap or _G['HybridMinimap'] ---@diagnostic disable-line: undefined-global
                if hmm then
                    map.hybridMinimap = hmm; hmm:Disable()
                end
            end
        end)
    end

    map.setupContainerScripts()
    map.createZoneText()

    Minimap:EnableMouseWheel(true)
    Minimap:SetScript("OnMouseWheel", function(_, delta)
        if map.worldMapOpen then return end
        map.zoomMinimap(delta)
    end)

    -- Suppress Blizzard's built-in Minimap behaviours entirely:
    -- OnEnter shows ZoomIn/ZoomOut and installs a GameTooltip OnUpdate (coordinates tooltip)
    -- OnLeave hides those buttons (ZoomIn.IsMouseOver override above prevents that, but
    --   clearing it is cleaner)
    -- OnClick pings the map — not wanted
    Minimap:SetScript("OnEnter", nil)
    Minimap:SetScript("OnLeave", nil)

    if ConsolePort then
        map.container:EnableGamePadButton(true)

        local zoom_repeater = CreateFrame("Frame")
        zoom_repeater:Hide()
        local zoom_delta = 0
        local zoom_timer = 0

        zoom_repeater:SetScript("OnUpdate", function(_, elapsed)
            if not map.grown or InCombatLockdown() then
                zoom_repeater:Hide()
                return
            end
            zoom_timer = zoom_timer - elapsed
            if zoom_timer <= 0 then
                zoom_timer = 0.1 -- repeat delay
                if map.worldMapOpen then map.zoomWorldMap(zoom_delta) else map.zoomMinimap(zoom_delta) end
            end
        end)

        map.container:SetScript('OnGamePadButtonDown', function(self, key)
            if InCombatLockdown() then return end
            if not map.grown then
                self:SetPropagateKeyboardInput(true)
                return
            end

            local zoom_in = key == 'PADRSHOULDER'
            local zoom_out = key == 'PADLSHOULDER'

            if not zoom_in and not zoom_out then
                self:SetPropagateKeyboardInput(true)
                return
            end

            -- Block input from reaching the game client so we get the Up event
            self:SetPropagateKeyboardInput(false)

            local delta = zoom_in and 1 or -1
            if zoom_repeater:IsShown() and zoom_delta == delta then return end

            zoom_delta = delta
            if map.worldMapOpen then map.zoomWorldMap(zoom_delta) else map.zoomMinimap(zoom_delta) end
            zoom_timer = 0.4 -- initial delay
            zoom_repeater:Show()
        end)

        map.container:SetScript('OnGamePadButtonUp', function(self, key)
            if key == 'PADRSHOULDER' or key == 'PADLSHOULDER' then
                zoom_repeater:Hide()
                -- Re-enable propagation since we are done intercepting
                self:SetPropagateKeyboardInput(true)
            end
        end)
    end

    map.applyZoom()
    map.applyZoneText()
    if map.createPOILabelPool then map.createPOILabelPool() end
end

--#endregion
