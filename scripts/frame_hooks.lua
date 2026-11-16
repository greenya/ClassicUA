local _, addon_table = ...

local assets        = addon_table.use("assets") ---@class assets_class
local data_hooks    = addon_table.use("data_hooks") ---@class data_hooks_class
local dev_log       = addon_table.use("dev_log") ---@class dev_log_class
local entries       = addon_table.use("entries") ---@class entries_class
local frame_hooks   = addon_table.use("frame_hooks") ---@class frame_hooks_class
local frames        = addon_table.use("frames") ---@class frames_class
local options       = addon_table.use("options") ---@class options_class
local tooltip_core  = addon_table.use("tooltip_core") ---@class tooltip_core_class
local utils         = addon_table.use("utils") ---@class utils_class

local math_max             = _G.math.max
local string_format        = _G.string.format
local string_gmatch        = _G.string.gmatch
local C_GossipInfo_GetText = _G.C_GossipInfo.GetText -- pinned before our post-hook wraps it
local C_QuestLog           = _G.C_QuestLog
local GetQuestID           = _G.GetQuestID
local GetQuestLogQuestText = _G.GetQuestLogQuestText
local UnitName             = _G.UnitName

local is_set_text_hook_allowed = true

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

local function npc_name_in_preferred_lang(unit_id)
    if not options.can_translate("translate_npc") then
        return
    end

    local npc_id = utils.npc_id_from_unit_id(unit_id)
    local entry = npc_id and entries.get_entry("npc", npc_id)
    if not entry then
        return
    end

    local name = entries.get_npc_name_and_tag(entry, unit_id)
    return data_hooks.preferred_lang == "uk" and utils.cap(name) or UnitName(unit_id)
end

local function update_gossip_npc_name()  -- todo: move from frame_hooks?
    local name = GossipFrame.SetGossipTitle and npc_name_in_preferred_lang("npc")
    if name then
        GossipFrame:SetGossipTitle(name)
    end
end

local function update_quest_npc_name()
    local name = npc_name_in_preferred_lang("questnpc")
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

    local name = data_hooks.preferred_lang == "uk"
        and utils.cap(item_entry[1])
        or item_link:match("%[(.-)%]") -- the link carries the original name

    if name then
        font_string:SetText(name)
    end
end

-- the rewards a quest offers, in the talk windows and in the quest log alike
local function update_quest_reward_names()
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

local function update_quest_required_item_names()
    if not options.can_translate("translate_item", "translate_quest_item") or not GetQuestItemLink then
        return
    end

    update_numbered_item_buttons("QuestProgressItem", GetQuestItemLink)
end

local function update_quest_frame_item_names(quest_state)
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
    row:SetText(data_hooks.preferred_lang == "uk" and text_uk or text_en)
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
        row.GreetingText:SetText(data_hooks.preferred_lang == "uk" and text_uk or text)
        row:SetHeight(row.GreetingText:GetHeight())
    end
end

-- the game measures the npc's text on a hidden copy by its english text right after reading it, so the copy's height is set to fit ours
local function on_gossip_get_text()
    for _, child in ipairs({ GossipFrame:GetChildren() }) do
        local font_string = child.GreetingText
        if font_string then
            font_string:SetHeight(0) -- back to fitting its text
            local text_uk = data_hooks.preferred_lang == "uk"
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
local function update_gossip_scroll_box()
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

-- WoW: Forever, a quest title of the quest greeting, sized as the game sizes it
local function set_forever_quest_greeting_title(button, text)
    button:SetText(text)
    button:SetHeight(math_max(button:GetTextHeight() + 2, button.Icon:GetHeight()))
end

-- WoW: Forever, the quest titles of the quest greeting are pooled buttons of its panel, out of the scroll frame the
-- language switcher walks
local function update_forever_quest_greeting_titles()
    local npc_id = utils.npc_id_from_unit_id("npc")
    if not npc_id then
        return
    end

    for button in QuestFrameGreetingPanel.titleButtonPool:EnumerateActive() do
        local found = data_hooks.get_translation("gossip", npc_id, button:GetText())
        if found then
            set_forever_quest_greeting_title(button, found)
        end
    end
end

local lang_switchers = {
    -- quests
    { hd_type="quest", parent={ frame=QuestDetailScrollFrame, point="TOPRIGHT", x=-6, y=-10 },
      post_update=function ()
          update_quest_npc_name()
          update_quest_reward_names()
      end },
    { hd_type="quest", parent={ frame=QuestProgressScrollFrame, point="TOPRIGHT", x=-6, y=-10 },
      post_update=function ()
          update_quest_npc_name()
          update_quest_required_item_names()
      end },
    { hd_type="quest", parent={ frame=QuestRewardScrollFrame, point="TOPRIGHT", x=-6, y=-10 },
      post_update=function ()
          update_quest_npc_name()
          update_quest_reward_names()
      end },
    { hd_type="quest", parent={ frame=QuestLogDetailScrollFrame, point="TOPRIGHT", x=-8, y=-12 },
      post_update=function ()
          update_quest_reward_names()
          update_quest_frame_item_names("QuestLog")
      end },
    { hd_type="quest", parent={ frame=QuestMapDetailsScrollFrame, point="TOPRIGHT", x=-2, y=-4 },
      extra_target=QuestMapFrame and QuestMapFrame.DetailsFrame and QuestMapFrame.DetailsFrame.RewardsFrame or nil,
      post_update=function () update_quest_reward_names() end },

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
          update_gossip_scroll_box()
          update_gossip_npc_name()
      end },
    { hd_type="gossip", parent={ frame=QuestGreetingScrollFrame, point="TOPRIGHT", x=-6, y=-10 },
      post_update=function ()
          update_quest_npc_name()
          if utils.is_forever then
              update_forever_quest_greeting_titles()
          end
      end },
}

local function on_hooked_label_set_text(self, text)
    if not is_set_text_hook_allowed then
        return
    end

    local at = addon_table

    -- we don't know the language of the "text" arg, as game could just pass value of
    -- a global string, e.g. REWARD_ITEMS_ONLY, which we already changed in string.lua
    self.classicua.en = at.string_back[text] or text
    self.classicua.uk = entries.get_glossary_text(text, text)

    local new_text = data_hooks.preferred_lang == "uk" and self.classicua.uk or self.classicua.en
    if new_text then
        is_set_text_hook_allowed = false
        self:SetText(new_text)
        is_set_text_hook_allowed = true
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
        local found = data_hooks.get_translation(data_type, data_key, t)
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

    local is_lang_uk = data_hooks.preferred_lang == "uk"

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
    frame.tooltip_text = data_hooks.preferred_lang == "uk" and "Показати оригінал" or "Показати переклад"

    if GameTooltip:IsShown() and GameTooltip:GetOwner() == frame then
        GameTooltip:SetText(frame.tooltip_text, nil, nil, nil, nil, true)
    end
end

local function update_lang_switchers()
    is_set_text_hook_allowed = false

    for _, s in ipairs(lang_switchers) do
        if s.frame then
            s.frame:SetChecked(data_hooks.preferred_lang == "en")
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

    is_set_text_hook_allowed = true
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

-- WoW: Forever shows a finished quest with its objective text, given by the game as the quest's completion text
local function translate_forever_finished_quest_text(quest_id, text)
    local _, objective_en = GetQuestLogQuestText(C_QuestLog.GetLogIndexForQuestID(quest_id))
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
    font_string:SetText(data_hooks.preferred_lang == "uk" and texts.uk or texts.en)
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
                    or key == "QuestComplete" and translate_forever_finished_quest_text(quest_id, text_en)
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
local function switch_forever_quest_tracker()
    local added_height = forever_quest_tracker_added_height

    for _, block in pairs(forever_quest_tracker_blocks()) do
        if block.used then
            switch_forever_quest_tracker_block(block)
        end
    end

    QuestObjectiveTracker:SetHeight(QuestObjectiveTracker:GetHeight() + forever_quest_tracker_added_height - added_height)
end

local function update_known_game_ui_places()
    -- WoW: Forever, the tracker texts are switched in place (see switch_forever_quest_tracker), as the classic quest
    -- log and tracker functions refreshed below don't exist there
    if utils.is_forever then
        switch_forever_quest_tracker()
        return
    end

    if QuestLogFrameTrackButton and QuestLogFrameTrackButton.Click then
        -- this will effectively update all places, it is short but ugly,
        -- as we are actually clicking track/untrack for particular quest
        -- notes/issues:
        -- - the addons (which are tracking such state change) might do extra work
        -- - the quest track list order gets changed (obviously)
        --   (visible in default ui; Questie seems to be sorting quests and the state change is unnoticeable)
        -- - wrath+ has WatchFrame_Update(), works -- updates side tracker; but consistent way
        --   to update world map quest list is yet to be found (for now we do short and ugly below)

        QuestLogFrameTrackButton:Click() -- change state
        QuestLogFrameTrackButton:Click() -- revert state back
    else
        QuestLog_SetSelection(GetQuestLogSelection()) -- quest log, objective task list
        QuestLog_Update() -- quest log, quest list with headers
        if QuestWatch_Update then QuestWatch_Update() end -- classic quest tracker
        if WatchFrame_Update then WatchFrame_Update() end -- wrath+ quest tracker

        -- TODO: find a way to update wrath+ world map quest list:
        -- QuestMapFrame_UpdateAll is a candidate, but it seems doesn't refresh quest list
        -- if a way is found, use "else" branch for all clients, remove ugly "if" branch
    end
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
        data_hooks.preferred_lang = self:GetChecked() and "en" or "uk"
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

local function prepare_quest_window_hooks()
    -- NPC name in quest window
    if QuestFrame_SetPortrait then
        hooksecurefunc("QuestFrame_SetPortrait", update_quest_npc_name)
    end

    -- rewards in the quest talk windows, in the wrath+ world map, in cata+ quest logs
    if QuestInfo_Display then
        hooksecurefunc("QuestInfo_Display", update_quest_reward_names)
    end

    -- QUEST_ITEM_UPDATE repaints the rewards, without going through QuestInfo_Display
    if QuestInfo_ShowRewards then
        hooksecurefunc("QuestInfo_ShowRewards", update_quest_reward_names)
    end

    -- required quest items in progress window
    if QuestFrameProgressItems_Update then
        hooksecurefunc("QuestFrameProgressItems_Update", update_quest_required_item_names)
    end

    -- rewards in pre-cata quest log
    if QuestFrameItems_Update then
        hooksecurefunc("QuestFrameItems_Update", update_quest_frame_item_names)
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

-- WoW: Forever runs the retail ui, where the quest texts can not be translated by data_hooks (see data_hooks.prepare)
-- So now we set text as its widget gets it; it goes through data_hooks.set_translation(), so the language switcher serves it as on the other clients
local function hook_quest_text(widget, text_uk_getter, quest_id_getter)
    hooksecurefunc(widget, "SetText", function (self, text)
        if not is_set_text_hook_allowed or type(text) ~= "string" or not options.can_lookup("translate_quest") then
            return
        end

        local quest_id = quest_id_getter()
        local text_uk = text_uk_getter(quest_id)
        if text_uk then
            if text_uk_getter == entries.get_quest_title then
                local title_en = C_QuestLog.GetTitleForQuestID(quest_id) or GetTitleText()
                text_uk = splice_quest_title(text, title_en, text_uk) or text_uk
                if entries.is_quest_ai(quest_id) then
                    text_uk = "|H" .. QUEST_AI_LINK .. "|h" .. assets.icon_ai_inline .. "|h " .. text_uk
                end
            end
            local text_new = data_hooks.set_translation("quest", quest_id, text, text_uk)

            is_set_text_hook_allowed = false
            self:SetText(text_new)
            is_set_text_hook_allowed = true
        end
    end)
end

-- the quest window shows either the quest log's selected quest or the one an npc offers
local function quest_info_quest_id()
    return QuestInfoFrame.questLog and C_QuestLog.GetSelectedQuest() or GetQuestID()
end

-- WoW: Forever, the quest list on the map: the game sizes every quest button by its title right after setting it, so
-- each title is swapped and its button resized before the game lays the list out
local function update_forever_quest_log_list()
    if data_hooks.preferred_lang ~= "uk" or not options.can_translate("translate_quest") then
        return
    end

    local buttons_by_quest_id = {}

    for button in QuestScrollFrame.titleFramePool:EnumerateActive() do
        buttons_by_quest_id[button.questID] = button
        local title_uk = entries.get_quest_title(button.questID)
        local text = button.Text:GetText()
        -- the title is shown with the quest level and icons around it
        local text_uk = title_uk and splice_quest_title(text, button.info.title, title_uk)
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
            or translate_forever_finished_quest_text(objective.questID, text)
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

-- WoW: Forever, the objectives of a quest in the quest window, a text each
local function update_forever_quest_info_objectives()
    if not options.can_lookup("translate_quest") then
        return
    end

    local quest_id = quest_info_quest_id()
    for _, objective in ipairs(QuestInfoObjectivesFrame.Objectives) do
        local text = objective:GetText()
        local text_uk = objective:IsShown() and text and entries.translate_quest_objective(text, quest_id)
        if text_uk then
            objective:SetText(data_hooks.set_translation("quest", quest_id, text, text_uk))
        end
    end
end

-- WoW: Forever, the window of an npc that only offers quests: its greeting, and the quest titles by their ids; like on
-- the other clients (see data_hooks.prepare_data_hooks_for_quest_greetings), it goes by the gossip option
local function update_forever_quest_greeting()
    local npc_id = utils.npc_id_from_unit_id("npc")
    if not npc_id or not options.can_lookup("translate_gossip") then
        return
    end

    local text = GreetingText:GetText()
    local text_uk = entries.get_gossip_text_for_npc_talk(npc_id, text)
    if text_uk then
        GreetingText:SetText(data_hooks.set_translation("gossip", npc_id, text, text_uk))
    end

    for button in QuestFrameGreetingPanel.titleButtonPool:EnumerateActive() do
        local quest_id
        if button.isActive == 1 then
            quest_id = GetActiveQuestID(button:GetID())
        else
            quest_id = select(5, GetAvailableQuestInfo(button:GetID()))
        end

        local title_uk = quest_id and entries.get_quest_title(quest_id)
        if title_uk then
            local title = data_hooks.set_translation("gossip", npc_id, button:GetText(), title_uk)
            set_forever_quest_greeting_title(button, title)
        end
    end
end

-- zone names the game shows: zone and subzone on entering them, minimap zone, zone under the cursor on the world map
-- (with its levels: "Durotar|cffffff00 (1-10)|r") and classic clients' small world map title
local function hook_zone_text(font_string, kind)
    hooksecurefunc(font_string, "SetText", function (self, text)
        -- map label shows the original while the key for it is held; the game sets the label every frame
        -- small map's title copies the zone list's choice, translated there already
        if not is_set_text_hook_allowed or type(text) ~= "string" or text == WORLD_MAP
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
        local name_uk = data_hooks.translate_zone_text(name, is_unlogged)
        if name_uk ~= name then
            is_set_text_hook_allowed = false
            self:SetText(name_uk .. (levels or ""))
            is_set_text_hook_allowed = true
        end
    end)
end

-- WoW: Forever, the buttons of the world map above it, one per map from the continent down: "Kalimdor", "Durotar";
-- each is as wide as its text. The first one is the home button ("World"), an interface text, not a zone
local function update_forever_world_map_nav_bar(nav_bar)
    for i = 2, #nav_bar.navList do
        local button = nav_bar.navList[i]
        local text = button:GetText()
        local text_uk = data_hooks.translate_zone_text(text)
        if text_uk ~= text then
            local width = button.text:GetStringWidth()
            button:SetText(text_uk)
            button:SetWidth(button:GetWidth() + button.text:GetStringWidth() - width)
        end
    end
end

-- classic clients: zone faction, under its name on entering it
local function update_zone_territory_text(font_string)
    local text_uk = data_hooks.translate_territory_text(font_string:GetText() or "")
    if text_uk then
        font_string:SetText(text_uk)
    end
end

-- classic clients: the zone you can leave while queued (Wintergrasp), the title and "Leave %s" of the queue's menu
local function modify_queue_status_menu(_, root_description)
    local zone = GetRealZoneText()
    local zone_uk = zone and data_hooks.translate_zone_text(zone)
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
    local name_uk = type(name) == "string" and name ~= "" and data_hooks.translate_zone_text(name)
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
    local zone_uk = data_hooks.translate_zone_text(zone)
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
            local text = data_hooks.translate_zone_text(info.name)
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
        local text = type(info) == "table" and info.name and data_hooks.translate_zone_text(info.name)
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

local function prepare_zone_texts()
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
                local text_uk = data_hooks.translate_zone_text(text)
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

local function prepare_forever_quest_texts()
    hook_quest_text(QuestInfoTitleHeader,       entries.get_quest_title,        quest_info_quest_id)
    hook_quest_text(QuestInfoDescriptionText,   entries.get_quest_description,  quest_info_quest_id)
    hook_quest_text(QuestInfoObjectivesText,    entries.get_quest_objective,    quest_info_quest_id)
    hook_quest_text(QuestInfoRewardText,        entries.get_quest_completion,   quest_info_quest_id)
    hook_quest_text(QuestProgressTitleText,     entries.get_quest_title,        GetQuestID)
    hook_quest_text(QuestProgressText,          entries.get_quest_progress,     GetQuestID)

    hooksecurefunc("QuestInfo_Display", update_forever_quest_info_objectives)
    hooksecurefunc("QuestInfo_OnHyperlinkEnter", on_quest_info_hyperlink_enter)
    -- last call before QuestLogQuests_Update() lays the list out; our Layout() call would taint the map
    hooksecurefunc(QuestScrollFrame, "UpdateBackground", update_forever_quest_log_list)
    hooksecurefunc(QuestObjectiveTracker, "LayoutContents", update_forever_quest_tracker)
    hooksecurefunc(QuestObjectiveTracker, "UpdateHeight", update_forever_quest_tracker_height)

    -- the greeting panel runs QuestFrameGreetingPanel_OnShow() as its OnShow (bound in xml, so hooked as a script) and
    -- by name to redraw on QUEST_LOG_UPDATE
    QuestFrameGreetingPanel:HookScript("OnShow", update_forever_quest_greeting)
    hooksecurefunc("QuestFrameGreetingPanel_OnShow", update_forever_quest_greeting)
end

local function prepare_gossip()
    hooksecurefunc(GossipGreetingTextMixin, "Setup", on_gossip_npc_talk_setup)
    hooksecurefunc(GossipOptionButtonMixin, "Setup", on_gossip_reply_setup)
    hooksecurefunc(GossipAvailableQuestButtonMixin, "Setup", on_gossip_quest_setup)
    hooksecurefunc(GossipActiveQuestButtonMixin, "Setup", on_gossip_quest_setup)
    hooksecurefunc(C_GossipInfo, "GetText", on_gossip_get_text)
end

frame_hooks.update_gossip_npc_name = update_gossip_npc_name

frame_hooks.prepare = function ()
    prepare_hooked_labels()
    update_hooked_labels() -- need this update to initially translate labels which never gets updated by the game
    prepare_lang_switchers()
    prepare_quest_window_hooks()
    prepare_gossip()
    prepare_zone_texts()

    if utils.is_forever then
        prepare_forever_quest_texts()
    end
end
