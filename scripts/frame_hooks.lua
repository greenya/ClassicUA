local _, addon_table = ...

local assets       = addon_table.use("assets") ---@class assets_class
local dev_log      = addon_table.use("dev_log") ---@class dev_log_class
local entries      = addon_table.use("entries") ---@class entries_class
local frame_core   = addon_table.use("frame_core") ---@class frame_core_class
local frame_gossip = addon_table.use("frame_gossip") ---@class frame_gossip_class
local frame_hooks  = addon_table.use("frame_hooks") ---@class frame_hooks_class
local frame_quests = addon_table.use("frame_quests") ---@class frame_quests_class
local frame_zones  = addon_table.use("frame_zones") ---@class frame_zones_class
local frames       = addon_table.use("frames") ---@class frames_class
local options      = addon_table.use("options") ---@class options_class
local switcher     = addon_table.use("switcher") ---@class switcher_class
local tooltip_core = addon_table.use("tooltip_core") ---@class tooltip_core_class
local utils        = addon_table.use("utils") ---@class utils_class

local math_max              = _G.math.max
local math_min              = _G.math.min
local string_format         = _G.string.format
local string_gmatch         = _G.string.gmatch
local string_trim           = _G.string.trim
local C_GossipInfo_GetText  = _G.C_GossipInfo.GetText -- pinned before our post-hook wraps it
local C_QuestLog            = _G.C_QuestLog
local GetQuestID            = _G.GetQuestID
local GetQuestLogQuestText  = _G.GetQuestLogQuestText
local GetQuestLogSelectedID = _G.GetQuestLogSelectedID
local UnitName              = _G.UnitName

frame_core.is_set_text_hook_allowed = true

local hooked_labels = {
    { frame=CurrentQuestsText }, -- "Current Quests"
    { frame=AvailableQuestsText }, -- "Available Quests"
    { frame=QuestInfoDescriptionHeader }, -- "Description"
    { frame=QuestInfoObjectivesHeader }, -- "Quest Objectives"
    { frame=QuestInfoRewardsFrame.Header }, -- "Rewards"
    { frame=QuestInfoRewardsFrame.ItemChooseText }, -- "You will be able to choose one of these rewards:", "Choose your reward:"
    { frame=QuestInfoRewardsFrame.ItemReceiveText }, -- "You will receive:"
    { frame=QuestInfoRewardsFrame.PlayerTitleText }, -- "You shall be granted the title:"
    { frame=QuestInfoXPFrame.ReceiveText }, -- "Experience:"
    { frame=QuestProgressRequiredItemsText }, -- "Required items:"
    { frame=QuestProgressRequiredMoneyText }, -- "Required Money:"
    { frame=QuestLogDescriptionTitle }, -- "Description"
    { frame=QuestLogRewardTitleText }, -- "Rewards"
    { frame=QuestLogItemChooseText }, -- "You will be able to choose one of these rewards:"
    { frame=QuestLogItemReceiveText }, -- "You will receive:", "You will also receive:"
}

frame_core.npc_name_in_preferred_lang = function (unit_id)
    if not options.can_translate("translate_npc") then
        return
    end

    local npc_id = utils.npc_id_from_unit_id(unit_id)
    local entry = npc_id and entries.get_entry("npc", npc_id)
    if not entry then
        return
    end

    local name = entries.get_npc_name_and_tag(entry, unit_id)
    return switcher.preferred_lang == "uk" and utils.cap(name) or UnitName(unit_id)
end

frame_hooks.update_gossip_npc_name = function ()  -- todo: move from frame_hooks?
    local name = GossipFrame.SetGossipTitle and frame_core.npc_name_in_preferred_lang("npc")
    if name then
        GossipFrame:SetGossipTitle(name)
    end
end

frame_quests.update_quest_npc_name = function ()
    local name = frame_core.npc_name_in_preferred_lang("questnpc")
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

local function gossip_translation(get_text, ...)
    local npc_id = utils.npc_id_from_unit_id("npc")
    if not npc_id or not options.can_lookup("translate_gossip") then
        return
    end

    local text_uk = get_text(npc_id, ...)
    return options.can_translate("translate_gossip") and text_uk or nil
end

local function get_gossip_quest_title(_, info)
    return entries.get_quest_title(info.questID) or entries.get_glossary_text(info.title)
end

local function set_gossip_row_text(row, text_en, text_uk)
    row:SetText(switcher.preferred_lang == "uk" and text_uk or text_en)
    row:Resize()
end

-- a player reply as GossipOptionButtonMixin:Setup() shows it
local function gossip_reply_text(info, name)
    local flags = info.flags or 0
    local prepends = {}
    if FlagsUtil.IsSet(flags, Enum.GossipOptionRecFlags.QuestLabelPrepend) then
        prepends[#prepends + 1] = QUEST_PREPEND
    end
    if FlagsUtil.IsSet(flags, Enum.GossipOptionRecFlags.PlayMovieLabelPrepend) then
        prepends[#prepends + 1] = PLAY_MOVIE_PREPEND
    end
    return #prepends > 0 and string_format(GOSSIP_OPTION_PREPEND, table.concat(prepends, " "), name) or name
end

-- a quest title as GossipSharedQuestButtonMixin:UpdateTitleForQuest() shows it
local function gossip_quest_text(info, title)
    local format = info.isIgnored and IGNORED_QUEST_DISPLAY or info.isTrivial and TRIVIAL_QUEST_DISPLAY
        or NORMAL_QUEST_DISPLAY
    return string_format(format, title)
end

local function on_gossip_reply_setup(row, info)
    local text_uk = gossip_translation(entries.get_gossip_text_for_player_reply, info.name)
    if text_uk then
        set_gossip_row_text(row, gossip_reply_text(info, info.name), gossip_reply_text(info, text_uk))
    end
end

local function on_gossip_quest_setup(row, info)
    local title_uk = gossip_translation(get_gossip_quest_title, info)
    if title_uk then
        set_gossip_row_text(row, gossip_quest_text(info, info.title), gossip_quest_text(info, title_uk))
    end
end

local function on_gossip_npc_talk_setup(row, text)
    local text_uk = gossip_translation(entries.get_gossip_text_for_npc_talk, text)
    if text_uk then
        row.GreetingText:SetText(switcher.preferred_lang == "uk" and text_uk or text)
        row:SetHeight(row.GreetingText:GetHeight())
    end
end

-- the game measures the npc's text on a hidden copy by its english text right after reading it, so the copy's height is set to fit ours
local function on_gossip_get_text()
    for _, child in ipairs({ GossipFrame:GetChildren() }) do
        local font_string = child.GreetingText
        if font_string then
            font_string:SetHeight(0) -- back to fitting its text
            local text_uk = switcher.preferred_lang == "uk"
                and gossip_translation(entries.get_gossip_text_for_npc_talk, C_GossipInfo_GetText())
            if text_uk then
                font_string:SetText(text_uk)
                font_string:SetHeight(font_string:GetHeight())
            end
            return
        end
    end
end

-- the rows shown after language switch
-- classic clients then lay the window out anew, so the rows fit
-- on Forever layout fills QuestCache, adding @taint, which blocks the map in combat
frame_gossip.update_gossip_scroll_box = function ()
    local scroll_box = GossipFrame.GreetingPanel.ScrollBox
    for _, row in scroll_box:EnumerateFrames() do
        local data = row.GetElementData and row:GetElementData()
        local button_type = data and data.buttonType
        if button_type == GOSSIP_BUTTON_TYPE_TITLE then
            on_gossip_npc_talk_setup(row, data.text)
        elseif button_type == GOSSIP_BUTTON_TYPE_OPTION then
            on_gossip_reply_setup(row, data.info)
        elseif button_type == GOSSIP_BUTTON_TYPE_ACTIVE_QUEST or button_type == GOSSIP_BUTTON_TYPE_AVAILABLE_QUEST then
            on_gossip_quest_setup(row, data.info)
        end
    end

    if not utils.is_forever then
        on_gossip_get_text()

        -- the same calculator, set again, drops the sizes the view keeps
        local view = scroll_box:GetView()
        view:SetElementExtentCalculator(view:GetElementExtentCalculator())
        scroll_box:FullUpdate(ScrollBoxConstants.UpdateImmediately)
    end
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
    local npc_id = utils.npc_id_from_unit_id("npc")
    if not npc_id then
        return
    end

    for button in quest_greeting_title_buttons() do
        local found = switcher.get_translation("gossip", npc_id, button:GetText())
        if found then
            set_quest_greeting_title(button, found)
        end
    end
end

local lang_switchers = {
    -- quests
    { hd_type="quest", parent={ frame=QuestDetailScrollFrame, point="TOPRIGHT", x=-6, y=-10 },
      post_update=function ()
          frame_quests.update_quest_npc_name()
          frame_quests.update_quest_reward_names()
      end },
    { hd_type="quest", parent={ frame=QuestProgressScrollFrame, point="TOPRIGHT", x=-6, y=-10 },
      post_update=function ()
          frame_quests.update_quest_npc_name()
          frame_quests.update_quest_required_item_names()
      end },
    { hd_type="quest", parent={ frame=QuestRewardScrollFrame, point="TOPRIGHT", x=-6, y=-10 },
      post_update=function ()
          frame_quests.update_quest_npc_name()
          frame_quests.update_quest_reward_names()
      end },
    { hd_type="quest", parent={ frame=QuestLogDetailScrollFrame, point="TOPRIGHT", x=-8, y=-12 },
      post_update=function ()
          frame_quests.update_quest_reward_names()
          frame_quests.update_quest_frame_item_names("QuestLog")
      end },
    { hd_type="quest", parent={ frame=QuestMapDetailsScrollFrame, point="TOPRIGHT", x=-2, y=-4 },
      extra_target=QuestMapFrame and QuestMapFrame.DetailsFrame and QuestMapFrame.DetailsFrame.RewardsFrame or nil,
      post_update=function () frame_quests.update_quest_reward_names() end },

    -- item texts (books, notes, scrolls)
    { hd_type="item_text", parent={ frame=ItemTextScrollFrame, point="TOPRIGHT", x=-2, y=-12 },
      extra_target=ItemTextFrame,
      post_update=function ()
          if ItemTextFrame.classicua.refresh then
              ItemTextFrame.classicua.refresh()
          end
          utils.update_item_text_scrollbar()
      end },

    -- gossips (npc talk and player replies)
    { hd_type="gossip", parent={ frame=GossipFrameInset, relative_to=GossipFrame.GreetingPanel.ScrollBox,
                                 point="TOPRIGHT", x=-12, y=-10 },
      post_update=function ()
          frame_gossip.update_gossip_scroll_box()
          frame_hooks.update_gossip_npc_name()
      end },
    { hd_type="gossip", parent={ frame=QuestGreetingScrollFrame, point="TOPRIGHT", x=-6, y=-10 },
      post_update=function ()
          frame_quests.update_quest_npc_name()
          frame_quests.update_quest_greeting_titles()
      end },
}

local function on_hooked_label_set_text(self, text)
    if not frame_core.is_set_text_hook_allowed then
        return
    end

    local at = addon_table

    -- we don't know the language of the "text" arg, as game could just pass value of
    -- a global string, e.g. REWARD_ITEMS_ONLY, which we already changed in string.lua
    self.classicua.en = at.string_back[text] or text
    self.classicua.uk = entries.get_glossary_text(text, text)

    local new_text = switcher.preferred_lang == "uk" and self.classicua.uk or self.classicua.en
    if new_text then
        frame_core.is_set_text_hook_allowed = false
        self:SetText(new_text)
        frame_core.is_set_text_hook_allowed = true
    end
end

local function prepare_hooked_labels()
    for _, l in ipairs(hooked_labels) do
        if l.frame then
            l.frame.classicua = {}
            hooksecurefunc(l.frame, "SetText", on_hooked_label_set_text)
        end
    end
end

local function update_hooked_labels()
    for _, l in ipairs(hooked_labels) do
        if l.frame then
            local text = l.frame:GetText()
            if text then
                l.frame:SetText(text)
            end
        end
    end
end

local function translate_hooked_data_text(data_type, data_key, text)
    local lookup_texts = { text }
    local post_formatting = {}

    if data_type == "quest" then
        -- try Leatrix Plus quest header format, e.g. [44+] Quest Title Goes Here
        local quest_prefix, quest_title = string_gmatch(text, "(%[.+%]) (.*)")()
        if quest_prefix and quest_title then
            lookup_texts[#lookup_texts + 1] = quest_title
            post_formatting[quest_title] = quest_prefix .. " %s"
        end
    elseif data_type == "item_text" then
        -- apparently, game prefixes text with "\n", and we do the same here for authenticity
        -- more at https://www.townlong-yak.com/framexml/era/Blizzard_UIPanels_Game/ItemTextFrame.lua#69
        if text:find("^\n") then
            post_formatting[text] = "\n%s"
        end
    end

    for _, t in ipairs(lookup_texts) do
        local found = switcher.get_translation(data_type, data_key, t)
        if found then
            if post_formatting[t] then
                found = string_format(post_formatting[t], found)
            end
            return found
        end
    end
end

local function update_lang_switcher_translation_for_frame(self, hd_type, hd_key, depth)
    depth = depth or 1
    if depth > 6 then
        if options.account.dev_mode then
            local issue_key = self:GetDebugName() or "???"
            dev_log.issue(issue_key, "переповнення глибини пошуку в update_lang_switcher_translation_for_frame")
        end
        return
    end

    local is_lang_uk = switcher.preferred_lang == "uk"

    for _, region in ipairs({ self:GetRegions() }) do
        if region.GetText and region.SetText then
            if region.classicua then
                region:SetText(is_lang_uk and region.classicua.uk or region.classicua.en)
            else
                local text = region:GetText()
                if type(text) == "string" and text ~= "" then
                    local found = translate_hooked_data_text(hd_type, hd_key, text)
                    if found then
                        region:SetText(found)
                    end
                end
            end
        end
    end

    for _, child in ipairs({ self:GetChildren() }) do
        if child:IsShown() then
            update_lang_switcher_translation_for_frame(child, hd_type, hd_key, depth + 1)
        end
    end
end

local function update_lang_switcher_tooltip(frame)
    frame.tooltip_text = switcher.preferred_lang == "uk" and "Показати оригінал" or "Показати переклад"

    if GameTooltip:IsShown() and GameTooltip:GetOwner() == frame then
        GameTooltip:SetText(frame.tooltip_text, nil, nil, nil, nil, true)
    end
end

local function update_lang_switchers()
    frame_core.is_set_text_hook_allowed = false

    for _, s in ipairs(lang_switchers) do
        if s.frame then
            s.frame:SetChecked(switcher.preferred_lang == "en")
            update_lang_switcher_tooltip(s.frame)

            local hd_key
            if s.hd_type == "quest" then
                hd_key = utils.get_currently_viewed_quest_id()
            elseif s.hd_type == "item_text" then
                hd_key = utils.get_currently_viewed_text_id()
            elseif s.hd_type == "gossip" then
                hd_key = utils.npc_id_from_unit_id("npc")
            end

            if s.hd_type and hd_key and s.frame:IsVisible() then
                update_lang_switcher_translation_for_frame(s.frame:GetParent(), s.hd_type, hd_key)

                if s.extra_target then
                    update_lang_switcher_translation_for_frame(s.extra_target, s.hd_type, hd_key)
                end

                if s.post_update then
                    s.post_update()
                end
            end
        end
    end

    frame_core.is_set_text_hook_allowed = true
end

-- the game decorates a quest title (the quest level, a dungeon icon, "Failed"), so only the english title in the text
-- is swapped; nil when the text has no such title
local function splice_quest_title(text, title_en, title_uk)
    local from, to
    if text and title_en and title_en ~= "" then
        from, to = text:find(title_en, 1, true)
    end
    return from and text:sub(1, from - 1) .. title_uk .. text:sub(to + 1)
end

local function translate_finished_quest_text(quest_id, text)
    local log_index = utils.is_forever and C_QuestLog.GetLogIndexForQuestID(quest_id) or GetQuestLogIndexByID(quest_id)
    local _, objective_en = GetQuestLogQuestText(log_index)
    return text == objective_en and entries.get_quest_objective(quest_id)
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
            local text_uk = title_uk and splice_quest_title(text, C_QuestLog.GetTitleForQuestID(quest_id), title_uk)
            if text_uk then
                block.HeaderText.classicua = { en=text, uk=text_uk, shown=text }
            end

            for key, line in pairs(block.usedLines) do
                local text_en = line.Text:GetText()
                local text_uk = type(key) == "number" and entries.translate_quest_objective(text_en, quest_id)
                    or key == "QuestComplete" and translate_finished_quest_text(quest_id, text_en)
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
    local added_height = forever_quest_tracker_added_height

    for _, block in pairs(forever_quest_tracker_blocks()) do
        if block.used then
            switch_forever_quest_tracker_block(block)
        end
    end

    QuestObjectiveTracker:SetHeight(QuestObjectiveTracker:GetHeight() + forever_quest_tracker_added_height - added_height)
end

-- texts that language switch changes outside switcher windows: without calling game's own refresh (would add @taint) and reorder of tracked quests
local function update_known_game_ui_places()
    if utils.is_forever then
        frame_quests.switch_forever_quest_tracker()
        return
    end

    frame_quests.switch_quest_log_rows()
    frame_quests.switch_quest_tracker_lines()
end

local function create_lang_switcher_frame(parent, relative_to, point, x, y)
    local root = CreateFrame("CheckButton", nil, parent)
    root:SetPoint(point, relative_to or parent, x, y)
    root:SetSize(40, 40)

    root:SetNormalTexture(assets.icon_scroll)
    root:GetNormalTexture():SetBlendMode("ADD")
    root:GetNormalTexture():SetGradient("VERTICAL", CreateColor(1, 1, 0, 1), CreateColor(0, 0, 0.8, 1))

    root:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

    root:SetCheckedTexture(assets.icon_scroll)
    root:GetCheckedTexture():SetBlendMode("ADD")
    root:GetCheckedTexture():SetGradient("VERTICAL", CreateColor(1, 1, 0, 0.6), CreateColor(0, 0, 0.8, 0.6))

    frames.add_tooltip_for_frame(root, "ANCHOR_RIGHT", nil)
    update_lang_switcher_tooltip(root)

    root:SetScript("OnClick", function (self)
        switcher.preferred_lang = self:GetChecked() and "en" or "uk"
        update_lang_switchers()
        update_hooked_labels()
        update_known_game_ui_places()
    end)

    return root
end

local function prepare_lang_switchers()
    for _, switcher in ipairs(lang_switchers) do
        local p = switcher.parent
        if p.frame then
            switcher.frame = create_lang_switcher_frame(p.frame, p.relative_to, p.point, p.x, p.y)
        end
    end
end

frame_quests.prepare_quest_window_hooks = function ()
    -- NPC name in quest window
    if QuestFrame_SetPortrait then
        hooksecurefunc("QuestFrame_SetPortrait", frame_quests.update_quest_npc_name)
    end

    -- rewards in the quest talk windows, in the wrath+ world map, in cata+ quest logs
    if QuestInfo_Display then
        hooksecurefunc("QuestInfo_Display", frame_quests.update_quest_reward_names)
    end

    -- QUEST_ITEM_UPDATE repaints the rewards, without going through QuestInfo_Display
    if QuestInfo_ShowRewards then
        hooksecurefunc("QuestInfo_ShowRewards", frame_quests.update_quest_reward_names)
    end

    -- required quest items in progress window
    if QuestFrameProgressItems_Update then
        hooksecurefunc("QuestFrameProgressItems_Update", frame_quests.update_quest_required_item_names)
    end

    -- rewards in pre-cata quest log
    if QuestFrameItems_Update then
        hooksecurefunc("QuestFrameItems_Update", frame_quests.update_quest_frame_item_names)
    end
end

-- the robot icon before the title of AI translated quest
local QUEST_AI_LINK = "classicua_ai:0"

local function on_quest_info_hyperlink_enter(owner, link)
    if link == QUEST_AI_LINK then
        GameTooltip:SetOwner(owner, "ANCHOR_CURSOR_RIGHT")
        GameTooltip:SetText("Перекладено ШІ", 1, 1, 1)
        GameTooltip:AddLine("Перекладачі ще не вичитали цей текст. Переклади ШІ можна вимкнути в налаштуваннях (/ua).",
            nil, nil, nil, true)
        GameTooltip:Show()
    end
end

local function get_quest_title_en(quest_id)
    if utils.is_forever then
        return C_QuestLog.GetTitleForQuestID(quest_id)
    end
    return C_QuestLog.GetQuestInfo(quest_id)
end

local function hook_quest_text(widget, text_uk_getter, quest_id_getter)
    hooksecurefunc(widget, "SetText", function (self, text)
        if not frame_core.is_set_text_hook_allowed or type(text) ~= "string" or not options.can_lookup("translate_quest") then
            return
        end

        local quest_id = quest_id_getter()
        local text_uk = text_uk_getter(quest_id, text)
        if text_uk then
            if text_uk_getter == entries.get_quest_title then
                local title_en = get_quest_title_en(quest_id) or GetTitleText()
                text_uk = splice_quest_title(text, title_en, text_uk) or text_uk
                if entries.is_quest_ai(quest_id) then
                    text_uk = "|H" .. QUEST_AI_LINK .. "|h" .. assets.icon_ai_inline .. "|h " .. text_uk
                end
            end
            local text_new = switcher.set_translation("quest", quest_id, text, text_uk)

            frame_core.is_set_text_hook_allowed = false
            self:SetText(text_new)
            frame_core.is_set_text_hook_allowed = true
        end
    end)
end

-- objective line of classic quest log: "Kobold Vermin slain: 0/8"
local function get_quest_log_objective(quest_id, text)
    return entries.translate_quest_objective(text, quest_id)
end

-- row of classic quest log: header (zone) or quest title after the game's indent
local function translate_quest_log_row(text, quest_index)
    local title, _, _, is_header, _, _, _, quest_id = GetQuestLogTitle(quest_index)
    if not title then
        return nil
    end
    local title_uk = not is_header and entries.get_quest_title(quest_id) or entries.get_glossary_text(title)
    return title_uk and splice_quest_title(text, title, title_uk)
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

-- line of classic clients' quest tracker: watched quest's title, then its objectives
local tracker_quest_id

local function translate_tracker_line(text, is_title, is_count_first)
    if is_title then
        local title
        tracker_quest_id, title = find_watched_quest(text)
        local title_uk = tracker_quest_id and entries.get_quest_title(tracker_quest_id)
        return title_uk and splice_quest_title(text, title, title_uk)
    end
    return tracker_quest_id and entries.translate_quest_objective(text, tracker_quest_id, is_count_first)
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

-- Mists: quest log row's title, after the game's last call for the row.
-- Leatrix Plus' hook on the same call runs before and writes the level into the text: "  [61] Through the Dark Portal"
local function update_quest_log_row(button)
    local normal_text = button.normalText
    local text = normal_text:GetText()
    local text_uk = text and options.can_lookup("translate_quest") and translate_quest_log_row(text, button:GetID())
    normal_text.classicua = text_uk and { en = text, uk = text_uk } or nil

    if text_uk and options.can_translate("translate_quest") and switcher.preferred_lang == "uk" then
        normal_text:SetWidth(0) -- text measures itself
        normal_text:SetText(text_uk)
        fit_quest_log_row(button)
    end
end

frame_quests.switch_quest_log_rows = function ()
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
    if owner.type ~= "QUEST" or not options.can_translate("translate_quest") then
        return
    end

    for _, element in root_description:EnumerateElementDescriptions() do
        local text = MenuUtil.GetElementText(element)
        local quest_id = type(text) == "string" and find_watched_quest(text)
        local title_uk = quest_id and entries.get_quest_title(quest_id)
        if title_uk then
            element:AddInitializer(function (frame)
                frame.fontString:SetTextToFit(title_uk)
            end)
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
        local text_uk = title_uk and splice_quest_title(name:GetText(), get_quest_title_en(frame.questID), title_uk)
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
        local text_uk = title_uk and splice_quest_title(text, title_en, title_uk)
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
            or translate_finished_quest_text(objective.questID, text)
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
    if not options.can_lookup("translate_quest") then
        return
    end

    local quest_id = quest_info_quest_id()
    for _, objective in ipairs(QuestInfoObjectivesFrame.Objectives) do
        local text = objective:GetText()
        local text_uk = objective:IsShown() and text and entries.translate_quest_objective(text, quest_id)
        if text_uk then
            objective:SetText(switcher.set_translation("quest", quest_id, text, text_uk))
        end
    end
end

-- window of an npc that only offers quests: its greeting and quest titles, by the gossip option.
-- Forever finds a title by quest id
-- classic clients give no id, so title is found by textt and swapped in the text the game shows ("|cff000000%s (low level)|r")
local function update_quest_greeting()
    if not options.can_lookup("translate_gossip") then
        return
    end

    -- object offering quests has no npc: its titles are still translated, though not swapped by the switch (todo)
    local npc_id = utils.npc_id_from_unit_id("npc")
    if npc_id then
        local text = GreetingText:GetText()
        local text_uk = entries.get_gossip_text_for_npc_talk(npc_id, text)
        if text_uk then
            GreetingText:SetText(switcher.set_translation("gossip", npc_id, text, text_uk))
        end
    end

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
            title_uk = name_uk and splice_quest_title(text, title_en, name_uk)
        end

        if title_uk then
            set_quest_greeting_title(button, switcher.set_translation("gossip", npc_id or 0, text, title_uk))
        end
    end
end

-- zone names the game shows: zone and subzone on entering them, minimap zone, zone under the cursor on the world map
-- (with its levels: "Durotar|cffffff00 (1-10)|r") and classic clients' small world map title
local function hook_zone_text(font_string, kind)
    hooksecurefunc(font_string, "SetText", function (self, text)
        -- map label shows the original while the key for it is held; the game sets the label every frame
        -- small map's title copies the zone list's choice, translated there already
        if not frame_core.is_set_text_hook_allowed or type(text) ~= "string" or text == WORLD_MAP
                or kind == "label" and tooltip_core.is_original_shown()
                or kind == "title" and text == WorldMapZoneDropdown:GetText() then
            return
        end

        local name, levels = text:match("^(.-)(|c.*)$")
        name = name or text
        -- not logged as missing: a label naming a map marker (town, gossip point), and coordinates Questie writes into
        -- small map's title and before minimap's zone, new ones every half a second
        local zone = kind == "label" and self:GetParent().labelInfoByType[MAP_AREA_LABEL_TYPE.AREA_NAME]
        local is_unlogged = kind == "label" and not (zone and zone.name == text) or kind == "title"
            or kind == "minimap" and text ~= GetMinimapZoneText()
        local name_uk = entries.translate_zone_text(name, is_unlogged)
        if name_uk ~= name then
            frame_core.is_set_text_hook_allowed = false
            self:SetText(name_uk .. (levels or ""))
            frame_core.is_set_text_hook_allowed = true
        end
    end)
end

-- WoW: Forever, the buttons of the world map above it, one per map from the continent down: "Kalimdor", "Durotar";
-- each is as wide as its text. The first one is the home button ("World"), an interface text, not a zone
local function update_forever_world_map_nav_bar(nav_bar)
    for i = 2, #nav_bar.navList do
        local button = nav_bar.navList[i]
        local text = button:GetText()
        local text_uk = entries.translate_zone_text(text)
        if text_uk ~= text then
            local width = button.text:GetStringWidth()
            button:SetText(text_uk)
            button:SetWidth(button:GetWidth() + button.text:GetStringWidth() - width)
        end
    end
end

-- classic clients: zone faction, under its name on entering it
local function update_zone_territory_text(font_string)
    local text_uk = entries.translate_territory_text(font_string:GetText() or "")
    if text_uk then
        font_string:SetText(text_uk)
    end
end

-- classic clients: the zone you can leave while queued (Wintergrasp), the title and "Leave %s" of the queue's menu
local function modify_queue_status_menu(_, root_description)
    local zone = GetRealZoneText()
    local zone_uk = zone and entries.translate_zone_text(zone)
    if not zone_uk or zone_uk == zone then
        return
    end

    for _, element in root_description:EnumerateElementDescriptions() do
        local text = MenuUtil.GetElementText(element)
        local from, to
        if type(text) == "string" then
            from, to = text:find(zone, 1, true)
        end
        if from then
            local text_uk = text:sub(1, from - 1) .. zone_uk .. text:sub(to + 1)
            element:AddInitializer(function (frame)
                frame.fontString:SetTextToFit(text_uk)
            end)
        end
    end
end

-- classic clients: the dungeon named in the popup about being saved to it; the game sets that text every frame of its countdown
local function update_instance_lock_text(dialog)
    local name = dialog.which == "INSTANCE_LOCK" and dialog.name
    local name_uk = type(name) == "string" and name ~= "" and entries.translate_zone_text(name)
    local text = dialog.Text:GetText()
    if name_uk and name_uk ~= name and text then
        dialog.Text:SetText((text:gsub(utils.esc(name), (name_uk:gsub("%%", "%%%%")))))
    end
end

-- a boss kill in guild news names the dungeon
local function update_guild_news_boss_zone(button)
    local info = button.newsInfo
    if button.newsType ~= NEWS_DUNGEON_ENCOUNTER or not info then
        return
    end

    local zone = GetRealZoneText(info.data[1])
    local zone_uk = entries.translate_zone_text(zone)
    if zone_uk == zone then
        return
    end
    if info.data[2] and info.data[2] > 0 then
        button:GetParent():GetParent():GetParent().BossModel.TextFrame.BossLocationText:SetText(zone_uk)
    elseif GameTooltipTextLeft2:GetText() == zone then
        GameTooltipTextLeft2:SetText(zone_uk)
        GameTooltip:Show()
    end
end

-- -----------------------
-- [ world map dropdowns ]
-- -----------------------

-- Classic clients' dropdowns of continents and zones.
-- Game sorts zones by english names in a list addons can't reorder, so each item gets zone at its place in our order: its data, texts and radio tick.

local function show_world_map_zone_item(button, info, text)
    button.fontString:SetTextToFit(text)
    local is_selected = WorldMapFrame:GetMapID() == info.mapID
    local atlas = is_selected and "common-dropdown-icon-radialtick-yellow-classic" or "common-dropdown-tickradial-classic"
    button.leftTexture1:SetAtlas(atlas, TextureKitConstants.UseAtlasSize)
end

local function modify_world_map_zone_menu(_, root_description)
    if not options.can_translate("translate_zone") then
        return
    end

    local items, order = {}, {}
    for _, element in root_description:EnumerateElementDescriptions() do
        local info = element:GetData()
        if type(info) == "table" and info.name and info.mapID then
            local text = entries.translate_zone_text(info.name)
            items[#items + 1] = { element = element, info = info, text = text, key = utils.uk_sort_key(text) }
            order[#items] = items[#items]
        end
    end
    table.sort(order, function (a, b) return a.key < b.key end)

    for i, item in ipairs(items) do
        local target = order[i]
        item.element:SetData(target.info)
        MenuUtil.SetElementText(item.element, target.text)
        item.element:AddInitializer(function (button)
            show_world_map_zone_item(button, target.info, target.text)
        end)
    end
end

local function modify_world_map_continent_menu(_, root_description)
    for _, element in root_description:EnumerateElementDescriptions() do
        local info = element:GetData()
        local text = type(info) == "table" and info.name and entries.translate_zone_text(info.name)
        if text and text ~= info.name then
            MenuUtil.SetElementText(element, text)
            element:AddInitializer(function (button)
                button.fontString:SetTextToFit(text)
            end)
        end
    end
end

-- ---------
-- [ hooks ]
-- ---------

frame_zones.prepare_zone_texts = function ()
    hook_zone_text(ZoneTextString)
    hook_zone_text(SubZoneTextString)
    hook_zone_text(MinimapZoneText, "minimap")

    for provider in pairs(WorldMapFrame.dataProviders) do
        local label = provider.Label
        if type(label) == "table" and label.labelInfoByType then
            hook_zone_text(label.Name, "label")
        end
    end

    EventUtil.ContinueOnAddOnLoaded("Blizzard_Communities", function ()
        hooksecurefunc("CommunitiesGuildNewsButton_OnEnter", update_guild_news_boss_zone)
    end)

    if utils.is_forever then
        hooksecurefunc(WorldMapFrame.NavBar, "Refresh", update_forever_world_map_nav_bar)

        -- the list of sibling maps behind the arrow of such button; every navigation bar (e.g. the dungeon journal) has
        -- this menu tag
        Menu.ModifyMenu("MENU_MINIMAP_BATTLEFIELD", function (owner, root_description)
            if owner:GetParent():GetParent() ~= WorldMapFrame.NavBar then
                return
            end

            -- a button shows the text its initializer got, so one more initializer shows the translation
            for _, element in root_description:EnumerateElementDescriptions() do
                local text = MenuUtil.GetElementText(element)
                local text_uk = entries.translate_zone_text(text)
                if text_uk ~= text then
                    element:AddInitializer(function (button)
                        button.fontString:SetTextToFit(text_uk)
                    end)
                end
            end
        end)
    else
        hook_zone_text(MiniWorldMapTitle, "title")
        hooksecurefunc(PVPInfoTextString, "SetFormattedText", update_zone_territory_text)
        Menu.ModifyMenu("MENU_WORLD_MAP_CONTINENT", modify_world_map_continent_menu)
        Menu.ModifyMenu("MENU_WORLD_MAP_ZONE", modify_world_map_zone_menu)
        Menu.ModifyMenu("MENU_QUEUE_STATUS_FRAME", modify_queue_status_menu)
        for _, dialog in ipairs({ StaticPopup1, StaticPopup2, StaticPopup3, StaticPopup4 }) do
            hooksecurefunc(dialog, "SetFormattedText", update_instance_lock_text)
        end
    end

    -- the minimap got its zone while the game was loading, the next one comes with a zone change
    MinimapZoneText:SetText(MinimapZoneText:GetText())
end

frame_quests.prepare_quest_texts = function ()
    hook_quest_text(QuestInfoTitleHeader,       entries.get_quest_title,        quest_info_quest_id)
    hook_quest_text(QuestInfoDescriptionText,   entries.get_quest_description,  quest_info_quest_id)
    hook_quest_text(QuestInfoObjectivesText,    entries.get_quest_objective,    quest_info_quest_id)
    hook_quest_text(QuestInfoRewardText,        entries.get_quest_completion,   quest_info_quest_id)
    hook_quest_text(QuestProgressTitleText,     entries.get_quest_title,        GetQuestID)
    hook_quest_text(QuestProgressText,          entries.get_quest_progress,     GetQuestID)
    hooksecurefunc("QuestInfo_Display", update_quest_info_objectives)

    if utils.is_classic or utils.is_tbc then
        -- quest log texts
        hook_quest_text(QuestLogQuestTitle,         entries.get_quest_title,        GetQuestLogSelectedID)
        hook_quest_text(QuestLogQuestDescription,   entries.get_quest_description,  GetQuestLogSelectedID)
        hook_quest_text(QuestLogObjectivesText,     entries.get_quest_objective,    GetQuestLogSelectedID)
        for i = 1, MAX_OBJECTIVES do
            hook_quest_text(_G["QuestLogObjective" .. i], get_quest_log_objective, GetQuestLogSelectedID)
        end

        -- numbered quest log rows
        for i = 1, QUESTS_DISPLAYED do
            local row = _G["QuestLogTitle" .. i]
            if row then
                hook_quest_log_row(row)
            end
        end
        hooksecurefunc(QuestLogDummyText, "SetText", on_quest_log_dummy_text)

        -- numbered tracker lines
        for i = 1, MAX_QUESTWATCH_LINES do
            local line = _G["QuestWatchLine" .. i]
            if line then
                hooksecurefunc(line, "SetText", on_quest_watch_line_text)
            end
        end
    elseif not utils.is_forever then -- Wrath+
        -- quest log (its quest is shown in the quest window's texts)
        hooksecurefunc("QuestLogTitleButton_Resize", update_quest_log_row)

        -- quest tracker
        hooksecurefunc("WatchFrame_SetLine", on_watch_frame_set_line)
        Menu.ModifyMenu("MENU_WATCH_FRAME_LINK", modify_watch_frame_link_menu)
        hooksecurefunc("WatchFrame_Update", update_auto_quest_popups)

        -- quest list on the map: last call before the game lays it out
        hooksecurefunc("QuestPOI_HideUnusedButtons", function (parent)
            if parent == QuestScrollFrame.Contents then
                update_quest_log_list()
            end
        end)
    else -- Forever
        hooksecurefunc("QuestInfo_OnHyperlinkEnter", on_quest_info_hyperlink_enter)
        -- last call before QuestLogQuests_Update() lays the list out; our Layout() call would taint the map
        hooksecurefunc(QuestScrollFrame, "UpdateBackground", update_quest_log_list)
        hooksecurefunc(QuestObjectiveTracker, "LayoutContents", update_forever_quest_tracker)
        hooksecurefunc(QuestObjectiveTracker, "UpdateHeight", update_forever_quest_tracker_height)
    end

    -- the greeting panel runs QuestFrameGreetingPanel_OnShow() as its OnShow (bound in xml, so hooked as a script) and
    -- by name to redraw on QUEST_LOG_UPDATE
    QuestFrameGreetingPanel:HookScript("OnShow", update_quest_greeting)
    hooksecurefunc("QuestFrameGreetingPanel_OnShow", update_quest_greeting)
end

frame_gossip.prepare_gossip = function ()
    hooksecurefunc(GossipGreetingTextMixin, "Setup", on_gossip_npc_talk_setup)
    hooksecurefunc(GossipOptionButtonMixin, "Setup", on_gossip_reply_setup)
    hooksecurefunc(GossipAvailableQuestButtonMixin, "Setup", on_gossip_quest_setup)
    hooksecurefunc(GossipActiveQuestButtonMixin, "Setup", on_gossip_quest_setup)
    hooksecurefunc(C_GossipInfo, "GetText", on_gossip_get_text)
end

frame_hooks.prepare = function ()
    prepare_hooked_labels()
    update_hooked_labels() -- need this update to initially translate labels which never gets updated by the game
    prepare_lang_switchers()
    frame_quests.prepare_quest_window_hooks()
    frame_gossip.prepare_gossip()
    frame_zones.prepare_zone_texts()
    frame_quests.prepare_quest_texts()
end
