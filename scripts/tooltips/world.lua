local _, addon_table = ...

local entries       = addon_table.use("entries") ---@class entries_class
local options       = addon_table.use("options") ---@class options_class
local tooltip_core  = addon_table.use("tooltip_core") ---@class tooltip_core_class
local tooltip_world = addon_table.use("tooltip_world") ---@class tooltip_world_class
local utils         = addon_table.use("utils") ---@class utils_class

local C_QuestLog              = _G.C_QuestLog
local GetNumQuestLeaderBoards = _G.GetNumQuestLeaderBoards
local GetNumQuestLogEntries   = _G.GetNumQuestLogEntries
local GetQuestLogLeaderBoard  = _G.GetQuestLogLeaderBoard
local GetQuestLogTitle        = _G.GetQuestLogTitle
local GetSubZoneText          = _G.GetSubZoneText
local MinimapCluster          = _G.MinimapCluster
local MinimapZoneTextButton   = _G.MinimapZoneTextButton
local QUEST_DASH              = _G.QUEST_DASH
local string_find             = _G.string.find
local table_concat            = _G.table.concat

-- -------------------------------------------------
-- [ the replace style: the world under the cursor ]
-- -------------------------------------------------

-- A world tooltip names an object, a corpse or the minimap's points

-- a quest from a log by its english title for Forever's minimap names and classic quest tooltips
local function find_logged_quest_id(title)
    if not utils.is_forever then
        for i = 1, GetNumQuestLogEntries() do
            local title_i, _, _, is_header, _, _, _, quest_id = GetQuestLogTitle(i)
            if not is_header and title_i == title then
                return quest_id
            end
        end
        return nil
    end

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
            elseif not tooltip_core.is_group_name(bare) then
                part_uk = entries.get_object_text(bare) or entries.get_glossary_text(bare) or tooltip_core.translate_line(bare)
            end
        end

        -- the translation takes the english's place inside the part, so the part's colors stay
        local spliced = part_uk and utils.splice(part, bare, part_uk)
        if spliced then
            parts[i] = spliced
            is_translated = true
        end
    end
    return is_translated and table_concat(parts, "\n") or nil
end

-- a line under the name: a game's phrase, or a name the glossary knows (the skill a herb or a vein needs: "Herbalism")
local function translate_world_line(text)
    return tooltip_core.translate_line(text) or entries.get_glossary_text(text)
end

-- classic clients build a world tooltip without Lua calls: a line a Lua call adds to it is another addon's, which keeps its words
tooltip_world.note_added_line = function (tooltip)
    local claim = tooltip.classicua
    claim.first_added_line = claim.first_added_line or tooltip:NumLines()
end

-- classic clients: a world tooltip lines rewritten in place
tooltip_world.replace_world_lines = function (tooltip)
    if not options.can_translate("translate_other_tooltips") then
        return false
    end

    -- width before translating: lay_out() fits box by the change
    local width = tooltip_core.get_lines_width(tooltip)
    local name_line = _G[tooltip:GetName() .. "TextLeft1"]
    local is_replaced = tooltip_core.replace_line(tooltip, name_line, translate_world_names(name_line:GetText() or ""))
    local first_added_line = tooltip.classicua.first_added_line
    is_replaced = tooltip_core.replace_string_lines(tooltip, 2, first_added_line and first_added_line - 1, translate_world_line) or is_replaced
    if is_replaced and tooltip:IsShown() then
        tooltip_core.lay_out(tooltip, width)
    end
    return is_replaced
end

-- the world under the cursor: the names in line 1, the game's phrases under them, then the quests an object lists
tooltip_world.plan_world_lines = function (plan, lines, lines_en)
    tooltip_core.plan_line(plan, lines[1], translate_world_names(lines_en[1]))
    for i = 2, tooltip_core.count_own_lines(lines) do
        tooltip_core.plan_line(plan, lines[i], translate_world_line(lines_en[i]))
    end
    tooltip_core.plan_quest_lines(plan, lines, lines_en)
end

-- ---------------------------------------------------------
-- [ the replace style: places in the interface's tooltips ]
-- ---------------------------------------------------------

-- The tooltips that name places: the minimap's zone button, a flight point on the flight master's map.
-- Their lines are translated as the zone texts are (the zones' option).

-- flight point's button, named "TaxiButton<n>" on every client
local function is_taxi_node(owner)
    return not owner:IsForbidden() and string_find(owner:GetName() or "", "^TaxiButton%d+$") ~= nil
end

tooltip_world.is_place_tooltip = function (tooltip)
    local owner = tooltip:GetOwner()
    if utils.is_secret(owner) or type(owner) ~= "table" then
        return false
    end
    local zone_button = utils.is_forever and MinimapCluster.ZoneTextButton or MinimapZoneTextButton
    return owner == zone_button or is_taxi_node(owner)
end

-- translation of such tooltip's line, or nil.
-- A flight point: its name in line 1, "Crossroads, The Barrens" -> "Перехрестя, Степи".
-- The minimap's zone button: the zone in line 1; line 2 is the subzone on WoW: Forever (empty in the zone itself),
-- and on classic clients line 2 is the territory type: "Horde Territory", "Contested Territory", "Sanctuary".
tooltip_world.translate_place_line = function (tooltip, index, text)
    if is_taxi_node(tooltip:GetOwner()) then
        if index ~= 1 or not options.can_lookup("translate_zone") then
            return nil
        end
        local text_uk = entries.translate_taxi_node_name(text)
        return options.can_translate("translate_zone") and text_uk ~= text and text_uk or nil
    end
    if index == 2 and not utils.is_forever then
        return entries.translate_territory_text(text)
    end

    local is_zone = index == 1 or index == 2 and text == GetSubZoneText()
    local text_uk = is_zone and entries.translate_zone_text(text)
    return text_uk ~= text and text_uk or nil
end

-- ---------------------------------------------------------
-- [ the replace style: quests in the interface's tooltips ]
-- ---------------------------------------------------------

-- Classic clients' tooltips about a logged quest:
-- quest log's party tooltip (title in line 1), Wrath+ map pins (title, then objectives after a dash),
-- rows of its map's quest list (objective text, then objectives) and quest areas (objectives alone).
-- The quest is the logged one whose title is in line 1, else the owner's (questID), else the one whose objective a line is.

-- quest area on Wrath+ map names no quest, only its objectives do
local function find_logged_quest_id_by_objective(text)
    for i = 1, GetNumQuestLogEntries() do
        local _, _, _, is_header, _, _, _, quest_id = GetQuestLogTitle(i)
        if not is_header then
            for j = 1, GetNumQuestLeaderBoards(i) do
                if GetQuestLogLeaderBoard(j, i) == text then
                    return quest_id
                end
            end
        end
    end
end

-- translation of such tooltip's line, or nil.
-- "Drive Them Out" -> "Вигнати їх", "- Kobold Vermin slain: 3/8" -> "- Кобольд-шкідник: 3/8 вбито"
tooltip_world.translate_quest_line = function (tooltip, index, text)
    if not options.can_translate("translate_quest") then
        return nil
    end

    local claim = tooltip.classicua
    local is_objective = text:sub(1, #QUEST_DASH) == QUEST_DASH
    if index == 1 then
        local owner = tooltip:GetOwner()
        local owner_quest_id = not utils.is_secret(owner) and type(owner) == "table" and tonumber(owner.questID) or nil
        if owner_quest_id == 0 then
            owner_quest_id = nil -- quest area's pin
        end
        local title_quest_id = not is_objective and find_logged_quest_id(text) or nil
        claim.quest_id = title_quest_id or owner_quest_id
        if title_quest_id then
            return entries.get_quest_title(title_quest_id)
        end
    end

    if is_objective then
        local objective = text:sub(#QUEST_DASH + 1)
        -- quest found by one objective serves the lines after it
        claim.quest_id = claim.quest_id or find_logged_quest_id_by_objective(objective)
        local objective_uk = claim.quest_id and entries.translate_quest_objective(objective, claim.quest_id)
        return objective_uk and QUEST_DASH .. objective_uk or nil
    end
    return claim.quest_id and entries.translate_finished_quest_text(claim.quest_id, text) or nil
end

-- line of a quest tooltip on the map: line 1 is quest title, then objectives follow, each after a dash.
-- The quest is the one whose id its pin keeps (POIButtonMixin's questID); quest area is drawn for the quest whose
-- details are open (focusedQuestID), else for the tracked one (questID).
-- Returns whether the line is the quest's, and its translation: only the title is swapped, so quest level before it
-- and difficulty color stay. "|cffff8040[11] Drive Them Out|r" -> "|cffff8040[11] Вигнати їх|r"
tooltip_world.translate_map_quest_line = function (tooltip, side, index, text)
    local claim = tooltip.classicua
    if side ~= "TextLeft" then
        return false
    end
    if index == 1 then
        -- quest title
        local owner = tooltip:GetOwner()
        local quest_id = not utils.is_secret(owner) and type(owner) == "table" and (owner.focusedQuestID or owner.questID)
        claim.quest_id = not utils.is_secret(quest_id) and tonumber(quest_id) or nil
        if not claim.quest_id then
            return false
        end

        local title_uk = options.can_translate("translate_quest") and entries.get_quest_title(claim.quest_id)
        return true, title_uk and utils.splice(text, C_QuestLog.GetTitleForQuestID(claim.quest_id), title_uk) or nil
    elseif claim.quest_id and text:sub(1, #QUEST_DASH) == QUEST_DASH then
        -- quest objectives (tasks)
        local objective_uk = options.can_translate("translate_quest")
            and entries.translate_quest_objective(text:sub(#QUEST_DASH + 1), claim.quest_id)
        return true, objective_uk and QUEST_DASH .. objective_uk or nil
    elseif claim.quest_id then
        -- quest objective
        local text_uk = options.can_translate("translate_quest") and entries.translate_finished_quest_text(claim.quest_id, text)
        if text_uk then
            return true, text_uk
        end
    end
    return false
end
