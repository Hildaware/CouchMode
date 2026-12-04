local addonName, addon = ...

local SCREENSHOTS = 'Interface\\AddOns\\' .. addonName .. '\\Resources\\Media\\Guide\\'
local guides = {
    bags = {
        crop = { 197, 796, 34, 990 },
        views = {
            {
                name = 'Inventory List',
                description = 'Browse your items in a list, and collapse category headers to hide groups you do not need. '
                    .. 'Use the left and right shoulder buttons (L1/R1 or LB/RB) to filter by item type.',
                screenshot = 'bags.png',
            },
        },
    },
    chat = {
        crop = { 29, 995, 27, 997 },
        views = {
            {
                name = 'Console-Style Chat',
                description = 'Read chat in a console-style feed with character portraits, color-coded channel labels, '
                    .. 'and softly shaded backgrounds behind each conversation group.',
                screenshot = 'chat.png',
            },
            {
                name = 'CouchMode Ring',
                description = 'Set a keybind first: choose Chat Composer under CouchMode in WoW’s Keybindings. '
                    .. 'Use it to open the Ring for chat channels, quick replies, emotes, and the virtual keyboard.',
                screenshot = 'couchmode-ring.png',
                crop = { 0, 1024, 0, 1024 },
            },
            {
                name = 'Quick Replies',
                description = 'Choose a saved message from the ring and send it without typing.',
                screenshot = 'quick-reply.png',
                crop = { 0, 1024, 0, 1024 },
            },
            {
                name = 'Emotes',
                description = 'Browse and send emotes with your controller.',
                screenshot = 'emotes.png',
                crop = { 0, 1024, 0, 1024 },
            },
            {
                name = 'Virtual Keyboard',
                description = 'Open the on-screen keyboard to write your own message with a controller.',
                screenshot = 'virtual-keyboard.png',
                crop = { 0, 1024, 229, 775 },
            },
        },
    },
    lootRolls = {
        crop = { 0, 1024, 131, 854 },
        views = {
            {
                name = 'Group Loot',
                description = 'A small on-screen indicator shows when loot rolls are waiting. '
                    .. 'Choose Loot in the CouchMode Ring to open the roll list.',
                screenshot = 'loot.png',
            },
        },
    },
    minimap = {
        crop = { 0, 1024, 94, 931 },
        views = {
            {
                name = 'Minimap',
                description = 'The rectangular minimap gives you a wide view of your surroundings in a compact corner panel.',
                screenshot = 'minimap.png',
            },
            {
                name = 'Minimap Expanded',
                description = 'Bind Toggle Minimap Expanded under CouchMode to open a larger view with labeled quest markers. '
                    .. 'Use the left shoulder button (L1/LB) to zoom out all the way to the world map, and the right shoulder button (R1/RB) to zoom in.',
                screenshot = 'minimap-expanded.png',
            },
            {
                name = 'World Map',
                description = 'Zoom out from your zone to see the entire world map, with quest markers on supported map views.',
                screenshot = 'world-map.png',
            },
        },
    },
}

function addon.Profiles.HasModulePreview(key)
    return guides[key] ~= nil
end

function addon.Profiles.CreateModulePreview(parent, label)
    local preview = CreateFrame('Frame', nil, parent)
    preview:SetPoint('TOPLEFT', parent, 'TOPLEFT', 24, -35)
    preview:SetPoint('BOTTOMRIGHT', parent, 'BOTTOMRIGHT', -24, 66)
    preview:Hide()

    local heading = label(preview, 'GameFontNormalLarge', 200)
    heading:SetPoint('TOPLEFT', preview, 'TOPLEFT', 0, -63)

    local description = label(preview, 'GameFontHighlight', 200)
    description:SetPoint('TOPLEFT', heading, 'BOTTOMLEFT', 0, -10)
    description:SetWordWrap(true)

    local canvas = CreateFrame('Frame', nil, preview)
    canvas:SetPoint('TOPLEFT', preview, 'TOPLEFT', 222, 0)
    canvas:SetPoint('BOTTOMRIGHT', preview, 'BOTTOMRIGHT', 0, 0)

    local screenshot = canvas:CreateTexture(nil, 'ARTWORK')
    screenshot:SetPoint('CENTER', canvas, 'CENTER', 0, 5)

    local function arrow(direction, textureName, point, relativePoint, offset)
        local control = CreateFrame('Button', nil, canvas)
        control:SetSize(28, 28)
        control:SetPoint(point, screenshot, relativePoint, offset, 0)
        local texture = 'Interface\\Buttons\\UI-SpellbookIcon-' .. textureName .. 'Page-'
        control:SetNormalTexture(texture .. 'Up')
        control:SetPushedTexture(texture .. 'Down')
        control:SetDisabledTexture(texture .. 'Disabled')
        control:SetHighlightTexture('Interface\\Buttons\\UI-Common-MouseHilight', 'ADD')
        control:SetScript('OnClick', function() preview:StepBy(direction) end)
        return control
    end
    local previous = arrow(-1, 'Prev', 'RIGHT', 'LEFT', -6)
    local nextView = arrow(1, 'Next', 'LEFT', 'RIGHT', 6)

    local dots = {}
    function preview:HasPages()
        return #self.guide.views > 1
    end

    function preview:ShowStep(index)
        self.step = index
        local views = self.guide.views
        local view = views[index]
        local left, right, top, bottom = unpack(view.crop or self.guide.crop)
        local ratio = (right - left) / (bottom - top)
        local width = math.min(560, 480 * ratio)
        screenshot:SetSize(width, width / ratio)
        screenshot:SetTexCoord(left / 1024, right / 1024, top / 1024, bottom / 1024)
        heading:SetText(view.name)
        description:SetText(view.description)
        previous:SetEnabled(index > 1)
        nextView:SetEnabled(index < #views)
        for dotIndex, dot in ipairs(dots) do
            dot:SetAlpha(dotIndex == index and 1 or 0.35)
        end
        screenshot:SetTexture(SCREENSHOTS .. view.screenshot)
    end

    function preview:OpenGuide(key)
        self.guide = guides[key]

        local count = #self.guide.views
        local paged = self:HasPages()
        previous:SetShown(paged)
        nextView:SetShown(paged)
        if paged then
            for index = #dots + 1, count do
                local dot = preview:CreateFontString(nil, 'ARTWORK', 'GameFontHighlightLarge')
                dot:SetText('•')
                dots[index] = dot
            end
        end
        for index, dot in ipairs(dots) do
            dot:ClearAllPoints()
            dot:SetPoint('TOP', screenshot, 'BOTTOM', (index - (count + 1) / 2) * 18, -7)
            dot:SetShown(paged and index <= count)
        end
        self:ShowStep(1)
    end

    function preview:StepBy(delta)
        self:ShowStep(math.max(1, math.min(#self.guide.views, self.step + delta)))
    end

    return preview
end
