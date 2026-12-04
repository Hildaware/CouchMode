local _, addon = ...

local profiles = {}
addon.Profiles = profiles

local modules = {
    { 'bags', 'Bags', description = 'Browse, sort, and search your bags and bank.' },
    { 'merchant', 'Merchant', description = 'Browse vendor items in a gamepad-friendly list.' },
    { 'minimap', 'Map & Minimap', description = 'Zoom between the minimap, expanded map, and world map with controller controls.' },
    { 'nameplates', 'Nameplates', description = 'Show names, health, and casts above units.' },
    { 'tips', 'PC and NPC Tooltips', description = 'See unit and quest details.' },
    { 'unitFrames', 'Player Frame', 'showPlayer', description = 'Show your portrait and resource bars.' },
    { 'unitFrames', 'Target Frame', description = 'Show your target’s health and details.' },
    { 'party', 'Party Frames', description = 'Show party members and their status.' },
    { 'playerCastBar', 'Cast Bar', description = 'Track your casts in a horizontal bar.' },
    { 'castRing', 'Cast Ring', description = 'Track your casts in a circular display.' },
    { 'playerHealthBar', 'Health Bar', description = 'Show your health in a standalone bar.' },
    { 'playerPowerBar', 'Power Bar', description = 'Track your current class resource.' },
    { 'playerManaBar', 'Mana Bar', description = 'Show mana in a standalone bar.' },
    { 'chat', 'Chat', description = 'Read and compose messages in a console-style feed.' },
    { 'chatBubbles', 'Chat Bubbles', description = 'Show styled speech bubbles over NPCs.' },
    { 'toasts', 'Toasts', description = 'Show brief loot and reward notifications.' },
    { 'lootRolls', 'Loot Rolls', description = 'Review group loot and roll when ready.' },
    { 'quickThanks', 'Quick Thanks', description = 'Thank a player who buffs you.' },
}
profiles.modules = modules

function profiles.Copy(value)
    if type(value) ~= 'table' then return value end
    local copy = {}
    for key, entry in pairs(value) do copy[key] = profiles.Copy(entry) end
    return copy
end

local function moduleSettings(profile, key)
    if key == 'quickThanks' then return profile.qualityOfLife.quickThanks end
    return profile[key]
end

function profiles.ModuleAvailable(key)
    local flavor = addon.Utils.FLAVOR
    if key == 'quickThanks' then
        return flavor == 'forever' and addon.QualityOfLife:QuickThanksAvailable()
    end
    if key == 'merchant' then return flavor == 'retail' or flavor == 'forever' end
    return true
end

function profiles.ModuleEnabled(profile, entry)
    local key, field = entry[1], entry[3]
    local settings = moduleSettings(profile, key)
    if field == 'showPlayer' and settings.showPlayer == nil then
        return settings.enabled == true or (profile.party.enabled and profile.party.showWhileSolo == true)
    end
    return settings[field or 'enabled'] == true
end

function profiles.SetModuleEnabled(profile, entry, enabled)
    moduleSettings(profile, entry[1])[entry[3] or 'enabled'] = enabled
end

function profiles.Notify(message)
    LibStub('AceConsole-3.0'):Print('CouchMode: ' .. message)
end

function profiles.CanApply()
    if InCombatLockdown() then return false, 'Profile changes are unavailable in combat.' end
    local manager = EditModeManagerFrame
    if manager and manager.HasActiveChanges and manager:HasActiveChanges() then
        return false, 'Save or revert your Edit Mode changes before applying a profile.'
    end
    return true
end

function profiles.ValidateName(name)
    name = strtrim(name or '')
    if name == '' or #name > 64 or name:find('[%c|]') then
        return nil, 'Enter a profile name of 1–64 bytes without control characters or |.'
    end
    if rawget(addon.db.profiles, name) or name == addon.db:GetCurrentProfile() then
        return nil, 'That profile name is already in use.'
    end
    return name
end

function profiles.SuggestName(name)
    name = strtrim(name or '')
    if #name > 54 or name == '' or name:find('[%c|]') then name = 'Imported Setup' end
    local candidate = name
    local number = 1
    while not profiles.ValidateName(candidate) do
        number = number + 1
        candidate = ('%s (%d)'):format(name, number)
    end
    return candidate
end

function profiles.NewSetup()
    local data = profiles.Copy(profiles.defaults)
    data.schemaVersion = addon.ChatMigration.CURRENT_VERSION
    return data
end

function profiles.Merge(target, source)
    for key, value in pairs(source) do
        if type(value) == 'table' and type(target[key]) == 'table' then
            profiles.Merge(target[key], value)
        else
            target[key] = profiles.Copy(value)
        end
    end
end

function profiles.Snapshot(source)
    local data = profiles.Copy(profiles.defaults)
    profiles.Merge(data, source)
    addon.ChatMigration.Run({ profile = data })
    return data
end

function profiles.FitsToScreen()
    return addon.db.profile.fitProfileToScreen == true
end

function profiles.FitDimension(size, available)
    if profiles.FitsToScreen() and available > 0 then return math.min(size, available) end
    return size
end

function profiles.Queue(action)
    local allowed, reason = profiles.CanApply()
    if not allowed then profiles.Notify(reason); return end
    local db = addon.db
    action.from = db:GetCurrentProfile()
    db.char.pendingProfileAction = action
    ReloadUI()
end

function profiles.Initialize(db, defaults)
    profiles.defaults = defaults
    local action = db.char.pendingProfileAction
    db.char.pendingProfileAction = nil
    if type(action) ~= 'table' or action.from ~= db:GetCurrentProfile() then return end

    if action.kind == 'create' and profiles.ValidateName(action.name) then
        db.profiles[action.name] = action.data or profiles.NewSetup()
        db:SetProfile(action.name)
    elseif action.kind == 'switch' and rawget(db.profiles, action.name) then
        db:SetProfile(action.name)
    elseif action.kind == 'copy' and action.name ~= action.from and rawget(db.profiles, action.name) then
        db:CopyProfile(action.name)
    elseif action.kind == 'reset' then
        db:ResetProfile()
        db.profile.schemaVersion = addon.ChatMigration.CURRENT_VERSION
    else
        profiles.Notify('The pending profile change could not be applied.')
    end
end
