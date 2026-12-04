local _, addon = ...
local chat = addon.Chat
local Input = addon.ChatInput
local function db() return addon.db.profile.chat end

local SLICE_COUNT, SLICE_ANGLE = 8, math.pi / 4
local LOOT_SLICE, HISTORY_SLICE = 2, 6
local BOTTOM_SLICE = 7
local WHEEL_SIZE, SLICE_RADIUS = 520, 150
local REPLY_PREVIEW_WIDTH, REPLY_PREVIEW_HEIGHT = 180, 64
local directions = {
    PADDRIGHT = { 1, 0 }, PADDUP = { 0, 1 },
    PADDLEFT = { -1, 0 }, PADDDOWN = { 0, -1 },
}
local entries = {
    [1] = { label = 'Target Menu', atlas = 'gamepad-radial-icon-social', fallback = 132212 },
    [LOOT_SLICE] = { label = LOOT or 'Loot', atlas = 'lootroll-toast-icon-need-up',
        fallback = 'Interface\\Buttons\\UI-GroupLoot-Dice-Up' },
    [3] = { label = 'Keyboard', atlas = 'gamepad-radial-icon-macros-down', fallback = 134939 },
    [5] = { label = 'Quick Replies', atlas = 'gamepad-radial-icon-chat', fallback = 134377 },
    [HISTORY_SLICE] = { label = 'Chat History', atlas = 'gamepad-radial-icon-quests',
        fallback = 'Interface\\Icons\\INV_Misc_Book_09' },
    [7] = { label = 'Emotes', atlas = 'gamepad-radial-icon-emotes-down', fallback = 3750314 },
}
local submenuTitles = {
    emotes = 'Emotes',
    replies = 'Quick Reply',
}
local browseAll = { label = 'Browse All', atlas = 'gamepad-radial-icon-collections-down', fallback = 134939 }

local function getPageEntries(page)
    if page == 'main' then return entries end
    local pageEntries, count
    if page == 'emotes' then
        pageEntries, count = chat:GetComposerRingEmotes(SLICE_COUNT - 1)
    else
        local replies = chat:GetQuickReplies()
        pageEntries, count = {}, #replies
        local limit = count > SLICE_COUNT and SLICE_COUNT - 1 or count
        for index = 1, limit do
            local phrase = replies[index]
            pageEntries[index] = { phrase = phrase, label = phrase:gsub('|', '||') }
        end
    end
    if count > SLICE_COUNT then
        pageEntries[SLICE_COUNT] = pageEntries[BOTTOM_SLICE]
        pageEntries[BOTTOM_SLICE] = browseAll
    end
    return pageEntries
end

local function applyAtlas(texture, atlas, useAtlasSize)
    if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)) then return false end
    -- Slice textures are reused for both atlas icons and cropped emote sheets.
    texture:SetAtlas(atlas, useAtlasSize == true, nil, true)
    return true
end

local function sliceIndex(x, y)
    return math.floor(math.atan2(y, x) / SLICE_ANGLE + 0.5) % SLICE_COUNT + 1
end

function chat:IsComposerRingOpen()
    local ring = self.composerRing
    return ring ~= nil and (ring:IsShown() or self:IsComposerTargetMenuOpen())
end

function chat:LayoutComposerRing()
    local ring = self.composerRing
    if not ring then return end
    local scale = math.min(1, UIParent:GetWidth() * 0.88 / WHEEL_SIZE,
        UIParent:GetHeight() * 0.88 / WHEEL_SIZE)
    ring:SetScale(scale)
    -- Blizzard's GamepadRadial.xml offsets the frame right and its wheel up.
    ring:SetPoint('CENTER', UIParent, 'CENTER', 312 / scale, 10 / scale)
end

function chat:BuildComposerRing()
    if self.composerRing then return true end
    if InCombatLockdown() or not self:BuildComposer() then return false end

    local ring = CreateFrame('Frame', 'CouchModeChatComposerRing', UIParent)
    ring:SetSize(WHEEL_SIZE, WHEEL_SIZE)
    ring:SetFrameStrata('FULLSCREEN_DIALOG')
    ring:EnableMouse(true)
    ring:SetAttribute('nodeignore', true)
    ring:Hide()
    self.composerRing = ring
    table.insert(UISpecialFrames, ring:GetName())

    local wheel = ring:CreateTexture(nil, 'BACKGROUND')
    wheel:SetPoint('CENTER')
    wheel:SetSize(WHEEL_SIZE, WHEEL_SIZE)
    local hasWheel = applyAtlas(wheel, 'gamepad-radial-menu-wheelbg')
    ring.highlight = ring:CreateTexture(nil, 'ARTWORK')
    ring.hasHighlight = hasWheel and applyAtlas(ring.highlight, 'gamepad-radial-menu-selected', true)
    ring.highlight:Hide()
    ring.title = addon.Media.CreateFontString(ring, 'OVERLAY', 'GameFontNormalLarge')
    ring.title:SetPoint('CENTER')
    local channel = CreateFrame('Button', nil, ring)
    channel:SetPoint('TOP', ring.title, 'BOTTOM', 0, -2)
    channel:SetSize(REPLY_PREVIEW_WIDTH, 32)
    channel.icon = addon.Components.GamepadIcons.Create(channel, 'PADLSTICK', 32)
    channel.icon:SetPoint('LEFT')
    channel.label = addon.Media.CreateFontString(channel, 'OVERLAY', 'GameFontHighlightLarge')
    channel.label:SetPoint('LEFT', channel.icon, 'RIGHT', 2, 0)
    channel.label:SetPoint('RIGHT')
    channel.label:SetJustifyH('LEFT')
    channel.label:SetWordWrap(false)
    channel:RegisterForClicks('LeftButtonUp')
    channel:SetScript('OnClick', function() chat:ToggleComposerRingChannels() end)
    channel:Hide()
    ring.replyChannel = channel
    local picker = self:BuildComposerChannelPicker(ring, 280)
    picker:SetPoint('TOP', channel, 'BOTTOM', 0, -6)
    ring.replyPreview = addon.Media.CreateFontString(ring, 'OVERLAY', 'GameFontHighlightSmall')
    ring.replyPreview:SetPoint('TOP', channel, 'BOTTOM', 0, -5)
    ring.replyPreview:SetWidth(REPLY_PREVIEW_WIDTH)
    ring.replyPreview:SetJustifyH('CENTER')
    ring.replyPreview:SetWordWrap(true)
    ring.replyPreview:SetNonSpaceWrap(true)
    ring.replyPreview:Hide()
    ring.status = addon.Media.CreateFontString(ring, 'OVERLAY', 'GameFontHighlight')
    ring.status:SetPoint('BOTTOM', 0, 2)
    ring.status:SetTextColor(HIGHLIGHT_FONT_COLOR:GetRGB())

    ring.slices = {}
    for index = 1, SLICE_COUNT do
        local angle = (index - 1) * SLICE_ANGLE
        local slice = CreateFrame('Button', nil, ring)
        slice.angle = angle
        slice:SetSize(112, 76)
        slice:SetPoint('CENTER', ring, 'CENTER', SLICE_RADIUS * math.cos(angle), SLICE_RADIUS * math.sin(angle))
        slice.unavailable = ring:CreateTexture(nil, 'ARTWORK', nil, -1)
        slice.unavailable:SetPoint('CENTER', slice)
        if applyAtlas(slice.unavailable, 'gamepad-radial-menu-disabled', true) then
            slice.unavailable:SetRotation(angle - 3 * math.pi / 2)
        end
        if not ring.hasHighlight then
            addon.Components.NineSliceButton.Apply(slice,
                'common-button-square-gray-up', 'common-button-square-gray-down')
        end
        slice.icon = slice:CreateTexture(nil, 'OVERLAY')
        slice.icon:SetSize(39, 39)
        slice.icon:SetPoint('TOP', 0, -3)
        slice.label = addon.Media.CreateFontString(slice, 'OVERLAY', 'GameFontNormal')
        slice.label:SetPoint('TOPLEFT', 0, -44)
        slice.label:SetPoint('BOTTOMRIGHT')
        slice.label:SetJustifyH('CENTER')
        slice.replyLabel = addon.Media.CreateFontString(slice, 'OVERLAY', 'GameFontNormal')
        slice.replyLabel:SetPoint('TOPLEFT', 4, -5)
        slice.replyLabel:SetPoint('BOTTOMRIGHT', -4, 5)
        slice.replyLabel:SetJustifyH('CENTER')
        slice.replyLabel:SetJustifyV('MIDDLE')
        slice.replyLabel:SetWordWrap(true)
        slice.replyLabel:SetNonSpaceWrap(true)
        slice.replyLabel:SetMaxLines(2)
        slice:SetScript('OnEnter', function()
            if not ring.channels:IsShown() and type(ring.activation) ~= 'string' then
                chat:SelectComposerRingSlice(index)
            end
        end)
        slice:RegisterForClicks('LeftButtonUp')
        slice:SetScript('OnClick', function()
            if ring.activation or ring.channels:IsShown() then return end
            chat:SelectComposerRingSlice(index)
            chat:ActivateComposerRingSlice()
        end)
        ring.slices[index] = slice
    end

    self:BuildComposerCapture(ring, self.ComposerRingButton, self.ComposerRingStick)
    self:BuildComposerTargetMenu(ring)
    ring:SetScript('OnHide', function()
        ring.activation, ring.aimStick = nil, nil
        ring.channels:Hide()
        if not ring.targetMenu then ring:UnregisterEvent('PLAYER_TARGET_CHANGED') end
        if not ring.skipDrain then chat:DrainComposerInput() end
    end)
    ring:SetScript('OnEvent', function()
        if chat:IsComposerTargetMenuOpen() then chat:CloseComposerTargetMenu()
        elseif ring:IsShown() and ring.page == 'main' then chat:RefreshComposerRingSlices() end
    end)
    self:LayoutComposerRing()
    return true
end

function chat:RefreshComposerRingDestination()
    local channel = self.composerRing.replyChannel
    local draft = self:GetComposerDraft()
    channel.label:SetText(Input:GetDestinationLabel(false, draft))
    channel.label:SetTextColor(Input:GetDestinationColor(draft))
    local width = channel.icon:GetWidth() + 2 + channel.label:GetUnboundedStringWidth()
    channel:SetWidth(math.min(REPLY_PREVIEW_WIDTH, width))
end

function chat:ToggleComposerRingChannels()
    local ring = self.composerRing
    if ring.page ~= 'replies' or ring.activation then return end
    if ring.channels:IsShown() then ring.channels:Hide(); return end
    self:SetComposerSelectorKind('channel', ring)
    ring.aimStick = nil
    ring.leftReady, ring.rightReady = false, false
    self:SeedComposerHeldInput(ring)
    ring.channels:Show()
end

function chat:SelectComposerRingSlice(index)
    local ring = self.composerRing
    local slice = ring.slices[index]
    if not slice or not slice:IsShown() then index, slice = nil, nil end
    if not ring.hasHighlight and ring.selected then ring.slices[ring.selected]:UnlockHighlight() end
    ring.selected = index
    ring.highlight:SetShown(slice ~= nil and ring.hasHighlight)
    local entry = index and ring.pageEntries[index]
    local showPreview = entry ~= nil and entry.phrase ~= nil and slice.replyLabel:IsTruncated()
    ring.replyPreview:SetShown(showPreview)
    if showPreview and ring.replyPreview:GetText() ~= entry.label then
        ring.replyPreview:SetTextScale(1)
        ring.replyPreview:SetText(entry.label)
        local height = ring.replyPreview:GetStringHeight()
        if height > REPLY_PREVIEW_HEIGHT then ring.replyPreview:SetTextScale(REPLY_PREVIEW_HEIGHT / height) end
    end
    if not slice then return end
    if ring.hasHighlight then
        ring.highlight:ClearAllPoints()
        ring.highlight:SetPoint('CENTER', slice)
        ring.highlight:SetRotation(slice.angle - 3 * math.pi / 2)
        ring.highlight:SetDesaturated(not slice:IsEnabled())
    elseif slice:IsEnabled() then
        slice:LockHighlight()
    end
end

function chat:RefreshComposerRingSlices()
    local ring = self.composerRing
    local isMainPage = ring.page == 'main'
    local pageEntries = getPageEntries(ring.page)
    local loot = addon.LootRolls
    local lootAvailable = isMainPage and loot and loot:CanOpenFromRing()
    local pendingLoot = lootAvailable and loot:GetPendingCount() or 0
    ring.pageEntries = pageEntries
    for index, slice in ipairs(ring.slices) do
        local entry = pageEntries[index]
        if isMainPage and index == HISTORY_SLICE and not db().enabled then entry = nil end
        local isLootSlice = isMainPage and index == LOOT_SLICE
        local enabled = entry ~= nil
        if isLootSlice then
            enabled = lootAvailable == true
        elseif isMainPage and index == 1 then
            enabled = self:CanOpenComposerTargetMenu()
        end
        slice:SetShown(entry ~= nil)
        slice:SetEnabled(enabled)
        slice.unavailable:SetShown(entry ~= nil and not enabled)
        if entry then
            local isReply = entry.phrase ~= nil
            slice.replyLabel:SetShown(isReply)
            slice.label:SetShown(not isReply)
            slice.icon:SetShown(not isReply)
            local label = isLootSlice and pendingLoot > 0 and ('%s (%d)'):format(entry.label, pendingLoot) or entry.label
            local fontString = isReply and slice.replyLabel or slice.label
            fontString:SetText(label)
            fontString:SetTextColor((enabled and NORMAL_FONT_COLOR or DISABLED_FONT_COLOR):GetRGB())
            if entry.token then
                self:SetComposerEmoteIcon(slice.icon, entry.index)
            elseif not isReply and not applyAtlas(slice.icon, entry.atlas) then
                slice.icon:SetTexture(entry.fallback)
                slice.icon:SetTexCoord(0, 1, 0, 1)
            end
            slice.icon:SetDesaturated(not enabled)
        end
    end
    self:SelectComposerRingSlice(ring.selected)
end

function chat:SetComposerRingPage(page, selected)
    local ring = self.composerRing
    ring.page = page
    ring.activation, ring.aimStick = nil, nil
    ring.held = {}
    ring.leftReady, ring.rightReady = false, false
    self:SeedComposerHeldInput(ring)
    local isReplies = page == 'replies'
    ring.title:SetText(submenuTitles[page] or '')
    ring.title:ClearAllPoints()
    ring.title:SetPoint('CENTER', 0, isReplies and 16 or 0)
    ring.channels:Hide()
    ring.replyChannel:SetShown(isReplies)
    if isReplies then self:RefreshComposerRingDestination() end
    ring.status:SetText('')
    self:RefreshComposerRingSlices()
    self:SelectComposerRingSlice(selected)
end

function chat:OpenComposerRing(selected)
    if not db().enabled or not self.panel then return false end
    if not self:BuildComposerRing() then
        print('CouchMode: the chat composer will be available after combat ends.')
        return false
    end
    if self.historyFrame then self.historyFrame:Hide() end
    if Input:HasFocus() then
        local draft = Input:CaptureDraft()
        if draft and draft.text ~= '' then self.composerDraft = draft end
        Input:Deactivate()
    end
    local ring = self.composerRing
    self.composer.drain:Hide()
    self:SetComposerRingPage('main', selected)
    addon.Utils.RegisterEventIfValid(ring, 'PLAYER_TARGET_CHANGED')
    ring:Show()
    ring.capture:Show()
    self:Touch()
    return true
end

function chat:CloseComposerRing(skipDrain)
    local ring = self.composerRing
    if not ring then return end
    if self:IsComposerTargetMenuOpen() then self:CloseComposerTargetMenu() end
    if ring:IsShown() then
        ring.skipDrain = skipDrain
        ring:Hide()
        ring.skipDrain = nil
    end
end

function chat:ActivateComposerRingSlice()
    local ring = self.composerRing
    local index = ring.selected
    local slice = ring.slices[index]
    if not slice or not slice:IsEnabled() then return end
    if submenuTitles[ring.page] then
        local entry = ring.pageEntries[index]
        if entry == browseAll then
            self:OpenComposer(ring.page)
        elseif entry.phrase then
            self:SendComposerReply(entry.phrase)
        else
            local success, errorText = self:PerformComposerEmoteToken(entry.token)
            if success then self:CloseComposerRing() elseif errorText then ring.status:SetText(errorText) end
        end
        return
    end
    if index == LOOT_SLICE then
        local loot = addon.LootRolls
        if loot and loot:CanOpenFromRing() then loot:OpenPanel() end
    elseif index == HISTORY_SLICE then self:OpenHistoryMode()
    elseif index == 1 then self:OpenComposerTargetMenu()
    elseif index == 3 then self:OpenComposer('keyboard')
    elseif index == 5 then
        if #self:GetQuickReplies() == 0 then self:OpenComposer('replies')
        else self:SetComposerRingPage('replies') end
    else self:SetComposerRingPage('emotes') end
end

function chat:BeginComposerRingHold(button)
    local ring = self.composerRing
    if ring.activation then return end
    -- Capture consumes controller releases before the binding can see them.
    -- Remember the pad button from the chord, or use the binding's own release.
    ring.activation = button or self:ComposerToggleInput(nil, ring.held) or true
    ring.aimStick = nil
    self:SelectComposerRingSlice(nil)
    ring.status:SetText('')
end

function chat:EndComposerRingHold()
    local ring = self.composerRing
    if not ring or not ring:IsShown() or not ring.activation then return end
    ring.activation, ring.aimStick = nil, nil
    local slice = ring.slices[ring.selected]
    if slice and slice:IsEnabled() then self:ActivateComposerRingSlice()
    elseif ring.page == 'main' then self:CloseComposerRing() end
end

function chat:ComposerBindingChanged(down, button)
    if not down then self:EndComposerRingHold(); return end
    local qol = addon.QualityOfLife
    if qol and qol:IsQuickThanksShown() then
        qol:SendQuickThanks()
        return
    end
    local ring = self.composerRing
    if ring and ring:IsShown() then self:BeginComposerRingHold(button); return end
    if self:IsComposerOpen() or self:IsComposerRingOpen() then self:CloseComposer(); return end
    if self:OpenComposerRing() then self:BeginComposerRingHold() end
end

function chat:ComposerRingButton(key, down)
    local ring = self.composerRing
    if not down then
        local activation = ring.activation
        local released = key == activation or (activation == true and self:ComposerToggleInput(key, ring.held))
        ring.held[key] = nil
        if released then self:EndComposerRingHold() end
        return
    end
    if ring.held[key] then return end
    ring.held[key] = true
    if key == 'PAD2' then self:CloseComposerRing(); return end
    if ring.channels:IsShown() then
        if key == 'PAD1' then self:ChooseComposerChannel(ring)
        elseif key == 'PADLSTICK' then ring.channels:Hide()
        elseif key == 'PADDUP' then self:MoveComposerChannelSelection(ring, -1)
        elseif key == 'PADDDOWN' then self:MoveComposerChannelSelection(ring, 1) end
        return
    end
    if key == 'PAD1' and ring.page ~= 'main' and not ring.activation and ring.selected then
        self:ActivateComposerRingSlice()
        return
    end
    local button = self:ComposerToggleInput(key, ring.held)
    if button then self:ComposerBindingChanged(true, button); return end

    if key == 'PAD3' and submenuTitles[ring.page] then
        self:OpenComposer(ring.page)
    elseif key == 'PADLSTICK' and ring.page == 'replies' then
        self:ToggleComposerRingChannels()
    elseif ring.activation and directions[key] then
        local x, y = 0, 0
        for direction, vector in pairs(directions) do
            if ring.held[direction] and direction ~= ring.activation then x, y = x + vector[1], y + vector[2] end
        end
        if x ~= 0 or y ~= 0 then
            ring.aimStick = nil
            self:SelectComposerRingSlice(sliceIndex(x, y))
        end
    end
end

function chat:ComposerRingStick(stick, x, y)
    if stick ~= 'Left' and stick ~= 'Right' then return end
    local ring = self.composerRing
    local readyKey = stick == 'Left' and 'leftReady' or 'rightReady'
    local distanceSq = x * x + y * y
    if ring.channels:IsShown() then
        if distanceSq < 0.09 then
            ring[readyKey] = true
        elseif ring[readyKey] and math.abs(y) > 0.5 and math.abs(y) > math.abs(x) then
            ring[readyKey] = false
            self:MoveComposerChannelSelection(ring, y > 0 and -1 or 1)
        end
        return
    end
    if distanceSq < 0.09 then
        ring[readyKey] = true
        if ring.aimStick == stick then
            ring.aimStick = nil
            if ring.activation then self:SelectComposerRingSlice(nil) end
        end
    elseif (ring.activation or ring.page ~= 'main') and ring[readyKey] and distanceSq > 0.25 then
        ring.aimStick = stick
        self:SelectComposerRingSlice(sliceIndex(x, y))
    end
end
