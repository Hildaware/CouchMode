local addonName = ...
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local Bar = addon.UnitFrameBar
local Identity = addon.UnitFrameIdentity
local Auras = addon.UnitFrameAuras
local Status = addon.UnitFrameStatus
local Prediction = addon.UnitFramePrediction
local Animations = addon.Animations
local isSecret = addon.Utils.IsSecretValue
local registerEvent = addon.Utils.RegisterEventIfValid

local PORTRAIT_OFFSET_PIXELS = 4
local BAR_LEFT = Identity.PortraitSize - Identity.BarOverlap
local HEALTH_WIDTH = 226
local HEALTH_TEXT_MAX_SIZE = 11
local STATUS_TEXT_WIDTH = 76
local FRIENDLY_HEALTH = { 0.2, 0.8, 0.2 }
local DEFAULT_POWER_COLOR = { r = 0, g = 0.4, b = 1 }
local FADE_DURATION = 0.25

local PlayerFrameMixin = {}
local PLAYER_EVENTS = {
    PLAYER_ENTERING_WORLD = 'OnEnteringWorld',
    LOADING_SCREEN_DISABLED = 'QueueFadeRefresh',
    ADDON_RESTRICTION_STATE_CHANGED = 'QueueFadeRefresh',
    ZONE_CHANGED_NEW_AREA = 'UpdateFade',
    DISPLAY_SIZE_CHANGED = 'RefreshLayout',
    UI_SCALE_CHANGED = 'RefreshLayout',
    PLAYER_REGEN_DISABLED = 'OnCombatChanged',
    PLAYER_REGEN_ENABLED = 'OnCombatChanged',
    PLAYER_LEVEL_UP = 'UpdateIdentity',
    PLAYER_TARGET_CHANGED = 'UpdateSelection',
    PLAYER_DEAD = 'OnLifeChanged',
    PLAYER_ALIVE = 'OnLifeChanged',
    PLAYER_UNGHOST = 'OnLifeChanged',
    GROUP_ROSTER_UPDATE = 'OnRosterChanged',
    PARTY_LEADER_CHANGED = 'UpdateGroup',
    PLAYER_ROLES_ASSIGNED = 'UpdateGroup',
    ROLE_CHANGED_INFORM = 'UpdateGroup',
}
local PLAYER_UNIT_EVENTS = {
    UNIT_PORTRAIT_UPDATE = 'UpdatePortrait',
    UNIT_MODEL_CHANGED = 'UpdatePortrait',
    UNIT_HEALTH = 'UpdateHealth',
    UNIT_MAXHEALTH = 'UpdateHealth',
    UNIT_CONNECTION = 'OnLifeChanged',
    UNIT_FLAGS = 'OnFlagsChanged',
    PLAYER_FLAGS_CHANGED = 'OnFlagsChanged',
    UNIT_POWER_FREQUENT = 'UpdatePower',
    UNIT_MAXPOWER = 'UpdatePower',
    UNIT_DISPLAYPOWER = 'UpdatePower',
    UNIT_NAME_UPDATE = 'UpdateIdentity',
    UNIT_LEVEL = 'UpdateIdentity',
    UNIT_AURA = 'UpdateAuras',
    UNIT_HEAL_PREDICTION = 'UpdatePrediction',
    UNIT_ABSORB_AMOUNT_CHANGED = 'UpdatePrediction',
    UNIT_HEAL_ABSORB_AMOUNT_CHANGED = 'UpdatePrediction',
    PLAYER_SPECIALIZATION_CHANGED = 'UpdateIdentity',
}
local STATUS_EVENTS = {
    RAID_TARGET_UPDATE = 'UpdateRaidMarker',
    READY_CHECK = 'BeginReadyCheck',
    READY_CHECK_CONFIRM = 'UpdateReadyCheck',
    READY_CHECK_FINISHED = 'FinishReadyCheck',
    PVP_TIMER_UPDATE = 'UpdatePvP',
    RESURRECT_REQUEST = 'UpdatePresence',
    CONFIRM_SUMMON = 'UpdatePresence',
    CANCEL_SUMMON = 'UpdatePresence',
    INCOMING_RESURRECT_CHANGED = 'UpdatePresence',
    INCOMING_SUMMON_CHANGED = 'UpdatePresence',
}
local STATUS_UNIT_EVENTS = {
    UNIT_FACTION = 'UpdatePvP',
    UNIT_THREAT_SITUATION_UPDATE = 'UpdateThreat',
}
if addon.Utils.IsFlavor('forever') then
    PLAYER_EVENTS.ACTIVE_TALENT_GROUP_CHANGED = 'UpdateIdentity'
    PLAYER_EVENTS.PLAYER_TALENT_UPDATE = 'UpdateIdentity'
    PLAYER_EVENTS.TRAIT_CONFIG_UPDATED = 'UpdateIdentity'
end

local function openPlayerMenu(frame)
    if UnitPopup_OpenMenu then
        UnitPopup_OpenMenu('SELF', { ownerFrame = frame, unit = 'player', fromPlayerFrame = true })
    end
end

function PlayerFrameMixin:PositionResources()
    local pixel = Bar.ScreenPixel(self)
    local gap = Bar.GetResourceGap(self)
    local mana, power, health = self.mana, self.power, self.health
    local healthHeight = health:GetHeight()
    local resourceHeight = Bar.GetResourceHeight(health)
    local resourceStep = resourceHeight + gap
    local showMana, showPower = mana:IsShown(), power:IsShown()
    local endShape = self.barsFlipped and 'aboveHealth' or 'belowHealth'
    mana:SetEndShape(endShape)
    power:SetEndShape(endShape)
    mana:SetSize(Bar.GetResourceWidth(health, gap), resourceHeight)
    power:SetSize(Bar.GetResourceWidth(health, gap + (showMana and resourceStep or 0)), resourceHeight)
    Identity.FitBarLabel(self.healthText, health, HEALTH_TEXT_MAX_SIZE)

    local stackHeight = healthHeight
    if showMana then stackHeight = stackHeight + resourceStep end
    if showPower then stackHeight = stackHeight + resourceStep end

    -- Reserve room for both resources so visibility changes keep the button in place.
    if not InCombatLockdown() then
        local maxHalfHeight = healthHeight / 2 + resourceStep
        local radius = Identity.PortraitSize / 2
        self.centerY = math.max(Bar.GetGlowPadding(self) + maxHalfHeight, radius)
        self.portraitOffset = PORTRAIT_OFFSET_PIXELS * pixel
        self.identity.texture:ClearAllPoints()
        self.identity.texture:SetPoint('LEFT', self, 'BOTTOMLEFT', -self.portraitOffset, self.centerY)
        local labelHeight = Identity.NameGap + Identity.NameSize
        self:SetHeight(self.centerY + math.max(maxHalfHeight + labelHeight, radius))
        self:SetHitRectInsets(-self.portraitOffset, 0, 0, 0)
    end

    local stack = self.barStack
    stack:SetSize(health:GetWidth(), stackHeight)
    stack:ClearAllPoints()
    stack:SetPoint('TOPLEFT', self, 'BOTTOMLEFT', BAR_LEFT, self.centerY + stackHeight / 2)

    local bars = self.barsFlipped and { power, mana, health } or { health, mana, power }
    local offset = 0
    local topResource
    for _, bar in ipairs(bars) do
        bar:ClearAllPoints()
        bar:SetPoint('TOPLEFT', stack, 'TOPLEFT', 0, -offset)
        if bar:IsShown() then
            if not topResource and bar ~= health then topResource = bar end
            offset = offset + bar:GetHeight() + gap
        end
    end

    -- In the flipped layout, keep the lower aura row clear of the wider health bar.
    Auras.Anchor(self.auras, topResource or health, self.barsFlipped and stack or nil)
    -- The same portrait-centered cutout clips each bar at its new position.
    self.identity:RefreshArtwork(self, self.portraitOffset)
end

function PlayerFrameMixin:SetBarsFlipped(flipped)
    if self.barsFlipped == flipped then return end
    self.barsFlipped = flipped
    self:PositionResources()
end

local function createPlayerFrame()
    local player = CreateFrame('Button', nil, UIParent, 'SecureUnitButtonTemplate,SecureHandlerStateTemplate')
    Mixin(player, PlayerFrameMixin)
    player.unit = 'player'
    player:Hide()
    player:SetSize(BAR_LEFT + HEALTH_WIDTH + 2, Identity.PortraitSize)
    player:SetFrameStrata('MEDIUM')
    player:SetClampedToScreen(true)
    player:EnableMouse(true)
    -- A fully faded button releases the mouse out of combat. Restore input securely on combat entry.
    player:SetAttribute('_onstate-fadecombat', [[
        if newstate == 'combat' then self:EnableMouse(true) end
    ]])
    RegisterStateDriver(player, 'fadecombat', '[combat] combat; peace')

    local playerMenu = PlayerFrame and PlayerFrame:GetAttribute('menu-function')
    SecureUnitButton_OnLoad(player, 'player', playerMenu or openPlayerMenu)
    addon.UnitFrameMarkerMenu.Attach(player)

    local identity = Identity.CreatePortrait(player, Identity.PortraitSize)
    player.identity = identity
    local health = Bar.Create(player, HEALTH_WIDTH, 14, 'health', identity.cutout, 'point')
    player.health = health
    health:SetBarColor(unpack(FRIENDLY_HEALTH))
    local width = Bar.GetResourceWidth(health, Bar.GetResourceGap(player))
    local height = Bar.GetResourceHeight(health)
    player.power = Bar.Create(player, width, height, 'power', identity.cutout, 'belowHealth')
    player.power:Hide()
    player.mana = Bar.Create(player, width, height, 'mana', identity.cutout, 'belowHealth')
    player.mana:SetManaColor()
    player.mana:Hide()
    player.barStack = CreateFrame('Frame', nil, player)
    player.barsFlipped = false

    local auras = CreateFrame('Frame', nil, player)
    auras:SetAllPoints(player)
    auras:EnableMouse(false)
    auras.unit = 'player'
    Auras.Create(auras)
    auras:Hide()
    player.auras = auras

    local healthOverlay = health:CreateOverlay()
    player.healthOverlay = healthOverlay
    player.healthText = Identity.CreateLabel(healthOverlay, HEALTH_TEXT_MAX_SIZE)
    player.healthText:SetJustifyH('RIGHT')
    player.healthText:Hide()
    player.name = Identity.CreateName(player, player.barStack, Identity.BarOverlap)
    player.statusText = Identity.CreateLabel(player, HEALTH_TEXT_MAX_SIZE)
    player.statusText:SetPoint('BOTTOMRIGHT', player.barStack, 'TOPRIGHT', -2, Identity.NameGap)
    player.statusText:SetWidth(STATUS_TEXT_WIDTH)
    player.statusText:SetJustifyH('RIGHT')
    player.statusText:Hide()
    identity.badges:SetFrameLevel(healthOverlay:GetFrameLevel())

    player.prediction = Prediction.Create(player)
    player.prediction:ApplyLayout()
    player.status = Status.Create(player)

    player:PositionResources()

    player:HookScript('OnEnter', PlayerFrameMixin.UpdatePercentVisibility)
    player:HookScript('OnLeave', PlayerFrameMixin.UpdatePercentVisibility)
    player:SetScript('OnEvent', PlayerFrameMixin.OnEvent)
    player:HookScript('OnShow', PlayerFrameMixin.OnShow)
    player:HookScript('OnHide', PlayerFrameMixin.OnHide)
    return player
end

function PlayerFrameMixin:UpdatePercentVisibility()
    local selected = UnitExists('target') and UnitIsUnit and UnitIsUnit(self.unit, 'target')
    local visible = self:IsMouseOver() or (not isSecret(selected) and selected == true)
    self.healthText:SetShown(visible and (self.preview or not self.healthStatus))
end

function PlayerFrameMixin:UpdateSelection()
    self.status:UpdateTarget()
    self:UpdatePercentVisibility()
end

function PlayerFrameMixin:UpdateAvailability()
    self.healthStatus = Status.GetHealthStatus(self.unit)
    self.identity.texture:SetDesaturated(self.healthStatus ~= nil)

    local text = self.healthStatus
    if not text then
        local afk = UnitIsAFK and UnitIsAFK(self.unit)
        local dnd = UnitIsDND and UnitIsDND(self.unit)
        if not isSecret(afk) and afk then
            text = FRIENDS_LIST_AWAY or 'AFK'
        elseif not isSecret(dnd) and dnd then
            text = FRIENDS_LIST_BUSY or 'DND'
        end
    end

    local wasShown = self.statusText:IsShown()
    self.statusText:SetText(text or '')
    self.statusText:SetShown(text ~= nil)
    if wasShown ~= self.statusText:IsShown() then
        self.name:ClearAllPoints()
        self.name:SetPoint('BOTTOMLEFT', self.barStack, 'TOPLEFT', Identity.BarOverlap + 2, Identity.NameGap)
        if text then
            self.name:SetPoint('BOTTOMRIGHT', self.statusText, 'BOTTOMLEFT', -4, 0)
        else
            self.name:SetPoint('BOTTOMRIGHT', self.barStack, 'TOPRIGHT', -2, Identity.NameGap)
        end
    end
    self:UpdatePercentVisibility()
end

function PlayerFrameMixin:UpdatePrediction()
    if self.healthStatus then
        self.prediction:Clear()
    else
        self.prediction:Refresh()
    end
end

function PlayerFrameMixin:OnLifeChanged()
    self:UpdateAvailability()
    self:UpdateHealth()
    self.status:UpdatePresence()
end

function PlayerFrameMixin:OnFlagsChanged()
    self:UpdateAvailability()
    self:UpdatePrediction()
    self.status:UpdatePvP()
end

function PlayerFrameMixin:UpdatePortrait()
    SetPortraitTexture(self.identity.texture, 'player')
end

function PlayerFrameMixin:UpdateIdentity(event, newLevel)
    local _, class = UnitClass('player')
    Identity.SetName(self.name, Identity.GetUnitName('player'), class)
    local level = newLevel
    if event ~= 'PLAYER_LEVEL_UP' then level = UnitLevel('player') end
    self.identity:SetLevel(level)
    local spec = addon.TipsUtils and addon.TipsUtils.getSpecData('player')
    self.identity:SetSpec(spec and spec.specIcon, class)
end

function PlayerFrameMixin:UpdateGroup()
    self.identity:SetLeader(UnitIsGroupLeader and UnitIsGroupLeader('player'))
    self.identity:SetRole(UnitGroupRolesAssigned and UnitGroupRolesAssigned('player'))
    self.status:UpdateReadyCheck()
end

function PlayerFrameMixin:OnRosterChanged()
    self:UpdateGroup()
    self:UpdateAuras()
end

local notFullCurve
local function getNotFullCurve()
    if not notFullCurve and C_CurveUtil and C_CurveUtil.CreateCurve and Enum.LuaCurveType then
        -- Allow one float rounding step at the full-resource endpoint.
        notFullCurve = addon.StatusBarBase.BuildVisibilityCurve(100 * (1 - 2 ^ -24))
    end
    return notFullCurve
end

local function healthVisibility()
    local maximum = UnitHealthMax('player')
    if not isSecret(maximum) and maximum <= 0 then return 1 end
    local missing = UnitHealthMissing and UnitHealthMissing('player', false)
    if not isSecret(missing) and type(missing) == 'number' then return missing <= 0 and 0 or 1 end

    local current = UnitHealth('player', false)
    if not isSecret(current) and not isSecret(maximum) then
        return current >= maximum and 0 or 1
    end
    local curve = getNotFullCurve()
    if curve and UnitHealthPercent then return UnitHealthPercent('player', false, curve) end
    return 1
end

local function manaVisibility()
    local manaType = Enum.PowerType.Mana
    local maximum = UnitPowerMax('player', manaType)
    if not isSecret(maximum) and maximum == 0 then return 0 end
    local missing = UnitPowerMissing and UnitPowerMissing('player', manaType, false)
    if not isSecret(missing) and type(missing) == 'number' then return missing <= 0 and 0 or 1 end

    local current = UnitPower('player', manaType)
    if not isSecret(current) and not isSecret(maximum) then
        return current >= maximum and 0 or 1
    end
    local curve = getNotFullCurve()
    if curve and UnitPowerPercent then return UnitPowerPercent('player', manaType, false, curve) end
    return 1
end

function PlayerFrameMixin:GetFadeAlpha()
    local settings = addon.db.profile.unitFrames.playerFade
    if not settings.enabled or self.inCombat or self.preview or addon.Utils.IsInInstance()
        or (EditModeManagerFrame and EditModeManagerFrame:IsEditModeActive()) then
        return 1
    end

    local healthAlpha = healthVisibility()
    local restrictedHealth = isSecret(healthAlpha)
    if not restrictedHealth and healthAlpha ~= 0 then return 1 end

    return Animations.MaxAlpha(healthAlpha, manaVisibility())
end

function PlayerFrameMixin:UpdateFade()
    if not self:IsVisible() then return end
    self:SetFadeAlpha(self:GetFadeAlpha())
end

function PlayerFrameMixin:SetFadeAlpha(alpha)
    local restricted = isSecret(alpha)
    if restricted and self.fade then
        self.queuedFadeAlpha = alpha
        return
    end
    self.queuedFadeAlpha = nil
    local faded = not restricted and alpha == 0
    local wasRestricted = self.restrictedFade
    if not restricted and not wasRestricted and self.faded == faded then return end
    local changed = self.faded ~= faded
    self.restrictedFade = restricted
    self.faded = faded

    if self.fade then self.fade:Cancel() end
    if changed and not faded then
        if not InCombatLockdown() then self:EnableMouse(true) end
        if not self.status:IsShown() then
            self.status:Show()
            self:UpdateAuras()
        end
    end
    self.fade = Animations.FadeTo(self, alpha, FADE_DURATION, function()
        self.fade = nil
        if faded then
            if not InCombatLockdown() then self:EnableMouse(false) end
            self.status:Hide()
            self:UpdateAuras()
        end
        local queued = self.queuedFadeAlpha
        self.queuedFadeAlpha = nil
        if type(queued) == 'number' then self:SetFadeAlpha(queued) end
    end)
end

function PlayerFrameMixin:QueueFadeRefresh()
    if self.fadeRefreshPending then return end
    self.fadeRefreshPending = true
    C_Timer.After(0, function()
        self.fadeRefreshPending = nil
        self:UpdateFade()
    end)
end

function PlayerFrameMixin:UpdateHealth()
    local current, maximum
    if self.preview then
        current, maximum = 950, 950
    else
        current, maximum = UnitHealth('player'), UnitHealthMax('player')
    end
    self.health:SetBarValue(current, maximum)
    self.healthText:SetFormattedText('%d / %d', current, maximum)
    self:UpdatePrediction()
    self:UpdateFade()
end

local function setPowerColor(player, powerType, token)
    if player.powerColorType == powerType and player.powerColorToken == token then return end
    player.powerColorType, player.powerColorToken = powerType, token

    local color = PowerBarColor and (PowerBarColor[token] or PowerBarColor[powerType]) or DEFAULT_POWER_COLOR
    player.power:SetPowerColor(color.r, color.g, color.b)
end

function PlayerFrameMixin:UpdatePower()
    local player = self
    local manaType = Enum.PowerType.Mana
    local powerType, token = UnitPowerType('player')
    local manaMax, powerMax
    if self.preview then
        manaMax, powerMax = 100, 100
        if not powerType or powerType == manaType then
            powerType, token = Enum.PowerType.Energy, 'ENERGY'
        end
    else
        manaMax, powerMax = UnitPowerMax('player', manaType), 0
        if powerType and powerType ~= manaType then
            powerMax = UnitPowerMax('player', powerType)
        end
    end

    local showMana = isSecret(manaMax) or manaMax > 0
    local showPower = isSecret(powerMax) or powerMax > 0
    local visibilityChanged = player.mana:IsShown() ~= showMana or player.power:IsShown() ~= showPower
    player.mana:SetShown(showMana)
    player.power:SetShown(showPower)

    if showMana then
        local current = self.preview and 76 or UnitPower('player', manaType)
        player.mana:SetBarValue(current, manaMax)
    end
    if showPower then
        local current = self.preview and 58 or UnitPower('player', powerType)
        setPowerColor(player, powerType, token)
        player.power:SetBarValue(current, powerMax)
    end
    if visibilityChanged then
        player:PositionResources()
        self:UpdateAnimations()
    end
    self:UpdateFade()
end

function PlayerFrameMixin:UpdateAuras()
    local auras = self.auras
    if (not self.faded or self.fade) and IsInGroup() and not IsInRaid() then
        auras:Show()
        Auras.Update(auras)
    elseif auras:IsShown() then
        auras:Hide()
        Auras.Clear(auras)
    end
end

function PlayerFrameMixin:UpdateAnimations()
    local animate = (self.inCombat or self.preview) and self:IsVisible()
    self.health:SetAnimated(animate)
    self.mana:SetAnimated(animate and self.mana:IsShown())
    self.power:SetAnimated(animate and self.power:IsShown())
end

function PlayerFrameMixin:OnCombatChanged(event)
    -- Drive the visuals from the combat event itself, even if lockdown has yet to update.
    self.inCombat = event == 'PLAYER_REGEN_DISABLED'
    self:UpdateFade()
    self:UpdateAnimations()
    if not self.inCombat then self:PositionResources() end
    self.status:UpdateThreat()
end

function PlayerFrameMixin:SetPreview(preview)
    if self.preview == preview then return end
    self.preview = preview
    if self:IsVisible() then
        self:UpdateHealth()
        self:UpdatePower()
        self:UpdateAnimations()
        self:UpdatePercentVisibility()
    end
end

function PlayerFrameMixin:RefreshLayout()
    self.health:SetHeight(Bar.GetHealthHeight(self.health))
    self:PositionResources()
    self.prediction:ApplyLayout()
    self.health:RefreshArtwork()
    self.mana:RefreshArtwork()
    self.power:RefreshArtwork()
end

function PlayerFrameMixin:Refresh()
    self:RefreshLayout()
    self:UpdatePortrait()
    self:UpdateIdentity()
    self:UpdateGroup()
    self:UpdateAvailability()
    self:UpdateHealth()
    self:UpdatePower()
    self:UpdateAuras()
    self:UpdateAnimations()
    self.status:Refresh()
end

function PlayerFrameMixin:OnEnteringWorld()
    self.inCombat = InCombatLockdown()
    self:Refresh()
    self:QueueFadeRefresh()
end

function PlayerFrameMixin:OnShow()
    self.inCombat = InCombatLockdown()
    for event in pairs(PLAYER_EVENTS) do registerEvent(self, event) end
    for event in pairs(PLAYER_UNIT_EVENTS) do registerEvent(self, event) end
    for event in pairs(STATUS_EVENTS) do registerEvent(self, event) end
    for event in pairs(STATUS_UNIT_EVENTS) do registerEvent(self, event) end
    self:Refresh()
    self:QueueFadeRefresh()
end

function PlayerFrameMixin:OnHide()
    self:UnregisterAllEvents()
    if self.fade then self.fade:Cancel() end
    self.fade, self.faded, self.restrictedFade = nil, nil, nil
    self.queuedFadeAlpha = nil
    self:SetAlpha(1)
    self.auras:Hide()
    Auras.Clear(self.auras)
    self.prediction:Clear()
    self.healthText:Hide()
    self:UpdateAnimations()
end

function PlayerFrameMixin:OnEvent(event, unit)
    local method = PLAYER_UNIT_EVENTS[event]
    local statusMethod = STATUS_UNIT_EVENTS[event]
    if (method or statusMethod) and (isSecret(unit) or unit ~= self.unit) then return end
    statusMethod = statusMethod or STATUS_EVENTS[event]
    if statusMethod then
        self.status[statusMethod](self.status)
        return
    end
    method = method or PLAYER_EVENTS[event]
    if method then self[method](self, event, unit) end
end

addon.PlayerUnitFrame = { Create = createPlayerFrame }
