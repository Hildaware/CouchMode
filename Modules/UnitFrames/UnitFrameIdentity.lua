local addonName = ...
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local Bar = addon.UnitFrameBar
local isSecret = addon.Utils.IsSecretValue

local CUTOUT_TEXTURE = 'Interface\\AddOns\\CouchMode\\Modules\\UnitFrames\\Media\\PortraitCutout.tga'
local CUTOUT_SCALE = 128 / 120
local CLASS_TEXTURE = 'Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES'
local CLASSIFICATION_ATLASES = {
    elite = 'nameplates-icon-elite-gold',
    worldboss = 'nameplates-icon-elite-gold',
    rare = 'nameplates-icon-rareelite',
    rareelite = 'nameplates-icon-rareelite',
}
-- Alpha samples from the bar halo, ordered from its outer edge toward the bar.
local GLOW_ALPHA = { 2, 6, 10, 15, 20, 27, 36, 58, 160, 161 }

local Identity = { PortraitSize = 68, BarOverlap = 10, NameSize = 14, NameGap = 4 }
local Portrait = {}

function Identity.CreateLabel(parent, size)
    local text = parent:CreateFontString(nil, 'OVERLAY', 'GameFontNormal')
    local general = addon.Media.GetGeneralFont()
    local font = general and addon.Media.ResolveFont(general) or GameFontNormal:GetFont()
    text:SetFont(font, size, 'OUTLINE')
    text:SetTextColor(1, 0.93, 0.8)
    text:SetWordWrap(false)
    return text
end

function Identity.FitBarLabel(label, bar, maxSize)
    local font, _, flags = label:GetFont()
    local size = math.floor(bar:GetHeight() - 2 * Bar.ScreenPixel(bar))
    label:SetFont(font, math.min(maxSize, math.max(1, size)), flags)
    local overlay = label:GetParent()
    label:ClearAllPoints()
    label:SetPoint('LEFT', overlay, 'LEFT', Identity.BarOverlap + 4, 0)
    label:SetPoint('RIGHT', overlay, 'RIGHT', -bar:GetEndDepth() - 4, 0)
end

function Identity.ApplyNameFont(label, baseSize)
    local settings = addon.db.profile.unitFrames
    local face = settings.nameFont
    if face == addon.Media.INHERIT_FONT then face = addon.Media.GetGeneralFont() end
    local font = face and face ~= 'default' and addon.Media.ResolveFont(face) or GameFontNormal:GetFont()
    local size = math.floor((baseSize or Identity.NameSize) * settings.nameFontScale + 0.5)
    label:SetFont(font, size, 'OUTLINE')
    return size
end

function Identity.CreateName(parent, bar)
    local name = Identity.CreateLabel(parent, Identity.NameSize)
    Identity.ApplyNameFont(name)
    name:SetPoint('BOTTOMLEFT', bar, 'TOPLEFT', Identity.BarOverlap + 2, Identity.NameGap)
    name:SetPoint('BOTTOMRIGHT', bar, 'TOPRIGHT', -2, Identity.NameGap)
    name:SetJustifyH('LEFT')
    return name
end

function Identity.SetName(label, name, class)
    local color = not isSecret(class) and class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    label:SetText(name)
    label:SetTextColor(color and color.r or 1, color and color.g or 1, color and color.b or 1)
end

function Identity.GetUnitName(unit)
    local getName = addon.Utils.IsFlavor('forever') and UnitNameUnmodified or UnitName
    local name, surname = getName(unit)
    if NameUtil and NameUtil.GetFullNameWithoutRealm and not isSecret(name) and not isSecret(surname) then
        name = NameUtil.GetFullNameWithoutRealm(name, surname)
    end
    return name
end

local function hasAtlas(atlas)
    return atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
end

function Identity.SetClassificationIcon(icon, classification)
    local atlas = not isSecret(classification) and CLASSIFICATION_ATLASES[classification]
    local shown = not not hasAtlas(atlas)
    if shown and icon:GetAtlas() ~= atlas then icon:SetAtlas(atlas) end
    icon:SetShown(shown)
end

local function createBadge(parent, point, size)
    local badge = CreateFrame('Frame', nil, parent)
    badge:SetPoint(point, parent, point)
    badge:SetSize(size, size)
    local background = badge:CreateTexture(nil, 'BACKGROUND')
    background:SetAtlas('CircleMask')
    background:SetAllPoints()
    background:SetVertexColor(0.08, 0.08, 0.09, 0.95)
    badge:Hide()
    return badge
end

local function setBadgeLevel(badge, level, color)
    local show = not isSecret(level) and type(level) == 'number' and level > 0
    badge:SetShown(show)
    if show then
        badge.text:SetFormattedText('%d', level)
        if color then badge.text:SetTextColor(color.r, color.g, color.b) end
    end
end

function Identity.CreateLevelBadge(parent, point)
    local badge = createBadge(parent, point, 21)
    local face = badge:CreateTexture(nil, 'ARTWORK')
    face:SetAtlas('CircleMask')
    face:SetSize(17, 17)
    face:SetPoint('CENTER')
    face:SetVertexColor(0.19, 0.19, 0.21)

    local text = Identity.CreateLabel(badge, 9)
    text:SetJustifyH('CENTER')
    text:SetJustifyV('MIDDLE')
    local pixel = Bar.ScreenPixel(badge)
    text:SetPoint('CENTER', badge, 'CENTER', pixel, -pixel)
    badge.text = text
    badge.SetLevel = setBadgeLevel
    return badge
end

local function setBadgeMarker(badge, index)
    local show = SetRaidTargetIconTexture and type(index) == 'number'
        and (isSecret(index) or (index >= 1 and index <= 8))
    if show then SetRaidTargetIconTexture(badge.icon, index) end
    badge:SetShown(not not show)
end

function Identity.CreateRaidMarkerBadge(parent, point)
    local badge = CreateFrame('Frame', nil, parent)
    badge:SetSize(16, 16)
    badge:SetPoint(point, parent, point)
    badge:Hide()
    local icon = badge:CreateTexture(nil, 'ARTWORK')
    icon:SetTexture('Interface\\TargetingFrame\\UI-RaidTargetingIcons')
    icon:SetAllPoints()
    badge.icon = icon
    badge.SetMarker = setBadgeMarker
    return badge
end

function Portrait:SetLevel(level)
    self.levelBadge:SetLevel(level)
end

function Portrait:SetSpec(icon, class)
    local coords = not isSecret(class) and class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if not isSecret(icon) and icon then
        self.specIcon:SetTexture(icon)
        self.specIcon:SetTexCoord(0, 1, 0, 1)
    elseif coords then
        self.specIcon:SetTexture(CLASS_TEXTURE)
        self.specIcon:SetTexCoord(unpack(coords))
    else
        self.specBadge:Hide()
        return
    end
    self.specBadge:Show()
end

function Portrait:SetLeader(leader)
    self.leaderIcon:SetShown(not isSecret(leader) and leader == true)
end

function Portrait:SetRole(role)
    if isSecret(role) or (role ~= 'TANK' and role ~= 'HEALER' and role ~= 'DAMAGER') then
        self.roleBadge:Hide()
        return
    end

    local atlas = GetMicroIconForRole and GetMicroIconForRole(role)
    if hasAtlas(atlas) then
        self.roleIcon:SetAtlas(atlas)
    elseif GetTexCoordsForRoleSmallCircle then
        self.roleIcon:SetTexture('Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES')
        self.roleIcon:SetTexCoord(GetTexCoordsForRoleSmallCircle(role))
    else
        self.roleBadge:Hide()
        return
    end
    self.roleBadge:Show()
end

function Portrait:RefreshArtwork(frame, cutoutOffset)
    local pixel = Bar.ScreenPixel(frame)
    local padding = Bar.GetGlowPadding(frame)
    for index, layer in ipairs(self.glow) do
        local size = self.size + 2 * (padding - index * pixel)
        layer:SetSize(size, size)
    end
    local cutoutSize = (self.size + 2 * pixel) * CUTOUT_SCALE
    self.cutout:ClearAllPoints()
    self.cutout:SetPoint('CENTER', self.texture, 'CENTER', cutoutOffset or 0, 0)
    self.cutout:SetSize(cutoutSize, cutoutSize)
end

function Identity.CreatePortrait(parent, size)
    local portrait = CreateFromMixins(Portrait)
    portrait.size = size
    portrait.texture = parent:CreateTexture(nil, 'ARTWORK')
    portrait.texture:SetSize(size, size)
    local mask = parent:CreateMaskTexture()
    mask:SetAtlas('CircleMask')
    mask:SetAllPoints(portrait.texture)
    portrait.texture:AddMaskTexture(mask)

    portrait.glow = {}
    local previousAlpha = 0
    for index, intensity in ipairs(GLOW_ALPHA) do
        local alpha = intensity / 255
        local layer = parent:CreateTexture(nil, 'BACKGROUND')
        layer:SetAtlas('CircleMask')
        layer:SetPoint('CENTER', portrait.texture)
        layer:SetSnapToPixelGrid(false)
        layer:SetTexelSnappingBias(0)
        -- Each circle adds only the opacity still needed after the larger circles.
        layer:SetVertexColor(0, 0, 0, (alpha - previousAlpha) / (1 - previousAlpha))
        portrait.glow[index] = layer
        previousAlpha = alpha
    end

    -- The mask's opaque right edge extends across the rest of each bar.
    portrait.cutout = parent:CreateMaskTexture()
    portrait.cutout:SetTexture(CUTOUT_TEXTURE, 'CLAMP', 'CLAMP')

    local badges = CreateFrame('Frame', nil, parent)
    badges:SetAllPoints(portrait.texture)
    badges:EnableMouse(false)
    portrait.badges = badges

    portrait.levelBadge = Identity.CreateLevelBadge(badges, 'BOTTOMLEFT')

    portrait.specBadge = createBadge(badges, 'TOPRIGHT', 22)
    portrait.specIcon = portrait.specBadge:CreateTexture(nil, 'ARTWORK')
    portrait.specIcon:SetSize(18, 18)
    portrait.specIcon:SetPoint('CENTER')
    local specMask = portrait.specBadge:CreateMaskTexture()
    specMask:SetAtlas('CircleMask')
    specMask:SetAllPoints(portrait.specIcon)
    portrait.specIcon:AddMaskTexture(specMask)

    portrait.roleBadge = createBadge(badges, 'BOTTOMRIGHT', 18)
    portrait.roleIcon = portrait.roleBadge:CreateTexture(nil, 'ARTWORK')
    portrait.roleIcon:SetSize(16, 16)
    portrait.roleIcon:SetPoint('CENTER')

    portrait.leaderIcon = badges:CreateTexture(nil, 'OVERLAY')
    portrait.leaderIcon:SetSize(16, 16)
    portrait.leaderIcon:SetPoint('TOPLEFT')
    local leaderAtlas = 'UI-HUD-UnitFrame-Player-Group-LeaderIcon'
    if hasAtlas(leaderAtlas) then
        portrait.leaderIcon:SetAtlas(leaderAtlas)
    else
        portrait.leaderIcon:SetTexture('Interface\\GroupFrame\\UI-Group-LeaderIcon')
    end
    portrait.leaderIcon:Hide()
    return portrait
end

addon.UnitFrameIdentity = Identity
