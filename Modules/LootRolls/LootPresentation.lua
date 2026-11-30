local _, addon = ...
local loot = addon.LootRolls

local function hideDesktopRolls()
    local container = _G.GroupLootContainer
    if not container or not GroupLootContainer_RemoveFrame then return end
    -- Closing with cancellingAll avoids promoting queued cards. Other users
    -- of the container, such as bonus rolls, keep their own frames and state.
    if container.waitingRolls then wipe(container.waitingRolls) end
    for index = 1, (NUM_GROUP_LOOT_FRAMES or 4) do
        local frame = _G['GroupLootFrame' .. index]
        if frame and frame:IsShown() then GroupLootContainer_RemoveFrame(container, frame, true) end
    end
end

function loot:SuppressBlizzardLoot()
    if not self.panel then return end
    -- The dispatcher also owns confirmations; only take over the roll prompt.
    if not self.suppressedStart and GameEvent and GameEvent.UnregisterInternalEvent
        and GameEvent.HandleStartLootRoll then
        GameEvent.UnregisterInternalEvent('START_LOOT_ROLL')
        self.suppressedStart = true
    end
    if not self.suppressedRefresh and GroupLootContainer_RefreshRolls then
        hooksecurefunc('GroupLootContainer_RefreshRolls', hideDesktopRolls)
        self.suppressedRefresh = true
        hideDesktopRolls()
    end
    local panel = _G.GamepadGroupLootRollFrame
    if panel and not self.suppressedGamepad and InputUtil and InputUtil.RegisterGamepadInit then
        -- This panel has its own event path, independent of the dispatcher.
        -- Prevent mode switches from registering its auto-focus path again.
        panel:UnregisterEvent('START_LOOT_ROLL')
        panel:UnregisterEvent('PLAYER_ENTERING_WORLD')
        InputUtil.RegisterGamepadInit(panel, function() end)
        panel:Hide()
        self.suppressedGamepad = true
    end
    local history = _G.GroupLootHistoryFrame
    if history and history.ShouldAutoOpen and history:ShouldAutoOpen()
        and history:IsEventRegistered('LOOT_HISTORY_GO_TO_ENCOUNTER') then
        history:UnregisterEvent('LOOT_HISTORY_GO_TO_ENCOUNTER')
    end
end

function loot:BuildBadge()
    if self.badge then return end
    local frame = CreateFrame('Button', 'CouchModeLootRollBadge', UIParent, 'BackdropTemplate')
    frame:SetSize(82, 36)
    frame:SetPoint('BOTTOMRIGHT', UIParent, 'BOTTOMRIGHT', -32, 230)
    frame:SetFrameStrata('LOW')
    frame:SetAttribute('nodeignore', true)
    if SmartNavigation_MarkFrameIgnored then SmartNavigation_MarkFrameIgnored(frame) end
    frame:SetBackdrop({ bgFile = 'Interface\\Buttons\\WHITE8X8', edgeFile = 'Interface\\Buttons\\WHITE8X8', edgeSize = 1 })
    frame:SetBackdropColor(0.045, 0.055, 0.075, 0.92)
    frame:SetHighlightTexture('Interface\\Buttons\\ButtonHilight-Square', 'ADD')
    frame:RegisterForClicks('LeftButtonUp')
    frame:SetScript('OnClick', function() self:TogglePanel() end)

    local icon = frame:CreateTexture(nil, 'ARTWORK')
    icon:SetSize(28, 28)
    icon:SetPoint('LEFT', 7, 0)
    icon:SetTexture(self.badgeIcon)
    frame.icon = icon
    local text = frame:CreateFontString(nil, 'OVERLAY', 'GameFontNormalLarge')
    text:SetPoint('CENTER', 15, 0)
    frame.text = text
    frame:SetScript('OnEnter', function()
        GameTooltip:SetOwner(frame, 'ANCHOR_TOPLEFT')
        GameTooltip:SetText(frame.preview and (self.title .. ' · Preview') or self.title)
        GameTooltip:AddLine(frame.tooltip, 1, 1, 1)
        GameTooltip:Show()
    end)
    frame:SetScript('OnLeave', function() if GameTooltip:IsOwned(frame) then GameTooltip:Hide() end end)
    frame:SetScript('OnHide', function() if GameTooltip:IsOwned(frame) then GameTooltip:Hide() end end)
    frame:Hide()
    self.badge = frame
end

function loot:GetPendingCount()
    return self.pendingCount or 0
end

function loot:RefreshBadge()
    local frame = self.badge
    if not frame then return end
    local pending, waiting = self:GetActiveRows()
    local livePending = #pending
    frame.preview = self.preview ~= nil and livePending == 0 and #waiting == 0
    if frame.preview then pending, waiting = self:GetActiveRows(self.preview.rolls) end
    local urgent = pending[1] and self:GetRemaining(pending[1]) <= 15
    local hasPending = #pending > 0
    local count = hasPending and #pending or #waiting
    frame:SetShown(count > 0)
    frame.icon:SetDesaturated(not hasPending)
    frame.text:SetText(count)
    if urgent then
        frame:SetBackdropBorderColor(1, 0.44, 0.21, 1)
        frame.text:SetTextColor(1, 0.58, 0.34)
    elseif hasPending then
        frame:SetBackdropBorderColor(0.75, 0.57, 0.27, 1)
        frame.text:SetTextColor(1, 0.82, 0.44)
    else
        frame:SetBackdropBorderColor(0.34, 0.39, 0.47, 1)
        frame.text:SetTextColor(0.64, 0.71, 0.79)
    end
    if hasPending then
        frame.tooltip = ('%d to roll · %ds left on the next item'):format(count, math.ceil(self:GetRemaining(pending[1])))
    else
        frame.tooltip = ('%d waiting for results'):format(count)
    end
    if self.pendingCount ~= livePending then
        self.pendingCount = livePending
        local ring = addon.Chat and addon.Chat.composerRing
        if ring and ring:IsShown() and ring.page == 'main' then addon.Chat:RefreshComposerRingSlices() end
    end
end
