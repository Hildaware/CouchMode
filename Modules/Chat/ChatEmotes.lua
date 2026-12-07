-- All emotes on one surface, selected by a smoothed, center-relative pointer.
local _, addon = ...
local chat = addon.Chat
local Input = addon.ChatInput
local function db() return addon.db.profile.chat end
local ICON_SHEET = 'Interface\\AddOns\\CouchMode\\Resources\\Media\\Emotes\\emote-icons-focused.tga'
local EXTRA_ICON_SHEET = 'Interface\\AddOns\\CouchMode\\Resources\\Media\\Emotes\\emote-icons-extra.tga'
local COLUMNS, COLUMN_GAP, ROW_GAP, LABEL_HEIGHT = 11, 4, 4, 22
local DEADZONE, SMOOTH_TIME = 0.16, 0.075
local ROLL_TOKEN = 'RANDOM_ROLL'
local defaultRingEmotes = { 'WAVE', 'THANK', 'SIT', 'CLAP', 'CHEER', 'LAUGH', 'BYE', 'BOW' }
local emoteHistorySize = #defaultRingEmotes
local emotes = {
    { 'WAVE', 'Wave' }, { 'THANK', 'Thanks' }, { 'CHEER', 'Cheer' }, { 'LAUGH', 'Laugh' },
    { 'NOD', 'Nod' }, { 'NO', 'No' }, { 'APOLOGIZE', 'Apologize' }, { 'BYE', 'Goodbye' },
    { 'SALUTE', 'Salute' }, { 'FLIRT', 'Flirt' }, { 'DANCE', 'Dance' },
    { 'JOKE', 'Silly', label = 'Silly' }, { 'JOKE', 'Joke', label = 'Joke' },
    { 'FACEPALM', 'Facepalm' },
    -- Companion atlas cells are zero-based, left to right, then top to bottom.
    { 'BOW', 'Bow', extraIcon = 0 }, { 'CLAP', 'Clap', extraIcon = 1 },
    { 'HUG', 'Hug', extraIcon = 2 }, { 'KISS', 'Kiss', extraIcon = 3 },
    { 'SHRUG', 'Shrug', extraIcon = 4 }, { 'CRY', 'Cry', extraIcon = 5 },
    { 'ROFL', 'ROFL', extraIcon = 6 }, { 'POINT', 'Point', extraIcon = 7 },
    { 'FLEX', 'Flex', extraIcon = 8 }, { 'CHICKEN', 'Chicken', extraIcon = 9 },
    { 'SLEEP', 'Sleep', extraIcon = 10 }, { 'SIT', 'Sit', extraIcon = 11 },
    { 'KNEEL', 'Kneel', extraIcon = 12 }, { 'SHY', 'Shy', extraIcon = 13 },
    { 'CONGRATULATE', 'Congratulations', extraIcon = 14 }, { 'TRAIN', 'Train', extraIcon = 15 },
    { ROLL_TOKEN, ROLL or 'Roll', texture = 'Interface\\Buttons\\UI-GroupLoot-Dice-Up' },
}

local emoteIndices = {}
for index, spec in ipairs(emotes) do
    if not emoteIndices[spec[1]] then emoteIndices[spec[1]] = index end
end

local commandsByToken
local function nativeEmoteCommand(token)
    if not commandsByToken then
        commandsByToken = {}
        for i = 1, (MAXEMOTEINDEX or 0) do
            local name = _G['EMOTE' .. i .. '_TOKEN']
            local command = _G['EMOTE' .. i .. '_CMD1']
            if name and name ~= 'UNUSED' and command and not commandsByToken[name] then
                commandsByToken[name] = command:gsub('^/', '')
            end
        end
    end
    return commandsByToken[token]
end

local function emoteLabel(token, fallback)
    return nativeEmoteCommand(token) or fallback
end

function chat:SetComposerEmoteIcon(texture, index)
    local spec = index and emotes[index]
    if not spec or spec.texture then
        texture:SetTexture(spec and spec.texture or 3750314)
        texture:SetTexCoord(0, 1, 0, 1)
        return
    end
    texture:SetTexture(spec.extraIcon ~= nil and EXTRA_ICON_SHEET or ICON_SHEET)
    local cell = spec.extraIcon or (index - 1)
    local column, row = cell % 4, math.floor(cell / 4)
    local inset = 0.5 / 1024
    texture:SetTexCoord(column / 4 + inset, (column + 1) / 4 - inset,
        row / 4 + inset, (row + 1) / 4 - inset)
end

local function appendEmote(history, seen, token)
    if #history == emoteHistorySize or type(token) ~= 'string' or token == ROLL_TOKEN or seen[token] then return end
    if not emoteIndices[token] and not nativeEmoteCommand(token) then return end
    seen[token] = true
    history[#history + 1] = token
end

local function recentEmotes(first)
    local history, seen = {}, {}
    if first then appendEmote(history, seen, first) end
    local saved = db().composerEmoteHistory
    if type(saved) == 'table' then
        for _, token in ipairs(saved) do appendEmote(history, seen, token) end
    end
    return history, seen
end

function chat:GetComposerRingEmotes(limit)
    local tokens, seen = recentEmotes()
    for _, token in ipairs(defaultRingEmotes) do appendEmote(tokens, seen, token) end

    local slices = {}
    for i = 1, math.min(#tokens, limit - 1) do
        local token = tokens[i]
        local index = emoteIndices[token]
        local fallback = index and emotes[index][2] or token
        local label = emoteLabel(token, fallback):gsub('^%l', string.upper)
        if token == 'BYE' and GetLocale():sub(1, 2) == 'en' then label = 'Farewell' end
        slices[i] = { token = token, index = index, label = label }
    end
    local rollIndex = emoteIndices[ROLL_TOKEN]
    slices[#slices + 1] = { token = ROLL_TOKEN, index = rollIndex, label = emotes[rollIndex][2] }
    return slices, #emotes
end

local performingComposerEmote
function chat:WatchComposerEmotes()
    if self.composerEmoteWatcher then return end
    local function remember(token, _, suppressMoveError)
        -- Blizzard uses this flag for automatic emotes such as reading mail.
        if performingComposerEmote or not db().enabled or addon.Utils.IsSecretValue(suppressMoveError)
            or suppressMoveError or addon.Utils.IsSecretValue(token)
            or type(token) ~= 'string' then return end
        token = token:upper()
        if not emoteIndices[token] and not nativeEmoteCommand(token) then return end
        db().composerEmoteHistory = recentEmotes(token)
    end
    if C_ChatInfo and C_ChatInfo.PerformEmote then
        hooksecurefunc(C_ChatInfo, 'PerformEmote', remember)
    elseif DoEmote then
        hooksecurefunc('DoEmote', remember)
    else
        return
    end
    self.composerEmoteWatcher = true
end

function chat:BuildComposerEmotes(page)
    local frame = self.composer
    frame.emoteButtons = {}
    -- Keep the original indices for looking up cells in the icon sheets.
    local entries = {}
    for index, spec in ipairs(emotes) do
        entries[index] = { index = index, token = spec[1], name = spec.label or emoteLabel(spec[1], spec[2]) }
    end
    table.sort(entries, function(left, right)
        local order = strcmputf8i(left.name, right.name)
        if order == 0 then return left.index < right.index end
        return order < 0
    end)

    local surface = CreateFrame('Frame', nil, page)
    surface:SetPoint('TOPLEFT')
    surface:SetSize(page:GetWidth(), page:GetHeight() - LABEL_HEIGHT)
    frame.emoteSurface = surface
    local rows = math.ceil(#entries / COLUMNS)
    local width = (surface:GetWidth() - (COLUMNS - 1) * COLUMN_GAP) / COLUMNS
    local height = (surface:GetHeight() - (rows - 1) * ROW_GAP) / rows
    for i, entry in ipairs(entries) do
        local index = i
        local button = CreateFrame('Button', nil, surface, 'BackdropTemplate')
        button:SetSize(width, height)
        local x = ((i - 1) % COLUMNS) * (width + COLUMN_GAP)
        local y = math.floor((i - 1) / COLUMNS) * (height + ROW_GAP)
        button:SetPoint('TOPLEFT', x, -y)
        button.centerX, button.centerY = x + width / 2, y + height / 2
        button:SetBackdrop({ bgFile = 'Interface\\Buttons\\WHITE8X8',
            edgeFile = 'Interface\\Buttons\\WHITE8X8', edgeSize = 1 })
        button.emoteName = entry.name
        button.emoteToken = entry.token
        button.icon = button:CreateTexture(nil, 'ARTWORK')
        local iconSize = math.min(50, width - 4, height - 4)
        button.icon:SetSize(iconSize, iconSize)
        button.icon:SetPoint('CENTER')
        self:SetComposerEmoteIcon(button.icon, entry.index)
        button:SetScript('OnEnter', function()
            frame.emoteHover = index
            chat:RefreshComposerEmotes()
        end)
        button:SetScript('OnLeave', function()
            if frame.emoteHover == index then frame.emoteHover = nil end
            chat:RefreshComposerEmotes()
        end)
        button:RegisterForClicks('LeftButtonUp')
        button:SetScript('OnClick', function()
            if not chat.composerActive then chat:ResumeComposer() end
            frame.emotePointerActive, frame.emoteStickActive = false, false
            frame.leftReady = false
            frame.emoteIndex = index
            chat:PerformComposerEmote()
        end)
        frame.emoteButtons[i] = button
    end
    local bandOverlay = CreateFrame('Frame', nil, surface)
    bandOverlay:SetAllPoints()
    bandOverlay:SetFrameLevel(surface:GetFrameLevel() + 2)
    bandOverlay:EnableMouse(false)
    frame.emoteBand = bandOverlay:CreateLine(nil, 'OVERLAY')
    frame.emoteBand:SetThickness(1)
    frame.emoteBand:SetColorTexture(1, 0.78, 0.3, 0.45)
    frame.emoteBand:SetStartPoint('CENTER', surface, 0, 0)
    local origin = surface:CreateTexture(nil, 'OVERLAY')
    origin:SetSize(3, 3)
    origin:SetPoint('CENTER')
    origin:SetColorTexture(1, 0.78, 0.3, 0.5)
    local pointer = CreateFrame('Frame', nil, surface)
    pointer:SetSize(18, 18)
    pointer:SetFrameLevel(surface:GetFrameLevel() + 3)
    pointer:EnableMouse(false)
    for _, tick in ipairs({ { -6, 0, 5, 2 }, { 6, 0, 5, 2 },
        { 0, -6, 2, 5 }, { 0, 6, 2, 5 } }) do
        local outline = pointer:CreateTexture(nil, 'OVERLAY', nil, 0)
        outline:SetPoint('CENTER', tick[1], tick[2])
        outline:SetSize(tick[3] + 2, tick[4] + 2)
        outline:SetColorTexture(0, 0, 0, 1)
        local mark = pointer:CreateTexture(nil, 'OVERLAY', nil, 1)
        mark:SetPoint('CENTER', tick[1], tick[2])
        mark:SetSize(tick[3], tick[4])
        mark:SetColorTexture(1, 0.83, 0.35, 1)
    end
    frame.emotePointer = pointer
    frame.emoteLabel = page:CreateFontString(nil, 'OVERLAY')
    frame.emoteLabel:SetFont(addon.Media.ResolveFont(db().msgFontFace, 'Arial Narrow'), 18, '')
    frame.emoteLabel:SetPoint('BOTTOMLEFT', 0, 0)
    frame.emoteLabel:SetPoint('BOTTOMRIGHT', 0, 0)
    frame.emoteLabel:SetHeight(18)
    frame.emoteLabel:SetTextColor(1, 0.83, 0.4)
    page:SetScript('OnHide', function() frame.emoteHover = nil end)
    self:ResetComposerEmotePointer()
end

function chat:DrawComposerEmotePointer()
    local frame = self.composer
    if not frame.emotePointer then return end
    local shown = frame.emotePointerActive and self.composerView == 'emotes'
        and self.composerActive and not frame.channels:IsShown()
    frame.emotePointer:SetShown(shown)
    frame.emoteBand:SetShown(shown and (math.abs(frame.emotePointerX) + math.abs(frame.emotePointerY) > 0.001))
    if not shown then return end
    local buttons = frame.emoteButtons
    local halfWidth = (buttons[COLUMNS].centerX - buttons[1].centerX) / 2
    local halfHeight = (buttons[#buttons].centerY - buttons[1].centerY) / 2
    local x, y = frame.emotePointerX * halfWidth, frame.emotePointerY * halfHeight
    frame.emotePointer:ClearAllPoints()
    frame.emotePointer:SetPoint('CENTER', frame.emoteSurface, 'CENTER', x, y)
    frame.emotePointer:SetAlpha(frame.emoteStickActive and 1 or 0.5)
    frame.emoteBand:SetEndPoint('CENTER', frame.emoteSurface, x, y)
end

function chat:RefreshComposerEmotes()
    local frame = self.composer
    if not frame or not frame.emoteButtons then return end
    for i, button in ipairs(frame.emoteButtons) do
        if i == frame.emoteIndex or i == frame.emoteHover then
            button:SetBackdropColor(0.22, 0.16, 0.07, 0.96)
            button:SetBackdropBorderColor(1, 0.78, 0.3, 1)
        else
            button:SetBackdropColor(0.045, 0.05, 0.06, 0.88)
            button:SetBackdropBorderColor(0.4, 0.33, 0.2, 0.7)
        end
    end
    local selected = frame.emoteIndex or frame.emoteHover
    frame.emoteLabel:SetText(selected and frame.emoteButtons[selected].emoteName or 'Choose an emote')
    self:DrawComposerEmotePointer()
end

function chat:ResetComposerEmotePointer()
    local frame = self.composer
    frame.emotePointerX, frame.emotePointerY = 0, 0
    frame.emoteAimX, frame.emoteAimY = 0, 0
    frame.emotePointerActive, frame.emoteStickActive = true, false
    frame.emoteIndex, frame.emoteHover = nil, nil
    self:RefreshComposerEmotes()
end

function chat:MoveComposerEmote(dx, dy)
    local frame = self.composer
    frame.emotePointerActive, frame.emoteStickActive = false, false
    frame.leftReady = false
    local index = frame.emoteIndex or 1
    if frame.emoteIndex then
        if dy ~= 0 then
            local row = math.floor((index - 1) / COLUMNS)
            local column = (index - 1) % COLUMNS
            row = math.max(0, math.min(math.ceil(#emotes / COLUMNS) - 1, row + dy))
            index = math.min(#emotes, row * COLUMNS + column + 1)
        else
            local first = math.floor((index - 1) / COLUMNS) * COLUMNS + 1
            local count = math.min(COLUMNS, #emotes - first + 1)
            index = first + ((index - first + dx) % count)
        end
    end
    frame.emoteIndex, frame.emoteHover = index, nil
    self:RefreshComposerEmotes()
end

function chat:ComposerEmoteStick(x, y)
    local frame = self.composer
    local length = math.sqrt(x * x + y * y)
    if length < DEADZONE then
        frame.leftReady = true
        if frame.emoteStickActive then
            frame.emoteAimX, frame.emoteAimY = 0, 0
            frame.emoteStickActive = false
            frame.emoteIndex = nil
            self:RefreshComposerEmotes()
        end
        return
    end
    if not frame.leftReady then return end
    if not frame.emotePointerActive then
        frame.emotePointerX, frame.emotePointerY = 0, 0
    end
    local magnitude = math.min(1, (length - DEADZONE) / (1 - DEADZONE))
    local scale = magnitude / math.max(math.abs(x), math.abs(y))
    frame.emotePointerActive, frame.emoteStickActive = true, true
    frame.emoteAimX, frame.emoteAimY = x * scale, y * scale
    frame.emoteHover = nil
end

function chat:UpdateComposerEmotePointer(elapsed)
    local frame = self.composer
    if self.composerView ~= 'emotes' or frame.channels:IsShown() or not frame.emotePointerActive then
        self:DrawComposerEmotePointer()
        return
    end
    local blend = 1 - math.exp(-elapsed / SMOOTH_TIME)
    local x = frame.emotePointerX + (frame.emoteAimX - frame.emotePointerX) * blend
    local y = frame.emotePointerY + (frame.emoteAimY - frame.emotePointerY) * blend
    if math.abs(x - frame.emoteAimX) < 0.001 then x = frame.emoteAimX end
    if math.abs(y - frame.emoteAimY) < 0.001 then y = frame.emoteAimY end
    frame.emotePointerX, frame.emotePointerY = x, y
    local previous = frame.emoteIndex
    if frame.emoteStickActive then
        local rows = math.ceil(#emotes / COLUMNS)
        local row = math.max(0, math.min(rows - 1, math.floor((1 - y) * (rows - 1) / 2 + 0.5)))
        local column = math.max(0, math.min(COLUMNS - 1, math.floor((x + 1) * (COLUMNS - 1) / 2 + 0.5)))
        frame.emoteIndex = math.min(#emotes, row * COLUMNS + column + 1)
    else frame.emoteIndex = nil end
    if previous ~= frame.emoteIndex then self:RefreshComposerEmotes()
    else self:DrawComposerEmotePointer() end
end

function chat:PerformComposerEmoteToken(token)
    if token == ROLL_TOKEN then
        if RandomRoll and pcall(RandomRoll, 1, 100) then return true end
        return false, 'Unable to roll right now.'
    end

    local command = nativeEmoteCommand(token)
    local destination = Input:CaptureDraft()
    if not command or not destination then return false, 'This emote cannot be performed right now.' end

    -- Execute immediately through the same native dispatch as a quick reply.
    -- Never leave a slash command in the user's draft for a second submit.
    performingComposerEmote = true
    local success, reason = Input:SubmitPhrase('/' .. command, destination)
    performingComposerEmote = false
    if success then
        db().composerEmoteHistory = recentEmotes(token)
        return true
    end

    return false, reason or 'Unable to perform this emote.'
end

function chat:PerformComposerEmote()
    local frame = self.composer
    local button = frame.emoteButtons[frame.emoteIndex]
    if not button then return end
    local success, errorText = self:PerformComposerEmoteToken(button.emoteToken)
    if success then self:CloseComposer() elseif errorText then self:SetComposerStatus(errorText) end
end
