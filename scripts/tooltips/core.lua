local _, addon_table = ...

local dev_log      = addon_table.use("dev_log") ---@class dev_log_class
local entries      = addon_table.use("entries") ---@class entries_class
local options      = addon_table.use("options") ---@class options_class
local tooltip_core = addon_table.use("tooltip_core") ---@class tooltip_core_class
local tooltips     = addon_table.use("tooltips") ---@class tooltips_class
local utils        = addon_table.use("utils") ---@class utils_class

local C_Spell               = _G.C_Spell
local Enum                  = _G.Enum
local GameTooltip           = _G.GameTooltip
local GetBindLocation       = _G.GetBindLocation
local GetNumGroupMembers    = _G.GetNumGroupMembers
local GetNumSubgroupMembers = _G.GetNumSubgroupMembers
local IsAltKeyDown          = _G.IsAltKeyDown
local IsControlKeyDown      = _G.IsControlKeyDown
local IsInRaid              = _G.IsInRaid
local IsShiftKeyDown        = _G.IsShiftKeyDown
local UIParent              = _G.UIParent
local UnitExists            = _G.UnitExists
local UnitName              = _G.UnitName

local HOME_CODE = "{домівка}"

tooltips.styles = {
    { key = "replacement", label = "Заміна" },
    { key = "addition",    label = "Доповнення" },
}

tooltips.original_keys = {
    { key = "ALT",      label = "Alt" },
    { key = "CTRL",     label = "Ctrl" },
    { key = "SHIFT",    label = "Shift" },
}

local is_original_key_down = { ALT = IsAltKeyDown, CTRL = IsControlKeyDown, SHIFT = IsShiftKeyDown }

local item_effects = {
    { field = "equip",  prefix = _G.ITEM_SPELL_TRIGGER_ONEQUIP .. " ",  template = "При спорядженні: TEXT" },
    { field = "hit",    prefix = _G.ITEM_SPELL_TRIGGER_ONPROC .. " ",   template = "Шанс при влучанні: TEXT" },
    { field = "use",    prefix = _G.ITEM_SPELL_TRIGGER_ONUSE .. " ",    template = "Використання: TEXT" },
}

local known_tooltips = {}

local function resolve_hearthstone_location(text)
    if not text:find(HOME_CODE, 1, true) then
        return text
    end

    local home = GetBindLocation()
    return (text:gsub(HOME_CODE, entries.get_glossary_text(home, home, "zone")))
end

local function get_entry_texts(tooltip, content, content_can_be_spell_id, parent_item_id)
    local texts = {}
    if not content then
        return texts
    end

    local lines = type(content) == "table" and content or { content }
    for i = 1, #lines do
        local text = lines[i]

        if content_can_be_spell_id and type(text) == "number" then
            local spell_id = text
            local spell_entry = entries.get_entry("spell", spell_id)
            if spell_entry then
                text = false
                local spell_desc = entries.make_entry_text(spell_entry[2], tooltip)
                if spell_desc then
                    text = entries.make_entry_text(spell_desc, tooltip)
                    text = utils.cap(text)
                end
            elseif options.account.dev_mode and parent_item_id then
                dev_log.issue_entry("item", parent_item_id, "невірне id закляття " .. tostring(spell_id))
                text = "spell#" .. tostring(spell_id)
            else
                text = false
            end
        else
            text = entries.make_entry_text(text, tooltip)
            text = utils.cap(text)
        end

        texts[i] = text and resolve_hearthstone_location(text) or false
    end
    return texts
end

local function fill_template(template, text)
    return (template:gsub("TEXT", text:gsub("%%", "%%%%"), 1))
end

-- a spell's description as its tooltip shows it, plural codes chosen, nil when it is secret
local function get_spell_description(spell_id)
    local description = C_Spell.GetSpellDescription(spell_id)
    return type(description) == "string" and not utils.is_secret(description) and utils.render_plurals(description) or nil
end

local function add_line_to_tooltip(tooltip, content, template, r, g, b, content_can_be_spell_id, parent_item_id)
    for _, text in ipairs(get_entry_texts(tooltip, content, content_can_be_spell_id, parent_item_id)) do
        if text then
            tooltip:AddLine(fill_template(template, text), r, g, b, true)
        end
    end
end

local function get_item_heading(source, entry, item_id, name_en)
    local heading = entries.make_entry_text(entry[1], source)
    local suffix_uk = heading and name_en and entries.get_item_suffix(item_id, name_en)
    if suffix_uk then
        heading = heading .. " " .. suffix_uk
    end
    return heading and utils.cap(heading)
end

-- ---------------------
-- [ the replace style ]
-- ---------------------

-- Our texts go into the game's own lines
-- Each line we change is kept in tooltip.classicua.lines as { game's text, our text }, so the modifier key can show original text
-- The world under the cursor (an object, a corpse, the minimap's points) goes by the style of the rest of the tooltips.
local style_options = { item = "tooltip_style_item", spell = "tooltip_style_spell", npc = "tooltip_style_npc", world = "tooltip_style_other" }
local style_kinds = { item = "item", spell = "spell", sod_engraving = "spell", npc = "npc" }
local line_sides = { "TextLeft", "TextRight" }

local function is_replacement_style(kind)
    return options.account[style_options[kind]] == "replacement"
end

-- whether any kind of tooltip uses the replace style, so the modifier key has lines to switch
local function is_any_replacement_style()
    return is_replacement_style("item") or is_replacement_style("spell")
    or is_replacement_style("npc") or is_replacement_style("world")
end

local function is_original_shown()
    local is_down = is_original_key_down[options.account.tooltip_original_key]
    return is_down and is_down() or false
end

local function is_line_replaced(tooltip, font_string)
    local texts = tooltip.classicua.lines[font_string]
    if not texts then
        return false
    end

    -- WoW: Forever adds its lines anew on every build
    if utils.is_forever then
        return true
    end

    local text = font_string:GetText()
    if text == texts[2] or text == texts[1] and is_original_shown() then
        return true
    end
    tooltip.classicua.lines[font_string] = nil
    return false
end

local function replace_line(tooltip, font_string, text_uk)
    local text_en = font_string and font_string:GetText()
    -- a translation with a value left unfilled ("{1}": none in the game's line) leaves the game's line as it is
    if not text_uk or text_uk:find("{%d+}") or not text_en or text_en == text_uk or is_line_replaced(tooltip, font_string) then
        return false
    end

    tooltip.classicua.lines[font_string] = { text_en, text_uk }
    if not is_original_shown() then
        font_string:SetText(text_uk)
    end
    return true
end

local function get_title_line_index(lines_en)
    return #lines_en > 1 and lines_en[1] == _G.CURRENTLY_EQUIPPED and 2 or 1
end

-- the game's text of every line: a line we replaced keeps it in tooltip.classicua.lines, for a pass over lines the game added later
local function get_lines_en(tooltip)
    local lines = {}
    local name = tooltip:GetName()
    local replaced = tooltip.classicua.lines
    for i = 1, tooltip:NumLines() do
        local font_string = _G[name .. "TextLeft" .. i]
        local text = font_string:GetText() or ""
        local texts = replaced[font_string]
        lines[i] = texts and (text == texts[2] or text == texts[1]) and texts[1] or text
    end
    return lines
end

local function replace_lines(tooltip, texts)
    local name = tooltip:GetName()
    local is_replaced = false
    for i, text_uk in pairs(texts) do
        is_replaced = replace_line(tooltip, _G[name .. "TextLeft" .. i], text_uk) or is_replaced
    end
    return is_replaced
end

-- a stat change under a comparison: the colored number stays. A socket keeps its icon (tbc).
-- "|cff20ff20+25|r Armor" -> "|cff20ff20+25|r броня", "|cff20ff20+1|r [icon] Yellow Socket" -> "|cff20ff20+1|r [icon] жовте гніздо"
local function translate_stat_change(text)
    -- the number's color is a hex code, or a named one ("|cnGREEN_FONT_COLOR:+25|r")
    local number, stat = text:match("^(|c%x%x%x%x%x%x%x%x[%+%-][%d%.,]+|r) (.+)$")
    if not number then
        number, stat = text:match("^(|cn[%w_]+:[%+%-][%d%.,]+|r) (.+)$")
    end
    if not stat then
        return
    end

    local icon, name = stat:match("^(|T.-|t%s*)(.+)$")
    local stat_uk = entries.translate_string_text(name or stat)
    return stat_uk and number .. " " .. (icon or "") .. stat_uk
end

-- an item's effect that is one of the game's phrases; an effect from the item's entry is translated already (add_effect_texts)
-- "Equip: Improves hit rating by 10." (tbc) -> "При спорядженні: Збільшує показник влучності на 10."
local function translate_effect_line(text)
    for _, effect in ipairs(item_effects) do
        if text:sub(1, #effect.prefix) == effect.prefix then
            local text_uk = entries.translate_string_text(text:sub(#effect.prefix + 1))
            return text_uk and fill_template(effect.template, utils.cap(text_uk))
        end
    end
end

-- tooltip_texts are lowercase as inside a line: "Sword" -> "Меч", "Requires Level 60" -> "Потрібний рівень: 60"
-- The spaces and line breaks a line starts with stay before the translation: tbc spaces a recipe's reagents from the lines above with "\n".
-- The spaces it ends with stay after it.
-- A color around the whole line stays around the translation too; the line is tried with it first, as a phrase may have its own ("|cff00ff00<Made by %s>|r").
-- tbc colors a socketed gem's line: "|cffffffff+5 Agility and +7 Stamina|r"; a tag of SoD items has a space for a zero in its color: "|cFFFFAC 0Core Forged|r"
-- With is_female, a race or a class in the line takes a woman's form (a player's level line).
local function translate_line(text, is_female)
    local space, rest = text:match("^(%s+)(.+)$")
    if space then
        local rest_uk = translate_line(rest, is_female)
        return rest_uk and space .. rest_uk
    end

    -- a whole line before the "Equip:" rule: forever's own phrases include "Equip:" ("Equip: +%1$d Attack Power."), tbc's don't
    local text_uk = translate_stat_change(text) or entries.translate_string_text(text, is_female) or translate_effect_line(text)
    if text_uk then
        return utils.cap(text_uk)
    end

    -- the spaces it ends with, once the whole line found nothing: a phrase may end with a space of its own
    local core, trailing = text:match("^(.-%S)(%s+)$")
    if core then
        local core_uk = translate_line(core, is_female)
        return core_uk and core_uk .. trailing
    end

    -- several lines in one, each translated on its own: meta gems list conditions that way:
    --   "|cff808080Requires at least 2 Red gems|r\n  |cff808080Requires at least 2 Yellow gems|r"
    local first, others
    if text:find("\n", 1, true) then
        first, others = text:match("^([^\n]+)\n(.+)$")
    end
    if first then
        local first_uk, others_uk = translate_line(first, is_female), translate_line(others, is_female)
        return (first_uk or others_uk) and (first_uk or first) .. "\n" .. (others_uk or others) or nil
    end

    -- the last "|r" closes the first color only with no other color inside; a nested spell description may write "|C" and "|R"
    local color, colored, close = text:match("^(|[cC][%x ][%x ][%x ][%x ][%x ][%x ][%x ][%x ])(.+)(|[rR])$")
    if color and not colored:find("|[cCrR]") then
        local colored_uk = translate_line(colored, is_female)
        return colored_uk and color .. colored_uk .. close
    end

    -- a phrase after a phrase, in brackets: a poison's charges after its time, "Instant Poison (30 min) (40 Charges)"
    local head, tail
    if text:sub(-1) == ")" then
        head, tail = text:match("^(.+) %(([^()]+)%)$")
    end
    local tail_uk = head and entries.translate_string_text(tail)
    local head_uk = tail_uk and translate_line(head, is_female)
    return head_uk and head_uk .. " (" .. tail_uk .. ")" or nil
end

local function replace_string_lines(tooltip, first_line, last_line, translate)
    translate = translate or translate_line
    local name = tooltip:GetName()
    local is_replaced = false
    for i = first_line, last_line or tooltip:NumLines() do
        for _, side in ipairs(line_sides) do
            local font_string = _G[name .. side .. i]
            local text = font_string and font_string:GetText()
            if text and text ~= "" and not is_line_replaced(tooltip, font_string) then
                is_replaced = replace_line(tooltip, font_string, translate(text)) or is_replaced
            end
        end
    end
    return is_replaced
end

-- -----------------------------
-- [ the replace style: sizing ]
-- -----------------------------

-- A tooltip is sized by its Show().
-- Where our Show() isn't safe (can_show), its width is fitted to its lines (fit_width).

-- not for a world tooltip on classic clients (GameTooltip owned by UIParent): or else is stays on the screen forever
-- WoW: Forever: only for a tooltip with no game data, whose layout may touch secret values
local function can_show(tooltip)
    if utils.is_forever then
        return not tooltip.classicua.style_kind and not utils.tooltip_has_secret(tooltip)
    end
    return tooltip ~= GameTooltip or tooltip:GetOwner() ~= UIParent
end

-- the widest left text, and whether a line has a right text
-- nil when the lines can't tell: a secret line, or a wrapped line (its string width is the unwrapped one)
local function get_lines_width(tooltip)
    if utils.tooltip_has_secret(tooltip) then
        return nil
    end

    local name = tooltip:GetName()
    local width, has_right_text = 0, false
    for i = 1, tooltip:NumLines() do
        local left, right = _G[name .. "TextLeft" .. i], _G[name .. "TextRight" .. i]
        if right and right:IsShown() and (right:GetText() or "") ~= "" then
            has_right_text = true
        end
        if left:IsShown() then
            local rows, line_width = left:GetNumLines(), left:GetStringWidth()
            if utils.is_secret(rows) or utils.is_secret(line_width) or rows > 1 then
                return nil
            end
            width = math.max(width, line_width)
        end
    end
    return width, has_right_text
end

-- the room the left texts have: the box minus edges, the right one as wide as the left one
local function get_text_room(tooltip)
    local box_left, text_left = tooltip:GetLeft(), _G[tooltip:GetName() .. "TextLeft1"]:GetLeft()
    if not box_left or not text_left or utils.is_secret(box_left) or utils.is_secret(text_left) then
        return nil
    end
    return tooltip:GetWidth() - 2 * (text_left - box_left)
end

local function fit_width(tooltip, width_before)
    local width, has_right_text
    if width_before then
        width, has_right_text = get_lines_width(tooltip)
    end
    if not width or width == width_before then
        return
    end

    if not has_right_text then
        tooltip:SetWidth(tooltip:GetWidth() + width - width_before)
        return
    end
    local room = get_text_room(tooltip)
    if room and width > room then
        tooltip:SetWidth(tooltip:GetWidth() + width - room)
    end
end

local function lay_out(tooltip, width_before)
    if can_show(tooltip) then
        tooltip:Show()
    else
        fit_width(tooltip, width_before)
    end
end

-- -------------------
-- [ a player's text ]
-- -------------------

-- whether a unit has this name: "Name", or "Name-Realm" for a character of another realm
local function is_unit_named(unit, name)
    local unit_name, realm = UnitName(unit)
    if not unit_name or utils.is_secret(unit_name) then
        return false
    end
    return name == unit_name or realm ~= nil and realm ~= "" and not utils.is_secret(realm) and name == unit_name .. "-" .. realm
end

-- whether a name is of a character in the player's group, whose point on the minimap keeps the player's name
local function is_group_name(name)
    if is_unit_named("player", name) or is_unit_named("pet", name) then
        return true
    end
    local prefix, count = "party", GetNumSubgroupMembers()
    if IsInRaid() then
        prefix, count = "raid", GetNumGroupMembers()
    end
    for i = 1, count do
        if is_unit_named(prefix .. i, name) then
            return true
        end
    end
    return false
end

-- a group member's name, or the name of the member a list shows: the guild roster's (owner's memberInfo), a chat channel's (owner's memberName)
local function is_player_text(tooltip, text)
    local bare = utils.bare_text(text)
    local owner = tooltip:GetOwner()
    if owner and not utils.is_secret(owner) and not owner:IsForbidden() then
        local member = owner.memberInfo
        if type(member) == "table" and utils.safe_equals(member.name, bare) or utils.safe_equals(owner.memberName, bare) then
            return true
        end
    end
    return is_group_name(bare)
end

-- -----------------------------------
-- [ replace style: the modifier key ]
-- -----------------------------------

-- the mouse has left its unit or object: Show() would cancel the fade and keep it on the screen
local function is_fading(tooltip)
    if utils.is_forever then
        return false
    end
    local _, unit = tooltip:GetUnit()
    return tooltip:GetAlpha() < 1 or unit ~= nil and not UnitExists(unit)
end

local function switch_lines(tooltip, is_original)
    for font_string, texts in pairs(tooltip.classicua.lines) do
        local text = font_string:GetText()
        if utils.is_forever or text == texts[1] or text == texts[2] then
            font_string:SetText(is_original and texts[1] or texts[2])
        else
            tooltip.classicua.lines[font_string] = nil
        end
    end
end

local function on_modifier_state_changed(key)
    if not is_any_replacement_style() or not key:find(options.account.tooltip_original_key, 1, true) then
        return
    end

    local is_original = is_original_shown()
    for _, tooltip in ipairs(known_tooltips) do
        -- a fading tooltip is left alone only where lay_out() would Show() it: a world tooltip is just resized
        if tooltip:IsShown() and next(tooltip.classicua.lines) and not (can_show(tooltip) and is_fading(tooltip)) then
            local width = get_lines_width(tooltip)
            switch_lines(tooltip, is_original)
            lay_out(tooltip, width)
        end
    end
end

-- ------------------------------------------------
-- [ replace style on WoW: Forever: planned lines ]
-- ------------------------------------------------

-- the line types the game adds in their post-call (sell price, socket icon): they are translated once added (replace_added_line)
local kept_line_types = {}
-- the line types whose post-call adds an icon to them (a quest objective's): the game adds the line, and the planned text goes into it (replace_added_line)
local filled_line_types = {}
-- the kinds of data planned, by the options that translate them
local kind_options = {
    item = { "translate_item" },
    spell = { "translate_spell" },
    npc = { "translate_npc", "translate_npc_tooltip" },
    world = { "translate_other_tooltips" },
}

local function plan_line(plan, line, left_uk, right_uk)
    -- a translation with a value left unfilled ("{1}": none in the game's line) leaves the game's line as it is
    left_uk = left_uk and not left_uk:find("{%d+}") and left_uk or nil
    if not line or not (left_uk or right_uk) or kept_line_types[line.type] then
        return
    end

    local planned = plan[line] or {}
    planned.left = planned.left or left_uk or nil
    planned.right = planned.right or right_uk or nil
    plan[line] = planned
end

local function plan_texts(plan, lines, texts)
    for i, text_uk in pairs(texts) do
        plan_line(plan, lines[i], text_uk)
    end
end

local function find_line(lines, line_type, first, last)
    for i = first or 1, last or #lines do
        if lines[i].type == line_type then
            return i
        end
    end
end

local function is_quest_line(line)
    local line_types = Enum.TooltipDataLineType
    return line.type == line_types.QuestTitle or line.type == line_types.QuestObjective or line.type == line_types.QuestPlayer
end

-- the lines of a unit or an object before the quests its tooltip lists
local function count_own_lines(lines)
    for i, line in ipairs(lines) do
        if is_quest_line(line) then
            return i - 1
        end
    end
    return #lines
end

-- the quests an npc's or an object's tooltip lists
local function plan_quest_lines(plan, lines, lines_en)
    if not options.can_translate("translate_quest") then
        return
    end

    -- a title line has its quest's id, which the objective lines under it go by; a title with no id goes by the glossary
    local line_types = Enum.TooltipDataLineType
    local quest_id
    for i, line in ipairs(lines) do
        if line.type == line_types.QuestTitle then
            quest_id = not utils.is_secret(line.id) and tonumber(line.id)
            plan_line(plan, line, quest_id and entries.get_quest_title(quest_id) or entries.get_glossary_text(lines_en[i]))
        elseif line.type == line_types.QuestObjective then
            plan_line(plan, line, entries.translate_quest_objective(lines_en[i], quest_id))
        end
    end
end

tooltip_core.item_effects              = item_effects
tooltip_core.known_tooltips            = known_tooltips
tooltip_core.get_entry_texts           = get_entry_texts
tooltip_core.fill_template             = fill_template
tooltip_core.get_spell_description     = get_spell_description
tooltip_core.add_line_to_tooltip       = add_line_to_tooltip
tooltip_core.get_item_heading          = get_item_heading
tooltip_core.style_kinds               = style_kinds
tooltip_core.is_replacement_style      = is_replacement_style
tooltip_core.is_any_replacement_style  = is_any_replacement_style
tooltip_core.is_original_shown         = is_original_shown
tooltip_core.replace_line              = replace_line
tooltip_core.get_title_line_index      = get_title_line_index
tooltip_core.get_lines_en              = get_lines_en
tooltip_core.replace_lines             = replace_lines
tooltip_core.translate_line            = translate_line
tooltip_core.replace_string_lines      = replace_string_lines
tooltip_core.get_lines_width           = get_lines_width
tooltip_core.fit_width                 = fit_width
tooltip_core.lay_out                   = lay_out
tooltip_core.is_group_name             = is_group_name
tooltip_core.is_player_text            = is_player_text
tooltip_core.switch_lines              = switch_lines
tooltip_core.on_modifier_state_changed = on_modifier_state_changed
tooltip_core.kept_line_types           = kept_line_types
tooltip_core.filled_line_types         = filled_line_types
tooltip_core.kind_options              = kind_options
tooltip_core.plan_line                 = plan_line
tooltip_core.plan_texts                = plan_texts
tooltip_core.find_line                 = find_line
tooltip_core.is_quest_line             = is_quest_line
tooltip_core.count_own_lines           = count_own_lines
tooltip_core.plan_quest_lines          = plan_quest_lines
