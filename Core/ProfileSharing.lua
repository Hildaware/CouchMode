local _, addon = ...
local profiles = addon.Profiles
local sharing = {}
profiles.Sharing = sharing

local PREFIX = 'CouchMode:1:'
local MAX_STRING = 24 * 1024
local MAX_DATA = 128 * 1024
local LibSerialize = LibStub('LibSerialize')
local LibDeflate = LibStub('LibDeflate')

local placements = {
    { 'castRing', 'positions' }, { 'playerCastBar', 'positions' },
    { 'playerHealthBar', 'positions' }, { 'playerPowerBar', 'positions' }, { 'playerManaBar', 'positions' },
    { 'chat', 'positions' }, { 'toasts', 'positions' }, { 'tips', 'positions' },
    { 'minimap', 'positions' }, { 'party', 'positions' },
    { 'unitFrames', 'playerPositions' }, { 'unitFrames', 'targetPositions' },
    { 'lootRolls', 'positions' }, { 'quickThanks', 'positions' },
}
local anchors = {
    TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
    BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}
local excluded = { Characters = true, blocks = true, aliases = true, quickReplies = true, composerEmoteHistory = true }
local fontFields = { font = true, fontFace = true, nameFont = true, nameFontFace = true,
    channelFontFace = true, msgFontFace = true, zoneTextFont = true }
local frameStrata = { BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true,
    DIALOG = true, FULLSCREEN = true, FULLSCREEN_DIALOG = true, TOOLTIP = true }
local stringChoices = { frameStrata = frameStrata, point = anchors,
    nameplateAnchor = anchors, nameplateRelative = anchors }

local function finite(value)
    return type(value) == 'number' and value == value and value > -math.huge and value < math.huge
end

-- Only declared configuration keys travel. Dynamic placement tables have their own schema.
local function portableSettings(source, schema, missingFonts, depth)
    local result = {}
    if type(source) ~= 'table' then return result end
    assert(depth <= 12)
    for key, default in pairs(schema) do
        local value = source[key]
        if value ~= nil and not excluded[key] and key ~= 'schemaVersion'
            and key ~= 'positions' and key ~= 'playerPositions' and key ~= 'targetPositions'
            and type(value) == type(default) then
            if type(default) == 'table' then
                result[key] = portableSettings(value, default, missingFonts, depth + 1)
            elseif type(value) == 'boolean' then
                result[key] = value
            elseif finite(value) and math.abs(value) <= 100000 then
                local lower = key:lower()
                local positive = lower:find('width', 1, true) or lower:find('height', 1, true)
                    or lower:find('scale', 1, true) or lower:find('fontsize', 1, true)
                if not positive or (value > 0 and value <= 8192
                    and (not lower:find('scale', 1, true) or (value >= 0.1 and value <= 5))) then
                    result[key] = value
                end
            elseif type(value) == 'string' and #value <= 512 and not value:find('[%c|]')
                and (not stringChoices[key] or stringChoices[key][value]) then
                result[key] = value
                if missingFonts and (fontFields[key] or (key == 'Name' and schema.Path))
                    and value ~= 'inherit' and value ~= 'default'
                    and not value:match('^Fonts\\[^\\]+%.TTF$')
                    and not LibStub('LibSharedMedia-3.0'):IsValid('font', value) then
                    missingFonts[value] = true
                end
            end
        end
    end
    return result
end

local function group(profile, key)
    if key == 'quickThanks' then return profile.qualityOfLife and profile.qualityOfLife.quickThanks end
    return profile[key]
end

local function anchor(value)
    if type(value) == 'table' and type(value.point) == 'string' and anchors[value.point]
        and finite(value.x) and math.abs(value.x) <= 100000
        and finite(value.y) and math.abs(value.y) <= 100000 then
        return { point = value.point, x = value.x, y = value.y }
    end
end

local function placement(value, key)
    if key ~= 'lootRolls' then return anchor(value) end
    if type(value) ~= 'table' then return end
    local panel, badge = anchor(value.panel), anchor(value.badge)
    if panel or badge then return { panel = panel, badge = badge } end
end

local function schema()
    local result = profiles.Copy(profiles.defaults)
    result.unitFrames.showPlayer = false
    result.unitFrames.smoothBars = false
    result.party.showWhileSolo = false
    result.merchant.x, result.merchant.y = 0, 0
    return result
end

function sharing.GetLayout()
    return addon.EditMode:GetActiveLayoutName()
end

function sharing.Export()
    local layout = sharing.GetLayout()
    if not layout then return nil, 'Wait for Edit Mode to load before exporting.' end
    local width, height = UIParent:GetSize()
    local source = addon.db.profile
    local settings = portableSettings(source, schema(), nil, 1)
    if not profiles.ModuleAvailable('quickThanks') then settings.qualityOfLife = nil end
    if not profiles.ModuleAvailable('merchant') then settings.merchant = nil end
    -- Font names are portable; the destination resolves local media registrations.
    settings.bags.Font.Path = nil
    local positions = {}
    for _, entry in ipairs(placements) do
        local key, field = entry[1], entry[2]
        if profiles.ModuleAvailable(key) then
            local saved = group(source, key)[field]
            local value = saved and (saved[layout] or (key == 'tips' and saved.Default))
            local position = placement(value, key)
            if position then
                positions[key] = positions[key] or {}
                positions[key][field] = position
            end
        end
    end

    local payload = {
        name = addon.db:GetCurrentProfile(), flavor = addon.Utils.FLAVOR,
        layout = layout, width = width, height = height, scale = UIParent:GetEffectiveScale(),
        settings = settings, placements = positions,
    }
    local ok, text = pcall(function()
        return PREFIX .. LibDeflate:EncodeForPrint(LibDeflate:CompressDeflate(LibSerialize:Serialize(payload)))
    end)
    if ok and #text <= MAX_STRING then return text end
    return nil, 'This profile could not be exported as a share string.'
end

function sharing.Prepare(text, layout)
    text = strtrim(text or '')
    if #text > MAX_STRING or text:sub(1, #PREFIX) ~= PREFIX then
        return nil, 'This is not a supported CouchMode profile string.'
    end
    if not layout then return nil, 'Wait for Edit Mode to load before importing.' end

    local ok, payload = pcall(function()
        local compressed = LibDeflate:DecodeForPrint(text:sub(#PREFIX + 1))
        local serialized = compressed and LibDeflate:DecompressDeflate(compressed)
        if not serialized or #serialized > MAX_DATA then return end
        local success, decoded = LibSerialize:Deserialize(serialized)
        if success then return decoded end
    end)
    if not ok or type(payload) ~= 'table' or type(payload.settings) ~= 'table'
        or type(payload.settings.general) ~= 'table'
        or type(payload.placements) ~= 'table' or type(payload.name) ~= 'string'
        or type(payload.layout) ~= 'string' or #payload.layout > 128 or payload.layout:find('[%c|]')
        or not ({ retail = true, forever = true, classic = true })[payload.flavor]
        or not finite(payload.width) or payload.width <= 0 or payload.width > 65535
        or not finite(payload.height) or payload.height <= 0 or payload.height > 65535
        or not finite(payload.scale) or payload.scale <= 0 or payload.scale > 10 then
        return nil, 'The profile string is incomplete or damaged.'
    end

    local warnings, missingFonts = {}, {}
    local settings = portableSettings(payload.settings, schema(), missingFonts, 1)
    if settings.bags and settings.bags.Font then settings.bags.Font.Path = nil end
    if (settings.qualityOfLife or payload.placements.quickThanks) and not profiles.ModuleAvailable('quickThanks') then
        settings.qualityOfLife = nil
        warnings[#warnings + 1] = 'Skipped Quick Thanks on this client.'
    end
    if settings.merchant and not profiles.ModuleAvailable('merchant') then
        settings.merchant = nil
        warnings[#warnings + 1] = 'Skipped Merchant on this client.'
    end
    local fontNames = {}
    for font in pairs(missingFonts) do fontNames[#fontNames + 1] = font end
    table.sort(fontNames)
    if #fontNames > 0 then warnings[#warnings + 1] = 'Unavailable fonts use local fallbacks: ' .. table.concat(fontNames, ', ') end

    local data = profiles.NewSetup()
    profiles.Merge(data, settings)
    if payload.flavor ~= 'forever' and profiles.ModuleAvailable('quickThanks') then
        data.qualityOfLife.quickThanks.enabled = false
    end
    local count = 0
    for _, entry in ipairs(placements) do
        local key, field = entry[1], entry[2]
        local source = payload.placements[key]
        if source ~= nil and type(source) ~= 'table' then return nil, 'A saved position is damaged.' end
        local value = source and source[field]
        if value ~= nil and profiles.ModuleAvailable(key) then
            local position = placement(value, key)
            if not position then return nil, 'A saved position is damaged.' end
            group(data, key)[field][layout] = position
            count = count + 1
        end
    end
    data.fitProfileToScreen = true
    return {
        data = data, name = payload.name, flavor = payload.flavor, layout = layout, sourceLayout = payload.layout,
        width = payload.width, height = payload.height, scale = payload.scale, count = count, warnings = warnings,
    }
end
