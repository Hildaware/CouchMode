local addonName = ...

---@class CouchMode: AceAddon
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)

--- Shared utilities used by cast bar modules (CastRing, PlayerCastBar).
---@class CastUtil
---@field GetCastInfo      fun(isChannel: boolean): string?, integer?, integer?, integer?, string?, integer?
---@field ApplyDragToMove  fun(frame: Frame, cfgFn: fun(): table)
---@field ApplyLayoutPosition fun(frame: Frame, settings: table)
---@field RegisterCastEvents fun(module: AceModule)
---@field ResolveColor     fun(moduleCfg: table, isChannel: boolean): number, number, number, number
---@field GetLatency       fun(): number
---@field UpdateTimer      fun(fontString: FontString, endTime: number, lastText: string): string, number
addon.CastUtil = {}
local CastUtil = addon.CastUtil
local isSecret = addon.Utils.IsSecretValue

--- Returns the player's cast label, icon, timing, cast GUID, and empower stage count.
function CastUtil.GetCastInfo(isChannel)
    local name, displayName, texture, startTimeMS, endTimeMS, castGUID, numStages
    if isChannel then
        name, displayName, texture, startTimeMS, endTimeMS, _, _, _, _, numStages = UnitChannelInfo("player")
    else
        name, displayName, texture, startTimeMS, endTimeMS, _, castGUID = UnitCastingInfo("player")
    end
    if type(name) ~= "string" or type(startTimeMS) ~= "number" or type(endTimeMS) ~= "number"
        or isSecret(startTimeMS) or isSecret(endTimeMS) then return end
    if numStages and numStages > 0 then
        local holdTimeMS = GetUnitEmpowerHoldAtMaxTime("player")
        if isSecret(holdTimeMS) then return end
        endTimeMS = endTimeMS + holdTimeMS
    end
    -- Blizzard uses the display name for the cast bar. The raw name can be an internal spell label.
    if type(displayName) ~= "string" then displayName = "" end
    return displayName, texture, startTimeMS, endTimeMS, castGUID, numStages
end

--- Use the cast GUID when available, and clear stale displays when the client has no matching cast.
function CastUtil.ShouldStopCast(module, unit, castGUID, isChannel)
    if isSecret(unit) or unit ~= "player" or module.isChannel ~= isChannel then return false end
    local currentGUID = module.currentCastGUID
    if not isSecret(castGUID) and castGUID and not isSecret(currentGUID) and castGUID == currentGUID then
        return true
    end
    if isChannel then return not UnitChannelInfo("player") end
    return not UnitCastingInfo("player")
end

--- Refresh the deadline when the cast timing changes. The timer also runs when the ring is hidden.
function CastUtil.SetCastEndTime(module, endTime, stopCast)
    if module.castExpiryTimer then
        module.castExpiryTimer:Cancel()
        module.castExpiryTimer = nil
    end
    module.castEndTime = endTime
    if endTime then
        module.castExpiryTimer = C_Timer.NewTimer(math.max(endTime - GetTime(), 0), function()
            module.castExpiryTimer = nil
            stopCast(module)
        end)
    end
end

--- Sets up left-button drag on a frame with automatic position persistence.
--- cfgFn must be a function returning a table with xPos and yPos fields.
function CastUtil.ApplyDragToMove(frame, cfgFn)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(f)
        f:StopMovingOrSizing()
        local sx, sy = f:GetCenter()
        cfgFn().xPos = sx - UIParent:GetWidth() / 2
        cfgFn().yPos = sy - UIParent:GetHeight() / 2
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", cfgFn().xPos, cfgFn().yPos)
    end)
end

function CastUtil.ApplyLayoutPosition(frame, settings)
    local layoutName = addon.EditMode:GetActiveLayoutName()
    local position = layoutName and settings.positions[layoutName]

    frame:ClearAllPoints()
    if position then
        frame:SetPoint(position.point, UIParent, position.point, position.x, position.y)
    else
        frame:SetPoint('CENTER', UIParent, 'CENTER', settings.xPos, settings.yPos)
    end
end

--- Registers player spellcast and channel events on an AceEvent module.
--- The module must implement: OnCastStart, OnCastStop, OnCastDelayed,
--- OnChannelStart, OnChannelStop, OnChannelUpdate.
---@param module AceModule
function CastUtil.RegisterCastEvents(module)
    ---@cast module +AceEvent-3.0
    module:RegisterEvent("UNIT_SPELLCAST_START", "OnCastStart")
    module:RegisterEvent("UNIT_SPELLCAST_STOP", "OnCastStop")
    module:RegisterEvent("UNIT_SPELLCAST_FAILED", "OnCastStop")
    module:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED", "OnCastStop")
    module:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", "OnCastStop")
    module:RegisterEvent("UNIT_SPELLCAST_DELAYED", "OnCastDelayed")
    module:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START", "OnChannelStart")
    module:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP", "OnChannelStop")
    module:RegisterEvent("UNIT_SPELLCAST_CHANNEL_UPDATE", "OnChannelUpdate")
    addon.Utils.RegisterEventIfValid(module, "UNIT_SPELLCAST_EMPOWER_START", "OnChannelStart")
    addon.Utils.RegisterEventIfValid(module, "UNIT_SPELLCAST_EMPOWER_STOP", "OnChannelStop")
    addon.Utils.RegisterEventIfValid(module, "UNIT_SPELLCAST_EMPOWER_UPDATE", "OnChannelUpdate")
end

--- Returns r, g, b, a for the cast color from a module's config table.
--- Respects useClassColor, and distinguishes cast vs channel.
function CastUtil.ResolveColor(moduleCfg, isChannel)
    if moduleCfg.useClassColor then
        local _, classToken = UnitClass("player")
        ---@diagnostic disable-next-line: undefined-global
        local cc = RAID_CLASS_COLORS[classToken]
        return cc.r, cc.g, cc.b, 1.0
    elseif isChannel then
        local c = moduleCfg.channelColor
        return c.r, c.g, c.b, c.a
    else
        local c = moduleCfg.castColor
        return c.r, c.g, c.b, c.a
    end
end

--- Returns the current network latency in seconds.
function CastUtil.GetLatency()
    return select(4, GetNetStats()) / 1000
end

--- Updates a FontString with the remaining cast time formatted to "%.1f".
--- Only updates the text if the string has changed to save performance.
--- Returns the new lastText and the calculated remaining time.
function CastUtil.UpdateTimer(fontString, endTime, lastText)
    local remaining = endTime - GetTime()
    if remaining < 0 then remaining = 0 end

    local newText = string.format("%.1f", remaining)
    if newText ~= lastText then
        fontString:SetText(newText)
        lastText = newText
    end
    return lastText, remaining
end
