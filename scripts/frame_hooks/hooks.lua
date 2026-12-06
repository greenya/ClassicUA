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
local utils        = addon_table.use("utils") ---@class utils_class

local string_find   = _G.string.find
local string_format = _G.string.format
local string_gmatch = _G.string.gmatch
local string_match  = _G.string.match

local hooked_labels = {
    { frame=CurrentQuestsText }, -- "Current Quests"
    { frame=AvailableQuestsText }, -- "Available Quests"
    { frame=QuestInfoDescriptionHeader }, -- "Description"
    { frame=QuestInfoObjectivesHeader }, -- "Quest Objectives"
    { frame=QuestInfoRewardsFrame.Header }, -- "Rewards"
    { frame=QuestInfoRewardsFrame.PlayerTitleText }, -- "You shall be granted the title:"
    { frame=QuestInfoXPFrame.ReceiveText }, -- "Experience:"
    { frame=QuestProgressRequiredItemsText }, -- "Required items:"
    { frame=QuestProgressRequiredMoneyText }, -- "Required Money:"
    { frame=QuestLogDescriptionTitle }, -- "Description"
    { frame=QuestLogRewardTitleText }, -- "Rewards"
    { frame=QuestLogItemChooseText }, -- "You will be able to choose one of these rewards:"
    { frame=QuestLogItemReceiveText }, -- "You will receive:", "You will also receive:"
}

local lang_switchers = {
    -- quests
    { hd_type="quest", parent={ frame=QuestDetailScrollFrame, point="TOPRIGHT", x=-6, y=-10 },
      post_update=function ()
          frame_quests.update_quest_npc_name()
          frame_quests.update_quest_reward_names()
          frame_quests.fit_quest_reward_labels()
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
          frame_quests.fit_quest_reward_labels()
      end },
    { hd_type="quest", parent={ frame=QuestLogDetailScrollFrame, point="TOPRIGHT", x=-8, y=-12 },
      post_update=function ()
          frame_quests.update_quest_reward_names()
          frame_quests.fit_quest_reward_labels()
          frame_quests.update_quest_frame_item_names("QuestLog")
      end },
    { hd_type="quest", parent={ frame=QuestMapDetailsScrollFrame, point="TOPRIGHT", x=-2, y=-4 },
      extra_target=QuestMapFrame and QuestMapFrame.DetailsFrame and QuestMapFrame.DetailsFrame.RewardsFrame or nil,
      post_update=function ()
          frame_quests.update_quest_reward_names()
          frame_quests.fit_quest_reward_labels()
      end },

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
          frame_gossip.update_gossip_npc_name()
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
    -- a global string, e.g. AVAILABLE_QUESTS, which we already changed in string.lua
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

-- frame made by addon, by the file it was made in
local function is_addon_frame(frame)
    local location = frame.GetSourceLocation and frame:GetSourceLocation()
    if type(location) ~= "string" or utils.is_secret(location) then
        return false
    end
    local folder = string_match(location, "AddOns[/\\]([^/\\]+)")
    return folder ~= nil and not string_find(folder, "^Blizzard_")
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
        if child:IsShown() and not is_addon_frame(child) then
            update_lang_switcher_translation_for_frame(child, hd_type, hd_key, depth + 1)
        end
    end
end

local function update_lang_switcher_tooltip(frame)
    frame.tooltip_text = (switcher.preferred_lang == "uk" and "Показати оригінал" or "Показати переклад")
        .. (frame.is_ai and "\n\nЦей текст містить ШІ-переклад." or "")

    if GameTooltip:IsShown() and GameTooltip:GetOwner() == frame then
        GameTooltip:SetText(frame.tooltip_text, nil, nil, nil, nil, true)
    end
end

-- scroll in flag colors, or robot while the window shows AI translation
local function update_lang_switcher_look(frame)
    local icon = frame.is_ai and assets.icon_robot or assets.icon_scroll
    frame:SetNormalTexture(icon)
    frame:SetCheckedTexture(icon)

    local normal, checked = frame:GetNormalTexture(), frame:GetCheckedTexture()
    for _, texture in ipairs({ normal, checked }) do
        texture:ClearAllPoints()
        if frame.is_ai then
            texture:SetPoint("TOPLEFT", 6, -6)
            texture:SetPoint("BOTTOMRIGHT", -6, 6)
            texture:SetBlendMode("BLEND")
        else
            texture:SetAllPoints()
            texture:SetBlendMode("ADD")
        end
    end

    normal:SetDesaturated(frame.is_ai and frame:GetChecked() and true or false)
    if frame.is_ai then
        normal:SetVertexColor(1, 1, 1, 0.2)
        checked:SetVertexColor(1, 1, 1, 0)
    else
        normal:SetGradient("VERTICAL", CreateColor(1, 1, 0, 1), CreateColor(0, 0, 0.8, 1))
        checked:SetGradient("VERTICAL", CreateColor(1, 1, 0, 0.6), CreateColor(0, 0, 0.8, 0.6))
    end
end

frame_hooks.mark_ai_translation = function (window, is_ai)
    is_ai = is_ai and true or false
    for _, s in ipairs(lang_switchers) do
        if s.frame and s.parent.frame == window and s.frame.is_ai ~= is_ai then
            s.frame.is_ai = is_ai
            update_lang_switcher_look(s.frame)
            update_lang_switcher_tooltip(s.frame)
        end
    end
end

local function update_lang_switchers()
    frame_core.is_set_text_hook_allowed = false

    for _, s in ipairs(lang_switchers) do
        if s.frame then
            s.frame:SetChecked(switcher.preferred_lang == "en")
            update_lang_switcher_look(s.frame)
            update_lang_switcher_tooltip(s.frame)

            local hd_key
            if s.hd_type == "quest" then
                hd_key = utils.get_currently_viewed_quest_id()
            elseif s.hd_type == "item_text" then
                hd_key = utils.get_currently_viewed_text_id()
            elseif s.hd_type == "gossip" then
                -- object's window (quest board) has no npc: its texts are kept under 0
                hd_key = utils.npc_id_from_unit_id("npc") or 0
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

    root.is_ai = false
    update_lang_switcher_look(root)
    root:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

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

frame_hooks.prepare = function ()
    prepare_hooked_labels()
    update_hooked_labels() -- need this update to initially translate labels which never gets updated by the game
    prepare_lang_switchers()
    frame_gossip.prepare_gossip()
    frame_zones.prepare_zone_texts()
    frame_quests.prepare_quest_texts()
end
