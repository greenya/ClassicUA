local _, addon_table = ...

local assets         = addon_table.use("assets") ---@class assets_class
local dev_log        = addon_table.use("dev_log") ---@class dev_log_class
local entries        = addon_table.use("entries") ---@class entries_class
local options        = addon_table.use("options") ---@class options_class
local tooltip_core   = addon_table.use("tooltip_core") ---@class tooltip_core_class
local tooltip_spells = addon_table.use("tooltip_spells") ---@class tooltip_spells_class
local utils          = addon_table.use("utils") ---@class utils_class

local C_Spell      = _G.C_Spell
local Enum         = _G.Enum
local table_concat = _G.table.concat

local get_entry_texts       = tooltip_core.get_entry_texts
local get_spell_description = tooltip_core.get_spell_description
local add_line_to_tooltip   = tooltip_core.add_line_to_tooltip
local replace_line          = tooltip_core.replace_line
local get_lines_en          = tooltip_core.get_lines_en
local replace_lines         = tooltip_core.replace_lines
local translate_line        = tooltip_core.translate_line
local replace_string_lines  = tooltip_core.replace_string_lines
local plan_texts            = tooltip_core.plan_texts
local find_line             = tooltip_core.find_line

-- ------------------------------
-- [ the addition style: spells ]
-- ------------------------------

local function add_spell_entry_to_tooltip(tooltip, entry, spell_id, is_aura, skip_title)
    if not skip_title then
        local heading = entries.make_entry_text(entry[1], tooltip)
        tooltip:AddLine(assets.icon_ua_inline .. " " .. utils.cap(heading), 1, 1, 1)
    end

    if is_aura then
        add_line_to_tooltip(tooltip, entry[3], "TEXT", 1, 1, 1)
    else
        add_line_to_tooltip(tooltip, entry[2], "TEXT", 1, 0.82, 0)

        if entry.rune then
            local rune_spells = type(entry.rune) == "table" and entry.rune or { entry.rune }
            for _, rune_spell_id in pairs(rune_spells) do
                tooltip:AddLine(" ")
                local rune_spell = entries.get_entry("spell", rune_spell_id)
                if rune_spell and rune_spell[1] and rune_spell[2] then
                    add_line_to_tooltip(tooltip, utils.cap(entries.make_entry_text(rune_spell[1], tooltip)), "TEXT", 1, 1, 1)
                    add_line_to_tooltip(tooltip, utils.cap(entries.make_entry_text(rune_spell[2], tooltip)), "TEXT", 1, 0.82, 0)
                elseif options.account.dev_mode then
                    dev_log.issue_entry("spell", spell_id, "невірне значення rune, невірне id закляття " .. tostring(rune_spell_id))
                    tooltip:AddLine("rune_spell#" .. tostring(rune_spell_id), 1, 1, 1)
                end
            end
        end
    end
end

local function add_sod_engraving_entry_to_tooltip(tooltip, entry, sod_engraving_id)
    local heading = entries.make_entry_text(entry[1], tooltip)
    tooltip:AddLine(assets.icon_ua_inline .. " " .. utils.cap(heading), 1, 1, 1)

    if entry.spell then
        local spell = entries.get_entry("spell", entry.spell)
        if spell then
            add_spell_entry_to_tooltip(tooltip, spell, entry.spell, false, true)
        elseif options.account.dev_mode then
            dev_log.issue_entry("sod_engraving", sod_engraving_id, "невірне значення spell " .. tostring(entry.spell))
            tooltip:AddLine("engraving.spell#" .. tostring(entry.spell), 1, 1, 1)
        end
    end
end

-- -----------------------------
-- [ the replace style: spells ]
-- -----------------------------

-- a spell whose description's line holds other spells' descriptions too, a paragraph each: the runes of season of discovery, some headed by the rune's icon or name
-- Cata and mists have a few such spells too, as Conjure Refreshment's note on conjured items.
-- Each one's translation joins the description the same way, its numbers from that spell's own description.
-- A spell with no text of its own gets them where they stand in the game's line, the rows above them as the game's phrases
local function add_rune_paragraphs(text_uk, line_en, entry, spell_id)
    local paragraphs = { text_uk }
    local text = text_uk == "" and line_en
    local rune_spells = type(entry.rune) == "table" and entry.rune or { entry.rune }
    for _, rune_spell_id in ipairs(rune_spells) do
        local rune_spell = entries.get_entry("spell", rune_spell_id)
        local rune_text_en = (get_spell_description(rune_spell_id) or ""):gsub("%s+$", "")
        local rune_text = rune_spell and rune_spell[2]
            and utils.cap(entries.make_entry_text(rune_spell[2], { rune_text_en ~= "" and rune_text_en or line_en }))
        local start = rune_text_en ~= "" and (text or line_en):find(rune_text_en, 1, true)
        if not rune_text then
            if options.account.dev_mode then
                dev_log.issue_entry("spell", spell_id, "невірне значення rune, невірне id закляття " .. tostring(rune_spell_id))
            end
        elseif text then
            if start then
                text = text:sub(1, start - 1):gsub("[^\n]+", translate_line) .. rune_text .. text:sub(start + #rune_text_en)
            end
        else
            local before = start and line_en:sub(1, start - 1) or ""
            local prefix = before:match("|T[^|]+|t%s*$") or ""
            -- the line right above it, past its icon, is its heading if it reads that spell's name
            local heading = before:sub(1, #before - #prefix):match("([^\r\n]+)\r?\n$")
            local bare = heading and utils.bare_text(heading)
            local name_en = bare and C_Spell.GetSpellName and C_Spell.GetSpellName(rune_spell_id)
            if name_en and rune_spell[1] and bare == name_en then
                local first, last = heading:find(bare, 1, true)
                local name_uk = utils.cap(entries.make_entry_text(rune_spell[1], { line_en }))
                prefix = (first and heading:sub(1, first - 1) .. name_uk .. heading:sub(last + 1) or name_uk) .. "\n" .. prefix
            end
            paragraphs[#paragraphs + 1] = prefix .. rune_text
        end
    end
    if text then
        -- none found, as its spells aren't loaded yet: the game's line stays, with its phrases as any other line
        return text ~= line_en and text or nil
    end
    return table_concat(paragraphs, "\n\n")
end

-- the translated texts for a spell's lines, keyed by line index: its name (in the line name_index, if given) and its description
-- The description's line is the one WoW: Forever's data marks (description_index), else the line equal to the game's description.
-- An aura's text is the first line under its name, unless that line is one of the game's phrases ("29 min remaining").
-- The description takes its numbers from its own line, so a cast time "1.5 sec cast" above it can't fill "{1} sec".
local function get_spell_texts(entry, spell_id, is_aura, heading, lines_en, name_index, description_index)
    local texts = {}
    if name_index then
        texts[name_index] = heading or entry and entry[1] and utils.cap(entries.make_entry_text(entry[1], lines_en))
    end
    local description_uk = entry and entry[is_aura and 3 or 2]
    if not description_uk then
        return texts
    end

    if not description_index then
        local description = not is_aura and get_spell_description(spell_id)
        for i = (name_index or 0) + 1, #lines_en do
            local text = lines_en[i]
            if text ~= "" and (is_aura or text == description) then
                description_index = not (is_aura and entries.translate_string_text(text)) and i or nil
                break
            end
        end
    end
    local line_en = description_index and lines_en[description_index]
    local text_uk = line_en and line_en ~= "" and get_entry_texts({ line_en }, description_uk)[1]
    if not text_uk then
        return texts
    end

    if not is_aura and entry.rune then
        text_uk = add_rune_paragraphs(text_uk, line_en, entry, spell_id)
    end
    texts[description_index] = text_uk
    return texts
end

-- the classic clients: a spell's tooltip gets the translated texts (get_spell_texts), then the rank on the right of the name and the game's phrases
-- The name itself is never a phrase: a spell named "Shadowflame" isn't the item tag.
local function replace_spell_lines(tooltip, entry, spell_id, is_aura, heading)
    local is_replaced = replace_lines(tooltip, get_spell_texts(entry, spell_id, is_aura, heading, get_lines_en(tooltip), 1))
    local rank = _G[tooltip:GetName() .. "TextRight1"]
    local rank_text = rank and rank:GetText()
    if rank_text and rank_text ~= "" then
        is_replaced = replace_line(tooltip, rank, translate_line(rank_text)) or is_replaced
    end
    return replace_string_lines(tooltip, 2) or is_replaced
end

-- a talent's next rank, in the game's line found by its text (the spell's description), which its numbers come from
local function replace_next_rank_line(tooltip, spell_id)
    local entry = entries.get_entry("spell", spell_id)
    local description = get_spell_description(spell_id)
    if not (entry and entry[2] and description and description ~= "") then
        return false
    end

    local name = tooltip:GetName()
    for i = 2, tooltip:NumLines() do
        local font_string = _G[name .. "TextLeft" .. i]
        if font_string:GetText() == description then
            local text_uk = entries.make_entry_text(entry[2], { description })
            return replace_line(tooltip, font_string, text_uk and utils.cap(text_uk))
        end
    end
    return false
end

-- spells a description shows whole under it, each a block of lines headed by its name
-- each is one of the spells the entry lists in rune field, found by the name its block has
local function plan_nested_spells(plan, lines, lines_en, entry, description_index)
    local spell_ids = entry and entry.rune
    if not (spell_ids and description_index) then
        return
    end

    local line_types = Enum.TooltipDataLineType
    for i = description_index + 1, #lines do
        if lines[i].type == line_types.SpellName then
            for _, spell_id in ipairs(type(spell_ids) == "table" and spell_ids or { spell_ids }) do
                if lines_en[i] == C_Spell.GetSpellName(spell_id) then
                    plan_texts(plan, lines, get_spell_texts(entries.get_entry("spell", spell_id), spell_id, false, nil, lines_en, i,
                        find_line(lines, line_types.SpellDescription, i + 1)))
                end
            end
        end
    end
end

tooltip_spells.add_spell_entry_to_tooltip         = add_spell_entry_to_tooltip
tooltip_spells.add_sod_engraving_entry_to_tooltip = add_sod_engraving_entry_to_tooltip
tooltip_spells.get_spell_texts                    = get_spell_texts
tooltip_spells.replace_spell_lines                = replace_spell_lines
tooltip_spells.replace_next_rank_line             = replace_next_rank_line
tooltip_spells.plan_nested_spells                 = plan_nested_spells
