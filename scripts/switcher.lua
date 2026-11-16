local _, addon_table = ...

local entries  = addon_table.use("entries") ---@class entries_class
local options  = addon_table.use("options") ---@class options_class
local switcher = addon_table.use("switcher") ---@class switcher_class

local string_trim = _G.string.trim

-- Language switchers of quest, gossip and book windows show translated texts or original.
-- Translated text is kept here with the game's, by its type and key (quest, npc or book id), so a switch swaps it.

switcher.preferred_lang = "uk" -- "en" or "uk" only

local translations_cache = {}

local translate_option_by_data_type = {
    quest     = "translate_quest",
    gossip    = "translate_gossip",
    item_text = "translate_book",
}

switcher.set_translation = function (data_type, data_key, text_en, text_uk)
    local cache = translations_cache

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

    return switcher.preferred_lang == "uk" and text_uk or text_en
end

switcher.get_translation = function (data_type, data_key, text)
    local cache = translations_cache

    if not text or not cache[data_type] or not cache[data_type][data_key] then
        return nil
    end

    local pair = cache[data_type][data_key][string_trim(text)]

    return pair and pair[switcher.preferred_lang]
end
