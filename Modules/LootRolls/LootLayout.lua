local _, addon = ...
local loot = addon.LootRolls
local editMode = addon.EditMode

loot.TOOLTIP_SPACE = 300
local components = {
    panel = { label = 'CouchMode Loot Rolls', point = 'CENTER', x = -loot.TOOLTIP_SPACE / 2, y = 38 },
    badge = { label = 'CouchMode Loot Badge', point = 'BOTTOMRIGHT', x = -32, y = 230 },
}

local function db() return addon.db.profile.lootRolls end

local function positionFrame(frame, position)
    frame:ClearAllPoints()
    frame:SetPoint(position.point, UIParent, position.point, position.x, position.y)
end

function loot:InitializeEditMode()
    if self.layoutRegistered or not self.panel or not self.badge or InCombatLockdown() then return end
    self.layoutRegistered = true
    for part, component in pairs(components) do
        local key = part
        editMode:RegisterFrame(self[key], function(_, layout, point, x, y)
            local positions = db().positions
            positions[layout] = positions[layout] or {}
            positions[layout][key] = { point = point, x = x, y = y }
        end, component, component.label)
    end

    editMode:RegisterCallback('layout', function(layout)
        local positions = db().positions[layout]
        for key, component in pairs(components) do
            positionFrame(self[key], positions and positions[key] or component)
        end
    end)
    editMode:RegisterCallback('enter', function() self:SetLayoutEditing(true) end)
    editMode:RegisterCallback('exit', function() self:SetLayoutEditing(false) end)
    if EditModeManagerFrame and EditModeManagerFrame:IsEditModeActive() then self:SetLayoutEditing(true) end
end

function loot:ApplyDefaultPosition(key, frame)
    positionFrame(frame, components[key])
end

function loot:SetLayoutEditing(editing)
    if (self.layoutEditing == true) == editing then return end
    local panel, badge = self.panel, self.badge
    panel:Hide()
    self.layoutEditing = editing
    panel.capture:SetShown(not editing)
    panel.list:SetShown(not editing)
    panel:SetFrameStrata(editing and 'HIGH' or 'FULLSCREEN_DIALOG')
    badge:SetFrameStrata(editing and 'HIGH' or 'LOW')
    if editing then
        tDeleteItem(UISpecialFrames, panel:GetName())
        panel.title:SetText(self.title)
        panel.empty:Hide()
        self:SetPanelStatus('')
        panel:Show()
    else
        table.insert(UISpecialFrames, panel:GetName())
    end
    self:RefreshBadge()
end
