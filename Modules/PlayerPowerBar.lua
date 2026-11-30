local addonName = ...

---@class CouchMode: AceAddon
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local isSecretValue = addon.Utils.IsSecretValue

---@class PlayerPowerBar: AceModule
---@field preview         boolean
---@field visibilityCurve table
---@field targetValue     number|nil
---@field displayedValue  number|nil
local powerBar = addon:NewModule('PlayerPowerBar', 'AceEvent-3.0')
---@cast powerBar +AceEvent-3.0

local MEDIA = {
    TEXTURE = 'interface/hud/uiwowlabsactionbar',
    BAR_ATLAS = 'plunderstorm-stormbar-fill',
    BORDER_ATLAS = 'plunderstorm-stormbar-border',
    BG_ATLAS = 'plunderstorm-stormbar-background',
}

-- Supported non-mana primary resources, including regenerating Energy.
local TRACKED_POWER_TYPES = {
    [Enum.PowerType.Energy] = true,     -- Rogue, Cat Form, energy-using Monk specs
    [Enum.PowerType.Rage] = true,       -- Warrior
    [Enum.PowerType.RunicPower] = true, -- Death Knight
    [Enum.PowerType.Fury] = true,       -- Demon Hunter (Havoc)
    [Enum.PowerType.Pain] = true,       -- Demon Hunter (Vengeance)
    [Enum.PowerType.Maelstrom] = true,  -- Shaman (Enhancement)
    [Enum.PowerType.LunarPower] = true, -- Druid (Balance / Astral Power)
    [Enum.PowerType.Insanity] = true,   -- Priest (Shadow)
}

---@class PlayerPowerBarGUI: StatusBarBaseGUI
local gui = {}

local function cfg()
    return addon.db.profile.playerPowerBar
end

--#region ── Refresh ───────────────────────────────────────────────────────────

function powerBar:Refresh()
    if not gui.frame then return end
    addon.StatusBarBase.Refresh(gui, cfg())
end

--#endregion

--#region ── Value update ──────────────────────────────────────────────────────

function powerBar:UpdateValue()
    if not gui.frame then return end

    local powerType, powerToken = UnitPowerType('player')
    -- Hide entirely when the player's primary power is not supported by this bar.
    if not self.preview and not TRACKED_POWER_TYPES[powerType] then
        gui.frame:SetAlpha(0)
        -- Reset smooth state so the bar snaps when the resource becomes active again.
        self.targetValue = nil
        self.displayedValue = nil
        return
    end

    local current = UnitPower('player', powerType)
    local maxVal = UnitPowerMax('player', powerType)
    local pct
    if not isSecretValue(current) and not isSecretValue(maxVal) and maxVal > 0 then
        pct = current / maxVal
    end
    local c = cfg()

    gui.bar:SetMinMaxValues(0, maxVal)

    if self.displayedValue == nil then
        -- First update: snap rather than animate from zero.
        self.displayedValue = current
        gui.bar:SetValue(current)
    end
    self.targetValue = current

    addon.StatusBarBase.ApplyResourceColor(gui.bar, c, powerType, powerToken)

    -- Text
    if c.showText then
        gui.label:SetFormattedText('%d / %d', current, maxVal)
    end

    -- Visibility
    -- Evaluate restricted power through the C API; never treat unknown power as empty.
    local inCombat = UnitAffectingCombat('player')
    if self.preview then
        gui.frame:SetAlpha(1)
    elseif c.showWhenNotFull then
        -- In combat always show; otherwise show only when not full.
        if c.showOnlyInCombat and inCombat then
            gui.frame:SetAlpha(1)
        elseif self.notFullCurve then
            gui.frame:SetAlpha(UnitPowerPercent('player', powerType, false, self.notFullCurve))
        else
            -- Older clients without curve evaluation can still compare public
            -- values. Keep the resource visible if its fullness is unknown.
            gui.frame:SetAlpha((pct == nil or pct < 1.0) and 1 or 0)
        end
    elseif c.showOnlyInCombat and not inCombat then
        gui.frame:SetAlpha(0)
    elseif c.autoHide then
        if self.visibilityCurve then
            gui.frame:SetAlpha(UnitPowerPercent('player', powerType, false, self.visibilityCurve))
        else
            gui.frame:SetAlpha((pct == nil or pct <= c.showThreshold / 100) and 1 or 0)
        end
    else
        gui.frame:SetAlpha(1)
    end
end

--#endregion

--#region ── UI Construction ───────────────────────────────────────────────────

function powerBar:CreateUI()
    gui = addon.StatusBarBase.CreateBarUI({ media = MEDIA })

    gui.frame:SetScript('OnUpdate', addon.StatusBarBase.CreateOnUpdate(self, gui))

    self:Refresh()
end

--#endregion

--#region ── Preview ───────────────────────────────────────────────────────────

function powerBar:TogglePreview()
    self.preview = not self.preview
    if self.preview then gui.frame:Show() end
    self:UpdateValue()
end

--#endregion

--#region ── Event handlers ────────────────────────────────────────────────────

function powerBar:OnPowerChanged(_, unit)
    if unit ~= 'player' then return end
    self:UpdateValue()
end

function powerBar:OnDisplayPowerChanged(_, unit)
    -- Fires when the player's primary power type changes (e.g. spec change, shapeshift).
    if unit ~= 'player' then return end
    self:UpdateValue()
end

function powerBar:OnPlayerEnteringWorld()
    self:UpdateValue()
end

function powerBar:OnEnterCombat()
    self:UpdateValue()
end

function powerBar:OnLeaveCombat()
    self:UpdateValue()
end

--#endregion

--#region ── Module lifecycle ──────────────────────────────────────────────────

function powerBar:BuildVisibilityCurve()
    if type(UnitPowerPercent) ~= 'function' or not C_CurveUtil or not C_CurveUtil.CreateCurve then
        self.visibilityCurve = nil
        self.notFullCurve = nil
        return
    end
    self.visibilityCurve = addon.StatusBarBase.BuildVisibilityCurve(cfg().showThreshold)
    if not self.notFullCurve then
        self.notFullCurve = C_CurveUtil.CreateCurve()
        self.notFullCurve:SetType(Enum.LuaCurveType.Step)
        self.notFullCurve:AddPoint(0.0, 1)
        self.notFullCurve:AddPoint(1.0, 0)
    end
end

function powerBar:OnEnable()
    if not cfg().enabled then
        self:Disable(); return
    end

    if not gui.frame then
        self:CreateUI()

        local db    = cfg()
        local frame = gui.frame

        addon.StatusBarBase.RegisterWithEditMode(frame, db, self, {
            label         = 'CouchMode Power',
            widthDefault  = 220,
            heightDefault = 18,
        })
    end

    self:BuildVisibilityCurve()
    self:RegisterEvent('UNIT_POWER_FREQUENT', 'OnPowerChanged')
    self:RegisterEvent('UNIT_MAXPOWER', 'OnPowerChanged')
    self:RegisterEvent('UNIT_DISPLAYPOWER', 'OnDisplayPowerChanged')
    self:RegisterEvent('PLAYER_ENTERING_WORLD', 'OnPlayerEnteringWorld')
    self:RegisterEvent('PLAYER_REGEN_DISABLED', 'OnEnterCombat')
    self:RegisterEvent('PLAYER_REGEN_ENABLED', 'OnLeaveCombat')

    gui.frame:Show()
    self:UpdateValue()
end

function powerBar:OnDisable()
    self.preview = false
    self.targetValue = nil
    self.displayedValue = nil
    self:UnregisterAllEvents()
    if gui.frame then
        gui.frame:SetScript('OnUpdate', nil)
        gui.frame:Hide()
    end
end

--#endregion

--#region ── Options ───────────────────────────────────────────────────────────

function powerBar:GetDefaults()
    return {
        playerPowerBar = addon.StatusBarBase.GetBaseDefaults({
            yPos = -200,
            barColor = { r = 1.0, g = 0.49, b = 0.04, a = 1.0 },
            useClassColor = false,
        }),
    }
end

function powerBar:GetOptions()
    local args = addon.StatusBarBase.GetBaseOptionArgs('playerPowerBar', self, {
        description =
        'A horizontal bar that tracks Energy, Rage, Runic Power, Fury, Pain, Maelstrom, Astral Power, and Insanity when active as your primary resource. Mana is handled by the separate Mana bar.',
        resourceColorMode = true,
        extraDisplayArgs = {
            showText = {
                name = 'Show Power Text',
                desc = 'Display current and maximum power as numbers on the bar.',
                type = 'toggle',
                order = 1,
                get = function() return addon.db.profile.playerPowerBar.showText end,
                set = function(_, value)
                    addon.db.profile.playerPowerBar.showText = value
                    powerBar:Refresh()
                    powerBar:UpdateValue()
                end,
            },
        },
    })

    return 'playerPowerBar', {
        name = 'Power',
        type = 'group',
        order = 2,
        args = args,
    }
end

--#endregion

powerBar:Enable()
