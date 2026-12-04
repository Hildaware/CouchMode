local _, addon = ...
local loot = addon.LootRolls
local Metal = addon.Components.Metal
local WIDTH, HEIGHT = 390, 390
local INSET, ICON_SIZE, ROW_HEIGHT = 14, 32, 43
local VOTE_SIZE, VOTE_GAP = 26, 3
local FALLBACK_ICON = 134400
local SCROLL_REPEAT_DELAY, SCROLL_REPEAT_INTERVAL = 0.35, 0.09
local scrollDirections = { PADDUP = -1, PADDDOWN = 1 }

local function text(parent, template)
    local label = addon.Media.CreateFontString(parent, 'OVERLAY', template)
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

local function itemName(item)
    local name = item.name or (RETRIEVING_ITEM_INFO or 'Retrieving item information')
    if item.count and item.count > 1 then name = name .. ' ×' .. item.count end
    return name
end

local function rowStatus(item)
    if item.allPassed then return LOOT_HISTORY_ALL_PASSED or 'All passed' end
    if item.won then
        local result = loot:DescribePlayerRoll(item.won)
        local winner = loot:FormatPlayerName(item.won) .. ' won'
        return result == '' and winner or (winner .. ' · ' .. result)
    end
    if item.confirming then return 'Confirm your roll' end
    if item.vote ~= nil then return 'You chose ' .. loot.choiceLabels[item.vote] end
    return ('%ds left'):format(math.ceil(loot:GetRemaining(item)))
end

local function canChoose(item)
    return item and item.id and item.name and item.vote == nil
end

local function hideVoteTooltip(button)
    if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
end

local function createVoteButton(row, choice)
    local button = CreateFrame('Button', nil, row.voteStrip)
    button:SetSize(VOTE_SIZE, VOTE_SIZE)
    button.focus = fill(button, 'BACKGROUND', 0.88, 0.66, 0.28, 0.43)
    button.focus:Hide()
    local icon = button:CreateTexture(nil, 'ARTWORK')
    icon:SetPoint('TOPLEFT', 2, -2)
    icon:SetPoint('BOTTOMRIGHT', -2, 2)
    local atlas = loot:GetChoiceAtlas(choice)
    if atlas then
        icon:SetAtlas(atlas)
    else
        icon:SetTexture(choice.texture)
    end
    button:SetHighlightTexture('Interface\\Buttons\\ButtonHilight-Square', 'ADD')
    button:RegisterForClicks('LeftButtonUp')
    button:SetScript('OnMouseDown', function(self, mouseButton)
        if mouseButton == 'LeftButton' then self.pressedItem = row.item end
    end)
    button:SetScript('OnClick', function(self)
        local item = self.pressedItem
        self.pressedItem = nil
        if item and item == row.item then
            loot:SelectRow(item)
            loot:SubmitRoll(item, choice.id)
        end
    end)
    button:SetScript('OnEnter', function(self)
        GameTooltip:SetOwner(self, 'ANCHOR_BOTTOM')
        GameTooltip:SetText(choice.label)
        GameTooltip:Show()
    end)
    button:SetScript('OnLeave', hideVoteTooltip)
    button:SetScript('OnHide', function(self)
        self.pressedItem = nil
        hideVoteTooltip(self)
    end)
    return button
end

local function layoutVotes(row, allowed)
    local offset = 0
    for index = #loot.choices, 1, -1 do
        local id = loot.choices[index].id
        local button = row.votes[id]
        local shown = allowed[id] == true
        if shown then
            button:ClearAllPoints()
            button:SetPoint('RIGHT', row.voteStrip, 'RIGHT', -offset, 0)
            offset = offset + VOTE_SIZE + VOTE_GAP
        end
        button:SetShown(shown)
    end
    row.voteStrip:SetWidth(math.max(1, offset))
end

local function updateRowFocus(row)
    local panel = loot.panel
    local selected = panel.selected == row.item
    row.selection:SetShown(selected)
    for id, button in pairs(row.votes) do
        button.focus:SetShown(selected and id == panel.choice)
    end
end

local function initializeItemRow(row, item)
    if not row.icon then
        row.selection = fill(row, 'BACKGROUND', 0.23, 0.28, 0.37, 0.92)
        row:SetHighlightTexture('Interface\\Buttons\\ButtonHilight-Square', 'ADD')
        row.icon = row:CreateTexture(nil, 'ARTWORK')
        row.icon:SetSize(ICON_SIZE, ICON_SIZE)
        row.icon:SetPoint('LEFT', 6, 0)
        row.voteStrip = CreateFrame('Frame', nil, row)
        row.voteStrip:SetPoint('RIGHT', -5, 0)
        row.voteStrip:SetHeight(VOTE_SIZE)
        row.votes = {}
        for _, choice in ipairs(loot.choices) do row.votes[choice.id] = createVoteButton(row, choice) end
        row.name = text(row, 'GameFontHighlight')
        row.name:SetPoint('TOPLEFT', 46, -6)
        row.name:SetPoint('RIGHT', row.voteStrip, 'LEFT', -4, 0)
        row.status = text(row, 'GameFontHighlightSmall')
        row.status:SetPoint('TOPLEFT', row.name, 'BOTTOMLEFT', 0, -3)
        row.status:SetPoint('RIGHT', row.voteStrip, 'LEFT', -4, 0)
        row:RegisterForClicks('LeftButtonUp')
        row:SetScript('OnClick', function(self) loot:SelectRow(self.item) end)
    elseif row.item ~= item then
        for _, button in pairs(row.votes) do button.pressedItem = nil end
    end
    row.item = item
    layoutVotes(row, canChoose(item) and loot:GetRollItem(item) or {})
    row.icon:SetTexture(item.icon or FALLBACK_ICON)
    row.name:SetText(itemName(item))
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality] or HIGHLIGHT_FONT_COLOR
    row.name:SetTextColor(color.r, color.g, color.b)
    row.status:SetText(rowStatus(item))
    updateRowFocus(row)
end

local function initializeSection(frame, section)
    if not frame.label then
        frame.label = text(frame, 'GameFontNormal')
        frame.label:SetPoint('LEFT', 6, 0)
    end
    frame.label:SetText(section.label)
end

local function buildItemList(parent)
    local view = CreateScrollBoxListLinearView(0, 0, 0, 0, 2)
    -- This list has its own input capture.
    view.RefreshSmartNav = function() end
    view:SetElementFactory(function(factory, item)
        if item.label then factory('Frame', initializeSection) else factory('Button', initializeItemRow) end
    end)
    view:SetElementExtentCalculator(function(_, item) return item.label and 24 or ROW_HEIGHT end)

    local scroll = CreateFrame('Frame', nil, parent, 'WowScrollBoxList')
    scroll:SetPoint('TOPLEFT', INSET, -42)
    scroll:SetPoint('BOTTOMRIGHT', -INSET - 14, 29)
    local bar = CreateFrame('EventFrame', nil, parent, 'MinimalScrollBar')
    bar:SetPoint('TOPLEFT', scroll, 'TOPRIGHT', 2, -1)
    bar:SetPoint('BOTTOMLEFT', scroll, 'BOTTOMRIGHT', 2, 1)
    ScrollUtil.InitScrollBoxWithScrollBar(scroll, bar, view)
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(scroll, bar)
    return scroll
end

function loot:CanOpenPanel()
    return self:IsEnabled() and self.panel ~= nil and not self.layoutEditing and not self:HasRollConfirmation()
end

function loot:CanOpenFromRing()
    local hasHistory = self.historyRows ~= nil and #self.historyRows > 0
    return (self:GetPendingCount() > 0 or hasHistory) and self:CanOpenPanel()
end

function loot:BuildPanel()
    if self.panel or InCombatLockdown() then return end
    local frame = CreateFrame('Frame', 'CouchModeLootRolls', UIParent, 'BackdropTemplate')
    frame:SetSize(WIDTH, HEIGHT)
    self:ApplyDefaultPosition('panel', frame)
    frame:SetFrameStrata('FULLSCREEN_DIALOG')
    frame:SetClampedToScreen(true)
    frame:SetBackdrop({ bgFile = 'Interface\\Buttons\\WHITE8X8' })
    frame:SetBackdropColor(0.045, 0.054, 0.074, 0.75)
    frame:EnableMouse(true)
    frame:SetAttribute('nodeignore', true)
    if SmartNavigation_MarkFrameIgnored then SmartNavigation_MarkFrameIgnored(frame) end
    frame:Hide()
    self.panel = frame
    table.insert(UISpecialFrames, frame:GetName())

    local border = CreateFrame('Frame', nil, frame)
    border:SetFrameLevel(frame:GetFrameLevel() + 2)
    border:EnableMouse(false)
    Metal.PositionBorderFrame(border, frame, Metal.BORDER_OUTSET)
    local borders = Metal.CreateBorderTextures(border, border)
    Metal.ApplyBorderTextures(borders, true, 1, 1, 1, 1, Metal.BORDER_SIZE)

    frame.title = text(frame, 'GameFontNormalLarge')
    frame.title:SetPoint('TOPLEFT', INSET, -14)

    frame.list = buildItemList(frame)
    self:BuildItemTooltip(frame)
    frame.empty = text(frame, 'GameFontHighlight')
    frame.empty:SetPoint('TOPLEFT', INSET + 6, -56)
    frame.empty:SetPoint('RIGHT', -INSET, 0)
    frame.status = text(frame, 'GameFontHighlightSmall')
    frame.status:SetPoint('BOTTOMLEFT', INSET, 10)
    frame.status:SetPoint('RIGHT', -INSET, 0)
    frame.status:SetTextColor(1, 0.62, 0.40)

    self:BuildPanelInput()
    frame:SetScript('OnHide', function()
        frame.tooltip:Hide()
        frame.list:RemoveDataProvider()
        self:EndPreview()
    end)
    local scale = math.min(1, UIParent:GetWidth() * 0.94 / (WIDTH + self.TOOLTIP_SPACE), UIParent:GetHeight() * 0.85 / HEIGHT)
    frame:SetScale(scale)
end

function loot:BuildPanelInput()
    local frame = self.panel
    local capture = CreateFrame('Frame', nil, frame)
    frame.capture = capture
    capture:SetAllPoints()
    capture:SetFrameLevel(frame:GetFrameLevel() + 3)
    capture:EnableGamePadButton(true)
    capture:EnableGamePadStick(true)
    capture:SetPropagateKeyboardInput(false)
    capture:SetScript('OnGamePadStick', function() return false end)
    frame.held = {}

    local function stopScrolling(input)
        input.scrollKey = nil
        input:SetScript('OnUpdate', nil)
    end

    local function repeatScroll(input, elapsed)
        input.scrollDelay = input.scrollDelay - elapsed
        if input.scrollDelay > 0 then return end
        input.scrollDelay = SCROLL_REPEAT_INTERVAL
        if not self:MoveSelection(scrollDirections[input.scrollKey]) then stopScrolling(input) end
    end

    capture:SetScript('OnHide', stopScrolling)
    capture:SetScript('OnGamePadButtonDown', function(input, key)
        if frame.held[key] then return end
        frame.held[key] = true
        local direction = scrollDirections[key]
        if direction then
            stopScrolling(input)
            if self:MoveSelection(direction) then
                input.scrollKey = key
                input.scrollDelay = SCROLL_REPEAT_DELAY
                input:SetScript('OnUpdate', repeatScroll)
            end
        elseif key == 'PADDLEFT' or key == 'PADDRIGHT' then
            self:MoveChoice(key == 'PADDLEFT' and -1 or 1)
        elseif key == 'PADLSHOULDER' or key == 'PADRSHOULDER' then
            self:MoveRollPage(key == 'PADLSHOULDER' and -1 or 1)
        elseif key == 'PAD1' then
            frame.pressedItem, frame.pressedChoice = frame.selected, frame.choice
        end
    end)
    capture:SetScript('OnGamePadButtonUp', function(input, key)
        if not frame.held[key] then return end
        frame.held[key] = nil
        if input.scrollKey == key then stopScrolling(input) end
        if key == 'PAD1' then
            local item, choice = frame.pressedItem, frame.pressedChoice
            frame.pressedItem, frame.pressedChoice = nil, nil
            -- An expiring or moving row must never redirect a held vote.
            if item and choice ~= nil and item == frame.selected and choice == frame.choice then
                self:SubmitRoll(item, choice)
            end
        elseif key == 'PAD2' then
            self:ClosePanel()
        end
    end)
end

function loot:OpenPanel()
    if self.layoutEditing or (not self.preview and not self:CanOpenPanel()) then return false end
    if self.panel:IsShown() then return true end
    local chat = addon.Chat
    if chat:IsComposerRingOpen() then chat:CloseComposerRing(true)
    elseif chat:IsComposerOpen() then chat:CloseComposer() end
    local frame = self.panel
    frame.selected, frame.choice, frame.rollPage = nil, nil, 1
    frame.pressedItem, frame.pressedChoice = nil, nil
    frame.title:SetText(self.preview and (self.title .. ' · Preview') or self.title)
    wipe(frame.held)
    self:SetPanelStatus('')
    if not self.preview then
        self:SweepRolls()
        self:CaptureHistory()
    end
    frame:Show()
    self:RefreshPanel()
    return true
end

function loot:ClosePanel()
    if self.panel and not self.layoutEditing then self.panel:Hide() end
end

function loot:TogglePanel()
    if self.layoutEditing then return false end
    if self.panel and self.panel:IsShown() then self:ClosePanel(); return true end
    return self:OpenPanel()
end

function loot:SetPanelStatus(message)
    if self.panel then self.panel.status:SetText(message) end
end

local function revealSelection(frame)
    if frame.selected == frame.rows[1] then
        frame.list:ScrollToBegin(ScrollBoxConstants.NoScrollInterpolation)
    else
        frame.list:ScrollToElementData(frame.selected, ScrollBoxConstants.AlignNearest, 0,
            ScrollBoxConstants.NoScrollInterpolation)
    end
end

function loot:RefreshPanel()
    local frame = self.panel
    if self.layoutEditing or not frame or not frame:IsShown() then return end
    local preview = self.preview
    local pending, waiting = self:GetActiveRows(preview and preview.rolls)
    local history = preview and preview.history or self.historyRows or {}
    local rows, provider = {}, CreateDataProvider()
    local selectedKey = frame.selected and frame.selected.key
    local selectedWasVisible = frame.selected and frame.list:FindFrame(frame.selected)
    local selected
    local sections = {
        { label = 'Awaiting your roll', items = pending },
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
    if not selected then frame.choice, frame.rollPage = nil, 1 end
    frame.selected = selected or rows[1]
    frame.empty:SetText(self:HasHistory() and 'No group loot rolls yet.' or 'No active rolls. Loot history is unavailable.')
    frame.empty:SetShown(frame.selected == nil)
    frame.list:SetDataProvider(provider, selectedKey ~= nil and ScrollBoxConstants.RetainScrollPosition)
    if frame.selected and (not selected or selectedWasVisible) then
        revealSelection(frame)
    end
    self:RefreshSelection()
end

function loot:SelectRow(item, scroll)
    local frame = self.panel
    if not item or item == frame.selected then return end
    frame.selected, frame.choice, frame.rollPage = item, nil, 1
    self:SetPanelStatus('')
    if scroll then revealSelection(frame) end
    self:RefreshSelection()
end

function loot:MoveSelection(offset)
    local frame = self.panel
    for index, item in ipairs(frame.rows) do
        if item == frame.selected then
            local nextItem = frame.rows[index + offset]
            if not nextItem then return false end
            self:SelectRow(nextItem, true)
            return true
        end
    end
    return false
end

function loot:RefreshChoiceFocus()
    local frame = self.panel
    frame.list:ForEachFrame(function(row)
        if row.votes then updateRowFocus(row) end
    end)
end

function loot:RefreshSelection()
    local frame = self.panel
    local item = frame.selected
    local allowed = canChoose(item) and self:GetRollItem(item) or {}
    if not allowed[frame.choice] then
        frame.choice = nil
        for _, choice in ipairs(self.choices) do
            if allowed[choice.id] then frame.choice = choice.id; break end
        end
    end
    self:RefreshItemTooltip()
    self:RefreshChoiceFocus()
end

function loot:UpdatePanelCountdowns()
    local frame = self.panel
    if self.layoutEditing or not frame or not frame:IsShown() then return end
    frame.list:ForEachFrame(function(row)
        if row.item and row.item.id then row.status:SetText(rowStatus(row.item)) end
    end)
end

function loot:MoveChoice(offset)
    local frame = self.panel
    if frame.choice == nil or not canChoose(frame.selected) then return end
    local allowed = self:GetRollItem(frame.selected)
    local index
    for i, choice in ipairs(self.choices) do if choice.id == frame.choice then index = i; break end end
    if not index then return end
    for i = index + offset, offset < 0 and 1 or #self.choices, offset do
        local id = self.choices[i].id
        if allowed[id] then
            frame.choice = id
            self:RefreshChoiceFocus()
            return
        end
    end
end
