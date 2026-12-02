local addonName = ...

local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local party = addon:GetModule('Party')

local function db() return addon.db.profile.party end

function party:GetDefaults()
    return {
        party = {
            enabled = true,
            smoothBars = true,
            width = 430,
            scale = 1,
            positions = {},
        },
    }
end

function party:GetOptions()
    return 'party', {
        name = 'Party', type = 'group', order = 10,
        args = {
            description = {
                name = 'Portraits, health, power, and relevant auras for up to four party members.',
                type = 'description',
                order = 1,
            },
            general = {
                name = 'General', type = 'group', inline = true, order = 2,
                args = {
                    enabled = {
                        name = 'Enable Party Frames',
                        desc = 'Use CouchMode frames for the other members of your party.',
                        type = 'toggle',
                        order = 2,
                        get = function() return db().enabled end,
                        set = function(_, value)
                            db().enabled = value
                            party:ApplySettings()
                        end,
                    },
                    smoothBars = {
                        name = 'Smooth health and power bars',
                        desc = 'Ease health and power changes over time instead of snapping to each new value.',
                        type = 'toggle',
                        order = 4,
                        disabled = function() return not db().enabled end,
                        get = function() return db().smoothBars end,
                        set = function(_, value)
                            db().smoothBars = value
                            party:RefreshAll()
                        end,
                    },
                },
            },
            layout = {
                name = 'Layout', type = 'group', inline = true, order = 3,
                args = addon.EditMode:GetLayoutOptions('Party'),
            },
            preview = {
                name = 'Preview', type = 'group', inline = true, order = 90,
                args = {
                    toggle = {
                        name = 'Toggle Party Preview',
                        desc = 'Toggle sample party frames on screen, even while solo.',
                        type = 'execute',
                        order = 5,
                        disabled = function() return not db().enabled end,
                        func = function() party:TogglePreview() end,
                    },
                },
            },
        },
    }
end
