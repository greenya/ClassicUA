local _, addon_table = ...

local entries      = addon_table.use("entries") ---@class entries_class
local frame_core   = addon_table.use("frame_core") ---@class frame_core_class
local frame_gossip = addon_table.use("frame_gossip") ---@class frame_gossip_class
local frame_hooks  = addon_table.use("frame_hooks") ---@class frame_hooks_class
local options      = addon_table.use("options") ---@class options_class
local switcher     = addon_table.use("switcher") ---@class switcher_class
local utils        = addon_table.use("utils") ---@class utils_class

local string_format        = _G.string.format
local C_GossipInfo_GetText = _G.C_GossipInfo.GetText -- pinned before our post-hook wraps it

frame_gossip.update_gossip_npc_name = function ()
    local name = GossipFrame.SetGossipTitle and (frame_core.npc_name_in_preferred_lang("npc")
        or frame_core.object_name_in_preferred_lang("npc", "translate_gossip"))
    if name then
        GossipFrame:SetGossipTitle(name)
    end
end

-- object's window ("WANTED" boards) has no npc id: its quest titles are found by ids, other texts among common ones and its own.
-- Returns translation, and whether it is AI's
local function gossip_translation(get_text, ...)
    -- closed window keeps last npc's text: other addons and game's redraw get it when "npc" is already next one
    if not GossipFrame:IsShown() or not options.can_lookup("translate_gossip") then
        return
    end

    local text_uk, is_ai = get_text(utils.gossip_key_from_unit_id("npc"), ...)
    if options.can_translate("translate_gossip") and text_uk then
        return text_uk, is_ai
    end
end

local function mark_gossip_row(row, is_ai)
    row.classicua_ai = is_ai or nil
    local is_window_ai = false
    for _, frame in GossipFrame.GreetingPanel.ScrollBox:EnumerateFrames() do
        is_window_ai = is_window_ai or frame.classicua_ai == true
    end
    frame_hooks.mark_ai_translation(GossipFrameInset, is_window_ai)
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
    local text_uk, is_ai = gossip_translation(entries.get_gossip_text_for_player_reply, info.name)
    if text_uk then
        set_gossip_row_text(row, gossip_reply_text(info, info.name), gossip_reply_text(info, text_uk))
    end
    mark_gossip_row(row, is_ai)
end

local function on_gossip_quest_setup(row, info)
    local title_uk = gossip_translation(get_gossip_quest_title, info)
    if title_uk then
        set_gossip_row_text(row, gossip_quest_text(info, info.title), gossip_quest_text(info, title_uk))
    end
    mark_gossip_row(row, false)
end

local function on_gossip_npc_talk_setup(row, text)
    local text_uk, is_ai = gossip_translation(entries.get_gossip_text_for_npc_talk, text)
    if text_uk then
        row.GreetingText:SetText(switcher.preferred_lang == "uk" and text_uk or text)
        row:SetHeight(row.GreetingText:GetHeight())
    end
    mark_gossip_row(row, is_ai)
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

frame_gossip.prepare_gossip = function ()
    hooksecurefunc(GossipGreetingTextMixin, "Setup", on_gossip_npc_talk_setup)
    hooksecurefunc(GossipOptionButtonMixin, "Setup", on_gossip_reply_setup)
    hooksecurefunc(GossipAvailableQuestButtonMixin, "Setup", on_gossip_quest_setup)
    hooksecurefunc(GossipActiveQuestButtonMixin, "Setup", on_gossip_quest_setup)
    hooksecurefunc(C_GossipInfo, "GetText", on_gossip_get_text)
end
