local addon_name = ...

---@class CouchMode: AceAddon
local addon = LibStub('AceAddon-3.0'):GetAddon(addon_name)

---@class NameplatesModule: AceModule
local nameplates = addon:GetModule('Nameplates')
local Animations = addon.Animations
local isSecret = addon.Utils.IsSecretValue
local isTapDenied = addon.Utils.IsUnitTapDenied
local setNameText = addon.Utils.SetUnitNameText

--#region ── Name colors ──────────────────────────────────────────────────────

local COLOR_END = "|r"
local titleColorCache

local hexColor = addon.Utils.hexColor

local function titleColor()
    if not titleColorCache then
        local c = FACTION_BAR_COLORS[4]
        titleColorCache = c and hexColor(c.r, c.g, c.b) or "|cFFFFD200"
    end
    return titleColorCache
end

nameplates.getPlayerClassColor = addon.Utils.GetUnitClassColor

local function nameColor(unit)
    if UnitIsPlayer(unit) then
        local r, g, b = addon.TRPUtils.getRPColor(unit)
        if r then return hexColor(r, g, b) end
        local _, class = UnitClass(unit)
        local c = not isSecret(class) and class and RAID_CLASS_COLORS[class]
        if c then return hexColor(c.r, c.g, c.b) end
    end
    local reaction = UnitReaction(unit, "player")
    local c = not isSecret(reaction) and reaction and FACTION_BAR_COLORS[reaction]
    return c and hexColor(c.r, c.g, c.b) or "|cFFFFFFFF"
end

--#endregion

--#region ── Quest detection ──────────────────────────────────────────────────
local subtitleCache = {}
local subtitleCacheCount = 0
local SUBTITLE_CACHE_MAX = 256

function nameplates.isQuestUnit(unit)
    if nameplates.isInInstance() then return false end
    return addon.QuestUtils.isQuestUnit(unit)
end

function nameplates.wipeQuestCache()
    addon.QuestUtils.wipeCache()
    wipe(subtitleCache)
    subtitleCacheCount = 0
end

local partyGUIDs = {}

function nameplates.rebuildPartyGUIDs()
    wipe(partyGUIDs)
    local n = GetNumGroupMembers()
    local isRaid = IsInRaid()
    for i = 1, n do
        local unit = isRaid and ("raid" .. i) or ("party" .. i)
        local guid = UnitGUID(unit)
        if not isSecret(guid) and guid then partyGUIDs[guid] = true end
    end
end

function nameplates.shouldShowName(unit)
    if nameplates.isInInstance() then return true end
    if addon.db.profile.nameplates.alwaysShowParty then
        local guid = UnitGUID(unit)
        if not isSecret(guid) and guid and partyGUIDs[guid] then return true end
    end
    local showPlayers = addon.db.profile.nameplates.alwaysShowPlayers
    if showPlayers == 'always' and UnitIsPlayer(unit) then return true end
    if showPlayers == 'cities' and UnitIsPlayer(unit) and nameplates.isInCity() then return true end
    if addon.db.profile.nameplates.alwaysShowImportant then
        local class = UnitClassification(unit)
        if class == "rare" or class == "rareelite" or class == "worldboss" then return true end
    end
    local isSameUnit = nameplates.isSameUnit
    if isSameUnit(unit, "target") then return true end
    if isSameUnit(unit, "softtarget") then return true end
    if isSameUnit(unit, "mouseover") then return true end
    if not nameplates.inCombat and isSameUnit(unit, "softfriend") then return true end
    if isSameUnit(unit, "softenemy") then return true end
    if isSameUnit(unit, "softinteract") then return true end
    if UnitIsQuestBoss(unit) then return true end
    return false
end

--#endregion

--#region ── Name & guild display ─────────────────────────────────────────────

local getZonePVPInfo = C_PvP and C_PvP.GetZonePVPInfo

function nameplates.isInCity()
    if not getZonePVPInfo then return false end

    local pvpType = getZonePVPInfo()
    return pvpType == "sanctuary" or pvpType == "friendly"
end

function nameplates.isInInstance()
    return addon.Utils.IsInInstance()
end

function nameplates.buildNameFrame(f, overlay)
    local currentFont, fontSize, fontFlag = nameplates.currentFont()
    f.name = overlay:CreateFontString(nil, "OVERLAY")
    f.name:SetFont(currentFont, fontSize, fontFlag)
    f.name:SetWordWrap(false)
    f.name:SetPoint("BOTTOM", f, "TOP", 0, 0)
    f.name:SetJustifyH("CENTER")

    f.questIcon = overlay:CreateTexture(nil, "OVERLAY")
    f.questIcon:SetSize(fontSize + 4, fontSize + 4)
    f.questIcon:SetAtlas("QuestNormal")
    f.questIcon:SetPoint("RIGHT", f.name, "LEFT", -4, 1)
    f.questIcon:Hide()

    if addon.db.profile.nameplates.shadowEnabled then
        addon.Utils.apply_font_shadow(f.name)
    end

    f.guild = overlay:CreateFontString(nil, "OVERLAY")
    f.guild:SetFont(nameplates.currentGuildFont())
    f.guild:SetWidth(nameplates.BAR_W * 2)
    f.guild:SetWordWrap(true)
    f.guild:SetMaxLines(2)
    f.guild:SetPoint("TOP", f.name, "BOTTOM", 0, -1)
    f.guild:SetJustifyH("CENTER")
    f.guild:Hide()
    if addon.db.profile.nameplates.shadowEnabled then
        addon.Utils.apply_font_shadow(f.guild)
    end

    f.musicIcon = overlay:CreateTexture(nil, "OVERLAY")
    f.musicIcon:SetSize(fontSize + 2, fontSize + 2)
    f.musicIcon:SetTexture("Interface/AddOns/Musician/ui/textures/unmuted.blp")
    f.musicIcon:SetPoint("BOTTOM", f.name, "TOP", 0, 4)
    f.musicIcon:Hide()
end

local function isInstancedPlayer(unit)
    return UnitIsPlayer(unit) and nameplates.isInInstance()
end

function nameplates.applyName(f, unit, plateType)
    local PlateType = nameplates.PlateType
    local nameStr, surname = UnitName(unit)
    if type(nameStr) ~= "string" then nameStr, surname = "", nil end

    if plateType == PlateType.Full then
        local classification = UnitClassification(unit)
        local isRare = not isSecret(classification) and (classification == "rare" or classification == "rareelite")
        if isTapDenied(unit) then
            f.name:SetVertexColor(0.5, 0.5, 0.5)
        elseif nameplates.isSelected(unit) then
            f.name:SetVertexColor(0.5, 0.8, 1.0)
        elseif isRare then
            f.name:SetVertexColor(1, 0.82, 0)
        else
            f.name:SetVertexColor(1, 1, 1)
        end
        setNameText(f.name, nameStr, surname)
        return
    end

    -- A display name can be usable even when title and identity lookups are restricted.
    local pvpName = UnitIsPlayer(unit) and UnitPVPName(unit)
    if isSecret(nameStr) or isSecret(pvpName) then
        local color = UnitIsPlayer(unit) and nameplates.getPlayerClassColor(unit)
        if color then
            f.name:SetVertexColor(color.r, color.g, color.b)
        else
            f.name:SetVertexColor(UnitSelectionColor(unit))
        end
        -- The widget can display a restricted title/name without Lua parsing it.
        if isSecret(pvpName) or (type(pvpName) == "string" and pvpName ~= "") then
            setNameText(f.name, pvpName)
        else
            setNameText(f.name, nameStr, surname)
        end
        return
    end

    -- NameOnly: class/faction colors with PvP title support
    local text
    if UnitIsPlayer(unit) then
        local rpFullName = addon.TRPUtils.getRPFullName(unit)
        if rpFullName and rpFullName ~= "" and rpFullName ~= nameStr then
            local nc = nameColor(unit)
            local rpTitle = addon.TRPUtils.getRPTitle(unit)
            if rpTitle then
                text = titleColor() .. rpTitle .. " " .. COLOR_END .. nc .. rpFullName .. COLOR_END
            else
                text = nc .. rpFullName .. COLOR_END
            end
        else
            local preTitle, characterName, postTitle = addon.Utils.GetPlayerNameParts(unit)
            local nc = nameColor(unit)
            text = titleColor() .. preTitle .. COLOR_END
                .. nc .. characterName .. COLOR_END
                .. titleColor() .. postTitle .. COLOR_END
        end
    else
        local color = addon.Utils.GetUnitNameColor(unit)
        text = hexColor(color.r, color.g, color.b) .. nameStr .. COLOR_END
    end

    f.name:SetVertexColor(1, 1, 1)
    setNameText(f.name, text)
end

local function getSubtitle(unitToken)
    if UnitIsPlayer(unitToken) then
        return GetGuildInfo(unitToken), true
    end
    if nameplates.isInInstance() then return nil, false end

    local guid = UnitGUID(unitToken)
    if isSecret(guid) then guid = nil end
    if guid and subtitleCache[guid] then
        local data = subtitleCache[guid]
        return data.text, data.isGuild
    end

    local subtitle, isGuild
    local tooltipData = C_TooltipInfo.GetUnit(unitToken) -- Expensive call
    if tooltipData and tooltipData.lines and tooltipData.lines[2] then
        local text = tooltipData.lines[2].leftText
        if not isSecret(text) and text and text ~= "" and not text:match("^Level %d") then
            subtitle = text
            isGuild = false
        end
    end

    if guid then
        if subtitleCacheCount >= SUBTITLE_CACHE_MAX then
            wipe(subtitleCache)
            subtitleCacheCount = 0
        end
        subtitleCache[guid] = { text = subtitle, isGuild = isGuild }
        subtitleCacheCount = subtitleCacheCount + 1
    end
    return subtitle, isGuild
end

function nameplates.applyMusicIcon(f, unit)
    f.musicIcon:SetShown(not isInstancedPlayer(unit) and addon.TRPUtils.isPlayingMusic(unit))
end

function nameplates.applyGuild(f, unitToken)
    local showName = nameplates.shouldShowName(unitToken)
    if not showName then
        f.guild:Hide()
        return
    end

    local subtitle, isGuild
    if UnitIsPlayer(unitToken) then
        subtitle = addon.TRPUtils.getRPFullTitle(unitToken)
        if not subtitle then
            subtitle, isGuild = getSubtitle(unitToken)
        end
    else
        subtitle = getSubtitle(unitToken)
    end

    if isSecret(subtitle) or (type(subtitle) == "string" and subtitle ~= "") then
        local gc = ChatTypeInfo["GUILD"]
        local ownGuild = isGuild and addon.Utils.IsUnitInPlayerGuild(unitToken)
        if not isSecret(ownGuild) and ownGuild then
            f.guild:SetVertexColor(1, 0.82, 0)
        else
            f.guild:SetVertexColor(gc.r, gc.g, gc.b)
        end
        setNameText(f.guild, subtitle)
        f.guild:Show()
    else
        f.guild:Hide()
    end
end

--#endregion

--#region ── Layout ───────────────────────────────────────────────────────────

local LAYOUT_TRANSITION = 0.2

function nameplates.applyLayout(f, plateType)
    if f.layoutTween then
        f.layoutTween:Cancel()
        f.layoutTween = nil
    end
    local PlateType = nameplates.PlateType
    f.name:ClearAllPoints()
    f.bar:ClearAllPoints()

    local font, fontSize, fontFlag = nameplates.currentFont()
    local fromSize = select(2, f.name:GetFont()) or fontSize

    f.mark:ClearAllPoints()
    f.elite:ClearAllPoints()
    if plateType == PlateType.Full then
        f.bar:SetPoint("CENTER", f, "CENTER")
        f.name:SetPoint("BOTTOMLEFT", f.bar, "TOPLEFT", 2, -6)
        f.name:SetJustifyH("LEFT")
        f.name:SetWidth(nameplates.BAR_W - 10)
        f.questIcon:SetPoint("RIGHT", f.name, "LEFT", 4, -6)
        f.elite:SetPoint("LEFT", f.name, "RIGHT", -4, -6)
        f.mark:SetPoint("BOTTOM", f.bar, "TOP", 0, -6)
        f.guild:Hide()
    else -- PlateType.NameOnly
        f.bar:SetPoint("TOP", f.guild, "BOTTOM", 0, -2)
        f.name:SetPoint("BOTTOM", f, "TOP")
        f.name:SetJustifyH("CENTER")
        f.name:SetWidth(0)
        f.questIcon:SetPoint("RIGHT", f.name, "LEFT", -4, 1)
        f.elite:SetPoint("RIGHT", f.name, "LEFT", -4, 1)
        f.mark:SetPoint("BOTTOM", f.name, "TOP", 0, 2)
    end

    local toSize = (plateType == PlateType.Full) and (fontSize - 6) or fontSize
    if fromSize == toSize then
        f.name:SetFont(font, toSize, fontFlag)
        return
    end

    local tween
    tween = Animations.Progress(f, LAYOUT_TRANSITION, Animations.Smoothstep, function(pct)
        f.name:SetFont(font, fromSize + (toSize - fromSize) * pct, fontFlag)
    end, function()
        if f.layoutTween == tween then f.layoutTween = nil end
    end)
    f.layoutTween = tween
end

--#endregion
