local addonName, addon = ...
local loot = addon.LootRolls
local sampleClasses = { Arden = 'WARRIOR', Mira = 'MAGE', Rowan = 'DRUID', Tess = 'PALADIN' }

local extraResults = {
    { itemID = 7230, name = "Smite's Mighty Hammer", winner = 'Mira', roll = 92 },
    { itemID = 5192, name = "Thief's Blade", winner = 'Rowan', roll = 74 },
    { itemID = 5201, name = 'Emberstone Staff', winner = 'Tess', roll = 83 },
    { itemID = 5202, name = "Corsair's Overshirt" },
    { itemID = 5197, name = "Cookie's Tenderizer", winner = 'Arden', roll = 88 },
    { itemID = 5198, name = "Cookie's Stirring Rod", winner = 'Mira', roll = 76 },
    { itemID = 10399, name = 'Blackened Defias Armor', winner = 'Rowan', roll = 98 },
    { itemID = 5200, name = 'Impaling Harpoon' },
}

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

local function samplePlayer(name, choice, roll, won)
    return { name = name, classFile = sampleClasses[name], choice = choice, roll = roll, won = won }
end

local function makePreview()
    local shield = sampleRoll(1168, 'Skullflame Shield', 14, { [0] = true, [1] = true, [2] = true })
    local ring = sampleRoll(1156, 'Lavishly Jeweled Ring', 48, { [0] = true, [2] = true, [3] = true })
    local cloak = sampleRoll(5193, 'Cape of the Brotherhood', 30, { [0] = true, [2] = true })
    cloak.vote = 2

    local winner = samplePlayer('Arden', 1, 87, true)
    local blade = sampleItem(5191, 'Cruel Barb')
    blade.encounter = 'The Deadmines'
    blade.won = winner
    blade.players = {
        winner,
        samplePlayer('Mira', 1, 59),
        samplePlayer('Rowan', 2, 96),
        samplePlayer('Tess', 0),
    }
    local gloves = sampleItem(5195, 'Gold-flecked Gloves')
    gloves.encounter = 'The Deadmines'
    gloves.allPassed = true
    gloves.players = {
        samplePlayer('Arden', 0),
        samplePlayer('Mira', 0),
        samplePlayer('Rowan', 0),
        samplePlayer('Tess', 0),
    }
    local history = { blade, gloves }
    for _, result in ipairs(extraResults) do
        local row = sampleItem(result.itemID, result.name)
        row.encounter = 'The Deadmines'
        if result.winner then
            row.won = samplePlayer(result.winner, 2, result.roll, true)
            row.players = { row.won }
        else
            row.allPassed = true
            row.players = gloves.players
        end
        history[#history + 1] = row
    end
    return { rolls = { shield, ring, cloak }, history = history }
end

local function loadSampleItem(preview, row)
    local item = Item:CreateFromItemID(row.itemID)
    if item:IsItemEmpty() then return end
    item:ContinueOnItemLoad(function()
        if loot.preview ~= preview then return end
        row.name = item:GetItemName() or row.name
        row.icon = item:GetItemIcon()
        row.quality = item:GetItemQuality()
        if preview.refreshQueued or not loot.panel:IsShown() then return end
        preview.refreshQueued = true
        C_Timer.After(0, function()
            preview.refreshQueued = nil
            if loot.preview == preview then loot:RefreshPanel() end
        end)
    end)
end

function loot:ShowPreview()
    if self.layoutEditing or self:HasRollConfirmation() then return end
    self:BuildPanel()
    if not self.panel then
        print('CouchMode: Loot Rolls preview will be available after combat.')
        return
    end
    self:BuildBadge()
    self:InitializeEditMode()
    if self.layoutEditing then return end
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
