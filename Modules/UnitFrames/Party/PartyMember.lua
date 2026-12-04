local addonName = ...

local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local isSecret = addon.Utils.IsSecretValue
local Bar = addon.UnitFrameBar
local Identity = addon.UnitFrameIdentity
local Auras = addon.UnitFrameAuras
local PartyMember = {}

local BAR_LEFT = Identity.PortraitSize - Identity.BarOverlap
local BAR_RIGHT_GAP = 9
local AURA_INSET = 5
local PORTRAIT_OFFSET_PIXELS = 4
local PERCENT_TEXT_MAX_SIZE = 11
local DEFAULT_HEALTH = { 0, 1, 0 }
local DEFAULT_POWER = { r = 0, g = 0, b = 1 }

local percentCurve
if C_CurveUtil and C_CurveUtil.CreateCurve then
    percentCurve = C_CurveUtil.CreateCurve()
    percentCurve:AddPoint(0, 0)
    percentCurve:AddPoint(1, 100)
end

local healthColorCurve
if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
    healthColorCurve = C_CurveUtil.CreateColorCurve()
    healthColorCurve:AddPoint(0, CreateColor(1, 0, 0))
    healthColorCurve:AddPoint(0.5, CreateColor(1, 1, 0))
    healthColorCurve:AddPoint(1, CreateColor(0, 1, 0))
end

local function setHealthColor(bar, unit, current, maximum)
    if unit and healthColorCurve and UnitHealthPercent then
        local color = UnitHealthPercent(unit, true, healthColorCurve)
        bar:SetBarColor(color:GetRGB())
    elseif not isSecret(current) and not isSecret(maximum) and maximum > 0 then
        local percent = math.max(0, math.min(1, current / maximum))
        bar:SetBarColor(math.min(1, 2 * (1 - percent)), math.min(1, 2 * percent), 0)
    else
        bar:SetBarColor(unpack(DEFAULT_HEALTH))
    end
end

local function setPowerStyle(bar, powerType, token, altR, altG, altB)
    local knownToken = not isSecret(token) and token
    local knownType = not isSecret(powerType) and powerType
    local manaType = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
    if knownToken == 'MANA' or (not knownToken and knownType == manaType) then
        bar:SetFillStyle('mana')
        bar:SetManaColor()
        return
    end

    bar:SetFillStyle('power')
    local color = PowerBarColor and (PowerBarColor[knownToken] or PowerBarColor[knownType])
    local r, g, b
    if color then
        r, g, b = color.r, color.g, color.b
    elseif not isSecret(altR) and not isSecret(altG) and not isSecret(altB) and altR and altG and altB then
        r, g, b = altR, altG, altB
    else
        color = PowerBarColor and PowerBarColor.MANA or DEFAULT_POWER
        r, g, b = color.r, color.g, color.b
    end
    bar:SetPowerColor(r, g, b)
end

local function smoothBarsEnabled()
    local profile = addon.db and addon.db.profile
    return profile and profile.party and profile.party.smoothBars == true
end

local function percentText(label, unit, current, maximum, kind, powerType)
    if percentCurve then
        if kind == 'health' and UnitHealthPercent then
            label:SetFormattedText('%d%%', UnitHealthPercent(unit, true, percentCurve))
            return
        elseif kind == 'power' and UnitPowerPercent then
            label:SetFormattedText('%d%%', UnitPowerPercent(unit, powerType, false, percentCurve))
            return
        end
    end

    if not isSecret(current) and not isSecret(maximum) and maximum > 0 then
        label:SetFormattedText('%d%%', math.floor(current / maximum * 100 + 0.5))
        return
    end

    label:SetText('')
end

function PartyMember:ApplyLayout(width, height)
    self:SetSize(width, height)
    local pixel = Bar.ScreenPixel(self)
    local portraitOffset = PORTRAIT_OFFSET_PIXELS * pixel
    local portrait = self.identity.texture
    portrait:ClearAllPoints()
    portrait:SetPoint('LEFT', self, 'LEFT', -portraitOffset, 0)
    self.identity:RefreshArtwork(self, portraitOffset)

    local barWidth = width - BAR_LEFT - BAR_RIGHT_GAP - AURA_INSET - Auras.Width
    local healthHeight = Bar.GetHealthHeight(self.health)
    local gap = Bar.GetResourceGap(self)
    self.health:SetSize(barWidth, healthHeight)
    local powerHeight = Bar.GetResourceHeight(self.health)
    self.power:SetSize(Bar.GetResourceWidth(self.health, gap), powerHeight)
    Identity.FitBarLabel(self.healthText, self.health, PERCENT_TEXT_MAX_SIZE)
    Identity.FitBarLabel(self.powerText, self.power, PERCENT_TEXT_MAX_SIZE)
    self.health:ClearAllPoints()
    self.health:SetPoint('BOTTOMLEFT', self, 'LEFT', BAR_LEFT, (powerHeight + gap - healthHeight) / 2)
    self.power:ClearAllPoints()
    self.power:SetPoint('TOPLEFT', self.health, 'BOTTOMLEFT', 0, -gap)
    self.health:RefreshArtwork()
    self.power:RefreshArtwork()
    self.prediction:ApplyLayout()

    Auras.Anchor(self, self.health, self.health, 2)
end

function PartyMember:UpdateCombat()
    local active = self.preview
    if not active and UnitExists(self.unit) and UnitAffectingCombat then
        local inCombat = UnitAffectingCombat(self.unit)
        active = not isSecret(inCombat) and inCombat == true
    end
    local animate = self:IsVisible() and active == true
    self.health:SetAnimated(animate)
    self.power:SetAnimated(animate)
end

function PartyMember:UpdatePercentVisibility()
    local visible = self.preview or self:IsMouseOver()
    if not visible and UnitExists('target') and UnitIsUnit then
        local isTarget = UnitIsUnit(self.unit, 'target')
        visible = not isSecret(isTarget) and isTarget
    end
    local alpha = visible and 1 or 0
    self.healthText:SetAlpha(alpha)
    self.powerText:SetAlpha(alpha)
end

function PartyMember:UpdateLeader()
    if self.preview then return end
    local leader = UnitExists(self.unit) and UnitIsGroupLeader and UnitIsGroupLeader(self.unit)
    self.identity:SetLeader(leader)
end

function PartyMember:UpdateIdentity()
    if self.preview or not UnitExists(self.unit) then return end
    local unit = self.unit
    local _, class = UnitClass(unit)
    Identity.SetName(self.name, Identity.GetUnitName(unit), class)
    SetPortraitTexture(self.identity.texture, unit)
    self.identity:SetLevel(UnitLevel(unit))
    self.identity:SetRole(UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit))
    self:UpdateLeader()
    local guid = UnitGUID(unit)
    local spec = not isSecret(guid) and addon.TipsUtils and addon.TipsUtils.getSpecData(unit)
    self.identity:SetSpec(spec and spec.specIcon, class)
end

function PartyMember:SetHealthStatus(status)
    self.healthStatus = status
    self.statusText:SetText(status or '')
    self.identity.texture:SetDesaturated(status ~= nil)
    if status then
        self.healthText:SetText('')
        self.prediction:Clear()
    end
end

function PartyMember:UpdateHealth()
    if self.preview or not UnitExists(self.unit) then return end
    local unit = self.unit
    local current, maximum = UnitHealth(unit), UnitHealthMax(unit)
    self.health:SetBarValue(current, maximum, smoothBarsEnabled(), unit)
    setHealthColor(self.health, unit, current, maximum)

    local status = addon.UnitFrameStatus.GetHealthStatus(unit)
    self:SetHealthStatus(status)
    if status then return end
    self.prediction:Refresh()
    percentText(self.healthText, unit, current, maximum, 'health')
end

function PartyMember:UpdateLifeState()
    self:UpdateHealth()
    self:UpdateCombat()
    self.status:Refresh()
end

function PartyMember:UpdatePrediction()
    if not self.preview and not self.healthStatus then self.prediction:Refresh() end
end

function PartyMember:UpdatePresence()
    self.status:UpdatePresence()
    self.status:UpdateRange()
end

function PartyMember:UpdatePower()
    if self.preview or not UnitExists(self.unit) then return end
    local unit = self.unit
    local powerType, token, altR, altG, altB = UnitPowerType(unit)
    local current, maximum = UnitPower(unit, powerType), UnitPowerMax(unit, powerType)
    self.power:SetBarValue(current, maximum, smoothBarsEnabled(), unit, powerType)
    setPowerStyle(self.power, powerType, token, altR, altG, altB)
    if not isSecret(maximum) and maximum == 0 then
        self.powerText:SetText('')
    else
        percentText(self.powerText, unit, current, maximum, 'power', powerType)
    end
end

function PartyMember:UpdateAuras()
    if not self.preview and self:IsVisible() then Auras.Update(self) end
end

function PartyMember:UpdatePreviewCooldowns(now)
    Auras.UpdatePreviewCooldowns(self, now)
end

function PartyMember:ResetMember()
    Auras.Clear(self)
    self:SetHealthStatus(nil)
    self.prediction:Clear()
    self.status.readyExpires = nil
    self.status:SetReadyCheck(nil)
    self.name:SetText('')
    self.healthText:SetText('')
    self.powerText:SetText('')
    self.health:SetBarValue(0, 1)
    self.power:SetBarValue(0, 1)
    self.identity:SetSpec()
    self.identity:SetRole()
    self.identity:SetLevel()
    self.identity:SetLeader(false)
    self.identity.texture:SetTexture(nil)
end

function PartyMember:Refresh()
    if self.preview then return end
    local guid = UnitGUID(self.unit)
    if not isSecret(guid) and self.unitGUID ~= guid then
        self.unitGUID = guid
        self:ResetMember()
    end
    self:UpdateIdentity()
    self:UpdateHealth()
    self:UpdatePower()
    self:UpdateAuras()
    self:UpdateCombat()
    self:UpdatePercentVisibility()
    self.status:Refresh()
end

function PartyMember:SetPreview(enabled, data)
    if self.preview == enabled then return end
    self.preview = enabled
    self.previewData = enabled and data or nil
    self:SetAttribute('unit', not enabled and self.unit or nil)
    self:EnableMouse(not enabled)
    self:ResetMember()
    if not enabled then
        self:Refresh()
        return
    end

    Identity.SetName(self.name, data.name, data.class)
    self.identity:SetLevel(80)
    self.identity:SetSpec(nil, data.class)
    self.identity:SetRole(data.role)
    self.identity:SetLeader(data.leader)
    SetPortraitTexture(self.identity.texture, UnitExists(self.unit) and self.unit or 'player')
    local health, power = data.health or 92, data.power or 100
    self.health:SetBarValue(health, 100)
    setHealthColor(self.health, nil, health, 100)
    self.healthText:SetFormattedText('%d%%', health)
    self.power:SetBarValue(power, 100)
    setPowerStyle(self.power, nil, data.powerToken or 'MANA')
    self.powerText:SetFormattedText('%d%%', power)
    local state = data.state
    self:SetHealthStatus(state == 'offline' and (PLAYER_OFFLINE or 'Offline')
        or state == 'ghost' and (GHOST or 'Ghost') or state == 'dead' and (DEAD or 'Dead') or nil)
    if not self.healthStatus then self.prediction:Refresh() end
    Auras.ShowPreview(self, data.buffs, data.debuffs)
    self:UpdateCombat()
    self:UpdatePercentVisibility()
    self.status:Refresh()
end

local legacyMenu
local function openContextMenu(frame, unit)
    if UnitPopup_OpenMenu then
        UnitPopup_OpenMenu('PARTY', { ownerFrame = frame, unit = unit })
    elseif UnitPopup_ShowMenu and legacyMenu then
        UnitPopup_ShowMenu(legacyMenu, 'PARTY', unit, UnitName(unit))
    end
end

local function createPercentLabel(overlay)
    local label = Identity.CreateLabel(overlay, PERCENT_TEXT_MAX_SIZE)
    label:SetJustifyH('RIGHT')
    return label
end

local function createPartyMember(parent, unit, name)
    if not UnitPopup_OpenMenu and UnitPopup_ShowMenu and not legacyMenu then
        legacyMenu = CreateFrame('Frame', 'CouchModeUnitPopup', UIParent, 'UIDropDownMenuTemplate')
    end
    local frame = CreateFrame('Button', name, parent, 'SecureUnitButtonTemplate')
    Mixin(frame, PartyMember)
    frame.unit = unit
    frame:Hide()
    frame:SetFrameStrata('MEDIUM')
    SecureUnitButton_OnLoad(frame, unit, openContextMenu)

    frame.identity = Identity.CreatePortrait(frame, Identity.PortraitSize)
    local cutout = frame.identity.cutout
    frame.health = Bar.Create(frame, 1, 14, 'health', cutout, 'point')
    frame.power = Bar.Create(frame, 1, 10, 'mana', cutout, 'belowHealth')
    frame.power:PrepareFillStyle('power')
    frame.healthOverlay = frame.health:CreateOverlay()
    local powerOverlay = frame.power:CreateOverlay()
    frame.identity.badges:SetFrameLevel(frame.healthOverlay:GetFrameLevel())
    frame.healthText = createPercentLabel(frame.healthOverlay)
    frame.powerText = createPercentLabel(powerOverlay)
    frame.name = Identity.CreateName(frame, frame.health)
    frame.statusText = Identity.CreateLabel(powerOverlay, 11)
    frame.statusText:SetPoint('TOPLEFT', frame.power, 'BOTTOMLEFT', Identity.BarOverlap + 4, -3)
    frame.statusText:SetTextColor(0.85, 0.85, 0.85)

    frame.prediction = addon.UnitFramePrediction.Create(frame)
    frame.status = addon.UnitFrameStatus.Create(frame)
    Auras.Create(frame, true, { sort = true, sortPartyDebuffs = true })

    frame:HookScript('OnShow', function(self)
        if self.preview then
            Auras.ShowPreview(self, self.previewData.buffs, self.previewData.debuffs)
            self:UpdateCombat()
        else
            self:Refresh()
        end
    end)
    frame:HookScript('OnHide', function(self)
        Auras.Clear(self)
        self.health:SetAnimated(false)
        self.power:SetAnimated(false)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    frame:SetScript('OnEnter', function(self)
        self:UpdatePercentVisibility()
        if not self.preview and UnitExists(self.unit) then
            GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
            GameTooltip:SetUnit(self.unit)
        end
    end)
    frame:SetScript('OnLeave', function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        self:UpdatePercentVisibility()
    end)
    return frame
end

addon.PartyMember = { Create = createPartyMember }
