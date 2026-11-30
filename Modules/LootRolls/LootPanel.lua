local _, addon = ...
local loot = addon.LootRolls
local WIDTH, HEIGHT, LIST_WIDTH = 750, 450, 294
local INSET, ICON_SIZE, ROW_HEIGHT = 14, 32, 45
local FALLBACK_ICON = 134400

local function text(parent, template)
    local label = parent:CreateFontString(nil, 'OVERLAY', template)
    label:SetJustifyH('LEFT')
    label:SetWordWrap(false)
    return label
end

local function fill(frame, layer, r, g, b, a)
    local texture = frame:CreateTexture(nil, layer)
    texture:SetAllPoints()
    texture:SetColorTexture(r, g, b, a)
    return texture
end

local function button(parent, label, width, onClick)
    local widget = CreateFrame('Button', nil, parent, 'UIPanelButtonTemplate')
    widget:SetSize(width, 25)
    widget:SetText(label)
    widget:RegisterForClicks('LeftButtonUp')
    widget:SetScript('OnClick', onClick)
    return widget
end

local function itemTooltip(owner, item, anchor)
    if not item then return end
    GameTooltip:SetOwner(owner, anchor)
    if item.link then
        GameTooltip:SetHyperlink(item.link)
    elseif item.id and not item.previewChoices then
        GameTooltip:SetLootRollItem(item.id)
    else
        GameTooltip:SetText(item.name or 'Loot')
        if item.preview then GameTooltip:AddLine('Preview item', 0.64, 0.71, 0.79) end
    end
    GameTooltip:Show()
end

local function itemName(item)
    local name = item.name or (RETRIEVING_ITEM_INFO or 'Retrieving item information')
    if item.count and item.count > 1 then name = name .. ' ×' .. item.count end
    return name
end

local function resultText(item)
    if item.allPassed then return LOOT_HISTORY_ALL_PASSED or 'All passed' end
    local result = loot:DescribePlayerRoll(item.won)
    return result == '' and (item.won.name .. ' won') or (item.won.name .. ' won · ' .. result)
end

local function rowStatus(item)
    if not item.id then return resultText(item) end
    if item.confirming then return 'Confirm your roll' end
    if item.vote ~= nil then return 'You chose ' .. loot.choiceLabels[item.vote] end
    return ('%ds left'):format(math.ceil(loot:GetRemaining(item)))
end

local function canChoose(item)
    return item and item.id and item.name and item.vote == nil
end

local function initializeItemRow(frame, item)
    if not frame.icon then
        frame.selection = fill(frame, 'BACKGROUND', 0.23, 0.28, 0.37, 0.92)
        frame:SetHighlightTexture('Interface\\Buttons\\ButtonHilight-Square', 'ADD')
        frame.icon = frame:CreateTexture(nil, 'ARTWORK')
        frame.icon:SetSize(ICON_SIZE, ICON_SIZE)
        frame.icon:SetPoint('LEFT', 6, 0)
        frame.name = text(frame, 'GameFontHighlight')
        frame.name:SetPoint('TOPLEFT', 46, -7)
        frame.name:SetPoint('RIGHT', -6, 0)
        frame.status = text(frame, 'GameFontHighlightSmall')
        frame.status:SetPoint('TOPLEFT', frame.name, 'BOTTOMLEFT', 0, -3)
        frame.status:SetPoint('RIGHT', -6, 0)
        frame:RegisterForClicks('LeftButtonUp')
        frame:SetScript('OnClick', function(row) loot:SelectRow(row.item) end)
        frame:SetScript('OnEnter', function(row) itemTooltip(row, row.item, 'ANCHOR_LEFT') end)
        frame:SetScript('OnLeave', function(row) if GameTooltip:IsOwned(row) then GameTooltip:Hide() end end)
        frame:SetScript('OnHide', function(row) if GameTooltip:IsOwned(row) then GameTooltip:Hide() end end)
    elseif frame.item ~= item and GameTooltip:IsOwned(frame) then
        GameTooltip:Hide()
    end
    frame.item = item
    frame.icon:SetTexture(item.icon or FALLBACK_ICON)
    frame.name:SetText(itemName(item))
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality]
    if color then frame.name:SetTextColor(color.r, color.g, color.b) else frame.name:SetTextColor(1, 1, 1) end
    frame.status:SetText(rowStatus(item))
    frame.selection:SetShown(loot.panel.selected == item)
end

local function initializeSection(frame, section)
    if not frame.label then
        frame.label = text(frame, 'GameFontNormal')
        frame.label:SetPoint('LEFT', 6, 0)
    end
    frame.label:SetText(section.label)
end

local function initializePlayerRow(frame, player)
    if not frame.name then
        frame.name = text(frame, 'GameFontHighlight')
        frame.name:SetPoint('LEFT', 2, 0)
        frame.name:SetPoint('RIGHT', -125, 0)
        frame.roll = text(frame, 'GameFontHighlight')
        frame.roll:SetPoint('RIGHT', -4, 0)
        frame.roll:SetJustifyH('RIGHT')
    end
    frame.name:SetText(player.name)
    frame.roll:SetText(loot:DescribePlayerRoll(player))
    local color = player.won and NORMAL_FONT_COLOR or HIGHLIGHT_FONT_COLOR
    frame.name:SetTextColor(color:GetRGB())
    frame.roll:SetTextColor(color:GetRGB())
end

local function scrollList(parent, left, top, width, height, view)
    -- These lists have their own input capture and never register SmartNavigation panels.
    view.RefreshSmartNav = function() end
    local scroll = CreateFrame('Frame', nil, parent, 'WowScrollBoxList')
    scroll:SetPoint('TOPLEFT', left, top)
    scroll:SetSize(width, height)
    local bar = CreateFrame('EventFrame', nil, parent, 'MinimalScrollBar')
    bar:SetPoint('TOPLEFT', scroll, 'TOPRIGHT', 2, -1)
    bar:SetPoint('BOTTOMLEFT', scroll, 'BOTTOMRIGHT', 2, 1)
    ScrollUtil.InitScrollBoxWithScrollBar(scroll, bar, view)
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(scroll, bar)
    return scroll
end

function loot:CanOpenPanel()
    return self:IsEnabled() and self.panel ~= nil and not self:HasRollConfirmation()
end

function loot:BuildPanel()
    if self.panel or InCombatLockdown() then return end
    local frame = CreateFrame('Frame', 'CouchModeLootRolls', UIParent, 'BackdropTemplate')
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint('CENTER', 0, 44)
    frame:SetFrameStrata('FULLSCREEN_DIALOG')
    frame:SetClampedToScreen(true)
    frame:SetBackdrop({ bgFile = 'Interface\\Buttons\\WHITE8X8', edgeFile = 'Interface\\Buttons\\WHITE8X8', edgeSize = 1 })
    frame:SetBackdropColor(0.045, 0.054, 0.074, 0.98)
    frame:SetBackdropBorderColor(0.45, 0.37, 0.24, 1)
    frame:EnableMouse(true)
    frame:SetAttribute('nodeignore', true)
    if SmartNavigation_MarkFrameIgnored then SmartNavigation_MarkFrameIgnored(frame) end
    frame:Hide()
    self.panel = frame
    table.insert(UISpecialFrames, frame:GetName())

    local header = text(frame, 'GameFontNormalLarge')
    header:SetPoint('TOPLEFT', INSET, -14)
    frame.title = header
    local close = CreateFrame('Button', nil, frame, 'UIPanelCloseButton')
    close:SetPoint('TOPRIGHT', -4, -3)
    close:SetScript('OnClick', function() self:ClosePanel() end)

    local view = CreateScrollBoxListLinearView(0, 0, 0, 0, 2)
    view:SetElementFactory(function(factory, item)
        if item.label then factory('Frame', initializeSection) else factory('Button', initializeItemRow) end
    end)
    view:SetElementExtentCalculator(function(_, item) return item.label and 24 or ROW_HEIGHT end)
    frame.list = scrollList(frame, INSET, -48, LIST_WIDTH, HEIGHT - 82, view)

    local separator = frame:CreateTexture(nil, 'ARTWORK')
    separator:SetPoint('TOPLEFT', frame.list, 'TOPRIGHT', 22, 0)
    separator:SetPoint('BOTTOMLEFT', frame.list, 'BOTTOMRIGHT', 22, 0)
    separator:SetWidth(1)
    separator:SetColorTexture(0.32, 0.33, 0.37, 0.8)

    local detailLeft = INSET + LIST_WIDTH + 40
    local detailWidth = WIDTH - detailLeft - INSET
    local detailIcon = CreateFrame('Button', nil, frame)
    detailIcon:SetSize(46, 46)
    detailIcon:SetPoint('TOPLEFT', detailLeft, -52)
    detailIcon.icon = detailIcon:CreateTexture(nil, 'ARTWORK')
    detailIcon.icon:SetAllPoints()
    detailIcon:SetScript('OnEnter', function(owner) itemTooltip(owner, frame.selected, 'ANCHOR_RIGHT') end)
    detailIcon:SetScript('OnLeave', function(owner) if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end end)
    frame.detailIcon = detailIcon
    frame.detailName = text(frame, 'GameFontNormalLarge')
    frame.detailName:SetPoint('TOPLEFT', detailIcon, 'TOPRIGHT', 10, -1)
    frame.detailName:SetPoint('RIGHT', -INSET, 0)
    frame.detailStatus = text(frame, 'GameFontHighlight')
    frame.detailStatus:SetPoint('TOPLEFT', frame.detailName, 'BOTTOMLEFT', 0, -7)
    frame.detailStatus:SetPoint('RIGHT', -INSET, 0)
    frame.detailContext = text(frame, 'GameFontHighlightSmall')
    frame.detailContext:SetPoint('TOPLEFT', detailIcon, 'BOTTOMLEFT', 0, -13)
    frame.detailContext:SetPoint('RIGHT', -INSET, 0)

    local playerView = CreateScrollBoxListLinearView(0, 0, 0, 0, 4)
    playerView:SetElementExtent(17)
    playerView:SetElementInitializer('Frame', initializePlayerRow)
    frame.players = scrollList(frame, detailLeft, -135, detailWidth - 17, HEIGHT - 171, playerView)

    frame.choose = button(frame, 'Choose roll', 120, function() self:ShowChoices() end)
    frame.choose:SetPoint('TOPLEFT', detailLeft, -139)
    frame.votes = {}
    for index, choice in ipairs(self.choices) do
        local vote = button(frame, choice.label, 136, function() self:CommitChoice(choice.id) end)
        vote:SetPoint('TOPLEFT', detailLeft, -139 - (index - 1) * 30)
        frame.votes[choice.id] = vote
    end

    frame.empty = text(frame, 'GameFontHighlight')
    frame.empty:SetPoint('TOPLEFT', INSET + 6, -64)
    frame.empty:SetPoint('RIGHT', -INSET, 0)
    frame.status = text(frame, 'GameFontHighlightSmall')
    frame.status:SetPoint('BOTTOMLEFT', INSET, 12)
    frame.status:SetPoint('RIGHT', -INSET, 0)
    frame.status:SetTextColor(1, 0.62, 0.40)
    frame.legend = addon.Components.GamepadLegend.Create(frame, {
        displayOnly = true, centered = true, singleRow = true,
        prompts = {
            { keys = { 'PAD1' }, label = function() return frame.choice and 'Vote' or 'Choose roll' end,
                sizingLabels = { 'Vote', 'Choose roll' },
                show = function() return canChoose(frame.selected) end },
            { keys = { 'PAD3' }, label = 'Item tooltip', show = function() return frame.selected ~= nil end },
            { keys = { 'PAD2' }, label = function() return frame.choice and (BACK or 'Back') or (CLOSE or 'Close') end,
                sizingLabels = { 'Back', 'Close' } },
            { keys = { 'PADLSHOULDER', 'PADRSHOULDER' }, label = 'Scroll rolls',
                show = function() return frame.players:IsShown() and frame.players:HasScrollableExtent() end },
        },
    })

    self:BuildPanelInput()
    frame:SetScript('OnHide', function()
        if GameTooltip:IsOwned(frame) or GameTooltip:IsOwned(detailIcon) then GameTooltip:Hide() end
        frame.list:RemoveDataProvider()
        frame.players:RemoveDataProvider()
        frame.legend:Hide()
        self:EndPreview()
    end)
    local scale = math.min(1, UIParent:GetWidth() * 0.94 / WIDTH, UIParent:GetHeight() * 0.85 / (HEIGHT + 52))
    frame:SetScale(scale)
end

function loot:BuildPanelInput()
    local frame = self.panel
    local capture = CreateFrame('Frame', nil, frame)
    capture:SetAllPoints()
    capture:SetFrameLevel(frame:GetFrameLevel() + 3)
    capture:EnableGamePadButton(true)
    capture:EnableGamePadStick(true)
    capture:SetPropagateKeyboardInput(false)
    capture:SetScript('OnGamePadStick', function() return false end)
    frame.held = {}
    capture:SetScript('OnGamePadButtonDown', function(_, key)
        if frame.held[key] then return end
        frame.held[key] = true
        if key == 'PADDUP' or key == 'PADDDOWN' then
            local direction = key == 'PADDUP' and -1 or 1
            if frame.choice then self:MoveChoice(direction) else self:MoveSelection(direction) end
        elseif key == 'PADDLEFT' or key == 'PADDRIGHT' then
            if frame.choice then self:MoveChoice(key == 'PADDLEFT' and -1 or 1) end
        elseif key == 'PADLSHOULDER' or key == 'PADRSHOULDER' then
            if frame.players:IsShown() then
                local offset = frame.players:GetDerivedScrollOffset()
                frame.players:ScrollToOffset(offset + (key == 'PADLSHOULDER' and -150 or 150))
            end
        end
    end)
    capture:SetScript('OnGamePadButtonUp', function(_, key)
        local held = frame.held[key]
        frame.held[key] = nil
        if not held then return end
        if key == 'PAD1' then
            if frame.choice then self:CommitChoice(frame.choice) else self:ShowChoices() end
        elseif key == 'PAD2' then
            if frame.choice then frame.choice = nil; self:RefreshChoices() else self:ClosePanel() end
        elseif key == 'PAD3' then
            if GameTooltip:IsOwned(frame) then GameTooltip:Hide()
            else itemTooltip(frame, frame.selected, 'ANCHOR_RIGHT') end
        end
    end)
end

function loot:OpenPanel()
    if not self.preview and not self:CanOpenPanel() then return false end
    if self.panel:IsShown() then return true end
    local chat = addon.Chat
    if chat:IsComposerRingOpen() then chat:CloseComposerRing(true)
    elseif chat:IsComposerOpen() then chat:CloseComposer() end
    local frame = self.panel
    frame.selected, frame.choice = nil, nil
    frame.title:SetText(self.preview and (self.title .. ' · Preview') or self.title)
    wipe(frame.held)
    self:SetPanelStatus('')
    if not self.preview then
        self:SweepRolls()
        self:CaptureHistory()
    end
    frame:Show()
    self:RefreshPanel()
    frame.legend:Refresh()
    frame.legend:Show()
    return true
end

function loot:ClosePanel()
    if self.panel then self.panel:Hide() end
end

function loot:TogglePanel()
    if self.panel and self.panel:IsShown() then self:ClosePanel(); return true end
    return self:OpenPanel()
end

function loot:SetPanelStatus(message)
    if self.panel then self.panel.status:SetText(message) end
end

function loot:RefreshPanel()
    local frame = self.panel
    if not frame or not frame:IsShown() then return end
    local preview = self.preview
    local pending, waiting = self:GetActiveRows(preview and preview.rolls)
    local history = preview and preview.history or self.historyRows or {}
    local rows, provider = {}, CreateDataProvider()
    local selectedKey = frame.selected and frame.selected.key
    local selectedWasVisible = frame.selected and frame.list:FindFrame(frame.selected)
    local selected
    local sections = {
        { label = 'Needs a roll', items = pending },
        { label = 'Waiting for results', items = waiting },
        { label = 'Recent results', items = history },
    }
    for _, section in ipairs(sections) do
        if #section.items > 0 then
            provider:Insert({ label = section.label })
            for _, item in ipairs(section.items) do
                rows[#rows + 1] = item
                provider:Insert(item)
                if item.key == selectedKey then selected = item end
            end
        end
    end
    frame.rows = rows
    selected = selected or rows[1]
    if selected ~= frame.selected or (selected and selected.vote ~= nil) then frame.choice = nil end
    frame.selected = selected
    frame.empty:SetText(self:HasHistory() and 'No group loot rolls yet.' or 'No active rolls. Loot history is unavailable.')
    frame.empty:SetShown(selected == nil)
    frame.list:SetDataProvider(provider, ScrollBoxConstants.RetainScrollPosition)
    if selected and (selected.key ~= selectedKey or selectedWasVisible) then
        frame.list:ScrollToElementData(selected, ScrollBoxConstants.AlignNearest, 0, ScrollBoxConstants.NoScrollInterpolation)
    end
    self:RefreshSelection(selected and selected.key == selectedKey)
end

function loot:SelectRow(item, scroll)
    local frame = self.panel
    if not item or item == frame.selected then return end
    frame.selected, frame.choice = item, nil
    self:SetPanelStatus('')
    if GameTooltip:IsOwned(frame) then itemTooltip(frame, item, 'ANCHOR_RIGHT') end
    if scroll then
        frame.list:ScrollToElementData(item, ScrollBoxConstants.AlignNearest, 0, ScrollBoxConstants.NoScrollInterpolation)
    end
    self:RefreshSelection()
end

function loot:MoveSelection(offset)
    local frame = self.panel
    for index, item in ipairs(frame.rows) do
        if item == frame.selected then
            self:SelectRow(frame.rows[index + offset], true)
            return
        end
    end
end

function loot:RefreshSelection(retainPlayerScroll)
    local frame = self.panel
    local item = frame.selected
    frame.list:ForEachFrame(function(row)
        if row.selection then row.selection:SetShown(row.item == item) end
    end)
    frame.detailIcon:SetShown(item ~= nil)
    frame.detailIcon.icon:SetTexture(item and item.icon or FALLBACK_ICON)
    frame.detailName:SetText(item and itemName(item) or '')
    frame.detailStatus:SetText(item and rowStatus(item) or '')
    frame.detailContext:SetText(item and item.encounter or '')
    frame.players:SetShown(item and item.players ~= nil or false)
    if item and item.players then
        frame.players:SetDataProvider(CreateDataProvider(item.players), retainPlayerScroll)
    else
        frame.players:RemoveDataProvider()
    end
    self:RefreshChoices()
end

function loot:UpdatePanelCountdowns()
    local frame = self.panel
    if not frame or not frame:IsShown() then return end
    frame.list:ForEachFrame(function(row)
        if row.item and row.item.id then row.status:SetText(rowStatus(row.item)) end
    end)
    local item = frame.selected
    if item and item.id then frame.detailStatus:SetText(rowStatus(item)) end
end

function loot:RefreshChoices()
    local frame = self.panel
    local item = frame.selected
    local available = canChoose(item)
    local eligible = available and self:GetRollItem(item)
    if frame.choice and (not eligible or not eligible[frame.choice]) then frame.choice = nil end
    frame.choose:SetShown(available and frame.choice == nil or false)
    for id, vote in pairs(frame.votes) do
        if id == frame.choice then vote:LockHighlight() else vote:UnlockHighlight() end
        vote:SetShown(frame.choice ~= nil and eligible[id] == true)
    end
    frame.legend:Refresh()
end

function loot:ShowChoices()
    local frame = self.panel
    local item = frame.selected
    if not canChoose(item) then return end
    local allowed = self:GetRollItem(item)
    for _, choice in ipairs(self.choices) do
        if allowed[choice.id] then frame.choice = choice.id; break end
    end
    self:RefreshChoices()
end

function loot:MoveChoice(offset)
    local frame = self.panel
    local allowed = self:GetRollItem(frame.selected)
    local index
    for i, choice in ipairs(self.choices) do if choice.id == frame.choice then index = i; break end end
    if not index then return end
    local direction = offset < 0 and -1 or 1
    for i = index + offset, direction < 0 and 1 or #self.choices, direction do
        if allowed[self.choices[i].id] then
            frame.choice = self.choices[i].id
            self:RefreshChoices()
            return
        end
    end
end

function loot:CommitChoice(id)
    local frame = self.panel
    if not frame.selected or not frame.choice then return end
    if self:SubmitRoll(frame.selected, id) then
        frame.choice = nil
        self:RefreshChoices()
    end
end
