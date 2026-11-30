local _, addon = ...
local chat = addon.Chat
local targetMenuKinds = {
    'SELF', 'VEHICLE', 'PET', 'OTHERBATTLEPET', 'BATTLEPET', 'OTHERPET',
    'RAID_PLAYER', 'PARTY', 'PLAYER', 'ENEMY_PLAYER', 'TARGET',
}

function chat:CanOpenComposerTargetMenu()
    if not (TargetFrame_OpenMenu and Menu and Menu.GetManager and EventRegistry) then return false end
    local exists = UnitExists('target')
    return not addon.Utils.IsSecretValue(exists) and exists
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

    EventRegistry:RegisterCallback('MenuProxy.OnClose', function(_, menu, reason)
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
        -- SmartNavigation closes the root with an unspecified reason.
        -- Actions and outside clicks usually close the whole menu stack.
        if reason ~= (MenuCloseReason and MenuCloseReason.Unspecified) then return end
        ring.returnPending = menu
        C_Timer.After(0, function()
            if ring.returnPending ~= menu then return end
            ring.returnPending = nil
            chat:OpenComposerRing('main', 1)
        end)
    end, ring)
end

function chat:OpenComposerTargetMenu()
    if not self:CanOpenComposerTargetMenu() then return end
    local ring = self.composerRing
    local anchor = ring.targetAnchor
    self:CloseComposerRing(true)
    anchor:Show()

    -- Use the native target frame's menu selection and context without
    -- clicking the hidden target frame or borrowing its position.
    local ok, err = pcall(TargetFrame_OpenMenu, anchor)
    local menu = Menu.GetManager():GetOpenMenu()
    if menu and menu:GetOwnerRegion() == anchor then
        ring.targetMenu = menu
    end
    if ok and ring.targetMenu then
        addon.Utils.RegisterEventIfValid(ring, 'PLAYER_TARGET_CHANGED')
        -- A release-to-select gesture can leave the stick tilted. Let the
        -- native menu start receiving controller input after it centers.
        self:DrainComposerInput()
        return
    end

    self:CloseComposerTargetMenu()
    self:OpenComposerRing('main', 1)
    ring.status:SetText('Unable to open the target menu.')
    if not ok then geterrorhandler()(err) end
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
