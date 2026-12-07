--[[ Sources.lua
Shared, dependency-light description of every chat source CouchMode's Chat
module understands.

This file is intentionally free of Ace/Lib dependencies so it can be loaded by
the pure Lua test suite:
    local chunk = assert(loadfile('Modules/Chat/Sources.lua'))
    local Sources = chunk('CouchMode', fakeAddon)
]]

local addonName, addon = ...
addon = addon or (LibStub and LibStub('AceAddon-3.0'):GetAddon(addonName))

local M = {}

--#region ── Safe value helpers ───────────────────────────────────────────────

-- WoW's "secret" values cannot be compared, hashed, measured or concatenated.
-- Every helper below treats a secret value as "unknown" instead of touching it.
local function isSecret(value)
    local fn = issecretvalue
    return fn ~= nil and fn(value)
end
M.isSecret = isSecret

--- Whether a value is safe to compare/hash/store.
---@param value any
---@return boolean
function M.isSafe(value)
    return not isSecret(value) and value ~= nil
end

--#endregion

--#region ── Categories ───────────────────────────────────────────────────────

---@alias ChatSourceCategory
---| 'NPC'
---| 'WHISPER'
---| 'GROUP'
---| 'GUILD'
---| 'PUBLIC'
---| 'SYSTEM'

---@type table<string, string[]>
M.EVENTS_BY_CATEGORY = {
    NPC = {
        'CHAT_MSG_MONSTER_SAY',
        'CHAT_MSG_MONSTER_YELL',
        'CHAT_MSG_MONSTER_WHISPER',
        'CHAT_MSG_MONSTER_PARTY',
        'CHAT_MSG_MONSTER_EMOTE',
        'CHAT_MSG_RAID_BOSS_EMOTE',
        'CHAT_MSG_RAID_BOSS_WHISPER',
    },
    WHISPER = {
        'CHAT_MSG_WHISPER',
        'CHAT_MSG_WHISPER_INFORM',
        'CHAT_MSG_BN_WHISPER',
        'CHAT_MSG_BN_WHISPER_INFORM',
    },
    GROUP = {
        'CHAT_MSG_PARTY',
        'CHAT_MSG_PARTY_LEADER',
        'CHAT_MSG_PARTY_GUIDE',
        'CHAT_MSG_RAID',
        'CHAT_MSG_RAID_LEADER',
        'CHAT_MSG_RAID_WARNING',
        'CHAT_MSG_INSTANCE_CHAT',
        'CHAT_MSG_INSTANCE_CHAT_LEADER',
        'CHAT_MSG_PING',
    },
    GUILD = {
        'CHAT_MSG_GUILD',
        'CHAT_MSG_OFFICER',
    },
    PUBLIC = {
        'CHAT_MSG_SAY',
        'CHAT_MSG_YELL',
        'CHAT_MSG_EMOTE',
        'CHAT_MSG_TEXT_EMOTE',
        'CHAT_MSG_CHANNEL',
        'CHAT_MSG_COMMUNITIES_CHANNEL',
    },
    SYSTEM = {
        'CHAT_MSG_SYSTEM',
        'CHAT_MSG_BG_SYSTEM_ALLIANCE',
        'CHAT_MSG_BG_SYSTEM_HORDE',
        'CHAT_MSG_BG_SYSTEM_NEUTRAL',
        'CHAT_MSG_CHANNEL_NOTICE',
        'CHAT_MSG_CHANNEL_NOTICE_USER',
        'CHAT_MSG_IGNORED',
        'CHAT_MSG_FILTERED',
        'CHAT_MSG_RESTRICTED',
        'CHAT_MSG_BN_WHISPER_PLAYER_OFFLINE',
        'CHAT_MSG_BN_INLINE_TOAST_ALERT',
        'CHAT_MSG_BN_INLINE_TOAST_BROADCAST',
    },
}

---@type table<string, ChatSourceCategory>
M.CATEGORY_BY_EVENT = {}
for category, events in pairs(M.EVENTS_BY_CATEGORY) do
    for _, event in ipairs(events) do
        M.CATEGORY_BY_EVENT[event] = category
    end
end

--- Events that only ship on a subset of clients. Registering an event the
--- running client does not know throws a hard error, so the router consults
--- this map (and then the client itself via C_EventUtils.IsEventValid) before
--- it touches the event system.
---@type table<string, WowFlavor>
M.FLAVOR_SPECIFIC = {
    ['CHAT_MSG_PARTY_GUIDE'] = 'retail',
}

--- All supported events that exist on the given flavor. Pass nil to skip flavor
--- filtering (used by tests and by callers that handle validity separately).
---@param flavor WowFlavor?
---@return string[]
function M.EventsForFlavor(flavor)
    local out = {}
    for _, events in pairs(M.EVENTS_BY_CATEGORY) do
        for _, event in ipairs(events) do
            local required = M.FLAVOR_SPECIFIC[event]
            if not required or flavor == nil or required == flavor then
                out[#out + 1] = event
            end
        end
    end
    table.sort(out)
    return out
end

-- NPC dialogue is the only source eligible for overhead bubble replacement.
M.NPC_EVENTS = {}
for _, event in ipairs(M.EVENTS_BY_CATEGORY.NPC) do
    M.NPC_EVENTS[event] = true
end

M.WHISPER_EVENTS = {}
for _, event in ipairs(M.EVENTS_BY_CATEGORY.WHISPER) do
    M.WHISPER_EVENTS[event] = true
end

--- Returns the category for an event name, or nil when the event is unsupported.
---@param event string
---@return ChatSourceCategory?
function M.GetCategory(event)
    return M.CATEGORY_BY_EVENT[event]
end

---@param event string
---@return boolean
function M.IsNpc(event)
    return M.NPC_EVENTS[event] == true
end

--- Player actions and NPC emotes share the same feed presentation.
function M.IsEmote(event)
    return event == 'CHAT_MSG_EMOTE' or event == 'CHAT_MSG_TEXT_EMOTE'
        or event == 'CHAT_MSG_MONSTER_EMOTE' or event == 'CHAT_MSG_RAID_BOSS_EMOTE'
end

--- Whether the speech is addressed to the group rather than the open world.
---@param event string
---@return boolean
function M.IsGroupNpc(event)
    return event == 'CHAT_MSG_MONSTER_PARTY' or event == 'CHAT_MSG_MONSTER_WHISPER'
        or event == 'CHAT_MSG_RAID_BOSS_WHISPER'
end

--- Blizzard displays these notices as a colored line with no speaker.
function M.IsBattlegroundNotice(event)
    return event == 'CHAT_MSG_BG_SYSTEM_ALLIANCE' or event == 'CHAT_MSG_BG_SYSTEM_HORDE'
        or event == 'CHAT_MSG_BG_SYSTEM_NEUTRAL'
end

--#endregion

--#region ── Fixed filters ─────────────────────────────────────────────────────

--- Ordered list of fixed filters shown in the panel.
---@type { key: string, label: string }[]
M.FILTERS = {
    { key = 'ALL',     label = 'All' },
    { key = 'NPC',     label = 'NPC' },
    { key = 'WHISPER', label = 'Whispers' },
    { key = 'GROUP',   label = 'Group' },
    { key = 'GUILD',   label = 'Guild' },
    { key = 'PUBLIC',  label = 'Public' },
    { key = 'SYSTEM',  label = 'System' },
}

M.FILTER_KEYS = {}
for i, filter in ipairs(M.FILTERS) do
    M.FILTER_KEYS[filter.key] = i
end

---@param msg ChatMessage
---@param filter string
---@return boolean
function M.MatchesFilter(msg, filter)
    if not filter or filter == 'ALL' then return true end
    return msg.category == filter
end

---@param filter string
---@return string
function M.FilterLabel(filter)
    local index = M.FILTER_KEYS[filter]
    return index and M.FILTERS[index].label or (filter or 'All')
end

--- Cycles through the fixed filters, wrapping around.
---@param filter string?
---@param delta number
---@return string
function M.CycleFilter(filter, delta)
    local index = M.FILTER_KEYS[filter or 'ALL'] or 1
    local count = #M.FILTERS
    index = ((index - 1 + (delta or 1)) % count + count) % count + 1
    return M.FILTERS[index].key
end

--#endregion

--#region ── Type helpers ──────────────────────────────────────────────────────

--- Strips the CHAT_MSG_ prefix and normalizes leader variants.
---@param event string
---@return string
function M.ShortType(event)
    local short = event:gsub('^CHAT_MSG_', ''):gsub('_LEADER$', ''):gsub('^MONSTER_', '')
    if short == 'INSTANCE_CHAT' then short = 'INSTANCE' end
    if short == 'BN_WHISPER_INFORM' then short = 'WHISPER_INFORM' end
    if short == 'BN_WHISPER' then short = 'WHISPER' end
    return short
end

--- Human-readable fallback for sources that do not provide a channel base.
--- Event names stay internal; headers use title-cased, space-separated labels.
---@param event string
---@return string
function M.DisplayType(event)
    local labels = {
        BN_WHISPER = 'Battle.net Whisper',
        WHISPER_INFORM = 'Whisper',
        TEXT_EMOTE = 'Emote',
        RAID_BOSS_EMOTE = 'Boss Emote',
        RAID_BOSS_WHISPER = 'Boss Whisper',
        RAID_WARNING = 'Raid Warning',
        INSTANCE = 'Instance',
        CHANNEL_NOTICE = 'Channel Notice',
        CHANNEL_NOTICE_USER = 'Channel Notice',
        BN_WHISPER_PLAYER_OFFLINE = 'Battle.net',
        BN_INLINE_TOAST_ALERT = 'Battle.net',
        BN_INLINE_TOAST_BROADCAST = 'Battle.net',
    }
    local short = M.ShortType(event)
    if labels[short] then return labels[short] end
    return short:gsub('_', ' '):gsub('(%a)([%a]*)', function(first, rest)
        return first:upper() .. rest:lower()
    end)
end

--- Maps a chat event to its ChatTypeInfo key (exact event suffix).
---@param event string
---@return string
function M.ChatTypeKey(event)
    return (event:gsub('^CHAT_MSG_', ''))
end

---@param event string
---@return boolean
function M.IsOutgoingEvent(event)
    return event == 'CHAT_MSG_WHISPER_INFORM' or event == 'CHAT_MSG_BN_WHISPER_INFORM'
end

--#endregion

--#region ── Normalization ─────────────────────────────────────────────────────

---@class ChatMessage
---@field event       string   Raw CHAT_MSG_* event
---@field type        string   Short type, e.g. 'SAY'
---@field category    string   Source category (NPC/WHISPER/GROUP/GUILD/PUBLIC/SYSTEM)
---@field direction   string   'in'|'out'
---@field timestamp   number   GetTime() when received
---@field displayedAt number? GetTime() when shown in the Chat feed
---@field clock       string   Wall-clock HH:MM:SS
---@field lineID      number?  Blizzard line id (nil when unavailable/secret)
---@field text        string   Raw display text (may be a secret value)
---@field protected   boolean? Display-only message with protected fields
---@field battlegroundSystem boolean? System notice received during a battleground
---@field displaySender string? Sender label for a protected record
---@field displayGUID string? Sender GUID for native presentation APIs
---@field emoteText   string?  Emote display text with resolved identity colors
---@field sender      string?  Sender display name
---@field guid        string?  Sender GUID
---@field channelName string?  Raw channel name (e.g. "1. General")
---@field channelBase string?  Channel base name (arg9)
---@field channelID   number?  Channel index (arg8)
---@field noticeType  string?  Original channel notice token, before localization
---@field zoneChannelID number?
---@field language    string?  Language name
---@field languageID  number?
---@field flags       string?  special flags (GM/AFK/DND/DEV/BOSS)
---@field bnSenderID  number?
---@field isBN        boolean?
---@field npcId       number?
---@field displayId   number?
---@field unitToken   string?
---@field portraitGuid string? Identity captured by a name-only NPC portrait match
---@field blocked     boolean?

local function safeNumber(value)
    if isSecret(value) then return nil end
    if type(value) ~= 'number' or value == 0 then return nil end
    return value
end

local function safeString(value)
    if isSecret(value) then return nil end
    if type(value) ~= 'string' or value == '' then return nil end
    return value
end

--- Localized display label for an official channel; retain custom channel names.
--- Keep this cosmetic: channelBase and channelID still identify the real channel.
function M.ChannelDisplayName(name, zoneChannelID)
    name = safeString(name)
    zoneChannelID = safeNumber(zoneChannelID)
    if not zoneChannelID and name and C_ChatInfo and C_ChatInfo.GetChannelInfoFromIdentifier then
        local ok, info = pcall(C_ChatInfo.GetChannelInfoFromIdentifier, name)
        if ok and info and not isSecret(info) then
            zoneChannelID = safeNumber(info.zoneChannelID)
            if zoneChannelID and zoneChannelID > 0 then
                local shortcut = safeString(info.shortcut)
                if shortcut then return shortcut end
            end
        end
    end
    if zoneChannelID and zoneChannelID > 0 then
        if C_ChatInfo and C_ChatInfo.GetChannelShortcutForChannelID then
            local ok, shortcut = pcall(C_ChatInfo.GetChannelShortcutForChannelID, zoneChannelID)
            if ok and safeString(shortcut) then return shortcut end
        end
        -- Blizzard's own display fallback removes the zone/language suffix.
        if name then return (name:gsub('%s%-%s.*', '')) end
    end
    return name
end

local QUIET_CHANNEL_NOTICES = { YOU_CHANGED = true, SUSPENDED = true, RESUMED = true }

-- Channel notices carry a status token, not display text. Match Blizzard's
-- localized templates; never expose an unknown or restricted token as a line.
local function channelNoticeText(event, token, sender, other, channelName, channelID)
    token = safeString(token)
    if not token then return nil end
    if event == 'CHAT_MSG_CHANNEL_NOTICE' and QUIET_CHANNEL_NOTICES[token] then return nil end
    local template = _G['CHAT_' .. token .. '_NOTICE_BN'] or _G['CHAT_' .. token .. '_NOTICE']
    if token == 'TRIAL_RESTRICTED' then template = CHAT_TRIAL_RESTRICTED_NOTICE_TRIAL or template end
    if type(template) ~= 'string' then return nil end

    local formatText = format or string.format
    local channel = safeString(channelName) or ''
    local index = safeNumber(channelID) or 0
    local ok, text
    if event == 'CHAT_MSG_CHANNEL_NOTICE_USER' then
        if isSecret(sender) or isSecret(other) then return nil end
        sender, other = safeString(sender) or '', safeString(other)
        if other then
            ok, text = pcall(formatText, template, index, channel, sender, other)
        elseif token == 'INVITE' then
            ok, text = pcall(formatText, template, channel, sender)
        else
            ok, text = pcall(formatText, template, index, channel, sender)
        end
    else
        ok, text = pcall(formatText, template, index, channel)
    end
    if ok then return text end
end

--- Builds a normalized message record from a CHAT_MSG_* payload.
--- Pure: only reads globals that exist in both WoW and the test harness.
---@param event string
---@param timestamp number
---@param clock string
---@param ... any  Raw Blizzard arguments
---@return ChatMessage?
function M.Normalize(event, timestamp, clock, ...)
    local category = M.CATEGORY_BY_EVENT[event]
    if not category then return nil end

    local text, sender, language, channelName, sender2, flags, zoneChannelID,
        channelID, channelBase, languageID, lineID, guid, bnSenderID, isMobile,
        isSubtitle, hideInLetterbox = ...

    if isSecret(hideInLetterbox) then hideInLetterbox = nil end
    if hideInLetterbox == true then return nil end

    local noticeType
    if event == 'CHAT_MSG_CHANNEL_NOTICE' or event == 'CHAT_MSG_CHANNEL_NOTICE_USER' then
        noticeType = safeString(text)
        text = channelNoticeText(event, text, sender, sender2, channelName, channelID)
        if not text then return nil end
    end

    local record = {
        event = event,
        type = M.ShortType(event),
        category = category,
        direction = M.IsOutgoingEvent(event) and 'out' or 'in',
        timestamp = timestamp,
        clock = clock,
        lineID = safeNumber(lineID),
        text = text,
        channelName = safeString(channelName),
        channelBase = safeString(channelBase),
        channelID = safeNumber(channelID),
        zoneChannelID = safeNumber(zoneChannelID),
        noticeType = noticeType,
    }

    local whisper = category == 'WHISPER'
    if isSecret(text) or isSecret(sender) or (whisper and isSecret(sender2))
        or isSecret(guid) or isSecret(bnSenderID) then
        record.protected = true
        if category ~= 'NPC' and category ~= 'SYSTEM' then record.displayGUID = guid end
        if whisper and isSecret(sender2) then
            record.displaySender = sender2
        elseif isSecret(sender) then
            record.displaySender = sender
        else
            record.displaySender = (whisper and safeString(sender2)) or safeString(sender)
        end
        return record
    end

    local safeGuid = safeString(guid)
    local safeSender = safeString(sender)
    if record.direction == 'in' and safeGuid then
        local playerGUID = UnitGUID and UnitGUID('player')
        if not isSecret(playerGUID) and playerGUID == safeGuid then
            record.direction = 'out'
        end
    end
    if record.direction == 'in' and safeSender and UnitName then
        local playerName = UnitName('player')
        if not isSecret(playerName) and playerName == safeSender then
            record.direction = 'out'
        end
    end

    -- Whisper display name: prefer the realm-qualified "playerName2" when present.
    record.sender = (whisper and safeString(sender2)) or safeSender
    record.guid = safeGuid
    record.language = safeString(language)
    -- Zero is Universal, which must remain distinguishable from missing data.
    record.languageID = not isSecret(languageID) and type(languageID) == 'number' and languageID or nil
    record.flags = safeString(flags)
    record.bnSenderID = safeNumber(bnSenderID)
    record.isBN = record.bnSenderID ~= nil
    return record
end

--#endregion

if addon then addon.ChatSources = M end
return M
