local _, addon = ...
local loot = addon.LootRolls
local HISTORY_LIMIT = 30
local historyByKey = {}

local function readable(value)
    if not addon.Utils.IsSecretValue(value) then return value end
end

function loot:HasHistory()
    return C_LootHistory and C_LootHistory.GetAllEncounterInfos and C_LootHistory.GetSortedDropsForEncounter
end

local function rollChoice(state)
    local states = Enum and Enum.EncounterLootDropRollState
    if not states or state == nil then return nil end
    if state == states.NeedMainSpec then return 1 end
    if state == states.NeedOffSpec then return 1, 'off-spec' end
    if state == states.Greed then return 2 end
    if state == states.Transmog then return 4 end
    if state == states.Pass then return 0 end
    if states.Disenchant and state == states.Disenchant then return 3 end
    if state == states.NoRoll then return nil, 'No roll' end
end

local function readPlayer(info)
    info = readable(info)
    if not info then return nil end
    local choice, note = rollChoice(readable(info.state))
    return {
        name = readable(info.playerName) or UNKNOWN or 'Unknown',
        classFile = readable(info.playerClass),
        choice = choice,
        choiceNote = note,
        roll = readable(info.roll),
        won = readable(info.isWinner) == true,
    }
end

function loot:FormatPlayerName(player)
    local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[player.classFile]
    return color and color:WrapTextInColorCode(player.name) or player.name
end

function loot:DescribePlayerRoll(player, icon)
    local choice = icon or self.choiceLabels[player.choice] or ''
    if player.choiceNote then
        choice = choice == '' and player.choiceNote or (choice .. ' (' .. player.choiceNote .. ')')
    end
    if player.roll ~= nil then
        choice = choice == '' and tostring(player.roll) or (choice .. ' ' .. player.roll)
    end
    return choice
end

function loot:CaptureHistory()
    if not self:HasHistory() then return end
    local encounters = readable(C_LootHistory.GetAllEncounterInfos()) or {}
    for _, rawEncounter in ipairs(encounters) do
        local encounter = readable(rawEncounter)
        local id = encounter and readable(encounter.encounterID)
        local drops = id and readable(C_LootHistory.GetSortedDropsForEncounter(id)) or {}
        for _, rawDrop in ipairs(drops) do
            local drop = readable(rawDrop) or {}
            local key = readable(drop.lootListKey)
            local link = readable(drop.itemHyperlink)
            local winner = readPlayer(drop.winner)
            local allPassed = readable(drop.allPassed) == true
            if key and link and (winner or allPassed) then
                local players = {}
                for _, info in ipairs(readable(drop.rollInfos) or {}) do
                    local player = readPlayer(info)
                    if player then players[#players + 1] = player end
                end
                local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(link)
                local started = readable(drop.startTime) or readable(encounter.startTime) or 0
                local rowKey = ('history:%s:%s:%s'):format(id, key, started)
                historyByKey[rowKey] = {
                    key = rowKey,
                    link = link, icon = readable(icon),
                    name = link:match('|h%[(.-)%]|h') or link,
                    encounter = readable(encounter.encounterName),
                    time = started,
                    won = winner, allPassed = allPassed, players = players,
                }
            end
        end
    end
    -- Keep recent results available after Blizzard clears the group's history.
    local rows = {}
    for _, row in pairs(historyByKey) do rows[#rows + 1] = row end
    table.sort(rows, function(a, b)
        if a.time == b.time then return a.key > b.key end
        return a.time > b.time
    end)
    for i = #rows, HISTORY_LIMIT + 1, -1 do
        historyByKey[rows[i].key] = nil
        rows[i] = nil
    end
    self.historyRows = rows
end
