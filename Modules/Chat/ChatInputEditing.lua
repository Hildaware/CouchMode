-- Native edit-box adapters used only by the chat composer.
local _, addon = ...
local Input = addon.ChatInput

local function get(frame, method, attribute)
    if frame[method] then return frame[method](frame) end
    return frame:GetAttribute(attribute)
end

local getters = { SetChatType = 'GetChatType', SetTellTarget = 'GetTellTarget',
    SetChannelTarget = 'GetChannelTarget' }

local function set(frame, method, attribute, value)
    local getter = getters[method]
    if get(frame, getter, attribute) == value then return end
    if frame[method] then frame[method](frame, value)
    else frame:SetAttribute(attribute, value) end
end

local function changedByController(frame, character)
    -- Insert/SetText are programmatic edits. Drive the same autocomplete hooks
    -- as physical typing, without replacing Blizzard's parser or suggestion UI.
    if not ExecuteFrameScript then return end
    ExecuteFrameScript(frame, 'OnTextChanged', true)
    if character then ExecuteFrameScript(frame, 'OnChar', character) end
end

function Input:CaptureDraft()
    local frame = self:GetEditBox()
    if not frame then return nil end
    return {
        text = frame:GetText(), cursor = frame:GetCursorPosition(),
        chatType = get(frame, 'GetChatType', 'chatType') or 'SAY',
        target = get(frame, 'GetTellTarget', 'tellTarget'),
        channel = get(frame, 'GetChannelTarget', 'channelTarget'),
        language = frame.languageID, languageName = frame.language,
    }
end

function Input:RestoreDraft(draft)
    local frame = self:GetEditBox()
    if not frame or not draft then return end
    self:SelectDestination(draft)
    -- Even assigning the same value from addon Lua taints the field. Native
    -- SendText reads languageID immediately before its protected send call.
    if frame.languageID ~= draft.language then frame.languageID = draft.language end
    if frame.language ~= draft.languageName then frame.language = draft.languageName end
    frame:SetText(draft.text or '')
    frame:SetCursorPosition(math.min(draft.cursor or 0, #(draft.text or '')))
    self:UpdateDestinationHeader()
end

function Input:UpdateDestinationHeader()
    local frame = self:GetEditBox()
    if not frame then return end
    if frame.UpdateHeader then frame:UpdateHeader()
    elseif ChatEdit_UpdateHeader then ChatEdit_UpdateHeader(frame) end
end

function Input:InsertText(text)
    local frame = self:GetEditBox()
    if not frame or not text then return end
    -- Blizzard's text-changed handler parses channel commands after Insert.
    text = text:gsub('|', '||')
    frame:Insert(text)
    changedByController(frame, text)
end

function Input:InsertSpace()
    local frame = self:GetEditBox()
    if not frame then return end
    if ExecuteFrameScript then ExecuteFrameScript(frame, 'OnSpacePressed') end
    frame:Insert(' ')
    changedByController(frame)
end

-- Byte spans match EditBox cursor/highlight offsets. Keep hyperlinks, textures,
-- atlas escapes and raid markers intact while traversing UTF-8 characters.
local function spans(text)
    local result, pos = {}, 1
    while pos <= #text do
        local tail = text:sub(pos)
        local token = tail:match('^|c%x%x%x%x%x%x%x%x|H.-|h.-|h|r')
            or tail:match('^|H.-|h.-|h') or tail:match('^|T.-|t')
            or tail:match('^|A.-|a') or tail:match('^{rt%d}') or tail:match('^||')
        local length = token and #token or 1
        if not token then
            local byte = text:byte(pos)
            if byte >= 240 then length = 4
            elseif byte >= 224 then length = 3
            elseif byte >= 192 then length = 2 end
        end
        result[#result + 1] = { pos - 1, math.min(#text, pos + length - 1) }
        pos = pos + length
    end
    return result
end

function Input:MoveCaret(direction)
    local frame = self:GetEditBox()
    if not frame then return end
    local text, cursor = frame:GetText(), frame:GetCursorPosition()
    local atoms = spans(text)
    if direction < 0 then
        for i = #atoms, 1, -1 do
            if atoms[i][1] < cursor then frame:SetCursorPosition(atoms[i][1]); return end
        end
    else
        for _, atom in ipairs(atoms) do
            if atom[2] > cursor then frame:SetCursorPosition(atom[2]); return end
        end
    end
end

function Input:Backspace()
    local frame = self:GetEditBox()
    if not frame then return end
    local text, cursor = frame:GetText(), frame:GetCursorPosition()
    -- Inserting an empty string deletes a native selection first. This preserves
    -- Blizzard's selection behavior for mouse and physical-keyboard users.
    frame:Insert('')
    if frame:GetText() ~= text then changedByController(frame); return end
    local atoms = spans(text)
    for i = #atoms, 1, -1 do
        local atom = atoms[i]
        if atom[1] < cursor then
            frame:HighlightText(atom[1], atom[2])
            frame:Insert('')
            frame:SetCursorPosition(atom[1])
            changedByController(frame)
            return
        end
    end
end

local channelLabels = {
    SAY = SAY_MESSAGE or 'Say', YELL = YELL_MESSAGE or 'Yell',
    PARTY = PARTY_MESSAGE or 'Party', RAID = RAID_MESSAGE or 'Raid',
    INSTANCE_CHAT = INSTANCE_CHAT_MESSAGE or 'Instance', GUILD = GUILD_MESSAGE or 'Guild',
    WHISPER = WHISPER_MESSAGE or 'Whisper', BN_WHISPER = WHISPER_MESSAGE or 'Whisper',
}

function Input:GetDestinationLabel(compact, draft)
    draft = draft or self:CaptureDraft()
    if not draft then return '' end
    local label = channelLabels[draft.chatType] or draft.chatType
    if draft.chatType == 'WHISPER' or draft.chatType == 'BN_WHISPER' then
        if compact then return label end
        return label .. ': ' .. tostring(draft.target or '?')
    elseif draft.chatType == 'CHANNEL' then
        local id, name = GetChannelName(draft.channel or 0)
        if compact then return id and id > 0 and (tostring(id) .. '.') or 'Channel' end
        local label = addon.ChatSources.ChannelDisplayName(name)
        return label and (tostring(id) .. '. ' .. label) or 'Channel unavailable'
    end
    return label
end

function Input:GetDestinationColor(draft)
    draft = draft or self:CaptureDraft()
    local kind = draft and draft.chatType or 'SAY'
    local info = ChatTypeInfo and ChatTypeInfo[kind]
    if kind == 'CHANNEL' and ChatTypeInfo then
        -- Match Blizzard's edit-box header, including customized numbered-channel colors.
        local id = GetChannelName(draft.channel or 0)
        if id and id > 0 then info = ChatTypeInfo['CHANNEL' .. id] or info end
    end
    if info and info.r and info.g and info.b then return info.r, info.g, info.b end
    return 0.87, 0.84, 0.76
end

function Input:GetDestinations()
    local result = {}
    local function add(chatType, available, target, channel, label)
        if available then
            result[#result + 1] = { chatType = chatType, target = target, channel = channel,
                label = label or channelLabels[chatType] or chatType }
        end
    end
    add('SAY', true)
    add('YELL', true)
    add('PARTY', IsInGroup())
    add('RAID', IsInRaid())
    add('INSTANCE_CHAT', LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE))
    add('GUILD', IsInGuild())
    if GetChannelList then
        local channels = { GetChannelList() }
        for i = 1, #channels, 3 do
            local id, name, disabled = channels[i], channels[i + 1], channels[i + 2]
            local label = addon.ChatSources.ChannelDisplayName(name) or tostring(name)
            add('CHANNEL', not disabled, nil, id, tostring(id) .. '. ' .. label)
        end
    end
    local last, lastType
    if ChatFrameUtil and ChatFrameUtil.GetLastTellTarget then
        last, lastType = ChatFrameUtil.GetLastTellTarget()
    elseif ChatEdit_GetLastTellTarget then last, lastType = ChatEdit_GetLastTellTarget() end
    add(lastType or 'WHISPER', last and last ~= '', last, nil, 'Reply: ' .. tostring(last or ''))
    if UnitIsPlayer('target') and UnitIsFriend('player', 'target') then
        local name = GetUnitName('target', true)
        add('WHISPER', name ~= nil, name, nil, 'Whisper: ' .. tostring(name))
    end
    return result
end

function Input:DestinationAvailable(draft)
    draft = draft or self:CaptureDraft()
    if not draft then return false end
    local kind = draft.chatType
    if kind == 'PARTY' then return IsInGroup()
    elseif kind == 'RAID' then return IsInRaid()
    elseif kind == 'GUILD' or kind == 'OFFICER' then return IsInGuild()
    elseif kind == 'INSTANCE_CHAT' then
        return LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
    elseif kind == 'WHISPER' or kind == 'BN_WHISPER' then
        return draft.target ~= nil and draft.target ~= ''
    elseif kind == 'CHANNEL' then
        local id = GetChannelName(draft.channel or 0)
        return id and id > 0
    end
    return true
end

function Input:SendPhrase(phrase, destination)
    return self:SubmitPhrase(phrase, destination)
end

function Input:SelectDestination(destination)
    local frame = self:GetEditBox()
    if not frame then return end
    local kind = destination.chatType
    local current = get(frame, 'GetChatType', 'chatType')
    local matches = current == kind
    if kind == 'WHISPER' or kind == 'BN_WHISPER' then
        matches = matches and get(frame, 'GetTellTarget', 'tellTarget') == destination.target
    elseif kind == 'CHANNEL' then
        matches = matches and get(frame, 'GetChannelTarget', 'channelTarget') == destination.channel
    end
    if matches then return end

    -- Let Blizzard's parser own its chatType/channelTarget attributes when
    -- selecting a normal chat channel, just as it does for physical typing.
    local command = kind == 'CHANNEL' and destination.channel and ('/' .. tostring(destination.channel))
        or (kind ~= 'WHISPER' and kind ~= 'BN_WHISPER' and _G['SLASH_' .. kind .. '1'])
    if command and ExecuteFrameScript then
        local text, cursor = frame:GetText(), frame:GetCursorPosition()
        frame:SetText(command .. ' ')
        ExecuteFrameScript(frame, 'OnSpacePressed')
        frame:SetText(text)
        frame:SetCursorPosition(cursor)
        return
    end
    set(frame, 'SetChatType', 'chatType', destination.chatType)
    set(frame, 'SetTellTarget', 'tellTarget', destination.target)
    set(frame, 'SetChannelTarget', 'channelTarget', destination.channel)
    self:UpdateDestinationHeader()
end

function Input:GetLanguages()
    local result = {}
    if not GetNumLanguages or not GetLanguageByIndex then return result end
    for index = 1, GetNumLanguages() do
        local name, id = GetLanguageByIndex(index)
        if type(name) == 'string' and name ~= '' and type(id) == 'number'
            and (not C_ChatInfo or not C_ChatInfo.CanPlayerSpeakLanguage
                or C_ChatInfo.CanPlayerSpeakLanguage(id)) then
            result[#result + 1] = { name = name, id = id, label = name }
        end
    end
    return result
end

function Input:GetLanguage()
    local frame = self:GetEditBox()
    if frame and frame.languageID ~= nil then
        if frame.language and frame.language ~= '' then return frame.language, frame.languageID end
        for _, entry in ipairs(self:GetLanguages()) do
            if entry.id == frame.languageID then return entry.name, entry.id end
        end
    end
    if GetDefaultLanguage then return GetDefaultLanguage() end
    return LANGUAGE or 'Language'
end

function Input:SelectLanguage(language)
    local frame = self:GetEditBox()
    if not frame then return false end
    -- Recheck temporary languages and racial changes before updating the native
    -- edit box. Its send handler already uses languageID for outgoing chat.
    for _, entry in ipairs(self:GetLanguages()) do
        if entry.id == language.id then
            if frame.SetGameLanguage then frame:SetGameLanguage(entry.name, entry.id)
            else
                frame.language, frame.languageID = entry.name, entry.id
                self:UpdateDestinationHeader()
            end
            return true
        end
    end
    return false
end
