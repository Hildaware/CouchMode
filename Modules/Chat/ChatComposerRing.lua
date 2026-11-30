local _, addon = ...
local chat = addon.Chat
local Input = addon.ChatInput
local TAB = chat.COMPOSER_TABS
local function db() return addon.db.profile.chat end

local SLICE_COUNT, SLICE_ANGLE = 8, math.pi / 4
local LOOT_SLICE = 2
local WHEEL_SIZE, SLICE_RADIUS = 520, 150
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
    [7] = { label = 'Emotes', atlas = 'gamepad-radial-icon-emotes-down', fallback = 3750314 },
}

local function applyAtlas(texture, atlas, useAtlasSize)
    if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)) then return false end
    texture:SetAtlas(atlas, useAtlasSize)
    return true
end

local function sliceIndex(x, y)
    return math.floor(math.atan2(y, x) / SLICE_ANGLE + 0.5) % SLICE_COUNT + 1
end

function chat:IsComposerRingOpen()
    local ring = self.composerRing
    return ring ~= nil and (ring:IsShown() or ring.targetMenu ~= nil or ring.returnPending ~= nil)
end

function chat:LayoutComposerRing()
    local ring = self.composerRing
    if not ring then return end
    ring:SetScale(math.min(1, UIParent:GetWidth() * 0.88 / WHEEL_SIZE,
        UIParent:GetHeight() * 0.88 / (WHEEL_SIZE + 62)))
end

function chat:BuildComposerRing()
    if self.composerRing then return true end
    if InCombatLockdown() or not self:BuildComposer() then return false end

    local ring = CreateFrame('Frame', 'CouchModeChatComposerRing', UIParent)
    ring:SetSize(WHEEL_SIZE, WHEEL_SIZE)
    ring:SetPoint('CENTER', UIParent, 'CENTER', 0, 24)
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
    ring.title = ring:CreateFontString(nil, 'OVERLAY', 'GameFontNormalLarge')
    ring.title:SetPoint('CENTER')
    ring.status = ring:CreateFontString(nil, 'OVERLAY', 'GameFontHighlight')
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
        slice.label = slice:CreateFontString(nil, 'OVERLAY', 'GameFontNormal')
        slice.label:SetPoint('TOPLEFT', 0, -44)
        slice.label:SetPoint('BOTTOMRIGHT')
        slice.label:SetJustifyH('CENTER')
        slice:SetScript('OnEnter', function()
            if type(ring.activation) ~= 'string' then chat:SelectComposerRingSlice(index) end
        end)
        slice:RegisterForClicks('LeftButtonUp')
        slice:SetScript('OnClick', function()
            if ring.activation then return end
            chat:SelectComposerRingSlice(index)
            chat:ActivateComposerRingSlice()
        end)
        ring.slices[index] = slice
    end

    ring.legend = addon.Components.GamepadLegend.Create(ring, {
        displayOnly = true, centered = true, singleRow = true, gap = 4,
        prompts = {
            { keys = { 'PAD2' }, label = function() return ring.page == 'emotes' and 'Back' or (CLOSE or 'Close') end,
                sizingLabels = { 'Back', 'Close' } },
            { keys = { 'PAD3' }, label = 'Browse All Emotes', show = function() return ring.page == 'emotes' end },
        },
    })
    self:BuildComposerCapture(ring, self.ComposerRingButton, self.ComposerRingStick)
    self:BuildComposerTargetMenu(ring)
    ring:SetScript('OnHide', function()
        ring.activation, ring.aimStick = nil, nil
        ring.legend:Hide()
        if not ring.targetMenu then ring:UnregisterEvent('PLAYER_TARGET_CHANGED') end
        if not ring.skipDrain then chat:DrainComposerInput() end
    end)
    ring:SetScript('OnEvent', function()
        if ring.targetMenu then chat:CloseComposerTargetMenu()
        elseif ring:IsShown() and ring.page == 'main' then chat:RefreshComposerRingSlices() end
    end)
    self:LayoutComposerRing()
    return true
end

function chat:SelectComposerRingSlice(index)
    local ring = self.composerRing
    local slice = ring.slices[index]
    if not slice or not slice:IsShown() then index, slice = nil, nil end
    if not ring.hasHighlight and ring.selected then ring.slices[ring.selected]:UnlockHighlight() end
    ring.selected = index
    ring.highlight:SetShown(slice ~= nil and ring.hasHighlight)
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
    local isEmotePage = ring.page == 'emotes'
    local pageEntries = isEmotePage and self:GetComposerRingEmotes() or entries
    local loot = addon.LootRolls
    local lootAvailable = not isEmotePage and loot and loot:CanOpenFromRing()
    local pendingLoot = lootAvailable and loot:GetPendingCount() or 0
    ring.emotes = isEmotePage and pageEntries or nil
    for index, slice in ipairs(ring.slices) do
        local entry = pageEntries[index]
        local isLootSlice = not isEmotePage and index == LOOT_SLICE
        local enabled = entry ~= nil
        if isLootSlice then
            enabled = lootAvailable == true
        elseif not isEmotePage and index == 1 then
            enabled = self:CanOpenComposerTargetMenu()
        end
        slice:SetShown(entry ~= nil)
        slice:SetEnabled(enabled)
        slice.unavailable:SetShown(entry ~= nil and not enabled)
        if entry then
            local label = isLootSlice and pendingLoot > 0 and ('%s (%d)'):format(entry.label, pendingLoot) or entry.label
            slice.label:SetText(label)
            slice.label:SetTextColor((enabled and NORMAL_FONT_COLOR or DISABLED_FONT_COLOR):GetRGB())
            if isEmotePage then
                self:SetComposerEmoteIcon(slice.icon, entry.index)
            else
                if not applyAtlas(slice.icon, entry.atlas) then
                    slice.icon:SetTexture(entry.fallback)
                    slice.icon:SetTexCoord(0, 1, 0, 1)
                end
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
    ring.title:SetText(page == 'emotes' and 'Emotes' or 'Chat Composer')
    ring.status:SetText('Hold Chat Composer to aim')
    self:RefreshComposerRingSlices()
    self:SelectComposerRingSlice(selected)
    ring.legend:Refresh()
end

function chat:OpenComposerRing(page, selected)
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
    ring.returnPending = nil
    self:SetComposerRingPage(page or 'main', selected or (page == 'main' and ring.mainSelection))
    addon.Utils.RegisterEventIfValid(ring, 'PLAYER_TARGET_CHANGED')
    ring:Show()
    ring.capture:Show()
    ring.legend:Show()
    self:Touch()
    return true
end

function chat:CloseComposerRing(skipDrain)
    local ring = self.composerRing
    if not ring then return end
    ring.returnPending = nil
    if ring.targetMenu then self:CloseComposerTargetMenu() end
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
    if ring.page == 'emotes' then
        local success, errorText = self:PerformComposerEmoteToken(ring.emotes[index].token)
        if success then self:CloseComposerRing() elseif errorText then ring.status:SetText(errorText) end
        return
    end
    ring.mainSelection = index
    if index == LOOT_SLICE then
        local loot = addon.LootRolls
        if loot and loot:CanOpenFromRing() then loot:OpenPanel() end
    elseif index == 1 then self:OpenComposerTargetMenu()
    elseif index == 3 then self:OpenComposer(TAB.KEYBOARD, 'main')
    elseif index == 5 then self:OpenComposer(TAB.SHORTCUTS, 'main')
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
    ring.status:SetText('Release Chat Composer to select')
end

function chat:EndComposerRingHold()
    local ring = self.composerRing
    if not ring or not ring:IsShown() or not ring.activation then return end
    ring.activation, ring.aimStick = nil, nil
    ring.status:SetText('Hold Chat Composer to aim')
    local slice = ring.slices[ring.selected]
    if slice and slice:IsEnabled() then self:ActivateComposerRingSlice()
    elseif ring.page == 'main' then self:CloseComposerRing() end
end

function chat:ComposerBindingChanged(down)
    if not down then self:EndComposerRingHold(); return end
    local ring = self.composerRing
    if ring and ring:IsShown() then self:BeginComposerRingHold(); return end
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
    local button = self:ComposerToggleInput(key, ring.held)
    if button then self:BeginComposerRingHold(button); return end

    if key == 'PAD2' then
        if ring.page == 'emotes' then self:SetComposerRingPage('main', ring.mainSelection)
        else self:CloseComposerRing() end
    elseif key == 'PAD3' and ring.page == 'emotes' then
        self:OpenComposer(TAB.EMOTES, 'emotes')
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
    if distanceSq < 0.09 then
        ring[readyKey] = true
        if ring.aimStick == stick then
            ring.aimStick = nil
            self:SelectComposerRingSlice(nil)
        end
    elseif ring.activation and ring[readyKey] and distanceSq > 0.25 then
        ring.aimStick = stick
        self:SelectComposerRingSlice(sliceIndex(x, y))
    end
end
