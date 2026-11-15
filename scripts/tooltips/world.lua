local _, addon_table = ...

local entries       = addon_table.use("entries") ---@class entries_class
local options       = addon_table.use("options") ---@class options_class
local tooltip_core  = addon_table.use("tooltip_core") ---@class tooltip_core_class
local tooltip_world = addon_table.use("tooltip_world") ---@class tooltip_world_class
local utils         = addon_table.use("utils") ---@class utils_class

local C_QuestLog   = _G.C_QuestLog
local QUEST_DASH   = _G.QUEST_DASH
local table_concat = _G.table.concat

local replace_line         = tooltip_core.replace_line
local translate_line       = tooltip_core.translate_line
local replace_string_lines = tooltip_core.replace_string_lines
local get_lines_width      = tooltip_core.get_lines_width
local lay_out              = tooltip_core.lay_out
local is_group_name        = tooltip_core.is_group_name
local plan_line            = tooltip_core.plan_line
local count_own_lines      = tooltip_core.count_own_lines
local plan_quest_lines     = tooltip_core.plan_quest_lines

-- -------------------------------------------------
-- [ the replace style: the world under the cursor ]
-- -------------------------------------------------

-- A world tooltip names an object, a corpse or the minimap's points

-- Forever's minimap names a quest without id: its id is found in player's quest log by english title
local function find_logged_quest_id(title)
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.title == title then
            return info.questID
        end
    end
end

-- the names in line 1: one name, or minimap's points, joined by line breaks, each in its own color
-- WoW: Forever's minimap lists a quest there too: its title, then its objectives after dashes.
-- "Peacebloom\nKobold Camp Cleanup\n- 7/10 Kobold Vermin slain" -> "Мироквіт\nЗачистка табору кобольдів\n- Кобольд-шкідник: 7/10 вбито"
local function translate_world_names(text)
    local parts = utils.split_by_text("\n", text)
    local is_translated = false
    local quest_id
    for i, part in ipairs(parts) do
        local bare = utils.bare_text(part)
        local part_uk
        if bare:sub(1, #QUEST_DASH) == QUEST_DASH then
            -- an objective of the quest above it
            local objective_uk = options.can_translate("translate_quest")
                and entries.translate_quest_objective(bare:sub(#QUEST_DASH + 1), quest_id)
            part_uk = objective_uk and QUEST_DASH .. objective_uk
        else
            local next_bare = parts[i + 1] and utils.bare_text(parts[i + 1])
            local is_quest_title = next_bare ~= nil and next_bare:sub(1, #QUEST_DASH) == QUEST_DASH
            quest_id = is_quest_title and utils.is_forever and find_logged_quest_id(bare) or nil
            if quest_id then
                part_uk = options.can_translate("translate_quest") and entries.get_quest_title(quest_id)
            elseif not is_group_name(bare) then
                part_uk = entries.get_object_text(bare) or entries.get_glossary_text(bare) or translate_line(bare)
            end
        end

        -- the translation takes the english's place inside the part, so the part's colors stay
        if part_uk and bare ~= "" then
            local count
            parts[i], count = part:gsub(utils.esc(bare), (part_uk:gsub("%%", "%%%%")), 1)
            is_translated = is_translated or count > 0
        end
    end
    return is_translated and table_concat(parts, "\n") or nil
end

-- a line under the name: a game's phrase, or a name the glossary knows (the skill a herb or a vein needs: "Herbalism")
local function translate_world_line(text)
    return translate_line(text) or entries.get_glossary_text(text)
end

-- classic clients build a world tooltip without Lua calls: a line a Lua call adds to it is another addon's, which keeps its words
local function note_added_line(tooltip)
    local claim = tooltip.classicua
    claim.first_added_line = claim.first_added_line or tooltip:NumLines()
end

-- classic clients: a world tooltip lines rewritten in place
local function replace_world_lines(tooltip)
    if not options.can_translate("translate_other_tooltips") then
        return false
    end

    -- width before translating: lay_out() fits box by the change
    local width = get_lines_width(tooltip)
    local name_line = _G[tooltip:GetName() .. "TextLeft1"]
    local is_replaced = replace_line(tooltip, name_line, translate_world_names(name_line:GetText() or ""))
    local first_added_line = tooltip.classicua.first_added_line
    is_replaced = replace_string_lines(tooltip, 2, first_added_line and first_added_line - 1, translate_world_line) or is_replaced
    if is_replaced and tooltip:IsShown() then
        lay_out(tooltip, width)
    end
    return is_replaced
end

-- the world under the cursor: the names in line 1, the game's phrases under them, then the quests an object lists
local function plan_world_lines(plan, lines, lines_en)
    plan_line(plan, lines[1], translate_world_names(lines_en[1]))
    for i = 2, count_own_lines(lines) do
        plan_line(plan, lines[i], translate_world_line(lines_en[i]))
    end
    plan_quest_lines(plan, lines, lines_en)
end

tooltip_world.note_added_line     = note_added_line
tooltip_world.replace_world_lines = replace_world_lines
tooltip_world.plan_world_lines    = plan_world_lines
