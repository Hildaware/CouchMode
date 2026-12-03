local addonName = ...
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local Bar = addon.UnitFrameBar
local Identity = addon.UnitFrameIdentity
local isSecret = addon.Utils.IsSecretValue
local registerEvent = addon.Utils.RegisterEventIfValid

local FRIENDLY_HEALTH = { 0.2, 0.8, 0.2 }
local HOSTILE_HEALTH = { 0.9, 0.23, 0.16 }
local NEUTRAL_HEALTH = { 0.95, 0.72, 0.25 }
local CAST_COLOR = { 0.95, 0.63, 0.16 }

local TargetFrameMixin = {}
local EVENTS = {
    PLAYER_ENTERING_WORLD = 'RefreshAll',
    DISPLAY_SIZE_CHANGED = 'RefreshLayout',
    UI_SCALE_CHANGED = 'RefreshLayout',
    PLAYER_TARGET_CHANGED = 'Refresh',
    PLAYER_REGEN_DISABLED = 'UpdateAnimation',
    PLAYER_REGEN_ENABLED = 'UpdateAnimation',
    UNIT_HEALTH = 'UpdateHealth',
    UNIT_MAXHEALTH = 'UpdateHealth',
    UNIT_NAME_UPDATE = 'UpdateIdentity',
    UNIT_LEVEL = 'UpdateIdentity',
    UNIT_FACTION = 'UpdateReaction',
}
local CAST_EVENTS = {
    'UNIT_SPELLCAST_START', 'UNIT_SPELLCAST_DELAYED', 'UNIT_SPELLCAST_STOP',
    'UNIT_SPELLCAST_FAILED', 'UNIT_SPELLCAST_INTERRUPTED',
    'UNIT_SPELLCAST_CHANNEL_START', 'UNIT_SPELLCAST_CHANNEL_UPDATE', 'UNIT_SPELLCAST_CHANNEL_STOP',
    'UNIT_SPELLCAST_EMPOWER_START', 'UNIT_SPELLCAST_EMPOWER_UPDATE', 'UNIT_SPELLCAST_EMPOWER_STOP',
}

for _, event in ipairs(CAST_EVENTS) do EVENTS[event] = 'UpdateCast' end

function TargetFrameMixin:UpdateHealth(_, unit)
    if isSecret(unit) or (unit and unit ~= 'target') or self.preview or not UnitExists('target') then return end
    self.health:SetBarValue(UnitHealth('target'), UnitHealthMax('target'))
end

function TargetFrameMixin:UpdateIdentity(_, unit)
    if isSecret(unit) or (unit and unit ~= 'target') or self.preview or not UnitExists('target') then return end
    local name, level = UnitName('target'), UnitLevel('target')
    if type(name) ~= 'string' then name = UNKNOWNOBJECT end
    if not isSecret(level) and level and level > 0 then
        self.name:SetFormattedText('%s  %d', name, level)
    else
        self.name:SetText(name)
    end
end

function TargetFrameMixin:UpdateReaction(_, unit)
    if self.preview then return end
    if isSecret(unit) or (unit and unit ~= 'player' and unit ~= 'target') or not UnitExists('target') then return end
    local reaction = UnitReaction('target', 'player')
    local color = HOSTILE_HEALTH
    if not isSecret(reaction) and reaction then
        if reaction > 4 then
            color = FRIENDLY_HEALTH
        elseif reaction == 4 then
            color = NEUTRAL_HEALTH
        end
    end
    self.health:SetBarColor(unpack(color))
end

-- Query the active cast after each spell event so a late event for an older
-- spell cannot clear a new cast. Retail timing can be restricted in combat.
local function readTargetCast()
    local name, _, _, startMS, endMS = UnitCastingInfo('target')
    if type(name) == 'string' then
        return name, startMS, endMS, false, UnitCastingDuration
    end
    local channelName, _, _, channelStartMS, channelEndMS, _, _, _, empowered = UnitChannelInfo('target')
    if type(channelName) ~= 'string' then return end
    if empowered == true and UnitEmpoweredChannelDuration then
        return channelName, channelStartMS, channelEndMS, false, UnitEmpoweredChannelDuration
    end
    return channelName, channelStartMS, channelEndMS, empowered ~= true, UnitChannelDuration
end

function TargetFrameMixin:HideCast()
    self.cast:Hide()
    self.cast:SetScript('OnUpdate', nil)
end

function TargetFrameMixin:UpdateCast(_, unit)
    if isSecret(unit) or (unit and unit ~= 'target') then return end
    self:HideCast()
    if self.preview or not UnitExists('target') then return end
    local ok, name, startMS, endMS, channel, durationAPI = pcall(readTargetCast)
    if not ok or type(name) ~= 'string' then return end

    local cast = self.cast.bar
    local direction = Enum and Enum.StatusBarTimerDirection
    local timed = false
    if cast.SetTimerDuration and direction and durationAPI then
        local durationOK, duration = pcall(durationAPI, 'target')
        if durationOK and not isSecret(duration) and duration then
            timed = pcall(cast.SetTimerDuration, cast, duration, nil,
                channel and direction.RemainingTime or direction.ElapsedTime)
        end
    end

    -- Older clients can supply public timestamps without a duration object.
    if not timed then
        if isSecret(startMS) or isSecret(endMS) or not startMS or not endMS then return end
        local startTime, endTime = startMS / 1000, endMS / 1000
        local duration = endTime - startTime
        local now = GetTime()
        if duration <= 0 or now >= endTime then return end
        cast:SetMinMaxValues(0, duration)
        cast:SetValue(channel and endTime - now or now - startTime)
        self.cast:SetScript('OnUpdate', function()
            local now = GetTime()
            if now >= endTime then
                self:HideCast()
            else
                cast:SetValue(channel and endTime - now or now - startTime)
            end
        end)
    end

    self.castText:SetText(name)
    self.cast:Show()
end

function TargetFrameMixin:Refresh()
    local enabled = self.enabled
    local hasTarget = enabled and not self.preview and UnitExists('target')
    self:SetShown(enabled and (hasTarget or self.editing == true or self.preview == true))
    if not enabled then
        self:HideCast()
        self:UpdateAnimation()
        return
    end
    self:UpdateCast()
    if hasTarget then
        self:UpdateIdentity()
        self:UpdateReaction()
        self:UpdateHealth()
    elseif self.editing or self.preview then
        self.name:SetText(TARGET)
        self.health:SetBarColor(unpack(HOSTILE_HEALTH))
        self.health:SetBarValue(63, 100)
    end
    self:UpdateAnimation()
end

function TargetFrameMixin:UpdateAnimation()
    self.health:SetAnimated((InCombatLockdown() or self.preview) and self:IsShown())
end

function TargetFrameMixin:RefreshLayout()
    self.health:RefreshArtwork()
    self.cast:RefreshArtwork()
end

function TargetFrameMixin:RefreshAll()
    self:RefreshLayout()
    self:Refresh()
end

function TargetFrameMixin:SetState(enabled, preview, editing)
    if self.enabled ~= enabled then
        if enabled then
            for event in pairs(EVENTS) do registerEvent(self, event) end
        else
            self:UnregisterAllEvents()
        end
    end
    self.enabled, self.preview, self.editing = enabled, preview, editing
    self:Refresh()
end

local function createTargetFrame()
    local target = CreateFrame('Frame', nil, UIParent)
    Mixin(target, TargetFrameMixin)
    target:Hide()
    target:SetSize(368, 65)
    target:SetFrameStrata('MEDIUM')
    target:SetClampedToScreen(true)
    target:EnableMouse(false)
    target:SetScript('OnEvent', function(self, event, unit)
        self[EVENTS[event]](self, event, unit)
    end)

    target.name = Identity.CreateLabel(target, 22)
    target.name:SetPoint('TOPLEFT', target, 'TOPLEFT', 4, 0)
    target.name:SetPoint('TOPRIGHT', target, 'TOPRIGHT', -4, 0)
    target.health = Bar.Create(target, 368, 13, 'health')
    target.health:SetPoint('TOP', target, 'TOP', 0, -28)
    target.health:SetBarColor(unpack(HOSTILE_HEALTH))
    target.cast = Bar.Create(target, 152, 9)
    target.cast.bar:SetStatusBarColor(unpack(CAST_COLOR))
    target.cast:SetPoint('TOPLEFT', target.health, 'BOTTOMLEFT', 58, -8)
    target.castText = Identity.CreateLabel(target.cast, 15)
    target.castText:SetPoint('LEFT', target.cast, 'RIGHT', 8, 0)
    target.castText:SetPoint('RIGHT', target, 'RIGHT', -4, 0)
    target.castText:SetJustifyH('LEFT')
    return target
end

addon.TargetUnitFrame = { Create = createTargetFrame }
