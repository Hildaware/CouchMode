local addonName, addon = ...
local loot = addon.LootRolls

local function sampleRoll(id, name, icon, quality, seconds, choices)
    local key = 'preview:' .. id
    return {
        id = key, key = key, name = name, icon = icon, quality = quality,
        preview = true, previewSeconds = seconds, previewChoices = choices,
    }
end

local function makePreview()
    local shield = sampleRoll('shield', 'Emberwatch Bulwark', 'Interface\\Icons\\INV_Shield_05',
        4, 14, { [0] = true, [1] = true, [2] = true })
    local ring = sampleRoll('ring', 'Ring of the Deep Halls', 'Interface\\Icons\\INV_Jewelry_Ring_22',
        3, 48, { [0] = true, [2] = true, [3] = true })
    local cloak = sampleRoll('cloak', 'Wayfarer’s Mantle', 'Interface\\Icons\\INV_Misc_Cape_11',
        3, 30, { [0] = true, [2] = true })
    cloak.vote = 2

    local winner = { name = 'Arden', choice = loot.choiceLabels[1], roll = 87, won = true }
    local results = {
        {
            key = 'preview:blade', name = 'Blade of the Stonewarden',
            icon = 'Interface\\Icons\\INV_Sword_04', quality = 4,
            preview = true, encounter = 'The Stonewarden', won = winner,
            players = {
                winner,
                { name = 'Mira', choice = loot.choiceLabels[1], roll = 59 },
                { name = 'Rowan', choice = loot.choiceLabels[2], roll = 96 },
                { name = 'Tess', choice = loot.choiceLabels[0] },
            },
        },
        {
            key = 'preview:gloves', name = 'Deep Hall Gauntlets',
            icon = 'Interface\\Icons\\INV_Gauntlets_04', quality = 3,
            preview = true, encounter = 'The Stonewarden', allPassed = true,
            players = {
                { name = 'Arden', choice = loot.choiceLabels[0] },
                { name = 'Mira', choice = loot.choiceLabels[0] },
                { name = 'Rowan', choice = loot.choiceLabels[0] },
                { name = 'Tess', choice = loot.choiceLabels[0] },
            },
        },
    }
    return { rolls = { shield, ring, cloak }, history = results }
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
    self.preview = makePreview()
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
