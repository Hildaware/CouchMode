local addon_name = ...

---@class CouchMode: AceAddon
local addon = LibStub('AceAddon-3.0'):GetAddon(addon_name)

---@class NameplatesModule: AceModule
local nameplates = addon:GetModule('Nameplates')
---@cast nameplates +AceEvent-3.0
local isSecret = addon.Utils.IsSecretValue

--#region ── Plate constants ──────────────────────────────────────────────────

local DIMMED_SCALE = 0.6
local FRIENDLY_NAME_ONLY_CVAR = "nameplateShowOnlyNameForFriendlyPlayerUnits"

local THREAT_COLOR_WARNING = { 0.9, 0.15, 0.15 }
local THREAT_COLOR_TRANSITION = { 1.0, 0.65, 0.2 }
local THREAT_COLOR_SAFE = { 0.25, 0.5, 0.9 }
local THREAT_COLOR_OFFTANK = { 0.5, 0.75, 1.0 }

local PLAYER_CLASS = select(2, UnitClass("player"))
local playerIsDK = (PLAYER_CLASS == "DEATHKNIGHT")
local playerUsesComboPoints = PLAYER_CLASS == "DRUID" or PLAYER_CLASS == "ROGUE"

-- Shared table reference set by NameplatesFrame.lua — mutations are visible here.
local active = nameplates.active
local pendingAdds = {}
local targetRefreshTimer
local friendlyCVars = {
    "nameplateShowFriendlyPlayers",
    "nameplateShowFriendlyNPCs",
    "UnitNameFriendlyPlayerName",
}
local friendlyStyleCVars = {
    FRIENDLY_NAME_ONLY_CVAR,
    "nameplateUseClassColorForFriendlyPlayerUnitNames",
}
local savedFriendlyCVars
local savedFriendlyStyleCVars
local visibilityEvents = {
    "UNIT_FLAGS",
    "UNIT_PHASE",
    "UNIT_CONNECTION",
    "UNIT_TARGETABLE_CHANGED",
    "NAME_PLATE_UNIT_BEHIND_CAMERA_CHANGED",
}
local empowerEvents = {
    UNIT_SPELLCAST_EMPOWER_START = "OnCastStart",
    UNIT_SPELLCAST_EMPOWER_UPDATE = "OnCastStart",
    UNIT_SPELLCAST_EMPOWER_STOP = "OnCastStop",
}
local inCombat = UnitAffectingCombat("player") == true
nameplates.inCombat = inCombat

--#endregion

--#region ── Unit queries ─────────────────────────────────────────────────────

local canCompareUnitTokens = C_Secrets and C_Secrets.CanCompareUnitTokens

local function isSameUnit(unit, other)
    if canCompareUnitTokens and not canCompareUnitTokens(unit, other) then return false end
    local matches = UnitIsUnit(unit, other)
    return not isSecret(matches) and matches == true
end
nameplates.isSameUnit = isSameUnit

-- Returns true when the unit is actively fighting the player specifically:
-- either targeting the player, or the player has threat on it (has hit/healed).
local function isEngagedWithPlayer(unit)
    if nameplates.isInInstance() then return true end
    if isSameUnit(unit .. "target", "player") then return true end
    local threat = UnitThreatSituation("player", unit)
    return not isSecret(threat) and threat ~= nil
end

local function isSelected(unit)
    return isSameUnit(unit, "target")
        or isSameUnit(unit, "softenemy")
        or isSameUnit(unit, "softfriend")
        or isSameUnit(unit, "softinteract")
end
nameplates.isSelected = isSelected

local function getLayoutType(unit)
    local PlateType = nameplates.PlateType
    if not UnitCanAttack("player", unit) then return PlateType.NameOnly end
    if UnitIsPlayer(unit) and not nameplates.isInInstance() then return PlateType.NameOnly end
    if isSameUnit(unit, "target") then return PlateType.Full end
    if inCombat and isEngagedWithPlayer(unit) then return PlateType.Full end
    return PlateType.NameOnly
end

--#endregion

--#region ── Per-frame updates ────────────────────────────────────────────────

local function updateAlpha(f, unit)
    if f.nativeHealth or f.nativeCast then
        f:SetAlpha(0)
        return
    end
    local dimmed = inCombat
        and not f.isSelected
        and UnitCanAttack("player", unit)
    f:SetAlpha(dimmed and 0.5 or 1.0)
end

local function updateElite(f, unit)
    if not nameplates.shouldShowName(unit) then
        f.elite:Hide()
        return
    end
    addon.UnitFrameIdentity.SetClassificationIcon(f.elite, UnitClassification(unit))
end

local function updateMark(f, unit)
    local index = GetRaidTargetIndex(unit)
    -- Blizzard's sprite-sheet setter accepts a secret marker index for display.
    local shown = type(index) == "number"
    local changed = f.mark:IsShown() ~= shown
    if shown then
        SetRaidTargetIconTexture(f.mark, index)
    end
    f.mark:SetShown(shown)
    return changed
end

local function updateRoleIcon(f, unit)
    if isSameUnit(unit, "softinteract") then
        local hasIcon = SetUnitCursorTexture(f.roleIcon, unit)
        f.roleIcon:SetShown(hasIcon)
    else
        f.roleIcon:Hide()
    end
end

local function updateBarColor(f, unit)
    if UnitIsPlayer(unit) then
        local c = nameplates.getPlayerClassColor(unit)
        if c then
            nameplates.setHealthBarColor(f, c.r, c.g, c.b)
        else
            nameplates.setHealthBarColor(f, UnitSelectionColor(unit))
        end
        return
    end

    -- Priority 2: threat level
    local threat = UnitThreatSituation("player", unit)
    if not isSecret(threat) and threat ~= nil then
        local tank = UnitGroupRolesAssigned("player") == "TANK"
        local otherRole = IsInRaid() and UnitGroupRolesAssigned(unit .. "target")
        local otherTankAggro = not isSecret(otherRole) and otherRole == "TANK"
        local tc
        if (tank and threat <= 0 and not otherTankAggro) or (not tank and threat == 3) then
            tc = THREAT_COLOR_WARNING
        elseif threat == 1 or threat == 2 then
            tc = THREAT_COLOR_TRANSITION
        elseif tank and threat <= 0 and otherTankAggro then
            tc = THREAT_COLOR_OFFTANK
        else -- tank threat==3, or DPS threat==0
            tc = THREAT_COLOR_SAFE
        end
        nameplates.setHealthBarColor(f, unpack(tc))
        return
    end

    -- Default: safe blue
    nameplates.setHealthBarColor(f, unpack(THREAT_COLOR_SAFE))
end

local function getBasicHealth(unit)
    return UnitHealth(unit), UnitHealthMax(unit)
end

local function updateHealth(f, unit)
    local calc = f.bar._calc
    local hasPrediction = true
    if UnitIsPlayer(unit) then
        -- Some PvP unit tokens are rejected before the API can return display values.
        hasPrediction = pcall(UnitGetDetailedHealPrediction, unit, nil, calc)
    else
        UnitGetDetailedHealPrediction(unit, nil, calc)
    end

    local hp, max, absorbs
    if hasPrediction then
        calc:SetMaximumHealthMode(Enum.UnitMaximumHealthMode.WithAbsorbs)
        max = calc:GetMaximumHealth()
        absorbs = calc:GetDamageAbsorbs()
        calc:SetMaximumHealthMode(Enum.UnitMaximumHealthMode.Default)
        hp = calc:GetCurrentHealth()
        if type(max) ~= "number" or type(absorbs) ~= "number" then
            max = calc:GetMaximumHealth()
            absorbs = nil
        end
    end

    if type(hp) ~= "number" or type(max) ~= "number" then
        local allowed
        allowed, hp, max = pcall(getBasicHealth, unit)
        if not allowed or type(hp) ~= "number" or type(max) ~= "number" then return false end
        absorbs = nil
    end

    f.bar.fill:SetMinMaxValues(0, max, Enum.StatusBarInterpolation.ExponentialEaseOut)
    f.bar.fill:SetValue(hp, Enum.StatusBarInterpolation.ExponentialEaseOut)
    local hasAbsorbs = type(absorbs) == "number"
    f.bar.absorb:SetShown(hasAbsorbs)
    if hasAbsorbs then
        f.bar.absorb:SetMinMaxValues(0, max)
        f.bar.absorb:SetValue(absorbs)
    end
    return true
end

local function setShadow(fs, enabled)
    if enabled then
        addon.Utils.apply_font_shadow(fs)
    else
        fs:SetShadowOffset(0, 0)
    end
end

local function applyFrameShadow(f, enabled)
    setShadow(f.name, enabled)
    setShadow(f.guild, enabled)
    if f.auras and f.auras.container then
        addon.AuraDisplay.RefreshStyle(f.auras)
        addon.AuraDisplay.RefreshStyle(f.cc)
    end
    if f.cast and f.cast.spellName then setShadow(f.cast.spellName, enabled) end
    if f.auras then
        for i = 1, nameplates.AURA_MAX do
            local icon = f.auras.icons[i]
            if icon then
                if icon.count then setShadow(icon.count, enabled) end
                if icon.timer then setShadow(icon.timer, enabled) end
            end
        end
    end
    if f.cc and f.cc.timer then setShadow(f.cc.timer, enabled) end
end

local function applyFontToAll()
    local shadow = addon.db.profile.nameplates.shadowEnabled
    for _, f in pairs(active) do
        f.name:SetFont(nameplates.currentFont())
        f.guild:SetFont(nameplates.currentGuildFont())
        applyFrameShadow(f, shadow)
    end
end

local function applyShadowToAll()
    local shadow = addon.db.profile.nameplates.shadowEnabled
    for _, f in pairs(active) do
        applyFrameShadow(f, shadow)
    end
end

nameplates.applyFontToAll = applyFontToAll
nameplates.applyShadowToAll = applyShadowToAll

--#endregion

--#region ── Plate orchestration ──────────────────────────────────────────────

local function hidePlate(unitToken)
    local f = active[unitToken]
    if not f then return end
    active[unitToken] = nil
    nameplates.unlockUnitFrame(f.unitFrame, f)
    f.unitFrame = nil
    nameplates.release(f)
end

local function applyPlateVisibility(f, unitToken)
    local np = f:GetParent()
    local uf = f.unitFrame
    if not np or not uf or uf ~= np.UnitFrame then
        hidePlate(unitToken)
        return false
    end
    if not f.secureForbidden and (np:IsForbidden() or uf:IsForbidden()) then
        hidePlate(unitToken)
        return false
    end

    updateAlpha(f, unitToken)
    if f.secureForbidden then
        -- The lock decision was made during the secure install (the driver's
        -- OnNamePlateAdded hook). From addon callbacks the forbidden UnitFrame
        -- must not be touched again; the SetAlpha watchdog installed at lock
        -- time maintains the state against Blizzard's own updates.
        if not f.ufLockDecided then
            f.ufLockDecided = true
            if not (f.nativeHealth or f.nativeCast) then
                nameplates.lockUnitFrame(uf, f, true)
            end
        end
    elseif f.nativeHealth or f.nativeCast then
        nameplates.unlockUnitFrame(uf, f)
    else
        nameplates.lockUnitFrame(uf, f)
    end
    return true
end

local function layoutPlateIcons(f)
    local full = f.plateType == nameplates.PlateType.Full
    local overhead = not full and f.mark:IsShown() and f.mark or f.name
    f.roleIcon:ClearAllPoints()
    f.roleIcon:SetPoint("BOTTOM", overhead, "TOP", 0, 6)
    f.musicIcon:ClearAllPoints()
    f.musicIcon:SetPoint("BOTTOM", overhead, "TOP", 0, 4)

    if f.auras then
        local auraAnchor = full and f.bar or overhead
        local ccAnchor = full and f.bar or f.name
        f.auras:ClearAllPoints()
        f.auras:SetPoint("BOTTOM", auraAnchor, "TOP", 0, 12)
        f.cc:ClearAllPoints()
        f.cc:SetPoint("LEFT", ccAnchor, "RIGHT", 4, 0)
    end
end

local function refreshBar(f, unitToken)
    local PlateType = nameplates.PlateType
    local plateType = getLayoutType(unitToken)
    f.plateType = plateType
    local full = plateType == PlateType.Full
    if f.secureForbidden and f.nativeHealthFull then
        -- Decision frozen at secure install: flipping it would require
        -- locking/unlocking the forbidden UnitFrame from addon code.
        if full and not f.nativeHealth then updateHealth(f, unitToken) end
    else
        f.nativeHealth = full and not updateHealth(f, unitToken)
        if full then
            f.nativeHealthFull = true
        elseif f.secureForbidden and not f.ufLockDecided and UnitCanAttack("player", unitToken) then
            -- NameOnly at install, but this unit can later promote to Full and
            -- the lock decision cannot change after install. If its health is
            -- unreadable, freeze as a native plate (overlay hidden) now.
            if not updateHealth(f, unitToken) then
                f.nativeHealth = true
                f.nativeHealthFull = true
            end
        end
    end
    f.bar:SetShown(full and not f.nativeHealth)
    if f.nativeHealth then
        f.nativeCast = nil
        if f.cast then nameplates.hideCast(f) end
        return
    end

    nameplates.applyLayout(f, plateType)
    nameplates.applyName(f, unitToken, plateType)
    if full then
        nameplates.ensureCombatFrames(f)
        updateBarColor(f, unitToken)
        local castNative = nameplates.updateCast(f, unitToken)
        if not (f.secureForbidden and f.nativeCast ~= nil) then f.nativeCast = castNative end
        nameplates.refreshAuras(f, unitToken)
        nameplates.refreshCC(f, unitToken)
        nameplates.updatePower(f, unitToken)
        f.roleIcon:Hide()
    else
        f.nativeCast = nil
        if f.cast then
            nameplates.hideCast(f)
            nameplates.hidePower(f)
        end
        if UnitCanAttack("player", unitToken) then
            -- Aura containers decide their own visibility. Display debuffs
            -- even when combat/threat has not promoted this plate to a bar.
            nameplates.ensureCombatFrames(f)
            nameplates.refreshAuras(f, unitToken)
            nameplates.refreshCC(f, unitToken)
        elseif f.auras then
            nameplates.hideAuras(f)
            nameplates.hideCC(f)
        end
        updateRoleIcon(f, unitToken)
    end
    layoutPlateIcons(f)
end

local function refreshPlate(f, unitToken)
    local np = f:GetParent()
    if not np or not np.UnitFrame then
        hidePlate(unitToken)
        return false
    end
    if not f.secureForbidden and (np:IsForbidden() or np.UnitFrame:IsForbidden()) then
        hidePlate(unitToken)
        return false
    end
    if f.unitFrame ~= np.UnitFrame then
        if f.secureForbidden then
            -- A pooled UnitFrame swap cannot be re-locked from addon code;
            -- release and let the next driver hook reinstall securely.
            hidePlate(unitToken)
            return false
        end
        nameplates.unlockUnitFrame(f.unitFrame, f)
        f.unitFrame = np.UnitFrame
    end
    local selected = isSelected(unitToken)
    f.isSelected = selected
    f:SetScale(selected and 1.0 or DIMMED_SCALE)
    f:SetFrameStrata(selected and "HIGH" or "MEDIUM")
    local hasQuest = nameplates.isQuestUnit(unitToken)
    f.showName = nameplates.shouldShowName(unitToken)
    f.questIcon:SetShown(hasQuest)
    f.name:SetShown(f.showName or hasQuest)
    nameplates.applyGuild(f, unitToken)
    nameplates.applyMusicIcon(f, unitToken)
    updateMark(f, unitToken)
    updateElite(f, unitToken)
    refreshBar(f, unitToken)
    return applyPlateVisibility(f, unitToken)
end

local function showPlate(unitToken, np, secure)
    -- The native driver acquires UnitFrame during NAME_PLATE_UNIT_ADDED.
    -- Our event handler can run before that setup has finished.
    if not np or not np.UnitFrame then return false end
    local forbidden = np:IsForbidden() or np.UnitFrame:IsForbidden()
    if forbidden then
        -- Forbidden plates (players/pets in PvP and party instances) can only
        -- be styled from the secure driver hook, never from addon callbacks.
        if not secure or not issecure or not issecure() then return false end
    end

    local f = active[unitToken]
    if not f then
        f = nameplates.acquire()
        active[unitToken] = f
    elseif f.unitFrame ~= np.UnitFrame then
        nameplates.unlockUnitFrame(f.unitFrame, f)
    end
    if f.unitFrame ~= np.UnitFrame or f.secureForbidden ~= forbidden then
        f.secureForbidden = forbidden
        f.ufLockDecided = nil
        f.nativeHealth = nil
        f.nativeCast = nil
        f.nativeHealthFull = nil
    end

    f:SetParent(np) -- inherit np's alpha so occlusion applies automatically
    -- UnitFrame is pooled independently and can move to another nameplate.
    f:ClearAllPoints()
    f:SetPoint("CENTER", np, "CENTER")
    f.unitFrame = np.UnitFrame
    f.name:SetFont(nameplates.currentFont())
    if not refreshPlate(f, unitToken) then return false end
    f:Show()
    f.unitToken = unitToken
    return true
end

local function refreshAll()
    for unitToken, f in pairs(active) do
        refreshPlate(f, unitToken)
    end
end

local function attachVisiblePlates()
    for _, np in pairs(C_NamePlate.GetNamePlates()) do
        if not np:IsForbidden() then
            ---@diagnostic disable-next-line: undefined-field
            local unit = np.UnitFrame and not np.UnitFrame:IsForbidden() and np.UnitFrame.unit
            if unit and not isSecret(unit) and not active[unit] then showPlate(unit, np) end
        end
    end
end

local function refreshInteractionState(refreshTargetPower)
    for unitToken, f in pairs(active) do
        local selected = isSelected(unitToken)
        local plateType = getLayoutType(unitToken)
        local selectionChanged = selected ~= f.isSelected

        if plateType ~= f.plateType or (selectionChanged and (f.nativeHealth or f.nativeCast)) then
            refreshPlate(f, unitToken)
        else
            if selectionChanged then
                f.isSelected = selected
                f:SetScale(selected and 1.0 or DIMMED_SCALE)
                f:SetFrameStrata(selected and "HIGH" or "MEDIUM")
                updateAlpha(f, unitToken)
                nameplates.applyName(f, unitToken, plateType)
                if plateType ~= nameplates.PlateType.Full then
                    updateRoleIcon(f, unitToken)
                end
            end
            -- Hard target changes can leave both plates soft-selected and full.
            if (selectionChanged or refreshTargetPower) and f.bar:IsShown() then
                nameplates.updatePower(f, unitToken)
            end

            local showName = nameplates.shouldShowName(unitToken)
            if showName ~= f.showName then
                f.showName = showName
                f.name:SetShown(showName or f.questIcon:IsShown())
                updateElite(f, unitToken)
                if showName and plateType == nameplates.PlateType.NameOnly then
                    nameplates.applyName(f, unitToken, plateType)
                    nameplates.applyGuild(f, unitToken)
                elseif not showName then
                    f.guild:Hide()
                end
            end
        end
    end
end

local function getTargetPlate()
    local np = C_NamePlate.GetNamePlateForUnit("target")
    if not np or np:IsForbidden() then return end
    ---@diagnostic disable-next-line: undefined-field
    local uf = np.UnitFrame
    if not uf or uf:IsForbidden() then return end
    local unitToken = uf.unit
    if isSecret(unitToken) or type(unitToken) ~= "string" then return end
    local f = active[unitToken]
    if f and f:GetParent() == np and f.unitFrame == uf then return f, unitToken end
end

local function saveCVars(names)
    local values = {}
    for _, name in ipairs(names) do values[name] = GetCVar(name) end
    return values
end

local function restoreCVars(values)
    if not values then return end
    for name, value in pairs(values) do SetCVar(name, value) end
end

local function restoreFriendlyVisibility()
    restoreCVars(savedFriendlyStyleCVars)
    restoreCVars(savedFriendlyCVars)
    savedFriendlyStyleCVars = nil
    savedFriendlyCVars = nil
end

local function applyFriendlyVisibility()
    local inInstance, instanceType = IsInInstance()
    -- Friendly plates in these instances are forbidden; the secure driver hook
    -- installs our overlay on them directly (see OnNamePlateAdded). Keep
    -- Blizzard creating them name-only so plates that hook misses (e.g. this
    -- module enabled mid-instance) still show a name instead of a health bar.
    local useNameOnlyFallback = inInstance and (instanceType == "pvp" or instanceType == "party")
    if useNameOnlyFallback then
        savedFriendlyStyleCVars = savedFriendlyStyleCVars or saveCVars(friendlyStyleCVars)
        for name in pairs(savedFriendlyStyleCVars) do SetCVar(name, 1) end
    elseif savedFriendlyStyleCVars then
        restoreCVars(savedFriendlyStyleCVars)
        savedFriendlyStyleCVars = nil
    end

    local instanced = nameplates.isInInstance()
    local showNativeNames = useNameOnlyFallback and GetCVar(FRIENDLY_NAME_ONLY_CVAR) == "1"
    SetCVar("nameplateShowFriendlyPlayers", (not instanced or showNativeNames) and 1 or 0)
    SetCVar("nameplateShowFriendlyNPCs", instanced and 0 or 1)
    local nativeFriends = showNativeNames and GetCVar("nameplateShowFriendlyPlayers") == "1"
    SetCVar("UnitNameFriendlyPlayerName", (instanced and not nativeFriends) and 1 or 0)
end

--#endregion

--#region ── Module lifecycle ─────────────────────────────────────────────────

function nameplates:OnEnable()
    if not addon.db.profile.nameplates.enabled then
        self:Disable()
        return
    end

    SetCVar("nameplateSelectedScale", 1.0)
    SetCVar("nameplateOccludedAlphaMult", addon.db.profile.nameplates.occludedAlpha)
    savedFriendlyCVars = saveCVars(friendlyCVars)
    applyFriendlyVisibility()
    -- The native driver can run before or after our AceEvent listener. Its
    -- post-hook is the point at which the pooled UnitFrame is fully assigned.
    if not self._nativePlateHookInstalled and NamePlateDriverFrame
        and type(NamePlateDriverFrame.OnNamePlateAdded) == "function" then
        self._nativePlateHookInstalled = true
        hooksecurefunc(NamePlateDriverFrame, "OnNamePlateAdded", function(_, unitToken)
            if not nameplates:IsEnabled() then return end
            pendingAdds[unitToken] = nil
            -- This hook runs in the driver's secure context, so issecure() is
            -- true here and forbidden plates can be returned and styled.
            -- From addon callbacks (events, timers) they cannot, which is why
            -- install for forbidden plates happens only in this hook.
            local secure = issecure and issecure() or false
            local np = C_NamePlate.GetNamePlateForUnit(unitToken, secure)
            if np then showPlate(unitToken, np, secure) end
        end)
    end
    if not nameplates._trpCallbackRegistered then
        nameplates._trpCallbackRegistered = true
        addon.TRPUtils.registerDataUpdatedCallback(function()
            if nameplates:IsEnabled() then refreshAll() end
        end)
    end
    if not nameplates._musicianCallbackRegistered then
        nameplates._musicianCallbackRegistered = true
        self:RegisterMessage("MusicianSongPlay", function() if nameplates:IsEnabled() then refreshAll() end end)
        self:RegisterMessage("MusicianSongStop", function() if nameplates:IsEnabled() then refreshAll() end end)
    end
    self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnEnteringWorld")
    self:RegisterEvent("PLAYER_LOGOUT", restoreFriendlyVisibility)
    self:RegisterEvent("NAME_PLATE_UNIT_ADDED", "OnUnitAdded")
    self:RegisterEvent("NAME_PLATE_UNIT_REMOVED", "OnUnitRemoved")
    self:RegisterEvent("PLAYER_TARGET_CHANGED", "OnTargetDisplayChanged")
    self:RegisterEvent("UPDATE_MOUSEOVER_UNIT", "OnInteractionChanged")
    self:RegisterEvent("PLAYER_SOFT_FRIEND_CHANGED", "OnInteractionChanged")
    self:RegisterEvent("PLAYER_SOFT_ENEMY_CHANGED", "OnInteractionChanged")
    self:RegisterEvent("PLAYER_SOFT_INTERACT_CHANGED", "OnInteractionChanged")
    self:RegisterEvent("RAID_TARGET_UPDATE", "OnRaidTargetUpdate")
    self:RegisterEvent("QUEST_LOG_UPDATE", "OnQuestLogUpdate")
    self:RegisterEvent("UNIT_HEALTH", "OnUnitHealth")
    self:RegisterEvent("UNIT_ABSORB_AMOUNT_CHANGED", "OnUnitHealth")
    self:RegisterEvent("UNIT_NAME_UPDATE", "OnNameUpdate")
    self:RegisterEvent("PLAYER_GUILD_UPDATE", "OnNameUpdate")
    self:RegisterEvent("UNIT_FACTION", "OnFactionChanged")
    for _, event in ipairs(visibilityEvents) do
        if addon.Utils.EventExists(event) then
            self:RegisterEvent(event, "OnUnitStateChanged")
        end
    end
    self:RegisterEvent("PLAYER_REGEN_DISABLED", "OnCombatChanged")
    self:RegisterEvent("PLAYER_REGEN_ENABLED", "OnCombatChanged")
    self:RegisterEvent("UNIT_SPELLCAST_START", "OnCastStart")
    self:RegisterEvent("UNIT_SPELLCAST_STOP", "OnCastStop")
    self:RegisterEvent("UNIT_SPELLCAST_FAILED", "OnCastStop")
    self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED", "OnCastStop")
    self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START", "OnCastStart")
    self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP", "OnCastStop")
    self:RegisterEvent("UNIT_SPELLCAST_DELAYED", "OnCastStart")
    self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_UPDATE", "OnCastStart")
    for event, handler in pairs(empowerEvents) do
        if addon.Utils.EventExists(event) then self:RegisterEvent(event, handler) end
    end
    self:RegisterEvent("UNIT_CLASSIFICATION_CHANGED", "OnClassificationChanged")
    self:RegisterEvent("GROUP_ROSTER_UPDATE", function() nameplates.rebuildPartyGUIDs() end)
    nameplates.rebuildPartyGUIDs()
    self:RegisterEvent("UNIT_AURA", "OnUnitAura")
    if addon.Utils.EventExists("ADDON_RESTRICTION_STATE_CHANGED") then
        self:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED", "OnRestrictionsChanged")
    end
    self:RegisterEvent("UNIT_TARGET", "OnUnitEngagement")
    self:RegisterEvent("UNIT_THREAT_SITUATION_UPDATE", "OnUnitEngagement")
    if addon.Utils.EventExists("UNIT_THREAT_LIST_UPDATE") then
        self:RegisterEvent("UNIT_THREAT_LIST_UPDATE", "OnUnitEngagement")
    end
    self:RegisterEvent("UNIT_POWER_FREQUENT", "OnPlayerPower")
    self:RegisterEvent("UNIT_DISPLAYPOWER", "OnPlayerPower")
    self:RegisterEvent("UNIT_MAXPOWER", "OnPlayerPower")
    self:RegisterEvent("PLAYER_TALENT_UPDATE", "OnPlayerPower")
    if PLAYER_CLASS == "DRUID" then
        addon.Utils.RegisterEventIfValid(self, "UPDATE_SHAPESHIFT_FORM", "OnTargetDisplayChanged")
    end
    if playerUsesComboPoints and addon.Utils.IsFlavor("forever") then
        addon.Utils.RegisterEventIfValid(self, "COMBO_TARGET_CHANGED", "OnPlayerPower")
    end
    if playerIsDK then
        self:RegisterEvent("RUNE_POWER_UPDATE", "OnPlayerPower")
    end

    attachVisiblePlates()
end

function nameplates:OnEnteringWorld()
    applyFriendlyVisibility()
    refreshAll()
    attachVisiblePlates()
end

function nameplates:OnUnitAdded(_, unitToken)
    pendingAdds[unitToken] = nil
    local np = C_NamePlate.GetNamePlateForUnit(unitToken)
    if not np or np:IsForbidden() then return end

    local f = active[unitToken]
    if self._nativePlateHookInstalled and f and f:GetParent() == np
        and f.unitFrame == np.UnitFrame then return end

    -- Always defer the event fallback: a non-nil UnitFrame can still be the
    -- previous pooled frame until Blizzard's own listener has run.
    local pending = {}
    pendingAdds[unitToken] = pending
    C_Timer.After(0, function()
        if pendingAdds[unitToken] ~= pending then return end
        pendingAdds[unitToken] = nil
        if nameplates:IsEnabled() and C_NamePlate.GetNamePlateForUnit(unitToken) == np then
            showPlate(unitToken, np)
        end
    end)
end

function nameplates:OnUnitRemoved(_, unitToken)
    pendingAdds[unitToken] = nil
    hidePlate(unitToken)
end

function nameplates:OnInteractionChanged()
    refreshInteractionState()
end

function nameplates:OnTargetDisplayChanged()
    if targetRefreshTimer then return end
    -- Target and form changes can fire before the plate and power data settle.
    targetRefreshTimer = C_Timer.NewTimer(0, function()
        targetRefreshTimer = nil
        refreshInteractionState(true)
        local f, unitToken = getTargetPlate()
        if f and f.auras and not f.nativeHealth and UnitCanAttack("player", unitToken) then
            nameplates.refreshAuras(f, unitToken, true)
            nameplates.refreshCC(f, unitToken, true)
        end
    end)
end

function nameplates:OnCombatChanged(event)
    inCombat = (event == "PLAYER_REGEN_DISABLED")
    nameplates.inCombat = inCombat

    if addon.db.profile.nameplates.disableSoftTargetFriendInCombat then
        if inCombat then
            nameplates._softTargetFriendSaved = GetCVar('SoftTargetFriend')
            SetCVar('SoftTargetFriend', 0)
        elseif nameplates._softTargetFriendSaved then
            SetCVar('SoftTargetFriend', nameplates._softTargetFriendSaved)
            nameplates._softTargetFriendSaved = nil
        end
    end

    refreshAll()
end

function nameplates:OnRaidTargetUpdate()
    for unitToken, f in pairs(active) do
        if updateMark(f, unitToken) and f.plateType == nameplates.PlateType.NameOnly then
            layoutPlateIcons(f)
        end
    end
end

function nameplates:OnQuestLogUpdate()
    nameplates.wipeQuestCache()
    -- Instead of a full refresh, just update quest-related visuals.
    for unitToken, f in pairs(active) do
        local hasQuest = nameplates.isQuestUnit(unitToken)
        f.questIcon:SetShown(hasQuest)
        f.name:SetShown(nameplates.shouldShowName(unitToken) or hasQuest)
    end
end

function nameplates:OnUnitHealth(_, unitToken)
    local f = active[unitToken]
    if not f or not f.bar:IsShown() then return end
    if f.secureForbidden then
        -- Bar fill only; the native-health decision is frozen at install.
        updateHealth(f, unitToken)
    elseif not updateHealth(f, unitToken) then
        f.nativeHealth = true
        f.nativeCast = nil
        f.bar:Hide()
        nameplates.hideCast(f)
        applyPlateVisibility(f, unitToken)
    end
end

function nameplates:OnClassificationChanged(_, unitToken)
    local f = active[unitToken]
    if f then refreshPlate(f, unitToken) end
end

function nameplates:OnRestrictionsChanged()
    -- This event fires before an activating restriction is enforced. Wait
    -- until dispatch completes before checking which plates can be styled.
    C_Timer.After(0, function()
        if not nameplates:IsEnabled() then return end
        refreshAll()
        attachVisiblePlates()
    end)
end

function nameplates:OnUnitAura(_, unitToken)
    if isSecret(unitToken) then return end
    local f = active[unitToken]
    if not f then return end
    -- Combat/threat can arrive alongside an aura event, but layout never
    -- depends on enumerating a unit's potentially restricted aura data.
    if getLayoutType(unitToken) ~= f.plateType then
        refreshPlate(f, unitToken)
    elseif f.auras and UnitCanAttack("player", unitToken) then
        nameplates.refreshAuras(f, unitToken)
        nameplates.refreshCC(f, unitToken)
    end
end

-- Target and threat-list changes also cover a crowd-controlled enemy joining
-- the fight without changing the player's current target.
function nameplates:OnUnitEngagement(_, unitToken)
    if not inCombat then return end
    local f = active[unitToken]
    if not f then return end

    local plateType = getLayoutType(unitToken)
    if plateType ~= f.plateType then
        refreshPlate(f, unitToken)
    elseif plateType == nameplates.PlateType.Full and not f.nativeHealth then
        updateBarColor(f, unitToken)
    end
end

function nameplates:OnCastStart(_, unitToken)
    local f = active[unitToken]
    if f and f.bar:IsShown() then
        local nativeCast = nameplates.updateCast(f, unitToken, true)
        -- Securely installed plates keep the cast decision frozen at install.
        if not f.secureForbidden and nativeCast ~= f.nativeCast then
            f.nativeCast = nativeCast
            applyPlateVisibility(f, unitToken)
        end
    end
end

function nameplates:OnCastStop(_, unitToken)
    local f = active[unitToken]
    if not f or not f.cast then return end
    nameplates.hideCast(f)
    if f.nativeCast and not f.secureForbidden then
        f.nativeCast = nil
        applyPlateVisibility(f, unitToken)
    end
end

function nameplates:OnPlayerPower(event, unit)
    if event == "UNIT_POWER_FREQUENT" or event == "UNIT_DISPLAYPOWER" or event == "UNIT_MAXPOWER" then
        if isSecret(unit) or unit ~= "player" then return end
    end
    local f, unitToken = getTargetPlate()
    if f and f.bar:IsShown() then nameplates.updatePower(f, unitToken) end
end

function nameplates:OnUnitStateChanged(_, unitToken)
    local f = active[unitToken]
    if f then
        refreshPlate(f, unitToken)
    end
end

function nameplates:OnNameUpdate(event, unitToken)
    self:OnUnitStateChanged(event, unitToken)
end

function nameplates:OnFactionChanged(_, unitToken)
    -- Hostility can change as a hidden enemy becomes targetable. Recompute
    -- layout and visibility as well as the name's faction color.
    self:OnUnitStateChanged(nil, unitToken)
end

function nameplates:OnDisable()
    SetCVar("nameplateSelectedScale", 1.2)
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    self:UnregisterEvent("PLAYER_LOGOUT")
    self:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
    self:UnregisterEvent("NAME_PLATE_UNIT_REMOVED")
    self:UnregisterEvent("PLAYER_TARGET_CHANGED")
    self:UnregisterEvent("UPDATE_MOUSEOVER_UNIT")
    self:UnregisterEvent("PLAYER_SOFT_FRIEND_CHANGED")
    self:UnregisterEvent("PLAYER_SOFT_ENEMY_CHANGED")
    self:UnregisterEvent("PLAYER_SOFT_INTERACT_CHANGED")
    self:UnregisterEvent("RAID_TARGET_UPDATE")
    self:UnregisterEvent("QUEST_LOG_UPDATE")
    self:UnregisterEvent("UNIT_HEALTH")
    self:UnregisterEvent("UNIT_ABSORB_AMOUNT_CHANGED")
    self:UnregisterEvent("UNIT_NAME_UPDATE")
    self:UnregisterEvent("PLAYER_GUILD_UPDATE")
    self:UnregisterEvent("UNIT_FACTION")
    for _, event in ipairs(visibilityEvents) do
        self:UnregisterEvent(event)
    end
    wipe(pendingAdds)
    if targetRefreshTimer then
        targetRefreshTimer:Cancel()
        targetRefreshTimer = nil
    end
    self:UnregisterEvent("PLAYER_REGEN_DISABLED")
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    self:UnregisterEvent("UNIT_SPELLCAST_START")
    self:UnregisterEvent("UNIT_SPELLCAST_STOP")
    self:UnregisterEvent("UNIT_SPELLCAST_FAILED")
    self:UnregisterEvent("UNIT_SPELLCAST_INTERRUPTED")
    self:UnregisterEvent("UNIT_SPELLCAST_CHANNEL_START")
    self:UnregisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
    self:UnregisterEvent("UNIT_SPELLCAST_DELAYED")
    self:UnregisterEvent("UNIT_SPELLCAST_CHANNEL_UPDATE")
    for event in pairs(empowerEvents) do self:UnregisterEvent(event) end
    self:UnregisterEvent("UNIT_CLASSIFICATION_CHANGED")
    self:UnregisterEvent("GROUP_ROSTER_UPDATE")
    self:UnregisterEvent("UNIT_AURA")
    self:UnregisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
    self:UnregisterEvent("UNIT_TARGET")
    self:UnregisterEvent("UNIT_THREAT_SITUATION_UPDATE")
    self:UnregisterEvent("UNIT_THREAT_LIST_UPDATE")
    self:UnregisterEvent("UNIT_POWER_FREQUENT")
    self:UnregisterEvent("UNIT_DISPLAYPOWER")
    self:UnregisterEvent("UNIT_MAXPOWER")
    self:UnregisterEvent("PLAYER_TALENT_UPDATE")
    self:UnregisterEvent("UPDATE_SHAPESHIFT_FORM")
    self:UnregisterEvent("COMBO_TARGET_CHANGED")
    if playerIsDK then self:UnregisterEvent("RUNE_POWER_UPDATE") end

    for _, f in pairs(active) do
        nameplates.unlockUnitFrame(f.unitFrame, f)
        f.unitFrame = nil
        nameplates.release(f)
    end
    wipe(active)
    restoreFriendlyVisibility()
    nameplates.wipeQuestCache()
end

--#endregion

--#region ── Debug ────────────────────────────────────────────────────────────

local debugFrame

function nameplates.debugShow()
    if debugFrame then nameplates.debugHide() end

    debugFrame = nameplates.acquire()
    debugFrame:SetScale(1.0)
    debugFrame:SetAlpha(1.0)
    debugFrame:SetPoint("CENTER", UIParent, "CENTER")
    debugFrame:Show()

    debugFrame.name:SetFont(nameplates.currentFont())
    debugFrame.name:SetText("Rare Elite Dragon")
    debugFrame.name:Show()
    debugFrame.guild:SetText("<Dragon Guild>")
    debugFrame.guild:Show()
    debugFrame.questIcon:Show()

    debugFrame.bar:Show()
    nameplates.setHealthBarColor(debugFrame, 0.9, 0.1, 0.1)
    debugFrame.bar.fill:SetMinMaxValues(0, 100)
    debugFrame.bar.fill:SetValue(65)
    nameplates.applyLayout(debugFrame, nameplates.PlateType.Full)
    nameplates.ensureCombatFrames(debugFrame)

    SetRaidTargetIconTexture(debugFrame.mark, 8)
    debugFrame.mark:Show()

    addon.UnitFrameIdentity.SetClassificationIcon(debugFrame.elite, "elite")

    local PIP_W, PIP_GAP, PIP_MAX = nameplates.PIP_W, nameplates.PIP_GAP, nameplates.PIP_MAX
    local maxPower, current = 5, 3
    debugFrame.power:SetWidth(maxPower * PIP_W + (maxPower - 1) * PIP_GAP)
    for i = 1, PIP_MAX do
        local pip = debugFrame.power.pips[i]
        if i <= maxPower then
            pip:Show()
            if i <= current then
                pip.tex:Show()
                pip.tex:SetVertexColor(1, 0.5, 0, 1)
            else
                pip.tex:Hide()
            end
        else
            pip:Hide()
        end
    end
    debugFrame.power:Show()

    debugFrame.cast.fill:SetStatusBarColor(0.9, 0.6, 0.1) -- interruptible cast colour
    debugFrame.cast.fill:SetMinMaxValues(0, 100)
    debugFrame.cast.fill:SetValue(60)
    debugFrame.cast.spellName:SetFont(nameplates.currentCastFont())
    debugFrame.cast.spellName:SetText("Pyroblast")
    debugFrame.cast.spellName:Show()
    debugFrame.cast.shield:SetAlpha(0)
    debugFrame.cast:Show()
end

function nameplates.debugHide()
    if not debugFrame then return end
    nameplates.release(debugFrame)
    debugFrame = nil
end

--#endregion
