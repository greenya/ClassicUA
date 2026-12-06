local _, addon_table = ...

local assets        = addon_table.use("assets") ---@class assets_class
local dev_log       = addon_table.use("dev_log") ---@class dev_log_class
local entries       = addon_table.use("entries") ---@class entries_class
local options       = addon_table.use("options") ---@class options_class
local tooltip_core  = addon_table.use("tooltip_core") ---@class tooltip_core_class
local tooltip_items = addon_table.use("tooltip_items") ---@class tooltip_items_class
local utils         = addon_table.use("utils") ---@class utils_class

local C_Item               = _G.C_Item
local C_Spell              = _G.C_Spell
local RETRIEVING_ITEM_INFO = _G.RETRIEVING_ITEM_INFO
local string_find          = _G.string.find

-- -----------------------------
-- [ the addition style: items ]
-- -----------------------------

tooltip_items.add_item_entry_to_tooltip = function (tooltip, entry, entry_id, sub_item_depth)
    sub_item_depth = sub_item_depth or 1
    if sub_item_depth > 4 then
        if options.account.dev_mode then
            local msg = "переповнення sub_item_depth"
            dev_log.issue_entry("item", entry_id, msg)
            tooltip:AddLine("ПОМИЛКА: " .. msg, 1, 1, .25)
        end
        return
    end

    local prefix = sub_item_depth == 1 and assets.icon_ua_inline .. " " or ""
    local name_en = sub_item_depth == 1 and utils.tooltip_title_line(tooltip)
    tooltip:AddLine(prefix .. tooltip_core.get_item_heading(tooltip, entry, entry_id, name_en), 1, 1, 1)

    tooltip_core.add_line_to_tooltip(tooltip, entry.desc, "TEXT", 1, 1, 1)
    for _, effect in ipairs(tooltip_core.item_effects) do
        tooltip_core.add_line_to_tooltip(tooltip, entry[effect.field], effect.template, 0, 1, 0, true, entry_id)
    end

    if entry.recipe_result_item then
        if tonumber(entry_id) ~= tonumber(entry.recipe_result_item) then
            local rr_item = entries.get_entry("item", entry.recipe_result_item)
            if rr_item then
                tooltip:AddLine(" ")
                tooltip_items.add_item_entry_to_tooltip(tooltip, rr_item, entry.recipe_result_item, sub_item_depth + 1)
            elseif options.account.dev_mode then
                dev_log.issue_entry("item", entry_id, "невірне значення recipe_result_item " .. tostring(entry.recipe_result_item))
                tooltip:AddLine("recipe_result_item#" .. tostring(entry.recipe_result_item), 1, 1, 1)
            end
        elseif options.account.dev_mode then
            local msg = "значення recipe_result_item ідентичне entry_id"
            dev_log.issue_entry("item", entry_id, msg)
            tooltip:AddLine("recipe_result_item#" .. tostring(entry_id), 1, 1, 1)
            tooltip:AddLine("ПОМИЛКА: " .. msg, 1, 1, .25)
        end
    end

    tooltip_core.add_line_to_tooltip(tooltip, entry.flavor, "\"TEXT\"", 1, 0.82, 0)
end

-- --------------------------------
-- [ the replace style: item sets ]
-- --------------------------------

-- a set's bonus it doesn't give yet names its pieces, "(4) Set: ...", one it gives doesn't, "Set: ..."
local set_bonus_keys = { "ITEM_SET_BONUS_GRAY", "ITEM_SET_BONUS" }
local set_bonus_patterns

-- a bonus's text with its numbers replaced with N, as a set's line can show "1.0%" where its spell's description has "1%"
local function get_bonus_shape(text)
    return (utils.strip_color_codes(text):gsub("%d[%d.,]*", "N"):gsub("%s+", " "):match("^ ?(.-) ?$"))
end

-- the bonus a set's line shows: a gray one is the first with its pieces, a green one the next in the set's order
local function find_set_bonus(item_set, used, pieces, bonus_en)
    local first, is_tied
    for i, bonus in ipairs(item_set.bonuses) do
        if not used[i] and bonus[1] == (pieces or bonus[1]) then
            pieces = bonus[1]
            if first then
                is_tied = true
                break
            end
            first = i
        end
    end

    -- Clients order bonuses for the same pieces differently, so those go by their spells' descriptions.
    if is_tied then
        local shape = get_bonus_shape(bonus_en)
        for i, bonus in ipairs(item_set.bonuses) do
            local description = not used[i] and bonus[1] == pieces and tooltip_core.get_spell_description(bonus[2])
            if description and get_bonus_shape(description) == shape then
                return i
            end
        end
    end
    return first
end

-- the set's lines from first to last: its name with the pieces worn, its pieces' names, each bonus as its spell's description
-- Names keep indents and colors the game put around them
-- "Dreamwalker Raiment (2/9)" -> "Вбрання сноходця (2/9)", "(4) Set: ..." -> "(4) Комплект: ..."
local function add_item_set_texts(texts, item_set, lines_en, first, last)
    if not set_bonus_patterns then
        set_bonus_patterns = {}
        for i, key in ipairs(set_bonus_keys) do
            set_bonus_patterns[i] = utils.format_patterns(_G[key])[1]
        end
    end

    local names = { [item_set.en] = utils.cap(item_set[1]) }
    for _, id in ipairs(item_set.items) do
        local item = entries.get_entry("item", id)
        if item and item[1] and item.en then
            names[item.en] = utils.cap(item[1])
        end
    end

    local used = {}
    for i = first, last do
        local text = lines_en[i]
        local bare = utils.strip_color_codes(text):match("^%s*(.-)%s*$")
        local name_en = bare:match("^(.-) %(%d+/%d+%)$") or bare
        local spliced = names[name_en] and utils.splice(text, name_en, names[name_en])
        if spliced then
            texts[i] = spliced
        else
            for kind, pattern in ipairs(set_bonus_patterns) do
                local captures = { text:match(pattern.pattern) }
                if #captures == #pattern.order then
                    local pieces = kind == 1 and tonumber(captures[1]) or nil
                    local index = find_set_bonus(item_set, used, pieces, captures[#captures])
                    local bonus = index and item_set.bonuses[index]
                    if index then
                        used[index] = true
                    end
                    local spell = bonus and entries.get_entry("spell", bonus[2])
                    local text_uk = spell and tooltip_core.get_entry_texts({ text }, spell[2])[1]
                    local format_uk = addon_table.string_tooltip[set_bonus_keys[kind]]
                    if text_uk and format_uk then
                        texts[i] = pieces and format_uk:format(pieces, text_uk) or format_uk:format(text_uk)
                    end
                    break
                end
            end
        end
    end
end

-- ----------------------------
-- [ the replace style: items ]
-- ----------------------------

-- "Use: ... (30 Secs Cooldown)" -> " (Відновлення: 30 с)", the game's when we have none
local function get_cooldown_text(text)
    local cooldown = text:match(" (%([^()]+%))$")
    local cooldown_uk = cooldown and entries.translate_string_text(cooldown)
    return cooldown and " " .. (cooldown_uk or cooldown) or ""
end

-- Toy's use line is the game's "Use: Adds this toy to your Toy Box.". Its actual effect comes later and checked against item's spell description.
local function get_toy_effect(item_id)
    local _, spell_id = C_Item.GetItemSpell(item_id)
    local description = spell_id and C_Spell.GetSpellDescription(spell_id)
    if description and not utils.is_secret(description) and description ~= "" then
        return description
    end
end

-- Next text of an effect that fits the line, with numbers from it. One made from english ("…#Restores {1} mana") fits only a line with that english.
-- Returns whether one did, and the text (false when its spell has no text)
local function take_effect_text(found, line)
    for index = found.count + 1, #found.contents do
        local text_uk = tooltip_core.get_entry_texts({ line }, found.contents[index], true, found.entry_id)[1]
        if not (text_uk and string_find(text_uk, "{%d+}")) then
            found.count = index
            return true, text_uk
        end
    end
    return false
end

-- Item entry lists its effects in the game's order, so a line takes the next text of its kind that fits it.
-- A line none fits tries fallback_effects; one still unfit is left to the game's phrases.
-- Returns entry's effects with count of texts taken.
local function add_effect_texts(texts, entry, entry_id, lines_en, first, last, fallback_effects)
    local effects = {}
    for _, effect in ipairs(tooltip_core.item_effects) do
        local content = entry[effect.field]
        local contents = type(content) == "table" and content or { content }
        effects[effect] = { contents = contents, count = 0, entry_id = entry_id }
    end
    local flavor = tooltip_core.get_entry_texts(lines_en, entry.flavor)[1]
    local toy_effect

    for i = first, last do
        local text = lines_en[i]
        if text == _G.ITEM_TOY_ONUSE then
            toy_effect = get_toy_effect(entry_id)
        else
            local is_toy_effect = toy_effect and text:sub(1, #toy_effect) == toy_effect
            for _, effect in ipairs(tooltip_core.item_effects) do
                local is_toy_use = is_toy_effect and effect.field == "use"
                if is_toy_use or text:sub(1, #effect.prefix) == effect.prefix then
                    local is_found, text_uk = take_effect_text(effects[effect], text)
                    if not is_found and fallback_effects then
                        is_found, text_uk = take_effect_text(fallback_effects[effect], text)
                    end
                    if is_found then
                        local template = is_toy_use and "TEXT" or effect.template
                        texts[i] = text_uk and tooltip_core.fill_template(template, text_uk) .. get_cooldown_text(text)
                    end
                end
            end
        end
        if flavor and text:find('^".*"$') then
            texts[i] = '"' .. flavor .. '"'
        end
    end
    return effects
end

-- the line with the made item's name in recipes, with everything around the name: color, tbc's line break before it
local function find_result_item_line(lines_en, first_line, name_en)
    for i = first_line, #lines_en do
        local text = lines_en[i]
        local from, to = text:find(name_en, 1, true)
        if from and utils.strip_color_codes(text):match("^%s*(.-)%s*$") == name_en then
            return i, text:sub(1, from - 1), text:sub(to + 1)
        end
    end
end

local function add_item_texts(texts, entry, entry_id, lines_en, first, last, fallback_effects)
    local effects = entry and add_effect_texts(texts, entry, entry_id, lines_en, first, last, fallback_effects)
    local item_set = entries.get_item_set(entry_id)
    if item_set then
        add_item_set_texts(texts, item_set, lines_en, first, last)
    end
    return effects
end

-- our texts by line index, made from the english lines: our texts take their numbers from them
tooltip_items.get_item_texts = function (entry, entry_id, lines_en, title_index)
    local texts = {}
    local first_line = (title_index or 0) + 1

    -- not cached yet: the game builds the tooltip anew once it has the item
    if title_index and lines_en[title_index] == RETRIEVING_ITEM_INFO then
        texts[title_index] = tooltip_core.translate_line(RETRIEVING_ITEM_INFO)
        return texts
    end

    if entry and title_index then
        texts[title_index] = tooltip_core.get_item_heading(lines_en, entry, entry_id, lines_en[title_index])
    end

    local result_id = entry and entry.recipe_result_item
    local result = result_id and result_id ~= entry_id and entries.get_entry("item", result_id)
    local result_line, before_name, after_name
    if result then
        -- the client's own name: later clients corrected some items ("Alchemists' Stone" -> "Alchemist's Stone")
        local result_name_en = C_Item.GetItemNameByID(result_id) or result.en
        result_line, before_name, after_name = find_result_item_line(lines_en, first_line, result_name_en)
    elseif result_id and options.account.dev_mode then
        dev_log.issue_entry("item", entry_id, result_id == entry_id and "значення recipe_result_item ідентичне entry_id"
            or "невірне значення recipe_result_item " .. tostring(result_id))
    end

    -- Recipe tooltip shows both own lines and the made item's lines starting from its name. Each part takes the texts of its own entry;
    -- WoW: Forever puts the recipe's own effects under the made item's lines, and they take the recipe's texts left.
    local last_own_line = result_line and result_line - 1 or #lines_en
    local own_effects = add_item_texts(texts, entry, entry_id, lines_en, first_line, last_own_line)
    if result_line then
        local name_uk = tooltip_core.get_item_heading(lines_en, result)
        texts[result_line] = name_uk and before_name .. name_uk .. after_name
        add_item_texts(texts, result, result_id, lines_en, result_line + 1, #lines_en, utils.is_forever and own_effects)
    end
    return texts
end

tooltip_items.replace_item_lines = function (tooltip, entry, entry_id, first_phrase_line)
    local lines_en = tooltip_core.get_lines_en(tooltip)
    local title_index = tooltip_core.get_title_line_index(lines_en)
    local is_replaced = tooltip_core.replace_lines(tooltip, tooltip_items.get_item_texts(entry, entry_id, lines_en, title_index))
    return tooltip_core.replace_string_lines(tooltip, first_phrase_line or title_index + 1) or is_replaced
end

-- the classic clients: the lines the game adds after we translated an item's tooltip:
-- stat changes under comparison, recipe reagents, set bonuses whose spells hadn't loaded yet, get the item's texts and our phrases, as the first lines did
tooltip_items.replace_late_lines = function (tooltip)
    local claim = tooltip.classicua
    local replaced_lines = claim.replaced_lines
    if replaced_lines and tooltip:NumLines() > replaced_lines then
        claim.replaced_lines = tooltip:NumLines()
        -- the width before translating: lay_out() fits the box by the change where it can't call Show()
        local width = tooltip_core.get_lines_width(tooltip)
        local id = claim.entry_id
        -- the game's phrases only in the new lines, as the lines before them have been tried
        if tooltip_items.replace_item_lines(tooltip, entries.get_entry("item", id), id, replaced_lines + 1) and tooltip:IsShown() then
            tooltip_core.lay_out(tooltip, width)
        end
    end
end

tooltip_items.translate_item_line = function (text)
    return tooltip_core.translate_line(text) or entries.translate_names(text)
end
