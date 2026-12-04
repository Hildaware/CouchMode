local addonName = ...
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local Bar = addon.UnitFrameBar
local Identity = addon.UnitFrameIdentity
local Auras = addon.UnitFrameAuras
local Animations = addon.Animations
local isSecret = addon.Utils.IsSecretValue
local registerEvent = addon.Utils.RegisterEventIfValid

local FRIENDLY_HEALTH = { 0.2, 0.8, 0.2 }
local HOSTILE_HEALTH = { 0.9, 0.23, 0.16 }
local NEUTRAL_HEALTH = { 0.95, 0.72, 0.25 }
local DEFAULT_LEVEL_COLOR = { r = 1, g = 0.82, b = 0 }
local TARGET_WIDTH = 368
local NAME_SIZE = 22
local NAME_GAP = 6
local HEALTH_HEIGHT = 13
local AURA_INSET = 8
local AURA_TOP_GAP = 6
local FADE_DURATION = 0.25
local TARGET_VISIBILITY = '[@target,exists] show; hide'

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
    UNIT_LEVEL = 'UpdateLevel',
    PLAYER_LEVEL_UP = 'UpdateLevel',
    UNIT_FACTION = 'UpdateReaction',
    UNIT_FLAGS = 'UpdateNameColor',
    UNIT_CLASSIFICATION_CHANGED = 'UpdateClassification',
    UNIT_AURA = 'UpdateAuras',
    RAID_TARGET_UPDATE = 'UpdateRaidMarker',
}

function TargetFrameMixin:UpdateHealth(event, unit)
    if isSecret(unit) or (unit and unit ~= 'target') or self.preview or not UnitExists('target') then return end
    self.health:SetBarValue(UnitHealth('target'), UnitHealthMax('target'), 'target', nil, event == nil)
end

function TargetFrameMixin:UpdateIdentity(_, unit)
    if isSecret(unit) or (unit and unit ~= 'target') or self.preview or not UnitExists('target') then return end
    local name = Identity.GetUnitName('target')
    if type(name) ~= 'string' then name = UNKNOWNOBJECT end
    addon.Utils.SetUnitNameText(self.name, name)
end

function TargetFrameMixin:UpdateNameColor(_, unit)
    if isSecret(unit) or (unit and unit ~= 'target') or self.preview or not UnitExists('target') then return end
    local color = addon.Utils.GetUnitNameColor('target')
    self.name:SetTextColor(color.r, color.g, color.b)
end

local function getLevelColor(level)
    if isSecret(level) or type(level) ~= 'number' or level <= 0 then return end
    local canAttack = UnitCanAttack('player', 'target')
    if isSecret(canAttack) or not canAttack then return DEFAULT_LEVEL_COLOR end

    if C_PlayerInfo and C_PlayerInfo.GetContentDifficultyCreatureForPlayer and GetDifficultyColor then
        local difficulty = C_PlayerInfo.GetContentDifficultyCreatureForPlayer('target')
        if not isSecret(difficulty) and difficulty ~= nil then
            return GetDifficultyColor(difficulty) or DEFAULT_LEVEL_COLOR
        end
    end
    return GetCreatureDifficultyColor and GetCreatureDifficultyColor(level) or DEFAULT_LEVEL_COLOR
end

function TargetFrameMixin:UpdateLevel(event, unit)
    if self.preview or not UnitExists('target') then return end
    if event == 'UNIT_LEVEL' and (isSecret(unit) or (unit ~= 'target' and unit ~= 'player')) then return end
    local level = (UnitEffectiveLevel or UnitLevel)('target')
    self.levelBadge:SetLevel(level, getLevelColor(level))
end

function TargetFrameMixin:UpdateRaidMarker()
    if self.preview or not UnitExists('target') or not GetRaidTargetIndex then return end
    self.raidMarker:SetMarker(GetRaidTargetIndex('target'))
end

function TargetFrameMixin:SetClassification(classification)
    local icon = self.classificationIcon
    local wasShown = icon:IsShown()
    Identity.SetClassificationIcon(icon, classification)
    local shown = icon:IsShown()
    if wasShown == shown then return end
    self.raidMarker:ClearAllPoints()
    if shown then
        self.raidMarker:SetPoint('RIGHT', icon, 'LEFT', -4, -3)
    else
        self.raidMarker:SetPoint('CENTER', self.health, 'TOPRIGHT', -self.badgeInset, 0)
    end
end

function TargetFrameMixin:UpdateClassification(_, unit)
    if isSecret(unit) or (unit and unit ~= 'target') or self.preview or not UnitExists('target') then return end
    self:SetClassification(UnitClassification('target'))
    self:UpdateNameColor()
end

function TargetFrameMixin:UpdateAuras(event, unit)
    if isSecret(unit) or (unit and unit ~= 'target') then return end
    if self.enabled and not self.preview and UnitExists('target') then
        Auras.Update(self.auras, event ~= 'UNIT_AURA')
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
    self:UpdateNameColor()
    self:UpdateLevel()
end

function TargetFrameMixin:SetContentShown(shown)
    if self.contentShown == shown then return end
    self.contentShown = shown
    if self.fade then self.fade:Cancel() end
    if shown then self.content:Show() end
    self.fade = Animations.FadeTo(self.content, shown and 1 or 0, FADE_DURATION, function()
        self.fade = nil
        if not shown then
            self.content:Hide()
            Auras.Clear(self.auras)
            self.levelBadge:SetLevel(nil)
            self.raidMarker:SetMarker(nil)
            self:SetClassification(nil)
        end
    end)
end

function TargetFrameMixin:Refresh()
    local hasTarget = self.enabled and not self.preview and UnitExists('target')
    local shown = self.enabled and (hasTarget or self.editing == true or self.preview == true) or false
    if hasTarget then
        self:UpdateIdentity()
        self:UpdateReaction()
        self:SetClassification(UnitClassification('target'))
        self:UpdateHealth()
        self:UpdateAuras()
        self:UpdateRaidMarker()
    elseif shown then
        Auras.Clear(self.auras)
        self.levelBadge:SetLevel(nil)
        self.raidMarker:SetMarker(nil)
        self:SetClassification(self.preview and 'elite' or nil)
        addon.Utils.SetUnitNameText(self.name, TARGET)
        self.name:SetTextColor(1, 0.93, 0.8)
        self.health:SetBarColor(unpack(HOSTILE_HEALTH))
        self.health:SetBarValue(63, 100)
    end
    self:SetContentShown(shown)
    self:UpdateAnimation()
end

function TargetFrameMixin:UpdateAnimation()
    self.health:SetAnimated(self.contentShown and (InCombatLockdown() or self.preview))
end

function TargetFrameMixin:ApplyNameFont()
    local size = Identity.ApplyNameFont(self.name, NAME_SIZE)
    local offset = size + NAME_GAP
    if self.healthTopOffset == offset then return end
    self.healthTopOffset = offset
    self.health:SetPoint('TOP', self.content, 'TOP', 0, -offset)
    self:SetHeight(offset + HEALTH_HEIGHT + self.auraHeight)
end

function TargetFrameMixin:RefreshLayout()
    self.health:RefreshArtwork()
end

function TargetFrameMixin:RefreshAll()
    self:RefreshLayout()
    self:Refresh()
end

function TargetFrameMixin:SetState(enabled, preview, editing)
    if self.enabled ~= enabled then
        if enabled then
            for event in pairs(EVENTS) do
                if event ~= 'UNIT_AURA' or not self.auras.auraRows then registerEvent(self, event) end
            end
        else
            self:UnregisterAllEvents()
        end
    end
    self.enabled, self.preview, self.editing = enabled, preview, editing
    self:Refresh()
end

function TargetFrameMixin:ApplyMenuVisibility()
    local rule
    if self.enabled then
        if self.editing then
            rule = 'show'
        elseif not self.preview then
            rule = TARGET_VISIBILITY
        end
    end
    if self.menuVisibility == rule then return end
    if self.menuVisibility then UnregisterStateDriver(self, 'visibility') end
    self:EnableMouse(rule == TARGET_VISIBILITY)
    if rule then
        RegisterStateDriver(self, 'visibility', rule)
    else
        self:Hide()
    end
    self.menuVisibility = rule
end

local function createTargetFrame()
    local target = CreateFrame('Button', nil, UIParent, 'SecureUnitButtonTemplate')
    Mixin(target, TargetFrameMixin)
    target.unit = 'target'
    target:Hide()
    target:SetWidth(TARGET_WIDTH)
    target:SetFrameStrata('MEDIUM')
    target:SetClampedToScreen(true)
    target:EnableMouse(false)
    target:RegisterForClicks('AnyUp')
    target:SetAttribute('unit', target.unit)
    target:SetAttribute('*type1', 'target')
    target:SetAttribute('*type2', 'togglemenu')
    target:SetScript('OnEvent', function(self, event, unit)
        self[EVENTS[event]](self, event, unit)
    end)

    -- Keep the artwork visible while the secure button is hidden by its state driver.
    local content = CreateFrame('Frame', nil, UIParent)
    content:SetAllPoints(target)
    content:SetFrameStrata(target:GetFrameStrata())
    content:SetFrameLevel(target:GetFrameLevel())
    content:SetAlpha(0)
    content:Hide()
    target.content = content
    target.contentShown = false

    target.name = Identity.CreateLabel(content, NAME_SIZE)
    target.name:SetPoint('TOPLEFT', content, 'TOPLEFT', 4, -6)
    target.name:SetPoint('TOPRIGHT', content, 'TOPRIGHT', -4, -6)
    target.name:SetJustifyH('CENTER')
    addon.Utils.apply_font_shadow(target.name)
    target.health = Bar.Create(content, TARGET_WIDTH, HEALTH_HEIGHT, 'health', nil, 'doublePoint')
    target.health:SetBarColor(unpack(HOSTILE_HEALTH))
    local badgeInset = target.health:GetEndDepth() + 10
    target.badgeInset = badgeInset
    local badgeLevel = target.health.bar:GetFrameLevel() + 3
    target.levelBadge = Identity.CreateLevelBadge(target.health, 'TOPLEFT')
    target.levelBadge:ClearAllPoints()
    target.levelBadge:SetPoint('CENTER', target.health, 'TOPLEFT', badgeInset, 0)
    target.levelBadge:SetFrameLevel(badgeLevel)
    target.raidMarker = Identity.CreateRaidMarkerBadge(target.health, 'TOPRIGHT')
    target.raidMarker:ClearAllPoints()
    target.raidMarker:SetPoint('CENTER', target.health, 'TOPRIGHT', -badgeInset, 0)
    target.raidMarker:SetFrameLevel(badgeLevel)
    local classificationOverlay = target.health:CreateOverlay()
    target.classificationIcon = classificationOverlay:CreateTexture(nil, 'OVERLAY')
    target.classificationIcon:SetSize(26, 26)
    target.classificationIcon:SetPoint('CENTER', target.health, 'TOPRIGHT', -badgeInset, 3)
    target.classificationIcon:Hide()

    local auras = CreateFrame('Frame', nil, content)
    auras:SetAllPoints(content)
    auras.unit = 'target'
    Auras.Create(auras, false, {
        width = target.health:GetWidth() - 2 * AURA_INSET,
        sort = true,
        buffs = { 'HELPFUL' },
        debuffs = { 'HARMFUL' },
    })
    target.auras = auras
    target.auraHeight = Auras.AnchorBelow(auras, target.health, AURA_INSET, AURA_TOP_GAP)
    target:ApplyNameFont()
    target:SetHitRectInsets(0, 0, 0, target.auraHeight)
    addon.UnitFrameMarkerMenu.Attach(target)

    return target
end

addon.TargetUnitFrame = { Create = createTargetFrame }
