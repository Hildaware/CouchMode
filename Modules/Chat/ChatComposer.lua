-- The composer owns a temporary presentation of the existing Blizzard edit box.
local _, addon = ...
local chat = addon.Chat
local Input = addon.ChatInput
local Metal = addon.Components.Metal
local function db() return addon.db.profile.chat end
local INSET, HEADER_HEIGHT, HEADER_GAP = 16, 30, 10
local KEYBOARD_TOP = INSET + HEADER_HEIGHT + HEADER_GAP
local FOOTER_HEIGHT, FOOTER_GAP = 24, 8
local LEGEND_GAP = 16
chat.composer = nil
chat.composerDraft = nil
chat.composerView = 'replies'
chat.composerActive = false
chat.composerClosing = false
chat.composerSubmitting = false
chat.composerAttached = false

function chat:IsComposerOpen()
    return self.composer and self.composer:IsShown() or false
end

local function setLabelFont(label, font, size)
    if not label:SetFont(font, size, '') then
        label:SetFontObject(GameFontHighlight)
    end
end

function chat:ComposerButton(parent, label, width, height, action)
    local button = CreateFrame('Button', nil, parent)
    button:SetSize(width, height)
    addon.Components.NineSliceButton.Apply(button,
        'common-button-square-gray-up', 'common-button-square-gray-down')
    button.label = addon.Media.CreateFontString(button, 'ARTWORK', 'GameFontHighlight')
    setLabelFont(button.label, addon.Media.ResolveFont(db().msgFontFace, 'Arial Narrow'), 20)
    button.label:SetPoint('TOPLEFT', 5, -3)
    button.label:SetPoint('BOTTOMRIGHT', -5, 3)
    button.label:SetJustifyH('CENTER')
    button.label:SetJustifyV('MIDDLE')
    button.label:SetText(label)
    button:HookScript('OnEnable', function(self)
        chat:HighlightComposerButton(self, self.composerSelected)
    end)
    button:HookScript('OnDisable', function(self)
        chat:HighlightComposerButton(self, self.composerSelected)
    end)
    button:RegisterForClicks('LeftButtonUp')
    button:SetScript('OnClick', function()
        if not chat.composerActive then chat:ResumeComposer() end
        action()
    end)
    self:HighlightComposerButton(button, false)
    return button
end

function chat:HighlightComposerButton(button, selected)
    button.composerSelected = selected
    if not button:IsEnabled() then
        button:UnlockHighlight()
        button.label:SetTextColor(DISABLED_FONT_COLOR:GetRGB())
    elseif selected then
        button:LockHighlight()
        button.label:SetTextColor(HIGHLIGHT_FONT_COLOR:GetRGB())
    else
        button:UnlockHighlight()
        button.label:SetTextColor(NORMAL_FONT_COLOR:GetRGB())
    end
end

function chat:ApplyComposerLayout()
    local frame = self.composer
    if not frame then return end
    local resuming = frame.resume and frame.resume:IsShown()
    local status = frame.status and frame.status:GetText()
    local hasFooter = self.composerView ~= 'emotes'
    local viewTop = self.composerView == 'keyboard' and KEYBOARD_TOP or INSET
    local extraHeight = (resuming or (status and status ~= '')) and 32 or 0
    frame.footer:SetShown(hasFooter)
    frame.footer:ClearAllPoints()
    frame.footer:SetPoint('BOTTOMLEFT', INSET, INSET + extraHeight)
    frame.footer:SetPoint('BOTTOMRIGHT', -INSET, INSET + extraHeight)
    frame.language:ClearAllPoints()
    frame.language:SetPoint('TOPLEFT')
    frame.language:SetPoint('BOTTOMLEFT')
    frame.destination:ClearAllPoints()
    frame.destination:SetPoint('TOPLEFT', frame.language, 'TOPRIGHT', 16, 0)
    frame.destination:SetPoint('BOTTOMRIGHT', frame.footer, 'BOTTOMRIGHT', self.composerView == 'replies' and -110 or 0, 0)
    frame.replyCount:SetShown(self.composerView == 'replies' and #self:GetQuickReplies() > 0)
    local viewHeight = frame.views[self.composerView]:GetHeight()
    local height = viewTop + viewHeight + INSET
        + (hasFooter and FOOTER_HEIGHT + FOOTER_GAP or 0) + extraHeight
    local legendHeight = frame.legend and frame.legend:GetHeight() or 44
    local totalHeight = height + LEGEND_GAP + legendHeight + Metal.BORDER_OUTSET
    local scale = math.min(1, UIParent:GetWidth() * 0.94 / frame:GetWidth(),
        UIParent:GetHeight() * 0.55 / totalHeight)
    frame:SetHeight(height)
    frame:SetScale(scale)
    frame:ClearAllPoints()
    -- Reserve the floating legend's measured height so its bottom stays on screen.
    frame:SetPoint('BOTTOM', UIParent, 'BOTTOM', 0, 20 / scale + LEGEND_GAP + legendHeight)
    if frame.status then frame.status:SetShown(not resuming) end
end

function chat:SetComposerStatus(text)
    if self.composer then self.composer.status:SetText(text or '') end
    self:ApplyComposerLayout()
end

function chat:BuildComposer()
    if self.composer then return true end
    -- Propagation flags are restricted in combat. Never create a partially
    -- configured capture frame; OnEnable schedules initialization after combat.
    if InCombatLockdown() then return false end
    local contentWidth = self.COMPOSER_KEYBOARD_WIDTH
    local contentHeight = self.COMPOSER_KEYBOARD_HEIGHT + 6
    local frame = CreateFrame('Frame', 'CouchModeChatComposer', UIParent, 'BackdropTemplate')
    frame:SetSize(contentWidth + INSET * 2, KEYBOARD_TOP + contentHeight + INSET)
    frame:SetFrameStrata('FULLSCREEN_DIALOG')
    frame:SetClampedToScreen(true)
    frame:SetBackdrop({ bgFile = 'Interface\\Buttons\\WHITE8X8' })
    frame:SetBackdropColor(0.025, 0.035, 0.055, 0.75)
    frame:EnableMouse(true)
    frame:Hide()
    -- Escape support makes this frame discoverable through UISpecialFrames.
    -- The composer owns controller navigation; exclude its entire subtree
    -- from ConsolePort's node scanner, including unlimited UI scanning.
    frame:SetAttribute('nodeignore', true)
    if _G.ConsolePort and ConsolePort.RemoveInterfaceCursorFrame then
        ConsolePort:RemoveInterfaceCursorFrame(frame)
    end
    table.insert(UISpecialFrames, frame:GetName())
    self.composer = frame

    local border = CreateFrame('Frame', nil, frame)
    border:SetFrameLevel(frame:GetFrameLevel() + 2)
    border:EnableMouse(false)
    Metal.PositionBorderFrame(border, frame, Metal.BORDER_OUTSET)
    frame.borders = Metal.CreateBorderTextures(border, border)
    Metal.ApplyBorderTextures(frame.borders, true, 1, 1, 1, 1, Metal.BORDER_SIZE)

    frame.inputAnchor = CreateFrame('Frame', nil, frame)
    frame.inputAnchor:SetPoint('TOPLEFT', frame, 'TOPLEFT', INSET, -INSET)
    frame.inputAnchor:SetPoint('TOPRIGHT', frame, 'TOPRIGHT', -INSET, -INSET)
    frame.inputAnchor:SetHeight(HEADER_HEIGHT)
    local inputBG = frame.inputAnchor:CreateTexture(nil, 'BACKGROUND')
    inputBG:SetAllPoints()
    inputBG:SetColorTexture(0.12, 0.13, 0.16, 1)

    frame.footer = CreateFrame('Frame', nil, frame)
    frame.footer:SetPoint('BOTTOMLEFT', INSET, INSET)
    frame.footer:SetPoint('BOTTOMRIGHT', -INSET, INSET)
    frame.footer:SetHeight(FOOTER_HEIGHT)
    frame.footer:EnableMouse(false)
    local divider = frame.footer:CreateTexture(nil, 'BORDER')
    divider:SetPoint('BOTTOMLEFT', frame.footer, 'TOPLEFT', 0, 4)
    divider:SetPoint('BOTTOMRIGHT', frame.footer, 'TOPRIGHT', 0, 4)
    divider:SetHeight(1)
    divider:SetColorTexture(0.5, 0.42, 0.27, 0.35)

    frame.views = {}
    for _, name in ipairs({ 'keyboard', 'replies', 'emotes' }) do
        local view = CreateFrame('Frame', nil, frame)
        view:SetPoint('TOPLEFT', INSET, name == 'keyboard' and -KEYBOARD_TOP or -INSET)
        view:SetSize(contentWidth, contentHeight)
        view:Hide()
        frame.views[name] = view
    end
    self:BuildComposerKeyboard(frame.views.keyboard)
    self:BuildComposerReplies(frame.views.replies)
    self:BuildComposerEmotes(frame.views.emotes)
    self:BuildComposerSelectors()

    frame.status = addon.Media.CreateFontString(frame, 'OVERLAY', 'GameFontHighlight')
    frame.status:SetPoint('BOTTOMLEFT', 20, 20)
    frame.status:SetPoint('BOTTOMRIGHT', -20, 20)
    frame.status:SetTextColor(1, 0.80, 0.35)
    frame.resume = self:ComposerButton(frame, 'Resume controller input', 360, 30,
        function() chat:ResumeComposer() end)
    frame.resume:SetPoint('BOTTOM', 0, 12)
    frame.resume:Hide()

    frame.legend = addon.Components.GamepadLegend.Create(frame, {
        name = 'CouchModeComposerLegend', displayOnly = true, centered = true, singleRow = true, gap = LEGEND_GAP,
        prompts = {
            { keys = { 'PAD1' }, label = function() return chat.composerView == 'emotes' and 'Perform' or 'Select' end,
                sizingLabels = { 'Select', 'Perform' } },
            { keys = { 'PAD2' }, label = CLOSE or 'Close' },
            { keys = { 'PAD3' }, label = 'Delete', show = function() return chat.composerView == 'keyboard' end },
            { keys = { 'PAD4' }, label = 'Space', show = function() return chat.composerView == 'keyboard' end },
            { keys = { 'PADLTRIGGER' }, label = 'Shift', show = function() return chat.composerView == 'keyboard' end },
            { keys = { 'PADRTRIGGER' }, label = 'Send', show = function() return chat.composerView ~= 'emotes' end },
            { keys = { 'PADLSTICK' }, label = 'Channel', show = function() return chat.composerView ~= 'emotes' end },
            { keys = { 'PADRSTICK' }, label = 'Symbols', show = function() return chat.composerView == 'keyboard' end },
        },
    })
    frame.legend:SetMaxWidth(contentWidth)
    self:BuildComposerController(frame)
    frame:SetScript('OnUpdate', function(_, elapsed) chat:UpdateComposer(elapsed) end)
    frame:SetScript('OnHide', function()
        if not chat.composerClosing then chat:CloseComposer() end
    end)
    self:ApplyComposerLayout()
    return true
end

local function showView(self, view)
    local frame = self.composer
    self.composerView = view
    frame.channels:Hide()
    for name, panel in pairs(frame.views) do
        panel:SetShown(name == view)
    end
    Input:SetComposerInputShown(view == 'keyboard')
    -- Reapply the configured font once the page is visible, after login-time construction.
    local font = addon.Media.ResolveFont(db().msgFontFace, 'Arial Narrow')
    if view == 'keyboard' then
        for _, row in ipairs(frame.keyboardRows) do
            for _, button in ipairs(row) do
                setLabelFont(button.label, font, 20)
            end
        end
    elseif view == 'replies' then
        for _, button in ipairs(frame.replyButtons) do
            setLabelFont(button.label, font, 17)
        end
        setLabelFont(frame.replyCount, font, 14)
        self:RefreshComposerReplies()
    end
    frame.legend:Refresh()
end

function chat:GetComposerDraft()
    local draft = Input:CaptureDraft()
    if draft and draft.text == '' and self.composerDraft then return self.composerDraft end
    return draft
end

function chat:OpenComposer(view)
    if not db().enabled or not self.panel then return end
    if self:IsComposerOpen() then
        if view then showView(self, view) end
        self:ResumeComposer()
        return
    end
    if not self:BuildComposer() then
        print('CouchMode: the chat composer will be available after combat ends.')
        return
    end
    -- Finish history dismissal now so its capture cannot compete with typing.
    if self.historyFrame then self.historyFrame:Hide() end
    local draft = self:GetComposerDraft()
    if not draft then return end
    if not Input:BeginComposer(self.composer.inputAnchor,
        function() chat:OnComposerEnterPressed() end, function() chat:CloseComposer() end) then return end
    self:CloseComposerRing(true)
    self.composerAttached = true
    self.composerClosing = false
    self.composer:Show()
    self.composer.keyRow, self.composer.keyColumn = 3, 5
    self.composer.keyboardPointerActive = true
    self.composer.keyboardPointerX, self.composer.keyboardPointerY = 0, 0
    showView(self, view or 'replies')
    Input:RestoreDraft(draft)
    self:ResumeComposer()
    self.composer.legend:Show()
    self:Touch()
end

function chat:ResumeComposer()
    if not self:IsComposerOpen() then return end
    if self.composerView == 'keyboard' then Input:Focus() end
    self.composerActive = true
    self.composer.resumeRequired = false
    self.composer.resume:Hide()
    self:ResetComposerHeldInput()
    self:SeedComposerHeldInput(self.composer)
    self.composer.drain:Hide()
    self.composer.capture:Show()
    self:SetComposerStatus('')
end

function chat:SuspendComposer(requireResume)
    if not self.composer then return end
    self.composerActive = false
    self.composer.resumeRequired = requireResume == true
    self:ResetComposerHeldInput()
    self.composer.capture:Hide()
    self.composer.resume:Show()
    self:ApplyComposerLayout()
end

function chat:CloseComposer(discardDraft)
    self:CloseComposerRing()
    if not self.composer or self.composerClosing then return end
    if not self.composerAttached then return end
    self.composerClosing = true
    if not discardDraft then self.composerDraft = Input:CaptureDraft() end
    self.composerActive = false
    self:ResetComposerHeldInput()
    self.composer.capture:Hide()
    self.composer.channels:Hide()
    self.composer.legend:Hide()
    self.composer.caps, self.composer.symbols = false, false
    local editBox = Input:GetEditBox()
    if editBox then editBox:SetText('') end
    Input:Deactivate()
    Input:EndComposer()
    self.composerAttached = false
    self.composer:Hide()
    self.composerClosing = false
    self:DrainComposerInput()
    self:Touch()
end

function chat:SubmitComposer()
    if not self:IsComposerOpen() or self.composerSubmitting then return end
    if self.composer.channels:IsShown() then return end
    local editBox = Input:GetEditBox()
    if not editBox or not editBox:GetText():match('%S') then return end
    if not Input:DestinationAvailable() then
        self:SetComposerStatus('This destination is unavailable. Choose a channel before sending.')
        return
    end
    local draft = Input:CaptureDraft()
    Input:ResetSubmission()
    self.composerSubmitting = true
    -- Sending stays within the hardware-event callback; never defer it to a timer.
    local ok, err = Input:ExecuteNativeEnter()
    self.composerSubmitting = false
    self:FinishComposerSubmission(draft, ok, err)
end

-- Physical Enter already ran Blizzard's handler before the observer fires.
function chat:OnComposerEnterPressed()
    if self.composerSubmitting or not self:IsComposerOpen() then return end
    self:FinishComposerSubmission(Input:GetPendingSubmissionDraft(), true)
end

function chat:FinishComposerSubmission(draft, ok, err)
    local editBox = Input:GetEditBox()
    local submitted, tracked, blocked = Input:DidSubmit()
    Input:ResetSubmission()
    if blocked then
        Input:RestoreDraft(draft)
        self:SetComposerStatus('Blizzard blocked sending. Your draft has been kept.')
        Input:Focus()
        return
    end
    if not ok then
        if submitted then
            -- Native cleanup can fail after sending; never retain a sent draft.
            self.composerDraft = nil
            self:CloseComposer(true)
        else
            Input:RestoreDraft(draft)
            self:SetComposerStatus('Unable to send. Your draft has been kept.')
        end
        geterrorhandler()(err)
        return
    end
    -- Smart-whisper autocomplete can clear the text when it selects a recipient.
    -- Observe the native send path rather than treating an empty box as a send.
    if tracked and not submitted then Input:Focus(); return end
    -- Native IM/gamepad styles can retain text even after a successful send.
    if not tracked and editBox:GetText() ~= '' then return end
    self.composerDraft = nil
    self:CloseComposer(true)
end

function chat:UpdateComposer(elapsed)
    if self.composerSubmitting or self.composerClosing then return end
    Input:KeepComposerLayer()
    local ownsInput
    if self.composerView == 'keyboard' then ownsInput = Input:HasFocus()
    else
        local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
        ownsInput = focus == nil
    end
    if self.composerActive and not ownsInput then self:SuspendComposer() end
    if not self.composerActive and not self.composer.resumeRequired and ownsInput then
        self:ResumeComposer()
    end
    if self.composerActive then self:UpdateComposerHeldInput(elapsed) end
    self:UpdateComposerKeyboardPointer()
    if self.composerView ~= 'emotes' then
        self:RefreshComposerFooter()
    end
end

function chat:OnComposerProfileChanged()
    self:CloseComposer()
    self.composerDraft = nil
    self.quickReplyOptionIndex = 1
    if self.composer then self:RefreshComposerReplies() end
end
