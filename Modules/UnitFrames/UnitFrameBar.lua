local addonName = ...
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)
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
local STATIC_FILL_OVERLAY_OPACITY = 0.14
local STATIC_FILL_TEXTURE_SCALE = 0.8
-- The blend masks feather one quarter of the tile and are balanced for this overlay opacity.
local TILE_BLEND_FRACTION = 0.25
local TILE_BLEND_TEXTURE = 'Interface\\AddOns\\CouchMode\\Modules\\UnitFrames\\Media\\UnitBarTileBlend'
local TILE_BLEND_START = TILE_BLEND_TEXTURE .. 'Start.tga'
local TILE_BLEND_MIDDLE = TILE_BLEND_TEXTURE .. 'Middle.tga'
local TILE_BLEND_END = TILE_BLEND_TEXTURE .. 'End.tga'
local GLOW_PADDING_PIXELS = 11
local MANA_COLOR = { 0.16, 0.49, 0.88 }
local MANA_HIGHLIGHT_COLOR = { 0.66, 0.88, 1.0 }
local SPARK_WIDTH_PIXELS = 4
local SPARK_FADE = CreateColor(1, 1, 1, 0)
local SPARK_EDGE = CreateColor(1, 1, 1, 1)

local FILL_STYLES = { health = HEALTH_FILL, mana = MANA_FILL, power = POWER_FILL }

Bar.ScreenPixel = Shape.ScreenPixel

local function createTrack(frame)
    local background = frame:CreateTexture(nil, 'BACKGROUND')
    background:SetTexture(FLAT_BAR_TEXTURE)
    background:SetVertexColor(1, 1, 1, 0.2)
    background:SetSnapToPixelGrid(true)
    background:SetAllPoints(frame)
    frame:ApplyBarMask(background)
    frame.endShape:AddContour(frame, 'BACKGROUND', -1, 0, 0, 0, 0)
end

local function createFillSpark(frame, nativeFill)
    -- Clip the spark to the native fill so even tiny or secret values stay inside it.
    local clip = CreateFrame('Frame', nil, frame.bar)
    clip:SetAllPoints(nativeFill)
    clip:SetClipsChildren(true)
    clip:EnableMouse(false)
    -- Draw above the flipbook tiles and the health prediction bars.
    clip:SetFrameLevel(frame.bar:GetFrameLevel() + 2)

    local edge = CreateFrame('Frame', nil, clip)
    edge:SetAllPoints(clip)
    edge:EnableMouse(false)
    edge:SetAlpha(0)
    local spark = edge:CreateTexture(nil, 'OVERLAY')
    spark:SetPoint('TOPRIGHT', edge, 'TOPRIGHT')
    spark:SetPoint('BOTTOMRIGHT', edge, 'BOTTOMRIGHT')
    spark:SetTexture(FLAT_BAR_TEXTURE)
    spark:SetBlendMode('ADD')
    spark:SetGradient('HORIZONTAL', SPARK_FADE, SPARK_EDGE)
    spark:SetSnapToPixelGrid(false)
    spark:SetTexelSnappingBias(0)
    frame:ApplyBarMask(spark)
    return spark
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

local function createFlipbookFill(layoutFrame, bar, art, static)
    local nativeFill = bar:GetStatusBarTexture()
    local atlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(art.atlas)
    if not atlas then return end
    -- Profession skill sheets have 34-pixel cells and can vary in row count.
    local rows = math.floor(atlas.height / art.frameHeight)
    if rows < 1 then return end
    local textureSource, cellLeft, cellTop
    if static then
        textureSource = atlas.file or atlas.filename
        if not textureSource then return end
        -- Use the last cell, which is also the resting frame on unit bars.
        cellLeft = atlas.rightTexCoord - (atlas.rightTexCoord - atlas.leftTexCoord) / art.columns
        cellTop = atlas.bottomTexCoord - (atlas.bottomTexCoord - atlas.topTexCoord) / rows
    end
    local frameCount = art.columns * rows
    local duration = art.duration or FILL_LOOP_DURATION
    local looping = art.looping or 'REPEAT'

    -- The native status bar clips the artwork, including for secret values.
    local clip = CreateFrame('Frame', nil, bar)
    clip:SetAllPoints(nativeFill)
    clip:SetClipsChildren(true)
    clip:Hide()

    local animation
    if not static then
        animation = clip:CreateAnimationGroup()
        animation:SetLooping(looping)
    end
    local tiles = {}
    local fill = {
        tiles = tiles, animation = animation, clip = clip, reverseOnPlay = looping == 'BOUNCE',
        -- Park inside the final cell so rounding cannot wrap to the first frame.
        idleOffset = duration * (frameCount - 0.5) / frameCount,
    }
    local frameHeight = atlas.height / rows
    local frameAspect = (atlas.width / art.columns) / frameHeight
    local layoutWidth, layoutHeight, layoutPixel

    local function layoutTiles()
        -- The status bar can inherit secret geometry from its fill. Tile against the outer frame.
        local width, height = layoutFrame:GetSize()
        if isSecret(width) or isSecret(height) then return end
        if width <= 0 or height <= 0 then return end
        local pixel = not static and Bar.ScreenPixel(layoutFrame)
        if width == layoutWidth and height == layoutHeight and pixel == layoutPixel then return end
        local textureHeight = static and height * STATIC_FILL_TEXTURE_SCALE or height
        local artPixel = textureHeight / frameHeight
        local textureWidth = textureHeight * frameAspect
        local leftCrop = art.leftCropPixels * artPixel
        local rightCrop = (art.rightCropPixels or 0) * artPixel
        local tileWidth = textureWidth - leftCrop - rightCrop
        if pixel then tileWidth = math.floor(tileWidth / pixel) * pixel end
        if tileWidth <= 0 then return end
        local tileStep = art.blendTiles and tileWidth * (1 - TILE_BLEND_FRACTION) or tileWidth
        local tileCount = 1 + math.ceil(math.max(0, width - tileWidth) / tileStep)
        local needsTiles = tileCount > #tiles

        if needsTiles then
            if animation then animation:Stop() end
            for index = #tiles + 1, tileCount do
                local tile = CreateFrame('Frame', nil, clip)
                tile:SetClipsChildren(true)
                local texture = tile:CreateTexture(nil, 'ARTWORK')
                if static then
                    texture:SetTexture(textureSource)
                    texture:SetTexCoord(cellLeft, atlas.rightTexCoord, cellTop, atlas.bottomTexCoord)
                else
                    texture:SetAtlas(art.atlas)
                end
                texture:SetDesaturated(true)
                texture:SetAlpha(static and STATIC_FILL_OVERLAY_OPACITY or FILL_OVERLAY_OPACITY)
                texture:SetSnapToPixelGrid(false)
                texture:SetTexelSnappingBias(0)
                if not static then layoutFrame:ApplyBarMask(texture) end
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

                if animation then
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
        end

        -- Crop only the repeated art. The outer clip still follows the native fill.
        for index, tile in ipairs(tiles) do
            tile:ClearAllPoints()
            tile:SetPoint('LEFT', layoutFrame, 'LEFT', (index - 1) * tileStep, 0)
            tile:SetSize(tileWidth, textureHeight)
            tile.texture:ClearAllPoints()
            tile.texture:SetPoint('LEFT', tile, 'LEFT', -leftCrop, 0)
            tile.texture:SetSize(textureWidth, textureHeight)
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

        if needsTiles and animation then
            setFillAnimated(fill, fill.isAnimating)
        end
        layoutWidth, layoutHeight, layoutPixel = width, height, pixel
    end

    fill.layoutTiles = layoutTiles
    return fill
end

function Bar.GetGlowPadding(frame)
    return GLOW_PADDING_PIXELS * Bar.ScreenPixel(frame)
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

local notFullCurve

local function sparkVisibility(style, current, maximum, unit, powerType)
    if not isSecret(current) and not isSecret(maximum) then
        return current > 0 and current < maximum and 1 or 0
    end
    if not unit or not (C_CurveUtil and C_CurveUtil.CreateCurve and Enum and Enum.LuaCurveType) then return 0 end
    if not notFullCurve then
        -- Allow a float rounding step at the full endpoint, as for player frame fading.
        notFullCurve = addon.StatusBarBase.BuildVisibilityCurve(100 * (1 - 2 ^ -24))
    end
    if style == 'health' then
        if not UnitHealthPercent then return 0 end
        return UnitHealthPercent(unit, true, notFullCurve)
    end
    if not UnitPowerPercent then return 0 end
    if isSecret(powerType) then powerType = nil end
    return UnitPowerPercent(unit, powerType, false, notFullCurve)
end

function Bar.GetSmoothUpdates()
    local profile = addon.db.profile
    local settings = profile.unitFrames
    if settings.smoothBars == nil then
        local previous = profile.party.smoothBars
        if previous ~= nil then
            settings.smoothBars = previous
            profile.party.smoothBars = nil
        end
    end
    return settings.smoothBars ~= false
end

function BarMixin:SetBarValue(current, maximum, unit, powerType, immediate)
    local restricted = isSecret(maximum)
    if restricted or maximum ~= self.publicMaximum then
        self.bar:SetMinMaxValues(0, maximum)
        if restricted then self.publicMaximum = nil else self.publicMaximum = maximum end
    end
    local interpolation = Enum and Enum.StatusBarInterpolation
    local smooth = unit and not immediate and Bar.GetSmoothUpdates()
    local mode = interpolation and (smooth and interpolation.ExponentialEaseOut or interpolation.Immediate)
    if mode then
        self.bar:SetValue(current, mode)
    else
        self.bar:SetValue(current)
    end
    self.spark:GetParent():SetAlpha(sparkVisibility(self.fillStyle, current, maximum, unit, powerType))
end

function BarMixin:FinishBarUpdate()
    if self.bar.SetToTargetValue then self.bar:SetToTargetValue() end
end

local function tintFill(fill, color)
    if not fill or fill.color == color then return end
    fill.color = color
    local r, g, b = unpack(color)
    for _, tile in ipairs(fill.tiles) do
        tile.texture:SetVertexColor(r, g, b, 1)
    end
end

function Bar.CreateStaticHealthFill(layoutFrame, bar)
    local fill = createFlipbookFill(layoutFrame, bar, HEALTH_FILL, true)
    if not fill then return end
    layoutFrame:HookScript('OnSizeChanged', fill.layoutTiles)
    fill.layoutTiles()
    fill.clip:Show()
    return function(r, g, b) tintFill(fill, { r, g, b }) end
end

local function setFillTint(self, r, g, b)
    local previous = self.fillTint
    if previous and not isSecret(previous[1]) and not isSecret(previous[2]) and not isSecret(previous[3])
        and not isSecret(r) and not isSecret(g) and not isSecret(b)
        and previous[1] == r and previous[2] == g and previous[3] == b then return end
    self.fillTint = { r, g, b }
    tintFill(self.fill, self.fillTint)
end

local function setBarAndSparkColor(self, r, g, b)
    self.bar:SetStatusBarColor(r, g, b, 1)
    if isSecret(r) or isSecret(g) or isSecret(b) then r, g, b = 1, 1, 1 end
    local previous = self.sparkColor
    if previous and previous[1] == r and previous[2] == g and previous[3] == b then return end
    self.sparkColor = { r, g, b }
    -- Keep saturated fills readable by lifting the darker channels slightly.
    local red, green, blue = 0.18 + 0.82 * r, 0.18 + 0.82 * g, 0.18 + 0.82 * b
    self.spark:SetGradient('HORIZONTAL', CreateColor(red, green, blue, 0), CreateColor(red, green, blue, 1))
end

function BarMixin:SetBarColor(r, g, b)
    setBarAndSparkColor(self, r, g, b)
    setFillTint(self, r, g, b)
end

function BarMixin:SetPowerColor(r, g, b)
    setBarAndSparkColor(self, r, g, b)
    setFillTint(self, (r + 1) / 2, (g + 1) / 2, (b + 1) / 2)
end

function BarMixin:SetManaColor()
    setBarAndSparkColor(self, unpack(MANA_COLOR))
    setFillTint(self, unpack(MANA_HIGHLIGHT_COLOR))
end

function BarMixin:SetAnimated(animate)
    self.animateFill = animate
    setFillAnimated(self.fill, animate)
end

function BarMixin:PrepareFillStyle(style)
    local fill = self.fills[style]
    if fill == nil then
        fill = createFlipbookFill(self, self.bar, FILL_STYLES[style]) or false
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
    self.spark:SetAlpha(style == 'health' and 0.45 or 0.65)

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
    self.endShape:Refresh()
    self.spark:SetWidth(SPARK_WIDTH_PIXELS * Bar.ScreenPixel(self))
    if self.fill then self.fill.layoutTiles() end
end

function BarMixin:SetEndShape(kind)
    self.endShape:SetKind(kind)
end

function BarMixin:GetEndDepth()
    return self.endShape:GetDepth()
end

function BarMixin:ApplyBarMask(texture)
    if self.portraitMask then texture:AddMaskTexture(self.portraitMask) end
    self.endShape:ApplyMask(texture)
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
    local frame = CreateFrame('Frame', nil, parent)
    Mixin(frame, BarMixin)
    frame:SetSize(width, height)
    frame.portraitMask = mask
    frame.endShape = Shape.Create(frame, mask, endShape)
    createTrack(frame)

    local bar = CreateFrame('StatusBar', nil, frame)
    bar:SetAllPoints(frame)
    bar:SetFrameLevel(frame:GetFrameLevel() + 1)
    bar:SetStatusBarTexture(FLAT_BAR_TEXTURE)
    local texture = bar:GetStatusBarTexture()
    texture:SetDesaturated(true)
    frame:ApplyBarMask(texture)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    frame.bar = bar
    frame.spark = createFillSpark(frame, texture)
    frame.spark:SetWidth(SPARK_WIDTH_PIXELS * Bar.ScreenPixel(frame))
    frame.publicMaximum = 1
    frame.fills = {}
    frame:SetFillStyle(style)
    frame:HookScript('OnSizeChanged', BarMixin.RefreshArtwork)
    return frame
end

addon.UnitFrameBar = Bar
