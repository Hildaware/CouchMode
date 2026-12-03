local addonName = ...

local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local party = addon:GetModule('Party')

local function db() return addon.db.profile.party end

function party:GetDefaults()
    return {
        party = {
            enabled = true,
            smoothBars = true,
            growthDirection = 'down',
            width = 430,
            scale = 1,
            positions = {},
        },
    }
end

function party:GetOptions()
    local layoutArgs = addon.EditMode:GetLayoutOptions('Party')
    layoutArgs.growthDirection = {
        name = 'Growth Direction',
        desc = 'Place additional party rows above or below the first row.',
        type = 'select', order = 4,
        values = { down = 'Down', up = 'Up' },
        sorting = { 'down', 'up' },
        get = function() return db().growthDirection == 'up' and 'up' or 'down' end,
        set = function(_, value)
            db().growthDirection = value
            party:ApplyLayout()
        end,
    }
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
                args = layoutArgs,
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
