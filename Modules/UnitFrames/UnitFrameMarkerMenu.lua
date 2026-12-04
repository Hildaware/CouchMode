local addonName = ...
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local registerEvent = addon.Utils.RegisterEventIfValid
local isSecret = addon.Utils.IsSecretValue

local TARGET_MENU_KINDS = {
    'SELF', 'VEHICLE', 'PET', 'OTHERBATTLEPET', 'BATTLEPET', 'OTHERPET',
    'RAID_PLAYER', 'PARTY', 'PLAYER', 'ENEMY_PLAYER', 'TARGET',
}
local PLAYER_MENU_KINDS = { 'SELF', 'VEHICLE' }
local ROW_HEIGHT = 24
local PADDING = 6

local function createMarkerButton(picker, index)
    local row = CreateFrame('Button', nil, picker, 'SecureActionButtonTemplate')
    local y = -PADDING - (8 - index) * ROW_HEIGHT
    row:SetPoint('TOPLEFT', PADDING, y)
    row:SetPoint('TOPRIGHT', -PADDING, y)
    row:SetHeight(ROW_HEIGHT)
    row:RegisterForClicks('LeftButtonUp')
    row:SetAttribute('type1', 'raidtarget')
    row:SetAttribute('useparent-unit', true)
    row:SetAttribute('marker', index)
    row:SetAttribute('action', index == 0 and 'clear' or 'toggle')
    row:SetAttribute('useOnKeyDown', false)
    row:SetHighlightTexture('Interface\\QuestFrame\\UI-QuestTitleHighlight', 'ADD')
    row:HookScript('PostClick', function()
        if not InCombatLockdown() then picker:Hide() end
    end)

    local label = addon.Media.CreateFontString(row, 'OVERLAY', 'GameFontHighlight')
    label:SetPoint('LEFT', PADDING, 0)
    label:SetText(index == 0 and RAID_TARGET_NONE or _G['RAID_TARGET_' .. index])
    if index > 0 then
        local icon = row:CreateTexture(nil, 'ARTWORK')
        icon:SetTexture('Interface\\TargetingFrame\\UI-RaidTargetingIcons')
        icon:SetSize(16, 16)
        icon:SetPoint('RIGHT', -PADDING, 0)
        SetRaidTargetIconTexture(icon, index)
    end
end

local function createPicker(owner, name)
    local picker = CreateFrame('Frame', name, UIParent, 'BackdropTemplate,SecureHandlerStateTemplate')
    picker:SetPoint('TOPLEFT', owner, 'TOPRIGHT', 6, 0)
    picker:SetSize(180, 9 * ROW_HEIGHT + 2 * PADDING)
    picker:SetFrameStrata('FULLSCREEN_DIALOG')
    picker:SetClampedToScreen(true)
    picker:EnableMouse(true)
    picker:SetBackdrop({ bgFile = 'Interface\\Buttons\\WHITE8X8', edgeFile = 'Interface\\Buttons\\WHITE8X8', edgeSize = 1 })
    picker:SetBackdropColor(0.045, 0.054, 0.074, 0.96)
    picker:SetBackdropBorderColor(0.45, 0.37, 0.24, 1)
    picker:Hide()
    table.insert(UISpecialFrames, picker:GetName())

    for index = 8, 0, -1 do createMarkerButton(picker, index) end

    local pending
    local function cancel()
        pending = nil
        picker:UnregisterAllEvents()
    end
    local function close()
        cancel()
        if not InCombatLockdown() then picker:Hide() end
    end
    owner:HookScript('OnHide', close)
    picker:SetScript('OnHide', cancel)
    picker:SetScript('OnEvent', function(_, event, value)
        if event == 'PLAYER_TARGET_CHANGED'
            or (event == 'UNIT_EXITED_VEHICLE' and not isSecret(value) and value == 'player')
            or (event == 'GLOBAL_MOUSE_DOWN' and (value == 'LeftButton' or value == 'RightButton')
                and not picker:IsMouseOver()) then
            close()
        end
    end)

    return function(unit)
        cancel()
        local request = {}
        pending = request
        if unit == 'target' then
            registerEvent(picker, 'PLAYER_TARGET_CHANGED')
        elseif unit == 'vehicle' then
            registerEvent(picker, 'UNIT_EXITED_VEHICLE')
        end
        -- Allow the native context menu to finish closing before showing the secure buttons.
        C_Timer.After(0, function()
            if pending ~= request then return end
            if InCombatLockdown() or not owner:IsVisible() or not UnitExists(unit) then
                cancel()
                return
            end
            pending = nil
            if picker:GetAttribute('unit') ~= unit then
                picker:SetAttribute('unit', unit)
                RegisterStateDriver(picker, 'visibility', '[combat][@' .. unit .. ',noexists] hide')
            end
            picker:SetAttribute('statehidden', nil)
            registerEvent(picker, 'GLOBAL_MOUSE_DOWN')
            picker:Show()
        end)
    end
end

local function findMarkerSubmenu(root)
    for _, description in root:EnumerateElementDescriptions() do
        if description:CanOpenSubmenu() then
            local text = MenuUtil.GetElementText(description)
            if not isSecret(text) and text == RAID_TARGET_ICON then return description end
            local submenu = findMarkerSubmenu(description)
            if submenu then return submenu end
        end
    end
end

local function attach(owner)
    if not (Menu and Menu.ModifyMenu and MenuUtil and MenuUtil.GetElementText and SetRaidTargetIconTexture) then return end
    local isPlayer = owner.unit == 'player'
    local showPicker = createPicker(owner, isPlayer and 'CouchModePlayerMarkerPicker' or 'CouchModeTargetMarkerPicker')

    local function replaceMarkerSubmenu(menuOwner, root, context)
        if menuOwner ~= owner then return end
        local unit = context and context.unit
        if isSecret(unit) or (unit ~= owner.unit and not (isPlayer and unit == 'vehicle')) then return end
        local submenu = findMarkerSubmenu(root)
        if not submenu then return end
        submenu:DeactivateSubmenu()
        submenu:SetEnabled(function()
            return not InCombatLockdown() and UnitPopupSharedUtil.IsEnabled(context, UnitPopupRaidTargetButtonMixin)
        end)
        submenu:SetResponder(function()
            if InCombatLockdown() then return MenuResponse.Open end
            showPicker(unit)
            return MenuResponse.CloseAll
        end)
    end

    for _, kind in ipairs(isPlayer and PLAYER_MENU_KINDS or TARGET_MENU_KINDS) do
        Menu.ModifyMenu('MENU_UNIT_' .. kind, replaceMarkerSubmenu)
    end
end

addon.UnitFrameMarkerMenu = { Attach = attach }
