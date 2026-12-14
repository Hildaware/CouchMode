local addon_name = ...

---@class CouchMode: AceAddon
local addon = LibStub('AceAddon-3.0'):GetAddon(addon_name)

---@class NameplatesModule: AceModule
local nameplates = addon:GetModule('Nameplates')

--#region ── Frame pool ───────────────────────────────────────────────────────

local pool = {}
local active = {}         -- [unitToken] = frame
local hookedUFs = {}      -- [UnitFrame] = custom plate that owns suppression
local installedHooks = {} -- [UnitFrame] = true; hook has been installed (never cleared)

-- Shared with NameplatesPlate so event handlers can look up frames by unit token.
nameplates.active = active

local function lockUnitFrame(uf, owner, secure)
    if not uf then return end
    if secure then
        -- Forbidden frames may only be touched from secure (untainted) code,
        -- e.g. inside the NamePlateDriverFrame.OnNamePlateAdded hook.
        if issecure and not issecure() then return end
    elseif uf:IsForbidden() then
        return
    end
    hookedUFs[uf] = owner
    uf:SetAlpha(0)
    if installedHooks[uf] then return end
    installedHooks[uf] = true
    local locking = false
    hooksecurefunc(uf, "SetAlpha", function(frame)
        if locking or not hookedUFs[frame] then return end
        locking = true
        frame:SetAlpha(0)
        locking = false
    end)
end

local function unlockUnitFrame(uf, owner)
    -- Blizzard pools these independently of the base nameplate. An old
    -- plate's teardown must not restore a frame acquired by a newer owner.
    if not uf or hookedUFs[uf] ~= owner then return end
    hookedUFs[uf] = nil
    if not uf:IsForbidden() then uf:SetAlpha(1) end
end

nameplates.lockUnitFrame = lockUnitFrame
nameplates.unlockUnitFrame = unlockUnitFrame

--#endregion

--#region ── Frame building ───────────────────────────────────────────────────

local function buildFrame()
    local BAR_W = nameplates.BAR_W
    local BAR_H = nameplates.BAR_H
    local BAR_TEX = nameplates.BAR_TEX

    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(1, 1)
    f:SetIgnoreParentScale(true)
    f:SetScript("OnShow", function(frame)
        -- A native plate can return to view without another unit-added event.
        if frame.unitToken then
            nameplates:OnUnitStateChanged(nil, frame.unitToken)
        end
    end)

    f.bar = CreateFrame("Frame", nil, f)
    f.bar:SetSize(BAR_W, BAR_H)
    f.bar:SetPoint("TOP", f, "TOP", 0, 0)
    f.bar:Hide()

    local barBg = f.bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetTexture(BAR_TEX)
    barBg:SetVertexColor(0, 0, 0, 1)
    barBg:SetAllPoints(f.bar)
    barBg:SetAlpha(0.75)

    f.bar.absorb = CreateFrame("StatusBar", nil, f.bar)
    f.bar.absorb:SetAllPoints(f.bar)
    f.bar.absorb:SetStatusBarTexture(BAR_TEX)
    f.bar.absorb:SetStatusBarColor(1, 1, 1, 1)
    f.bar.absorb:SetAlpha(0.75)
    f.bar.absorb:SetMinMaxValues(0, 1)
    f.bar.absorb:SetValue(0)
    f.bar.absorb:SetReverseFill(true)

    f.bar._calc = CreateUnitHealPredictionCalculator()
    f.bar._calc:SetMaximumHealthMode(Enum.UnitMaximumHealthMode.WithAbsorbs)
    f.bar._calc:SetDamageAbsorbClampMode(Enum.UnitDamageAbsorbClampMode.MaximumHealth)

    f.bar.fill = CreateFrame("StatusBar", nil, f.bar)
    f.bar.fill:SetAllPoints(f.bar)
    f.bar.fill:SetStatusBarTexture(BAR_TEX)
    f.bar.fill:SetAlpha(0.75)
    f.bar.fill:SetFrameLevel(f.bar.absorb:GetFrameLevel() + 1)
    f.bar.tintFill = addon.UnitFrameBar.CreateStaticHealthFill(f.bar, f.bar.fill)

    do
        local border = CreateFrame("Frame", nil, f.bar.fill)
        border:SetAllPoints(f.bar)
        -- Keep the rectangular outline above the clipped fill tiles.
        border:SetFrameLevel(f.bar.fill:GetFrameLevel() + 3)
        border:EnableMouse(false)
        local b = addon.Utils.create_border_textures(border, f.bar)
        addon.Utils.apply_border_textures(f.bar, b, true, 1, 0, 0, 0, 1)
    end

    local overlay = CreateFrame("Frame", nil, f)
    overlay:SetAllPoints(f)
    overlay:SetFrameLevel(f.bar:GetFrameLevel() + 15)
    f.overlay = overlay

    nameplates.buildNameFrame(f, overlay)

    f.roleIcon = overlay:CreateTexture(nil, "OVERLAY")
    f.roleIcon:SetSize(32, 32)
    f.roleIcon:SetPoint("BOTTOM", f.name, "TOP", 0, 6)
    f.roleIcon:Hide()

    f.mark = overlay:CreateTexture(nil, "OVERLAY")
    f.mark:SetSize(24, 24)
    f.mark:SetTexture("Interface/TargetingFrame/UI-RaidTargetingIcons")
    f.mark:Hide()

    f.elite = overlay:CreateTexture(nil, "OVERLAY")
    f.elite:SetSize(20, 20)
    f.elite:Hide()

    return f
end

function nameplates.setHealthBarColor(f, r, g, b, a)
    f.bar.fill:SetStatusBarColor(r, g, b, a)
    if f.bar.tintFill then f.bar.tintFill(r, g, b) end
end

local function ensureCombatFrames(f)
    if f.cast then return end
    nameplates.buildCastFrame(f, f.overlay)
    nameplates.buildAurasFrame(f)
    nameplates.buildPowerFrame(f)
end

local function acquire()
    local f = table.remove(pool) or buildFrame()
    f:SetParent(UIParent)
    f:ClearAllPoints()
    return f
end

local function release(f)
    f.unitToken = nil
    if f.layoutTween then
        f.layoutTween:Cancel()
        f.layoutTween = nil
    end
    f.plateType = nil
    f.nativeHealth = nil
    f.nativeCast = nil
    f.secureForbidden = nil
    f.ufLockDecided = nil
    f.nativeHealthFull = nil
    f.isSelected = nil
    f.showName = nil
    f:SetAlpha(1.0)
    f:Hide()
    f:ClearAllPoints()
    f:SetParent(nil)
    if f.name.ClearText then f.name:ClearText() else f.name:SetText("") end
    f.questIcon:Hide()
    f.mark:Hide()
    f.elite:Hide()
    f.roleIcon:Hide()
    if f.guild.ClearText then f.guild:ClearText() else f.guild:SetText("") end
    f.guild:Hide()
    f.bar:Hide()
    f.bar.absorb:SetValue(0)
    if f.cast then
        nameplates.hideCast(f)
        nameplates.hideAuras(f)
        nameplates.hideCC(f)
        nameplates.hidePower(f)
    end
    pool[#pool + 1] = f
end

nameplates.acquire = acquire
nameplates.release = release
nameplates.ensureCombatFrames = ensureCombatFrames

--#endregion
