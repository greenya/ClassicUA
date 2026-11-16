local _, addon_table = ...

local data_hooks    = addon_table.use("data_hooks") ---@class data_hooks_class
local entries       = addon_table.use("entries") ---@class entries_class
local options       = addon_table.use("options") ---@class options_class
local utils         = addon_table.use("utils") ---@class utils_class

local string_trim           = _G.string.trim
local GetQuestID            = _G.GetQuestID
local GetQuestLogSelectedID = _G.GetQuestLogSelectedID

data_hooks.preferred_lang = "uk" -- "en" or "uk" only
data_hooks.original = {
    -- quests
    GetQuestLogTitle                = _G.GetQuestLogTitle,
    GetTitleText                    = _G.GetTitleText,
    GetQuestText                    = _G.GetQuestText,
    GetObjectiveText                = _G.GetObjectiveText,
    GetProgressText                 = _G.GetProgressText,
    GetRewardText                   = _G.GetRewardText,
    GetQuestLogQuestText            = _G.GetQuestLogQuestText,
    GetQuestLogLeaderBoard          = _G.GetQuestLogLeaderBoard,
    -- quest greetings
    GetGreetingText                 = _G.GetGreetingText,
    GetAvailableTitle               = _G.GetAvailableTitle,
    GetActiveTitle                  = _G.GetActiveTitle,
}

local translations_cache = {}

local translate_option_by_data_type = {
    header    = "translate_quest",
    quest     = "translate_quest",
    gossip    = "translate_gossip",
    item_text = "translate_book",
}

data_hooks.set_translation = function (data_type, data_key, text_en, text_uk)
    local cache = translations_cache

    -- the callers hand the result back to the game, so nothing to translate means the original text
    if not text_en or not text_uk or text_en == text_uk then
        return text_en
    end

    local option_key = translate_option_by_data_type[data_type]
    if option_key and not options.can_translate(option_key) then
        return text_en
    end

    if not cache[data_type] then
        cache[data_type] = {}
    end

    if not cache[data_type][data_key] then
        cache[data_type][data_key] = {}
    end

    text_uk = entries.make_optional_text(text_uk, text_en)
    local data = cache[data_type][data_key]
    local text_en_key = string_trim(text_en)
    local pair = data[text_en_key]
    if not pair or pair.en ~= text_en or pair.uk ~= text_uk then
        pair = { en=text_en, uk=text_uk }
        data[text_en_key] = pair
    end
    data[string_trim(text_uk)] = pair

    return data_hooks.preferred_lang == "uk" and text_uk or text_en
end

data_hooks.get_translation = function (data_type, data_key, text, fallback)
    local cache = translations_cache

    if not text or not cache[data_type] or not cache[data_type][data_key] then
        return fallback
    end

    local pair = cache[data_type][data_key][string_trim(text)]

    return pair and pair[data_hooks.preferred_lang] or fallback
end

local function get_quest_log_quest_id(quest_idx_maybe)
    if quest_idx_maybe and quest_idx_maybe > 0 then
        return select(8, data_hooks.original.GetQuestLogTitle(quest_idx_maybe))
    else
        return GetQuestLogSelectedID()
    end
end

local function prepare_data_hooks_for_quests()
    _G.GetQuestLogTitle = function (...)
        local data = { data_hooks.original.GetQuestLogTitle(...) }
        if data and type(data[1]) == "string" and options.can_lookup("translate_quest") then
            local is_header = data[4]
            if is_header then
                local header_title = entries.get_glossary_text(data[1])
                if header_title then
                    data[1] = data_hooks.set_translation("header", "_", data[1], header_title)
                end
            else
                local quest_id = data[8]
                local quest_title = entries.get_quest_title(quest_id) or entries.get_glossary_text(data[1])
                if quest_title then
                    data[1] = data_hooks.set_translation("quest", quest_id, data[1], quest_title)
                end
            end
        end
        return unpack(data)
    end

    _G.GetTitleText = function (...)
        local text = data_hooks.original.GetTitleText(...)
        if type(text) == "string" and options.can_lookup("translate_quest") then
            local quest_id = GetQuestID()
            local text_uk = entries.get_quest_title(quest_id)
            if text_uk then
                text = data_hooks.set_translation("quest", quest_id, text, text_uk)
            end
        end
        return text
    end

    _G.GetQuestText = function (...)
        local text = data_hooks.original.GetQuestText(...)
        if type(text) == "string" and options.can_lookup("translate_quest") then
            local quest_id = GetQuestID()
            local text_uk = entries.get_quest_description(quest_id)
            if text_uk then
                text = data_hooks.set_translation("quest", quest_id, text, text_uk)
            end
        end
        return text
    end

    _G.GetObjectiveText = function (...)
        local text = data_hooks.original.GetObjectiveText(...)
        if type(text) == "string" and options.can_lookup("translate_quest") then
            local quest_id = GetQuestID()
            local text_uk = entries.get_quest_objective(quest_id)
            if text_uk then
                text = data_hooks.set_translation("quest", quest_id, text, text_uk)
            end
        end
        return text
    end

    _G.GetProgressText = function (...)
        local text = data_hooks.original.GetProgressText(...)
        if type(text) == "string" and options.can_lookup("translate_quest") then
            local quest_id = GetQuestID()
            local text_uk = entries.get_quest_progress(quest_id)
            if text_uk then
                text = data_hooks.set_translation("quest", quest_id, text, text_uk)
            end
        end
        return text
    end

    _G.GetRewardText = function (...)
        local text = data_hooks.original.GetRewardText(...)
        if type(text) == "string" and options.can_lookup("translate_quest") then
            local quest_id = GetQuestID()
            local text_uk = entries.get_quest_completion(quest_id)
            if text_uk then
                text = data_hooks.set_translation("quest", quest_id, text, text_uk)
            end
        end
        return text
    end

    _G.GetQuestLogQuestText = function (...)
        local data = { data_hooks.original.GetQuestLogQuestText(...) }
        if data and type(data[1]) == "string" and type(data[2]) == "string" and options.can_lookup("translate_quest") then
            local quest_idx = ...
            local quest_id = get_quest_log_quest_id(quest_idx)
            local description_uk = entries.get_quest_description(quest_id)
            if description_uk then
                data[1] = data_hooks.set_translation("quest", quest_id, data[1], description_uk)
            end
            local objective_uk = entries.get_quest_objective(quest_id)
            if objective_uk then
                data[2] = data_hooks.set_translation("quest", quest_id, data[2], objective_uk)
            end
        end
        return unpack(data)
    end

    _G.GetQuestLogLeaderBoard = function (...)
        local data = { data_hooks.original.GetQuestLogLeaderBoard(...) }
        if data and type(data[1]) == "string" and options.can_lookup("translate_quest") then
            local _, quest_idx = ...
            local quest_id = get_quest_log_quest_id(quest_idx)
            local quest_task_uk = entries.translate_quest_objective(data[1], quest_id)
            if quest_task_uk then
                data[1] = data_hooks.set_translation("quest", quest_id, data[1], quest_task_uk)
            end
        end
        return unpack(data)
    end
end

local function translate_gossip_title(title_en, title_ua)
    if not options.can_translate("translate_gossip") then
        return title_en
    end

    title_ua = title_ua or entries.get_glossary_text(title_en)
    if not title_ua then
        return title_en
    end

    local npc_id = utils.npc_id_from_unit_id("npc")
    if not npc_id then
        return title_ua
    end

    return data_hooks.set_translation("gossip", npc_id, title_en, title_ua) or title_ua
end

local function prepare_data_hooks_for_quest_greetings()
    _G.GetGreetingText = function (...)
        local text = data_hooks.original.GetGreetingText(...)
        if text and options.can_lookup("translate_gossip") then
            local npc_id = utils.npc_id_from_unit_id("npc")
            if npc_id then
                local text_ua = entries.get_gossip_text_for_npc_talk(npc_id, text)
                if text_ua then
                    text = data_hooks.set_translation("gossip", npc_id, text, text_ua) or text_ua
                end
            end
        end
        return text
    end

    _G.GetAvailableTitle = function (...)
        local data = { data_hooks.original.GetAvailableTitle(...) }
        if data and type(data[1]) == "string" and options.can_lookup("translate_gossip") then
            data[1] = translate_gossip_title(data[1])
        end
        return unpack(data)
    end

    _G.GetActiveTitle = function (...)
        local data = { data_hooks.original.GetActiveTitle(...) }
        if data and type(data[1]) == "string" and options.can_lookup("translate_gossip") then
            data[1] = translate_gossip_title(data[1])
        end
        return unpack(data)
    end
end

-- zone name in shown language; dev mode logs missing names even with translation off,
-- but not with is_unlogged: a map marker's name (town, gossip point), another addon's text
data_hooks.translate_zone_text = function (text, is_unlogged)
    if not options.can_lookup("translate_zone") then
        return text
    end

    local text_uk = entries.get_glossary_text(text, text, not is_unlogged and "zone" or nil)
    return options.can_translate("translate_zone") and text_uk or text
end

-- classic clients: territory line, built of translated FACTION_CONTROLLED_TERRITORY, gets its faction translated too:
-- "(Контроль території: Horde)" -> "(Контроль території: Орда)"; nil for other texts
data_hooks.translate_territory_text = function (text)
    local head, tail = FACTION_CONTROLLED_TERRITORY:match("^(.-)%%s(.*)$")
    local faction = head and text:match("^" .. utils.esc(head) .. "(.+)" .. utils.esc(tail) .. "$")
    local faction_uk = faction and options.can_translate("translate_zone") and entries.get_faction_text(faction)
    return faction_uk and head .. faction_uk .. tail
end

data_hooks.prepare = function ()
    -- WoW: Forever runs the retail ui, where secure code that calls a replaced game function gets tainted.
    -- Also, the classic quest log functions these replacements call don't exist there.
    if utils.is_forever then
        return
    end

    prepare_data_hooks_for_quests()
    prepare_data_hooks_for_quest_greetings()
end
