local _, addon_table = ...

local entries    = addon_table.use("entries") ---@class entries_class
local frame_core = addon_table.use("frame_core") ---@class frame_core_class
local options    = addon_table.use("options") ---@class options_class
local switcher   = addon_table.use("switcher") ---@class switcher_class
local utils      = addon_table.use("utils") ---@class utils_class

local UnitName = _G.UnitName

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
