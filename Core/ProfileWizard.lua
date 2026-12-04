local addonName, addon = ...
local profiles = addon.Profiles
local sharing = profiles.Sharing

local WIDTH, HEIGHT = 900, 620
local INSET = 24
local PREVIEW_WIDTH, PREVIEW_HEIGHT = 570, 412
local PRESET_INFO_WIDTH = WIDTH - PREVIEW_WIDTH - INSET * 3
local SCREENSHOT_PATH = 'Interface\\AddOns\\' .. addonName .. '\\Resources\\Media\\Presets\\'
local FEATURE_WIDTH, FEATURE_HEIGHT = 344, 102
local FEATURE_DESCRIPTIONS = {
    bags = 'Browse your bags and bank in one list. Collapse category headers and use the shoulder buttons to filter by item type.',
    minimap = 'Use a rectangular minimap, expand it to see labeled quest markers, and zoom out to the world map with controller controls.',
    chat = 'Read a console-style feed with portraits and channel labels. Bind the CouchMode Ring to send quick replies, emotes, or your own messages.',
    lootRolls = 'A small on-screen indicator shows pending rolls. Choose Loot in the CouchMode Ring to review the items and roll when ready.',
}
local COMBAT_MODULES = { unitFrames = true, party = true, nameplates = true, playerCastBar = true,
    castRing = true, playerHealthBar = true, playerPowerBar = true, playerManaBar = true }

local wizard
local function label(parent, template, width)
    local text = addon.Media.CreateFontString(parent, 'ARTWORK', template)
    if width then text:SetWidth(width) end
    text:SetJustifyH('LEFT')
    return text
end

local function button(parent, text, width)
    local control = CreateFrame('Button', nil, parent, 'UIPanelButtonTemplate')
    control:SetSize(width, 26)
    control:SetText(text)
    addon.Media.ApplyGeneralFont(control:GetFontString())
    return control
end

local function setFocus(frame, index)
    local previous = frame.controls[frame.selection]
    if previous then previous:UnlockHighlight() end
    frame.selection = index
    local control = frame.controls[index]
    if control then control:LockHighlight() end
end

local function drawPreset(frame)
    local index = frame.presetIndex
    local preset = frame.presets[index]
    local screenshot = preset.screenshot
    frame.presetName:SetWidth(screenshot and PRESET_INFO_WIDTH or WIDTH - INSET * 2)
    frame.presetName:SetText(preset.name)
    frame.presetDescription:SetWidth(frame.presetName:GetWidth())
    frame.presetDescription:SetText(preset.description)
    frame.presetCount:SetText(('%d / %d'):format(index, #frame.presets))
    if screenshot then
        local ratio = preset.aspectRatio or 16 / 9
        local width = math.min(PREVIEW_WIDTH, PREVIEW_HEIGHT * ratio)
        frame.screenshot:SetSize(width, width / ratio)
        frame.screenshot:SetTexture(SCREENSHOT_PATH .. screenshot)
    else
        frame.screenshot:SetTexture(nil)
    end
    frame.screenshot:SetShown(screenshot ~= nil)
end

local function draw(frame)
    local page = frame.page
    local previewRow = frame.previewRow
    local viewingPreview = previewRow ~= nil
    local choosingModules = page == 2 and not viewingPreview
    frame.title:SetText(viewingPreview and previewRow.previewTitle or ({ 'Choose a Setup', 'Choose Modules', 'Review Setup' })[page])
    frame.presetPrevious:SetShown(page == 1)
    frame.presetNext:SetShown(page == 1)
    frame.presetName:SetShown(page == 1)
    frame.presetDescription:SetShown(page == 1)
    frame.presetCount:SetShown(page == 1)
    frame.summary:SetShown(page == 3)
    frame.modulePage:SetShown(choosingModules)
    frame.screenshot:Hide()
    frame.presetPrevious:SetEnabled(#frame.presets > 1)
    frame.presetNext:SetEnabled(#frame.presets > 1)
    frame.back:SetText(page == 1 and CANCEL or BACK)
    frame.next:SetText(page == 3 and 'Apply and Reload' or NEXT)
    frame.next:SetShown(not viewingPreview)
    frame.modulePreview:SetShown(viewingPreview)
    if viewingPreview then
        frame.controlHint:SetText(frame.modulePreview:HasPages()
            and 'Left / Right or D-pad to browse · Esc or B to return' or 'Esc or B to return')
    else
        frame.controlHint:SetText('Arrow keys or D-pad to move · Enter or A to select · Esc or B to go back')
    end

    local controls = {}
    if page == 1 then
        drawPreset(frame)
        controls[#controls + 1] = frame.presetPrevious
        controls[#controls + 1] = frame.presetNext
    elseif page == 3 then
        local text = 'New profile: ' .. frame.profileName .. '\n\nEnabled: ' .. profiles.DescribeModules(frame.draft)
        if frame.placement then
            text = text .. '\n\nEdit Mode layout: ' .. frame.placement.layout
            for _, warning in ipairs(frame.placement.warnings) do text = text .. '\n' .. warning end
        end
        frame.summary:SetText(text)
    end

    if choosingModules then
        for _, row in ipairs(frame.rows) do
            local entry = row.entry
            local available = profiles.ModuleAvailable(entry[1])
            row:SetEnabled(available)
            row:SetChecked(available and profiles.ModuleEnabled(frame.draft, entry))
            row.label:SetText(entry[2] .. (available and '' or ' (unavailable)'))
            if available then controls[#controls + 1] = row end
            if row.previewButton then controls[#controls + 1] = row.previewButton end
        end
    end
    controls[#controls + 1] = frame.back
    if not viewingPreview then controls[#controls + 1] = frame.next end
    setFocus(frame, nil)
    frame.controls = controls
    setFocus(frame, page == 1 and #controls or 1)
end

local function back(frame)
    if frame.previewRow then
        local previewButton = frame.previewRow.previewButton
        frame.previewRow = nil
        draw(frame)
        for index, control in ipairs(frame.controls) do
            if control == previewButton then setFocus(frame, index); break end
        end
        return
    end
    if frame.page == 1 then
        frame:Hide()
        LibStub('AceConfigDialog-3.0'):Open(addonName, 'general', 'profiles')
        return
    end
    frame.page = frame.page - 1
    draw(frame)
end

local function nextPage(frame)
    if frame.page == 1 then
        local preset = frame.presets[frame.presetIndex]
        frame.draft = profiles.Snapshot(preset.data)
        frame.placement = preset.placement
        frame.profileName = profiles.SuggestName(preset.name)
    elseif frame.page == 3 then
        local action = { kind = 'create', name = frame.profileName, data = frame.draft,
            layout = frame.placement and frame.placement.layout }
        profiles.Confirm(action, 'Apply ' .. frame.profileName .. '.')
        return
    end
    frame.page = frame.page + 1
    draw(frame)
end

local function handleInput(frame, key)
    if StaticPopup_Visible('COUCHMODE_APPLY_PROFILE') then return false end
    if key == 'ESCAPE' or key == 'PAD2' then
        back(frame)
    elseif frame.previewRow and (key == 'LEFT' or key == 'PADDLEFT') then
        frame.modulePreview:StepBy(-1)
    elseif frame.previewRow and (key == 'RIGHT' or key == 'PADDRIGHT') then
        frame.modulePreview:StepBy(1)
    elseif key == 'ENTER' or key == 'SPACE' or key == 'PAD1' then
        local control = frame.controls[frame.selection]
        if control and control:IsEnabled() then control:Click() end
    elseif key == 'UP' or key == 'LEFT' or key == 'PADDUP' or key == 'PADDLEFT' then
        setFocus(frame, (frame.selection - 2) % #frame.controls + 1)
    elseif key == 'DOWN' or key == 'RIGHT' or key == 'PADDDOWN' or key == 'PADDRIGHT' then
        setFocus(frame, frame.selection % #frame.controls + 1)
    else
        return false
    end
    return true
end

local function createModulePage(frame)
    local page = CreateFrame('Frame', nil, frame)
    page:SetPoint('TOPLEFT', frame, 'TOPLEFT', INSET, -78)
    page:SetPoint('BOTTOMRIGHT', frame, 'BOTTOMRIGHT', -INSET, 73)
    frame.modulePage = page
    frame.rows = {}

    local featured, combat, other = {}, {}, {}
    for _, entry in ipairs(profiles.modules) do
        local key = entry[1]
        local entries = FEATURE_DESCRIPTIONS[key] and featured or (COMBAT_MODULES[key] and combat or other)
        entries[#entries + 1] = entry
    end

    local moreX = FEATURE_WIDTH + 20
    local columnWidth = (WIDTH - INSET * 2 - moreX - 16) / 2
    local function section(text, x, y, template)
        local heading = label(page, template or 'GameFontNormal')
        heading:SetPoint('TOPLEFT', x, y)
        heading:SetText(text)
    end
    section('Featured Modules', 0, 0)
    section('More Modules', moreX, 0)
    section('Combat & Unit Frames', moreX, -24, 'GameFontHighlightSmall')
    section('Everyday Tools', moreX + columnWidth + 16, -24, 'GameFontHighlightSmall')

    local function createRow(entry, parent, x, y, width, featuredDescription)
        local row = CreateFrame('CheckButton', nil, parent, 'UICheckButtonTemplate')
        row:SetSize(24, 24)
        row:SetPoint('TOPLEFT', x, y)
        row.entry = entry
        row.label = row.Text or row.text
        if row.label then
            addon.Media.ApplyGeneralFont(row.label)
        else
            row.label = label(row, 'GameFontNormalSmall')
            row.label:SetPoint('LEFT', row, 'RIGHT', 2, 0)
        end
        local hasPreview = profiles.HasModulePreview(entry[1])
        row.label:SetWidth(width - (hasPreview and not featuredDescription and 108 or 26))
        row.label:SetMaxLines(1)
        local description = label(row, 'GameFontHighlightSmall', width - 26)
        description:SetPoint('TOPLEFT', row, 'BOTTOMLEFT', 23, featuredDescription and -1 or 2)
        description:SetJustifyV('TOP')
        description:SetTextColor(0.76, 0.76, 0.76)
        description:SetWordWrap(true)
        description:SetMaxLines(featuredDescription and 3 or 2)
        description:SetHeight(featuredDescription and 40 or 20)
        description:SetText(featuredDescription or entry.description)
        row:SetHitRectInsets(0, 24 - width, 0, featuredDescription and -40 or -18)
        row:SetScript('OnClick', function(self) profiles.SetModuleEnabled(frame.draft, entry, self:GetChecked()) end)
        frame.rows[#frame.rows + 1] = row
        if hasPreview then
            row.previewTitle = entry[2]
            row.previewButton = button(parent, 'Preview', 76)
            row.previewButton:SetSize(76, 22)
            if featuredDescription then
                row.previewButton:SetPoint('BOTTOMRIGHT', -9, 6)
            else
                row.previewButton:SetPoint('TOPLEFT', row, 'TOPLEFT', width - 76, 2)
            end
            row.previewButton:SetFrameLevel(row:GetFrameLevel() + 1)
            row.previewButton:SetScript('OnClick', function()
                frame.previewRow = row
                frame.modulePreview:OpenGuide(entry[1])
                draw(frame)
            end)
        end
    end

    for index, entry in ipairs(featured) do
        local card = CreateFrame('Frame', nil, page)
        card:SetSize(FEATURE_WIDTH, FEATURE_HEIGHT)
        card:SetPoint('TOPLEFT', 0, -24 - (index - 1) * 109)
        local fill = card:CreateTexture(nil, 'BACKGROUND')
        fill:SetAllPoints(card)
        fill:SetColorTexture(0.10, 0.13, 0.16, 0.72)
        createRow(entry, card, 8, -7, FEATURE_WIDTH - 16, FEATURE_DESCRIPTIONS[entry[1]])
    end
    for index, entry in ipairs(combat) do
        createRow(entry, page, moreX, -44 - (index - 1) * 43, columnWidth)
    end
    for index, entry in ipairs(other) do
        createRow(entry, page, moreX + columnWidth + 16, -44 - (index - 1) * 43, columnWidth)
    end
end

local function createWizard()
    local frame = CreateFrame('Frame', 'CouchModeProfileWizard', UIParent, 'BasicFrameTemplateWithInset')
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint('CENTER')
    frame:SetFrameStrata('DIALOG')
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame.TitleText:SetText('CouchMode Guided Setup')
    addon.Media.ApplyGeneralFont(frame.TitleText)
    local contentWidth = WIDTH - INSET * 2
    frame.title = label(frame, 'GameFontNormalLarge', contentWidth)
    frame.title:SetPoint('TOPLEFT', INSET, -44)
    frame.summary = label(frame, 'GameFontHighlight', contentWidth)
    frame.summary:SetPoint('TOPLEFT', frame.title, 'BOTTOMLEFT', 0, -14)
    frame.controlHint = label(frame, 'GameFontHighlightSmall', contentWidth)
    frame.controlHint:SetPoint('BOTTOMLEFT', INSET, 54)

    frame.presetName = label(frame, 'GameFontNormalLarge', PRESET_INFO_WIDTH)
    frame.presetName:SetPoint('TOPLEFT', INSET, -110)
    frame.presetName:SetMaxLines(2)
    frame.presetDescription = label(frame, 'GameFontHighlight', PRESET_INFO_WIDTH)
    frame.presetDescription:SetPoint('TOPLEFT', frame.presetName, 'BOTTOMLEFT', 0, -14)
    frame.presetDescription:SetWordWrap(true)
    frame.presetDescription:SetMaxLines(16)
    frame.screenshot = frame:CreateTexture(nil, 'ARTWORK')
    frame.screenshot:SetPoint('CENTER', frame, 'TOPRIGHT', -INSET - PREVIEW_WIDTH / 2, -307)

    frame.presetPrevious = button(frame, PREVIOUS, 86)
    frame.presetPrevious:SetPoint('BOTTOMLEFT', INSET, 94)
    frame.presetNext = button(frame, NEXT, 86)
    frame.presetNext:SetPoint('BOTTOMLEFT', INSET + PRESET_INFO_WIDTH - 86, 94)
    frame.presetCount = label(frame, 'GameFontHighlightSmall', PRESET_INFO_WIDTH - 172)
    frame.presetCount:SetJustifyH('CENTER')
    frame.presetCount:SetPoint('LEFT', frame.presetPrevious, 'RIGHT')
    local function stepPreset(delta)
        frame.presetIndex = (frame.presetIndex + delta - 1) % #frame.presets + 1
        drawPreset(frame)
    end
    frame.presetPrevious:SetScript('OnClick', function() stepPreset(-1) end)
    frame.presetNext:SetScript('OnClick', function() stepPreset(1) end)
    frame.CloseButton:SetScript('OnClick', function()
        if not frame.previewRow then frame.page = 1 end
        back(frame)
    end)

    frame.back = button(frame, BACK, 120)
    frame.back:SetPoint('BOTTOMLEFT', INSET, 19)
    frame.back:SetScript('OnClick', function() back(frame) end)
    frame.next = button(frame, NEXT, 150)
    frame.next:SetPoint('BOTTOMRIGHT', -INSET, 19)
    frame.next:SetScript('OnClick', function() nextPage(frame) end)

    frame.modulePreview = profiles.CreateModulePreview(frame, label)

    frame.controls = {}
    createModulePage(frame)
    local function fitWindow(self)
        local width, height = UIParent:GetSize()
        if width > 24 and height > 24 then
            self:SetScale(math.min(1, (width - 24) / WIDTH, (height - 24) / HEIGHT))
        end
    end
    frame:SetScript('OnShow', fitWindow)
    frame:SetScript('OnEvent', function(self)
        if self:IsShown() then fitWindow(self) end
    end)
    addon.Utils.RegisterEventIfValid(frame, 'DISPLAY_SIZE_CHANGED')
    addon.Utils.RegisterEventIfValid(frame, 'UI_SCALE_CHANGED')
    frame:EnableKeyboard(true)
    frame:SetScript('OnKeyDown', function(self, key)
        if not InCombatLockdown() then self:SetPropagateKeyboardInput(not handleInput(self, key)) end
    end)
    if frame.EnableGamePadButton then
        frame:EnableGamePadButton(true)
        frame:SetScript('OnGamePadButtonDown', function(self, key)
            if not InCombatLockdown() then handleInput(self, key) end
        end)
    end
    frame:SetScript('OnHide', function(self)
        self.presets, self.draft, self.placement = nil, nil, nil
        self.previewRow = nil
    end)
    frame:Hide()
    return frame
end

function profiles.OpenWizard()
    local allowed, reason = profiles.CanApply()
    if not allowed then profiles.Notify(reason); return end
    LibStub('AceConfigDialog-3.0'):Close(addonName)
    wizard = wizard or createWizard()
    wizard.presets = {
        { name = 'Current Setup', description = 'Start with your active profile and adjust its modules.', data = addon.db.profile },
        { name = 'CouchMode Defaults', description = 'Start with the standard modules, settings, and placements.', data = profiles.NewSetup() },
    }
    local layout = sharing.GetLayout()
    for _, authored in ipairs(profiles.authoredPresets) do
        local prepared = sharing.Prepare(authored.share, layout)
        if prepared then
            wizard.presets[#wizard.presets + 1] = {
                name = authored.name, description = authored.description, screenshot = authored.screenshot,
                aspectRatio = authored.aspectRatio, data = prepared.data, placement = prepared,
            }
        end
    end
    local names = addon.db:GetProfiles()
    table.sort(names)
    for _, name in ipairs(names) do
        if name ~= addon.db:GetCurrentProfile() then
            wizard.presets[#wizard.presets + 1] = { name = name:gsub('|', '||'),
                description = 'Start from this saved profile.', data = addon.db.profiles[name] }
        end
    end
    wizard.page, wizard.presetIndex = 1, 1
    draw(wizard)
    wizard:Show()
end
