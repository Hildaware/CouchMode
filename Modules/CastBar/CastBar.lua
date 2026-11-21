local addonName = ...

---@class CouchMode: AceAddon
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)

---@class CastBar: AceModule
local castBar = addon:NewModule('CastBar')

-- ── Options ───────────────────────────────────────────────────────────────────

local ANCHOR_POINTS = {
    ['CENTER']      = 'Center',
    ['TOP']         = 'Top',
    ['BOTTOM']      = 'Bottom',
    ['LEFT']        = 'Left',
    ['RIGHT']       = 'Right',
    ['TOPLEFT']     = 'Top Left',
    ['TOPRIGHT']    = 'Top Right',
    ['BOTTOMLEFT']  = 'Bottom Left',
    ['BOTTOMRIGHT'] = 'Bottom Right',
}

local function ring() return addon:GetModule('CastRing') --[[@as CastRing]] end
local function bar() return addon:GetModule('PlayerCastBar') --[[@as PlayerCastBar]] end

local suppressedCastBars = {}

local function suppressBlizzardCastBar(frame)
    if not frame then return end
    if not suppressedCastBars[frame] then
        frame:HookScript('OnShow', function(self) self:Hide() end)
        suppressedCastBars[frame] = true
    end
    frame:Hide()
end

function castBar:OnEnable()
    if addon.db.profile.castRing.hideBlizzardCastBar then
        -- The setting applies to the default player bar independently of Cast Ring.
        suppressBlizzardCastBar(_G.PlayerCastingBarFrame)
        suppressBlizzardCastBar(_G.CastingBarFrame)
    end
end

function castBar:GetDefaults()
    return {
        castRing = {
            enabled             = false,
            size                = 128,
            xPos                = 0,
            yPos                = -150,
            locked              = false,
            positions           = {},
            hideBlizzardCastBar = false,
            showIcon            = true,
            showSpellName       = true,
            showTimer           = true,
            useClassColor       = false,
            attachToNameplate   = false,
            nameplateAnchor     = 'BOTTOM',
            nameplateRelative   = 'TOP',
            nameplateXOffset    = 0,
            nameplateYOffset    = 0,
            showSpark           = false,
            showBorder          = false,
            borderWidth         = 3,
            borderColor         = { r = 0.0, g = 0.0, b = 0.0, a = 1.0 },
            castColor           = { r = 0.8, g = 0.4, b = 0.0, a = 1.0 },
            channelColor        = { r = 0.0, g = 0.6, b = 1.0, a = 1.0 },
            frameStrata         = 'MEDIUM',
        },
        playerCastBar = {
            enabled       = true,
            width         = 250,
            height        = 24,
            xPos          = 0,
            yPos          = -200,
            locked        = false,
            positions     = {},
            frameStrata   = 'MEDIUM',
            showIcon      = true,
            showSpellName = true,
            showTimer     = true,
            showSpark     = true,
            showLatency   = true,
            alwaysShow    = false,
            useClassColor = false,
            castColor     = { r = 0.8, g = 0.4, b = 0.0, a = 1.0 },
            channelColor  = { r = 0.0, g = 0.6, b = 1.0, a = 1.0 },
        },
    }
end

function castBar:GetPlayerBarGeneralOptions()
    return {
        hideBlizzardCastBar = {
            name = 'Cast Bar',
            desc = 'Hide the default Blizzard casting bar. Changes take effect after reloading the UI.',
            type = 'toggle',
            order = 2,
            get = function() return addon.db.profile.castRing.hideBlizzardCastBar end,
            set = function(_, value)
                addon:GetModule('Options'):SetReloadRequiredOption(
                    addon.db.profile.castRing, 'hideBlizzardCastBar', value, 'Cast Bar')
            end,
        },
    }
end

function castBar:GetOptions()
    local group = {
        name        = 'Cast',
        type        = 'group',
        order       = 3,
        childGroups = 'tab',
        args        = {

            -- ── Player Cast Bar ───────────────────────────────────────────────
            playerCastBar = {
                name  = 'Cast Bar',
                type  = 'group',
                order = 1,
                args  = {
                    description = {
                        name  =
                        'A standard horizontal cast bar for your character. Also acts as fallback when Cast Ring is set to attach to a nameplate but no target is present.',
                        type  = 'description',
                        order = 1,
                    },
                    enabled = {
                        name  = 'Enabled',
                        type  = 'toggle',
                        order = 2,
                        get   = function() return addon.db.profile.playerCastBar.enabled end,
                        set   = function(_, value)
                            addon.db.profile.playerCastBar.enabled = value
                            if value then bar():Enable() else bar():Disable() end
                        end,
                    },
                    general = {
                        name   = 'General',
                        type   = 'group',
                        order  = 3,
                        inline = true,
                        args   = {
                            alwaysShow = {
                                name  = 'Always Show Bar',
                                desc  =
                                'Show the cast bar even while the Cast Ring is active. By default the bar is hidden when the ring handles cast display.',
                                type  = 'toggle',
                                order = 1,
                                get   = function() return addon.db.profile.playerCastBar.alwaysShow end,
                                set   = function(_, value)
                                    addon.db.profile.playerCastBar.alwaysShow = value
                                end,
                            },
                        },
                    },
                    display = {
                        name   = 'Display',
                        type   = 'group',
                        order  = 4,
                        inline = true,
                        args   = {
                            showIcon = {
                                name  = 'Show Spell Icon',
                                type  = 'toggle',
                                order = 1,
                                get   = function() return addon.db.profile.playerCastBar.showIcon end,
                                set   = function(_, value)
                                    addon.db.profile.playerCastBar.showIcon = value
                                    bar():Refresh()
                                end,
                            },
                            showSpellName = {
                                name  = 'Show Spell Name',
                                type  = 'toggle',
                                order = 2,
                                get   = function() return addon.db.profile.playerCastBar.showSpellName end,
                                set   = function(_, value)
                                    addon.db.profile.playerCastBar.showSpellName = value
                                    bar():Refresh()
                                end,
                            },
                            showTimer = {
                                name  = 'Show Timer',
                                type  = 'toggle',
                                order = 3,
                                get   = function() return addon.db.profile.playerCastBar.showTimer end,
                                set   = function(_, value)
                                    addon.db.profile.playerCastBar.showTimer = value
                                    bar():Refresh()
                                end,
                            },
                            showSpark = {
                                name  = 'Show Spark',
                                type  = 'toggle',
                                order = 4,
                                get   = function() return addon.db.profile.playerCastBar.showSpark end,
                                set   = function(_, value)
                                    addon.db.profile.playerCastBar.showSpark = value
                                    bar():Refresh()
                                end,
                            },
                            showLatency = {
                                name  = 'Show Latency',
                                desc  = 'Show a red zone at the end of the bar indicating your network latency window.',
                                type  = 'toggle',
                                order = 5,
                                get   = function() return addon.db.profile.playerCastBar.showLatency end,
                                set   = function(_, value)
                                    addon.db.profile.playerCastBar.showLatency = value
                                    bar():Refresh()
                                end,
                            },
                        },
                    },
                    colors = {
                        name   = 'Colors',
                        type   = 'group',
                        order  = 5,
                        inline = true,
                        args   = {
                            useClassColor = {
                                name  = 'Use Class Color',
                                desc  = 'Color the bar with your class color instead of the custom cast/channel colors.',
                                type  = 'toggle',
                                order = 1,
                                get   = function() return addon.db.profile.playerCastBar.useClassColor end,
                                set   = function(_, value)
                                    addon.db.profile.playerCastBar.useClassColor = value
                                end,
                            },
                            castColor = {
                                name     = 'Cast Color',
                                desc     = 'Fill color for regular casts.',
                                type     = 'color',
                                order    = 2,
                                hasAlpha = false,
                                disabled = function() return addon.db.profile.playerCastBar.useClassColor end,
                                get      = function()
                                    local c = addon.db.profile.playerCastBar.castColor
                                    return c.r, c.g, c.b
                                end,
                                set      = function(_, r, g, b)
                                    local c = addon.db.profile.playerCastBar.castColor
                                    c.r, c.g, c.b = r, g, b
                                end,
                            },
                            channelColor = {
                                name     = 'Channel Color',
                                desc     = 'Fill color for channeled spells.',
                                type     = 'color',
                                order    = 3,
                                hasAlpha = false,
                                disabled = function() return addon.db.profile.playerCastBar.useClassColor end,
                                get      = function()
                                    local c = addon.db.profile.playerCastBar.channelColor
                                    return c.r, c.g, c.b
                                end,
                                set      = function(_, r, g, b)
                                    local c = addon.db.profile.playerCastBar.channelColor
                                    c.r, c.g, c.b = r, g, b
                                end,
                            },
                        },
                    },
                },
            },

            -- ── Cast Ring ─────────────────────────────────────────────────────
            castRing = {
                name  = 'Cast Ring',
                type  = 'group',
                order = 2,
                args  = {
                    description = {
                        name  = 'A circular cast bar for your character. Reposition it via Edit Mode.',
                        type  = 'description',
                        order = 1,
                    },
                    enabled = {
                        name  = 'Enabled',
                        type  = 'toggle',
                        order = 2,
                        get   = function() return addon.db.profile.castRing.enabled end,
                        set   = function(_, value)
                            addon.db.profile.castRing.enabled = value
                            if value then ring():Enable() else ring():Disable() end
                        end,
                    },
                    nameplate = {
                        name   = 'Nameplate',
                        type   = 'group',
                        order  = 4,
                        inline = true,
                        args   = {
                            attachToNameplate = {
                                name  = 'Attach to Nameplate',
                                desc  =
                                'Move the cast ring to your target\'s nameplate while casting. Falls back to the Player Cast Bar when no nameplate is present.',
                                type  = 'toggle',
                                order = 1,
                                get   = function() return addon.db.profile.castRing.attachToNameplate end,
                                set   = function(_, value)
                                    addon.db.profile.castRing.attachToNameplate = value
                                    local pcb = addon:GetModule('PlayerCastBar', true)
                                    ---@diagnostic disable-next-line: undefined-field
                                    if pcb then pcb:SetCastRingMode(value) end
                                end,
                            },
                            nameplateAnchor = {
                                name     = 'Ring Anchor',
                                desc     = 'The point on the cast ring that attaches to the nameplate.',
                                type     = 'select',
                                order    = 2,
                                values   = ANCHOR_POINTS,
                                disabled = function() return not addon.db.profile.castRing.attachToNameplate end,
                                get      = function() return addon.db.profile.castRing.nameplateAnchor end,
                                set      = function(_, value)
                                    addon.db.profile.castRing.nameplateAnchor = value
                                    ring():UpdateNameplateAnchor()
                                end,
                            },
                            nameplateRelative = {
                                name     = 'Nameplate Anchor',
                                desc     = 'The point on the nameplate that the ring attaches to.',
                                type     = 'select',
                                order    = 3,
                                values   = ANCHOR_POINTS,
                                disabled = function() return not addon.db.profile.castRing.attachToNameplate end,
                                get      = function() return addon.db.profile.castRing.nameplateRelative end,
                                set      = function(_, value)
                                    addon.db.profile.castRing.nameplateRelative = value
                                    ring():UpdateNameplateAnchor()
                                end,
                            },
                            nameplateXOffset = {
                                name     = 'X Offset',
                                type     = 'range',
                                order    = 4,
                                min      = -200,
                                max      = 200,
                                step     = 1,
                                disabled = function() return not addon.db.profile.castRing.attachToNameplate end,
                                get      = function() return addon.db.profile.castRing.nameplateXOffset end,
                                set      = function(_, value)
                                    addon.db.profile.castRing.nameplateXOffset = value
                                    ring():UpdateNameplateAnchor()
                                end,
                            },
                            nameplateYOffset = {
                                name     = 'Y Offset',
                                type     = 'range',
                                order    = 5,
                                min      = -200,
                                max      = 200,
                                step     = 1,
                                disabled = function() return not addon.db.profile.castRing.attachToNameplate end,
                                get      = function() return addon.db.profile.castRing.nameplateYOffset end,
                                set      = function(_, value)
                                    addon.db.profile.castRing.nameplateYOffset = value
                                    ring():UpdateNameplateAnchor()
                                end,
                            },
                        },
                    },
                    display = {
                        name   = 'Display',
                        type   = 'group',
                        order  = 5,
                        inline = true,
                        args   = {
                            showIcon = {
                                name  = 'Show Spell Icon',
                                type  = 'toggle',
                                order = 1,
                                get   = function() return addon.db.profile.castRing.showIcon end,
                                set   = function(_, value)
                                    addon.db.profile.castRing.showIcon = value
                                    ring():Refresh()
                                end,
                            },
                            showSpellName = {
                                name  = 'Show Spell Name',
                                type  = 'toggle',
                                order = 2,
                                get   = function() return addon.db.profile.castRing.showSpellName end,
                                set   = function(_, value)
                                    addon.db.profile.castRing.showSpellName = value
                                    ring():Refresh()
                                end,
                            },
                            showTimer = {
                                name  = 'Show Timer',
                                type  = 'toggle',
                                order = 3,
                                get   = function() return addon.db.profile.castRing.showTimer end,
                                set   = function(_, value)
                                    addon.db.profile.castRing.showTimer = value
                                    ring():Refresh()
                                end,
                            },
                            showSpark = {
                                name  = 'Show Spark',
                                desc  = 'Show a bright edge at the leading edge of the cast sweep.',
                                type  = 'toggle',
                                order = 4,
                                get   = function() return addon.db.profile.castRing.showSpark end,
                                set   = function(_, value)
                                    addon.db.profile.castRing.showSpark = value
                                    ring():Refresh()
                                end,
                            },
                        },
                    },
                    colors = {
                        name   = 'Colors',
                        type   = 'group',
                        order  = 6,
                        inline = true,
                        args   = {
                            useClassColor = {
                                name  = 'Use Class Color',
                                desc  = 'Color the ring with your class color instead of the custom cast/channel colors.',
                                type  = 'toggle',
                                order = 1,
                                get   = function() return addon.db.profile.castRing.useClassColor end,
                                set   = function(_, value)
                                    addon.db.profile.castRing.useClassColor = value
                                end,
                            },
                            castColor = {
                                name     = 'Cast Color',
                                desc     = 'Fill color for regular casts.',
                                type     = 'color',
                                order    = 2,
                                hasAlpha = false,
                                disabled = function() return addon.db.profile.castRing.useClassColor end,
                                get      = function()
                                    local c = addon.db.profile.castRing.castColor
                                    return c.r, c.g, c.b
                                end,
                                set      = function(_, r, g, b)
                                    local c = addon.db.profile.castRing.castColor
                                    c.r, c.g, c.b = r, g, b
                                    ring():Refresh()
                                end,
                            },
                            channelColor = {
                                name     = 'Channel Color',
                                desc     = 'Fill color for channeled spells.',
                                type     = 'color',
                                order    = 3,
                                hasAlpha = false,
                                disabled = function() return addon.db.profile.castRing.useClassColor end,
                                get      = function()
                                    local c = addon.db.profile.castRing.channelColor
                                    return c.r, c.g, c.b
                                end,
                                set      = function(_, r, g, b)
                                    local c = addon.db.profile.castRing.channelColor
                                    c.r, c.g, c.b = r, g, b
                                end,
                            },
                        },
                    },
                    border = {
                        name   = 'Border',
                        type   = 'group',
                        order  = 7,
                        inline = true,
                        args   = {
                            showBorder = {
                                name  = 'Show Border',
                                desc  = 'Show a colored outline around the outer edge of the ring.',
                                type  = 'toggle',
                                order = 1,
                                get   = function() return addon.db.profile.castRing.showBorder end,
                                set   = function(_, value)
                                    addon.db.profile.castRing.showBorder = value
                                    ring():Refresh()
                                end,
                            },
                            borderWidth = {
                                name     = 'Border Width',
                                desc     = 'Thickness of the border in pixels.',
                                type     = 'range',
                                order    = 2,
                                min      = 1,
                                max      = 10,
                                step     = 1,
                                disabled = function() return not addon.db.profile.castRing.showBorder end,
                                get      = function() return addon.db.profile.castRing.borderWidth end,
                                set      = function(_, value)
                                    addon.db.profile.castRing.borderWidth = value
                                    ring():Refresh()
                                end,
                            },
                            borderColor = {
                                name     = 'Border Color',
                                type     = 'color',
                                order    = 3,
                                hasAlpha = true,
                                disabled = function() return not addon.db.profile.castRing.showBorder end,
                                get      = function()
                                    local c = addon.db.profile.castRing.borderColor
                                    return c.r, c.g, c.b, c.a
                                end,
                                set      = function(_, r, g, b, a)
                                    local c = addon.db.profile.castRing.borderColor
                                    c.r, c.g, c.b, c.a = r, g, b, a
                                    ring():Refresh()
                                end,
                            },
                        },
                    },
                },
            },
        },
    }

    for _, entry in ipairs({ { 'playerCastBar', 'PlayerCastBar', bar }, { 'castRing', 'CastRing', ring } }) do
        local key, moduleName, getModule = entry[1], entry[2], entry[3]
        local args = group.args[key].args
        local general = args.general and args.general.args or {}
        general.enabled = args.enabled
        general.enabled.order = 0
        args.enabled = nil
        args.general = { name = 'General', type = 'group', inline = true, order = 2, args = general }
        local layout = addon.EditMode:GetLayoutOptions(moduleName)
        if args.nameplate then
            args.nameplate.order = 20
            layout.nameplate = args.nameplate
            args.nameplate = nil
        end
        args.layout = { name = 'Layout', type = 'group', inline = true, order = 3, args = layout }
        local appearance = {}
        for index, section in ipairs({ 'display', 'colors', 'border' }) do
            if args[section] then
                for optionKey, option in pairs(args[section].args) do
                    option.order = (option.order or 0) + (index - 1) * 10
                    appearance[optionKey] = option
                end
                args[section] = nil
            end
        end
        appearance.frameStrata = addon.StatusBarBase.GetFrameStrataOption(
            function() return addon.db.profile[key] end, function() getModule():Refresh() end)
        args.appearance = { name = 'Appearance', type = 'group', inline = true, order = 4, args = appearance }
        args.preview = {
            name = 'Preview', type = 'group', inline = true, order = 5,
            args = {
                toggle = {
                    name = function() return getModule().preview and 'Stop Preview' or 'Preview Cast' end,
                    type = 'execute', order = 1,
                    disabled = function() return not getModule():IsEnabled() end,
                    func = function() getModule():TogglePreview() end,
                },
            },
        }
    end
    return 'castBars', group
end

castBar:Enable()
