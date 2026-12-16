local _, addon_table = ...

local api     = addon_table.use("api") ---@class api_class
local dev_log = addon_table.use("dev_log") ---@class dev_log_class
local entries = addon_table.use("entries") ---@class entries_class
local options = addon_table.use("options") ---@class options_class
local utils   = addon_table.use("utils") ---@class utils_class

local pcall         = _G.pcall
local print         = _G.print
local tostring      = _G.tostring
local type          = _G.type
local string_find   = _G.string.find
local string_gmatch = _G.string.gmatch

-- Read-only API for other addons that show game texts in their own frames (dialog, quest log and tracker addons),
-- which ClassicUA's hooks on the game's frames don't reach.
-- The global ClassicUA_API appears once our texts are prepared (on PLAYER_LOGIN): if it is there, it is ready.
-- Each function returns our translation, as the game's frame would show it, or nil:
-- for an unknown text, a translation turned off in options, a text with an optional block and no english text,
-- or a bad argument.
-- The language switch of ClassicUA's windows doesn't apply here: it belongs to those windows.
-- Nothing here changes a frame, a hook, an event or saved variables. A missing text is not logged in dev mode;
-- only broken data of an entry is, as get_entry() does for any caller (an item's or a spell's bad "ref").
-- A function never throws an error: a caught one goes to the dev log in dev mode.
--
--     local title = ClassicUA_API and ClassicUA_API.GetQuestTitle(GetQuestID())
--     QuestInfoTitleHeader:SetText(title or GetTitleText())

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

-- an optional block, which only the original text resolves: "Ми вирушаємо [за {1} хвилин#We leave in {1} minute]."
local function has_optional_block(text)
    for block in string_gmatch(text, "%[(.-)%]") do
        if string_find(block, "#", 1, true) then
            return true
        end
    end
    return false
end

-- function that returns nil on an error, logging it in dev mode
-- passes on exactly what the function returned: an added nil breaks table.insert(t, ClassicUA_API.GetZoneName(z))
local function pass_on(ok, ...)
    if ok then
        return ...
    end
    pcall(dev_log.issue, "помилка в ClassicUA_API: " .. tostring((...)))
end

local function safe(func)
    return function (...)
        return pass_on(pcall(func, ...))
    end
end

-- a quest of the player's faction or of both factions; nil for unknown, with no dev log of it
local function find_quest(quest_id)
    local at = addon_table
    return at.quest_faction[quest_id] or at.quest_both[quest_id]
end

-- a quest's text by its field (1 title ... 5 completion), and whether it is AI's
-- a text with an optional block needs the english text the game shows; without it, it is nil
local function get_quest_text(field, quest_id, text_en)
    if not is_id(quest_id) or (text_en ~= nil and not is_text(text_en))
        or not options.can_translate("translate_quest") then
        return
    end

    local quest = find_quest(quest_id)
    local text = quest and entries.make_text(quest[field])
    if type(text) ~= "string" or text == "" then
        return
    end

    if has_optional_block(text) then
        if not text_en then
            return
        end
        text = entries.make_optional_text(text, text_en)
        if type(text) ~= "string" or text == "" or string_find(text, "{%d+}") then
            return
        end
    end

    return text, quest.ai and true or false
end

-- gossip text by the npc (or object) a unit is, "npc" by default; text and whether it is AI's
local function get_gossip(get_text, text, unit)
    if not is_text(text) or not options.can_translate("translate_gossip") then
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

-- quest texts by quest id, as the quest window shows them, and whether AI translated them;
-- the title is bare: no level before it, no AI icon
local function GetQuestTitle(quest_id)
    return get_quest_text(1, quest_id)
end

local function GetQuestDescription(quest_id, text_en)
    return get_quest_text(2, quest_id, text_en)
end

local function GetQuestObjective(quest_id, text_en)
    return get_quest_text(3, quest_id, text_en)
end

local function GetQuestProgress(quest_id, text_en)
    return get_quest_text(4, quest_id, text_en)
end

local function GetQuestCompletion(quest_id, text_en)
    return get_quest_text(5, quest_id, text_en)
end

-- one objective line of a quest: "Kobold Vermin slain: 3/8" or "3/8 Kobold Vermin slain"
-- is_count_first is optional: by default the line's own form decides
local function GetQuestObjectiveLine(quest_id, text, is_count_first)
    if not is_id(quest_id) or not is_text(text) or not options.can_translate("translate_quest") then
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
end

-- npc's text in a gossip or quest greeting window, and whether it is AI's; unit is optional, "npc" by default
local function GetGossipText(text, unit)
    return get_gossip(entries.get_gossip_text_for_npc_talk, text, unit)
end

-- player's reply (gossip option), and whether it is AI's; unit is optional, "npc" by default
local function GetGossipOption(text, unit)
    return get_gossip(entries.get_gossip_text_for_player_reply, text, unit)
end

-- npc's name and title ("Mage Trainer"); both optional: a unit gives a female npc her own name form,
-- the english name the game shows fills a name template
local function GetNpcName(npc_id, unit, name_en)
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
end

-- item's name; the english name (optional) the game shows fills a name template and adds a random suffix ("of the Bear")
local function GetItemName(item_id, name_en)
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
end

-- spell's name; the english name (optional) the game shows fills a name template
local function GetSpellName(spell_id, name_en)
    if not is_id(spell_id) or not options.can_translate("translate_spell") then
        return
    end

    local entry = entries.get_entry("spell", spell_id)
    local name = type(entry) == "table" and get_entry_name(entry[1], name_en)
    if name then
        return utils.cap(name)
    end
end

-- zone or subzone name: "Elwynn Forest" -> "Ельвиннський ліс"
local function GetZoneName(text)
    if not is_text(text) then
        return
    end

    local text_uk = entries.translate_zone_text(text, true)
    if type(text_uk) == "string" and text_uk ~= text and not is_template(text_uk) then
        return text_uk
    end
end

-- world object's name (a chest, a quest board, a book's object): "Wanted Poster" -> "Оголошення про розшук"
-- objects show in tooltips, books and quest boards under their own options, so only "disable all translation"
-- turns it off
local function GetObjectName(text)
    if not is_text(text) or not options.can_translate() then
        return
    end

    local text_uk = entries.get_object_text(text)
    if type(text_uk) == "string" and text_uk ~= "" and not is_template(text_uk) then
        return text_uk
    end
end

---@class ClassicUA_API
local ClassicUA_API = {
    -- increments when the API changes
    version = 1,

    GetQuestTitle           = safe(GetQuestTitle),
    GetQuestDescription     = safe(GetQuestDescription),
    GetQuestObjective       = safe(GetQuestObjective),
    GetQuestProgress        = safe(GetQuestProgress),
    GetQuestCompletion      = safe(GetQuestCompletion),
    GetQuestObjectiveLine   = safe(GetQuestObjectiveLine),
    GetGossipText           = safe(GetGossipText),
    GetGossipOption         = safe(GetGossipOption),
    GetNpcName              = safe(GetNpcName),
    GetItemName             = safe(GetItemName),
    GetSpellName            = safe(GetSpellName),
    GetZoneName             = safe(GetZoneName),
    GetObjectName           = safe(GetObjectName),
}

-- called at the end of entries.prepare(): from now on other addons see ClassicUA_API
api.prepare = function ()
    if _G.ClassicUA_API then
        print("[ClassicUA] api.prepare called incorrectly")
        return
    end

    _G.ClassicUA_API = ClassicUA_API
end
