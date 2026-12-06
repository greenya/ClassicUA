local _, addon_table = ...

local assets       = addon_table.use("assets") ---@class assets_class
local entries      = addon_table.use("entries") ---@class entries_class
local frame_core   = addon_table.use("frame_core") ---@class frame_core_class
local frame_hooks  = addon_table.use("frame_hooks") ---@class frame_hooks_class
local frame_quests = addon_table.use("frame_quests") ---@class frame_quests_class
local frames       = addon_table.use("frames") ---@class frames_class
local options      = addon_table.use("options") ---@class options_class
local switcher     = addon_table.use("switcher") ---@class switcher_class
local utils        = addon_table.use("utils") ---@class utils_class

local math_max              = _G.math.max
local math_min              = _G.math.min
local string_trim           = _G.string.trim
local C_QuestLog            = _G.C_QuestLog
local COMPLETE              = _G.COMPLETE
local GetQuestID            = _G.GetQuestID
local GetQuestLogSelectedID = _G.GetQuestLogSelectedID

-- the quest log's list and the tracker each have an option, read at login: one off sets none of its hooks
local is_quest_log_hooked, is_quest_tracker_hooked = false, false

frame_quests.update_quest_npc_name = function ()
    local name = frame_core.npc_name_in_preferred_lang("questnpc")
        or frame_core.object_name_in_preferred_lang("questnpc", "translate_quest")
    if not name then
        return
    end

    -- WoW: Forever runs the retail quest window, which shows the npc name as its title
    if utils.is_forever then
        QuestFrame:SetTitle(name)
    elseif QuestFrameNpcNameText then
        QuestFrameNpcNameText:SetText(name)
    end
end

local function set_quest_item_name(font_string, item_link)
    local item_entry = item_link and entries.get_entry("item", utils.item_id_from_link(item_link))
    if not font_string or not item_entry then
        return
    end

    local name = switcher.preferred_lang == "uk"
        and utils.cap(item_entry[1])
        or item_link:match("%[(.-)%]") -- the link carries the original name

    if name then
        font_string:SetText(name)
    end
end

-- the rewards a quest offers, in the talk windows and in the quest log alike
frame_quests.update_quest_reward_names = function ()
    if not options.can_translate("translate_item", "translate_quest_item") then
        return
    end

    local rewards_frame = QuestInfoFrame and QuestInfoFrame.rewardsFrame
    local buttons = rewards_frame and rewards_frame.RewardButtons
    local get_item_link = QuestInfoFrame and QuestInfoFrame.questLog and GetQuestLogItemLink or GetQuestItemLink

    if not buttons or not get_item_link then
        return
    end

    for _, button in ipairs(buttons) do
        if button:IsShown() and button.objectType == "item" and button.type then
            set_quest_item_name(button.Name, get_item_link(button.type, button:GetID()))
        end
    end
end

local function update_numbered_item_buttons(name_prefix, get_item_link)
    local i = 1
    local button = _G[name_prefix .. i]

    while button do
        if button:IsShown() and button.type and button.objectType ~= "currency" then
            set_quest_item_name(_G[name_prefix .. i .. "Name"], get_item_link(button.type, button:GetID()))
        end

        i = i + 1
        button = _G[name_prefix .. i]
    end
end

frame_quests.update_quest_required_item_names = function ()
    if not options.can_translate("translate_item", "translate_quest_item") or not GetQuestItemLink then
        return
    end

    update_numbered_item_buttons("QuestProgressItem", GetQuestItemLink)
end

frame_quests.update_quest_frame_item_names = function (quest_state)
    if not options.can_translate("translate_item", "translate_quest_item") or type(quest_state) ~= "string" then
        return
    end

    local get_item_link = quest_state == "QuestLog" and GetQuestLogItemLink or GetQuestItemLink
    if not get_item_link then
        return
    end

    update_numbered_item_buttons(quest_state .. "Item", get_item_link)
end

-- quest title in quest greeting, sized as the game does it
local function set_quest_greeting_title(button, text)
    button:SetText(text)
    local height = button:GetTextHeight() + 2
    button:SetHeight(utils.is_forever and math_max(height, button.Icon:GetHeight()) or height)
end

-- quest title buttons in a greeting (gossip) window
local function quest_greeting_title_buttons()
    if utils.is_forever then
        return QuestFrameGreetingPanel.titleButtonPool:EnumerateActive()
    end

    local i, count = 0, GetNumActiveQuests() + GetNumAvailableQuests()
    return function ()
        i = i + 1
        return i <= count and _G["QuestTitleButton" .. i] or nil
    end
end

-- quest titles after language switch
frame_quests.update_quest_greeting_titles = function ()
    local npc_id = utils.npc_id_from_unit_id("npc") or 0
    for button in quest_greeting_title_buttons() do
        local found = switcher.get_translation("gossip", npc_id, button:GetText())
        if found then
            set_quest_greeting_title(button, found)
        end
    end
end

-- WoW: Forever, the quest tracker lays out its blocks by the heights of the english texts, so the heights a translation
-- adds are added to its line, its block and the module (after the game sets the module height, see prepare)
local forever_quest_tracker_added_height = 0

-- a text of the quest tracker is kept in both languages, so the language switchers swap it in place (laying the
-- tracker out again from here would taint it); a text the game has set anew since is left alone.
-- Returns the height the switch added
local function switch_forever_quest_tracker_text(font_string)
    local texts = font_string.classicua
    if not texts or font_string:GetText() ~= texts.shown then
        return 0
    end

    local height = font_string:GetHeight()
    -- like the game, the height is cleared before the text, or GetHeight() may report the previous one
    font_string:SetHeight(0)
    font_string:SetText(switcher.preferred_lang == "uk" and texts.uk or texts.en)
    texts.shown = font_string:GetText()

    return font_string:GetHeight() - height
end

local function switch_forever_quest_tracker_block(block)
    local block_added_height = switch_forever_quest_tracker_text(block.HeaderText)

    for _, line in pairs(block.usedLines) do
        local added_height = switch_forever_quest_tracker_text(line.Text)
        line:SetHeight(line:GetHeight() + added_height)
        block_added_height = block_added_height + added_height
    end

    block:SetHeight(block:GetHeight() + block_added_height)
    forever_quest_tracker_added_height = forever_quest_tracker_added_height + block_added_height
end

local function forever_quest_tracker_blocks()
    return QuestObjectiveTracker.usedBlocks[QuestObjectiveTracker.blockTemplate] or {}
end

-- WoW: Forever, the quest tracker has just set the texts of its blocks (keyed by quest id): the header, the objective
-- lines (keyed by their index) and the completion text (keyed "QuestComplete")
local function update_forever_quest_tracker()
    forever_quest_tracker_added_height = 0

    if not options.can_translate("translate_quest") then
        return
    end

    for quest_id, block in pairs(forever_quest_tracker_blocks()) do
        if block.used then
            local title_uk = entries.get_quest_title(quest_id)
            local text = block.HeaderText:GetText()
            -- the title is shown with the quest level before it
            local text_uk = title_uk and utils.splice(text, C_QuestLog.GetTitleForQuestID(quest_id), title_uk)
            if text_uk then
                block.HeaderText.classicua = { en=text, uk=text_uk, shown=text }
            end

            for key, line in pairs(block.usedLines) do
                local text_en = line.Text:GetText()
                local text_uk = type(key) == "number" and entries.translate_quest_objective(text_en, quest_id)
                    or key == "QuestComplete" and entries.translate_finished_quest_text(quest_id, text_en)
                if text_uk then
                    line.Text.classicua = { en=text_en, uk=text_uk, shown=text_en }
                end
            end

            switch_forever_quest_tracker_block(block)
        end
    end
end

-- the game sets the height of the module by the english texts, the height the translations added comes on top
local function update_forever_quest_tracker_height(module)
    module:SetHeight(module:GetHeight() + forever_quest_tracker_added_height)
end

-- the language switchers swap the tracker texts in place, and the module takes the height that changed
frame_quests.switch_forever_quest_tracker = function ()
    if not is_quest_tracker_hooked then
        return
    end

    local added_height = forever_quest_tracker_added_height

    for _, block in pairs(forever_quest_tracker_blocks()) do
        if block.used then
            switch_forever_quest_tracker_block(block)
        end
    end

    QuestObjectiveTracker:SetHeight(QuestObjectiveTracker:GetHeight() + forever_quest_tracker_added_height - added_height)
end

-- the robot icon before the title of AI translated quest
local QUEST_AI_LINK = "classicua_ai:0"

local function on_quest_info_hyperlink_enter(owner, link)
    if link == QUEST_AI_LINK then
        frames.show_ai_tooltip(owner)
    end
end

local function get_quest_title_en(quest_id)
    if utils.is_forever then
        return C_QuestLog.GetTitleForQuestID(quest_id)
    end
    return C_QuestLog.GetQuestInfo(quest_id)
end

-- quest text the game has just set
local function translate_quest_text(widget, text, text_uk_getter, quest_id)
    local text_uk = type(text) == "string" and text_uk_getter(quest_id, text)
    if not text_uk then
        return
    end

    if text_uk_getter == entries.get_quest_title then
        local title_en = get_quest_title_en(quest_id) or GetTitleText()
        text_uk = utils.splice(text, title_en, text_uk) or text_uk
        if entries.is_quest_ai(quest_id) then
            text_uk = "|H" .. QUEST_AI_LINK .. "|h" .. assets.icon_ai_inline .. "|h " .. text_uk
        end
    end

    frame_core.is_set_text_hook_allowed = false
    widget:SetText(switcher.set_translation("quest", quest_id, text, text_uk))
    frame_core.is_set_text_hook_allowed = true
end

-- quest text as its widget gets it (Era and TBC quest log)
local function hook_quest_text(widget, text_uk_getter)
    hooksecurefunc(widget, "SetText", function (self, text)
        if frame_core.is_set_text_hook_allowed and options.can_lookup("translate_quest") then
            translate_quest_text(self, text, text_uk_getter, GetQuestLogSelectedID())
        end
    end)
end

-- classic: "(Complete)" text after a finished objective or quest log row's title
-- built of COMPLETE string, which strings.lua leaves alone to prevent taint
-- "Kobold Vermin slain: 8/8 (Complete)" -> "Kobold Vermin slain: 8/8 (Завершено)"
local function translate_complete_tag(text)
    local complete_uk = addon_table.string and addon_table.string[COMPLETE]
    local tag_en = "(" .. COMPLETE .. ")"
    if complete_uk and not utils.is_forever and type(text) == "string" and text:sub(-#tag_en) == tag_en
            and options.can_translate("translate_string") then
        return text:sub(1, -#tag_en - 1) .. "(" .. complete_uk .. ")"
    end
end

-- objective line of classic quest log: "Kobold Vermin slain: 0/8"
local function get_quest_log_objective(quest_id, text)
    return entries.translate_quest_objective(text, quest_id) or translate_complete_tag(text)
end

-- row of classic quest log: header (zone) or quest title after the game's indent
local function translate_quest_log_row(text, quest_index)
    local title, _, _, is_header, _, _, _, quest_id = GetQuestLogTitle(quest_index)
    if not title then
        return nil
    end
    local title_uk = not is_header and entries.get_quest_title(quest_id) or entries.get_glossary_text(title)
    return title_uk and utils.splice(text, title, title_uk)
end

-- Era and TBC number rows from the top of the list
local function numbered_row_quest_index(button)
    return button:GetID() + FauxScrollFrame_GetOffset(QuestLogListScrollFrame)
end

-- quest log's dummy text measures the row just set, to place its check mark, so it gets the same translation
local last_quest_log_row_en, last_quest_log_row_uk

-- Era and TBC: quest log row's title as the game sets it
local function hook_quest_log_row(button)
    hooksecurefunc(button, "SetText", function (self, text)
        if not frame_core.is_set_text_hook_allowed or type(text) ~= "string" or text == "" or not options.can_lookup("translate_quest") then
            return
        end

        local text_uk = translate_quest_log_row(text, numbered_row_quest_index(self))
        last_quest_log_row_en, last_quest_log_row_uk = text, text_uk
        self.classicua = text_uk and { en = text, uk = text_uk } or nil
        if text_uk and options.can_translate("translate_quest") and switcher.preferred_lang == "uk" then
            frame_core.is_set_text_hook_allowed = false
            self:SetText(text_uk)
            frame_core.is_set_text_hook_allowed = true
        end
    end)
end

local function on_quest_log_dummy_text(self, text)
    if frame_core.is_set_text_hook_allowed and last_quest_log_row_uk and text == last_quest_log_row_en
            and options.can_translate("translate_quest") and switcher.preferred_lang == "uk" then
        frame_core.is_set_text_hook_allowed = false
        self:SetText(last_quest_log_row_uk)
        frame_core.is_set_text_hook_allowed = true
    end
end

-- Era and TBC: quest log row's tag
local function hook_quest_log_row_tag(font_string)
    hooksecurefunc(font_string, "SetText", function (self, text)
        local text_uk = frame_core.is_set_text_hook_allowed and translate_complete_tag(text)
        if text_uk then
            frame_core.is_set_text_hook_allowed = false
            self:SetText(text_uk)
            frame_core.is_set_text_hook_allowed = true
        end
    end)
end

-- watched quest a tracker line names
local function find_watched_quest(text)
    local line_title = text:match("^%d+ %- (.+)$") or text
    for i = 1, GetNumQuestWatches() do
        -- watch with no quest in the log for a moment, which the game's tracker skips too
        local log_index = GetQuestIndexForWatch(i)
        if log_index then
            local title, _, _, _, _, _, _, quest_id = GetQuestLogTitle(log_index)
            if title == line_title then
                return quest_id, title
            end
        end
    end
end

-- line of classic clients' quest tracker: watched quest's title, then its objectives.
-- Finished quest, or one with no objectives, shows its completion text, which is the quest's objective text
local tracker_quest_id

local function translate_tracker_line(text, is_title, is_count_first)
    if is_title then
        local title
        tracker_quest_id, title = find_watched_quest(text)
        local title_uk = tracker_quest_id and entries.get_quest_title(tracker_quest_id)
        return title_uk and utils.splice(text, title, title_uk)
    end
    return tracker_quest_id and (entries.translate_quest_objective(text, tracker_quest_id, is_count_first)
        or entries.translate_finished_quest_text(tracker_quest_id, text))
end

-- Era and TBC: QuestWatchLineN, " - " before an objective, with resize on widest text
local function on_quest_watch_line_text(line, text)
    if not frame_core.is_set_text_hook_allowed or type(text) ~= "string" then
        return
    end
    line:SetWidth(0) -- back to fitting its text
    if text == "" or not options.can_lookup("translate_quest") then
        return
    end

    local objective = text:match("^ %- (.+)$")
    local text_uk
    if objective then
        local objective_uk = translate_tracker_line(objective, false)
        text_uk = objective_uk and " - " .. objective_uk
    else
        text_uk = translate_tracker_line(text, true)
    end
    line.classicua = text_uk and { en = text, uk = text_uk } or nil
    if not text_uk or not options.can_translate("translate_quest") then
        return
    end

    local width = line:GetWidth()
    frame_core.is_set_text_hook_allowed = false
    line:SetText(text_uk)
    local width_uk = line:GetWidth()
    if switcher.preferred_lang ~= "uk" then
        line:SetText(text)
    end
    frame_core.is_set_text_hook_allowed = true
    line:SetWidth(math_max(width, width_uk))
end

-- Wrath+: tracker line
local function size_watch_frame_line(line, full_height)
    if line.text:GetHeight() > WATCHFRAME_LINEHEIGHT then
        if full_height then
            line:SetHeight(line.text:GetHeight() + 4)
        else
            line:SetHeight(WATCHFRAME_MULTIPLE_LINEHEIGHT)
            line.text:SetHeight(WATCHFRAME_MULTIPLE_LINEHEIGHT)
        end
    else
        line:SetHeight(WATCHFRAME_LINEHEIGHT)
    end
end

-- Wrath+ tracker lines with translations (game keeps its own list private) for language switch
local watch_frame_lines = {}

-- Wrath+: WatchFrame_SetLine() sets a line's text and sizes it; objective comes count first ("0/8 Kobold Vermin slain")
-- Translation is sized again the same way; the game's count of lines stays as was made in english
local function on_watch_frame_set_line(line, _, _, is_header, text, _, _, full_height)
    if not frame_core.is_set_text_hook_allowed or type(text) ~= "string" or text == "" or not options.can_lookup("translate_quest") then
        return
    end

    local text_uk = translate_tracker_line(text, is_header, true)
    line.text.classicua = text_uk and { en = text, uk = text_uk, full_height = full_height } or nil
    if not text_uk or not options.can_translate("translate_quest") then
        return
    end

    watch_frame_lines[line] = true
    if switcher.preferred_lang == "uk" then
        line.text:SetHeight(0)
        line.text:SetText(text_uk)
        size_watch_frame_line(line, full_height)
    end
end

-- text its hook keeps in both languages, in the language shown now; one the game has set anew since is left alone
-- Returns whether it switched
local function switch_quest_text(widget, texts)
    local text = widget:GetText()
    if not texts or type(text) ~= "string" then
        return false
    end

    text = string_trim(text) -- Quest log titles may have spaces from other addons (Spoken play button case)
    if text ~= string_trim(texts.en) and text ~= string_trim(texts.uk) then
        return false
    end

    frame_core.is_set_text_hook_allowed = false
    widget:SetText(switcher.preferred_lang == "uk" and texts.uk or texts.en)
    frame_core.is_set_text_hook_allowed = true
    return true
end

-- Era and TBC: quest row's check mark goes after its title, measured on QuestLogDummyText (QuestLog_Update's arithmetic)
local function place_quest_log_check(row, quest_index)
    local name = row:GetName()
    local tag, check, normal_text = _G[name .. "Tag"], _G[name .. "Check"], _G[name .. "NormalText"]
    frame_core.is_set_text_hook_allowed = false
    QuestLogDummyText:SetText(row:GetText())
    frame_core.is_set_text_hook_allowed = true

    local is_watched = IsQuestWatched(quest_index)
    local tag_text = tag:GetText()
    if tag_text and tag_text ~= "" then
        local max_width = 275 - 15 - tag:GetWidth()
        normal_text:SetWidth(max_width)
        if is_watched then
            local text_width = math_min(QuestLogDummyText:GetWidth(), max_width)
            check:SetPoint("LEFT", row, "LEFT", text_width + (normal_text:GetWidth() + 24 < 275 and 24 or 10), 0)
        end
    else
        if normal_text:GetWidth() > 275 then
            normal_text:SetWidth(260)
        end
        if is_watched then
            if normal_text:GetWidth() + 24 < 275 then
                check:SetPoint("LEFT", row, "LEFT", QuestLogDummyText:GetWidth() + 24, 0)
            else
                check:SetPoint("LEFT", normal_text, "LEFT", normal_text:GetWidth(), 0)
            end
        end
    end
end

-- Wrath+: row's title is cut to end before its tag and check mark (QuestLogTitleButton_Resize's arithmetic)
local function fit_quest_log_row(button)
    local normal_text = button.normalText
    local right_edge = button:GetLeft() + button:GetWidth()
    if button.tag:IsShown() then
        right_edge = right_edge - button.tag:GetWidth() - 4
    end
    if button.check:IsShown() then
        right_edge = right_edge - button.check:GetWidth() - 2
    end
    normal_text:SetWidth(normal_text:GetWidth() - math_max(normal_text:GetRight() - right_edge, 0))
end

-- Wrath+: quest log row's title and tag, after the game's last call for the row.
local function update_quest_log_row(button)
    local tag_uk = translate_complete_tag(button.tag:GetText())
    if tag_uk then
        button.tag:SetText(tag_uk)
    end

    local normal_text = button.normalText
    local text = normal_text:GetText()
    local text_uk = text and options.can_lookup("translate_quest") and translate_quest_log_row(text, button:GetID())
    normal_text.classicua = text_uk and { en = text, uk = text_uk } or nil

    local is_uk_shown = text_uk and options.can_translate("translate_quest") and switcher.preferred_lang == "uk"
    if tag_uk or is_uk_shown then
        normal_text:SetWidth(0) -- text measures itself
        normal_text:SetText(is_uk_shown and text_uk or text)
        fit_quest_log_row(button)
    end
end

frame_quests.switch_quest_log_rows = function ()
    if not is_quest_log_hooked then
        return
    end

    if utils.is_classic or utils.is_tbc then
        for i = 1, QUESTS_DISPLAYED do
            local row = _G["QuestLogTitle" .. i]
            if row and row:IsVisible() and switch_quest_text(row, row.classicua) and not row.isHeader then
                place_quest_log_check(row, numbered_row_quest_index(row))
            end
        end
        return
    end

    for _, button in ipairs(QuestLogListScrollFrame.buttons) do
        if button:IsVisible() then
            button.normalText:SetWidth(0) -- text measures itself
            switch_quest_text(button.normalText, button.normalText.classicua)
            fit_quest_log_row(button)
        end
    end
end

-- Era and TBC: each line is already as wide as the wider of its texts; Wrath+ sizes its lines again
frame_quests.switch_quest_tracker_lines = function ()
    if not is_quest_tracker_hooked then
        return
    end

    if utils.is_classic or utils.is_tbc then
        for i = 1, MAX_QUESTWATCH_LINES do
            local line = _G["QuestWatchLine" .. i]
            if line and line:IsVisible() then
                switch_quest_text(line, line.classicua)
            end
        end
        return
    end

    for line in pairs(watch_frame_lines) do
        local texts = line.text.classicua
        if line:IsVisible() and texts then
            local height = line.text:GetHeight()
            line.text:SetHeight(0)
            if switch_quest_text(line.text, texts) then
                size_watch_frame_line(line, texts.full_height)
            else
                line.text:SetHeight(height)
            end
        end
    end
end

-- Wrath+: tracker quest's menu names it in its title
local function modify_watch_frame_link_menu(owner, root_description)
    if owner.type ~= "QUEST" or not options.can_translate("translate_quest") or switcher.preferred_lang ~= "uk" then
        return
    end

    for _, element in root_description:EnumerateElementDescriptions() do
        local text = MenuUtil.GetElementText(element)
        local quest_id = type(text) == "string" and find_watched_quest(text)
        local title_uk = quest_id and entries.get_quest_title(quest_id)
        if title_uk then
            frame_core.show_menu_text(element, title_uk)
            return
        end
    end
end

-- Wrath+: quest names in popups above the tracker (quests to accept or complete)
local function update_auto_quest_popups()
    if not options.can_translate("translate_quest") or switcher.preferred_lang ~= "uk" then
        return
    end

    for i = 1, GetNumAutoQuestPopUps() do
        local frame = _G["WatchFrameAutoQuestPopUp" .. i]
        local name = frame and frame.questID and frame.ScrollChild.QuestName
        local title_uk = name and entries.get_quest_title(frame.questID)
        local text_uk = title_uk and utils.splice(name:GetText(), get_quest_title_en(frame.questID), title_uk)
        if text_uk then
            name:SetText(text_uk)
        end
    end
end

-- the quest window shows either the quest log's selected quest or the one an npc offers
local function quest_info_quest_id()
    if not QuestInfoFrame.questLog then
        return GetQuestID()
    end
    return utils.is_forever and C_QuestLog.GetSelectedQuest() or GetQuestLogSelectedID()
end

-- quest list on the map (Forever and Wrath+): the game sizes every quest button by its title right after setting it,
-- so each title is swapped and its button resized before the game lays the list out
local function update_quest_log_list()
    if switcher.preferred_lang ~= "uk" or not options.can_translate("translate_quest") then
        return
    end

    local buttons_by_quest_id = {}

    for button in QuestScrollFrame.titleFramePool:EnumerateActive() do
        buttons_by_quest_id[button.questID] = button
        local title_uk = entries.get_quest_title(button.questID)
        local text = button.Text:GetText()
        -- the title is shown with the quest level and icons around it
        local title_en = utils.is_forever and button.info.title or GetQuestLogTitle(GetQuestLogIndexByID(button.questID))
        local text_uk = title_uk and utils.splice(text, title_en, title_uk)
        if text_uk then
            local height = button.Text:GetHeight()
            button.Text:SetText(text_uk)
            button:SetHeight(button:GetHeight() + button.Text:GetHeight() - height)
        end
    end

    -- objectives (or completion text) under the title
    for objective in QuestScrollFrame.objectiveFramePool:EnumerateActive() do
        local text = objective.Text:GetText()
        local text_uk = entries.translate_quest_objective(text, objective.questID)
            or entries.translate_finished_quest_text(objective.questID, text)
        if text_uk then
            local height = objective.Text:GetStringHeight()
            objective.Text:SetText(text_uk)

            local height_change = objective.Text:GetStringHeight() - height
            objective:SetHeight(objective:GetHeight() + height_change)
            local button = buttons_by_quest_id[objective.questID]
            button:SetHeight(button:GetHeight() + height_change)
        end
    end

    for button in QuestScrollFrame.headerFramePool:EnumerateActive() do
        local text_uk = entries.get_glossary_text(button:GetText(), nil, "zone")
        if text_uk then
            button:SetText(text_uk)
        end
    end
end

-- quest objectives in the quest window, a text each
local function update_quest_info_objectives()
    local is_looked_up = options.can_lookup("translate_quest")
    local quest_id = is_looked_up and quest_info_quest_id()
    for _, objective in ipairs(QuestInfoObjectivesFrame.Objectives) do
        local text = objective:IsShown() and objective:GetText()
        local text_uk = text and is_looked_up and entries.translate_quest_objective(text, quest_id)
        if text_uk then
            objective:SetText(switcher.set_translation("quest", quest_id, text, text_uk))
        else
            local tagged_uk = translate_complete_tag(text)
            if tagged_uk then
                objective:SetText(tagged_uk)
            end
        end
    end
end

-- rewards frame ends where its lowest part does, as the game sums them.
-- Our labels change its parts' height, and the game's sum can be a line short:
-- TBC counted english choose label as one line and showed it wrapped to two
frame_quests.fit_quest_reward_labels = function ()
    local rewards_frame = QuestInfoFrame and QuestInfoFrame.rewardsFrame
    local top = rewards_frame and rewards_frame:IsShown() and rewards_frame:GetTop()
    if not top or utils.is_secret(top) then
        return
    end

    local money = rewards_frame.MoneyFrame
    local parts = { rewards_frame:GetRegions() }
    for _, child in ipairs({ rewards_frame:GetChildren() }) do
        parts[#parts + 1] = child
    end

    local bottom
    for _, part in ipairs(parts) do
        -- chosen item's highlight left out: it hangs 16 below its item
        if part:IsShown() and part ~= rewards_frame.ItemHighlight then
            local height, part_bottom = part:GetHeight(), part:GetBottom()
            if utils.is_secret(height) or utils.is_secret(part_bottom) then
                return
            end
            if part_bottom and height > 0 and part ~= money then
                bottom = math_min(bottom or part_bottom, part_bottom)
            end
        end
    end

    -- money beside "You will receive:" left out, as the game does; money below the rest (the map's) counts
    if bottom and money and money:IsShown() and (money:GetTop() or bottom) < bottom then
        bottom = money:GetBottom() or bottom
    end
    if bottom then
        rewards_frame:SetHeight(top - bottom)
    end
end

-- reward labels the game words by quest ("You will receive:")
local function update_quest_reward_labels()
    local rewards_frame = QuestInfoFrame and QuestInfoFrame.rewardsFrame
    if not rewards_frame then
        return
    end

    for _, label in ipairs({ rewards_frame.ItemChooseText, rewards_frame.ItemReceiveText }) do
        local text = label:GetText()
        local text_uk = text and entries.get_glossary_text(text)
        if text_uk then
            label.classicua = { en = text, uk = text_uk }
            label:SetText(switcher.preferred_lang == "uk" and text_uk or text)
        end
    end
    frame_quests.fit_quest_reward_labels()
end

-- Quest window's texts are translated once the game has filled the window
local function translate_quest_info_text(widget, parent_frame, text_uk_getter, quest_id)
    if widget:GetParent() == parent_frame then
        translate_quest_text(widget, widget:GetText(), text_uk_getter, quest_id)
    end
end

local function update_quest_info_texts(_, parent_frame)
    update_quest_reward_labels()
    update_quest_info_objectives()

    -- "Learn Spell: (Complete)" label
    local learn_label = QuestInfoSpellObjectiveLearnLabel
    local learn_uk = learn_label and learn_label:IsShown() and translate_complete_tag(learn_label:GetText())
    if learn_uk then
        learn_label:SetText(learn_uk)
    end

    if not options.can_lookup("translate_quest") then
        return
    end

    local quest_id = quest_info_quest_id()
    translate_quest_info_text(QuestInfoTitleHeader, parent_frame, entries.get_quest_title, quest_id)
    translate_quest_info_text(QuestInfoDescriptionText, parent_frame, entries.get_quest_description, quest_id)
    translate_quest_info_text(QuestInfoObjectivesText, parent_frame, entries.get_quest_objective, quest_id)
    translate_quest_info_text(QuestInfoRewardText, parent_frame, entries.get_quest_completion, quest_id)
end

-- Wrath+ quest log: Leatrix Plus there writes level and english title over translation once the game has shown the quest
-- Title the switcher knows is translated already, or the english a switch asked for
local function update_quest_log_title()
    local quest_id, title = GetQuestLogSelectedID(), QuestInfoTitleHeader:GetText()
    if options.can_lookup("translate_quest") and switcher.get_translation("quest", quest_id, title) ~= title then
        translate_quest_info_text(QuestInfoTitleHeader, QuestLogDetailScrollChildFrame, entries.get_quest_title, quest_id)
    end
end

-- quest progress window's title and text
local function update_quest_progress_texts()
    if not options.can_lookup("translate_quest") then
        return
    end

    local quest_id = GetQuestID()
    local title, text = GetTitleText(), GetProgressText()
    if QuestProgressTitleText:GetText() == title then
        translate_quest_text(QuestProgressTitleText, title, entries.get_quest_title, quest_id)
    end
    if QuestProgressText:GetText() == text then
        translate_quest_text(QuestProgressText, text, entries.get_quest_progress, quest_id)
    end
end

-- window of an npc that only offers quests: its greeting and quest titles, by the gossip option.
-- Forever finds a title by quest id
-- classic clients give no id, so title is found by text and swapped in the text the game shows ("|cff000000%s (low level)|r")
local function update_quest_greeting()
    if not options.can_lookup("translate_gossip") then
        frame_hooks.mark_ai_translation(QuestGreetingScrollFrame, false)
        return
    end

    -- object offering quests has no npc: its texts are kept under 0
    local npc_id = utils.npc_id_from_unit_id("npc")
    local text = GreetingText:GetText()
    local text_uk, is_ai = entries.get_gossip_text_for_npc_talk(utils.gossip_key_from_unit_id("npc"), text)
    if text_uk then
        GreetingText:SetText(switcher.set_translation("gossip", npc_id or 0, text, text_uk))
    end
    frame_hooks.mark_ai_translation(QuestGreetingScrollFrame, text_uk and is_ai and options.can_translate("translate_gossip"))

    for button in quest_greeting_title_buttons() do
        local text = button:GetText()
        local title_uk
        if utils.is_forever then
            local quest_id
            if button.isActive == 1 then
                quest_id = GetActiveQuestID(button:GetID())
            else
                quest_id = select(5, GetAvailableQuestInfo(button:GetID()))
            end
            title_uk = quest_id and entries.get_quest_title(quest_id)
        else
            local title_en = button.isActive == 1 and GetActiveTitle(button:GetID()) or GetAvailableTitle(button:GetID())
            local name_uk = entries.get_glossary_text(title_en)
            title_uk = name_uk and utils.splice(text, title_en, name_uk)
        end

        if title_uk then
            set_quest_greeting_title(button, switcher.set_translation("gossip", npc_id or 0, text, title_uk))
        end
    end
end

-- quest lists: the quest log's rows, the map's list (the selected quest's texts go with the quest window's)
local function hook_quest_log()
    if utils.is_classic or utils.is_tbc then
        -- numbered quest log rows
        for i = 1, QUESTS_DISPLAYED do
            local row = _G["QuestLogTitle" .. i]
            if row then
                hook_quest_log_row(row)
            end
            local tag = _G["QuestLogTitle" .. i .. "Tag"]
            if tag then
                hook_quest_log_row_tag(tag)
            end
        end
        hooksecurefunc(QuestLogDummyText, "SetText", on_quest_log_dummy_text)
    elseif not utils.is_forever then -- Wrath+
        hooksecurefunc("QuestLogTitleButton_Resize", update_quest_log_row)

        -- quest list on the map: last call before the game lays it out
        hooksecurefunc("QuestPOI_HideUnusedButtons", function (parent)
            if parent == QuestScrollFrame.Contents then
                update_quest_log_list()
            end
        end)
    else -- Forever
        -- last call before QuestLogQuests_Update() lays the list out; our Layout() call would taint the map
        hooksecurefunc(QuestScrollFrame, "UpdateBackground", update_quest_log_list)
    end
end

local function hook_quest_tracker()
    if utils.is_classic or utils.is_tbc then
        -- numbered tracker lines
        for i = 1, MAX_QUESTWATCH_LINES do
            local line = _G["QuestWatchLine" .. i]
            if line then
                hooksecurefunc(line, "SetText", on_quest_watch_line_text)
            end
        end
    elseif not utils.is_forever then -- Wrath+
        hooksecurefunc("WatchFrame_SetLine", on_watch_frame_set_line)
        frame_core.modify_menu("MENU_WATCH_FRAME_LINK", modify_watch_frame_link_menu)
        hooksecurefunc("WatchFrame_Update", update_auto_quest_popups)
    else -- Forever
        hooksecurefunc(QuestObjectiveTracker, "LayoutContents", update_forever_quest_tracker)
        hooksecurefunc(QuestObjectiveTracker, "UpdateHeight", update_forever_quest_tracker_height)
    end
end

frame_quests.prepare_quest_texts = function ()
    -- quest window; QUEST_ITEM_UPDATE redraws the rewards by QuestInfo_ShowRewards alone
    hooksecurefunc("QuestFrameProgressItems_Update", frame_quests.update_quest_required_item_names)
    hooksecurefunc("QuestFrameProgressItems_Update", update_quest_progress_texts)
    hooksecurefunc("QuestFrame_SetPortrait", frame_quests.update_quest_npc_name)
    hooksecurefunc("QuestInfo_Display", frame_quests.update_quest_reward_names)
    hooksecurefunc("QuestInfo_Display", update_quest_info_texts)
    hooksecurefunc("QuestInfo_ShowRewards", frame_quests.update_quest_reward_names)
    hooksecurefunc("QuestInfo_ShowRewards", update_quest_reward_labels)
    if not utils.is_forever then
        -- rewards in classic clients' quest log
        hooksecurefunc("QuestFrameItems_Update", frame_quests.update_quest_frame_item_names)
    else
        hooksecurefunc("QuestInfo_OnHyperlinkEnter", on_quest_info_hyperlink_enter)
    end
    if utils.is_classic or utils.is_tbc then
        -- quest log texts
        hook_quest_text(QuestLogQuestTitle,         entries.get_quest_title)
        hook_quest_text(QuestLogQuestDescription,   entries.get_quest_description)
        hook_quest_text(QuestLogObjectivesText,     entries.get_quest_objective)
        for i = 1, MAX_OBJECTIVES do
            hook_quest_text(_G["QuestLogObjective" .. i], get_quest_log_objective)
        end
    elseif not utils.is_forever then -- Wrath+
        -- quest log (its quest is shown in the quest window's texts)
        hooksecurefunc("QuestLog_UpdateQuestDetails", update_quest_log_title)
    end

    is_quest_log_hooked = options.account.translate_quest_log
    if is_quest_log_hooked then
        hook_quest_log()
    end
    is_quest_tracker_hooked = options.account.translate_quest_tracker
    if is_quest_tracker_hooked then
        hook_quest_tracker()
    end

    -- the greeting panel runs QuestFrameGreetingPanel_OnShow() as its OnShow (bound in xml, so hooked as a script) and
    -- by name to redraw on QUEST_LOG_UPDATE
    QuestFrameGreetingPanel:HookScript("OnShow", update_quest_greeting)
    hooksecurefunc("QuestFrameGreetingPanel_OnShow", update_quest_greeting)
end
