local _, addon = ...
local chat = addon.Chat
local targetMenuKinds = {
    'SELF', 'VEHICLE', 'PET', 'OTHERBATTLEPET', 'BATTLEPET', 'OTHERPET',
    'RAID_PLAYER', 'PARTY', 'PLAYER', 'ENEMY_PLAYER', 'TARGET',
}

local function hasBlizzardTargetMenu()
    return not not (TargetFrame_OpenMenu and Menu and Menu.GetManager and EventRegistry)
end

local function getConsolePortData()
    local consolePort = _G.ConsolePort
    if not InCombatLockdown() and consolePort and type(consolePort.GetData) == 'function' then
        return consolePort:GetData()
    end
end

local function openConsolePortTargetMenu(data)
    local controller = data.UnitMenuSecure
    local modules = data.Modules
    if not controller and modules and type(modules.Demand) == 'function' then
        controller = modules:Demand('UnitMenuSecure')
    end
    local menu = data.UnitMenu
    if not (controller and type(controller.SetUnit) == 'function' and menu) then return false end

    -- ConsolePort's target binding uses the same controller and gives its menu gamepad focus.
    controller:SetUnit('target')
    return menu:IsShown()
end

function chat:CanOpenComposerTargetMenu()
    local exists = UnitExists('target')
    if addon.Utils.IsSecretValue(exists) or not exists then return false end
    return hasBlizzardTargetMenu() or getConsolePortData() ~= nil
end

function chat:IsComposerTargetMenuOpen()
    local ring = self.composerRing
    return ring ~= nil and (ring.targetMenu ~= nil or ring.markerPending ~= nil
        or (ring.markerPicker ~= nil and ring.markerPicker:IsShown()))
end

local function replaceMarkerSubmenu(ring, root, context)
    for _, description in root:EnumerateElementDescriptions() do
        local text = MenuUtil.GetElementText(description)
        if not addon.Utils.IsSecretValue(text) and text == RAID_TARGET_ICON and description:CanOpenSubmenu() then
            description:DeactivateSubmenu()
            description:SetEnabled(function()
                return not InCombatLockdown() and UnitPopupSharedUtil.IsEnabled(context, UnitPopupRaidTargetButtonMixin)
            end)
            description:AddInitializer(function(button) MenuVariants.CreateSubmenuArrow(button) end)
            description:SetResponder(function()
                if not ring.targetMenu or InCombatLockdown() then return MenuResponse.Open end
                ring.markerRequest = ring.targetMenu
                return MenuResponse.CloseAll
            end)
            return
        end
    end
end

function chat:BuildComposerTargetMenu(ring)
    -- Blizzard closes a context menu when its owner becomes invisible.
    -- The owner lives independently of the wheel and the target frame.
    local anchor = CreateFrame('Frame', nil, UIParent)
    anchor:SetSize(1, 1)
    anchor:SetPoint('CENTER', UIParent, 'CENTER', -120, 90)
    anchor:Hide()
    ring.targetAnchor = anchor

    if not EventRegistry then return end
    if Menu and Menu.ModifyMenu and MenuUtil and MenuUtil.GetElementText and SetRaidTargetIconTexture then
        self:BuildComposerMarkerPicker(ring)
        for _, kind in ipairs(targetMenuKinds) do
            Menu.ModifyMenu('MENU_UNIT_' .. kind, function(owner, root, context)
                if owner == anchor then replaceMarkerSubmenu(ring, root, context) end
            end)
        end
    end

    EventRegistry:RegisterCallback('MenuProxy.OnClose', function(_, menu)
        if menu ~= ring.targetMenu then return end
        ring.targetMenu = nil
        anchor:Hide()
        if ring.markerRequest == menu then
            ring.markerRequest = nil
            local request = {}
            ring.markerPending = request
            -- Let Blizzard release the native menu and its controller bindings first.
            C_Timer.After(0, function()
                if ring.markerPending ~= request then return end
                ring.markerPending = nil
                if not chat:OpenComposerMarkerPicker() then ring:UnregisterEvent('PLAYER_TARGET_CHANGED') end
            end)
            return
        end
        ring:UnregisterEvent('PLAYER_TARGET_CHANGED')
    end, ring)
end

function chat:OpenComposerTargetMenu()
    if not self:CanOpenComposerTargetMenu() then return end
    local ring = self.composerRing
    self:CloseComposerRing(true)
    local data = getConsolePortData()
    if data then
        local ok, opened = pcall(openConsolePortTargetMenu, data)
        if ok and opened then
            self:DrainComposerInput()
            return
        end
    end

    local err
    if hasBlizzardTargetMenu() then
        local anchor = ring.targetAnchor
        anchor:Show()
        -- Use the target frame's context without clicking or borrowing its position.
        local ok
        ok, err = pcall(TargetFrame_OpenMenu, anchor)
        local menu = Menu.GetManager():GetOpenMenu()
        if menu and menu:GetOwnerRegion() == anchor then
            ring.targetMenu = menu
        end
        if ok and ring.targetMenu then
            addon.Utils.RegisterEventIfValid(ring, 'PLAYER_TARGET_CHANGED')
            -- Wait for the ring's selection stick to center before handing over input.
            self:DrainComposerInput()
            return
        end
        if ok then err = nil end
    end

    self:CloseComposerTargetMenu()
    self:OpenComposerRing(1)
    ring.status:SetText('Unable to open the target menu.')
    if err then geterrorhandler()(err) end
end

function chat:CloseComposerTargetMenu()
    local ring = self.composerRing
    local menu = ring.targetMenu
    ring.targetMenu = nil
    ring.markerRequest, ring.markerPending = nil, nil
    if menu then menu:Close() end
    local picker = ring.markerPicker
    if picker and picker:IsShown() and not InCombatLockdown() then picker:Hide() end
    ring.targetAnchor:Hide()
    ring:UnregisterEvent('PLAYER_TARGET_CHANGED')
end
