--[[ ChatFeedWidgets.lua
The visual anatomy of a single message group in the Chat feed.

Owns the group frame hierarchy (portrait, identity header and message lines),
the shared geometry constants, the hyperlink interaction policy, and per-group
measurement and rendering. Everything that spans *many* groups -
pooling, layout, scrolling, fading and motion - lives in
`ChatFeed`, which drives this module through `RenderGroup`/`ResetGroup`.

Styling (colors, fonts, icons, aliases) stays in `addon.Chat` so it remains in
one place.
]]

local addonName, addon = ...
local addon = addon or LibStub('AceAddon-3.0'):GetAddon(addonName)

local M = {}
local isSecret = addon.Utils.IsSecretValue

--#region ── Geometry ──────────────────────────────────────────────────────────

local PADDING      = 24 -- includes the feather around portraits at the viewport edges
local ICON_SIZE    = 40
local ICON_GAP     = 8
local ICON_TOP_PAD = 8
local NAME_GAP     = 2
local MSG_TOP_GAP  = 6
local LINE_GAP     = 2
local RIGHT_FADE_SPACE = 32 -- leave room inside the viewport for the longer right fade

-- Portrait decoration borrowed from the overhead Chat Bubbles widget.
local ICON_BORDER_ATLAS = 'spellbook-item-iconframe'

M.PADDING       = PADDING
M.RIGHT_FADE_SPACE = RIGHT_FADE_SPACE

--#endregion

--#region ── Hyperlink interaction policy ─────────────────────────────────────

-- Blizzard's ChatFrameMixin sends clicks through SetItemRef, but forwards
-- hover independently. Keep that distinction here: only links whose normal
-- presentation is a GameTooltip may open one on hover. In particular,
-- journal/dungeonScore and trade links have LinkUtil click handlers that open
-- panels, so they deliberately stay click-only.
local HOVER_TOOLTIP_LINK_TYPES = {
    achievement = true,
    battlepet = true,
    currency = true,
    enchant = true,
    item = true,
    quest = true,
    spell = true,
}

---@param link string
---@return string|nil
local function getLinkType(link)
    if type(link) ~= 'string' then return nil end

    -- FontString hyperlink callbacks normally supply the bare link
    -- ("item:..."). Support complete markup too so this remains robust for
    -- clients/widgets that pass the original chat token.
    return link:match('^([^:|]+):') or link:match('|H([^:|]+):')
end

---@param link string
---@return boolean
local function supportsHoverTooltip(link)
    return HOVER_TOOLTIP_LINK_TYPES[getLinkType(link)] == true
end

--#endregion

--#region ── Widget factories ──────────────────────────────────────────────────

---@param parent Frame
---@return FontString
local function createLine(parent)
    local fs = parent:CreateFontString(nil, 'OVERLAY', 'ChatFontNormal')
    fs:SetJustifyH('LEFT')
    fs:SetJustifyV('TOP')
    fs:SetWordWrap(true)
    fs:SetNonSpaceWrap(false)
    if fs.SetHyperlinksEnabled then pcall(fs.SetHyperlinksEnabled, fs, true) end
    if fs.SetHyperlinkPropagateToParent then pcall(fs.SetHyperlinkPropagateToParent, fs, true) end

    fs:Hide()
    return fs
end

--- Anchors a group across its parent's padded width at the given top offset.
---@param g Frame
---@param parent Frame
---@param y number
function M.AnchorGroup(g, parent, y)
    g._feedY = y
    g:ClearAllPoints()
    g:SetPoint('TOPLEFT', parent, 'TOPLEFT', PADDING, y)
    g:SetPoint('TOPRIGHT', parent, 'TOPRIGHT', -PADDING, y)
end

---@param parent Frame
---@return Frame
function M.CreateGroup(parent)
    local g = CreateFrame('Frame', nil, parent)
    g:SetPoint('TOPLEFT', parent, 'TOPLEFT')
    g:SetPoint('TOPRIGHT', parent, 'TOPRIGHT')
    g:EnableMouse(true)
    -- FontStrings propagate hyperlink events to this frame. The parent must
    -- also opt into hyperlink handling before its scripts receive them.
    if g.SetHyperlinksEnabled then pcall(g.SetHyperlinksEnabled, g, true) end

    local chatModule = addon.Chat
    g.background = addon.ChatFeedBackground.Create(g, {
        opacity = chatModule and chatModule:GroupBackgroundOpacity() or nil,
    })

    g.lines = {}

    -- 2D portrait/icon. No 3D models: they are expensive per group.
    local icon = g:CreateTexture(nil, 'ARTWORK')
    icon:SetSize(ICON_SIZE, ICON_SIZE)
    icon:SetPoint('TOPLEFT', g, 'TOPLEFT', 0, -ICON_TOP_PAD)
    icon:Hide()
    g.icon = icon

    -- Decorative frame, matching the overhead bubble portrait.
    local iconBorder = g:CreateTexture(nil, 'OVERLAY', nil, 1)
    iconBorder:SetAtlas(ICON_BORDER_ATLAS)
    -- The atlas's visual frame is offset within its bounds. Compact mode scales
    -- these offsets along with the portrait so the frame keeps the same ratio.
    iconBorder:SetPoint('TOPRIGHT', icon, 'TOPRIGHT', 2, 2)
    iconBorder:SetPoint('BOTTOMLEFT', icon, 'BOTTOMLEFT', -12, -6)
    iconBorder:Hide()
    g.iconBorder = iconBorder

    local spec = g:CreateTexture(nil, 'OVERLAY', nil, 2)
    spec:SetSize(14, 14)
    spec:SetPoint('BOTTOMRIGHT', icon, 'BOTTOMRIGHT', 5, -5)
    spec:Hide()
    g.spec = spec

    -- Text block. Positioned per-render in RenderGroup so the icon column can
    -- collapse entirely when a speaker has no icon.
    local name = g:CreateFontString(nil, 'OVERLAY', 'ChatFontNormal')
    name:SetJustifyH('LEFT')
    name:SetWordWrap(false)
    name:SetPoint('TOPLEFT', g, 'TOPLEFT', 0, 0)
    g.name = name

    local channel = g:CreateFontString(nil, 'OVERLAY', 'ChatFontNormal')
    channel:SetJustifyH('LEFT')
    channel:SetWordWrap(false)
    channel:SetPoint('TOPLEFT', g, 'TOPLEFT', 0, 0)
    g.channel = channel

    -- The context menu belongs to the speaker identity, not message text.
    -- Keeping this hitbox out of the line area leaves message-line hyperlinks
    -- free to propagate to this group's Blizzard link handlers.
    local identityMenu = CreateFrame('Button', nil, g)
    identityMenu:SetFrameLevel(g:GetFrameLevel() + 10)
    identityMenu:RegisterForClicks('RightButtonUp')
    identityMenu:SetScript('OnClick', function()
        if addon.Chat and addon.Chat.ShowGroupMenu then addon.Chat:ShowGroupMenu(g) end
    end)
    identityMenu:Hide()
    g.identityMenu = identityMenu

    g:SetScript('OnHyperlinkClick', function(_, link, text, button)
        if isSecret(link) or isSecret(text) then return end
        if getLinkType(link) == 'couchmodelanguage' then return end
        if SetItemRef then SetItemRef(link, text, button, g) end
    end)

    g:SetScript('OnHyperlinkEnter', function(_, link)
        if isSecret(link) then return end
        if getLinkType(link) == 'couchmodelanguage' then
            local index = tonumber(link:match('^couchmodelanguage:(%d+)$'))
            local msg = index and g.groupData and g.groupData.messages[index]
            local language = msg and addon.Chat:NonDefaultLanguage(msg)
            if language and GameTooltip then
                GameTooltip:SetOwner(g, 'ANCHOR_CURSOR')
                GameTooltip:SetText(language)
                GameTooltip:Show()
            end
            return
        end
        if not supportsHoverTooltip(link) or not GameTooltip then return end

        GameTooltip:SetOwner(g, 'ANCHOR_CURSOR')
        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, link)
        if ok then
            GameTooltip:Show()
        else
            GameTooltip:Hide()
        end
    end)

    g:SetScript('OnHyperlinkLeave', function()
        -- Do not dismiss a tooltip which another widget took ownership of.
        if GameTooltip and GameTooltip:GetOwner() == g then GameTooltip:Hide() end
    end)
    g:SetScript('OnMouseUp', function(_, button)
        local group = g.groupData
        if button == 'RightButton' and group and group.messages[1].protected then
            addon.Chat:ShowGroupMenu(g)
        end
    end)

    return g
end

--- Resets a group widget to a pristine state so it can be returned to the pool.
---@param g Frame
function M.ResetGroup(g)
    g:Hide()
    local chat = addon.Chat
    for i = 1, #g.lines do
        local line = g.lines[i]
        chat:SetTextPlain(line, '')
        line._revealedText = nil
        line:Hide()
        line:ClearAllPoints()
        line:SetAlpha(1)
    end
    chat:CancelTextFade(g.name)
    chat:CancelTextFade(g.channel)
    g.name._revealedText = nil
    g.channel._revealedText = nil
    g.name._fadedText = nil
    g.channel._fadedText = nil
    g.name:SetAlpha(1)
    g.channel:SetAlpha(1)
    g.icon:Hide()
    g.iconBorder:Hide()
    g.spec:Hide()
    g.identityMenu:Hide()
    if g.historyHighlight then g.historyHighlight:Hide() end
    g.icon:SetAlpha(1)
    g.iconBorder:SetAlpha(1)
    g.spec:SetAlpha(1)
    chat:SetTextPlain(g.name, '')
    chat:SetTextPlain(g.channel, '')
    g:ClearAllPoints()
    g._wasLaidOut = false
    g._displayed = nil
    g._lineAlphas = nil
    g._lineHeights = nil
    g._lineOffsets = nil
    g._lineWidths = nil
    g._lineTexts = nil
    g._metrics = nil
    g._anchoredText = nil
    g._bodyTop = nil
    g._lineGap = nil
    g._messageLeft = nil
    g._lastDisplayedMessage = nil
    g._feedY = nil
    g._firstDisplayedMessage = nil
    g.groupData = nil
    g.background:SetAlpha(1)
    local parent = g:GetParent()
    g:SetPoint('TOPLEFT', parent, 'TOPLEFT')
    g:SetPoint('TOPRIGHT', parent, 'TOPRIGHT')
    g:Hide()
end

--- Applies the current live/history alpha state after a group becomes visible.
---@param g Frame
---@param historyVisible boolean
function M.ApplyDisplayAlpha(g, historyVisible)
    local messages = g.groupData and g.groupData.messages or {}
    local lineAlphas = g._lineAlphas
    local headerAlpha = 0

    for i = 1, #messages do
        local liveAlpha = (lineAlphas and lineAlphas[i]) or 1
        local alpha = historyVisible and 1 or liveAlpha
        local line = g.lines[i]
        if line and line:IsShown() and line:GetAlpha() ~= alpha then
            line:SetAlpha(alpha)
        end
        headerAlpha = math.max(headerAlpha, alpha)
    end

    if g.background:GetAlpha() ~= headerAlpha then g.background:SetAlpha(headerAlpha) end
    if g.name:GetAlpha() ~= headerAlpha then g.name:SetAlpha(headerAlpha) end
    if g.channel:GetAlpha() ~= headerAlpha then g.channel:SetAlpha(headerAlpha) end
    if g.icon:GetAlpha() ~= headerAlpha then g.icon:SetAlpha(headerAlpha) end
    if g.iconBorder:GetAlpha() ~= headerAlpha then g.iconBorder:SetAlpha(headerAlpha) end
    if g.spec:GetAlpha() ~= headerAlpha then g.spec:SetAlpha(headerAlpha) end
end

--#endregion

--#region ── Per-group rendering ─────────────────────────────────────────────────

local function acquireLine(g, index)
    local fs = g.lines[index]
    if not fs then
        fs = createLine(g)
        g.lines[index] = fs
    end
    fs:Show()
    return fs
end

--- Sets a FontString's text. Newly arriving groups animate; historical
--- rebuilds (filter change, resize) render instantly and are marked revealed so
--- they never re-animate later.
---@param fs FontString
---@param text string
---@param animate boolean
local function applyText(fs, text, animate)
    local chat = addon.Chat
    if animate then
        chat:Reveal(fs, text)
    else
        fs._revealedText = text or ''
    end
end

--- Applies a channel/name label. New groups fade the label in; rebuilds snap it.
---@param fs FontString
---@param animate boolean
local function applyHeader(fs, animate, protected)
    local chat = addon.Chat
    if animate then
        chat:FadeInText(fs)
    else
        chat:CancelTextFade(fs)
        fs._fadedText = not protected and not fs._secretText and (fs:GetText() or '') or nil
        fs:SetAlpha(1)
    end
end

--- Applies the message font, skipping the engine call when it is unchanged.
local function applyLineFont(fs, face, size)
    if fs._fontFace ~= face or fs._fontSize ~= size then
        fs:SetFont(face, size, 'OUTLINE')
        fs._fontFace, fs._fontSize = face, size
    end
end

--- Applies the wrap width, skipping the engine call when it is unchanged.
local function applyLineWidth(fs, width)
    if fs._textWidth ~= width then
        fs:SetWidth(width)
        fs._textWidth = width
    end
end

-- Measure the complete text before reveal starts; restricted text uses its
-- available column width rather than inspecting secret measurements.
local function textWidth(fs, limit)
    if fs._secretText then return limit end
    local width = fs:GetStringWidth()
    if isSecret(width) or type(width) ~= 'number' then return limit end
    return math.min(math.max(width, 0), limit)
end

local function headerHeight(fs, fontSize)
    local height = fs:GetHeight()
    if isSecret(height) then return fontSize end
    return math.max(height or 0, fontSize)
end

--- Renders one group widget and returns its height.
---@param feed table  the owning ChatFeed (supplies width, fonts and history mode)
---@param g Frame
---@param group ChatGroup
---@param animate boolean?  reveal text character-by-character (new messages)
---@param firstMessage number? first message displayed from this group
---@param lastMessage number? last message displayed while browsing anchored rows
---@return number height
function M.RenderGroup(feed, g, group, animate, firstMessage, lastMessage)
    local chat = addon.Chat
    local first = group.messages[1]
    g.groupData = group
    -- Release bounds derived from last render's text before reanchoring it.
    g:ClearAllPoints()

    local top = 0
    local compactMode = feed.compactMode == true
    local iconSize = compactMode and (ICON_SIZE / 2) or ICON_SIZE
    local iconGap = compactMode and (ICON_GAP / 2) or ICON_GAP
    local iconTopPad = compactMode and (ICON_TOP_PAD / 2) or ICON_TOP_PAD

    local showsIdentity = chat:GroupShowsIdentity(group)
    local hasIcon = false
    local channelH = feed.fonts.channel.size
    local nameH = feed.fonts.name.size
    local showsChannel = true
    local headerRight, headerBottom
    if showsIdentity then
        -- Release any prior pooled row's explicit widths before styling the
        -- next identity so GetStringWidth measures the new speaker's name.
        g.name:SetWidth(0)
        g.channel:SetWidth(0)
        hasIcon = chat:StyleIdentity(g, first, feed) == true
        showsChannel = g.channel:IsShown()
        local headerX = hasIcon and (iconSize + iconGap) or 0
        local channelTop = top + (hasIcon and iconTopPad or 0)

        g.icon:ClearAllPoints()
        g.icon:SetSize(iconSize, iconSize)
        g.icon:SetPoint('TOPLEFT', g, 'TOPLEFT', 0, -(top + iconTopPad))
        g.iconBorder:ClearAllPoints()
        local borderScale = compactMode and 0.5 or 1
        g.iconBorder:SetPoint('TOPRIGHT', g.icon, 'TOPRIGHT', 2 * borderScale, 2 * borderScale)
        g.iconBorder:SetPoint('BOTTOMLEFT', g.icon, 'BOTTOMLEFT', -12 * borderScale, -6 * borderScale)
        g.spec:ClearAllPoints()
        g.spec:SetSize(compactMode and 7 or 14, compactMode and 7 or 14)
        g.spec:SetPoint('BOTTOMRIGHT', g.icon, 'BOTTOMRIGHT', compactMode and 2.5 or 5, compactMode and -2.5 or -5)

        g.channel:ClearAllPoints()
        g.name:ClearAllPoints()
        -- RebuildGroup can run before a pooled frame's anchors resolve, so its
        -- GetWidth() may still be zero. The feed width is established before
        -- groups are rendered and is stable for both new and pooled widgets.
        local headerWidth = math.max(feed.width - PADDING * 2 - RIGHT_FADE_SPACE - headerX - 4, 1)
        if compactMode then
            local measuredNameWidth = g.name._secretText and 0 or textWidth(g.name, headerWidth * 0.6)
            local nameWidth = measuredNameWidth > 0 and measuredNameWidth or (headerWidth * 0.4)
            local channelWidth = math.max(headerWidth - nameWidth - NAME_GAP, 1)
            nameWidth = showsChannel and math.max(nameWidth, 1) or headerWidth
            g.name:SetWidth(nameWidth)
            g.name:SetPoint('TOPLEFT', g, 'TOPLEFT', headerX, -channelTop)
            g.channel:SetWidth(channelWidth)
            g.channel:SetPoint('LEFT', g.name, 'RIGHT', NAME_GAP, 0)
            channelH = headerHeight(g.channel, feed.fonts.channel.size)
            nameH = headerHeight(g.name, feed.fonts.name.size)
            if showsChannel then
                headerRight = headerX + nameWidth + NAME_GAP + textWidth(g.channel, channelWidth)
            end
        else
            g.channel:SetWidth(headerWidth)
            g.channel:SetPoint('TOPLEFT', g, 'TOPLEFT', headerX, -channelTop)
            if showsChannel then
                channelH = headerHeight(g.channel, feed.fonts.channel.size)
            end
            g.name:SetWidth(headerWidth)
            g.name:SetPoint('TOPLEFT', g, 'TOPLEFT', headerX, -(channelTop + channelH + NAME_GAP))
            nameH = headerHeight(g.name, feed.fonts.name.size)
        end

        local textBottom
        if compactMode then
            textBottom = channelTop + math.max(channelH, nameH)
        else
            textBottom = channelTop + channelH + NAME_GAP + nameH
        end
        local iconBottom = top + (hasIcon and (iconTopPad + iconSize) or 0)
        local messageTop = math.max(textBottom, iconBottom) + MSG_TOP_GAP
        headerBottom = messageTop - MSG_TOP_GAP
        if not headerRight then
            headerRight = headerX + math.max(textWidth(g.name, headerWidth), textWidth(g.channel, headerWidth))
        end
        if hasIcon then headerRight = math.max(headerRight, iconSize + 8) end

        g.identityMenu:ClearAllPoints()
        g.identityMenu:SetPoint('TOPLEFT', g, 'TOPLEFT', 0, -top)
        g.identityMenu:SetPoint('BOTTOMRIGHT', g, 'TOPRIGHT', 0, -(messageTop - MSG_TOP_GAP))
        g.identityMenu:Show()

        local animateHeader = not first.protected and animate ~= false
        applyHeader(g.channel, animateHeader, first.protected)
        applyHeader(g.name, animateHeader, first.protected)
    else
        g.icon:Hide()
        g.iconBorder:Hide()
        g.spec:Hide()
        g.identityMenu:Hide()
        chat:SetTextPlain(g.name, '')
        chat:SetTextPlain(g.channel, '')
        g.name._revealedText = nil
        g.channel._revealedText = nil
        g.name._fadedText = nil
        g.channel._fadedText = nil
        g.name:SetAlpha(1)
        g.channel:SetAlpha(1)
    end

    local function messageTopFor(groupTop)
        if not showsIdentity then return groupTop end
        local channelTop = groupTop + (hasIcon and iconTopPad or 0)
        local textBottom
        if compactMode then
            textBottom = channelTop + math.max(channelH, nameH)
        else
            textBottom = channelTop + channelH + NAME_GAP + nameH
        end
        local iconBottom = groupTop + (hasIcon and (iconTopPad + iconSize) or 0)
        return math.max(textBottom, iconBottom) + MSG_TOP_GAP
    end

    -- Measure every line against its complete text so the scroll geometry stays
    -- stable while the visible text is being revealed.
    local messageLeft = compactMode and hasIcon and (iconSize + iconGap) or 0
    local lineGap = showsIdentity and LINE_GAP or 0
    local available = math.max(feed.width - PADDING * 2 - RIGHT_FADE_SPACE - messageLeft, 40)
    local msgFace, msgSize = feed.fonts.msg.face, feed.fonts.msg.size
    local messages = group.messages
    local messageCount = math.min(lastMessage or #messages, #messages)
    g._lastDisplayedMessage = messageCount
    -- Anchor layout also covers public messages neighboring protected rows:
    -- their positions can inherit secret geometry through the anchor chain.
    g._anchoredText = first.protected == true or feed.anchoredLayout == true
    g._messageLeft = messageLeft
    g._lineHeights = g._lineHeights or {}
    g._lineOffsets = g._lineOffsets or {}
    g._lineWidths = g._lineWidths or {}
    g._lineTexts = g._lineTexts or {}
    for i = 1, messageCount do
        local msg = messages[i]
        local fs = acquireLine(g, i)
        chat:StyleLine(fs, msg, i == 1 and showsIdentity)
        fs:SetMaxLines(0)
        fs:SetHeight(0)
        fs:SetNonSpaceWrap(g._anchoredText)
        applyLineWidth(fs, available)
        if msg.protected then
            applyLineFont(fs, msgFace, msgSize)
            chat:SetTextPlain(fs, msg.text)
            fs._revealedText = nil
            g._lineTexts[i] = nil
            g._lineHeights[i] = 0 -- No numeric geometry for protected text.
            g._lineWidths[i] = textWidth(fs, available)
        else
            local text, face = chat:LanguagePresentation(msg, i, msgFace, msgSize)
            g._lineTexts[i] = text
            applyLineFont(fs, face, msgSize)
            chat:SetTextPlain(fs, text)
            local height
            if g._anchoredText then
                height = 0
            elseif showsIdentity then
                height = fs:GetHeight()
            else
                height = fs:GetStringHeight()
            end
            if isSecret(height) or type(height) ~= 'number' or (not showsIdentity and height <= 0) then
                height = msgSize
            end
            g._lineHeights[i] = height
            g._lineWidths[i] = textWidth(fs, available)
        end
    end

    local heights = {}
    local suffixHeight = 0
    for i = messageCount, 1, -1 do
        suffixHeight = suffixHeight + g._lineHeights[i] + lineGap
        heights[i] = math.max(messageTopFor(0) + suffixHeight, hasIcon and (iconTopPad + iconSize) or 0)
    end
    g._metrics = {
        lastMessage = messageCount,
        heights = heights,
        messages = messages,
        textOnly = not showsIdentity,
    }

    firstMessage = math.max(1, math.min(firstMessage or 1, messageCount))
    g._firstDisplayedMessage = firstMessage
    local historyVisible = feed:IsHistoryVisible()
    local lineAlphas = g._lineAlphas
    local bodyTop = messageTopFor(top)
    local y = bodyTop
    local bodyRight = messageLeft
    for i = firstMessage, messageCount do
        local msg = messages[i]
        local fs = g.lines[i]
        bodyRight = math.max(bodyRight, messageLeft + g._lineWidths[i])
        local alpha = msg._chatFadeAlpha or ((lineAlphas and lineAlphas[i]) or 1)
        if lineAlphas then lineAlphas[i] = alpha end
        if historyVisible then alpha = 1 end
        if fs:GetAlpha() ~= alpha then fs:SetAlpha(alpha) end
        if not msg.protected then
            applyText(fs, g._lineTexts[i], animate ~= false)
        end
        fs:ClearAllPoints()
        if g._anchoredText and i > firstMessage then
            fs:SetPoint('TOPLEFT', g.lines[i - 1], 'BOTTOMLEFT', 0, -lineGap)
        else
            fs:SetPoint('TOPLEFT', g, 'TOPLEFT', messageLeft, -y)
        end
        g._lineOffsets[i] = y
        fs:Show()
        y = y + g._lineHeights[i] + lineGap
    end

    for i = 1, #g.lines do
        if i < firstMessage or i > messageCount then
            local fs = g.lines[i]
            g._lineOffsets[i] = nil
            chat:SetTextPlain(fs, '')
            fs._revealedText = nil
            fs:Hide()
        end
    end
    local height = heights[firstMessage]
    -- The feed installs the group's final anchors after rendering its text.
    if g._anchoredText then
        g:SetHeight(0)
        g._bodyTop = bodyTop
        g._lineGap = lineGap
        g.background:SetAnchoredShape()
    else
        g:SetHeight(height)
        g.background:SetShape(headerRight, headerBottom, bodyTop, bodyRight, height, hasIcon)
    end
    return height
end

--#endregion

if addon then addon.ChatFeedWidgets = M end
return M
