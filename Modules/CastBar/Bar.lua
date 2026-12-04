local addonName = ...

---@class CouchMode: AceAddon
local addon = LibStub('AceAddon-3.0'):GetAddon(addonName)

---@class PlayerCastBar: AceModule
---@field preview boolean
---@field castRingMode boolean
---@field isEmpowered boolean
local castBar = addon:NewModule('PlayerCastBar', 'AceEvent-3.0')
---@cast castBar +AceEvent-3.0

local EditMode = addon.EditMode

---@type CastUtil
local CastUtil = addon.CastUtil
local isSecret = addon.Utils.IsSecretValue

local MEDIA = {
    TEXTURE = 'interface/hud/uiwowlabsactionbar',
    BAR_ATLAS = 'plunderstorm-stormbar-fill',
    BORDER_ATLAS = 'plunderstorm-stormbar-border',
    BG_ATLAS = 'plunderstorm-stormbar-background',
    SPARK_TEX = "interface\\questframe\\objectivewidget",
    SPARK_ATLAS = "objectivewidget-bar-spark-neutral",
    ICON_MASK = "Interface\\AddOns\\CouchMode\\Resources\\Media\\IconMask",
    ICON_BORDER = "Interface\\AddOns\\CouchMode\\Resources\\Media\\IconBorder",
}

---@class PlayerCastBarGUI
---@field frame Frame
---@field iconFrame Frame
---@field icon Texture
---@field spellName FontString
---@field castTimer FontString
---@field leftBar BarSide
---@field rightBar BarSide
---@field barFullWidth number
---@field stageMarkers {left: Texture, right: Texture}[]
local gui = {
    barFullWidth = 0
}

---@class BarSide
---@field bg Texture
---@field bar Texture
---@field tex Texture
---@field border Texture
---@field spark Texture
---@field latency Texture

-- OnUpdate optimization
local lastTimerText = ""

local function cfg()
    return addon.db.profile.playerCastBar
end

local function CreateBarSide(parentFrame, iconFrm, isLeft)
    local h = cfg().height

    local bg = parentFrame:CreateTexture(nil, "BACKGROUND")
    if isLeft then
        bg:SetPoint("LEFT", parentFrame, "LEFT")
        bg:SetPoint("RIGHT", iconFrm, "RIGHT")
    else
        bg:SetPoint("LEFT", iconFrm, "LEFT")
        bg:SetPoint("RIGHT", parentFrame, "RIGHT")
    end
    bg:SetHeight(h)
    bg:SetTexture(MEDIA.TEXTURE)
    bg:SetAtlas(MEDIA.BG_ATLAS)

    local fill = CreateFrame("Frame", nil, parentFrame)
    fill:SetFrameStrata("MEDIUM")
    fill:SetClipsChildren(true)
    fill:SetHeight(h)
    fill:SetWidth(0)
    if isLeft then
        fill:SetPoint("RIGHT", iconFrm, "LEFT")
    else
        fill:SetPoint("LEFT", iconFrm, "RIGHT")
    end

    local fillTex = fill:CreateTexture(nil, "BACKGROUND")
    if isLeft then
        fillTex:SetPoint("RIGHT", iconFrm, "LEFT")
        fillTex:SetPoint("LEFT", parentFrame, "LEFT")
    else
        fillTex:SetPoint("LEFT", iconFrm, "RIGHT")
        fillTex:SetPoint("RIGHT", parentFrame, "RIGHT")
    end
    fillTex:SetHeight(h)
    fillTex:SetTexture(MEDIA.TEXTURE)
    fillTex:SetAtlas(MEDIA.BAR_ATLAS)

    local borderFrm = CreateFrame("Frame", nil, parentFrame)
    borderFrm:SetFrameLevel(parentFrame:GetFrameLevel() + 1)

    local borderCenter = borderFrm:CreateTexture(nil, "OVERLAY")
    if isLeft then
        borderCenter:SetPoint("RIGHT", iconFrm, "RIGHT")
        borderCenter:SetPoint("LEFT", parentFrame, "LEFT")
    else
        borderCenter:SetPoint("LEFT", iconFrm, "LEFT")
        borderCenter:SetPoint("RIGHT", parentFrame, "RIGHT")
    end
    borderCenter:SetHeight(h)
    borderCenter:SetTexture(MEDIA.TEXTURE)
    borderCenter:SetAtlas(MEDIA.BORDER_ATLAS)

    local spark = borderFrm:CreateTexture(nil, "OVERLAY")
    spark:SetTexture(MEDIA.SPARK_TEX)
    spark:SetAtlas(MEDIA.SPARK_ATLAS)
    if isLeft then
        spark:SetPoint("CENTER", fill, "LEFT", 0, 0)
    else
        spark:SetPoint("CENTER", fill, "RIGHT", 0, 0)
    end

    return {
        bg = bg,
        bar = fill,
        tex = fillTex,
        border = borderCenter,
        spark = spark,
    }
end

local function RefreshBarSide(cap, isLeft, t)
    t.bg:ClearAllPoints()
    t.border:ClearAllPoints()
    if isLeft then
        t.bg:SetPoint("LEFT", gui.frame, "LEFT")
        t.bg:SetPoint("RIGHT", gui.iconFrame, "RIGHT")
        t.border:SetPoint("LEFT", gui.frame, "LEFT")
        t.border:SetPoint("RIGHT", gui.iconFrame, "RIGHT")
    else
        t.bg:SetPoint("LEFT", gui.iconFrame, "LEFT")
        t.bg:SetPoint("RIGHT", gui.frame, "RIGHT")
        t.border:SetPoint("LEFT", gui.iconFrame, "LEFT")
        t.border:SetPoint("RIGHT", gui.frame, "RIGHT")
    end

    t.bg:SetHeight(cap)
    t.bar:SetHeight(cap)
    t.tex:SetHeight(cap)
    t.border:SetHeight(cap)
    t.spark:SetSize(cap / 1.5, cap)
end

-- ── Refresh ───────────────────────────────────────────────────────────────────
function castBar:Refresh()
    if not gui.frame then return end
    local c = cfg()

    gui.frame:SetFrameStrata(c.frameStrata or 'MEDIUM')
    gui.frame:SetSize(c.width, c.height)
    gui.frame:EnableMouse(true)

    if gui.iconFrame then
        gui.iconFrame:SetSize(c.height * 2, c.height * 1.6)
        gui.barFullWidth = (c.width - c.height * 2) / 2 + 2
    end

    if gui.leftBar then
        local cap = c.height
        RefreshBarSide(cap, true, gui.leftBar)
        RefreshBarSide(cap, false, gui.rightBar)
        gui.leftBar.spark:SetShown(c.showSpark)
        gui.rightBar.spark:SetShown(c.showSpark)
        if not c.showLatency then
            gui.leftBar.latency:Hide()
            gui.rightBar.latency:Hide()
        end
    end

    gui.iconFrame:SetShown(c.showIcon)
    gui.spellName:SetShown(c.showSpellName)
    gui.castTimer:SetShown(c.showTimer)
end

--#region ── UI Construction ───────────────────────────────────────────────────────────
function castBar:CreateUI()
    gui.frame = CreateFrame("Frame", "PlayerCastBarFrame", UIParent)
    gui.frame:SetFrameStrata("MEDIUM")
    gui.frame:SetFrameLevel(10)
    gui.frame:Hide()

    gui.iconFrame = CreateFrame("Button", nil, gui.frame)
    gui.iconFrame:SetPoint("CENTER", gui.frame, "CENTER")
    gui.iconFrame:SetFrameLevel(gui.frame:GetFrameLevel() + 5)
    gui.iconFrame:EnableMouse(false)

    gui.icon = gui.iconFrame:CreateTexture(nil, "ARTWORK")
    gui.icon:SetAllPoints(gui.iconFrame)

    local iconMask = gui.iconFrame:CreateMaskTexture()
    iconMask:SetTexture(MEDIA.ICON_MASK)
    iconMask:SetAllPoints(gui.icon)
    gui.icon:AddMaskTexture(iconMask)

    local iconBorderTex = gui.iconFrame:CreateTexture(nil, "OVERLAY")
    iconBorderTex:SetTexture(MEDIA.ICON_BORDER)
    iconBorderTex:SetAllPoints(gui.iconFrame)

    gui.leftBar = CreateBarSide(gui.frame, gui.iconFrame, true)
    gui.rightBar = CreateBarSide(gui.frame, gui.iconFrame, false)

    local latencyFrm = CreateFrame("Frame", nil, gui.frame)
    latencyFrm:SetFrameLevel(gui.frame:GetFrameLevel() + 2)
    latencyFrm:SetAllPoints()

    gui.leftBar.latency = latencyFrm:CreateTexture(nil, "OVERLAY")
    gui.leftBar.latency:SetTexture(MEDIA.TEXTURE)
    gui.leftBar.latency:SetAtlas(MEDIA.BAR_ATLAS)
    gui.leftBar.latency:SetDesaturated(true)
    gui.leftBar.latency:SetVertexColor(0.85, 0.25, 0.25, 0.85)
    gui.leftBar.latency:SetPoint("TOPLEFT", gui.leftBar.bg, "TOPLEFT", 3, 0)
    gui.leftBar.latency:SetPoint("BOTTOMLEFT", gui.leftBar.bg, "BOTTOMLEFT", 3, 0)
    gui.leftBar.latency:Hide()

    gui.rightBar.latency = latencyFrm:CreateTexture(nil, "OVERLAY")
    gui.rightBar.latency:SetTexture(MEDIA.TEXTURE)
    gui.rightBar.latency:SetAtlas(MEDIA.BAR_ATLAS)
    gui.rightBar.latency:SetDesaturated(true)
    gui.rightBar.latency:SetVertexColor(0.85, 0.25, 0.25, 0.85)
    gui.rightBar.latency:SetPoint("TOPRIGHT", gui.rightBar.bg, "TOPRIGHT", -3, 0)
    gui.rightBar.latency:SetPoint("BOTTOMRIGHT", gui.rightBar.bg, "BOTTOMRIGHT", -3, 0)
    gui.rightBar.latency:Hide()

    local markerFrm = CreateFrame("Frame", nil, gui.frame)
    markerFrm:SetAllPoints()
    markerFrm:SetFrameLevel(gui.frame:GetFrameLevel() + 3)

    gui.stageMarkers = {}
    for i = 1, 6 do
        local m = {
            left = markerFrm:CreateTexture(nil, "OVERLAY"),
            right = markerFrm:CreateTexture(nil, "OVERLAY"),
        }
        m.left:SetAtlas("UI-CastingBar-Pip")
        m.left:Hide()
        m.right:SetAtlas("UI-CastingBar-Pip")
        m.right:Hide()
        gui.stageMarkers[i] = m
    end

    gui.spellName = addon.Media.CreateFontString(gui.frame, "OVERLAY", "GameFontNormal")
    gui.spellName:SetPoint("TOP", gui.iconFrame, "BOTTOM", 0, -2)
    gui.spellName:SetJustifyH("CENTER")
    gui.spellName:SetTextColor(1, 1, 1, 1)
    addon.Utils.apply_font_shadow(gui.spellName)

    gui.castTimer = addon.Media.CreateFontString(gui.frame, "OVERLAY", "GameFontNormalSmall")
    gui.castTimer:SetPoint("BOTTOM", gui.iconFrame, "TOP", 0, 1)
    gui.castTimer:SetJustifyH("CENTER")
    gui.castTimer:SetTextColor(1, 0.82, 0, 1)
    addon.Utils.apply_font_shadow(gui.castTimer)

    gui.frame:SetScript("OnUpdate", function()
        if not castBar.castEndTime then return end

        local remaining
        lastTimerText, remaining = CastUtil.UpdateTimer(gui.castTimer, castBar.castEndTime, lastTimerText)

        local total = castBar.castDuration or 1
        local value = (castBar.isChannel and not castBar.isEmpowered) and (remaining / total) or
            ((total - remaining) / total)
        local fillWidth = value * gui.barFullWidth
        gui.leftBar.bar:SetWidth(fillWidth)
        gui.rightBar.bar:SetWidth(fillWidth)

        if cfg().showSpark then
            local halfSpark = cfg().height / 3
            local sparkShown = fillWidth > halfSpark and fillWidth < gui.barFullWidth - halfSpark
            gui.leftBar.spark:SetShown(sparkShown)
            gui.rightBar.spark:SetShown(sparkShown)
        end
    end)

    self:Refresh()
end

--#endregion

--#region ── Cast lifecycle ────────────────────────────────────────────────────────────
function castBar:StartCastInternal(isChannel, castGUID)
    local displayName, texture, startTimeMS, endTimeMS, activeGUID, numStages = CastUtil.GetCastInfo(isChannel)
    if not startTimeMS then return end

    local startTime = startTimeMS / 1000
    local endTime = endTimeMS / 1000
    local duration = endTime - startTime
    if duration <= 0 then return end

    self.currentCastGUID = castGUID or activeGUID
    self.castDuration = duration
    self.isChannel = isChannel
    self.isEmpowered = numStages and numStages > 0 or false
    CastUtil.SetCastEndTime(self, endTime, self.StopCastInternal)

    local c = cfg()
    local r, g, b, a = CastUtil.ResolveColor(c, isChannel)
    gui.leftBar.tex:SetVertexColor(r, g, b, a)
    gui.rightBar.tex:SetVertexColor(r, g, b, a)
    gui.leftBar.spark:SetVertexColor(r, g, b, a)
    gui.rightBar.spark:SetVertexColor(r, g, b, a)

    if c.showLatency then
        local latency = CastUtil.GetLatency()
        local latencyWidth = math.min((latency / duration) * gui.barFullWidth, gui.barFullWidth)
        gui.leftBar.latency:SetWidth(latencyWidth)
        gui.rightBar.latency:SetWidth(latencyWidth)
        gui.leftBar.latency:Show()
        gui.rightBar.latency:Show()
    end

    local elapsed = math.min(math.max(GetTime() - startTime, 0), duration)
    local fillValue = (isChannel and not self.isEmpowered) and (1 - elapsed / duration) or (elapsed / duration)
    gui.leftBar.bar:SetWidth(fillValue * gui.barFullWidth)
    gui.rightBar.bar:SetWidth(fillValue * gui.barFullWidth)

    if self.isEmpowered then
        local h = c.height
        local elapsedMS = 0
        for i = 1, numStages do
            elapsedMS = elapsedMS + GetUnitEmpowerStageDuration("player", i - 1)
            local m = gui.stageMarkers[i]
            if m then
                local xOff = elapsedMS / (endTimeMS - startTimeMS) * gui.barFullWidth
                m.left:SetSize(5, h)
                m.left:ClearAllPoints()
                m.left:SetPoint("CENTER", gui.iconFrame, "LEFT", -xOff, 0)
                m.left:Show()
                m.right:SetSize(5, h)
                m.right:ClearAllPoints()
                m.right:SetPoint("CENTER", gui.iconFrame, "RIGHT", xOff, 0)
                m.right:Show()
            end
        end
        for i = numStages + 1, #gui.stageMarkers do
            gui.stageMarkers[i].left:Hide()
            gui.stageMarkers[i].right:Hide()
        end
    else
        for _, m in ipairs(gui.stageMarkers) do
            m.left:Hide()
            m.right:Hide()
        end
    end

    gui.icon:SetTexture(texture)
    local fw, fh = gui.iconFrame:GetWidth(), gui.iconFrame:GetHeight()
    if fw >= fh then
        local v = (1 - fh / fw) / 2
        gui.icon:SetTexCoord(0, 1, v, 1 - v)
    else
        local u = (1 - fw / fh) / 2
        gui.icon:SetTexCoord(u, 1 - u, 0, 1)
    end
    gui.spellName:SetText(displayName)

    gui.frame:Show()
end

function castBar:StopCastInternal()
    CastUtil.SetCastEndTime(self, nil)
    self.castDuration = nil
    self.isChannel = nil
    self.isEmpowered = false
    self.currentCastGUID = nil
    gui.leftBar.bar:SetWidth(0)
    gui.rightBar.bar:SetWidth(0)
    gui.leftBar.spark:SetShown(cfg().showSpark)
    gui.rightBar.spark:SetShown(cfg().showSpark)
    gui.leftBar.latency:Hide()
    gui.rightBar.latency:Hide()
    for _, m in ipairs(gui.stageMarkers) do
        m.left:Hide()
        m.right:Hide()
    end
    lastTimerText = ""
    if not self.preview then
        gui.frame:Hide()
    end
end

function castBar:UpdateCastInternal(isChannel)
    local _, _, startTimeMS, endTimeMS = CastUtil.GetCastInfo(isChannel)
    if not startTimeMS or endTimeMS <= startTimeMS then
        self:StopCastInternal()
        return
    end
    local startTime = startTimeMS / 1000
    local endTime = endTimeMS / 1000
    self.castDuration = endTime - startTime
    CastUtil.SetCastEndTime(self, endTime, self.StopCastInternal)
end

--#endregion

--#region ── Public API — called by CastRing to coordinate display ─────────────────────

function castBar:SetCastRingMode(enabled)
    if not enabled then
        self:HideFallback()
    end
    self.castRingMode = enabled
end

function castBar:ShowFallback(isChannel, castGUID)
    if not self:IsEnabled() then return end
    self:StartCastInternal(isChannel, castGUID)
end

function castBar:HideFallback()
    if not self.castRingMode or cfg().alwaysShow or not self.castEndTime then return end
    self:StopCastInternal()
end

function castBar:TogglePreview()
    if self.preview then
        self.preview = false
        if not self.castEndTime then
            gui.frame:Hide()
        end
    else
        self.preview = true
        local cc = cfg().castColor
        gui.leftBar.tex:SetVertexColor(cc.r, cc.g, cc.b, cc.a)
        gui.rightBar.tex:SetVertexColor(cc.r, cc.g, cc.b, cc.a)
        gui.leftBar.spark:SetVertexColor(cc.r, cc.g, cc.b, cc.a)
        gui.rightBar.spark:SetVertexColor(cc.r, cc.g, cc.b, cc.a)
        gui.leftBar.bar:SetWidth(0.6 * gui.barFullWidth)
        gui.rightBar.bar:SetWidth(0.6 * gui.barFullWidth)
        gui.frame:Show()
    end
end

--#endregion

--#region ── Event handlers ────────────────────────────────────────────────────────────

function castBar:OnCastStart(_, unit, castGUID)
    if isSecret(unit) or unit ~= "player" then return end
    if self.castRingMode and not cfg().alwaysShow then return end
    self:StartCastInternal(false, castGUID)
end

function castBar:OnCastStop(_, unit, castGUID)
    if CastUtil.ShouldStopCast(self, unit, castGUID, false) then self:StopCastInternal() end
end

function castBar:OnCastDelayed(_, unit)
    if self.isChannel ~= false or isSecret(unit) or unit ~= "player" then return end
    self:UpdateCastInternal(false)
end

function castBar:OnChannelStart(_, unit, castGUID)
    if isSecret(unit) or unit ~= "player" then return end
    if self.castRingMode and not cfg().alwaysShow then return end
    self:StartCastInternal(true, castGUID)
end

function castBar:OnChannelStop(_, unit, castGUID)
    if CastUtil.ShouldStopCast(self, unit, castGUID, true) then self:StopCastInternal() end
end

function castBar:OnChannelUpdate(_, unit)
    if self.isChannel ~= true or isSecret(unit) or unit ~= "player" then return end
    self:UpdateCastInternal(true)
end

--#endregion

--#region ── Module lifecycle ──────────────────────────────────────────────────────────
local pendingBlizzardVisibility = CreateFrame('Frame')
pendingBlizzardVisibility:SetScript('OnEvent', function(frame, event)
    frame:UnregisterEvent(event)
    castBar:ApplyBlizzardVisibility()
end)

function castBar:ApplyBlizzardVisibility()
    if InCombatLockdown() then
        addon.Utils.RegisterEventIfValid(pendingBlizzardVisibility, 'PLAYER_REGEN_ENABLED')
        return
    end
    local suppressed = self:IsEnabled() and cfg().enabled
    addon.Utils.SetFrameSuppressed(PlayerCastingBarFrame, suppressed)
    addon.Utils.SetFrameSuppressed(CastingBarFrame, suppressed)
end

function castBar:ApplyProfileSettings()
    if cfg().enabled and not self:IsEnabled() then
        self:Enable()
    elseif not cfg().enabled and self:IsEnabled() then
        self:Disable()
    end
end

function castBar:OnInitialize()
    for _, event in ipairs({ 'OnProfileChanged', 'OnProfileCopied', 'OnProfileReset' }) do
        addon.db.RegisterCallback(self, event, 'ApplyProfileSettings')
    end
end

function castBar:OnEnable()
    if not addon.db.profile.playerCastBar.enabled then
        self:Disable(); return
    end

    if not gui.frame then
        self:CreateUI()

        local db = cfg()
        local frame = gui.frame

        EditMode:RegisterFrame(frame, function(_, layoutName, point, x, y)
            cfg().positions[layoutName] = { point = point, x = x, y = y }
        end, { point = 'CENTER', x = db.xPos, y = db.yPos }, 'CouchMode Cast Bar')

        EditMode:RegisterFrameSettings(frame, {
            {
                kind = EditMode.SettingType.Slider,
                name = 'Width',
                desc = 'Width of the cast bar in pixels.',
                default = 250,
                minValue = 80,
                maxValue = 600,
                valueStep = 2,
                get = function(_) return db.width end,
                set = function(_, value, fromReset)
                    db.width = fromReset and 250 or value
                    castBar:Refresh()
                end,
            },
            {
                kind = EditMode.SettingType.Slider,
                name = 'Height',
                desc = 'Height of the cast bar in pixels.',
                default = 24,
                minValue = 10,
                maxValue = 60,
                valueStep = 2,
                get = function(_) return db.height end,
                set = function(_, value, fromReset)
                    db.height = fromReset and 24 or value
                    castBar:Refresh()
                end,
            },
        })

        EditMode:RegisterCallback('layout', function()
            CastUtil.ApplyLayoutPosition(frame, cfg())
            castBar:ApplyBlizzardVisibility()
        end)

        EditMode:RegisterCallback('enter', function() frame:Show() end)
        EditMode:RegisterCallback('exit', function()
            if not castBar.castEndTime and not castBar.preview then
                frame:Hide()
            end
            castBar:ApplyBlizzardVisibility()
        end)
    end

    CastUtil.ApplyLayoutPosition(gui.frame, cfg())
    CastUtil.RegisterCastEvents(self)
    addon.Utils.RegisterEventIfValid(self, 'PLAYER_ENTERING_WORLD', 'ApplyBlizzardVisibility')
    self:ApplyBlizzardVisibility()

    if not self.castRingMode or cfg().alwaysShow then
        if UnitCastingInfo("player") then
            self:StartCastInternal(false)
        elseif UnitChannelInfo("player") then
            self:StartCastInternal(true)
        end
    end
end

function castBar:OnDisable()
    self.preview = false
    self:UnregisterAllEvents()
    if gui.frame then self:StopCastInternal() end
    self:ApplyBlizzardVisibility()
end

--#endregion

castBar:Enable()
