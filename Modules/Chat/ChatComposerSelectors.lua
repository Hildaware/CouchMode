-- Display-only footer labels and the controller-driven language/channel picker.
local _, addon = ...
local chat = addon.Chat
local Input = addon.ChatInput
local function db() return addon.db.profile.chat end
local ROWS = 6

local function footerLabel(parent)
    local label = parent:CreateFontString(nil, 'ARTWORK')
    label:SetFont(addon.Media.ResolveFont(db().msgFontFace, 'Arial Narrow'), 16, '')
    label:SetTextColor(0.87, 0.84, 0.76)
    label:SetJustifyH('LEFT')
    label:SetWordWrap(false)
    return label
end

function chat:BuildComposerSelectors()
    local frame = self.composer
    frame.language = footerLabel(frame.footer)
    frame.destination = footerLabel(frame.footer)
    -- Keep the destination's existing weight and channel color.
    frame.destination:SetShadowColor(0.87, 0.84, 0.76, 1)
    frame.destination:SetShadowOffset(0.65, 0)

    local panel = self:BuildComposerChannelPicker(frame, frame.views.keyboard:GetWidth(), true)
    panel:SetPoint('BOTTOMLEFT', frame.footer, 'TOPLEFT', 0, 8)
    -- Native language lists can change through spells and faction/race changes.
    panel:SetScript('OnEvent', function()
        if not chat:IsComposerOpen() then return end
        if panel:IsShown() then chat:SetComposerSelectorKind(frame.selectorKind) end
        chat:RefreshComposerFooter()
    end)
    for _, event in ipairs({ 'LANGUAGE_LIST_CHANGED', 'CAN_PLAYER_SPEAK_LANGUAGE_CHANGED' }) do
        addon.Utils.RegisterEventIfValid(panel, event)
    end
    self:RefreshComposerFooter()
end

function chat:BuildComposerChannelPicker(frame, width, withTabs)
    local rowTop = withTabs and 44 or 8
    local panel = CreateFrame('Frame', nil, frame, 'BackdropTemplate')
    panel:SetSize(width, rowTop + ROWS * 36 + (withTabs and 12 or 4))
    panel:SetFrameLevel(frame:GetFrameLevel() + 5)
    panel:SetBackdrop({ bgFile = 'Interface\\Buttons\\WHITE8X8',
        edgeFile = 'Interface\\Buttons\\WHITE8X8', edgeSize = 1 })
    panel:SetBackdropColor(0.035, 0.045, 0.065, 1)
    panel:SetBackdropBorderColor(0.65, 0.54, 0.32, 1)
    panel:EnableMouse(true)
    panel:Hide()
    -- Retain this shared popup reference for keyboard/pointer input suppression.
    frame.channels = panel
    if withTabs then
        frame.selectorTabs = {}
        local tabWidth = (width - 92) / 2
        for index, kind in ipairs({ 'language', 'channel' }) do
            local selectorKind = kind
            local tab = self:ComposerButton(panel, kind == 'language' and (LANGUAGE or 'Language') or (CHANNEL or 'Channel'),
                tabWidth, 28, function() chat:SetComposerSelectorKind(selectorKind) end)
            tab:SetPoint('TOPLEFT', 16 + (index - 1) * (tabWidth + 60), -8)
            frame.selectorTabs[kind] = tab
        end
        panel.tabHint = addon.Components.GamepadIcons.CreateGroup(panel, { size = 22, separator = '/' })
        panel.tabHint:SetPoint('TOP', 0, -11)
        panel.tabHint:SetKeys({ 'PADDLEFT', 'PADDRIGHT' })
    end
    frame.channelButtons = {}
    frame.channelIndex, frame.channelFirst = 1, 1
    for slot = 1, ROWS do
        local index = slot
        local button = self:ComposerButton(panel, '', width - 32, 32, function()
            frame.channelIndex = frame.channelFirst + index - 1
            chat:ChooseComposerChannel(frame)
        end)
        button.label:SetFont(addon.Media.ResolveFont(db().msgFontFace, 'Arial Narrow'), 18, '')
        button:SetPoint('TOPLEFT', 16, -rowTop - (slot - 1) * 36)
        frame.channelButtons[slot] = button
    end
    panel:SetScript('OnMouseWheel', function(_, delta) chat:MoveComposerChannelSelection(frame, -delta) end)
    panel:EnableMouseWheel(true)
    return panel
end

function chat:RefreshComposerFooter()
    local frame = self.composer
    local name, id = Input:GetLanguage()
    local languageText = self:LanguageIcon(id, 18) .. ' ' .. (name or LANGUAGE or 'Language')
    if languageText ~= frame.languageText then
        frame.languageText = languageText
        frame.language:SetText(languageText)
        local width = frame.language:GetUnboundedStringWidth()
        frame.language:SetWidth(math.min(frame.footer:GetWidth() * 0.4, math.max(1, width)))
    end
    local draft = Input:CaptureDraft()
    frame.destination:SetText('Channel: ' .. Input:GetDestinationLabel(false, draft))
    local r, g, b = Input:GetDestinationColor(draft)
    frame.destination:SetTextColor(r, g, b)
    frame.destination:SetShadowColor(r, g, b, 1)
end

local function sameDestination(left, right)
    if not right or left.chatType ~= right.chatType then return false end
    if left.chatType == 'CHANNEL' then return left.channel == right.channel end
    if left.chatType == 'WHISPER' or left.chatType == 'BN_WHISPER' then return left.target == right.target end
    return true
end

function chat:SetComposerSelectorKind(kind, frame)
    frame = frame or self.composer
    local inComposer = frame == self.composer
    if inComposer then self:ResetComposerHeldInput(true) end
    frame.selectorKind = kind
    frame.destinations = kind == 'language' and Input:GetLanguages() or Input:GetDestinations()
    frame.channelIndex, frame.channelFirst = 1, 1
    local draft, languageID
    if kind == 'language' then
        languageID = select(2, Input:GetLanguage())
    else
        draft = inComposer and Input:CaptureDraft() or self:GetComposerDraft()
    end
    for index, entry in ipairs(frame.destinations) do
        if (kind == 'language' and entry.id == languageID)
            or (kind == 'channel' and sameDestination(entry, draft)) then
            frame.channelIndex = index
            break
        end
    end
    if frame.selectorTabs then
        for selectorKind, tab in pairs(frame.selectorTabs) do
            self:HighlightComposerButton(tab, kind == selectorKind)
        end
    else
        frame.channels:SetHeight(12 + math.min(ROWS, #frame.destinations) * 36)
    end
    self:RefreshComposerChannels(frame)
end

function chat:ToggleComposerSelector(kind)
    if self.composerView == 'emotes' then return end
    local frame = self.composer
    if frame.channels:IsShown() and frame.selectorKind == kind then frame.channels:Hide(); return end
    self:SetComposerSelectorKind(kind)
    frame.channels:Show()
end

function chat:ToggleComposerChannels()
    self:ToggleComposerSelector('channel')
end

function chat:MoveComposerChannelSelection(frame, dy)
    local count = #frame.destinations
    if count > 0 then frame.channelIndex = ((frame.channelIndex - 1 + dy) % count) + 1 end
    self:RefreshComposerChannels(frame)
end

function chat:RefreshComposerChannels(frame)
    if frame.channelIndex < frame.channelFirst then frame.channelFirst = frame.channelIndex end
    if frame.channelIndex >= frame.channelFirst + ROWS then frame.channelFirst = frame.channelIndex - ROWS + 1 end
    for slot, button in ipairs(frame.channelButtons) do
        local index = frame.channelFirst + slot - 1
        local entry = frame.destinations[index]
        button:SetShown(entry ~= nil)
        local icon = entry and frame.selectorKind == 'language' and (self:LanguageIcon(entry.id, 20) .. ' ') or ''
        button.label:SetText(entry and (icon .. entry.label) or '')
        self:HighlightComposerButton(button, index == frame.channelIndex)
    end
end

function chat:ChooseComposerChannel(frame)
    frame = frame or self.composer
    local entry = frame.destinations[frame.channelIndex]
    if not entry then return end
    if frame.selectorKind == 'language' then
        if not Input:SelectLanguage(entry) then
            self:SetComposerStatus('That language is no longer available.')
            self:SetComposerSelectorKind('language')
            return
        end
    else
        -- Recheck availability; group/channel membership can change while choosing.
        local available = false
        for _, current in ipairs(Input:GetDestinations()) do
            if sameDestination(current, entry) then
                available = true; break
            end
        end
        if not available then
            local message = 'That destination is no longer available.'
            if frame == self.composerRing then frame.status:SetText(message)
            else self:SetComposerStatus(message) end
            self:SetComposerSelectorKind('channel', frame)
            return
        end
        Input:SelectDestination(entry)
    end
    frame.channels:Hide()
    if frame == self.composerRing then
        local draft = self.composerDraft
        if draft then draft.chatType, draft.target, draft.channel = entry.chatType, entry.target, entry.channel end
        self:RefreshComposerRingDestination()
        frame.status:SetText('')
    else
        self:RefreshComposerFooter()
        self:SetComposerStatus('')
    end
end
