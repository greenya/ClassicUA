local _, addon_table = ...

local data_hooks    = addon_table.use("data_hooks") ---@class data_hooks_class
local entries       = addon_table.use("entries") ---@class entries_class
local options       = addon_table.use("options") ---@class options_class
local utils         = addon_table.use("utils") ---@class utils_class

local string_trim = _G.string.trim

data_hooks.preferred_lang = "uk" -- "en" or "uk" only

local translations_cache = {}

local translate_option_by_data_type = {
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

-- zone name in shown language
-- with is_unlogged we skip logging for map markers (town, gossip point) and another addon texts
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
