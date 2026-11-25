local _, addon_table = ...

local entries    = addon_table.use("entries") ---@class entries_class
local frame_core = addon_table.use("frame_core") ---@class frame_core_class
local options    = addon_table.use("options") ---@class options_class
local switcher   = addon_table.use("switcher") ---@class switcher_class
local utils      = addon_table.use("utils") ---@class utils_class

local Menu        = _G.Menu
local UnitGUID    = _G.UnitGUID
local UnitName    = _G.UnitName
local string_find = _G.string.find

frame_core.is_set_text_hook_allowed = true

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

-- name of the object that opened the window (quest board), under the window's option like a book's title:
-- "Call to Arms!" -> "Заклик до зброї!"
frame_core.object_name_in_preferred_lang = function (unit_id, option_key)
    local guid = UnitGUID(unit_id)
    if not options.can_translate(option_key) or type(guid) ~= "string" or utils.is_secret(guid)
        or not string_find(guid, "^GameObject%-") then
        return
    end

    local name = UnitName(unit_id)
    local name_uk = type(name) == "string" and not utils.is_secret(name) and entries.get_object_text(name)
    if name_uk then
        return switcher.preferred_lang == "uk" and name_uk or name
    end
end

-- our changes to game menus, by tag: each runs as the game fills its menu, every time the menu opens
-- [!] Not Menu.ModifyMenu(): for a menu already built it runs the change at once and updates the menu's dropdown from our code, adding @taint
local menu_modifiers -- tag -> function (owner, root_description)

local function on_populate_menu(_, owner, description)
    local tag = description and description.tag
    local modify = tag and menu_modifiers[tag]
    if modify then
        modify(owner, description)
    end
end

frame_core.modify_menu = function (tag, modify)
    if not menu_modifiers then
        menu_modifiers = {}
        hooksecurefunc(Menu, "PopulateDescription", on_populate_menu)
    end
    menu_modifiers[tag] = modify
end

-- translation of menu items
-- [!] Not an initializer of ours on the item: game puts its own initializer first, and moving ours down adds @taint (group finder's search blocked)
-- [!] Not a hook on the item's font string either: font strings come from a shared pool, used by other menus
-- The hook is on the method all font strings share, a slot of the game
local menu_texts = setmetatable({}, { __mode = "k" }) -- item's description -> translation
local is_menu_text_hooked, is_showing_menu_text

local function on_set_text_to_fit(font_string, text)
    if is_showing_menu_text or font_string:IsForbidden() then
        return
    end

    local frame = font_string:GetParent()
    local get_description = frame and frame.GetElementDescription
    local text_uk = get_description and menu_texts[get_description(frame)]
    if text_uk and text_uk ~= text then
        is_showing_menu_text = true
        font_string:SetTextToFit(text_uk)
        is_showing_menu_text = false
    end
end

frame_core.show_menu_text = function (description, text_uk)
    if not is_menu_text_hooked then
        is_menu_text_hooked = true
        hooksecurefunc(getmetatable(CreateFrame("Frame"):CreateFontString()).__index, "SetTextToFit", on_set_text_to_fit)
    end
    menu_texts[description] = text_uk
end
