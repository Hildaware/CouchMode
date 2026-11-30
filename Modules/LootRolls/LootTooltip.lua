local _, addon = ...
local loot = addon.LootRolls
local ROLLS_PER_PAGE = 12
local ROLL_ICON_SIZE = 14
local TOOLTIP_GAP = 12
local rollIcons = {}
for _, choice in ipairs(loot.choices) do
    local atlas = loot:GetChoiceAtlas(choice)
    rollIcons[choice.id] = atlas and CreateAtlasMarkup(atlas, ROLL_ICON_SIZE, ROLL_ICON_SIZE)
        or CreateSimpleTextureMarkup(choice.texture, ROLL_ICON_SIZE)
end

local function appendRolls(tooltip, item, page)
    local players = item.players
    if not players or #players == 0 then return end

    local first = (page - 1) * ROLLS_PER_PAGE + 1
    local last = math.min(first + ROLLS_PER_PAGE - 1, #players)
    tooltip:AddLine(' ')
    if item.encounter then tooltip:AddLine(item.encounter, 0.64, 0.71, 0.79, true) end
    local label = #players > ROLLS_PER_PAGE and ('Rolls (%d–%d of %d)'):format(first, last, #players) or (ROLLS or 'Rolls')
    tooltip:AddLine(label, 1, 0.82, 0)
    for index = first, last do
        local player = players[index]
        local color = player.won and NORMAL_FONT_COLOR or HIGHLIGHT_FONT_COLOR
        tooltip:AddDoubleLine(loot:FormatPlayerName(player), loot:DescribePlayerRoll(player, rollIcons[player.choice]),
            color.r, color.g, color.b, color.r, color.g, color.b)
    end
end

local function anchorTooltip(tooltip, panel)
    local panelScale = panel:GetScale()
    local left, right = panel:GetLeft(), panel:GetRight()
    local rightRoom = right and UIParent:GetWidth() - right * panelScale
    local needed = (tooltip:GetWidth() + TOOLTIP_GAP) * tooltip:GetEffectiveScale() / UIParent:GetEffectiveScale()
    tooltip:ClearAllPoints()
    if rightRoom and left and rightRoom < needed and left * panelScale > rightRoom then
        tooltip:SetPoint('TOPRIGHT', panel, 'TOPLEFT', -TOOLTIP_GAP, 0)
    else
        tooltip:SetPoint('TOPLEFT', panel, 'TOPRIGHT', TOOLTIP_GAP, 0)
    end
end

function loot:BuildItemTooltip(panel)
    local tooltip = CreateFrame('GameTooltip', 'CouchModeLootRollItemTooltip', panel, 'GameTooltipTemplate')
    tooltip:SetClampedToScreen(true)
    tooltip:SetScript('OnMouseWheel', function(_, delta) self:MoveRollPage(delta > 0 and -1 or 1) end)
    if tooltip.RefreshData and tooltip.GetPrimaryTooltipInfo then
        -- Blizzard can rebuild an item tooltip after its data arrives.
        if GameTooltip_OnUpdate then tooltip:SetScript('OnUpdate', GameTooltip_OnUpdate) end
        hooksecurefunc(tooltip, 'RefreshData', function(tip)
            if panel:IsShown() and tip:IsShown() and tip:GetPrimaryTooltipInfo() and panel.selected then
                appendRolls(tip, panel.selected, panel.rollPage)
                tip:Show()
                anchorTooltip(tip, panel)
            end
        end)
    end
    tooltip:Hide()
    panel.tooltip = tooltip
end

function loot:GetRollPageCount()
    local item = self.panel.selected
    return math.max(1, math.ceil((item and item.players and #item.players or 0) / ROLLS_PER_PAGE))
end

function loot:MoveRollPage(offset)
    local panel = self.panel
    local page = math.max(1, math.min(self:GetRollPageCount(), panel.rollPage + offset))
    if page == panel.rollPage then return end
    panel.rollPage = page
    self:RefreshItemTooltip()
end

function loot:RefreshItemTooltip()
    local panel = self.panel
    local tooltip, item = panel.tooltip, panel.selected
    if not item then tooltip:Hide(); return end

    local pages = self:GetRollPageCount()
    panel.rollPage = math.min(panel.rollPage, pages)
    tooltip:SetOwner(panel, 'ANCHOR_NONE')
    if tooltip.ClearHandlerInfo then tooltip:ClearHandlerInfo() end
    tooltip:ClearLines()
    if item.id and item.vote == nil and not item.preview then
        tooltip:SetLootRollItem(item.id)
    elseif item.itemID then
        tooltip:SetItemByID(item.itemID)
    elseif item.link then
        tooltip:SetHyperlink(item.link)
    end
    if tooltip:NumLines() == 0 then
        if not tooltip:IsOwned(panel) then tooltip:SetOwner(panel, 'ANCHOR_NONE') end
        local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality] or HIGHLIGHT_FONT_COLOR
        tooltip:SetText(item.name or RETRIEVING_ITEM_INFO or 'Retrieving item information', color.r, color.g, color.b)
        if item.preview then tooltip:AddLine('Preview item', 0.64, 0.71, 0.79) end
    end
    appendRolls(tooltip, item, panel.rollPage)
    tooltip:SetMinimumWidth(220)
    tooltip:EnableMouseWheel(pages > 1)
    tooltip:Show()
    anchorTooltip(tooltip, panel)
end
