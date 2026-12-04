local _, addon = ...
local loot = addon.LootRolls
local URGENT_SECONDS = 30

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
    local frame = CreateFrame('Button', 'CouchModeLootRollBadge', UIParent)
    frame:SetSize(64, 36)
    self:ApplyDefaultPosition('badge', frame)
    frame:SetFrameStrata('LOW')
    frame:SetClampedToScreen(true)
    frame:SetAttribute('nodeignore', true)
    if SmartNavigation_MarkFrameIgnored then SmartNavigation_MarkFrameIgnored(frame) end
    frame:RegisterForClicks('LeftButtonUp')
    frame:SetScript('OnClick', function() self:TogglePanel() end)

    local icon = frame:CreateTexture(nil, 'ARTWORK')
    icon:SetSize(28, 28)
    icon:SetPoint('LEFT', 4, 0)
    icon:SetTexture(self.badgeIcon)
    frame.icon = icon

    local glow = frame:CreateTexture(nil, 'BACKGROUND')
    glow:SetTexture('Interface\\Buttons\\WHITE8X8')
    glow:SetSize(32, 32)
    glow:SetPoint('CENTER', icon, 'CENTER')
    -- The icon covers the center of its enlarged silhouette.
    local outlineMask = frame:CreateMaskTexture()
    outlineMask:SetTexture(self.badgeIcon, 'CLAMPTOBLACKADDITIVE', 'CLAMPTOBLACKADDITIVE')
    outlineMask:SetAllPoints(glow)
    glow:AddMaskTexture(outlineMask)
    glow:Hide()
    frame.glow = glow

    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping('BOUNCE')
    local fade = pulse:CreateAnimation('Alpha')
    fade:SetFromAlpha(0.12)
    fade:SetToAlpha(0.68)
    fade:SetDuration(0.55)
    fade:SetSmoothing('IN_OUT')
    frame.pulse = pulse
    local text = addon.Media.CreateFontString(frame, 'OVERLAY', 'GameFontNormalLarge')
    text:SetPoint('LEFT', icon, 'RIGHT', 5, 0)
    frame.text = text
    frame:SetScript('OnEnter', function()
        if self.layoutEditing then return end
        GameTooltip:SetOwner(frame, 'ANCHOR_TOPLEFT')
        GameTooltip:SetText(frame.preview and (self.title .. ' · Preview') or self.title)
        GameTooltip:AddLine(frame.tooltip, 1, 1, 1)
        GameTooltip:Show()
    end)
    frame:SetScript('OnLeave', function() if GameTooltip:IsOwned(frame) then GameTooltip:Hide() end end)
    frame:SetScript('OnHide', function()
        pulse:Stop()
        if GameTooltip:IsOwned(frame) then GameTooltip:Hide() end
    end)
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
    local hasPending = #pending > 0
    local seconds = hasPending and self:GetRemaining(pending[1])
    local urgent = hasPending and seconds < URGENT_SECONDS
    local count = hasPending and #pending or #waiting
    frame:SetShown(count > 0 or self.layoutEditing == true)
    frame.icon:SetDesaturated(not hasPending and not self.layoutEditing)
    frame.text:SetText(count == 0 and self.layoutEditing and 1 or count)
    frame.glow:SetShown(hasPending)
    if hasPending then
        if urgent then
            frame.glow:SetVertexColor(1, 0.14, 0.11)
        else
            frame.glow:SetVertexColor(1, 0.82, 0.16)
        end
        if not frame.pulse:IsPlaying() then frame.pulse:Play() end
    elseif frame.pulse:IsPlaying() then
        frame.pulse:Stop()
    end
    if urgent then
        frame.text:SetTextColor(1, 0.58, 0.34)
    elseif hasPending or self.layoutEditing then
        frame.text:SetTextColor(1, 0.82, 0.44)
    else
        frame.text:SetTextColor(0.64, 0.71, 0.79)
    end
    if hasPending then
        frame.tooltip = ('%d to roll · %ds left on the next item'):format(count, math.ceil(seconds))
    else
        frame.tooltip = ('%d waiting for results'):format(count)
    end
    local countChanged = self:GetPendingCount() ~= livePending
    self.pendingCount = livePending
    local available = self:CanOpenFromRing()
    if countChanged or self.ringAvailable ~= available then
        self.ringAvailable = available
        local ring = addon.Chat and addon.Chat.composerRing
        if ring and ring:IsShown() and ring.page == 'main' then addon.Chat:RefreshComposerRingSlices() end
    end
end
