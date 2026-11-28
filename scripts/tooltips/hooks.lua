local _, addon_table = ...

local assets         = addon_table.use("assets") ---@class assets_class
local dev_log        = addon_table.use("dev_log") ---@class dev_log_class
local entries        = addon_table.use("entries") ---@class entries_class
local options        = addon_table.use("options") ---@class options_class
local tooltip_core   = addon_table.use("tooltip_core") ---@class tooltip_core_class
local tooltip_items  = addon_table.use("tooltip_items") ---@class tooltip_items_class
local tooltip_spells = addon_table.use("tooltip_spells") ---@class tooltip_spells_class
local tooltip_units  = addon_table.use("tooltip_units") ---@class tooltip_units_class
local tooltip_world  = addon_table.use("tooltip_world") ---@class tooltip_world_class
local tooltips       = addon_table.use("tooltips") ---@class tooltips_class
local utils          = addon_table.use("utils") ---@class utils_class

local C_Spell              = _G.C_Spell
local C_UnitAuras          = _G.C_UnitAuras
local CreateFrame          = _G.CreateFrame
local Enum                 = _G.Enum
local GameTooltip          = _G.GameTooltip
local hooksecurefunc       = _G.hooksecurefunc
local ItemRefTooltip       = _G.ItemRefTooltip
local NORMAL_FONT_COLOR    = _G.NORMAL_FONT_COLOR
local RETRIEVING_ITEM_INFO = _G.RETRIEVING_ITEM_INFO
local TooltipDataProcessor = _G.TooltipDataProcessor
local TooltipUtil          = _G.TooltipUtil
local UIParent             = _G.UIParent
local UnitTokenFromGUID    = _G.UnitTokenFromGUID
local unpack               = _G.unpack
local WorldFrame           = _G.WorldFrame
local wipe                 = _G.wipe

-- ---------------------------------
-- [ replace style on WoW: Forever ]
-- ---------------------------------

-- WoW: Forever builds its tooltips from tooltip data, and a line rewritten after that loses its color on the next layout.
-- So our lines planned from english lines first (plan_tooltip), and each goes in as game adds it (add_planned_line).

-- a tooltip pre-call: plans the translations for the lines of an item's, a spell's (an aura's too), an npc's or the world's data before the game adds them
local function plan_tooltip(tooltip, data)
    local lines = type(data) == "table" and data.lines
    if type(lines) ~= "table" then
        return
    end

    -- the kind of the data, which also tells can_show() that game builds this tooltip from data
    local data_types, line_types = Enum.TooltipDataType, Enum.TooltipDataLineType
    local is_aura = data.type == data_types.UnitAura
    local is_world = data.type == data_types.Object or data.type == data_types.Corpse or data.type == data_types.MinimapMouseover
    local kind = data.type == data_types.Item and "item" or (data.type == data_types.Spell or is_aura) and "spell"
        or data.type == data_types.Unit and "npc" or is_world and "world" or "other"
    local claim = tooltip.classicua
    claim.style_kind = kind
    local id
    if kind == "npc" then
        -- a unit goes by its guid: an npc's has its id in it, a player's and a pet's don't
        id = not utils.is_secret(data.guid) and type(data.guid) == "string" and data.guid
    else
        id = not utils.is_secret(data.id) and data.id
    end
    local option_keys = tooltip_core.kind_options[kind]
    -- the world goes by the names in its lines, with no id
    if not ((id or is_world) and option_keys and tooltip_core.is_replacement_style(kind) and options.can_translate(unpack(option_keys))) then
        return
    end

    local lines_en = {}
    for i, line in ipairs(lines) do
        if utils.is_secret(line.leftText) or utils.is_secret(line.rightText) then
            return
        end
        lines_en[i] = type(line.leftText) == "string" and utils.render_plurals(line.leftText) or ""
    end

    claim.plan = claim.plan or {}
    local plan = claim.plan

    if kind == "npc" then
        tooltip_units.plan_unit_lines(plan, lines, lines_en, id)
        return
    elseif kind == "world" then
        tooltip_world.plan_world_lines(plan, lines, lines_en)
        return
    end

    -- a name under a spell's description heads another spell
    local description_index = kind == "spell" and tooltip_core.find_line(lines, line_types.SpellDescription) or nil
    -- name line is the one the data marks, else line 1, unless the data is appended to a tooltip with lines (talent's next rank)
    local name_index = tooltip_core.find_line(lines, kind == "item" and line_types.ItemName or line_types.SpellName, 1, description_index)
        or tooltip:NumLines() == 0 and 1 or nil

    local entry = entries.get_entry(kind, id)
    if kind == "item" then
        tooltip_core.plan_texts(plan, lines, tooltip_items.get_item_texts(entry, id, lines_en, name_index))
    else -- spell or aura
        tooltip_core.plan_texts(plan, lines, tooltip_spells.get_spell_texts(entry, id, is_aura, nil, lines_en, name_index, description_index))
        tooltip_spells.plan_nested_spells(plan, lines, lines_en, entry, description_index)
    end

    local translate = kind == "item" and tooltip_items.translate_item_line or tooltip_core.translate_line
    for i, line in ipairs(lines) do
        local planned = plan[line]
        if i ~= name_index and lines_en[i] ~= "" and not (planned and planned.left) then
            tooltip_core.plan_line(plan, line, translate(lines_en[i]))
        end
        local right = line.rightText
        if type(right) == "string" and right ~= "" and not (planned and planned.right) then
            tooltip_core.plan_line(plan, line, nil, tooltip_core.translate_line(utils.render_plurals(right)))
        end
    end
end

local function color_code(r, g, b)
    return ("|cff%02x%02x%02x"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- a color given to AddLine() alone doesn't last on this client, so it goes into the text too
local function color_text(text, color)
    if utils.is_secret(color) or type(color) ~= "table" or not color.GetRGB then
        color = NORMAL_FONT_COLOR
    end
    local r, g, b = color:GetRGB()
    return color_code(r, g, b) .. text .. "|r", r, g, b
end

-- a line pre-call: returning true skips game's line, as the translated one is added in its place
local function add_planned_line(tooltip, line)
    if tooltip:IsForbidden() or not tooltip.classicua then
        return
    end
    local claim = tooltip.classicua
    local planned = claim.plan and claim.plan[line]
    local left_text = planned and (planned.left or line.leftText)

    -- the game's post-call adds an icon to the line (filled_line_types), or the game spaces the name of an item linked in chat for the close button (TooltipDataRules)
    if type(left_text) ~= "string" or tooltip_core.filled_line_types[line.type]
        or tooltip == ItemRefTooltip and line.type == Enum.TooltipDataLineType.ItemName and line.rightText then
        -- The game adds this line itself, and replace_added_line() puts the planned text into it (a linked item's name, a quest objective) or leaves it, as the plan has tried it already (a name with no entry is no phrase).
        -- A kept line still gets the game's phrases there, as no plan can take its place.
        claim.data_text = claim.plan and not utils.is_secret(line.leftText) and not tooltip_core.kept_line_types[line.type] and line.leftText or nil
        claim.data_uk = planned and planned.left
        return
    end

    local left, r, g, b = color_text(left_text, line.leftColor)
    local left_en = color_text(line.leftText or "", line.leftColor)
    local wrap = line.wrapText or false
    -- our own lines: the AddLine hooks leave them, see replace_added_line()
    claim.is_adding = true
    if line.rightText == nil then
        tooltip:AddLine(left, r, g, b, wrap, line.leftOffset)
    else
        local right, right_r, right_g, right_b = color_text(planned.right or line.rightText, line.rightColor)
        tooltip:AddDoubleLine(left, right, r, g, b, right_r, right_g, right_b, wrap, line.leftOffset)
        claim.lines[_G[tooltip:GetName() .. "TextRight" .. tooltip:NumLines()]] =
            { color_text(line.rightText, line.rightColor), right }
    end
    claim.is_adding = false
    claim.lines[_G[tooltip:GetName() .. "TextLeft" .. tooltip:NumLines()]] = { left_en, left }
    return true
end

local function get_talent_owner(tooltip)
    local owner = tooltip:GetOwner()
    return not utils.is_secret(owner) and type(owner) == "table" and owner.nodeInfo and owner or nil
end

-- lines the game's Lua adds after item/spell data (sell price, stat changes under comparison)
-- or talent's title and rank, added before any data, or lines of a quest tooltip on the map
local function replace_added_line(tooltip, side, text, is_set_text)
    local claim = tooltip.classicua
    if claim.is_adding or type(text) ~= "string" or utils.is_secret(text) or text == "" then
        return
    end
    local talent = not claim.plan and tooltip_core.is_replacement_style("spell") and options.can_translate("translate_spell") and get_talent_owner(tooltip)
    local is_place = not (claim.plan or talent) and tooltip_world.is_place_tooltip(tooltip)
    local is_lua_built = not (claim.plan or claim.style_kind or get_talent_owner(tooltip))
    if not (claim.plan or talent or is_place or is_lua_built) then
        return
    end
    -- a data line our pre-call left to the game (add_planned_line): the plan already tried it, and gave its text if it had one
    local text_uk
    if side == "TextLeft" and text == claim.data_text then
        text_uk = claim.data_uk
        claim.data_text, claim.data_uk = nil, nil
        if not text_uk then
            return
        end
    elseif claim.style_kind == "npc" or claim.style_kind == "world" then
        -- the game adds no lines after a unit's data or the world's: these are other addons'
        return
    end

    -- the line just added is the last one
    local index = tooltip:NumLines()
    local font_string = not utils.is_secret(index) and _G[tooltip:GetName() .. side .. index]
    if not font_string then
        return
    end

    local is_quest_line
    if talent and index == 1 then
        -- the title is always a talent's spell name
        local spell_id = talent.definitionInfo and talent.definitionInfo.spellID
        local entry = spell_id and entries.get_entry("spell", spell_id)
        text_uk = entry and entry[1] and utils.cap(entries.make_entry_text(entry[1], { text }))
    elseif is_place then
        text_uk = tooltip_world.translate_place_line(tooltip, index, text)
    elseif is_lua_built then
        is_quest_line, text_uk = tooltip_world.translate_map_quest_line(tooltip, side, index, text)
    elseif not text_uk then
        text_uk = tooltip_core.translate_line(text)
    end

    if text_uk then
        -- forever's GetText() has no color codes: the line's color goes inline, so either text keeps it on Alt
        local code = color_code(font_string:GetTextColor())
        claim.lines[font_string] = { code .. text .. "|r", code .. text_uk .. "|r" }
        -- place and map quest tooltips keep the game's text while the modifier key is held, as they may get no Show() to switch it
        -- SetText() lays one out by itself, with no Show() after it, so it is laid out anew
        local is_own = (is_place or is_quest_line) and tooltip_core.can_show(tooltip)
        if not (is_own and tooltip_core.is_original_shown()) then
            font_string:SetText(code .. text_uk .. "|r")
        end
        if is_own and is_set_text and tooltip:IsShown() then
            tooltip:Show()
        end
    end
end

-- the label over a comparison, which the game sizes its frame for right after setting it: "Equipped" -> "Споряджено"
local function replace_compare_label(tooltip, label, text)
    local texts = tooltip.classicua.lines[label]
    if type(text) ~= "string" or utils.is_secret(text) or texts and text == texts[1]
        or not tooltip_core.is_replacement_style("item") or not options.can_translate("translate_item") then
        return
    end

    local text_uk = tooltip_core.translate_line(text)
    if text_uk then
        tooltip.classicua.lines[label] = { text, text_uk }
        label:SetText(text_uk)
    end
end

-- a tooltip built while the modifier key is held got translated: it switches to the game's texts now, sized by fit_width() as Show() is already running
local function tooltip_shown(tooltip)
    if tooltip_core.is_any_replacement_style() and tooltip_core.is_original_shown() and next(tooltip.classicua.lines) then
        local width = tooltip_core.get_lines_width(tooltip)
        tooltip_core.switch_lines(tooltip, true)
        tooltip_core.fit_width(tooltip, width)
    end
end

-- ------------------------------------
-- [ entries in tooltips, both styles ]
-- ------------------------------------

-- the replace style
local function replace_entry_lines(tooltip, entry_type, entry, entry_id, is_aura, unit)
    if utils.is_forever then
        return false
    elseif entry_type == "item" then
        -- an item with no entry gets the game's phrases too
        return tooltip_items.replace_item_lines(tooltip, entry, entry_id)
    elseif entry_type == "spell" then
        return tooltip_spells.replace_spell_lines(tooltip, entry, entry_id, is_aura)
    elseif entry_type == "npc" then
        return tooltip_units.replace_unit_lines(tooltip, entry, unit)
    end

    -- SoD engraving shows its spell's tooltip under the engraving's name
    local spell_id = entry and entry.spell
    local heading = entry and utils.cap(entries.make_entry_text(entry[1], tooltip))
    return tooltip_spells.replace_spell_lines(tooltip, spell_id and entries.get_entry("spell", spell_id), spell_id, false, heading)
end

-- the addition style
local function add_entry_lines(tooltip, entry_type, entry, entry_id, is_aura, unit)
    tooltip:AddLine(" ")
    if entry_type == "item" then
        tooltip_items.add_item_entry_to_tooltip(tooltip, entry, entry_id)
    elseif entry_type == "spell" then
        tooltip_spells.add_spell_entry_to_tooltip(tooltip, entry, entry_id, is_aura, false)
    elseif entry_type == "sod_engraving" then
        tooltip_spells.add_sod_engraving_entry_to_tooltip(tooltip, entry, entry_id)
    elseif entry_type == "npc" then
        tooltip_units.add_npc_entry_to_tooltip(tooltip, entry, unit)
    end
end

local function add_entry_to_tooltip(tooltip, entry_type, entry_id, is_aura, is_translation_on, unit)
    if tooltip.classicua.entry_type then
        return
    end

    local tt_title_line = utils.tooltip_title_line(tooltip)
    if tt_title_line == "Unknown" or tt_title_line == RETRIEVING_ITEM_INFO then
        if tt_title_line == RETRIEVING_ITEM_INFO and is_translation_on and not utils.is_forever and tooltip_core.is_replacement_style("item") then
            tooltip_core.replace_string_lines(tooltip, 1)
        end
        return
    end

    local updated = false
    local entry = entries.get_entry(entry_type, entry_id)
    local is_replacement = tooltip_core.is_replacement_style(tooltip_core.style_kinds[entry_type])

    if is_replacement then
        updated = is_translation_on and replace_entry_lines(tooltip, entry_type, entry, entry_id, is_aura, unit)
    elseif entry and is_translation_on then
        add_entry_lines(tooltip, entry_type, entry, entry_id, is_aura, unit)
        updated = true
    end

    if not entry and options.account.dev_mode then
        -- a missing entry is logged either way, its id is shown only where its translation is on
        if is_translation_on then
            updated = true
            tooltip:AddLine(" ")
            tooltip:AddLine(assets.icon_ua_inline .. " " .. entry_type .. "#" .. entry_id, 1, 1, 1)
        end

        dev_log.missing_entry(entry_type, entry_id, tt_title_line)
    end

    -- Game resizes tooltip itself after OnTooltipSetItem in Classic, and after post calls of any kind in Forever.
    local is_sized_by_game = utils.is_forever or entry_type == "item" or entry_type == "sod_engraving"
    if updated and tooltip:IsShown() and not is_sized_by_game then
        tooltip:Show()
    end

    tooltip.classicua.entry_type = entry_type
    tooltip.classicua.entry_id = entry_id
    if is_replacement and entry_type == "item" and is_translation_on and not utils.is_forever then
        -- lines past this count are the ones the game adds later, see replace_late_lines()
        tooltip.classicua.replaced_lines = tooltip:NumLines()
    end
end

local function add_glossary_entry_to_tooltip(tooltip, glossary_key, is_processing, is_world)
    if tooltip.classicua.entry_type then
        return
    end

    -- a miss is not claimed, only remembered by the key it was looked up for
    tooltip.classicua.entry_id = glossary_key
    if not glossary_key then
        return
    end

    glossary_key = utils.bare_text(glossary_key)
    if not tooltip_core.is_player_text(tooltip, glossary_key) then
        local found = is_world and entries.get_object_text(glossary_key) or entries.get_glossary_text(glossary_key)
        if found then
            tooltip.classicua.entry_type = "glossary"
        end

        if is_world and tooltip_core.is_replacement_style("world") then
            -- the replace style: WoW: Forever has planned the lines from the data (plan_world_lines)
            local is_replaced
            if utils.is_forever then
                is_replaced = next(tooltip.classicua.lines) ~= nil
            else
                is_replaced = tooltip_world.replace_world_lines(tooltip)
            end
            -- a line translated by a phrase alone (a corpse's) claims the tooltip too, or it would be looked up again as a name
            if is_replaced then
                tooltip.classicua.entry_type = "glossary"
            end
        elseif found and options.can_translate("translate_other_tooltips") then
            -- the addition style
            local result_text = utils.cap(found)

            if tooltip:NumLines() > 1 then
                tooltip:AddLine(" ")
            end

            tooltip:AddLine(assets.icon_ua_inline .. " " .. result_text, 1, 1, 1, true)

            if tooltip:IsShown() and not is_processing then
                tooltip:Show()
            end
        end

        -- object is named only by world's tooltip with mouse over world, not by a game phrase: "Corpse of %s"
        if not found and is_world and options.account.dev_mode and utils.mouse_hover_frame() == WorldFrame
            and not tooltip_core.translate_line(glossary_key) then
            dev_log.missing_object(glossary_key)
        end
    end
end

-- with the lookup off, the tooltip is only claimed: else tooltip_updated would look its name up in the glossary
local function handle_entry(tooltip, entry_type, entry_id, option_key, is_aura)
    if options.can_lookup(option_key) then
        add_entry_to_tooltip(tooltip, entry_type, entry_id, is_aura, options.can_translate(option_key))
    else
        tooltip.classicua.entry_type = entry_type
        tooltip.classicua.entry_id = entry_id
    end
end

-- the rank of a talent a spell is, nil when it is none of them
local function get_talent_rank(ranks, spell_id)
    for rank = 1, #ranks do
        if ranks[rank] == spell_id then
            return rank
        end
    end
end

-- the next rank of a talent; the values of its text are the second match in the tooltip, the first is the rank in use
local function add_next_rank_to_tooltip(tooltip, spell_id)
    local entry = entries.get_entry("spell", spell_id)
    if not (entry and entry[2] and options.can_translate("translate_spell")) then
        return false
    end

    tooltip:AddLine(" ")
    tooltip:AddLine("Наступний ранг:", 1, 1, 1)
    tooltip_core.add_line_to_tooltip(tooltip, entries.make_entry_text(entry[2], tooltip, 1), "TEXT", 1, 0.82, 0)
    return true
end

-- adds the rank in use and the next rank of a talent to its tooltip
local function handle_talent_tooltip(tooltip, talent_id)
    local ranks = addon_table.talent_tree[talent_id]
    if not ranks then
        return
    end

    -- the game fires OnTooltipSetSpell inside SetTalent, so the spell path has put the rank in use on
    -- the tooltip already; a talent with no point spent gets no spell tooltip and shows its first rank
    local claim = tooltip.classicua
    if not claim.entry_type then
        handle_entry(tooltip, "spell", ranks[1], "translate_spell")
        return
    end

    local rank = claim.entry_type == "spell" and get_talent_rank(ranks, claim.entry_id)
    local next_rank_id = rank and ranks[rank + 1]

    if tooltip_core.is_replacement_style("spell") then
        if options.can_translate("translate_spell") then
            local is_replaced = next_rank_id and tooltip_spells.replace_next_rank_line(tooltip, next_rank_id)
            is_replaced = tooltip_core.replace_string_lines(tooltip, 2) or is_replaced
            if is_replaced and tooltip:IsShown() then
                tooltip:Show()
            end
        end
        return
    end

    if not next_rank_id then
        return
    end

    local is_added = add_next_rank_to_tooltip(tooltip, next_rank_id)
    if is_added and tooltip:IsShown() then
        tooltip:Show()
    end
end

local function tooltip_set_item(self, data)
    local id
    if utils.is_forever then
        -- WoW: Forever hands the item id over with the tooltip data
        id = not utils.is_secret(data.id) and data.id
    else
        id = utils.tooltip_item_id(self)
    end

    if not id then
        return
    end

    -- the classic clients fire OnTooltipSetItem for a recipe again, after adding its reagents
    if self.classicua.entry_type == "item" and self.classicua.entry_id == id then
        tooltip_items.replace_late_lines(self)
        return
    end

    handle_entry(self, "item", id, "translate_item")
end

local function tooltip_set_spell(self, data)
    local id
    if utils.is_forever then
        -- WoW: Forever hands the spell id over with the tooltip data
        id = not utils.is_secret(data.id) and data.id
    else
        id = select(2, self:GetSpell())
    end

    if not id then
        return
    end

    -- WoW: Forever, talent tooltip shows talent ranks as spells
    if utils.is_forever then
        local info = self:GetProcessingTooltipInfo()
        if info and info.getterName == "GetTraitEntry" then
            local claim = self.classicua
            if claim.talent_rank_id then
                handle_entry(self, "spell", claim.talent_rank_id, "translate_spell")
                if not tooltip_core.is_replacement_style("spell") then
                    add_next_rank_to_tooltip(self, id)
                end
                claim.talent_rank_id = nil
                return
            end

            local node = self:GetOwner() and self:GetOwner().nodeInfo
            if not claim.entry_type and node and node.nextEntry and node.ranksPurchased > 0 then
                claim.talent_rank_id = id
                return
            end
        end
    end

    handle_entry(self, "spell", id, "translate_spell")
end

local function tooltip_set_unit(self, data)
    if not options.can_lookup("translate_npc", "translate_npc_tooltip") then
        return
    end

    local _, unit, npc_id
    if utils.is_forever then
        -- WoW: Forever hands the unit's guid over with the tooltip data
        npc_id = utils.npc_id_from_guid(data.guid)
        unit = npc_id and UnitTokenFromGUID(data.guid)
    else
        _, unit = self:GetUnit()
        npc_id = utils.npc_id_from_unit_id(unit)
    end

    if npc_id then
        add_entry_to_tooltip(self, "npc", npc_id, false,
            options.can_translate("translate_npc", "translate_npc_tooltip"), unit)
    elseif unit and not utils.is_forever and tooltip_core.is_replacement_style("npc") and options.can_translate("translate_npc", "translate_npc_tooltip") then
        -- a player or a pet: the game's lines only (WoW: Forever plans them in plan_tooltip)
        if tooltip_units.replace_unit_lines(self, nil, unit) and self:IsShown() then
            self:Show()
        end
    end
end

-- the tooltip of an aura (a buff or debuff)
local function add_aura_to_tooltip(tooltip, spell_id)
    if not spell_id then
        return
    end

    if not utils.is_forever then
        -- kept past the tooltip's clear: see tooltip_updated()
        tooltip.classicua.aura_id = spell_id
        tooltip.classicua.aura_owner = tooltip:GetOwner()
    end
    handle_entry(tooltip, "spell", spell_id, "translate_spell", true)
end

-- WoW: Forever, the tooltip of an aura, with the spell id in the tooltip data
local function tooltip_set_unit_aura(self, data)
    add_aura_to_tooltip(self, not utils.is_secret(data.id) and data.id)
end

-- WoW: Forever builds the tooltip of a world object, a corpse or a minimap point from tooltip data: added here, the
-- line comes with the game's own lines, not a frame after the tooltip shows (tooltip_updated), and stays on rebuilds
local function tooltip_set_world_name(self)
    if options.can_lookup("translate_other_tooltips") then
        local name_line = _G[self:GetName() .. "TextLeft1"]
        local texts = self.classicua.lines[name_line]
        add_glossary_entry_to_tooltip(self, texts and texts[1] or name_line:GetText(), true, true)
    end
end

local function tooltip_updated(self)
    if self.classicua.entry_type or self.classicua.skipped then
        return
    end

    -- a secret line or a unit stays until the tooltip is cleared, so such a tooltip is checked once, not every frame
    if utils.tooltip_has_secret(self) then
        self.classicua.skipped = true
        return
    end

    -- WoW: Forever has GetUnit() on GameTooltip only (not on the comparison tooltips), TooltipUtil works for any tooltip.
    -- The classic clients have no TooltipUtil
    local name, unit
    if utils.is_forever then
        name, unit = TooltipUtil.GetDisplayedUnit(self)
    else
        name, unit = self:GetUnit()
    end
    if name or unit then
        self.classicua.skipped = true
        return
    end

    -- a unit's health bar (each tooltip has its own)
    local status_bar = _G[self:GetName() .. "StatusBar"]
    if status_bar and status_bar:IsShown() then
        return
    end

    -- a name looked up already, or a line 1 translated as the interface added it (replace_interface_line, replace_added_line)
    local first_line = _G[self:GetName() .. "TextLeft1"]
    local text = first_line:GetText()
    if text == self.classicua.entry_id or tooltip_core.is_line_replaced(self, first_line) then
        return
    end

    -- classic clients fill aura's tooltip again once its spell has loaded, with no setter call for our hook
    local aura_id = self.classicua.aura_id
    if aura_id and self:GetOwner() == self.classicua.aura_owner and C_Spell.GetSpellName and text == C_Spell.GetSpellName(aura_id) then
        add_aura_to_tooltip(self, aura_id)
        return
    end

    if options.can_lookup("translate_other_tooltips") then
        add_glossary_entry_to_tooltip(self, text, false, self == GameTooltip and self:GetOwner() == UIParent)
    end
end

local function tooltip_cleared(self)
    self.classicua.entry_type = false
    self.classicua.entry_id = false
    self.classicua.talent_rank_id = nil
    self.classicua.skipped = nil
    self.classicua.replaced_lines = nil
    self.classicua.plan = nil
    self.classicua.data_text = nil
    self.classicua.data_uk = nil
    self.classicua.is_adding = nil
    self.classicua.style_kind = nil
    self.classicua.first_added_line = nil
    self.classicua.quest_id = nil
    wipe(self.classicua.lines)
end

-- --------------------------
-- [ hooks, by tooltip kind ]
-- --------------------------

-- Each kind of tooltip is hooked in its own function, which splits by client inside:
-- classic clients tell us what a tooltip shows by its scripts (OnTooltipSetItem...) and GameTooltip's methods
-- WoW: Forever runs retail ui, where the tooltip data processor uses callbacks before and after it fills a tooltip.

local function prepare_known_tooltips()
    for _, tt in pairs({
        GameTooltip,
        ShoppingTooltip1,
        ShoppingTooltip2,
        ItemRefTooltip,
        ItemRefShoppingTooltip1, -- the comparisons of an item linked in chat
        ItemRefShoppingTooltip2,
        WorldMapTooltip, -- Note: WorldMapTooltip is deprecated in 8.1.5
    }) do
        if tt then
            tooltip_core.known_tooltips[#tooltip_core.known_tooltips + 1] = tt
            tt.classicua = { entry_type = false, entry_id = false, lines = {} }
            tt:HookScript("OnTooltipCleared", tooltip_cleared)
        end
    end
end

local function hook_tooltip_script(script, handler)
    for _, tt in ipairs(tooltip_core.known_tooltips) do
        tt:HookScript(script, handler)
    end
end

local function for_known_tooltips(handler)
    return function (tooltip, data)
        if not tooltip:IsForbidden() and tooltip.classicua and not utils.tooltip_has_secret(tooltip) then
            handler(tooltip, data)
        end
    end
end

local function hook_item_tooltips()
    if utils.is_forever then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, for_known_tooltips(tooltip_set_item))
        return
    end

    hook_tooltip_script("OnTooltipSetItem", tooltip_set_item)

    -- the replace style: a comparison gets its stat changes inside SetCompareItem(), for both of its tooltips at once
    -- Translated there, they are shown sized for the translation, see replace_late_lines()
    for _, tt in ipairs(tooltip_core.known_tooltips) do
        if tt.SetCompareItem then
            hooksecurefunc(tt, "SetCompareItem", function (self, other)
                tooltip_items.replace_late_lines(self)
                if type(other) == "table" and other.classicua then
                    tooltip_items.replace_late_lines(other)
                end
            end)
        end
    end
end

local function hook_spell_tooltips()
    if utils.is_forever then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Spell, for_known_tooltips(tooltip_set_spell))
    else
        hook_tooltip_script("OnTooltipSetSpell", tooltip_set_spell)
    end
end

-- WoW: Forever's auras come as tooltip data
local function hook_aura_tooltips()
    if utils.is_forever then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.UnitAura, for_known_tooltips(tooltip_set_unit_aura))
        return
    end

    -- each setter's own getter with the caller's filter: the target of target's debuffs pass "RAID"
    for method, getter in pairs({
        SetUnitAura = "GetAuraDataByIndex", SetUnitBuff = "GetBuffDataByIndex", SetUnitDebuff = "GetDebuffDataByIndex",
    }) do
        hooksecurefunc(GameTooltip, method, function (self, unit, index, filter)
            local aura = C_UnitAuras[getter](unit, index, filter)
            add_aura_to_tooltip(self, aura and aura.spellId)
        end)
    end

    -- party frames, compact raid frames and nameplates show an aura by its instance id
    for _, method in ipairs({
        "SetUnitAuraByAuraInstanceID", "SetUnitBuffByAuraInstanceID", "SetUnitDebuffByAuraInstanceID",
    }) do
        if GameTooltip[method] then
            hooksecurefunc(GameTooltip, method, function (self, unit, aura_instance_id)
                local aura = C_UnitAuras.GetAuraDataByAuraInstanceID(unit, aura_instance_id)
                add_aura_to_tooltip(self, aura and aura.spellId)
            end)
        end
    end
end

-- Mists' talent tooltip is a spell tooltip, and WoW: Forever's talent ranks come as spells (tooltip_set_spell)
local function hook_talent_tooltips()
    if not (utils.is_classic or utils.is_tbc or utils.is_wrath or utils.is_cata) then
        return
    end

    hooksecurefunc(GameTooltip, "SetTalent", function (self, talent_id, is_inspect, is_pet)
        if not is_pet and options.can_lookup("translate_spell") then
            handle_talent_tooltip(self, talent_id)
        end
    end)
end

-- season of discovery: the rune list (EngravingFrame) shows a rune by SetEngravingRune()
local function hook_engraving_tooltips()
    if not utils.is_classic_sod then
        return
    end

    hooksecurefunc(GameTooltip, "SetEngravingRune", function (self, skill_line_ability_id)
        handle_entry(self, "sod_engraving", skill_line_ability_id, "translate_spell")
    end)
end

local function hook_unit_tooltips()
    if utils.is_forever then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, for_known_tooltips(tooltip_set_unit))
    else
        hook_tooltip_script("OnTooltipSetUnit", tooltip_set_unit)
    end
end

-- on the classic clients these are looked up like other tooltips (hook_other_tooltips)
local function hook_world_tooltips()
    if not utils.is_forever then
        hooksecurefunc(GameTooltip, "AddLine", tooltip_world.note_added_line)
        hooksecurefunc(GameTooltip, "AddDoubleLine", tooltip_world.note_added_line)
        return
    end

    for _, data_type in ipairs({ "Object", "Corpse", "MinimapMouseover" }) do
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType[data_type],
            for_known_tooltips(tooltip_set_world_name))
    end
end

-- classic clients: tooltip built by the interface's Lua, with no item, spell or unit in it, and not world's
local function is_lua_built_tooltip(tooltip)
    if tooltip_core.style_kinds[tooltip.classicua.entry_type] or tooltip == GameTooltip and tooltip:GetOwner() == UIParent then
        return false
    end
    return not (tooltip:GetItem() or tooltip:GetSpell() or tooltip:GetUnit())
end

-- classic clients: a line the interface's Lua has just added to a place or quest tooltip (WoW: Forever's go by replace_added_line()).
-- SetText() lays the tooltip out by itself, with no Show() after it, so a line set that way is laid out anew.
local function replace_interface_line(tooltip, side, text, is_set_text)
    if type(text) ~= "string" or text == "" then
        return
    end
    local is_place = tooltip_world.is_place_tooltip(tooltip)
    if not is_place and not is_lua_built_tooltip(tooltip) then
        return
    end
    local index = tooltip:NumLines()
    local font_string = _G[tooltip:GetName() .. side .. index]
    if not font_string or font_string:GetText() ~= text then
        return
    end

    local text_uk
    if is_place then
        text_uk = tooltip_world.translate_place_line(tooltip, index, text)
    elseif side == "TextLeft" then
        text_uk = tooltip_world.translate_quest_line(tooltip, index, text)
    end
    local width = is_set_text and tooltip_core.get_lines_width(tooltip)
    local is_replaced = tooltip_core.replace_line(tooltip, font_string, text_uk)
    if is_replaced and is_set_text and tooltip:IsShown() then
        tooltip_core.lay_out(tooltip, width)
    end
end

local function hook_interface_tooltips()
    if utils.is_forever then
        return
    end

    for _, tt in ipairs(tooltip_core.known_tooltips) do
        hooksecurefunc(tt, "SetText", function (self, text)
            replace_interface_line(self, "TextLeft", text, true)
        end)
        hooksecurefunc(tt, "AddLine", function (self, text)
            replace_interface_line(self, "TextLeft", text)
        end)
        hooksecurefunc(tt, "AddDoubleLine", function (self, text_left, text_right)
            replace_interface_line(self, "TextLeft", text_left)
            replace_interface_line(self, "TextRight", text_right)
        end)
    end
end

local function hook_other_tooltips()
    for _, tt in ipairs(tooltip_core.known_tooltips) do
        -- the classic clients' ItemRefTooltip (a link clicked in chat) resets its OnUpdate script on enter, leave and hide (ItemRef.xml), dropping our hook.
        -- The game fills it by SetHyperlink() only: a quest link on Wrath, Cata and Mists.
        if tt == ItemRefTooltip and not utils.is_forever then
            hooksecurefunc(tt, "SetHyperlink", tooltip_updated)
        else
            tt:HookScript("OnUpdate", tooltip_updated)
        end
    end
end

-- WoW: Forever: hooks on the tooltips' methods work only when set at the first entering of the world
local function hook_forever_tooltip_methods()
    local event_frame = CreateFrame("Frame")
    event_frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    event_frame:SetScript("OnEvent", function (self)
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        for _, tt in ipairs(tooltip_core.known_tooltips) do
            -- SetText() replaces the whole tooltip: else the modifier key would write an old item's lines into it
            hooksecurefunc(tt, "SetText", function (tooltip, text)
                tooltip_cleared(tooltip)
                replace_added_line(tooltip, "TextLeft", text, true)
            end)

            hooksecurefunc(tt, "AddLine", function (tooltip, text)
                replace_added_line(tooltip, "TextLeft", text)
            end)
            hooksecurefunc(tt, "AddDoubleLine", function (tooltip, text_left, text_right)
                replace_added_line(tooltip, "TextLeft", text_left)
                replace_added_line(tooltip, "TextRight", text_right)
            end)

            -- only the comparison tooltips have a header ("Equipped") over them
            local header = tt.CompareHeader
            if header then
                hooksecurefunc(header.Label, "SetText", function (_, text)
                    replace_compare_label(tt, header.Label, text)
                end)
            end

            -- a comparison is shown again by SetShown() after the game adds its stat changes
            hooksecurefunc(tt, "Show", tooltip_shown)
            hooksecurefunc(tt, "SetShown", function (tooltip, is_shown)
                if not utils.is_secret(is_shown) and is_shown then
                    tooltip_shown(tooltip)
                end
            end)
        end
    end)
end

local function hook_replace_style()
    local event_frame = CreateFrame("Frame")
    event_frame:RegisterEvent("MODIFIER_STATE_CHANGED")
    event_frame:SetScript("OnEvent", function (_, _, key)
        tooltip_core.on_modifier_state_changed(key)
    end)

    if not utils.is_forever then
        return
    end

    local line_types = Enum.TooltipDataLineType
    for _, kept in ipairs({ "SellPrice", "GemSocket", "Separator", "UnitThreat", "LearnableSpell", "AzeriteEssenceSlot", "AzeriteEssencePower" }) do
        if line_types[kept] then
            tooltip_core.kept_line_types[line_types[kept]] = true
        end
    end
    tooltip_core.filled_line_types[line_types.QuestObjective] = true
    TooltipDataProcessor.AddTooltipPreCall(TooltipDataProcessor.AllTypes, for_known_tooltips(plan_tooltip))
    TooltipDataProcessor.AddLinePreCall(TooltipDataProcessor.AllTypes, add_planned_line)
    hook_forever_tooltip_methods()
end

tooltips.prepare = function ()
    prepare_known_tooltips()
    hook_item_tooltips()
    hook_spell_tooltips()
    hook_aura_tooltips()
    hook_talent_tooltips()
    hook_engraving_tooltips()
    hook_unit_tooltips()
    hook_world_tooltips()
    hook_interface_tooltips()
    hook_other_tooltips()
    hook_replace_style()
end
