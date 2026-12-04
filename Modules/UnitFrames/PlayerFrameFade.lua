local addonName = ...
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local Animations = addon.Animations
local isSecret = addon.Utils.IsSecretValue

local FADE_DURATION = 0.25
local PlayerFrameFade = {}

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

local function getFadeAlpha(self)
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

local function setFadeAlpha(self, alpha)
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
        if type(queued) == 'number' then setFadeAlpha(self, queued) end
    end)
end

function PlayerFrameFade:UpdateFade()
    if not self:IsVisible() then return end
    setFadeAlpha(self, getFadeAlpha(self))
end

function PlayerFrameFade:QueueFadeRefresh()
    if self.fadeRefreshPending then return end
    self.fadeRefreshPending = true
    C_Timer.After(0, function()
        self.fadeRefreshPending = nil
        self:UpdateFade()
    end)
end

function PlayerFrameFade:IsFullyFaded()
    return self.faded == true and self.fade == nil
end

function PlayerFrameFade:ResetFade()
    if self.fade then self.fade:Cancel() end
    self.fade, self.faded, self.restrictedFade = nil, nil, nil
    self.queuedFadeAlpha = nil
    self:SetAlpha(1)
end

addon.PlayerFrameFade = PlayerFrameFade
