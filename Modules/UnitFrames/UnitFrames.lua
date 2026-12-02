local addonName = ...
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local unitFrames = addon:NewModule('UnitFrames', 'AceEvent-3.0')
local StatusBarBase = addon.StatusBarBase
local EditMode = addon.EditMode
local isSecret = addon.Utils.IsSecretValue
local registerEvent = addon.Utils.RegisterEventIfValid

local PLAYER_POSITION = { point = 'BOTTOMLEFT', x = 32, y = 40 }
local PLAYER_PARTY_VISIBILITY = '[group:raid] hide; [group:party] show; hide'
local TARGET_POSITION = { point = 'TOP', x = 0, y = -32 }
local PLAYER_PORTRAIT_SIZE = 68
local PLAYER_PORTRAIT_OFFSET_PIXELS = 4
local PLAYER_BAR_OVERLAP = 10
local PLAYER_HEALTH_WIDTH = 226
local PLAYER_HEALTH_TEXT_MAX_SIZE = 11
local PLAYER_NAME_SIZE = 14
local PLAYER_NAME_GAP = 4
local PLAYER_HEALTH_BASE_HEIGHT = 14
local PLAYER_HEALTH_BASE_MAX_PIXELS = 17
local PLAYER_HEALTH_EXTRA_PIXELS = 4
local PLAYER_RESOURCE_WIDTH_INSET_PIXELS = 60
local PLAYER_RESOURCE_HEIGHT_RATIO = 13 / 18
local HEALTH_FILL = {
    atlas = 'Skillbar_Fill_Flipbook_Research', columns = 2, frameHeight = 34, duration = 1.0, looping = 'BOUNCE',
    leftCropPixels = 3,
}
local MANA_FILL = { atlas = 'Skillbar_Fill_Flipbook_Fishing', columns = 2, frameHeight = 34, leftCropPixels = 2 }
local POWER_FILL = { atlas = 'Skillbar_Fill_Flipbook_Blacksmithing', columns = 2, frameHeight = 34, leftCropPixels = 4 }
local FLAT_BAR_TEXTURE = 'Interface\\Buttons\\WHITE8X8'
local FILL_LOOP_DURATION = 4.0
local FILL_OVERLAY_OPACITY = 0.4
local PORTRAIT_CUTOUT_TEXTURE = 'Interface\\AddOns\\CouchMode\\Modules\\UnitFrames\\PortraitCutout.tga'
local PORTRAIT_CUTOUT_SCALE = 128 / 120
local TRACK_GLOW_TEXTURE = 'Interface\\AddOns\\CouchMode\\Modules\\UnitFrames\\UnitBarGlow.tga'
local TRACK_GLOW_INSET_PIXELS = 3
local TRACK_GLOW_PIXELS = 10
local TRACK_GLOW_OFFSET_PIXELS = 4
local TRACK_INNER_FEATHER_PIXELS = 5
-- Alpha samples from the bar halo, ordered from its outer edge toward the bar.
local PORTRAIT_GLOW_ALPHA = { 2, 6, 10, 15, 20, 27, 36, 58, 160, 161 }
local RESOURCE_GAP_PIXELS = 3
local TRACK_EDGE = (TRACK_GLOW_PIXELS + TRACK_INNER_FEATHER_PIXELS) / 32
local TRACK_COORDS = { 0, TRACK_EDGE, 1 - TRACK_EDGE, 1 }
local TRACK_X_ANCHORS = { 'LEFT', 'LEFT', 'RIGHT', 'RIGHT' }
local TRACK_Y_ANCHORS = { 'TOP', 'TOP', 'BOTTOM', 'BOTTOM' }
local FRIENDLY_HEALTH = { 0.2, 0.8, 0.2 }
local HOSTILE_HEALTH = { 0.9, 0.23, 0.16 }
local NEUTRAL_HEALTH = { 0.95, 0.72, 0.25 }
local MANA_COLOR = { 0.16, 0.49, 0.88 }
local MANA_HIGHLIGHT_COLOR = { 0.66, 0.88, 1.0 }
local CAST_COLOR = { 0.95, 0.63, 0.16 }
local POWER_COLOR = { colorMode = 'type', barColor = { r = 0, g = 0.4, b = 1 } }

local PlayerFrameMixin = {}
local PLAYER_EVENTS = {
    PLAYER_ENTERING_WORLD = 'Refresh',
    DISPLAY_SIZE_CHANGED = 'RefreshLayout',
    UI_SCALE_CHANGED = 'RefreshLayout',
    PLAYER_REGEN_DISABLED = 'OnCombatChanged',
    PLAYER_REGEN_ENABLED = 'OnCombatChanged',
    PLAYER_LEVEL_UP = 'UpdateIdentity',
    GROUP_ROSTER_UPDATE = 'UpdateGroup',
    PARTY_LEADER_CHANGED = 'UpdateGroup',
    PLAYER_ROLES_ASSIGNED = 'UpdateGroup',
    ROLE_CHANGED_INFORM = 'UpdateGroup',
}
local PLAYER_UNIT_EVENTS = {
    UNIT_PORTRAIT_UPDATE = 'UpdatePortrait',
    UNIT_MODEL_CHANGED = 'UpdatePortrait',
    UNIT_HEALTH = 'UpdateHealth',
    UNIT_MAXHEALTH = 'UpdateHealth',
    UNIT_POWER_FREQUENT = 'UpdatePower',
    UNIT_MAXPOWER = 'UpdatePower',
    UNIT_DISPLAYPOWER = 'UpdatePower',
    UNIT_NAME_UPDATE = 'UpdateIdentity',
    UNIT_LEVEL = 'UpdateIdentity',
    UNIT_AURA = 'UpdateAuras',
    PLAYER_SPECIALIZATION_CHANGED = 'UpdateIdentity',
}
if addon.Utils.IsFlavor('forever') then
    PLAYER_EVENTS.ACTIVE_TALENT_GROUP_CHANGED = 'UpdateIdentity'
    PLAYER_EVENTS.PLAYER_TALENT_UPDATE = 'UpdateIdentity'
    PLAYER_EVENTS.TRAIT_CONFIG_UPDATED = 'UpdateIdentity'
end

local CAST_EVENTS = {
    'UNIT_SPELLCAST_START', 'UNIT_SPELLCAST_DELAYED', 'UNIT_SPELLCAST_STOP',
    'UNIT_SPELLCAST_FAILED', 'UNIT_SPELLCAST_INTERRUPTED',
    'UNIT_SPELLCAST_CHANNEL_START', 'UNIT_SPELLCAST_CHANNEL_UPDATE', 'UNIT_SPELLCAST_CHANNEL_STOP',
    'UNIT_SPELLCAST_EMPOWER_START', 'UNIT_SPELLCAST_EMPOWER_UPDATE', 'UNIT_SPELLCAST_EMPOWER_STOP',
}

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

local function screenPixel(frame)
    return PixelUtil and PixelUtil.GetPixelToUIUnitFactor
        and PixelUtil.GetPixelToUIUnitFactor() / frame:GetEffectiveScale() or 1
end

local function createTrack(frame, background, mask)
    background:SetTexture(FLAT_BAR_TEXTURE)
    background:SetVertexColor(1, 1, 1, 0.2)
    background:SetSnapToPixelGrid(true)
    background:ClearAllPoints()
    background:SetAllPoints(frame)
    if mask then background:AddMaskTexture(mask) end

    local pieces = {}
    for row = 1, 3 do
        pieces[row] = {}
        for column = 1, 3 do
            if row ~= 2 or column ~= 2 then
                local texture = frame:CreateTexture(nil, 'BACKGROUND', nil, -1)
                texture:SetTexture(TRACK_GLOW_TEXTURE)
                texture:SetTexCoord(TRACK_COORDS[column], TRACK_COORDS[column + 1], TRACK_COORDS[row], TRACK_COORDS[row + 1])
                texture:SetSnapToPixelGrid(true)
                if mask then texture:AddMaskTexture(mask) end
                pieces[row][column] = texture
            end
        end
    end

    function frame:RefreshTrack()
        local width, height = self:GetSize()
        if width <= 0 or height <= 0 then return end
        local pixel = screenPixel(self)
        local inset = math.min(TRACK_GLOW_INSET_PIXELS * pixel, width / 4, height / 4)
        local glow = TRACK_GLOW_PIXELS * pixel
        local offset = TRACK_GLOW_OFFSET_PIXELS * pixel - inset
        local haloSpan = math.min(width, height) + 2 * offset
        -- The inner fade reaches under the track while leaving room between opposite sides.
        local feather = math.min(TRACK_INNER_FEATHER_PIXELS * pixel, math.max(0, (haloSpan - pixel) / 2))
        local outerEdge, innerEdge = glow + offset, feather - offset
        local x = { -outerEdge, innerEdge, -innerEdge, outerEdge }
        local y = { outerEdge, -innerEdge, innerEdge, -outerEdge }
        for row = 1, 3 do
            for column, texture in pairs(pieces[row]) do
                texture:ClearAllPoints()
                texture:SetPoint('TOPLEFT', self, TRACK_Y_ANCHORS[row] .. TRACK_X_ANCHORS[column], x[column], y[row])
                texture:SetPoint('BOTTOMRIGHT', self, TRACK_Y_ANCHORS[row + 1] .. TRACK_X_ANCHORS[column + 1],
                    x[column + 1], y[row + 1])
            end
        end
    end
    frame:HookScript('OnSizeChanged', frame.RefreshTrack)
    frame:RefreshTrack()
end

local function createBar(parent, width, height, color, mask)
    local gui = StatusBarBase.CreateBarUI({ parent = parent })
    gui.frame:SetSize(width, height)
    gui.label:Hide()
    gui.border:Hide()
    createTrack(gui.frame, gui.bg, mask)
    if color then gui.bar:SetStatusBarColor(unpack(color)) end
    return gui.frame, gui.bar
end

local function setFillAnimated(fill, animate)
    if not fill then return end
    fill.isAnimating = animate
    if #fill.tiles == 0 then return end
    local animation = fill.animation
    if animate then
        if animation:IsPaused() or not animation:IsPlaying() then
            animation:Restart(fill.reverseOnPlay)
        end
    elseif not animation:IsPaused() then
        animation:Restart(false, fill.idleOffset)
        animation:Pause()
    end
end

local function createFlipbookFill(bar, art, color, mask)
    bar:SetStatusBarTexture(FLAT_BAR_TEXTURE)
    local nativeFill = bar:GetStatusBarTexture()
    if mask then nativeFill:AddMaskTexture(mask) end
    local atlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(art.atlas)
    if not atlas then return end
    -- Profession skill sheets have 34-pixel cells and can vary in row count.
    local rows = art.rows or math.floor(atlas.height / art.frameHeight)
    if rows < 1 then return end
    local frameCount = art.columns * rows
    local duration = art.duration or FILL_LOOP_DURATION
    local looping = art.looping or 'REPEAT'

    -- The native status bar clips the artwork, including for secret values.
    local clip = CreateFrame('Frame', nil, bar)
    clip:SetAllPoints(nativeFill)
    clip:SetClipsChildren(true)

    local animation = clip:CreateAnimationGroup()
    animation:SetLooping(looping)
    local tiles = {}
    local fill = {
        tiles = tiles, animation = animation, color = color, reverseOnPlay = looping == 'BOUNCE',
        -- Park inside the final cell so rounding cannot wrap to the first frame.
        idleOffset = duration * (frameCount - 0.5) / frameCount,
    }
    local frameHeight = atlas.height / rows
    local frameAspect = (atlas.width / art.columns) / frameHeight

    local function layoutTiles()
        local width, height = bar:GetSize()
        if width <= 0 or height <= 0 then return end
        local textureWidth = height * frameAspect
        local tileWidth = textureWidth - art.leftCropPixels * height / frameHeight
        local overlap = math.min(screenPixel(bar), tileWidth / 2)
        local tileStep = tileWidth - overlap
        local tileCount = 1 + math.ceil(math.max(0, width - tileWidth) / tileStep)
        local needsTiles = tileCount > #tiles

        if needsTiles then
            animation:Stop()
            for index = #tiles + 1, tileCount do
                local tile = CreateFrame('Frame', nil, clip)
                tile:SetClipsChildren(true)
                local texture = tile:CreateTexture(nil, 'ARTWORK')
                texture:SetPoint('RIGHT', tile, 'RIGHT')
                texture:SetAtlas(art.atlas)
                texture:SetDesaturated(true)
                texture:SetAlpha(FILL_OVERLAY_OPACITY)
                if mask then texture:AddMaskTexture(mask) end
                if fill.color then texture:SetVertexColor(unpack(fill.color)) end
                tile.texture = texture
                tiles[index] = tile

                local flipbook = animation:CreateAnimation('FlipBook')
                flipbook:SetTarget(texture)
                flipbook:SetDuration(duration)
                flipbook:SetOrder(1)
                flipbook:SetFlipBookColumns(art.columns)
                flipbook:SetFlipBookRows(rows)
                flipbook:SetFlipBookFrames(frameCount)
                flipbook:SetFlipBookFrameWidth(0)
                flipbook:SetFlipBookFrameHeight(0)
            end
        end

        -- Each tile crops its left edge; the outer clip follows the bar value.
        for index, tile in ipairs(tiles) do
            tile:ClearAllPoints()
            tile:SetPoint('LEFT', bar, 'LEFT', (index - 1) * tileStep, 0)
            tile:SetSize(tileWidth, height)
            tile.texture:SetSize(textureWidth, height)
            tile:SetShown(index <= tileCount)
        end

        if needsTiles then
            setFillAnimated(fill, fill.isAnimating)
        end
    end

    fill.layoutTiles = layoutTiles
    bar:HookScript('OnSizeChanged', layoutTiles)
    layoutTiles()
    return fill
end

local function setFlipbookTint(fill, color)
    if not fill then return end
    fill.color = color
    local r, g, b = unpack(color)
    for _, tile in ipairs(fill.tiles) do
        tile.texture:SetVertexColor(r, g, b, 1)
    end
end

local function setHealthColor(frame, color)
    frame.health:SetStatusBarColor(color[1], color[2], color[3], 1)
    setFlipbookTint(frame.healthFill, color)
end

local function createLabel(parent, size)
    local text = parent:CreateFontString(nil, 'OVERLAY', 'GameFontNormal')
    local font = GameFontNormal:GetFont()
    text:SetFont(font, size, 'OUTLINE')
    text:SetTextColor(1, 0.93, 0.8)
    text:SetWordWrap(false)
    return text
end

local function hasAtlas(atlas)
    return atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
end

local function createPortraitBadge(parent, point, size)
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

local function createPlayerIdentity(player)
    player.name = createLabel(player, PLAYER_NAME_SIZE)
    player.name:SetPoint('BOTTOMLEFT', player.healthFrame, 'TOPLEFT', PLAYER_BAR_OVERLAP + 2, PLAYER_NAME_GAP)
    player.name:SetPoint('BOTTOMRIGHT', player.healthFrame, 'TOPRIGHT', -2, PLAYER_NAME_GAP)
    player.name:SetJustifyH('LEFT')

    local badges = CreateFrame('Frame', nil, player)
    badges:SetAllPoints(player.portrait)
    badges:SetFrameLevel(player.health.bar:GetFrameLevel() + 3)

    player.levelBadge = createPortraitBadge(badges, 'BOTTOMLEFT', 21)
    local levelFace = player.levelBadge:CreateTexture(nil, 'ARTWORK')
    levelFace:SetAtlas('CircleMask')
    levelFace:SetSize(17, 17)
    levelFace:SetPoint('CENTER')
    levelFace:SetVertexColor(0.19, 0.19, 0.21)
    player.levelText = createLabel(player.levelBadge, 9)
    player.levelText:SetJustifyH('CENTER')
    player.levelText:SetJustifyV('MIDDLE')
    local pixel = screenPixel(player.levelBadge)
    player.levelText:SetPoint('CENTER', player.levelBadge, 'CENTER', pixel, -pixel)

    player.specBadge = createPortraitBadge(badges, 'TOPRIGHT', 22)
    player.specIcon = player.specBadge:CreateTexture(nil, 'ARTWORK')
    player.specIcon:SetSize(18, 18)
    player.specIcon:SetPoint('CENTER')
    local specMask = player.specBadge:CreateMaskTexture()
    specMask:SetAtlas('CircleMask')
    specMask:SetAllPoints(player.specIcon)
    player.specIcon:AddMaskTexture(specMask)

    player.roleBadge = createPortraitBadge(badges, 'BOTTOMRIGHT', 18)
    player.roleIcon = player.roleBadge:CreateTexture(nil, 'ARTWORK')
    player.roleIcon:SetSize(16, 16)
    player.roleIcon:SetPoint('CENTER')

    player.leaderIcon = badges:CreateTexture(nil, 'OVERLAY')
    player.leaderIcon:SetSize(16, 16)
    player.leaderIcon:SetPoint('TOPLEFT')
    local leaderAtlas = 'UI-HUD-UnitFrame-Player-Group-LeaderIcon'
    if hasAtlas(leaderAtlas) then
        player.leaderIcon:SetAtlas(leaderAtlas)
    else
        player.leaderIcon:SetTexture('Interface\\GroupFrame\\UI-Group-LeaderIcon')
    end
    player.leaderIcon:Hide()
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

local function openPlayerMenu(frame)
    if UnitPopup_OpenMenu then
        UnitPopup_OpenMenu('SELF', { ownerFrame = frame, unit = 'player', fromPlayerFrame = true })
    end
end

local function createPlayerFrame()
    local player = CreateFrame('Button', nil, UIParent, 'SecureUnitButtonTemplate')
    Mixin(player, PlayerFrameMixin)
    player:Hide()
    local barLeft = PLAYER_PORTRAIT_SIZE - PLAYER_BAR_OVERLAP
    player:SetSize(barLeft + PLAYER_HEALTH_WIDTH + 2, PLAYER_PORTRAIT_SIZE)
    player:SetFrameStrata('MEDIUM')
    player:EnableMouse(true)

    -- The native callback opens the player menu with the clicked button as its owner.
    local playerMenu = PlayerFrame and PlayerFrame:GetAttribute('menu-function')
    SecureUnitButton_OnLoad(player, 'player', playerMenu or openPlayerMenu)

    player.portrait = player:CreateTexture(nil, 'ARTWORK')
    player.portrait:SetSize(PLAYER_PORTRAIT_SIZE, PLAYER_PORTRAIT_SIZE)
    local mask = player:CreateMaskTexture()
    mask:SetAtlas('CircleMask')
    mask:SetAllPoints(player.portrait)
    player.portrait:AddMaskTexture(mask)

    local portraitGlow = {}
    local previousAlpha = 0
    for index, intensity in ipairs(PORTRAIT_GLOW_ALPHA) do
        local alpha = intensity / 255
        local layer = player:CreateTexture(nil, 'BACKGROUND')
        layer:SetAtlas('CircleMask')
        layer:SetPoint('CENTER', player.portrait)
        layer:SetSnapToPixelGrid(false)
        layer:SetTexelSnappingBias(0)
        -- Each circle adds only the opacity still needed after the larger circles.
        layer:SetVertexColor(0, 0, 0, (alpha - previousAlpha) / (1 - previousAlpha))
        portraitGlow[index] = layer
        previousAlpha = alpha
    end

    -- The mask's opaque right edge extends across the rest of each bar.
    local cutout = player:CreateMaskTexture()
    cutout:SetTexture(PORTRAIT_CUTOUT_TEXTURE, 'CLAMP', 'CLAMP')

    local healthFrame, health = createBar(player, PLAYER_HEALTH_WIDTH, PLAYER_HEALTH_BASE_HEIGHT, nil, cutout)
    player.healthFrame = healthFrame
    player.health = health
    player.healthFill = createFlipbookFill(health.bar, HEALTH_FILL, nil, cutout)
    setHealthColor(player, FRIENDLY_HEALTH)

    local function resourceSize()
        local pixel = screenPixel(healthFrame)
        local healthWidthPixels = math.floor(healthFrame:GetWidth() / pixel + 0.5)
        local widthPixels = math.max(1, healthWidthPixels - PLAYER_RESOURCE_WIDTH_INSET_PIXELS)
        local heightPixels = math.max(1, math.floor(healthFrame:GetHeight() * PLAYER_RESOURCE_HEIGHT_RATIO / pixel + 0.5))
        return widthPixels * pixel, heightPixels * pixel
    end

    local resourceWidth, resourceHeight = resourceSize()
    local powerFrame, power = createBar(player, resourceWidth, resourceHeight, nil, cutout)
    powerFrame:Hide()
    player.powerFrame = powerFrame
    player.power = power
    player.powerFill = createFlipbookFill(power.bar, POWER_FILL, nil, cutout)

    local manaFrame, mana = createBar(player, resourceWidth, resourceHeight, nil, cutout)
    manaFrame:Hide()
    player.manaFrame = manaFrame
    player.mana = mana
    player.manaFill = createFlipbookFill(mana.bar, MANA_FILL, MANA_HIGHLIGHT_COLOR, cutout)
    mana:SetStatusBarColor(unpack(MANA_COLOR))

    local auras = CreateFrame('Frame', nil, player)
    auras:SetAllPoints(player)
    auras:EnableMouse(false)
    auras.unit = 'player'
    addon.UnitFrame.CreateAuraRows(auras)
    addon.UnitFrame.AnchorAuraRows(auras, manaFrame)
    player.auras = auras

    local function resizeResources()
        local width, height = resourceSize()
        manaFrame:SetSize(width, height)
        powerFrame:SetSize(width, height)
    end
    player.resizeResources = resizeResources
    healthFrame:HookScript('OnSizeChanged', resizeResources)

    local centerY
    local function positionResources()
        local pixel = screenPixel(player)
        local gap = 3 + RESOURCE_GAP_PIXELS * pixel
        manaFrame:ClearAllPoints()
        manaFrame:SetPoint('TOPLEFT', healthFrame, 'BOTTOMLEFT', 0, -gap)

        local anchor = healthFrame
        local healthHeight = healthFrame:GetHeight()
        local stackHeight = healthHeight
        if manaFrame:IsShown() then
            anchor = manaFrame
            stackHeight = stackHeight + gap + manaFrame:GetHeight()
        end
        powerFrame:ClearAllPoints()
        powerFrame:SetPoint('TOPLEFT', anchor, 'BOTTOMLEFT', 0, -gap)
        if powerFrame:IsShown() then
            stackHeight = stackHeight + gap + powerFrame:GetHeight()
        end

        local trackPadding = (TRACK_GLOW_PIXELS + TRACK_GLOW_OFFSET_PIXELS - TRACK_GLOW_INSET_PIXELS) * pixel
        local portraitRadius = PLAYER_PORTRAIT_SIZE / 2
        -- Reserve space for both resource bars so visibility changes keep the portrait and button in place.
        if not InCombatLockdown() then
            local maxHalfHeight = (healthHeight + manaFrame:GetHeight() + powerFrame:GetHeight()) / 2 + gap
            local portraitOffset = PLAYER_PORTRAIT_OFFSET_PIXELS * pixel
            centerY = math.max(trackPadding + maxHalfHeight, portraitRadius)
            player.portrait:ClearAllPoints()
            player.portrait:SetPoint('LEFT', player, 'BOTTOMLEFT', -portraitOffset, centerY)
            local labelHeight = PLAYER_NAME_GAP + PLAYER_NAME_SIZE
            player:SetHeight(centerY + math.max(maxHalfHeight + labelHeight, portraitRadius))
            player:SetHitRectInsets(-portraitOffset, 0, 0, 0)
        end

        healthFrame:ClearAllPoints()
        healthFrame:SetPoint('BOTTOMLEFT', player, 'BOTTOMLEFT', barLeft, centerY + stackHeight / 2 - healthHeight)
        for index, layer in ipairs(portraitGlow) do
            local glowSize = PLAYER_PORTRAIT_SIZE + 2 * (trackPadding - index * pixel)
            layer:SetSize(glowSize, glowSize)
        end

        local cutoutSize = (PLAYER_PORTRAIT_SIZE + 2 * pixel) * PORTRAIT_CUTOUT_SCALE
        cutout:ClearAllPoints()
        cutout:SetPoint('CENTER', player, 'BOTTOMLEFT', portraitRadius, centerY)
        cutout:SetSize(cutoutSize, cutoutSize)
    end
    player.positionResources = positionResources
    healthFrame:HookScript('OnSizeChanged', positionResources)
    manaFrame:HookScript('OnSizeChanged', positionResources)
    powerFrame:HookScript('OnSizeChanged', positionResources)
    positionResources()

    local healthOverlay = CreateFrame('Frame', nil, healthFrame)
    healthOverlay:SetAllPoints()
    healthOverlay:SetFrameLevel(health.bar:GetFrameLevel() + 3)
    healthOverlay:EnableMouse(false)
    player.healthText = createLabel(healthOverlay, PLAYER_HEALTH_TEXT_MAX_SIZE)
    player.healthText:SetPoint('LEFT', healthOverlay, 'LEFT', PLAYER_BAR_OVERLAP + 4, 0)
    player.healthText:SetPoint('RIGHT', healthOverlay, 'RIGHT', -4, 0)
    player.healthText:SetJustifyH('RIGHT')
    player.healthText:Hide()
    player:HookScript('OnEnter', function() player.healthText:Show() end)
    player:HookScript('OnLeave', function() player.healthText:Hide() end)
    player:HookScript('OnHide', function() player.healthText:Hide() end)
    createPlayerIdentity(player)

    player:SetScript('OnEvent', PlayerFrameMixin.OnEvent)
    player:HookScript('OnShow', PlayerFrameMixin.OnShow)
    player:HookScript('OnHide', PlayerFrameMixin.OnHide)
    return player
end

function unitFrames:CreateUI()
    local player = createPlayerFrame()
    player:SetClampedToScreen(true)
    self.player = player

    local target = CreateFrame('Frame', nil, UIParent)
    target:SetSize(368, 65)
    target:SetFrameStrata('MEDIUM')
    target:SetClampedToScreen(true)
    target:EnableMouse(false)
    self.target = target

    target.name = createLabel(target, 22)
    target.name:SetPoint('TOPLEFT', target, 'TOPLEFT', 4, 0)
    target.name:SetPoint('TOPRIGHT', target, 'TOPRIGHT', -4, 0)
    local targetHealthFrame, targetHealth = createBar(target, 368, 13)
    targetHealthFrame:SetPoint('TOP', target, 'TOP', 0, -28)
    target.healthFrame = targetHealthFrame
    target.health = targetHealth
    target.healthFill = createFlipbookFill(targetHealth.bar, HEALTH_FILL)
    setHealthColor(target, HOSTILE_HEALTH)
    target.castFrame, target.cast = createBar(target, 152, 9, CAST_COLOR)
    target.castFrame:SetPoint('TOPLEFT', targetHealthFrame, 'BOTTOMLEFT', 58, -8)
    target.castText = createLabel(target.castFrame, 15)
    target.castText:SetPoint('LEFT', target.castFrame, 'RIGHT', 8, 0)
    target.castText:SetPoint('RIGHT', target, 'RIGHT', -4, 0)
    target.castText:SetJustifyH('LEFT')

    self.applyPlayerPosition = registerPosition(player, 'playerPositions', PLAYER_POSITION, 'CouchMode Player')
    self.applyTargetPosition = registerPosition(target, 'targetPositions', TARGET_POSITION, 'CouchMode Target')
    self.editing = EditModeManagerFrame and EditModeManagerFrame:IsEditModeActive()
    EditMode:RegisterCallback('enter', function()
        self.editing = true
        if self:IsEnabled() then self:RefreshTarget() end
    end)
    EditMode:RegisterCallback('exit', function()
        self.editing = false
        if self:IsEnabled() then self:RefreshTarget() end
    end)
end

function PlayerFrameMixin:UpdatePortrait()
    SetPortraitTexture(self.portrait, 'player')
end

function PlayerFrameMixin:UpdateIdentity(event, newLevel)
    local player = self
    local name, surname = UnitName('player')
    if addon.Utils.IsFlavor('forever') and UnitNameUnmodified then
        name, surname = UnitNameUnmodified('player')
    end
    if NameUtil and NameUtil.GetFullNameWithoutRealm and not isSecret(name) and not isSecret(surname) then
        name = NameUtil.GetFullNameWithoutRealm(name, surname)
    end
    local _, class = UnitClass('player')
    if isSecret(class) then class = nil end
    local classColor = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    player.name:SetText(name)
    if classColor then
        player.name:SetTextColor(classColor.r, classColor.g, classColor.b)
    else
        player.name:SetTextColor(1, 1, 1)
    end

    local level = newLevel
    if event ~= 'PLAYER_LEVEL_UP' then level = UnitLevel('player') end
    local showLevel = not isSecret(level) and type(level) == 'number' and level > 0
    player.levelBadge:SetShown(showLevel)
    if showLevel then player.levelText:SetFormattedText('%d', level) end

    local spec = addon.TipsUtils and addon.TipsUtils.getSpecData('player')
    local icon = spec and spec.specIcon
    local classCoords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if not isSecret(icon) and icon then
        player.specIcon:SetTexture(icon)
        player.specIcon:SetTexCoord(0, 1, 0, 1)
        player.specBadge:Show()
    elseif classCoords then
        player.specIcon:SetTexture('Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES')
        player.specIcon:SetTexCoord(unpack(classCoords))
        player.specBadge:Show()
    else
        player.specBadge:Hide()
    end
end

function PlayerFrameMixin:UpdateGroup()
    local player = self
    local isLeader = UnitIsGroupLeader and UnitIsGroupLeader('player')
    player.leaderIcon:SetShown(not isSecret(isLeader) and isLeader == true)

    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned('player')
    if isSecret(role) or (role ~= 'TANK' and role ~= 'HEALER' and role ~= 'DAMAGER') then
        player.roleBadge:Hide()
        return
    end

    local atlas = GetMicroIconForRole and GetMicroIconForRole(role)
    if hasAtlas(atlas) then
        player.roleIcon:SetAtlas(atlas)
    elseif GetTexCoordsForRoleSmallCircle then
        player.roleIcon:SetTexture('Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES')
        player.roleIcon:SetTexCoord(GetTexCoordsForRoleSmallCircle(role))
    else
        player.roleBadge:Hide()
        return
    end
    player.roleBadge:Show()
end

local function updateBarValue(bar, current, maximum)
    bar:SetMinMaxValues(0, maximum)
    bar:SetValue(current)
end

function PlayerFrameMixin:UpdateHealth()
    local current, maximum
    if self.preview then
        current, maximum = 950, 950
    else
        current, maximum = UnitHealth('player'), UnitHealthMax('player')
    end
    updateBarValue(self.health, current, maximum)
    self.healthText:SetFormattedText('%d / %d', current, maximum)
end

local function setPowerColor(player, powerType, token)
    if player.powerColorType == powerType and player.powerColorToken == token then return end
    StatusBarBase.ApplyResourceColor(player.power, POWER_COLOR, powerType, token)
    player.powerColorType, player.powerColorToken = powerType, token

    if player.powerFill then
        local r, g, b = player.power:GetStatusBarColor()
        setFlipbookTint(player.powerFill, { (r + 1) / 2, (g + 1) / 2, (b + 1) / 2 })
    end
end

function PlayerFrameMixin:UpdatePower()
    local player = self
    local manaType = Enum.PowerType.Mana
    local powerType, token = UnitPowerType('player')
    local manaMax, powerMax
    if self.preview then
        manaMax, powerMax = 100, 100
        if not powerType or powerType == manaType then
            powerType, token = Enum.PowerType.Energy, 'ENERGY'
        end
    else
        manaMax, powerMax = UnitPowerMax('player', manaType), 0
        if powerType and powerType ~= manaType then
            powerMax = UnitPowerMax('player', powerType)
        end
    end

    local showMana = isSecret(manaMax) or manaMax > 0
    local showPower = isSecret(powerMax) or powerMax > 0
    local visibilityChanged = player.manaFrame:IsShown() ~= showMana or player.powerFrame:IsShown() ~= showPower
    player.manaFrame:SetShown(showMana)
    player.powerFrame:SetShown(showPower)

    if showMana then
        local current = self.preview and 76 or UnitPower('player', manaType)
        updateBarValue(player.mana, current, manaMax)
    end
    if showPower then
        local current = self.preview and 58 or UnitPower('player', powerType)
        setPowerColor(player, powerType, token)
        updateBarValue(player.power, current, powerMax)
    end
    if visibilityChanged then
        player.positionResources()
        self:UpdateAnimations()
    end
end

function PlayerFrameMixin:UpdateAuras()
    addon.UnitFrame.UpdateAuraRows(self.auras)
end

function unitFrames:UpdateTargetHealth(_, unit)
    if isSecret(unit) or (unit and unit ~= 'target') or self.preview or not UnitExists('target') then return end
    self.target.health:SetMinMaxValues(0, UnitHealthMax('target'))
    self.target.health:SetValue(UnitHealth('target'))
end

function unitFrames:UpdateTargetIdentity(_, unit)
    if isSecret(unit) or (unit and unit ~= 'target') or self.preview or not UnitExists('target') then return end
    local name, level = UnitName('target'), UnitLevel('target')
    if type(name) ~= 'string' then name = UNKNOWNOBJECT end
    if not isSecret(level) and level and level > 0 then
        self.target.name:SetFormattedText('%s  %d', name, level)
    else
        self.target.name:SetText(name)
    end
end

function unitFrames:UpdateTargetReaction(_, unit)
    if self.preview then return end
    if isSecret(unit) or (unit and unit ~= 'player' and unit ~= 'target') or not UnitExists('target') then return end
    local reaction = UnitReaction('target', 'player')
    local color = HOSTILE_HEALTH
    if not isSecret(reaction) and reaction then
        if reaction > 4 then
            color = FRIENDLY_HEALTH
        elseif reaction == 4 then
            color = NEUTRAL_HEALTH
        end
    end
    setHealthColor(self.target, color)
end

-- Query the active cast after each spell event so a late event for an older
-- spell cannot clear a new cast. Retail timing can be restricted in combat.
local function readTargetCast()
    local name, _, _, startMS, endMS = UnitCastingInfo('target')
    if type(name) == 'string' then
        return name, startMS, endMS, false, UnitCastingDuration
    end
    local channelName, _, _, channelStartMS, channelEndMS, _, _, _, empowered = UnitChannelInfo('target')
    if type(channelName) ~= 'string' then return end
    if empowered == true and UnitEmpoweredChannelDuration then
        return channelName, channelStartMS, channelEndMS, false, UnitEmpoweredChannelDuration
    end
    return channelName, channelStartMS, channelEndMS, empowered ~= true, UnitChannelDuration
end

function unitFrames:HideCast()
    self.target.castFrame:Hide()
    self.target.castFrame:SetScript('OnUpdate', nil)
end

function unitFrames:UpdateCast(_, unit)
    if isSecret(unit) or (unit and unit ~= 'target') then return end
    self:HideCast()
    if self.preview or not UnitExists('target') then return end
    local ok, name, startMS, endMS, channel, durationAPI = pcall(readTargetCast)
    if not ok or type(name) ~= 'string' then return end

    local target = self.target
    local direction = Enum and Enum.StatusBarTimerDirection
    local timed = false
    if target.cast.SetTimerDuration and direction and durationAPI then
        local durationOK, duration = pcall(durationAPI, 'target')
        if durationOK and not isSecret(duration) and duration then
            timed = pcall(target.cast.SetTimerDuration, target.cast, duration, nil,
                channel and direction.RemainingTime or direction.ElapsedTime)
        end
    end

    -- Older clients can supply public timestamps without a duration object.
    if not timed then
        if isSecret(startMS) or isSecret(endMS) or not startMS or not endMS then return end
        local startTime, endTime = startMS / 1000, endMS / 1000
        local duration = endTime - startTime
        local now = GetTime()
        if duration <= 0 or now >= endTime then return end
        target.cast:SetMinMaxValues(0, duration)
        target.cast:SetValue(channel and endTime - now or now - startTime)
        target.castFrame:SetScript('OnUpdate', function()
            local now = GetTime()
            if now >= endTime then
                self:HideCast()
            else
                target.cast:SetValue(channel and endTime - now or now - startTime)
            end
        end)
    end

    target.castText:SetText(name)
    target.castFrame:Show()
end

function unitFrames:RefreshTarget()
    local enabled = db().enabled
    local hasTarget = enabled and not self.preview and UnitExists('target')
    self.target:SetShown(enabled and (hasTarget or self.editing == true or self.preview == true))
    if not enabled then
        self:HideCast()
        self:UpdateTargetAnimation()
        return
    end
    self:UpdateCast()
    if hasTarget then
        self:UpdateTargetIdentity()
        self:UpdateTargetReaction()
        self:UpdateTargetHealth()
    elseif self.editing or self.preview then
        self.target.name:SetText(TARGET)
        setHealthColor(self.target, HOSTILE_HEALTH)
        self.target.health:SetMinMaxValues(0, 100)
        self.target.health:SetValue(63)
    end
    self:UpdateTargetAnimation()
end

function PlayerFrameMixin:UpdateAnimations()
    local animate = (InCombatLockdown() or self.preview) and self:IsVisible()
    setFillAnimated(self.healthFill, animate)
    setFillAnimated(self.manaFill, animate and self.manaFrame:IsShown())
    setFillAnimated(self.powerFill, animate and self.powerFrame:IsShown())
end

function PlayerFrameMixin:OnCombatChanged(event)
    if event == 'PLAYER_REGEN_ENABLED' then self.positionResources() end
    self:UpdateAnimations()
end

function PlayerFrameMixin:SetPreview(preview)
    if self.preview == preview then return end
    self.preview = preview
    if self:IsVisible() then
        self:UpdateHealth()
        self:UpdatePower()
        self:UpdateAnimations()
    end
end

function PlayerFrameMixin:RefreshLayout()
    local player = self
    local pixel = screenPixel(player.healthFrame)
    local baseHeightPixels = math.min(PLAYER_HEALTH_BASE_MAX_PIXELS, math.floor(PLAYER_HEALTH_BASE_HEIGHT / pixel + 0.5))
    local healthHeight = (baseHeightPixels + PLAYER_HEALTH_EXTRA_PIXELS) * pixel
    player.healthFrame:SetHeight(healthHeight)
    local font, _, flags = player.healthText:GetFont()
    local textSize = math.min(PLAYER_HEALTH_TEXT_MAX_SIZE, math.max(1, math.floor(healthHeight - 2 * pixel)))
    player.healthText:SetFont(font, textSize, flags)
    player.resizeResources()
    player.positionResources()

    for _, frame in ipairs({ player.healthFrame, player.manaFrame, player.powerFrame }) do
        frame:RefreshTrack()
    end
    for _, fill in pairs({ player.healthFill, player.manaFill, player.powerFill }) do
        fill.layoutTiles()
    end
end

function PlayerFrameMixin:Refresh()
    self:RefreshLayout()
    self:UpdatePortrait()
    self:UpdateIdentity()
    self:UpdateGroup()
    self:UpdateHealth()
    self:UpdatePower()
    self:UpdateAuras()
    self:UpdateAnimations()
end

function PlayerFrameMixin:OnShow()
    for event in pairs(PLAYER_EVENTS) do registerEvent(self, event) end
    for event in pairs(PLAYER_UNIT_EVENTS) do registerEvent(self, event) end
    self:Refresh()
end

function PlayerFrameMixin:OnHide()
    self:UnregisterAllEvents()
    addon.UnitFrame.ClearAuraRows(self.auras)
    self:UpdateAnimations()
end

function PlayerFrameMixin:OnEvent(event, unit)
    local method = PLAYER_UNIT_EVENTS[event]
    if method and (isSecret(unit) or unit ~= 'player') then return end
    method = method or PLAYER_EVENTS[event]
    if method then self[method](self, event, unit) end
end

function unitFrames:UpdateTargetAnimation()
    local animate = (InCombatLockdown() or self.preview) and self.target:IsShown()
    setFillAnimated(self.target.healthFill, animate)
end

function unitFrames:ToggleHealthPreview()
    self.preview = not self.preview
    self.player:SetPreview(self.preview)
    self:RefreshTarget()
end

function unitFrames:RefreshTargetLayout()
    local target = self.target
    target.healthFrame:RefreshTrack()
    target.castFrame:RefreshTrack()
    if target.healthFill then target.healthFill.layoutTiles() end
end

function unitFrames:Refresh()
    self:RefreshTargetLayout()
    self:RefreshTarget()
end

function unitFrames:ApplyPlayerVisibility()
    local enabled = self:IsEnabled()
    local rule = enabled and not self:GetShowPlayer() and PLAYER_PARTY_VISIBILITY or nil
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
    self:ApplyProtectedState()
end

function unitFrames:OnDisable()
    self:UnregisterAllEvents()
    self.preview = false
    if self.player then self.player:SetPreview(false) end
    self:ApplyProtectedState()
end

function unitFrames:ApplyProtectedState()
    if InCombatLockdown() then
        registerEvent(pendingProtectedState, 'PLAYER_REGEN_ENABLED')
        return
    end
    if not self:IsEnabled() then
        if self.player then
            self:HideCast()
            self:ApplyPlayerVisibility()
            self.target:Hide()
            self:UpdateTargetAnimation()
        end
        return
    end

    if not self.player then self:CreateUI() end
    if db().enabled then
        self:RegisterTargetEvents()
    else
        self:UnregisterAllEvents()
    end
    local layoutName = EditMode:GetActiveLayoutName()
    self.applyPlayerPosition(layoutName)
    self.applyTargetPosition(layoutName)
    self:ApplyPlayerVisibility()
    self:Refresh()
end

function unitFrames:RegisterTargetEvents()
    registerEvent(self, 'PLAYER_ENTERING_WORLD', 'Refresh')
    registerEvent(self, 'DISPLAY_SIZE_CHANGED', 'RefreshTargetLayout')
    registerEvent(self, 'UI_SCALE_CHANGED', 'RefreshTargetLayout')
    registerEvent(self, 'PLAYER_TARGET_CHANGED', 'RefreshTarget')
    registerEvent(self, 'PLAYER_REGEN_DISABLED', 'UpdateTargetAnimation')
    registerEvent(self, 'PLAYER_REGEN_ENABLED', 'UpdateTargetAnimation')
    registerEvent(self, 'UNIT_HEALTH', 'UpdateTargetHealth')
    registerEvent(self, 'UNIT_MAXHEALTH', 'UpdateTargetHealth')
    registerEvent(self, 'UNIT_NAME_UPDATE', 'UpdateTargetIdentity')
    registerEvent(self, 'UNIT_LEVEL', 'UpdateTargetIdentity')
    registerEvent(self, 'UNIT_FACTION', 'UpdateTargetReaction')
    for _, event in ipairs(CAST_EVENTS) do
        registerEvent(self, event, 'UpdateCast')
    end
end

function unitFrames:GetDefaults()
    return { unitFrames = { enabled = false, playerPositions = {}, targetPositions = {} } }
end

function unitFrames:GetOptions()
    local partyKey, partyOptions = addon:GetModule('Party'):GetOptions()
    return 'unitFrames', {
        name = 'Unit Frames', type = 'group', order = 3, childGroups = 'tab',
        args = {
            player = {
                name = 'Player', type = 'group', order = 1,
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
                },
            },
            general = {
                name = 'General', type = 'group', order = 2,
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
                    preview = {
                        name = function() return unitFrames.preview and 'Stop Health Bar Preview' or 'Preview Health Bars' end,
                        type = 'execute', order = 2,
                        desc = 'Show sample health, mana, and power values and play the bar animations.',
                        disabled = function()
                            return not (unitFrames:IsEnabled() and unitFrames.player
                                and (unitFrames.preview or db().enabled or unitFrames.player:IsVisible()))
                        end,
                        func = function() unitFrames:ToggleHealthPreview() end,
                    },
                },
            },
            [partyKey] = partyOptions,
        },
    }
end

unitFrames:Enable()
