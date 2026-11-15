local _, addon_table = ...

local assets        = addon_table.use("assets") ---@class assets_class
local entries       = addon_table.use("entries") ---@class entries_class
local options       = addon_table.use("options") ---@class options_class
local tooltip_core  = addon_table.use("tooltip_core") ---@class tooltip_core_class
local tooltip_units = addon_table.use("tooltip_units") ---@class tooltip_units_class
local utils         = addon_table.use("utils") ---@class utils_class

local Enum              = _G.Enum
local hooksecurefunc    = _G.hooksecurefunc
local UnitIsPlayer      = _G.UnitIsPlayer
local UnitSex           = _G.UnitSex
local UnitTokenFromGUID = _G.UnitTokenFromGUID

local add_line_to_tooltip = tooltip_core.add_line_to_tooltip
local is_original_shown   = tooltip_core.is_original_shown
local get_lines_en        = tooltip_core.get_lines_en
local replace_lines       = tooltip_core.replace_lines
local translate_line      = tooltip_core.translate_line
local plan_line           = tooltip_core.plan_line
local plan_texts          = tooltip_core.plan_texts
local is_quest_line       = tooltip_core.is_quest_line
local count_own_lines     = tooltip_core.count_own_lines
local plan_quest_lines    = tooltip_core.plan_quest_lines

-- -----------------------------
-- [ the addition style: units ]
-- -----------------------------

local function add_unit_quest_lines_to_tooltip(tooltip)
    local data = tooltip:GetPrimaryTooltipData()
    if not (data and data.lines and options.can_translate("translate_quest")) then
        return
    end

    local line_types = Enum.TooltipDataLineType
    local quest_id, title_uk
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if type(text) == "string" and not utils.is_secret(text) then
            if line.type == line_types.QuestTitle then
                quest_id = not utils.is_secret(line.id) and tonumber(line.id)
                title_uk = quest_id and entries.get_quest_title(quest_id) or entries.get_glossary_text(text)
                if title_uk then
                    tooltip:AddLine(title_uk, 1, 0.82, 0)
                end
            elseif line.type == line_types.QuestObjective and title_uk then
                local text_uk = entries.translate_quest_objective(text, quest_id)
                if text_uk then
                    tooltip:AddLine(" - " .. text_uk, 1, 1, 1)
                end
            end
        end
    end
end

local function add_npc_entry_to_tooltip(tooltip, entry, unit)
    local name, tag = entries.get_npc_name_and_tag(entry, unit)
    local heading = entries.make_entry_text(name, tooltip)
    tooltip:AddLine(assets.icon_ua_inline .. " " .. utils.cap(heading), 1, 1, 1)

    add_line_to_tooltip(tooltip, tag, "TEXT", 1, 1, 1)

    if utils.is_forever then
        add_unit_quest_lines_to_tooltip(tooltip)
    end
end

-- ----------------------------
-- [ the replace style: units ]
-- ----------------------------

-- A unit's tooltip (npc, player, pet): name, title, level line and lines the game words alone under the level line.

-- every level line starts as "Level %s" does
local LEVEL_PREFIX = _G.TOOLTIP_UNIT_LEVEL:match("^[^%%]*")
-- the lines the game words alone under the level line
local unit_line_texts = {
    [_G.UNIT_SKINNABLE_BOLTS] = true,
    [_G.UNIT_SKINNABLE_HERB] = true,
    [_G.UNIT_SKINNABLE_LEATHER] = true,
    [_G.UNIT_SKINNABLE_ROCK] = true,
}

-- translations of unit's lines, keyed by line index
-- lines_en ["Khelden Bremen", "Mage Trainer", "Level 15 Humanoid", "Stormwind"] -> "Хелден Бремен", "Тренер магів", "Гуманоїд 15-го рівня", "Штормовій"
local function get_unit_texts(entry, unit, lines_en, last, is_player)
    local texts = {}
    local tag_uk
    -- npc name and tag; applied only if line 1 is equal to entry's english one, so renamed npc keeps its own
    if entry then
        local name_uk
        name_uk, tag_uk = entries.get_npc_name_and_tag(entry, unit)
        if lines_en[1] == entry.en then
            texts[1] = utils.cap(entries.make_entry_text(name_uk, lines_en))
        end
    end

    -- lines under the name are placed by the level line: the first that starts as "Level %s"
    local level_index
    for i = 2, last do
        if lines_en[i]:sub(1, #LEVEL_PREFIX) == LEVEL_PREFIX then
            level_index = i
            break
        end
    end
    if not level_index then
        return texts
    end

    -- title sits between name and level lines; an npc with none has its level line right under the name
    -- An npc's tag translates the title, else a phrase does, as for an owner's line ("Posipaka's Totem/Pet").
    if level_index == 3 and not is_player then
        local title = lines_en[2]
        if tag_uk then
            local title_uk = utils.cap(entries.make_entry_text(tag_uk, lines_en))
            texts[2] = title:find("^<.+>$") and "<" .. title_uk .. ">" or title_uk
        else
            texts[2] = translate_line(title)
        end
    end

    -- the level line, a player's race and class
    local sex = is_player and unit and UnitSex(unit)
    local is_female = not utils.is_secret(sex) and sex == 3
    texts[level_index] = translate_line(lines_en[level_index], is_female)

    -- under the level line: game's own lines ("Skinnable"), player's class or faction
    local faction_index = level_index + 1
    for i = level_index + 1, last do
        local text = lines_en[i]
        local class_uk = is_player and i == level_index + 1 and entries.get_class_or_race_text(text, is_female)
        if unit_line_texts[text] then
            texts[i] = translate_line(text)
        elseif utils.is_forever and addon_table.string_tooltip_text[text] then
            -- WoW: Forever puts a creature's type ("Humanoid") or "Corpse" on a line of its own, before the faction
            texts[i] = translate_line(text)
            if i == faction_index then
                faction_index = i + 1
            end
        elseif class_uk then
            texts[i] = class_uk
            faction_index = i + 1
        elseif i == faction_index then
            texts[i] = entries.get_faction_text(text)
        end
    end
    return texts
end

-- line that is rewritten by some addon gets translation back
-- Leatrix Plus writes a name from UnitName(), and greys a dead mob's line as it stands (translated, or the game's while the modifier key is held).
-- It also writes a player's level line its own way, and colors the level by its difficulty for a hostile player.
-- So it does for an attackable mob's level line, which it finds only in english (built while the modifier key is held), with a space at the end.
-- "Level 70 Tauren |cffff7c0aDruid|cffffffff|r" -> "Таурен-|cffff7c0aдруїд|cffffffff|r|r 70-го рівня"
-- "|cff9d9d9dLevel 7|cffffffff |cffffffffBeast|cffffffff " -> "Звір |cff9d9d9d7|r-го рівня"
local function replace_rewritten_line(tooltip, font_string, text)
    local claim = tooltip.classicua
    local texts = claim.lines[font_string]

    -- line not translated, or modifier key pressed
    if not texts or type(text) ~= "string" or text == texts[1] or text == texts[2] then
        return
    end

    local new_texts
    for _, line_text in ipairs(texts) do
        local from, to = text:find(line_text, 1, true)
        if from then
            local before, after = text:sub(1, from - 1), text:sub(to + 1)
            new_texts = { before .. texts[1] .. after, before .. texts[2] .. after }
            break
        end
    end

    if not new_texts then
        local _, unit = tooltip:GetUnit()
        local is_female = unit ~= nil and UnitIsPlayer(unit) and UnitSex(unit) == 3
        local text_uk = translate_line(text, is_female)

        if not text_uk then
            text_uk = translate_line(utils.strip_color_codes(text):match("^%s*(.-)%s*$"), is_female)
            local color, number = text:match("(|c%x%x%x%x%x%x%x%x)[^|]-(%d+)")
            local from, to
            if number and text_uk then
                from, to = text_uk:find("%f[%d]" .. number .. "%f[%D]")
            end
            if from then
                text_uk = text_uk:sub(1, from - 1) .. color .. number .. "|r" .. text_uk:sub(to + 1)
            end
        end
        new_texts = text_uk and { text, text_uk }
    end
    if not new_texts then
        return
    end

    claim.lines[font_string] = new_texts
    local shown = new_texts[is_original_shown() and 1 or 2]
    if shown ~= text then
        font_string:SetText(shown)
    end
end

-- the lines replace_rewritten_line() follows, hooked the first time they are translated: the game makes a tooltip's lines as it first needs them
local followed_lines = {}

-- the classic clients: a unit's lines rewritten in place
local function replace_unit_lines(tooltip, entry, unit)
    local lines_en = get_lines_en(tooltip)
    local is_player = unit ~= nil and UnitIsPlayer(unit)
    local is_replaced = replace_lines(tooltip, get_unit_texts(entry, unit, lines_en, #lines_en, is_player))

    -- some addon may write a translated line anew after us
    for font_string in pairs(tooltip.classicua.lines) do
        if not followed_lines[font_string] then
            followed_lines[font_string] = true
            hooksecurefunc(font_string, "SetText", function (self, text)
                replace_rewritten_line(tooltip, self, text)
            end)
        end
    end
    return is_replaced
end

-- unit lines up to quests, then quests, then game lines under them
local function plan_unit_lines(plan, lines, lines_en, guid)
    local npc_id = utils.npc_id_from_guid(guid)
    local entry = npc_id and entries.get_entry("npc", npc_id)
    local last = count_own_lines(lines)
    plan_texts(plan, lines, get_unit_texts(entry, UnitTokenFromGUID(guid), lines_en, last, guid:find("^Player%-") ~= nil))
    plan_quest_lines(plan, lines, lines_en)

    -- a corpse's looter under its quests
    for i = last + 1, #lines do
        if not is_quest_line(lines[i]) then
            plan_line(plan, lines[i], translate_line(lines_en[i]))
        end
    end
end

tooltip_units.add_npc_entry_to_tooltip = add_npc_entry_to_tooltip
tooltip_units.replace_unit_lines       = replace_unit_lines
tooltip_units.plan_unit_lines          = plan_unit_lines
