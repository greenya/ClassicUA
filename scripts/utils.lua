local _, addon_table = ...

local utils = addon_table.use("utils") ---@class utils_class

local math_ceil             = _G.math.ceil
local math_floor            = _G.math.floor
local math_fmod             = _G.math.fmod
local string_byte           = _G.string.byte
local string_char           = _G.string.char
local string_find           = _G.string.find
local string_gmatch         = _G.string.gmatch
local string_gsub           = _G.string.gsub
local string_match          = _G.string.match
local string_split          = _G.string.split
local string_trim           = _G.string.trim
local table_concat          = _G.table.concat
local C_ChatBubbles         = _G.C_ChatBubbles
local C_QuestLog            = _G.C_QuestLog
local GetMouseFoci          = _G.GetMouseFoci
local GetMouseFocus         = _G.GetMouseFocus
local GetQuestID            = _G.GetQuestID
local GetQuestLogSelectedID = _G.GetQuestLogSelectedID
local TooltipUtil           = _G.TooltipUtil
local UnitGUID              = _G.UnitGUID
local WorldFrame            = _G.WorldFrame
local issecretvalue         = _G.issecretvalue

utils.prepare = function ()
    local build_version = GetBuildInfo()
    local _, minor_version = string_split(".", build_version)

    -- WoW: Forever (1.60.x) shares the major version with Classic Era and Season of Discovery (1.15.x)
    utils.is_forever        = string_byte(build_version, 1) == string_byte("1") and tonumber(minor_version) >= 60
    utils.is_classic        = string_byte(build_version, 1) == string_byte("1") and not utils.is_forever
    utils.is_classic_sod    = utils.is_classic and C_Seasons and C_Seasons.HasActiveSeason() and C_Seasons.GetActiveSeason() == Enum.SeasonID.SeasonOfDiscovery
    utils.is_tbc            = string_byte(build_version, 1) == string_byte("2")
    utils.is_wrath          = string_byte(build_version, 1) == string_byte("3")
    utils.is_cata           = string_byte(build_version, 1) == string_byte("4")
    utils.is_mists          = string_byte(build_version, 1) == string_byte("5")

    if     utils.is_classic then utils.expansion_key = utils.is_classic_sod and "sod" or "classic"
    elseif utils.is_tbc     then utils.expansion_key = "tbc"
    elseif utils.is_wrath   then utils.expansion_key = "wrath"
    elseif utils.is_cata    then utils.expansion_key = "cata"
    elseif utils.is_mists   then utils.expansion_key = "mists"
    elseif utils.is_forever then utils.expansion_key = "forever"
    else                         utils.expansion_key = "???" end
end

utils.addon_version = function ()
    local get_metadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    return get_metadata and get_metadata("ClassicUA", "Version") or "???"
end

-- implicitly does UpdateAddOnMemoryUsage() and returns value in kilobytes
utils.addon_mem_usage = function ()
    if UpdateAddOnMemoryUsage then UpdateAddOnMemoryUsage() end
    local get_mem_usage = C_AddOns and C_AddOns.GetAddOnMemoryUsage or GetAddOnMemoryUsage
    return get_mem_usage and get_mem_usage("ClassicUA") or 0
end

utils.dump = function (value)
    if type(_G.DevTools_Dump) == "function" then
        _G.DevTools_Dump(value)
    else
        print("[dump]", value)
    end
end

utils.copy_table = function (target, source)
    for k, v in pairs(source) do target[k] = v end
    return target
end

utils.copy_table_deep = function (target, source)
    for k, v in pairs(source) do
        target[k] = type(v) == "table" and utils.copy_table_deep({}, v) or v
    end
    return target
end

utils.table_string_keys = function (tbl)
    local result = {}
    for k, _ in pairs(tbl) do
        if type(k) == "string" then
            result[#result + 1] = k
        end
    end
    return result
end

utils.table_keys_count = function (tbl)
    local count = 0
    for _ in pairs(tbl) do count = count + 1 end
    return count
end

utils.table_sync_keys = function (target_table, blueprint_table)
    -- clean up unknown/deprecated keys
    for k, _ in pairs(target_table) do
        if blueprint_table[k] == nil then
            target_table[k] = nil
        end
    end

    -- add brand new keys with default values; a table default is copied, or the blueprint
    -- would end up sharing it with the saved variables
    for k, v in pairs(blueprint_table) do
        if target_table[k] == nil then
            target_table[k] = type(v) == "table" and utils.copy_table_deep({}, v) or v
        end
    end
end

utils.cap = function (text)
    local b1 = string_byte(text, 1)
    if not b1 then
        return text
    end

    if b1 >= 208 and b1 <= 210 then -- this is utf8 character, 2 bytes long
        local b2 = string_byte(text, 2)
        if b1 == 209 and b2 == 148 then
            return 'Є' .. text:sub(3)
        elseif b1 == 209 and b2 == 150 then
            return 'І' .. text:sub(3)
        elseif b1 == 209 and b2 == 151 then
            return 'Ї' .. text:sub(3)
        elseif b1 == 210 and b2 == 145 then
            return 'Ґ' .. text:sub(3)
        else -- run out of special cases -- let default upper() handle it
            return text:sub(1, 2):upper() .. text:sub(3)
        end
    else
        return text:sub(1, 1):upper() .. text:sub(2)
    end
end

-- gsub() returns (string, count) so a bare "return x:gsub(...)" leaks that count as a second return value.
-- Parenthesis added for guarding callers from receiving count value
-- Otherwise, e.g. strtrim(utils.lower(s)) becomes strtrim(s, count) and trims digits instead of whitespaces.
utils.upper = function (str)
    return (str:upper():gsub("ї", "Ї"):gsub("є", "Є"):gsub("і", "І"):gsub("ґ", "Ґ"))
end

utils.lower = function (str)
    return (str:lower():gsub("Ї", "ї"):gsub("Є", "є"):gsub("І", "і"):gsub("Ґ", "ґ"))
end

-- sort keys in alphabet's order, capital and small letters alike: by bytes "Є", "І", "Ї" come before "А", "Ґ" after "я"
local uk_letter_keys = {}
do
    local rank = 0
    for letter in ("АаБбВвГгҐґДдЕеЄєЖжЗзИиІіЇїЙйКкЛлМмНнОоПпРрСсТтУуФфХхЦцЧчШшЩщЬьЮюЯя"):gmatch("[\192-\255][\128-\191]*") do
        rank = rank + 1
        uk_letter_keys[letter] = string_char(128 + math_ceil(rank / 2))
    end
end

utils.uk_sort_key = function (text)
    return (text:gsub("[\192-\255][\128-\191]*", uk_letter_keys))
end

utils.esc = function (x) -- https://stackoverflow.com/questions/9790688/escaping-strings-for-gsub
    return (x:gsub('%%', '%%%%')
             :gsub('^%^', '%%^')
             :gsub('%$$', '%%$')
             :gsub('%(', '%%(')
             :gsub('%)', '%%)')
             :gsub('%.', '%%.')
             :gsub('%[', '%%[')
             :gsub('%]', '%%]')
             :gsub('%*', '%%*')
             :gsub('%+', '%%+')
             :gsub('%-', '%%-')
             :gsub('%?', '%%?'))
end

-- [!] Any changes made to string_hash() func must be kept in sync with Python impl
utils.string_hash = function (text) -- https://wowwiki-archive.fandom.com/wiki/USERAPI_StringHash
    if type(text) ~= "string" or text == "" then
        return 0
    end

    local counter = 1
    local len = #text
    for i = 1, len, 3 do
        counter = math_fmod(counter * 8161, 4294967279) +
            (string_byte(text, i) * 16776193) +
            ((string_byte(text, i+1) or (len - i + 256)) * 8372226) +
            ((string_byte(text, i+2) or (len - i + 256)) * 3932164)
    end

    return math_fmod(counter, 4294967291)
end

utils.fix_float_number = function (value)
    local result = value:gsub(",", "")
    -- fix floating-point number without leading "0", e.g. ",2"
    if #result > 1 and result:sub(1, 1) == "," then
        result = "0" .. result
    end
    return result
end

utils.strip_color_codes = function (text)
    if type(text) == "string" and string_find(text, "|", 1, true) then
        text = text:gsub("|[cC]%x%x%x%x%x%x%x%x", "")
        text = text:gsub("|[cC]%x%x%x%x%x%x %x", "")
        text = text:gsub("|[rR]", "")
    end
    return text
end

-- inline textures and atlases, e.g. the arrow before a minimap point above or below the player
utils.strip_icons = function (text)
    if type(text) == "string" and string_find(text, "|", 1, true) then
        text = text:gsub("|T.-|t", "")
        text = text:gsub("|A.-|a", "")
    end
    return text
end

-- text without color codes, icons and spaces around it
utils.bare_text = function (text)
    return string_trim(utils.strip_icons(utils.strip_color_codes(text)))
end

-- text with first plain match of old swapped for new, so what the game puts around it stays (quest level, icon);
-- nil if old isn't in it. ("  [12] Drive Them Out", "Drive Them Out", "Вигнати їх") -> "  [12] Вигнати їх"
utils.splice = function (text, old, new)
    local from, to
    if type(text) == "string" and old and old ~= "" then
        from, to = string_find(text, old, 1, true)
    end
    return from and text:sub(1, from - 1) .. new .. text:sub(to + 1)
end

-- Splits text by a plain separator string and returns the parts as a table,
-- e.g. utils.split_by_text("||", "a||b") -> { "a", "b" }
utils.split_by_text = function (separator, text)
    if type(text) ~= "string" or type(separator) ~= "string" or separator == "" then
        return { text }
    end

    local parts = {}
    local pos = 1

    while true do
        local sep_start, sep_end = text:find(separator, pos, true)
        if not sep_start then
            -- pos == 1 means the separator never occurred - keep the original string instead of copying it
            parts[#parts + 1] = pos == 1 and text or text:sub(pos)
            return parts
        end

        parts[#parts + 1] = text:sub(pos, sep_start - 1)
        pos = sep_end + 1
    end
end

utils.first_line_only = function (text)
    if type(text) == "string" and string_find(text, "[\n\r|]") then
        local lines = { string_split("\n\r", text) }
        local esc_nl_pos = lines[1]:find("|n")
        if esc_nl_pos then
            return lines[1]:sub(1, esc_nl_pos - 1)
        else
            return lines[1]
        end
    else
        return text
    end
end

utils.tooltip_lines = function (tooltip, is_right)
    local lines = {}
    for j = 1, tooltip:NumLines() do
        local k = tooltip:GetName() .. (is_right and "TextRight" or "TextLeft") .. j
        lines[#lines + 1] = _G[k]:GetText()
    end
    return lines
end

utils.tooltip_title_line = function (tooltip)
    local num_lines = tooltip:NumLines()
    if num_lines == 0 then
        return ""
    end

    local text = _G[tooltip:GetName() .. "TextLeft1"]:GetText()

    -- check special case for item tooltip when showing currently equipped
    if text == CURRENTLY_EQUIPPED and num_lines > 1 then
        text = _G[tooltip:GetName() .. "TextLeft2"]:GetText()
    end

    return text
end

utils.item_id_from_link = function (item_link)
    if type(item_link) == "string" then
        local _, _, item_id = item_link:find("Hitem:(%d+):")
        if item_id then
            return tonumber(item_id)
        end
    end
end

-- WoW: Forever runs the retail ui, where only GameTooltip keeps a lua GetItem(); the comparison tooltips
-- and ItemRefTooltip are read through TooltipUtil
utils.tooltip_item = function (tooltip)
    if utils.is_forever then
        return TooltipUtil.GetDisplayedItem(tooltip)
    end

    return tooltip:GetItem()
end

-- WoW: Forever hands out secret values in combat/dungeons, we can't touch this
utils.is_secret = function (value)
    return utils.is_forever and issecretvalue(value)
end

-- a secret value is never compared, so it equals nothing
utils.safe_equals = function (value, expected)
    return not utils.is_secret(value) and value == expected
end

-- addon touching a tooltip with secret value taints the tooltip until a reload
utils.tooltip_has_secret = function (tooltip)
    if not utils.is_forever then
        return false
    end

    local count = tooltip:NumLines()
    if issecretvalue(count) then
        return true
    end

    local name = tooltip:GetName()
    for i = 1, count do
        local left, right = _G[name .. "TextLeft" .. i], _G[name .. "TextRight" .. i]
        if (left and issecretvalue(left:GetText())) or (right and issecretvalue(right:GetText())) then
            return true
        end
    end

    return false
end

utils.tooltip_item_id = function (tooltip)
    local _, item_link = utils.tooltip_item(tooltip)
    return utils.item_id_from_link(item_link)
end

utils.chat_bubble_font_string_with_text = function (text)
    if type(text) ~= "string" then
        return
    end

    -- The client does not hand the chat bubble the exact string that came with the CHAT_MSG_* event:
    -- trailing newlines in bubble are trimmed (but not trailing spaces)
    -- Also, some addons (like Prat) add a color code to player name
    local target = string_trim(utils.strip_color_codes(text))

    local bubbles = C_ChatBubbles:GetAllChatBubbles()
    for _, bubble in pairs(bubbles) do
        if not bubble:IsForbidden() then
            local frame = select(1, bubble:GetChildren())
            for i = 1, frame:GetNumRegions() do
                local region = select(i, frame:GetRegions())
                if region:GetObjectType() == "FontString" and not utils.is_secret(region:GetText()) then
                    local region_text = utils.strip_color_codes(region:GetText())
                    if region_text and string_trim(region_text) == target then
                        return region
                    end
                end
            end
        end
    end
end

utils.npc_id_from_guid = function (guid)
    if type(guid) == "string" and not utils.is_secret(guid) then
        local kind, _, _, _, _, id, _ = string_split("-", guid)
        if id and (kind == "Creature" or kind == "Vehicle") then
            return tonumber(id)
        end
    end
end

-- unit_id is one of https://warcraft.wiki.gg/wiki/UnitId
utils.npc_id_from_unit_id = function (unit_id)
    if type(unit_id) == "string" then
        return utils.npc_id_from_guid(UnitGUID(unit_id))
    end
end

-- whose dialog it is: npc id, or object key ("o123311")
utils.gossip_key_from_unit_id = function (unit_id)
    local npc_id = utils.npc_id_from_unit_id(unit_id)
    if npc_id then
        return npc_id
    end

    local guid = UnitGUID(unit_id)
    if type(guid) == "string" and not utils.is_secret(guid) then
        local kind, _, _, _, _, id = string_split("-", guid)
        if id and kind == "GameObject" then
            return "o" .. id
        end
    end
end

-- returns 0 in case no quest (no npc quest and quest log is empty)
utils.get_currently_viewed_quest_id = function ()
    local npc_quest_id = GetQuestID()
    if npc_quest_id and npc_quest_id > 0 then
        return npc_quest_id
    end

    local questlog_quest_id
    if utils.is_forever then
        questlog_quest_id = C_QuestLog.GetSelectedQuest()
    else
        questlog_quest_id = GetQuestLogSelectedID()
    end

    if questlog_quest_id and questlog_quest_id > 0 then
        return questlog_quest_id
    end

    return 0
end

-- returns 0 in case no readable item/object opened at the moment
utils.get_currently_viewed_text_id = function ()
    local meta = ItemTextFrame.classicua or {}
    return (meta.entry_type == "item" or meta.entry_type == "object") and meta.entry_id or 0
end

-- frame under cursor; with nothing focused it is the world, as GetMouseFoci() may be empty over it
utils.mouse_hover_frame = function ()
    local focus
    if GetMouseFocus then
        focus = GetMouseFocus()
    elseif GetMouseFoci then
        focus = GetMouseFoci()[1]
    end
    return focus or WorldFrame
end

utils.update_item_text_scrollbar = function ()
    -- WoW: Forever runs the retail reader, where the scroll bar has no name of its own
    local sf = ItemTextScrollFrame
    local sb = utils.is_forever and sf.ScrollBar or ItemTextScrollFrameScrollBar
    if not sf or not sb then return end

    if not utils.is_forever then
        sf.scrollBarHideable = false
    end
    sf:GetScrollChild():SetHeight(1)
    sf:UpdateScrollChildRect()
    if math_floor(sf:GetVerticalScrollRange()) > 0 then
        sf:GetScrollChild():SetHeight(sf:GetHeight() + sf:GetVerticalScrollRange() + 30)
    end

    if utils.is_forever then
        sb:ScrollToBegin()
    else
        sb:SetValue(0)
    end
end

utils.get_match_list_of_equal_meaning_english_texts_for_phrase = function (phrase)
    if type(phrase) ~= "string" or phrase == "" then
        return {}
    end

    -- input: "Bank" or "The bank" or "A bank." etc., all such cases will same output
    -- output: "bank", "a bank", "an bank", "the bank", "bank.", "a bank.", "an bank.", "the bank."
    -- note: "an bank" and "an bank." are incorrect, but will be returned (keep in mind)

    local phrase_lower = string_trim(phrase:lower())
    local phrase_lower_clean = phrase_lower

    -- remove ending "." if needed
    if phrase_lower_clean:find("%.$") then
        phrase_lower_clean = phrase_lower_clean:sub(1, #phrase_lower_clean - 1)
    end

    local known_prefixes = { "the ", "a ", "an " }

    -- extract "bank"
    for _, p in ipairs(known_prefixes) do
        if phrase_lower:find("^" .. p) then
            phrase_lower_clean = phrase_lower:sub(#p + 1)
            break
        end
    end

    -- generate all combinations
    local result = { phrase_lower_clean, phrase_lower_clean .. "." }
    for _, p in ipairs(known_prefixes) do
        result[#result + 1] = p .. phrase_lower_clean
        result[#result + 1] = p .. phrase_lower_clean .. "."
    end

    return result
end

-- [!] Any changes made to get_text_hash() func must be kept in sync with Python impl
utils.get_text_hash = function (text)
    if type(text) ~= "string" then
        return 0
    end
    -- Replacing multiple NBSPs and spaces with single space
    text = text:gsub("\194\160", " "):gsub(" +", " ")
    text = string_trim(text)
    text = utils.lower(text)
    return utils.string_hash(text)
end

-- [!] Any changes made to get_page_hash() func must be kept in sync with Python impl
-- book page's hash, its line breaks and multi-spaces ignored
utils.get_page_hash = function (text)
    if type(text) ~= "string" then
        return 0
    end
    return utils.get_text_hash((text:gsub("%s+", " ")))
end

utils.count_line_breaks = function (text)
    local _, count = string_gsub(string_trim(text), "\n", "")
    return count
end

-- [!] Must be kept in sync with values in utils.py
local known_gossip_dynamic_seq_with_multiple_words_for_get_text_code = {
    {"night elf", "nightelf"},
    {"blood elf", "bloodelf"},
    {"death knight", "deathknight"},
    {"demon hunter", "demonhunter"},
    {"void elf", "voidelf"},
    {"lightforged draenei", "lightforgeddraenei"},
    {"dark iron dwarf", "darkirondwarf"},
    {"kul tiran", "kultiran"},
    {"highmountain tauren", "highmountaintauren"},
    {"mag'har orc", "magharorc"},
    {"zandalari troll", "zandalaritroll"},
    {"high order skyborne", "highorderskyborne"},
    {"windshaper skyborne", "windshaperskyborne"},
}
local MAX_TEXT_CODE_LENGTH = 42

-- [!] Any changes made to get_text_code() func must be kept in sync with Python impl in utils.py
utils.get_text_code = function (text)
    local text_low_case = text:lower()
    local seq_pairs = known_gossip_dynamic_seq_with_multiple_words_for_get_text_code
    for i = 1, #seq_pairs do
        text_low_case = text_low_case:gsub(seq_pairs[i][1], seq_pairs[i][2])
    end
    local result = {}
    for word in string_gmatch(text_low_case, [===[%w[%w%-']*%w]===]) do
        if #word > 0 then
            result[#result+1] = word:sub(1, 1)
            result[#result+1] = word:sub(-1)
        end
    end

    return table_concat(result)
end

utils.match_text_code = function (code, candidates)
    for _, candidate in ipairs(candidates) do
        -- If #code == MAX_TEXT_CODE_LENGTH - we do prefix match, as code may have been stripped
        -- If #code < MAX_TEXT_CODE_LENGTH  - we do exact match, as code is full
        if #candidate == MAX_TEXT_CODE_LENGTH and code:match('^' .. candidate .. '.*$') then
            return candidate
        else
            if #candidate < MAX_TEXT_CODE_LENGTH and code:match('^' .. candidate .. '$') then
                return candidate
            end
        end
    end
    return false
end

-- ------------------
-- [ format strings ]
-- ------------------

-- one conversion of a format string: "%d", "%2$s" (the second argument), "%.1f" (one digit after the point), "%%" (a percent sign)
-- What each kind takes is told where it is read: the game's in value_capture(), the translations' in entries' fill_format()
utils.FORMAT_CONVERSION = "%%([%d%$%.]*)([sSNdfgc%%])"

-- rendering game's plural codes: "1 |4hour:hrs;" -> "1 hour"; "5 |4hour:hrs;" -> "5 hrs"
utils.render_plurals = function (text)
    if not string_find(text, "|4", 1, true) then
        return text
    end
    text = string_gsub(text, "([%d%.,]+)(%s*)|4([^:;]*):([^;]*);", function (number, space, one, other)
        return number .. space .. (tonumber((string_gsub(number, ",", ""))) == 1 and one or other)
    end)
    return (string_gsub(text, "|4([^:;]*):[^;]*;", "%1"))
end

-- our plural codes of three forms, chosen by the Ukrainian rule, as the game would show them by the English one:
-- 1, 21, 31… take the first form; 2–4, 22–24… the second; the rest the third; a fraction the second
-- "2 |4самоцвіт:самоцвіти:самоцвітів;" -> "2 самоцвіти", "11 |4самоцвіт:самоцвіти:самоцвітів;" -> "11 самоцвітів"
utils.render_plurals_uk = function (text)
    return (string_gsub(text, "([%d%.,]+)(%s*)|4([^;]*);", function (number, space, forms)
        local one, few, many = string_match(forms, "^([^:]*):([^:]*):([^:]*)$")
        local n = tonumber((string_gsub(number, ",", "")))
        -- not three forms, or no number before the code: it stays for the game to draw
        if not many or not n then
            return
        end

        local last, last_two = n % 10, n % 100
        local form = many
        if n % 1 ~= 0 then
            form = few
        elseif last == 1 and last_two ~= 11 then
            form = one
        elseif last >= 2 and last <= 4 and (last_two < 12 or last_two > 14) then
            form = few
        end
        return number .. space .. form
    end))
end

-- "%d |4Charge:Charges;" -> { "%d Charge", "%d Charges" }
local function plural_forms(format)
    local from, to, forms = string_find(format, "|4([^;]*);")
    if not from then
        return { format }
    end

    -- each form of this code, followed by each form of the codes after it
    local results = {}
    for _, rest in ipairs(plural_forms(format:sub(to + 1))) do
        for form in string_gmatch(forms .. ":", "([^:]*):") do
            results[#results + 1] = format:sub(1, from - 1) .. form .. rest
        end
    end
    return results
end

-- the capture of one value: "%s" takes any non-empty text, the game's "%c" a sign, "%f" a number with a fraction, "%d" a whole number
-- "%g" is a number with a fraction only when it has one, as a spell's "%.3g sec cast" gives "1.5 sec cast" and "30 sec cast".
-- A whole number has no thousands separator: mists' "+1,959 Haste" is matched by our "%c%s Haste" (mists/string.lua)
local function value_capture(kind)
    if kind == "s" then
        return "(..-)"
    elseif kind == "c" then
        return "([%+%-])"
    elseif kind == "f" or kind == "g" then
        return "(%-?%d+%.?%d*)"
    end
    return "(%-?%d+)"
end

-- the lua patterns that match the texts of one of the game's format strings, one per form of its plural codes
-- order: the argument number of each captured value ("%2$s" captures argument 2)
-- head, tail: the text before the first value and after the last one; text_length: the length of all its text but the values
-- is_side_by_side: two values have only spaces between them, so a text can be split between them in more than one way
-- gaps: the text between each captured value and the next
-- "%c%d Stamina" -> "^([%+%-])(%-?%d+) Stamina$", the game's "%c" is a sign
utils.format_patterns = function (format)
    local patterns = {}
    for _, form in ipairs(plural_forms(format)) do
        local parts, order, gaps = {}, {}, {}
        local head, tail
        local text_length = 0
        local position = 1
        local is_after_value, is_side_by_side = false, false
        -- Each step takes the text up to the next conversion, escaped to match itself, then the conversion's capture.
        -- "Durability %d / %d": "Durability ", "(%-?%d+)", " / ", "(%-?%d+)", then the empty text after the last value
        while true do
            local from, to, spec, kind = string_find(form, utils.FORMAT_CONVERSION, position)
            local text = form:sub(position, from and from - 1)
            text_length = text_length + #text
            parts[#parts + 1] = (string_gsub(text, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
            if not from then
                tail = text
                break
            end

            if kind == "%" then
                -- "%%" is a percent sign of the text, no value
                parts[#parts + 1] = "%%"
                text_length = text_length + 1
                is_after_value = false
            else
                head = head or form:sub(1, from - 1)
                parts[#parts + 1] = value_capture(kind)
                if is_after_value then
                    gaps[#order] = text
                end
                -- "%2$s" names its argument, a plain conversion takes the next one
                local index = spec:match("^(%d+)%$")
                order[#order + 1] = index and tonumber(index) or #order + 1
                is_side_by_side = is_side_by_side or is_after_value and not string_find(text, "[^ ]")
                is_after_value = true
            end
            position = to + 1
        end

        if #order > 0 then
            patterns[#patterns + 1] = {
                pattern = "^" .. table_concat(parts) .. "$", order = order, head = head, tail = tail, text_length = text_length,
                is_side_by_side = is_side_by_side, gaps = gaps,
            }
        end
    end
    return patterns
end
