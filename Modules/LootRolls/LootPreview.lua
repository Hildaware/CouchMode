local addonName, addon = ...
local loot = addon.LootRolls

local function sampleItem(itemID, name)
    return { key = 'preview:' .. itemID, itemID = itemID, name = name, preview = true }
end

local function sampleRoll(itemID, name, seconds, choices)
    local row = sampleItem(itemID, name)
    row.id = row.key
    row.previewSeconds = seconds
    row.previewChoices = choices
    return row
end

local function makePreview()
    local shield = sampleRoll(1168, 'Skullflame Shield', 14, { [0] = true, [1] = true, [2] = true })
    local ring = sampleRoll(1156, 'Lavishly Jeweled Ring', 48, { [0] = true, [2] = true, [3] = true })
    local cloak = sampleRoll(5193, 'Cape of the Brotherhood', 30, { [0] = true, [2] = true })
    cloak.vote = 2

    local winner = { name = 'Arden', choice = loot.choiceLabels[1], roll = 87, won = true }
    local blade = sampleItem(5191, 'Cruel Barb')
    blade.encounter = 'The Deadmines'
    blade.won = winner
    blade.players = {
        winner,
        { name = 'Mira', choice = loot.choiceLabels[1], roll = 59 },
        { name = 'Rowan', choice = loot.choiceLabels[2], roll = 96 },
        { name = 'Tess', choice = loot.choiceLabels[0] },
    }
    local gloves = sampleItem(5195, 'Gold-flecked Gloves')
    gloves.encounter = 'The Deadmines'
    gloves.allPassed = true
    gloves.players = {
        { name = 'Arden', choice = loot.choiceLabels[0] },
        { name = 'Mira', choice = loot.choiceLabels[0] },
        { name = 'Rowan', choice = loot.choiceLabels[0] },
        { name = 'Tess', choice = loot.choiceLabels[0] },
    }
    return { rolls = { shield, ring, cloak }, history = { blade, gloves } }
end

local function loadSampleItem(preview, row)
    local item = Item:CreateFromItemID(row.itemID)
    if item:IsItemEmpty() then return end
    item:ContinueOnItemLoad(function()
        if loot.preview ~= preview then return end
        row.name = item:GetItemName() or row.name
        row.icon = item:GetItemIcon()
        row.quality = item:GetItemQuality()
        loot:RefreshPanel()
    end)
end

function loot:ShowPreview()
    if self:HasRollConfirmation() then return end
    self:BuildPanel()
    if not self.panel then
        print('CouchMode: Loot Rolls preview will be available after combat.')
        return
    end
    self:BuildBadge()
    self:ClosePanel()
    LibStub('AceConfigDialog-3.0'):Close(addonName)
    local preview = makePreview()
    self.preview = preview
    for _, rows in ipairs({ preview.rolls, preview.history }) do
        for _, row in ipairs(rows) do loadSampleItem(preview, row) end
    end
    self:OpenPanel()
    self:RefreshBadge()
end

function loot:EndPreview()
    if not self.preview then return end
    self.preview = nil
    self:RefreshBadge()
end

function loot:SubmitPreviewRoll(roll, choice)
    if not self.preview or not tContains(self.preview.rolls, roll)
        or roll.vote ~= nil or not roll.previewChoices[choice] then return false end
    roll.vote = choice
    self:RefreshBadge()
    self:RefreshPanel()
    return true
end
