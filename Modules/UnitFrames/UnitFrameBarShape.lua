local addonName = ...
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)

local MEDIA = 'Interface\\AddOns\\CouchMode\\Modules\\UnitFrames\\Media\\UnitBar'
local GLOW_TEXTURE = MEDIA .. 'CapGlow.tga'
local ATLAS_SIZE = 128
local ATLAS_TILE = 64
local KINDS = {
    point = { mask = MEDIA .. 'PointMask.tga', depth = 0.5, x = 1, y = 0 },
    aboveHealth = { mask = MEDIA .. 'AboveHealthMask.tga', depth = 1, x = 0, y = 1 },
    belowHealth = { mask = MEDIA .. 'BelowHealthMask.tga', depth = 1, x = 1, y = 1 },
}

local Shape = {}
local ShapeMixin = {}

function Shape.ScreenPixel(frame)
    return PixelUtil and PixelUtil.GetPixelToUIUnitFactor
        and PixelUtil.GetPixelToUIUnitFactor() / frame:GetEffectiveScale() or 1
end

local function setTile(texture, column, row, stretch, mirror)
    local left = column * ATLAS_TILE + 1
    local right = stretch and left + 1 or left + ATLAS_TILE - 2
    local top = row * ATLAS_TILE + 1
    local bottom = top + ATLAS_TILE - 2
    if mirror then left, right = right, left end
    texture:SetTexCoord(left / ATLAS_SIZE, right / ATLAS_SIZE, top / ATLAS_SIZE, bottom / ATLAS_SIZE)
end

local function createGlowTexture(parent, layer, sublevel, mask, r, g, b)
    local texture = parent:CreateTexture(nil, layer, nil, sublevel)
    texture:SetTexture(GLOW_TEXTURE)
    texture:SetVertexColor(r, g, b)
    texture:SetSnapToPixelGrid(false)
    texture:SetTexelSnappingBias(0)
    if mask then texture:AddMaskTexture(mask) end
    return texture
end

function ShapeMixin:GetDepth()
    return self.bar:GetHeight() * self.art.depth
end

function ShapeMixin:ApplyMask(texture)
    texture:AddMaskTexture(self.mask)
    if self.leftMask then texture:AddMaskTexture(self.leftMask) end
end

function ShapeMixin:Refresh(force)
    local bar = self.bar
    local width, height = bar:GetSize()
    local pixel = Shape.ScreenPixel(bar)
    if not force and width == self.width and height == self.height and pixel == self.pixel then return end
    self.width, self.height, self.pixel = width, height, pixel
    self.mask:SetSize(height * self.art.depth, height)
    local leftWidth = self.leftMask and 2 or 1
    if self.leftMask then self.leftMask:SetSize(height * KINDS.point.depth, height) end

    for _, contour in ipairs(self.contours) do
        local outset = contour.outset * pixel
        local artHeight = height + 2 * outset
        local pad = artHeight / 2
        -- Extend the slants by the extra height so an expanded contour also shares the bevel.
        local rightOutset = 2 * outset * self.art.depth
        contour.left:ClearAllPoints()
        contour.left:SetPoint('TOPLEFT', bar, 'TOPLEFT', -pad - outset, pad + outset)
        contour.left:SetSize(leftWidth * artHeight, 2 * artHeight)
        contour.right:ClearAllPoints()
        contour.right:SetPoint('TOPRIGHT', bar, 'TOPRIGHT', pad + rightOutset, pad + outset)
        contour.right:SetSize(2 * artHeight, 2 * artHeight)
        contour.body:SetShown(width + outset + rightOutset > (leftWidth + 1) * artHeight)
    end
end

function ShapeMixin:SetKind(kind)
    local art = KINDS[kind]
    if self.art == art then return end
    self.art = art
    self.mask:SetTexture(art.mask, 'CLAMP', 'CLAMP')
    for _, contour in ipairs(self.contours) do
        setTile(contour.right, art.x, art.y)
    end
    self:Refresh(true)
end

function ShapeMixin:AddContour(parent, layer, sublevel, outset, r, g, b)
    local mask = self.portraitMask
    local left = createGlowTexture(parent, layer, sublevel, mask, r, g, b)
    local body = createGlowTexture(parent, layer, sublevel, mask, r, g, b)
    local right = createGlowTexture(parent, layer, sublevel, mask, r, g, b)
    if self.leftMask then
        setTile(left, KINDS.point.x, KINDS.point.y, false, true)
    else
        setTile(left, 0, 0)
    end
    -- The first columns of each end cap match the straight part of the track.
    setTile(body, 1, 0, true)
    setTile(right, self.art.x, self.art.y)
    body:SetPoint('TOPLEFT', left, 'TOPRIGHT')
    body:SetPoint('BOTTOMRIGHT', right, 'BOTTOMLEFT')
    self.contours[#self.contours + 1] = { left = left, body = body, right = right, outset = outset }
    self:Refresh(true)
end

local function createMask(bar, side)
    local mask = bar:CreateMaskTexture()
    mask:SetPoint(side, bar, side)
    mask:SetSnapToPixelGrid(false)
    mask:SetTexelSnappingBias(0)
    return mask
end

function Shape.Create(bar, portraitMask, kind)
    local shape = CreateFromMixins(ShapeMixin)
    shape.bar = bar
    shape.portraitMask = portraitMask
    shape.contours = {}
    shape.mask = createMask(bar, 'RIGHT')
    if kind == 'doublePoint' then
        shape.leftMask = createMask(bar, 'LEFT')
        shape.leftMask:SetTexture(MEDIA .. 'LeftPointMask.tga', 'CLAMP', 'CLAMP')
        kind = 'point'
    end
    shape:SetKind(kind)
    return shape
end

addon.UnitFrameBarShape = Shape
