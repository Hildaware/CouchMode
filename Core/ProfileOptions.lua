local addonName, addon = ...
local profiles = addon.Profiles
local sharing = profiles.Sharing

local importText, exportText, preview, importName, status

local function applyBlocked()
    return not profiles.CanApply()
end

local function confirm(action, name)
    local allowed, reason = profiles.CanApply()
    if not allowed then profiles.Notify(reason); return end
    StaticPopup_Show('COUCHMODE_APPLY_PROFILE', name, nil, action)
end

StaticPopupDialogs.COUCHMODE_APPLY_PROFILE = {
    text = '%s\n\nApply the change and reload the UI?',
    button1 = RELOADUI,
    button2 = CANCEL,
    OnAccept = function(_, action)
        if action.layout and action.layout ~= sharing.GetLayout() then
            profiles.Notify('The active Edit Mode layout changed. Review the setup again.')
            return
        end
        if action.kind == 'create' then
            local name, errorMessage = profiles.ValidateName(action.name)
            if not name then profiles.Notify(errorMessage); return end
        end
        profiles.Queue(action)
    end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

profiles.Confirm = confirm

function profiles.DescribeModules(data)
    local enabled = {}
    for _, entry in ipairs(profiles.modules) do
        if profiles.ModuleAvailable(entry[1]) and profiles.ModuleEnabled(data, entry) then
            enabled[#enabled + 1] = entry[2]
        end
    end
    return #enabled > 0 and table.concat(enabled, ', ') or 'None'
end

local function describeImport()
    if not preview then return status or '' end
    local result = {
        ('Source: %s · %s · %.0f × %.0f UI units at %.2f scale')
            :format(preview.flavor, preview.sourceLayout, preview.width, preview.height, preview.scale),
        ('Destination: %s · %d saved placements'):format(preview.layout, preview.count),
        'Enabled: ' .. profiles.DescribeModules(preview.data),
    }
    for _, warning in ipairs(preview.warnings) do result[#result + 1] = warning end
    return table.concat(result, '\n')
end

local function refresh()
    LibStub('AceConfigRegistry-3.0'):NotifyChange(addonName)
end

function profiles.GetOptions()
    local db = addon.db
    local standard = LibStub('AceDBOptions-3.0'):GetOptionsTable(db, true)
    local group = { name = 'Profiles', type = 'group', order = 3, handler = standard.handler, args = {} }
    for key, control in pairs(standard.args) do
        group.args[key] = profiles.Copy(control)
    end
    local args = group.args
    args.new.validate = function(_, value)
        local name, message = profiles.ValidateName(value)
        return name and true or message
    end
    args.new.disabled = applyBlocked
    args.new.set = function(_, value)
        confirm({ kind = 'create', name = strtrim(value) }, 'Create and select a new profile.')
    end
    args.choose.disabled = applyBlocked
    args.choose.set = function(_, value)
        if value ~= db:GetCurrentProfile() then
            confirm({ kind = 'switch', name = value }, 'Switch to ' .. value:gsub('|', '||') .. '.')
        end
    end
    args.copyfrom.disabled = function(info) return applyBlocked() or info.handler:HasNoProfiles(info) end
    args.copyfrom.set = function(_, value)
        confirm({ kind = 'copy', name = value }, 'Replace the current profile with a copy of ' .. value:gsub('|', '||') .. '.')
    end
    args.reset.disabled = applyBlocked
    args.reset.func = function()
        confirm({ kind = 'reset' }, 'Restore the current profile to CouchMode defaults.')
    end
    args.delete.set = function(_, value) db:DeleteProfile(value); refresh() end

    args.wizard = {
        name = 'Guided Setup', type = 'execute', order = 12,
        func = function() profiles.OpenWizard() end,
    }
    args.sharing = {
        name = 'Share a Profile', type = 'group', inline = true, order = 90,
        args = {
            export = {
                name = 'Generate Export', type = 'execute', order = 1,
                func = function()
                    local message
                    exportText, message = sharing.Export()
                    if message then profiles.Notify(message) end
                end,
            },
            exported = {
                name = 'Export String', type = 'input', multiline = 4, width = 'full', order = 2,
                hidden = function() return not exportText end,
                get = function() return exportText end,
                set = function() end,
            },
            pasted = {
                name = 'Import String', desc = 'Paste a CouchMode share string and accept it before previewing.',
                type = 'input', multiline = 4, width = 'full', order = 3,
                get = function() return importText or '' end,
                set = function(_, value)
                    importText, preview, status = value, nil, nil
                end,
            },
            preview = {
                name = 'Preview Import', type = 'execute', order = 4,
                disabled = function() return not importText or strtrim(importText) == '' end,
                func = function()
                    preview, status = sharing.Prepare(importText, sharing.GetLayout())
                    if preview then importName = profiles.SuggestName(preview.name) end
                end,
            },
            summary = {
                name = describeImport, type = 'description', width = 'full', order = 5,
                hidden = function() return not preview and not status end,
            },
            profileName = {
                name = 'New Profile Name', type = 'input', order = 6,
                hidden = function() return not preview end,
                get = function() return importName or '' end,
                set = function(_, value) importName = value end,
            },
            apply = {
                name = 'Import and Apply', type = 'execute', order = 7,
                hidden = function() return not preview end,
                disabled = applyBlocked,
                func = function()
                    local name, message = profiles.ValidateName(importName)
                    if not name then profiles.Notify(message); return end
                    confirm({ kind = 'create', name = name, data = preview.data, layout = preview.layout },
                        'Import and apply ' .. name .. '.')
                end,
            },
        },
    }
    return group
end
