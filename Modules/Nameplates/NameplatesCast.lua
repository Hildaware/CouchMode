local addon_name = ...

---@class CouchMode: AceAddon
local addon = LibStub('AceAddon-3.0'):GetAddon(addon_name)

---@class NameplatesModule: AceModule
local nameplates = addon:GetModule('Nameplates')
local isSecret = addon.Utils.IsSecretValue

function nameplates.buildCastFrame(f, overlay)
    local CAST_W = nameplates.CAST_W
    local CAST_H = nameplates.CAST_H
    local BAR_TEX = nameplates.BAR_TEX

    f.cast = CreateFrame("Frame", nil, f)
    f.cast:SetSize(CAST_W, CAST_H)
    f.cast:SetPoint("TOPRIGHT", f.bar, "BOTTOMRIGHT", -4, 2)
    f.cast:SetFrameLevel(f.bar:GetFrameLevel() + 5)
    f.cast:Hide()
    f.cast:SetAlpha(0.8)

    local castBg = f.cast:CreateTexture(nil, "BACKGROUND")
    castBg:SetTexture(BAR_TEX)
    castBg:SetVertexColor(0, 0, 0, 1)
    castBg:SetAllPoints(f.cast)

    f.cast.fill = CreateFrame("StatusBar", nil, f.cast)
    f.cast.fill:SetAllPoints(f.cast)
    f.cast.fill:SetStatusBarTexture(BAR_TEX)
    f.cast.fill:GetStatusBarTexture():SetBlendMode("ADD")

    do
        local b = nameplates.addon.Utils.create_border_textures(f.cast.fill, f.cast)
        nameplates.addon.Utils.apply_border_textures(f.cast, b, true, 1, 0, 0, 0, 1)
    end

    f.cast.spellName = overlay:CreateFontString(nil, "OVERLAY")
    f.cast.spellName:SetFont(nameplates.currentCastFont())
    f.cast.spellName:SetPoint("CENTER", f.cast, "CENTER", 0, -1)
    f.cast.spellName:SetJustifyH("CENTER")
    f.cast.spellName:Hide()
    if addon.db.profile.nameplates.shadowEnabled then
        addon.Utils.apply_font_shadow(f.cast.spellName)
    end

    f.cast.shield = overlay:CreateTexture(nil, "OVERLAY")
    f.cast.shield:SetAtlas("UI-CastingBar-Shield", false)
    f.cast.shield:SetSize(CAST_H + 4, CAST_H + 4)
    f.cast.shield:SetPoint("RIGHT", f.cast, "LEFT", 10, 0)
    f.cast.shield:SetAlpha(0)
end

local function applycastStyle(f, isChannel, notInterruptible)
    f.cast.fill:SetStatusBarColor(
        C_CurveUtil.EvaluateColorValueFromBoolean(notInterruptible, 0.6, isChannel and 0.1 or 0.9),
        C_CurveUtil.EvaluateColorValueFromBoolean(notInterruptible, 0.6, isChannel and 0.9 or 0.6),
        C_CurveUtil.EvaluateColorValueFromBoolean(notInterruptible, 0.6, isChannel and 0.6 or 0.1)
    )
    f.cast.shield:SetAlpha(C_CurveUtil.EvaluateColorValueFromBoolean(notInterruptible, 1, 0))
end

function nameplates.hideCast(f)
    f.cast:Hide()
    if f.cast.spellName.ClearText then
        f.cast.spellName:ClearText()
    else
        f.cast.spellName:SetText("")
    end
    f.cast.spellName:Hide()
    f.cast.shield:SetAlpha(0)
end

local function getCast(unitToken)
    local name, _, _, _, _, _, _, notInterruptible = UnitCastingInfo(unitToken)
    if type(name) == "string" then
        return name, UnitCastingDuration(unitToken), false, notInterruptible
    end
    name, _, _, _, _, _, notInterruptible = UnitChannelInfo(unitToken)
    if type(name) == "string" then
        return name, UnitChannelDuration(unitToken), true, notInterruptible
    end
end

local function nativeCastIsActive(f)
    local uf = f.unitFrame
    if not uf or uf:IsForbidden() then return false end
    local castBar = uf.CastBarsContainer and uf.CastBarsContainer.castBar or uf.castBar
    if not castBar or castBar:IsForbidden() then return false end

    -- The native bar can stay shown for its finish animation after the cast ends.
    local casting, channeling = castBar.casting, castBar.channeling
    local active = (not isSecret(casting) and casting == true)
        or (not isSecret(channeling) and channeling == true)
    if not active then return false end
    local shown = castBar:IsShown()
    return not isSecret(shown) and shown
end

-- Returns true when Blizzard should render a player cast that CouchMode cannot time.
function nameplates.updateCast(f, unitToken, castEvent)
    local name, castDuration, isChannel, notInterruptible
    local isPlayer = UnitIsPlayer(unitToken)
    local allowed = true
    if isPlayer then
        allowed, name, castDuration, isChannel, notInterruptible = pcall(getCast, unitToken)
    else
        name, castDuration, isChannel, notInterruptible = getCast(unitToken)
    end
    local casting = allowed and type(name) == "string"
    if not casting or isSecret(castDuration) or not castDuration then
        nameplates.hideCast(f)
        return isPlayer and ((castEvent and (not allowed or casting)) or nativeCastIsActive(f))
    end
    if type(notInterruptible) ~= "boolean" then notInterruptible = false end
    applycastStyle(f, isChannel, notInterruptible)
    f.cast.fill:SetTimerDuration(castDuration, nil,
        isChannel and Enum.StatusBarTimerDirection.RemainingTime
        or Enum.StatusBarTimerDirection.ElapsedTime)
    f.cast.spellName:SetText(name)
    f.cast.spellName:Show()
    f.cast:Show()
    return false
end
