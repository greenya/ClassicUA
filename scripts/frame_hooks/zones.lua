local _, addon_table = ...

local entries      = addon_table.use("entries") ---@class entries_class
local frame_core   = addon_table.use("frame_core") ---@class frame_core_class
local frame_zones  = addon_table.use("frame_zones") ---@class frame_zones_class
local options      = addon_table.use("options") ---@class options_class
local tooltip_core = addon_table.use("tooltip_core") ---@class tooltip_core_class
local utils        = addon_table.use("utils") ---@class utils_class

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
