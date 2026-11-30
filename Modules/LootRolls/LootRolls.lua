local _, addon = ...
local loot = addon:NewModule('LootRolls', 'AceEvent-3.0')
addon.LootRolls = loot

local utils = addon.Utils
local events = {
    'PLAYER_ENTERING_WORLD', 'PLAYER_REGEN_ENABLED', 'ADDON_LOADED',
    'START_LOOT_ROLL', 'CANCEL_LOOT_ROLL', 'CANCEL_ALL_LOOT_ROLLS', 'LOOT_ROLLS_COMPLETE',
    'CONFIRM_LOOT_ROLL', 'CONFIRM_DISENCHANT_ROLL',
    'LOOT_HISTORY_UPDATE_DROP', 'LOOT_HISTORY_UPDATE_ENCOUNTER', 'LOOT_HISTORY_CLEAR_HISTORY',
}
local PASS_ID, NEED_ID, GREED_ID, DISENCHANT_ID, TRANSMOG_ID = 0, 1, 2, 3, 4
local WAITING_GRACE = 2
local CONFIRM_DIALOG = 'CONFIRM_LOOT_ROLL'

loot.choices = {
    { id = NEED_ID, label = NEED or 'Need', atlas = 'need', texture = 'Interface\\Buttons\\UI-GroupLoot-Dice-Up' },
    { id = GREED_ID, label = GREED or 'Greed', atlas = 'greed', texture = 'Interface\\Buttons\\UI-GroupLoot-Coin-Up' },
    { id = TRANSMOG_ID, label = TRANSMOGRIFY or 'Transmog', atlas = 'transmog', texture = 'Interface\\Icons\\INV_Chest_Cloth_17' },
    { id = DISENCHANT_ID, label = DISENCHANT or 'Disenchant', atlas = 'disenchant', texture = 'Interface\\Icons\\INV_Enchant_Disenchant' },
    { id = PASS_ID, label = PASS or 'Pass', atlas = 'pass', texture = 'Interface\\Buttons\\UI-GroupLoot-Pass-Up' },
}
loot.choiceLabels = {}
for _, choice in ipairs(loot.choices) do loot.choiceLabels[choice.id] = choice.label end
loot.rolls = {}
loot.badgeIcon = 'Interface\\Buttons\\UI-GroupLoot-Dice-Up'
loot.title = LOOT_ROLLS or 'Loot Rolls'

function loot:GetChoiceAtlas(choice)
    local atlas = 'lootroll-toast-icon-' .. choice.atlas .. '-up'
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then return atlas end
end

local function db() return addon.db.profile.lootRolls end

local function readable(value)
    if not utils.IsSecretValue(value) then return value end
end

local function number(value)
    value = readable(value)
    if type(value) == 'number' then return value end
end

local function remaining(rollID)
    local milliseconds = number(GetLootRollTimeLeft(rollID))
    return milliseconds and milliseconds / 1000
end

function loot:GetDefaults()
    return { lootRolls = { enabled = false, positions = {} } }
end

function loot:IsSupported()
    return utils.EventExists('START_LOOT_ROLL') and type(RollOnLoot) == 'function'
        and type(GetLootRollTimeLeft) == 'function' and type(GetLootRollItemInfo) == 'function'
end

function loot:GetOptions()
    return 'lootRolls', {
        type = 'group', name = self.title, order = 14,
        hidden = function() return not self:IsSupported() end,
        args = {
            enabled = {
                type = 'toggle', name = 'Enable on-demand loot rolls', order = 1, width = 'full',
                desc = 'Show a loot indicator and open rolls from the shortcut ring, the indicator, or /cm loot.',
                get = function() return db().enabled end,
                set = function(_, value)
                    addon.Options:SetReloadRequiredOption(db(), 'enabled', value, 'On-demand loot rolls')
                end,
            },
            consolePort = {
                type = 'description', order = 2, width = 'full',
                hidden = function() return not _G.ConsolePort end,
                name = 'With ConsolePort, turn off Enable Group Loot in Cursor settings and Loot in the Quick Menu '
                    .. 'if that option is available.',
            },
            preview = {
                type = 'execute', name = 'Preview window and badge', order = 3, width = 'full',
                desc = 'Try the panel and badge with sample loot. Also available as /cm loot preview.',
                func = function() self:ShowPreview() end,
            },
        },
    }
end

function loot:OnEnable()
    if not db().enabled or not self:IsSupported() then self:Disable(); return end
    self:BuildBadge()
    if not InCombatLockdown() then self:BuildPanel() end
    self:InitializeEditMode()
    self:SuppressBlizzardLoot()
    for _, event in ipairs(events) do
        utils.RegisterEventIfValid(self, event, 'HandleEvent')
    end
    if ConfirmLootRoll then
        hooksecurefunc('ConfirmLootRoll', function(rollID, rollType)
            local id = number(rollID)
            local roll = id and self.rolls[id]
            if roll and roll.confirming and roll.vote == number(rollType) then
                roll.confirming, roll.popupSeen = nil, nil
                self:QueueRefresh()
            end
        end)
    end
    self.historyDirty = true
    self:RecoverActiveRolls()
end

function loot:GetRemaining(roll)
    return roll.previewSeconds or math.max(0, roll.expires - GetTime())
end

function loot:GetRollItem(roll)
    if roll.previewChoices then return roll.previewChoices end
    local icon, name, count, quality, _, canNeed, canGreed, canDisenchant, _, _, _, _, canTransmog =
        GetLootRollItemInfo(roll.id)
    roll.icon = readable(icon) or roll.icon
    roll.name = readable(name) or roll.name
    roll.count = number(count) or roll.count
    roll.quality = number(quality) or roll.quality
    if GetLootRollItemLink then
        roll.link = readable(GetLootRollItemLink(roll.id)) or roll.link
    end
    return {
        [PASS_ID] = true,
        [NEED_ID] = readable(canNeed) == true,
        [GREED_ID] = readable(canGreed) == true and readable(canTransmog) ~= true,
        [DISENCHANT_ID] = readable(canDisenchant) == true,
        [TRANSMOG_ID] = readable(canTransmog) == true,
    }
end

function loot:AddRoll(rollID, duration, handle)
    local id = number(rollID)
    if not id then return end
    local roll = self.rolls[id]
    if roll then
        roll.handle = number(handle) or roll.handle
        return
    end
    local milliseconds = number(duration)
    local seconds = remaining(id)
    if not seconds or seconds <= 0 then seconds = milliseconds and milliseconds / 1000 end
    if not seconds or seconds <= 0 then return end
    roll = { id = id, handle = number(handle), key = 'roll:' .. id, expires = GetTime() + seconds }
    self.rolls[id] = roll
    self:GetRollItem(roll)
end

function loot:RecoverActiveRolls()
    local ids = GetActiveLootRollIDs and readable(GetActiveLootRollIDs())
    if type(ids) == 'table' then
        for _, id in ipairs(ids) do self:AddRoll(id) end
    end
    self:QueueRefresh()
end

function loot:GetActiveRows(rolls)
    local pending, waiting = {}, {}
    for _, roll in pairs(rolls or self.rolls) do
        local rows = roll.vote ~= nil and not roll.confirming and waiting or pending
        rows[#rows + 1] = roll
    end
    local function sooner(a, b)
        local aTime, bTime = a.previewSeconds or a.expires, b.previewSeconds or b.expires
        if aTime == bTime then return a.id < b.id end
        return aTime < bTime
    end
    table.sort(pending, sooner)
    table.sort(waiting, sooner)
    return pending, waiting
end

local function isConfirmationVisible(roll)
    local popup = StaticPopup_FindVisible and StaticPopup_FindVisible(CONFIRM_DIALOG, roll.id)
    return popup and number(popup.data) == roll.id
end

function loot:HasRollConfirmation()
    for _, roll in pairs(self.rolls) do
        if roll.confirming and isConfirmationVisible(roll) then return true end
    end
    return false
end

function loot:ForgetRoll(id)
    local roll = self.rolls[id]
    if not roll then return end
    self.rolls[id] = nil
    if roll.confirming and isConfirmationVisible(roll) then StaticPopup_Hide(CONFIRM_DIALOG, id) end
end

function loot:HandleConfirmation(rollID, rollType)
    local id = number(rollID)
    local roll = id and self.rolls[id]
    if not roll or roll.vote == nil or roll.vote ~= number(rollType) then return end
    roll.confirming = true
    -- Let the game's own popup complete its event handler before yielding input.
    C_Timer.After(0, function()
        if self.rolls[id] ~= roll or not roll.confirming then return end
        if isConfirmationVisible(roll) then
            roll.popupSeen = true
            self:ClosePanel()
        else
            roll.confirming, roll.vote, roll.popupSeen = nil, nil, nil
            self:SetPanelStatus('Loot confirmation was unavailable. Try again.')
        end
        self:QueueRefresh()
    end)
end

function loot:SubmitRoll(roll, choice)
    if roll.previewChoices then return self:SubmitPreviewRoll(roll, choice) end
    if self.rolls[roll.id] ~= roll or roll.vote ~= nil then return false end
    local liveTime = remaining(roll.id)
    if self:GetRemaining(roll) <= 0 or (liveTime and liveTime <= 0) then
        self:ForgetRoll(roll.id)
        self:QueueRefresh()
        return false
    end
    if not self:GetRollItem(roll)[choice] then
        self:SetPanelStatus('That roll option is no longer available.')
        self:QueueRefresh()
        return false
    end
    -- Install the vote first so synchronous confirmation/cancel events can see it.
    roll.vote = choice
    local ok, result = pcall(RollOnLoot, roll.id, choice)
    if not ok or readable(result) == false then
        roll.vote, roll.confirming, roll.popupSeen = nil, nil, nil
        self:SetPanelStatus('The roll could not be submitted.')
        self:QueueRefresh()
        return false
    end
    self:SetPanelStatus('')
    self:QueueRefresh()
    return true
end

function loot:SweepRolls()
    local changed = false
    local now = GetTime()
    for id, roll in pairs(self.rolls) do
        if roll.confirming and roll.popupSeen and now < roll.expires and not isConfirmationVisible(roll) then
            roll.confirming, roll.vote, roll.popupSeen = nil, nil, nil
            changed = true
        end
        local grace = roll.vote and not roll.confirming and WAITING_GRACE or 0
        if now >= roll.expires + grace then
            self:ForgetRoll(id)
            changed = true
        elseif not roll.name and roll.vote == nil then
            self:GetRollItem(roll)
            if roll.name then changed = true end
        end
    end
    return changed
end

function loot:QueueRefresh()
    if self.refreshQueued then return end
    self.refreshQueued = true
    C_Timer.After(0, function()
        self.refreshQueued = nil
        if not self:IsEnabled() then return end
        if self.historyDirty then
            self.historyDirty = nil
            self:CaptureHistory()
        end
        self:SweepRolls()
        self:RefreshBadge()
        self:RefreshPanel()
        self:UpdateRollTicker()
    end)
end

function loot:UpdateRollTicker()
    if not next(self.rolls) then
        if self.rollTicker then self.rollTicker:Cancel(); self.rollTicker = nil end
    elseif not self.rollTicker then
        self.rollTicker = C_Timer.NewTicker(0.25, function()
            if self:SweepRolls() then self:QueueRefresh() end
            self:RefreshBadge()
            self:UpdatePanelCountdowns()
        end)
    end
end

function loot:HandleEvent(event, ...)
    if event == 'START_LOOT_ROLL' then
        self:AddRoll(...)
    elseif event == 'CANCEL_LOOT_ROLL' then
        local id = number(...)
        local roll = id and self.rolls[id]
        -- The voting prompt can close before the group has finished rolling.
        if roll and roll.vote == nil then self:ForgetRoll(id) end
    elseif event == 'CANCEL_ALL_LOOT_ROLLS' then
        for id in pairs(self.rolls) do self:ForgetRoll(id) end
    elseif event == 'LOOT_ROLLS_COMPLETE' then
        local handle = number(...)
        if handle then
            for id, roll in pairs(self.rolls) do
                if roll.handle == handle then self:ForgetRoll(id) end
            end
        end
        self.historyDirty = true
    elseif event == 'CONFIRM_LOOT_ROLL' or event == 'CONFIRM_DISENCHANT_ROLL' then
        self:HandleConfirmation(...)
    elseif event == 'PLAYER_ENTERING_WORLD' then
        self.historyDirty = true
        self:SuppressBlizzardLoot()
        self:RecoverActiveRolls()
    elseif event == 'ADDON_LOADED' then
        local name = ...
        if name == 'Blizzard_Game' or name == 'Blizzard_UIPanels_Game' or name == 'Blizzard_FrameXML' then
            self:SuppressBlizzardLoot()
        end
        return
    elseif event == 'PLAYER_REGEN_ENABLED' then
        self:BuildPanel()
        self:InitializeEditMode()
        self:SuppressBlizzardLoot()
    else
        self.historyDirty = true
    end
    self:QueueRefresh()
end

loot:Enable()
