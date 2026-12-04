local addonName = ...
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local unitFrames = addon:NewModule('UnitFrames', 'AceEvent-3.0')
local Bar = addon.UnitFrameBar
local EditMode = addon.EditMode
local Identity = addon.UnitFrameIdentity
local registerEvent = addon.Utils.RegisterEventIfValid
local setFrameSuppressed = addon.Utils.SetFrameSuppressed

local PLAYER_POSITION = { point = 'BOTTOMLEFT', x = 32, y = 40 }
local PLAYER_PARTY_VISIBILITY = '[group:raid] hide; [group:party] show; hide'
local TARGET_POSITION = { point = 'TOP', x = 0, y = -32 }
local RAID_CURSOR_IGNORE = 'couchmode-raid-cursor-ignore'

local function db()
    return addon.db.profile.unitFrames
end

function unitFrames:GetShowPlayer()
    local settings = db()
    if settings.showPlayer == nil then
        -- Carry the previous solo visibility into the independent player setting.
        local party = addon.db.profile.party
        settings.showPlayer = settings.enabled == true or (party.enabled == true and party.showWhileSolo == true)
        party.showWhileSolo = nil
    end
    return settings.showPlayer
end

local pendingProtectedState = CreateFrame('Frame')
pendingProtectedState:SetScript('OnEvent', function(frame, event)
    frame:UnregisterEvent(event)
    unitFrames:ApplyProtectedState()
end)

local playerMouseInput
local function suppressBlizzardPlayer(suppressed)
    local player = PlayerFrame
    if not player then return end

    local ignore = suppressed and true or nil
    if _G.ConsolePort and player:GetAttribute(RAID_CURSOR_IGNORE) ~= ignore then
        player:SetAttribute(RAID_CURSOR_IGNORE, ignore)
    end

    -- Keep native frames attached to the player, such as the cast bar and pet frame, independent.
    if not player.PlayerFrameContainer or not player.PlayerFrameContent or not player.SetMouseClickEnabled then
        setFrameSuppressed(player, suppressed)
        return
    end
    setFrameSuppressed(player.PlayerFrameContainer, suppressed)
    setFrameSuppressed(player.PlayerFrameContent, suppressed)
    if suppressed and not playerMouseInput then
        playerMouseInput = { clicks = player:IsMouseClickEnabled(), motion = player:IsMouseMotionEnabled() }
        player:SetMouseClickEnabled(false)
        player:SetMouseMotionEnabled(false)
    elseif not suppressed and playerMouseInput then
        player:SetMouseClickEnabled(playerMouseInput.clicks)
        player:SetMouseMotionEnabled(playerMouseInput.motion)
        playerMouseInput = nil
    end
end

function unitFrames:ApplyBlizzardVisibility()
    if InCombatLockdown() then
        registerEvent(pendingProtectedState, 'PLAYER_REGEN_ENABLED')
        return
    end
    local enabled = self:IsEnabled()
    suppressBlizzardPlayer(enabled and (self:GetShowPlayer() or (IsInGroup() and not IsInRaid())))
    setFrameSuppressed(TargetFrame, enabled and db().enabled)
end

function unitFrames:RegisterConsolePortPlayer()
    local cursor = _G.ConsolePortRaidCursor
    if not cursor or not cursor.AddFrame or self.consolePortCursor == cursor then return end

    local env = cursor.Env
    if cursor.CreateEnvironment and env and type(env.FilterNode) == 'string' and type(env.SetAnyNode) == 'string' then
        -- Raid Cursor scans visible unit buttons and can reuse its previous selection.
        cursor:CreateEnvironment({
            FilterNode = ([[
                if node:GetAttribute(%q) then return end
            ]]):format(RAID_CURSOR_IGNORE) .. env.FilterNode,
            SetAnyNode = ([[
                if oldnode and oldnode:GetAttribute(%q) then oldnode = nil end
                if curnode and curnode:GetAttribute(%q) then curnode = nil end
            ]]):format(RAID_CURSOR_IGNORE, RAID_CURSOR_IGNORE) .. env.SetAnyNode,
        })
    end

    cursor:AddFrame(self.player)
    self.consolePortCursor = cursor
end

function unitFrames:OnConsolePortLoaded(_, name)
    if name ~= 'ConsolePort_Target' then return end
    self:UnregisterEvent('ADDON_LOADED')
    self:ApplyProtectedState()
end

local function registerPosition(frame, key, default, label)
    local function applyPosition(layoutName)
        if InCombatLockdown() and frame:IsProtected() then
            registerEvent(pendingProtectedState, 'PLAYER_REGEN_ENABLED')
            return
        end
        local position = db()[key][layoutName] or default
        frame:ClearAllPoints()
        frame:SetPoint(position.point, UIParent, position.point, position.x, position.y)
    end

    applyPosition(EditMode:GetActiveLayoutName())
    EditMode:RegisterFrame(frame, function(_, layoutName, point, x, y)
        db()[key][layoutName] = { point = point, x = x, y = y }
    end, default, label)
    EditMode:RegisterCallback('layout', applyPosition)
    return applyPosition
end

function unitFrames:RefreshTarget()
    local preview = self.player.preview
    self.target:SetState(self:IsEnabled() and (preview or db().enabled), preview, self.editing)
    if InCombatLockdown() then
        registerEvent(pendingProtectedState, 'PLAYER_REGEN_ENABLED')
    else
        self.target:ApplyMenuVisibility()
    end
end

function unitFrames:CreateUI()
    self.player = addon.PlayerUnitFrame.Create()
    self.target = addon.TargetUnitFrame.Create()
    self.applyPlayerPosition = registerPosition(self.player, 'playerPositions', PLAYER_POSITION, 'CouchMode Player')
    self.applyTargetPosition = registerPosition(self.target, 'targetPositions', TARGET_POSITION, 'CouchMode Target')
    self.editing = EditModeManagerFrame and EditModeManagerFrame:IsEditModeActive()
    EditMode:RegisterCallback('enter', function()
        self.editing = true
        if self:IsEnabled() then
            self.player:UpdateFade()
            self:RefreshTarget()
        end
    end)
    EditMode:RegisterCallback('exit', function()
        self.editing = false
        if self:IsEnabled() then
            self.player:UpdateFade()
            self:RefreshTarget()
        end
    end)
end

function unitFrames:TogglePreview()
    self.preview = not self.preview
    self:ApplyProtectedState()
end

function unitFrames:ApplyPlayerVisibility()
    local enabled = self:IsEnabled()
    local rule = enabled and not self.player.preview and not self:GetShowPlayer() and PLAYER_PARTY_VISIBILITY or nil
    if rule and self.appliedPlayerVisibility == rule then return end
    if self.appliedPlayerVisibility then UnregisterStateDriver(self.player, 'visibility') end
    self.appliedPlayerVisibility = rule
    if rule then
        RegisterStateDriver(self.player, 'visibility', rule)
    else
        self.player:SetAttribute('statehidden', nil)
        self.player:SetShown(enabled)
    end
end

function unitFrames:OnInitialize()
    self:GetShowPlayer()
    for _, event in ipairs({ 'OnProfileChanged', 'OnProfileCopied', 'OnProfileReset' }) do
        addon.db.RegisterCallback(self, event, 'ApplyProtectedState')
    end
end

function unitFrames:OnEnable()
    registerEvent(self, 'PLAYER_ENTERING_WORLD', 'ApplyBlizzardVisibility')
    registerEvent(self, 'GROUP_ROSTER_UPDATE', 'ApplyBlizzardVisibility')
    if _G.ConsolePort and not _G.ConsolePortRaidCursor then
        registerEvent(self, 'ADDON_LOADED', 'OnConsolePortLoaded')
    end
    self:ApplyProtectedState()
end

function unitFrames:OnDisable()
    self:UnregisterAllEvents()
    self.preview = false
    self:ApplyProtectedState()
end

function unitFrames:ApplyProtectedState()
    if InCombatLockdown() then
        registerEvent(pendingProtectedState, 'PLAYER_REGEN_ENABLED')
        return
    end
    local enabled = self:IsEnabled()
    local preview = enabled and self.preview == true or false
    local party = addon:GetModule('Party')
    party:SetPreview(preview)
    party:ApplyNameFonts()

    if enabled and not self.player then self:CreateUI() end
    if not self.player then return end
    self.player:SetPreview(preview)
    Identity.ApplyNameFont(self.player.name)
    self.target:ApplyNameFont()
    if enabled then
        local layoutName = EditMode:GetActiveLayoutName()
        self.applyPlayerPosition(layoutName)
        self.applyTargetPosition(layoutName)
        self.player:SetBarsFlipped(db().flipPlayerBars)
        self.target:RefreshLayout()
    end
    self:ApplyPlayerVisibility()
    self.player:UpdateFade()
    self:RefreshTarget()
    self:ApplyBlizzardVisibility()
    if enabled then self:RegisterConsolePortPlayer() end
end

function unitFrames:GetDefaults()
    return {
        unitFrames = {
            enabled = false,
            flipPlayerBars = false,
            playerFade = { enabled = false },
            nameFont = 'default',
            nameFontScale = 1,
            playerPositions = {},
            targetPositions = {},
        },
    }
end

function unitFrames:SetSmoothBarUpdates(enabled)
    db().smoothBars = enabled
    if enabled then return end
    if self.player then
        self.player.health:FinishBarUpdate()
        self.player.mana:FinishBarUpdate()
        self.player.power:FinishBarUpdate()
    end
    if self.target then self.target.health:FinishBarUpdate() end
    local party = addon:GetModule('Party')
    for _, member in ipairs(party.frames or {}) do
        member.health:FinishBarUpdate()
        member.power:FinishBarUpdate()
    end
end

function unitFrames:GetOptions()
    local partyKey, partyOptions = addon:GetModule('Party'):GetOptions()
    return 'unitFrames', {
        name = 'Unit Frames', type = 'group', order = 3, childGroups = 'tab',
        args = {
            general = {
                name = 'General', type = 'group', order = 1,
                args = {
                    preview = {
                        name = function() return unitFrames.preview and 'Stop Preview' or 'Preview Unit Frames' end,
                        type = 'execute', order = 1,
                        desc = 'Show sample player, target, and party frames.',
                        disabled = function() return not unitFrames:IsEnabled() end,
                        func = function() unitFrames:TogglePreview() end,
                    },
                    nameFont = {
                        name = 'Unit Name Font Override', type = 'select', order = 2,
                        values = function()
                            local fonts = addon.Media.GetFontOverrideOptions()
                            fonts.default = 'Game Default'
                            return fonts
                        end,
                        get = function() return db().nameFont end,
                        set = function(_, value)
                            db().nameFont = value
                            unitFrames:ApplyProtectedState()
                        end,
                    },
                    nameFontScale = {
                        name = 'Unit Name Size', type = 'range', order = 3,
                        min = 0.75, max = 1.5, step = 0.05, isPercent = true,
                        get = function() return db().nameFontScale end,
                        set = function(_, value)
                            db().nameFontScale = value
                            unitFrames:ApplyProtectedState()
                        end,
                    },
                    smoothBars = {
                        name = 'Smooth Bar Updates',
                        desc = 'Ease health, mana, and power changes on the player, party, and target frames.',
                        type = 'toggle', order = 4,
                        get = Bar.GetSmoothUpdates,
                        set = function(_, value) unitFrames:SetSmoothBarUpdates(value) end,
                    },
                },
            },
            player = {
                name = 'Player', type = 'group', order = 2,
                args = {
                    show = {
                        name = 'Show Player Frame', type = 'toggle', order = 1,
                        desc = 'Show your player frame while solo. It also appears automatically when you join a party.',
                        get = function() return unitFrames:GetShowPlayer() end,
                        set = function(_, value)
                            db().showPlayer = value
                            unitFrames:ApplyProtectedState()
                        end,
                    },
                    flipBars = {
                        name = 'Flip Bar Order', type = 'toggle', order = 2,
                        desc = 'Place power at the top and health at the bottom.',
                        get = function() return db().flipPlayerBars end,
                        set = function(_, value)
                            db().flipPlayerBars = value
                            unitFrames:ApplyProtectedState()
                        end,
                    },
                    fadeOut = {
                        name = 'Fade Out', type = 'toggle', order = 3,
                        desc = 'Fade out of combat when health and mana are full. Characters without mana only need full health. The frame stays visible in combat and in instances.',
                        get = function() return db().playerFade.enabled end,
                        set = function(_, value)
                            db().playerFade.enabled = value
                            if unitFrames.player then unitFrames.player:UpdateFade() end
                        end,
                    },
                },
            },
            target = {
                name = 'Target', type = 'group', order = 3,
                args = {
                    enabled = {
                        name = 'Show Target Frame', type = 'toggle', order = 1,
                        desc = 'Show a top-center target frame. Move it in Edit Mode.',
                        get = function() return db().enabled end,
                        set = function(_, value)
                            db().enabled = value
                            unitFrames:ApplyProtectedState()
                        end,
                    },
                },
            },
            [partyKey] = partyOptions,
        },
    }
end

unitFrames:Enable()
