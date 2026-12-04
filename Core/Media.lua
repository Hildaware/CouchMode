local addonName = ...

---@class CouchMode: AceAddon
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local LSM = LibStub('LibSharedMedia-3.0')

addon.Media = {}

local FONTS = {
    ['Accidental Presidency'] = 'Interface\\AddOns\\CouchMode\\Resources\\Fonts\\AccidentalPresidency.ttf',
    ['Bebas Neue'] = 'Interface\\AddOns\\CouchMode\\Resources\\Fonts\\BebasNeue-Regular.ttf',
    ['EB Garamond'] = 'Interface\\AddOns\\CouchMode\\Resources\\Fonts\\EBGaramond-Regular.ttf',
}

for name, path in pairs(FONTS) do
    if not LSM:IsValid(LSM.MediaType.FONT, name) then
        LSM:Register(LSM.MediaType.FONT, name, path)
    end
end

-- Bundled font used when a configured face is not registered with LibSharedMedia.
local FALLBACK_FONT = 'Interface/AddOns/CouchMode/Resources/Fonts/BebasNeue-Regular.ttf'
local INHERIT_FONT = 'inherit'
addon.Media.INHERIT_FONT = INHERIT_FONT

function addon.Media.GetGeneralFont()
    local face = addon.db and addon.db.profile.general.font
    return face ~= INHERIT_FONT and face or nil
end

local function configuredFace(face, defaultFace)
    if not face or face == INHERIT_FONT then
        return addon.Media.GetGeneralFont() or defaultFace
    end
    return face
end

--- Resolves a configured font face to a usable font path, falling back to the
--- bundled default when LibSharedMedia does not know the face.
---@param face string?
---@param defaultFace string?
---@return string
function addon.Media.ResolveFont(face, defaultFace)
    face = configuredFace(face, defaultFace)
    return LSM:Fetch(LSM.MediaType.FONT, face) or FALLBACK_FONT
end

-- Use a matching registered italic face when available. Keep the configured
-- face if a general font is active, and use the bundled italic in legacy layouts.
function addon.Media.ResolveItalicFont(face, defaultFace)
    face = configuredFace(face, defaultFace)
    if type(face) == 'string' then
        if face:lower():find('italic', 1, true) or face:lower():find('oblique', 1, true) then
            return addon.Media.ResolveFont(face)
        end
        for _, suffix in ipairs({ ' Italic', ' Oblique' }) do
            if LSM:IsValid(LSM.MediaType.FONT, face .. suffix) then
                return addon.Media.ResolveFont(face .. suffix)
            end
        end
    end
    if addon.Media.GetGeneralFont() then return addon.Media.ResolveFont(face) end
    return 'Interface\\AddOns\\CouchMode\\Resources\\Fonts\\RobotoCondensed-Italic.ttf'
end

--- Apply the general face while retaining the widget's font size and flags.
function addon.Media.ApplyGeneralFont(widget)
    local face = addon.Media.GetGeneralFont()
    if not face or not widget then return end
    local _, size, flags = widget:GetFont()
    if size and size > 0 then widget:SetFont(addon.Media.ResolveFont(face), size, flags) end
end

function addon.Media.ApplyGeneralEditBoxFont(editBox)
    addon.Media.ApplyGeneralFont(editBox)
    addon.Media.ApplyGeneralFont(editBox.Instructions)
end

function addon.Media.CreateFontString(parent, layer, template)
    local label = parent:CreateFontString(nil, layer, template)
    addon.Media.ApplyGeneralFont(label)
    return label
end

--- Returns AceConfig select values with human-readable names for both keys and labels.
---@return table<string, string>
function addon.Media.GetFontOptions()
    local fonts = {}
    for _, name in ipairs(LSM:List(LSM.MediaType.FONT)) do
        fonts[name] = name
    end
    return fonts
end

function addon.Media.GetFontOverrideOptions()
    local fonts = addon.Media.GetFontOptions()
    local general = addon.Media.GetGeneralFont()
    fonts[INHERIT_FONT] = general and ('Use General Font (%s)'):format(general) or 'Use Module Default'
    return fonts
end
