local addonName = ...

local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local isSecret = addon.Utils.IsSecretValue

local AURA_SIZE = 19
local AURA_GAP = 3
local AURAS_PER_ROW = 4
local AURA_WIDTH = AURA_SIZE * AURAS_PER_ROW + AURA_GAP * (AURAS_PER_ROW - 1)
local NATIVE_DEBUFF_FILTERS = {
    'HARMFUL|RAID', 'HARMFUL|CROWD_CONTROL|!RAID', 'HARMFUL|RAID_IN_COMBAT|!RAID|!CROWD_CONTROL',
}
local PARTY_DEBUFF_PRIORITIES = {
    { isBossOrRoleAura = true },
    { isBossOrRoleAura = false, isPriorityAura = true },
    { isBossOrRoleAura = false, isPriorityAura = false },
}

local function partyDebuffGroups(filters)
    local groups = {}
    -- Blizzard's party frames rank boss and role effects first, then priority
    -- debuffs, then other raid debuffs and ordinary effects. Keep the existing
    -- filter groups inside each priority so dispel cues still identify raid auras.
    for _, priority in ipairs(PARTY_DEBUFF_PRIORITIES) do
        for _, filter in ipairs(filters) do
            if filter ~= 'HARMFUL|RAID' then
                groups[#groups + 1] = { filter = filter, candidates = priority }
            elseif not priority.isPriorityAura then
                local candidates = { isBossOrRoleAura = priority.isBossOrRoleAura }
                groups[#groups + 1] = { filter = filter, candidates = candidates }
            end
        end
    end
    return groups
end

local function showAuraTooltip(icon)
    local owner = icon:GetParent()
    if owner.preview then
        if not icon.previewSpellID then return end
        GameTooltip:SetOwner(icon, 'ANCHOR_RIGHT')
        GameTooltip:SetSpellByID(icon.previewSpellID)
    else
        if not addon.Utils.CanReadAuras() then return end
        if not (icon.auraIndex or icon.auraInstanceID) or not UnitExists(owner.unit) then return end
        GameTooltip:SetOwner(icon, 'ANCHOR_RIGHT')
        if icon.auraInstanceID and GameTooltip.SetUnitAuraByAuraInstanceID then
            GameTooltip:SetUnitAuraByAuraInstanceID(owner.unit, icon.auraInstanceID)
        else
            GameTooltip:SetUnitAura(owner.unit, icon.auraIndex, icon.auraFilter)
        end
    end
    if icon.dispellable then
        GameTooltip:AddLine(DISPELLABLE or 'You can dispel this effect', 0.3, 0.85, 1)
        GameTooltip:Show()
    end
end

local function hideAuraTooltip(icon)
    if GameTooltip:IsOwned(icon) then GameTooltip:Hide() end
end

local function makeAuraIcon(parent, isDebuff)
    local frame = CreateFrame('Frame', nil, parent)
    frame:SetSize(AURA_SIZE, AURA_SIZE)
    frame:SetMouseMotionEnabled(true)
    frame:SetMouseClickEnabled(false) -- clicks continue to target the unit beneath the icon
    frame:SetScript('OnEnter', function(self)
        if parent.UpdatePercentVisibility then parent:UpdatePercentVisibility() end
        showAuraTooltip(self)
    end)
    frame:SetScript('OnLeave', function(self)
        hideAuraTooltip(self)
        if parent.UpdatePercentVisibility then parent:UpdatePercentVisibility() end
    end)
    frame:SetScript('OnHide', hideAuraTooltip)
    local texture = frame:CreateTexture(nil, 'ARTWORK')
    texture:SetAllPoints(frame)
    texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local border = frame:CreateTexture(nil, 'OVERLAY')
    border:SetColorTexture(isDebuff and 1 or 0, 0, 0, 1)
    border:SetPoint('TOPLEFT', frame, 'TOPLEFT', -1, 1)
    border:SetPoint('BOTTOMRIGHT', frame, 'BOTTOMRIGHT', 1, -1)
    border:SetDrawLayer('BACKGROUND')
    frame.cooldown = CreateFrame('Cooldown', nil, frame, 'CooldownFrameTemplate')
    frame.cooldown:SetAllPoints(frame)
    frame.cooldown:SetDrawEdge(false)
    frame.cooldown:SetReverse(true)
    if frame.cooldown.SetHideCountdownNumbers then frame.cooldown:SetHideCountdownNumbers(true) end
    frame.cooldown:EnableMouse(false)
    local labels = CreateFrame('Frame', nil, frame)
    labels:SetAllPoints(frame)
    labels:SetFrameLevel(frame.cooldown:GetFrameLevel() + 1)
    labels:EnableMouse(false)
    frame.dispelCue = labels:CreateTexture(nil, 'OVERLAY')
    frame.dispelCue:SetColorTexture(0.3, 0.85, 1, 1)
    frame.dispelCue:SetSize(5, 5)
    frame.dispelCue:SetPoint('TOPLEFT', frame, 'TOPLEFT', 1, -1)
    frame.dispelCue:Hide()
    frame.isDebuff = isDebuff
    local count = labels:CreateFontString(nil, 'OVERLAY')
    count:SetFont(addon.Media.ResolveFont(nil, 'Bebas Neue'), 12, 'OUTLINE')
    count:SetPoint('BOTTOMRIGHT', frame, 'BOTTOMRIGHT', 2, -2)
    addon.Utils.apply_font_shadow(count)
    frame.texture = texture
    frame.count = count
    frame:Hide()
    return frame
end

local function legacyDebuffFilters(useDisjointFilters)
    local filters = { 'HARMFUL|RAID' }
    local auraFilters = AuraUtil and AuraUtil.AuraFilters
    if not auraFilters then return filters end
    local disjoint = useDisjointFilters and AuraUtil.AuraFilterNegationPrefix
    if auraFilters.CrowdControl then
        filters[#filters + 1] = disjoint and NATIVE_DEBUFF_FILTERS[2] or 'HARMFUL|CROWD_CONTROL'
    end
    if auraFilters.RaidInCombat then
        local combatFilter = 'HARMFUL|RAID_IN_COMBAT'
        if disjoint then
            combatFilter = auraFilters.CrowdControl and NATIVE_DEBUFF_FILTERS[3] or combatFilter .. '|!RAID'
        end
        filters[#filters + 1] = combatFilter
    end
    return filters
end

local function createAuraRows(frame, withPreview, options)
    options = options or {}
    local maxCount = options.width and math.floor((options.width + AURA_GAP) / (AURA_SIZE + AURA_GAP)) or AURAS_PER_ROW
    frame.buffIcons, frame.debuffIcons = {}, {}
    local useNative = addon.AuraDisplay.IsSupported()
    local buffFilters = options.buffs or { 'HELPFUL|PLAYER' }
    local debuffFilters = options.debuffs or (useNative and NATIVE_DEBUFF_FILTERS or legacyDebuffFilters(options.sortPartyDebuffs))
    if options.sortPartyDebuffs then debuffFilters = partyDebuffGroups(debuffFilters) end
    if useNative then
        local function createRow(filters, debuff)
            return addon.AuraDisplay.Create(frame, {
                width = AURA_SIZE, height = AURA_SIZE, gap = AURA_GAP,
                maxCount = maxCount, filters = filters, debuff = debuff,
                sortMethod = options.sort and AuraContainerSortMethod.Default,
                countOffsetX = 2, countOffsetY = -2,
                tooltips = true, shadow = true,
                font = function() return addon.Media.ResolveFont(nil, 'Bebas Neue'), 12, 'OUTLINE' end,
            })
        end
        frame.auraRows = {
            buffs = createRow(buffFilters),
            debuffs = createRow(debuffFilters, true),
        }
    else
        frame.auraBuffFilters = buffFilters
        frame.auraDebuffFilters = debuffFilters
        -- Sorted lists need instance-ID tooltips because their indices no longer match the unit's list.
        frame.auraSortRule = options.sort and GameTooltip.SetUnitAuraByAuraInstanceID
            and C_UnitAuras and C_UnitAuras.GetUnitAuras and Enum and Enum.UnitAuraSortRule and Enum.UnitAuraSortRule.Default
    end
    if withPreview or not frame.auraRows then
        for i = 1, maxCount do
            frame.buffIcons[i] = makeAuraIcon(frame)
            frame.debuffIcons[i] = makeAuraIcon(frame, true)
        end
    end
end

local function anchorAuraRow(icons, row, anchor, point, x, y)
    for i, icon in ipairs(icons) do
        icon:ClearAllPoints()
        icon:SetPoint('TOPLEFT', anchor, point, x + (i - 1) * (AURA_SIZE + AURA_GAP), y)
    end
    if row then
        row:ClearAllPoints()
        row:SetPoint('TOPLEFT', anchor, point, x, y)
    end
end

local function anchorAuraRows(frame, buffsAnchor, debuffsAnchor, buffsY)
    local rows = frame.auraRows
    anchorAuraRow(frame.buffIcons, rows and rows.buffs, buffsAnchor, 'TOPRIGHT', 5, buffsY or 0)
    anchorAuraRow(frame.debuffIcons, rows and rows.debuffs, debuffsAnchor or buffsAnchor,
        'TOPRIGHT', 5, -(AURA_SIZE + AURA_GAP))
end

local function anchorAuraRowsBelow(frame, anchor, inset, gap)
    local rows = frame.auraRows
    anchorAuraRow(frame.buffIcons, rows and rows.buffs, anchor, 'BOTTOMLEFT', inset, -gap)
    anchorAuraRow(frame.debuffIcons, rows and rows.debuffs, anchor, 'BOTTOMLEFT', inset, -gap - AURA_SIZE - AURA_GAP)
    return gap + 2 * AURA_SIZE + AURA_GAP
end

local function clearAuraIcon(icon)
    icon:Hide()
    icon.auraInstanceID = nil
    icon.auraIndex = nil
    icon.auraFilter = nil
    icon.previewSpellID = nil
    icon.previewDuration = nil
    icon.previewEnds = nil
    icon.dispellable = nil
    icon.dispelCue:Hide()
    icon.cooldown:SetCooldown(0, 0)
    icon.cooldown:Hide()
    icon.texture:SetTexture(nil)
    icon.count:SetText('')
end

local function clearAuraRows(frame)
    if frame.auraRows then
        addon.AuraDisplay.SetUnit(frame.auraRows.buffs, nil)
        addon.AuraDisplay.SetUnit(frame.auraRows.debuffs, nil)
    end
    for i = 1, #frame.buffIcons do
        clearAuraIcon(frame.buffIcons[i])
        clearAuraIcon(frame.debuffIcons[i])
    end
end

local function showPreviewAuraRow(icons, auras)
    for i, icon in ipairs(icons) do
        local aura = auras and auras[i]
        if aura then
            icon.previewSpellID = aura.spellID
            icon.texture:SetTexture(aura.icon)
            if aura.duration then
                local start = GetTime() - aura.duration * 0.3
                icon.previewDuration = aura.duration
                icon.previewEnds = start + aura.duration
                icon.cooldown:SetCooldown(start, aura.duration)
                icon.cooldown:Show()
            end
            icon.dispellable = aura.dispellable == true
            icon.dispelCue:SetShown(icon.dispellable)
            if aura.applications and aura.applications > 1 then
                icon.count:SetFormattedText('%d', aura.applications)
            end
            icon:Show()
        end
    end
end

local function getAuras(unit, filter, maxCount, sortRule)
    if C_UnitAuras and C_UnitAuras.GetUnitAuras then
        if sortRule then return C_UnitAuras.GetUnitAuras(unit, filter, maxCount, sortRule) or {} end
        return C_UnitAuras.GetUnitAuras(unit, filter, maxCount) or {}
    end
    local auras = {}
    maxCount = maxCount or math.huge
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, maxCount do
            local aura = C_UnitAuras.GetAuraDataByIndex(unit, i, filter)
            if not aura then break end
            auras[#auras + 1] = aura
        end
    elseif UnitAura then
        for i = 1, maxCount do
            local name, icon, applications, _, duration, expirationTime = UnitAura(unit, i, filter)
            if not name then break end
            auras[#auras + 1] = { icon = icon, applications = applications,
                duration = duration, expirationTime = expirationTime }
        end
    end
    return auras
end

local function hasAuraFlag(value)
    return not isSecret(value) and value == true
end

local function matchesCandidates(aura, candidates)
    if not candidates then return true end
    local bossOrRole = hasAuraFlag(aura.isBossAura) or hasAuraFlag(aura.isTankRoleAura)
        or hasAuraFlag(aura.isHealerRoleAura) or hasAuraFlag(aura.isDPSRoleAura)
    if bossOrRole ~= candidates.isBossOrRoleAura then return false end
    if candidates.isPriorityAura == nil then return true end
    local spellID = aura.spellId
    local isPriority = AuraUtil and AuraUtil.IsPriorityDebuff and not isSecret(spellID) and spellID
        and hasAuraFlag(AuraUtil.IsPriorityDebuff(spellID)) or false
    return isPriority == candidates.isPriorityAura
end

local function showAuraRow(frame, icons, filters)
    local shown = 0
    local seen = {}
    local maxCount = #icons
    local auraLists = {}
    local sortRule = frame.auraSortRule
    for _, group in ipairs(filters) do
        local filter, candidates = group, nil
        if type(group) == 'table' then filter, candidates = group.filter, group.candidates end
        if not auraLists[filter] then
            -- Read each filter once. A higher-priority aura can be beyond the visible limit.
            auraLists[filter] = getAuras(frame.unit, filter, not candidates and maxCount or nil, sortRule)
        end
        for auraIndex, aura in ipairs(auraLists[filter]) do
            if shown >= maxCount then break end
            local id = aura.auraInstanceID
            local canDeduplicate = not isSecret(id) and id ~= nil
            if (not canDeduplicate or not seen[id]) and matchesCandidates(aura, candidates) then
                if canDeduplicate then seen[id] = true end
                shown = shown + 1
                local icon = icons[shown]
                icon.previewSpellID = nil
                icon.auraInstanceID = canDeduplicate and id or nil
                icon.auraIndex = not sortRule and auraIndex or nil
                icon.auraFilter = filter
                icon.texture:SetTexture(aura.icon)
                if canDeduplicate and C_UnitAuras and C_UnitAuras.GetAuraDuration
                    and icon.cooldown.SetCooldownFromDurationObject then
                    icon.cooldown:SetCooldownFromDurationObject(C_UnitAuras.GetAuraDuration(frame.unit, id))
                    icon.cooldown:Show()
                elseif not isSecret(aura.duration) and not isSecret(aura.expirationTime)
                    and aura.duration and aura.duration > 0 and aura.expirationTime then
                    icon.cooldown:SetCooldown(aura.expirationTime - aura.duration, aura.duration)
                    icon.cooldown:Show()
                else
                    icon.cooldown:SetCooldown(0, 0)
                    icon.cooldown:Hide()
                end
                icon.dispellable = false
                if icon.isDebuff then
                    if canDeduplicate and C_UnitAuras and C_UnitAuras.IsAuraFilteredOutByInstanceID then
                        local filtered = C_UnitAuras.IsAuraFilteredOutByInstanceID(frame.unit, id, 'HARMFUL|RAID')
                        icon.dispellable = not isSecret(filtered) and not filtered
                    else
                        icon.dispellable = filter == 'HARMFUL|RAID'
                    end
                end
                icon.dispelCue:SetShown(icon.dispellable)
                if canDeduplicate and C_UnitAuras and C_UnitAuras.GetAuraApplicationDisplayCount then
                    icon.count:SetText(C_UnitAuras.GetAuraApplicationDisplayCount(frame.unit, id, 2, 1000))
                else
                    local applications = aura.applications
                    if isSecret(applications) then
                        icon.count:SetFormattedText('%d', applications)
                    elseif applications and applications > 1 then
                        icon.count:SetFormattedText('%d', applications)
                    else
                        icon.count:SetText('')
                    end
                end
                icon:Show()
                if GameTooltip:IsOwned(icon) then showAuraTooltip(icon) end
            end
        end
        if shown >= maxCount then break end
    end
    for i = shown + 1, maxCount do
        clearAuraIcon(icons[i])
    end
end

local function updateAuraRows(frame, rebuild)
    local unit = frame.unit
    if not unit or not UnitExists(unit) then
        clearAuraRows(frame)
        return
    end
    if frame.auraRows then
        addon.AuraDisplay.SetUnit(frame.auraRows.buffs, unit, rebuild)
        addon.AuraDisplay.SetUnit(frame.auraRows.debuffs, unit, rebuild)
        return
    end
    if not addon.Utils.CanReadAuras() then
        clearAuraRows(frame)
        return
    end
    showAuraRow(frame, frame.buffIcons, frame.auraBuffFilters)
    showAuraRow(frame, frame.debuffIcons, frame.auraDebuffFilters)
end

local function showPreview(frame, buffs, debuffs)
    clearAuraRows(frame)
    showPreviewAuraRow(frame.buffIcons, buffs)
    showPreviewAuraRow(frame.debuffIcons, debuffs)
end

local function updatePreviewAuraRow(icons, now)
    for _, icon in ipairs(icons) do
        if icon.previewEnds and now >= icon.previewEnds then
            icon.previewEnds = now + icon.previewDuration
            icon.cooldown:SetCooldown(now, icon.previewDuration)
            icon.cooldown:Show()
        end
    end
end

local function updatePreviewCooldowns(frame, now)
    updatePreviewAuraRow(frame.buffIcons, now)
    updatePreviewAuraRow(frame.debuffIcons, now)
end

addon.UnitFrameAuras = {
    Width = AURA_WIDTH,
    Create = createAuraRows,
    Anchor = anchorAuraRows,
    AnchorBelow = anchorAuraRowsBelow,
    Update = updateAuraRows,
    Clear = clearAuraRows,
    ShowPreview = showPreview,
    UpdatePreviewCooldowns = updatePreviewCooldowns,
}
