local _, addon_table = ...

local entries  = addon_table.use("entries") ---@class entries_class
local options  = addon_table.use("options") ---@class options_class
local switcher = addon_table.use("switcher") ---@class switcher_class
local utils    = addon_table.use("utils") ---@class utils_class

local pcall       = _G.pcall
local type        = _G.type
local string_find = _G.string.find

-- Read-only API for other addons that show game texts in their own frames (dialog, quest log and tracker addons),
-- which ClassicUA's hooks on the game's frames don't reach.
-- Each function returns our translation, as the game's frame would show it, or nil:
-- for an unknown text, a translation turned off in options, a call before login, or a bad argument.
-- Nothing here changes a frame, a hook, an event or saved variables. A missing text is not logged in dev mode;
-- only broken data of an entry is, as get_entry() does for any caller (an item's or a spell's bad "ref").
-- A function never throws an error.
-- Quest and gossip texts follow the language switch of ClassicUA's windows: nil while it shows the original.
--
--     local quest = ClassicUA_API and ClassicUA_API.GetQuest(GetQuestID())
--     QuestInfoTitleHeader:SetText(quest and quest.title or GetTitleText())

---@class ClassicUA_API
ClassicUA_API = {
    version = 1,
}

local api = ClassicUA_API

-- whether entries.prepare() has run (on PLAYER_LOGIN): it sets the player's faction quests, codes and glossary
local function is_ready()
    local at = addon_table
    return options.account ~= nil and type(at.quest_faction) == "table" and type(at.codes) == "table"
        and type(at.glossary) == "table"
end

-- an id the game gives: a whole positive number
local function is_id(value)
    return not utils.is_secret(value) and type(value) == "number" and value > 0 and value % 1 == 0
end

-- a text the game shows: a string, not empty
local function is_text(value)
    return not utils.is_secret(value) and type(value) == "string" and value ~= ""
end

-- a template that takes its values from the game's lines: "шанс самозцілення {1}#Proc Self Heal {1}"
local function is_template(text)
    return string_find(text, "#", 1, true) or string_find(text, "{%d+}")
end

-- whether ClassicUA's windows show translation, not the original, by their language switch
local function is_uk_shown()
    return switcher.preferred_lang == "uk"
end

-- function that returns nil on a bad call or an error, and nothing before login
local function safe(func)
    local function call(...)
        if is_ready() then
            return func(...)
        end
    end

    return function (...)
        local ok, result1, result2 = pcall(call, ...)
        if ok then
            return result1, result2
        end
    end
end

-- a quest of the player's faction or of both factions; nil for unknown, with no dev log of it
local function find_quest(quest_id)
    local at = addon_table
    return at.quest_faction[quest_id] or at.quest_both[quest_id]
end

-- an entry's name as tooltips show it, before its capital
-- a name with "#" is a template that takes its values from the english name: "гримуар вогняної стріли (Ранг {1})#(Rank {1})";
-- with no english name given, or one that doesn't fit, it is nil
local function get_entry_name(name, name_en)
    if type(name) ~= "string" or name == "" then
        return
    end

    if string_find(name, "#", 1, true) then
        if not is_text(name_en) then
            return
        end
        name = entries.make_entry_text(name, { name_en })
        if type(name) ~= "string" or name == "" or string_find(name, "{%d+}") then
            return
        end
    end

    return name
end

-- whether ClassicUA has prepared its texts (on its PLAYER_LOGIN); until then every function returns nil
api.IsReady = function ()
    local ok, ready = pcall(is_ready)
    return ok and ready or false
end

-- quest texts by quest id, as the quest window shows them; a field with no translation is nil
-- the title is bare: no level before it, no AI icon (isAI tells it)
api.GetQuest = safe(function (quest_id)
    if not is_id(quest_id) or not options.can_translate("translate_quest") or not is_uk_shown() then
        return
    end

    local quest = find_quest(quest_id)
    if not quest then
        return
    end

    return {
        title       = entries.make_text(quest[1]),
        description = entries.make_text(quest[2]),
        objective   = entries.make_text(quest[3]),
        progress    = entries.make_text(quest[4]),
        completion  = entries.make_text(quest[5]),
        isAI        = quest.ai and true or false,
    }
end)

-- one objective line of a quest: "Kobold Vermin slain: 3/8" or "3/8 Kobold Vermin slain"
-- is_count_first is optional: by default the line's own form decides
api.GetQuestObjective = safe(function (quest_id, text, is_count_first)
    if not is_id(quest_id) or not is_text(text) or not options.can_translate("translate_quest") or not is_uk_shown() then
        return
    end

    if type(is_count_first) ~= "boolean" then
        is_count_first = string_find(text, "^%d+/%d+ ") ~= nil
    end

    -- unknown quest is passed as nil: the same glossary lookup, with no dev log of a missing quest
    local text_uk = entries.translate_quest_objective(text, find_quest(quest_id) and quest_id or nil, is_count_first)
    if type(text_uk) == "string" and not is_template(text_uk) then
        return text_uk
    end
end)

-- gossip text by the npc (or object) a unit is, "npc" by default; text and whether it is AI's
local function get_gossip(get_text, text, unit)
    if not is_text(text) or not options.can_translate("translate_gossip") or not is_uk_shown() then
        return
    end

    if unit == nil then
        unit = "npc"
    elseif not is_text(unit) then
        return
    end

    local text_uk, is_ai = get_text(utils.gossip_key_from_unit_id(unit), text, true)
    if type(text_uk) == "string" then
        return text_uk, is_ai and true or false
    end
end

-- npc's text in a gossip or quest greeting window, and whether it is AI's; unit is optional, "npc" by default
api.GetGossipText = safe(function (text, unit)
    return get_gossip(entries.get_gossip_text_for_npc_talk, text, unit)
end)

-- player's reply (gossip option), and whether it is AI's; unit is optional, "npc" by default
api.GetGossipOption = safe(function (text, unit)
    return get_gossip(entries.get_gossip_text_for_player_reply, text, unit)
end)

-- npc's name and title ("Mage Trainer"); both optional: a unit gives a female npc her own name form,
-- the english name the game shows fills a name template
api.GetNpcName = safe(function (npc_id, unit, name_en)
    if not is_id(npc_id) or not options.can_translate("translate_npc") then
        return
    end

    local entry = entries.get_entry("npc", npc_id)
    if type(entry) ~= "table" then
        return
    end

    local name, tag = entries.get_npc_name_and_tag(entry, is_text(unit) and unit or nil)
    name, tag = get_entry_name(name, name_en), get_entry_name(tag)
    if name then
        return utils.cap(name), tag and utils.cap(tag)
    end
end)

-- item's name; the english name (optional) the game shows fills a name template and adds a random suffix ("of the Bear")
api.GetItemName = safe(function (item_id, name_en)
    if not is_id(item_id) or not options.can_translate("translate_item") then
        return
    end

    local entry = entries.get_entry("item", item_id)
    local name = type(entry) == "table" and get_entry_name(entry[1], name_en)
    if not name then
        return
    end

    -- a suffix that fails leaves the name without it
    if is_text(name_en) then
        local ok, suffix_uk = pcall(entries.get_item_suffix, item_id, name_en)
        if ok and type(suffix_uk) == "string" then
            name = name .. " " .. suffix_uk
        end
    end
    return utils.cap(name)
end)

-- spell's name; the english name (optional) the game shows fills a name template
api.GetSpellName = safe(function (spell_id, name_en)
    if not is_id(spell_id) or not options.can_translate("translate_spell") then
        return
    end

    local entry = entries.get_entry("spell", spell_id)
    local name = type(entry) == "table" and get_entry_name(entry[1], name_en)
    return name and utils.cap(name) or nil
end)

-- zone or subzone name: "Elwynn Forest" -> "Ельвиннський ліс"
api.GetZoneName = safe(function (text)
    if not is_text(text) then
        return
    end

    local text_uk = entries.translate_zone_text(text, true)
    if type(text_uk) == "string" and text_uk ~= text and not is_template(text_uk) then
        return text_uk
    end
end)

-- any name the glossary knows (zone, npc, item, spell, quest title, faction...), also in Questie's forms:
-- "[60] Feathermoon Stronghold", "John Smith (Wind Rider Master)"
-- the glossary keeps all kinds of names in one table, with no kind of each, so only "disable all translation"
-- turns it off, not an option of one kind (npc names, zones and others)
api.GetText = safe(function (text)
    if not is_text(text) or not options.can_translate() then
        return
    end

    local text_uk = entries.get_glossary_text(text)
    if type(text_uk) == "string" and not is_template(text_uk) then
        return text_uk
    end
end)
