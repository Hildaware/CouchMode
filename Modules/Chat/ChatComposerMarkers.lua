local _, addon = ...
local chat = addon.Chat
local SELECT_KEY = GAMEPAD_FACE_BOTTOM or 'PAD1'
local CLOSE_KEY = GAMEPAD_FACE_RIGHT or 'PAD2'
local FIRST_MARKER, LAST_MARKER = 8, 0
local ROW_HEIGHT, INSET = 24, 10

local function selectIsHeld()
    if not (C_GamePad and C_GamePad.GetDeviceMappedState and C_GamePad.ButtonIndexToBinding) then return false end
    local state = C_GamePad.GetDeviceMappedState()
    for index, pressed in ipairs(state and state.buttons or {}) do
        if pressed and C_GamePad.ButtonIndexToBinding(index - 1) == SELECT_KEY then return true end
    end
    return false
end

local function bindSelection(picker)
    local button = picker.buttons[picker.selected]
    SetOverrideBindingClick(picker, true, SELECT_KEY, button:GetName(), 'LeftButton')
end

function chat:SelectComposerMarker(marker)
    local picker = self.composerRing.markerPicker
    marker = math.max(LAST_MARKER, math.min(FIRST_MARKER, marker))
    if picker.selected == marker then return end
    if picker.selected then picker.buttons[picker.selected]:UnlockHighlight() end
    picker.selected = marker
    picker.buttons[marker]:LockHighlight()
    if not picker.waitForSelectRelease then bindSelection(picker) end
end

function chat:BuildComposerMarkerPicker(ring)
    local picker = CreateFrame('Frame', 'CouchModeComposerMarkers', UIParent,
        'SecureHandlerStateTemplate,BackdropTemplate')
    picker:SetPoint('CENTER', UIParent, 'CENTER', 0, 48)
    picker:SetSize(214, ROW_HEIGHT * 9 + 3 * INSET)
    picker:SetFrameStrata('FULLSCREEN_DIALOG')
    picker:SetClampedToScreen(true)
    picker:SetBackdrop({ bgFile = 'Interface\\Buttons\\WHITE8X8', edgeFile = 'Interface\\Buttons\\WHITE8X8', edgeSize = 1 })
    picker:SetBackdropColor(0.045, 0.054, 0.074, 0.96)
    picker:SetBackdropBorderColor(0.45, 0.37, 0.24, 1)
    picker:EnableMouse(true)
    picker:SetAttribute('nodeignore', true)
    if SmartNavigation_MarkFrameIgnored then SmartNavigation_MarkFrameIgnored(picker) end
    picker:Hide()
    ring.markerPicker = picker
    table.insert(UISpecialFrames, picker:GetName())

    local title = addon.Media.CreateFontString(picker, 'OVERLAY', 'GameFontNormal')
    title:SetPoint('TOPLEFT', INSET, -INSET)
    title:SetText(RAID_TARGET_ICON or 'Target Marker')

    picker.buttons = {}
    for marker = FIRST_MARKER, LAST_MARKER, -1 do
        local button = CreateFrame('Button', picker:GetName() .. marker, picker, 'SecureActionButtonTemplate')
        local y = -2.6 * INSET - (FIRST_MARKER - marker) * ROW_HEIGHT
        button:SetPoint('TOPLEFT', INSET - 3, y)
        button:SetPoint('TOPRIGHT', -INSET + 3, y)
        button:SetHeight(ROW_HEIGHT)
        button:RegisterForClicks('LeftButtonUp')
        button:SetAttribute('type1', 'raidtarget')
        button:SetAttribute('unit', 'target')
        button:SetAttribute('marker', marker)
        button:SetAttribute('action', marker == 0 and 'clear' or 'toggle')
        button:SetAttribute('useOnKeyDown', false)
        button:SetHighlightTexture('Interface\\QuestFrame\\UI-QuestTitleHighlight', 'ADD')
        button:HookScript('PostClick', function()
            if picker:IsShown() and not InCombatLockdown() then
                picker:Hide()
                chat:OpenComposerTargetMenu()
            end
        end)

        local label = addon.Media.CreateFontString(button, 'OVERLAY', 'GameFontHighlight')
        label:SetPoint('LEFT', 5, 0)
        label:SetText(marker == 0 and (RAID_TARGET_NONE or 'Clear Marker') or (_G['RAID_TARGET_' .. marker] or marker))
        if marker > 0 then
            local icon = button:CreateTexture(nil, 'ARTWORK')
            icon:SetSize(18, 18)
            icon:SetPoint('RIGHT', -5, 0)
            icon:SetTexture('Interface\\TargetingFrame\\UI-RaidTargetingIcons')
            SetRaidTargetIconTexture(icon, marker)
        end
        picker.buttons[marker] = button
    end

    local navigation = CreateFrame('Button', picker:GetName() .. 'Navigation', picker)
    navigation:RegisterForClicks('AnyUp')
    navigation:SetScript('OnClick', function(_, action)
        if not picker:IsShown() or InCombatLockdown() then return end
        if action == 'Close' then
            picker:Hide()
            chat:DrainComposerInput()
        elseif action == 'Up' or action == 'Down' then
            chat:SelectComposerMarker(picker.selected + (action == 'Up' and 1 or -1))
        end
    end)
    picker.navigation = navigation

    picker:SetAttribute('_onstate-combat', [[
        if newstate == 'combat' then
            self:ClearBindings()
            self:Hide()
        end
    ]])
    RegisterStateDriver(picker, 'combat', '[combat] combat; peace')
    picker:SetScript('OnEvent', function(_, _, button)
        if (button == 'LeftButton' or button == 'RightButton') and not picker:IsMouseOver()
            and not InCombatLockdown() then
            picker:Hide()
        end
    end)
    picker:SetScript('OnHide', function()
        picker:UnregisterEvent('GLOBAL_MOUSE_DOWN')
        if not InCombatLockdown() then
            picker:SetScript('OnUpdate', nil)
            ClearOverrideBindings(picker)
        end
        if picker.selected then picker.buttons[picker.selected]:UnlockHighlight() end
        picker.selected, picker.waitForSelectRelease = nil, nil
        ring:UnregisterEvent('PLAYER_TARGET_CHANGED')
    end)
end

function chat:OpenComposerMarkerPicker()
    if InCombatLockdown() or not self:CanOpenComposerTargetMenu() then return false end
    local ring = self.composerRing
    local picker = ring.markerPicker
    picker:SetScript('OnUpdate', nil)
    local marker = GetRaidTargetIndex('target')
    if addon.Utils.IsSecretValue(marker) or not marker then marker = FIRST_MARKER end
    picker.waitForSelectRelease = selectIsHeld()
    self:SelectComposerMarker(marker)
    if picker.waitForSelectRelease then
        -- The same press may have opened the picker. Wait for it to end before binding Select.
        picker:SetScript('OnUpdate', function(frame)
            if InCombatLockdown() or selectIsHeld() then return end
            frame:SetScript('OnUpdate', nil)
            frame.waitForSelectRelease = nil
            bindSelection(frame)
        end)
    end
    local navigation = picker.navigation:GetName()
    SetOverrideBindingClick(picker, true, 'PADDUP', navigation, 'Up')
    SetOverrideBindingClick(picker, true, 'PADDDOWN', navigation, 'Down')
    SetOverrideBindingClick(picker, true, CLOSE_KEY, navigation, 'Close')
    addon.Utils.RegisterEventIfValid(picker, 'GLOBAL_MOUSE_DOWN')
    addon.Utils.RegisterEventIfValid(ring, 'PLAYER_TARGET_CHANGED')
    picker:Show()
    return true
end
