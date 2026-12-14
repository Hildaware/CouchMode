-- Protected message geometry stays in the renderer, as in Chattynator's
-- anchor chain. Scroll positions are message indices expressed in 30-unit
-- steps so the existing wheel, controller and scrollbar interfaces agree.
local _, addon = ...
local Feed = addon.ChatFeedProto
local Widgets = addon.ChatFeedWidgets
local PADDING = Widgets.PADDING
local STEP, GROUP_GAP = 30, 6

function Feed:NeedsAnchoredLayout()
    local history = self:IsHistoryVisible()
    for _, group in ipairs(self.groups) do
        local first = group.messages[1]
        if first and first.protected then
            if history then return true end
            -- Live mode displays only the unfaded suffix; retained protected
            -- groups that have faded must not keep the whole feed anchored
            -- (full-width slab backgrounds) after their instance ends.
            for _, msg in ipairs(group.messages) do
                if (msg._chatFadeAlpha or 1) > 0 then return true end
            end
        end
    end
    return false
end

function Feed:LayoutAnchored()
    self:StopLayoutAnimation()
    self.anchoredLayout = true
    local history = self:IsHistoryVisible()
    local rows = {}
    for groupIndex, group in ipairs(self.groups) do
        for messageIndex, message in ipairs(group.messages) do
            rows[#rows + 1] = { group = groupIndex, message = messageIndex, value = message }
        end
    end
    self.anchoredRows = rows
    self.scrollRange = math.max(0, #rows - 1) * STEP
    self.scrollOffset = history and math.min(self.scrollOffset or self.scrollRange, self.scrollRange)
        or self.scrollRange
    local newest = #rows - math.floor((self.scrollRange - self.scrollOffset) / STEP + 0.5)
    -- Only acquire enough rows to cover the viewport, even when every row is
    -- a single line. Older rows are clipped by the fixed viewport, never tested
    -- against secret coordinates. Live mode also honors the message count cap.
    local budget = history and math.max(1, math.ceil(self:GetViewportHeight() / self.fonts.msg.size))
        or self.maxLiveMessages
    local firstByGroup, lastByGroup = {}, {}
    local count = 0
    for index = newest, 1, -1 do
        local row = rows[index]
        if count >= budget or (not history and (row.value._chatFadeAlpha or 1) <= 0) then break end
        firstByGroup[row.group] = row.message
        lastByGroup[row.group] = lastByGroup[row.group] or row.message
        count = count + 1
    end

    local viewHeight = self:GetViewportHeight()
    self.scrollFrame:SetVerticalScroll(0)
    self.scrollChild:SetHeight(viewHeight)
    self.spacer:SetHeight(0)
    -- Break the old chain in full before changing its direction or row window.
    for _, g in ipairs(self.widgets) do
        g:ClearAllPoints()
        for _, line in ipairs(g.lines) do line:ClearAllPoints() end
    end
    local previous
    -- Bottom growth and history pin the newest selected message to the bottom.
    -- Top growth keeps arrival order and pins the oldest retained row at top.
    local bottomUp = history or self.growthDirection == 'bottom'
    local start, finish, increment = 1, #self.widgets, 1
    if bottomUp then start, finish, increment = #self.widgets, 1, -1 end
    for i = start, finish, increment do
        local g = self.widgets[i]
        g._displayed = firstByGroup[i] ~= nil
        g._feedY = nil
        if g._displayed then
            Widgets.RenderGroup(self, g, self.groups[i], false, firstByGroup[i], lastByGroup[i])
            -- Text anchors reference the viewport or neighboring text, never
            -- their own group. The group then surrounds the text; this keeps
            -- the dependency graph acyclic in both growth directions.
            g:ClearAllPoints()
            local first, last = firstByGroup[i], lastByGroup[i]
            local from, to, step = first, last, 1
            if bottomUp then from, to, step = last, first, -1 end
            for message = from, to, step do
                local line = g.lines[message]
                line:ClearAllPoints()
                if bottomUp then
                    if message < last then
                        line:SetPoint('BOTTOMLEFT', g.lines[message + 1], 'TOPLEFT', 0, g._lineGap)
                    elseif previous then
                        line:SetPoint('BOTTOMLEFT', previous, 'TOPLEFT', g._messageLeft, GROUP_GAP + g._lineGap)
                    else
                        line:SetPoint('BOTTOMLEFT', self.scrollChild, 'BOTTOMLEFT', PADDING + g._messageLeft, PADDING + g._lineGap)
                    end
                else
                    if message > first then
                        line:SetPoint('TOPLEFT', g.lines[message - 1], 'BOTTOMLEFT', 0, -g._lineGap)
                    elseif previous then
                        line:SetPoint('TOPLEFT', previous, 'BOTTOMLEFT', g._messageLeft, -GROUP_GAP - g._bodyTop)
                    else
                        line:SetPoint('TOPLEFT', self.scrollChild, 'TOPLEFT', PADDING + g._messageLeft, -PADDING - g._bodyTop)
                    end
                end
            end
            g:SetPoint('TOPLEFT', g.lines[first], 'TOPLEFT', -g._messageLeft, g._bodyTop)
            g:SetPoint('BOTTOMRIGHT', g.lines[last], 'BOTTOMRIGHT', Widgets.RIGHT_FADE_SPACE, -g._lineGap)
            g:Show()
            Widgets.ApplyDisplayAlpha(g, history)
            previous = g
        else
            g:Hide()
        end
    end
    -- A bounded viewport replaces content-size arithmetic while protected
    -- rows are present. Its size depends only on configured fonts and row cap.
    local rowBudget = self.fonts.msg.size * 2 + self.fonts.name.size + self.fonts.channel.size + 10
    self.contentHeight = count > 0 and math.min(self.maxContentHeight, math.max(200, count * rowBudget)) or 0
end

function Feed:SetAnchoredScrollOffset(offset)
    self.scrollOffset = math.max(0, math.min(self.scrollRange, math.floor(offset / STEP + 0.5) * STEP))
    self:LayoutAnchored()
end

-- Preserve the reader's message across rebuilds which remove older records.
function Feed:GetScrollAnchor()
    if not self.anchoredLayout then return end
    local index = math.floor(self.scrollOffset / STEP + 0.5) + 1
    local row = self.anchoredRows and self.anchoredRows[index]
    return row and row.value
end

function Feed:RestoreScrollAnchor(message)
    if not self.anchoredLayout then return false end
    for index, row in ipairs(self.anchoredRows or {}) do
        if row.value == message then
            self:RestoreScrollOffset((index - 1) * STEP)
            return true
        end
    end
    -- The bookmarked message itself expired; resume at the oldest retained row.
    self:RestoreScrollOffset(0)
    return true
end

function Feed:RevealAnchoredMessage(groupIndex, messageIndex)
    for index, row in ipairs(self.anchoredRows or {}) do
        if row.group == groupIndex and row.message == messageIndex then
            self:SetAnchoredScrollOffset((index - 1) * STEP)
            if self.onScrollChanged then self.onScrollChanged() end
            return
        end
    end
end
