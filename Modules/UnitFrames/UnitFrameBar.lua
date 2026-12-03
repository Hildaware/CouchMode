local addonName = ...
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
local StatusBarBase = addon.StatusBarBase
local Shape = addon.UnitFrameBarShape
local isSecret = addon.Utils.IsSecretValue

local Bar = {}
local BarMixin = {}

local HEALTH_FILL = {
    atlas = 'Skillbar_Fill_Flipbook_Research', columns = 2, frameHeight = 34, duration = 1.0, looping = 'BOUNCE',
    leftCropPixels = 3, rightCropPixels = 3, blendTiles = true,
}
local MANA_FILL = { atlas = 'Skillbar_Fill_Flipbook_Fishing', columns = 2, frameHeight = 34, leftCropPixels = 2 }
local POWER_FILL = { atlas = 'Skillbar_Fill_Flipbook_Blacksmithing', columns = 2, frameHeight = 34, leftCropPixels = 4 }
local FLAT_BAR_TEXTURE = 'Interface\\Buttons\\WHITE8X8'
local FILL_LOOP_DURATION = 4.0
local FILL_OVERLAY_OPACITY = 0.4
-- The blend masks feather one quarter of the tile and are balanced for this overlay opacity.
local TILE_BLEND_FRACTION = 0.25
local TILE_BLEND_TEXTURE = 'Interface\\AddOns\\CouchMode\\Modules\\UnitFrames\\Media\\UnitBarTileBlend'
local TILE_BLEND_START = TILE_BLEND_TEXTURE .. 'Start.tga'
local TILE_BLEND_MIDDLE = TILE_BLEND_TEXTURE .. 'Middle.tga'
local TILE_BLEND_END = TILE_BLEND_TEXTURE .. 'End.tga'
local TRACK_GLOW_TEXTURE = 'Interface\\AddOns\\CouchMode\\Modules\\UnitFrames\\Media\\UnitBarGlow.tga'
local TRACK_GLOW_INSET_PIXELS = 3
local TRACK_GLOW_PIXELS = 10
local TRACK_GLOW_OFFSET_PIXELS = 4
local TRACK_INNER_FEATHER_PIXELS = 5
local TRACK_EDGE = (TRACK_GLOW_PIXELS + TRACK_INNER_FEATHER_PIXELS) / 32
local TRACK_COORDS = { 0, TRACK_EDGE, 1 - TRACK_EDGE, 1 }
local TRACK_X_ANCHORS = { 'LEFT', 'LEFT', 'RIGHT', 'RIGHT' }
local TRACK_Y_ANCHORS = { 'TOP', 'TOP', 'BOTTOM', 'BOTTOM' }
local MANA_COLOR = { 0.16, 0.49, 0.88 }
local MANA_HIGHLIGHT_COLOR = { 0.66, 0.88, 1.0 }

local FILL_STYLES = { health = HEALTH_FILL, mana = MANA_FILL, power = POWER_FILL }

Bar.ScreenPixel = Shape.ScreenPixel

local function createTrack(frame, background)
    background:SetTexture(FLAT_BAR_TEXTURE)
    background:SetVertexColor(1, 1, 1, 0.2)
    background:SetSnapToPixelGrid(true)
    background:ClearAllPoints()
    background:SetAllPoints(frame)
    frame:ApplyBarMask(background)
    if frame.endShape then
        frame.endShape:AddContour(frame, 'BACKGROUND', -1, 0, 0, 0, 0)
        return
    end

    local pieces = {}
    for row = 1, 3 do
        pieces[row] = {}
        for column = 1, 3 do
            if row ~= 2 or column ~= 2 then
                local texture = frame:CreateTexture(nil, 'BACKGROUND', nil, -1)
                texture:SetTexture(TRACK_GLOW_TEXTURE)
                texture:SetTexCoord(TRACK_COORDS[column], TRACK_COORDS[column + 1], TRACK_COORDS[row], TRACK_COORDS[row + 1])
                texture:SetSnapToPixelGrid(true)
                if frame.portraitMask then texture:AddMaskTexture(frame.portraitMask) end
                pieces[row][column] = texture
            end
        end
    end

    function frame:RefreshTrack()
        local width, height = self:GetSize()
        if width <= 0 or height <= 0 then return end
        local pixel = Bar.ScreenPixel(self)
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

local function createFlipbookFill(frame, art)
    local bar = frame.bar
    local nativeFill = bar:GetStatusBarTexture()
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
    clip:Hide()

    local animation = clip:CreateAnimationGroup()
    animation:SetLooping(looping)
    local tiles = {}
    local fill = {
        tiles = tiles, animation = animation, clip = clip, reverseOnPlay = looping == 'BOUNCE',
        -- Park inside the final cell so rounding cannot wrap to the first frame.
        idleOffset = duration * (frameCount - 0.5) / frameCount,
    }
    local frameHeight = atlas.height / rows
    local frameAspect = (atlas.width / art.columns) / frameHeight

    local function layoutTiles()
        local width, height = bar:GetSize()
        if width <= 0 or height <= 0 then return end
        local artPixel = height / frameHeight
        local textureWidth = height * frameAspect
        local leftCrop = art.leftCropPixels * artPixel
        local rightCrop = (art.rightCropPixels or 0) * artPixel
        local pixel = Bar.ScreenPixel(bar)
        local tileWidth = math.floor((textureWidth - leftCrop - rightCrop) / pixel) * pixel
        if tileWidth <= 0 then return end
        local tileStep = art.blendTiles and tileWidth * (1 - TILE_BLEND_FRACTION) or tileWidth
        local tileCount = 1 + math.ceil(math.max(0, width - tileWidth) / tileStep)
        local needsTiles = tileCount > #tiles

        if needsTiles then
            animation:Stop()
            for index = #tiles + 1, tileCount do
                local tile = CreateFrame('Frame', nil, clip)
                tile:SetClipsChildren(true)
                local texture = tile:CreateTexture(nil, 'ARTWORK')
                texture:SetAtlas(art.atlas)
                texture:SetDesaturated(true)
                texture:SetAlpha(FILL_OVERLAY_OPACITY)
                texture:SetSnapToPixelGrid(false)
                texture:SetTexelSnappingBias(0)
                frame:ApplyBarMask(texture)
                if art.blendTiles then
                    local blendMask = tile:CreateMaskTexture()
                    blendMask:SetAllPoints(tile)
                    blendMask:SetSnapToPixelGrid(false)
                    blendMask:SetTexelSnappingBias(0)
                    texture:AddMaskTexture(blendMask)
                    tile.blendMask = blendMask
                end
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

        -- Crop only the repeated art. The outer clip still follows the native fill.
        for index, tile in ipairs(tiles) do
            tile:ClearAllPoints()
            tile:SetPoint('LEFT', bar, 'LEFT', (index - 1) * tileStep, 0)
            tile:SetSize(tileWidth, height)
            tile.texture:ClearAllPoints()
            tile.texture:SetPoint('LEFT', tile, 'LEFT', -leftCrop, 0)
            tile.texture:SetSize(textureWidth, height)
            if tile.blendMask and index <= tileCount then
                local blendTexture = TILE_BLEND_MIDDLE
                if tileCount == 1 then
                    blendTexture = FLAT_BAR_TEXTURE
                elseif index == 1 then
                    blendTexture = TILE_BLEND_START
                elseif index == tileCount then
                    blendTexture = TILE_BLEND_END
                end
                if tile.blendTexture ~= blendTexture then
                    tile.blendMask:SetTexture(blendTexture, 'CLAMP', 'CLAMP')
                    tile.blendTexture = blendTexture
                end
            end
            tile:SetShown(index <= tileCount)
        end

        if needsTiles then
            setFillAnimated(fill, fill.isAnimating)
        end
    end

    fill.layoutTiles = layoutTiles
    return fill
end

function Bar.GetGlowPadding(frame)
    return (TRACK_GLOW_PIXELS + TRACK_GLOW_OFFSET_PIXELS - TRACK_GLOW_INSET_PIXELS) * Bar.ScreenPixel(frame)
end

function Bar.GetHealthHeight(frame)
    local pixel = Bar.ScreenPixel(frame)
    local baseHeight = math.min(17, math.floor(14 / pixel + 0.5))
    return (baseHeight + 4) * pixel
end

function Bar.GetResourceHeight(frame)
    local pixel = Bar.ScreenPixel(frame)
    return math.max(1, math.floor(frame:GetHeight() * (13 / 18) / pixel + 0.5)) * pixel
end

function Bar.GetResourceGap(frame)
    return 3 + 3 * Bar.ScreenPixel(frame)
end

function Bar.GetResourceWidth(health, gapFromHealth)
    -- Every cap uses a 45-degree angle, so vertical distance equals horizontal inset.
    return health:GetWidth() - health:GetEndDepth() - gapFromHealth
end

function BarMixin:SetBarValue(current, maximum, smooth)
    self.bar:SetMinMaxValues(0, maximum)
    local interpolation = Enum and Enum.StatusBarInterpolation
    local mode = interpolation and (smooth and interpolation.ExponentialEaseOut or interpolation.Immediate)
    if mode then
        self.bar:SetValue(current, mode)
    else
        self.bar:SetValue(current)
    end
end

local function tintFill(fill, color)
    if not fill or fill.color == color then return end
    fill.color = color
    local r, g, b = unpack(color)
    for _, tile in ipairs(fill.tiles) do
        tile.texture:SetVertexColor(r, g, b, 1)
    end
end

function BarMixin:SetFillTint(r, g, b)
    local previous = self.fillTint
    if previous and not isSecret(previous[1]) and not isSecret(previous[2]) and not isSecret(previous[3])
        and not isSecret(r) and not isSecret(g) and not isSecret(b)
        and previous[1] == r and previous[2] == g and previous[3] == b then return end
    self.fillTint = { r, g, b }
    tintFill(self.fill, self.fillTint)
end

function BarMixin:SetBarColor(r, g, b)
    self.bar:SetStatusBarColor(r, g, b, 1)
    self:SetFillTint(r, g, b)
end

function BarMixin:SetPowerColor(r, g, b)
    self.bar:SetStatusBarColor(r, g, b, 1)
    self:SetFillTint((r + 1) / 2, (g + 1) / 2, (b + 1) / 2)
end

function BarMixin:SetManaColor()
    self.bar:SetStatusBarColor(unpack(MANA_COLOR))
    self:SetFillTint(unpack(MANA_HIGHLIGHT_COLOR))
end

function BarMixin:SetAnimated(animate)
    self.animateFill = animate
    setFillAnimated(self.fill, animate)
end

function BarMixin:PrepareFillStyle(style)
    local fill = self.fills[style]
    if fill == nil then
        fill = createFlipbookFill(self, FILL_STYLES[style]) or false
        self.fills[style] = fill
    end
    return fill
end

function BarMixin:SetFillStyle(style)
    if self.fillStyle == style then return end
    if self.fill then
        setFillAnimated(self.fill, false)
        self.fill.clip:Hide()
    end
    self.fillStyle = style

    local fill = self:PrepareFillStyle(style)
    self.fill = fill or nil
    if fill then
        if self.fillTint then tintFill(fill, self.fillTint) end
        fill.clip:Show()
        fill.layoutTiles()
        setFillAnimated(fill, self.animateFill)
    end
end

function BarMixin:RefreshArtwork()
    if self.endShape then
        self.endShape:Refresh()
    else
        self:RefreshTrack()
    end
    if self.fill then self.fill.layoutTiles() end
end

function BarMixin:SetEndShape(kind)
    self.endShape:SetKind(kind)
end

function BarMixin:GetEndDepth()
    return self.endShape and self.endShape:GetDepth() or 0
end

function BarMixin:ApplyBarMask(texture)
    if self.portraitMask then texture:AddMaskTexture(self.portraitMask) end
    if self.endShape then self.endShape:ApplyMask(texture) end
end

function BarMixin:CreateContour(outset, r, g, b)
    local contour = self:CreateOverlay()
    self.endShape:AddContour(contour, 'ARTWORK', 0, outset, r, g, b)
    contour:SetAlpha(0)
    return contour
end

function BarMixin:CreateOverlay()
    local overlay = CreateFrame('Frame', nil, self)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(self.bar:GetFrameLevel() + 3)
    overlay:EnableMouse(false)
    return overlay
end

function Bar.Create(parent, width, height, style, mask, endShape)
    local gui = StatusBarBase.CreateBarUI({ parent = parent })
    local frame = gui.frame
    Mixin(frame, BarMixin)
    frame.bar = gui.bar.bar
    frame:SetSize(width, height)
    frame.portraitMask = mask
    if endShape then frame.endShape = Shape.Create(frame, mask, endShape) end
    gui.label:Hide()
    gui.border:Hide()
    createTrack(frame, gui.bg)

    if style then
        frame.fills = {}
        frame.bar:SetStatusBarTexture(FLAT_BAR_TEXTURE)
        frame:ApplyBarMask(frame.bar:GetStatusBarTexture())
        frame:SetFillStyle(style)
        frame:HookScript('OnSizeChanged', function(self)
            if self.endShape then self.endShape:Refresh() end
            if self.fill then self.fill.layoutTiles() end
        end)
    end
    return frame
end

addon.UnitFrameBar = Bar
