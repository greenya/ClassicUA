local _, addon_table = ...

local assets            = addon_table.use("assets") ---@class assets_class
local chats             = addon_table.use("chats") ---@class chats_class
local dev_log           = addon_table.use("dev_log") ---@class dev_log_class
local dev_log_ui        = addon_table.use("dev_log_ui") ---@class dev_log_ui_class
local frames            = addon_table.use("frames") ---@class frames_class
local options           = addon_table.use("options") ---@class options_class
local options_ext_ui    = addon_table.use("options_ext_ui") ---@class options_ext_ui_class
local subtitles_ui      = addon_table.use("subtitles_ui") ---@class subtitles_ui_class
local tooltip_core      = addon_table.use("tooltip_core") ---@class tooltip_core_class
local utils             = addon_table.use("utils") ---@class utils_class

local CreateFrame       = _G.CreateFrame
local InCombatLockdown  = _G.InCombatLockdown
local IsBetaBuild       = _G.IsBetaBuild
local UnitName          = _G.UnitName
local math_ceil         = _G.math.ceil

local function register_static_popup_dialogs()
    StaticPopupDialogs.CLASSICUA_CONFIRM_DEV_LOG_RESET = {
        text        = "Дійсно очистити всі накопичені дані?",
        button1     = "Так",
        button2     = "Ні",
        OnAccept    = function ()
            dev_log.reset()
            options_ext_ui.refresh()
        end,
        timeout     = 0,
        whileDead   = true,
        hideOnEscape= true
    }

    StaticPopupDialogs.CLASSICUA_CONFIRM_RELOAD_UI = {
        text        = "Дійсно перезавантажити інтерфейс гри?",
        button1     = "Так",
        button2     = "Ні",
        OnAccept    = _G.ReloadUI,
        timeout     = 0,
        whileDead   = true,
        hideOnEscape= true
    }

    StaticPopupDialogs.CLASSICUA_CONFIRM_CHARACTER_RESET = {
        text        = "Дійсно скинути налаштування цього персонажа?",
        button1     = "Так",
        button2     = "Ні",
        OnAccept    = options_ext_ui.reset_character_options,
        timeout     = 0,
        whileDead   = true,
        hideOnEscape= true
    }

    StaticPopupDialogs.CLASSICUA_CONFIRM_SETTINGS_RESET = {
        text        = "Дійсно скинути всі налаштування за замовчуванням?",
        button1     = "Так",
        button2     = "Ні",
        OnAccept    = options_ext_ui.reset_options,
        timeout     = 0,
        whileDead   = true,
        hideOnEscape= true
    }
end

local fonts = {
    page_title      = GameFontNormalLarge,
    page_desc       = GameFontHighlight,
    group           = GameFontNormal,
    content         = GameFontHighlight,
    master_checkbox = SystemFont_Shadow_Large,
}

local layout = {
    pad_x               = 26,
    pad_y               = -20,
    text_width          = 620,
    list_width          = 648,
    column_width        = 324,
    dropdown_width      = 170,
    indent              = 24,
    group_height        = 26,
    group_gap           = 8,
    checkbox_height     = 24,
    dropdown_height     = 32,
}

-- Rows are rendered top to bottom; a row is a group header ({ group=... }), a checkbox
-- ({ key=... }), a dropdown ({ dropdown=... }) or { column_break=true }, which continues
-- the list in the next column.
-- "option_key" names the field in options.account the row reads and writes.
-- "parent_key" dims the row while the named checkbox is unchecked.
-- "reload" marks switches which are only applied on interface reload, because the module
-- they belong to overwrites game data once, at load time.

local TOOLTIP_STYLES_HELP = "\n\nЗаміна — замість оригіналу. Оригінал видно, поки затиснуто клавішу, вибрану в «Оригінал»."
    .. "\nДоповнення — окремим блоком під оригіналом."

local option_rows = {
    { group = "Шрифти" },
    {
        key         = "font",
        option_key  = "override_system_fonts",
        name        = "Заміняти стандартні шрифти",
        reload      = true,
        tooltip     = "Заміняти стандартні шрифти на аналогічні з українськими літерами."
            .. "\n\nРекомендовано вимкнути при використанні іншого аддону для заміни шрифтів."
    },

    { group = "Інтерфейс гри" },
    {
        key         = "string",
        option_key  = "translate_string",
        name        = "Стандартні рядки інтерфейсу",
        reload      = true,
        tooltip     = "Написи самої гри: комірки спорядження, заголовки вікон, системні повідомлення."
            .. "\n\nРекомендовано вимкнути, якщо переклад цих рядків заважає іншим аддонам."
    },
    {
        key         = "zone",
        option_key  = "translate_zone",
        name        = "Назви локацій",
        -- the minimap keeps the old name until the player changes zone, so nudge it
        on_changed  = function () MinimapZoneText:SetText(GetMinimapZoneText()) end,
        tooltip     = "Назви локацій на мапі, мінімапі, підказках, точках польоту."
    },

    { group = "Сюжетні тексти" },
    {
        key         = "quest",
        option_key  = "translate_quest",
        name        = "Завдання",
        tooltip     = "Тексти завдань, а також журнал і відстежувач завдань."
            .. "\n\nПеремикач у вікні завдання має аналогічний ефект."
    },
    {
        key         = "item_text",
        option_key  = "translate_book",
        name        = "Книжки",
        tooltip     = "Тексти предметів та об'єктів, які можна відкрити для прочитання (книги, таблички, записки)."
            .. "\n\nПеремикач у вікні книги має аналогічний ефект."
    },
    {
        key         = "gossip",
        option_key  = "translate_gossip",
        name        = "Плітки",
        tooltip     = "Репліки у вікні розмови з персонажами та варіанти відповідей."
            .. "\n\nПеремикач у вікні розмови має аналогічний ефект."
    },
    {
        key         = "chat",
        option_key  = "translate_chat",
        name        = "Чат",
        reload      = false,
        tooltip     = "Фрази персонажів у світі: розмова, вигуки, шепіт, емоції."
    },
    {
        dropdown    = "chat_style",
        option_key  = "chat_style",
        parent_key  = "chat",
        label       = "Стиль",
        values      = chats.styles,
        tooltip     = "Як відображати переклад у чаті."
            .. "\n\nЗаміна — замість оригіналу, як звичайне повідомлення."
            .. "\nДоповнення — окремим рядком після оригіналу."
    },
    {
        key         = "chat_bubble",
        option_key  = "translate_chat_bubble",
        parent_key  = "chat",
        sub         = true,
        name        = "Бульбашки",
        tooltip     = "Текст у бульбашках над персонажами."
    },
    {
        key         = "subtitle",
        option_key  = "translate_subtitles",
        name        = "Субтитри",
        tooltip     = "Субтитри відеороликів і кат-сцен, зокрема вступних роликів рас."
            .. "\n\nВідображаються, якщо субтитри увімкнено в налаштуваннях гри.",
        play_button = {
            tooltip     = "Переглянути відеоролики гри з субтитрами.",
            on_click    = function (self) subtitles_ui.toggle(self) end,
        },
    },
    {
        key         = "ai",
        option_key  = "translate_ai",
        name        = "Переклади ШІ",
        reload      = true,
        tooltip     = "Тексти, які переклав штучний інтелект і ще не вичитали перекладачі: завдання, плітки, книги"
            .. " й репліки в чаті. Їх позначає піктограма робота: перед назвою завдання, на перемикачі мови у вікні"
            .. " розмови чи книги, на початку рядка в чаті."
            .. "\n\nВимкніть, щоб бачити замість них оригінал."
    },

    { column_break = true },

    { group = "Назви та підказки" },
    {
        dropdown    = "tooltip_original_key",
        option_key  = "tooltip_original_key",
        label       = "Оригінал",
        values      = tooltip_core.original_keys,
        tooltip     = "Клавіша, при натисненні якої підказка показує оригінальний текст (у стилі «Заміна»)."
    },
    {
        key         = "item",
        option_key  = "translate_item",
        name        = "Предмети",
        tooltip     = "Назви та описи предметів у підказках."
    },
    {
        dropdown    = "tooltip_style_item",
        option_key  = "tooltip_style_item",
        parent_key  = "item",
        label       = "Стиль",
        values      = tooltip_core.styles,
        tooltip     = "Стиль відображення перекладу в підказках предметів." .. TOOLTIP_STYLES_HELP
    },
    {
        key         = "quest_item",
        option_key  = "translate_quest_item",
        parent_key  = "item",
        sub         = true,
        name        = "У вікнах завдань",
        tooltip     = "Назви нагород і потрібних предметів у вікнах завдань та в журналі."
    },
    {
        key         = "spell",
        option_key  = "translate_spell",
        name        = "Закляття й таланти",
        tooltip     = "Назви та описи заклять, здібностей і талантів."
    },
    {
        dropdown    = "tooltip_style_spell",
        option_key  = "tooltip_style_spell",
        parent_key  = "spell",
        label       = "Стиль",
        values      = tooltip_core.styles,
        tooltip     = "Стиль відображення перекладу в підказках заклять, аур і талантів." .. TOOLTIP_STYLES_HELP
    },
    {
        key         = "npc",
        option_key  = "translate_npc",
        name        = "Персонажі",
        tooltip     = "Імена та теги персонажів."
    },
    {
        key         = "npc_nameplate",
        option_key  = "translate_nameplates",
        parent_key  = "npc",
        sub         = true,
        name        = "Плаваючі фрейми",
        tooltip     = "Імена над головами персонажів."
            .. "\n\nНаявні на екрані фрейми оновляться при наведенні або повторному відображенні."
    },
    {
        key         = "npc_tooltip",
        option_key  = "translate_npc_tooltip",
        parent_key  = "npc",
        sub         = true,
        name        = "Підказки",
        tooltip     = "Ім'я, тег і рівень у підказці."
    },
    {
        dropdown    = "tooltip_style_npc",
        option_key  = "tooltip_style_npc",
        parent_key  = "npc_tooltip",
        sub         = true,
        label       = "Стиль",
        values      = tooltip_core.styles,
        tooltip     = "Стиль відображення перекладу в підказках персонажів." .. TOOLTIP_STYLES_HELP
    },
    {
        key         = "npc_target_frame",
        option_key  = "translate_npc_target_frame",
        parent_key  = "npc",
        sub         = true,
        name        = "Фрейм цілі",
        tooltip     = "Ім'я у фреймі цілі."
    },
    {
        key         = "other_tooltip",
        option_key  = "translate_other_tooltips",
        name        = "Решта підказок",
        tooltip     = "Переклад будь-яких розпізнаних написів на підказках: об'єктів, локацій, вказівників тощо."
    },
    {
        dropdown    = "tooltip_style_other",
        option_key  = "tooltip_style_other",
        parent_key  = "other_tooltip",
        label       = "Стиль",
        values      = tooltip_core.styles,
        tooltip     = "Стиль відображення перекладу в підказках об'єктів і точок на мінікарті." .. TOOLTIP_STYLES_HELP
    },
}

local rows_by_key = {}
for _, row in ipairs(option_rows) do
    if row.key then
        rows_by_key[row.key] = row
    end
end

-- creates an unparented canvas frame with a title and a description;
-- returns the frame and the y offset right below the description
local function create_page_frame(frame_name, page_title, page_desc)
    local l = layout

    local frame = CreateFrame("Frame", frame_name)
    frame.name = page_title
    -- the settings panel re-anchors the frame to fill its canvas, but an explicit size
    -- is needed here so text measuring below works before the frame is ever shown
    frame:SetSize(700, 600)

    local title = frame:CreateFontString("$parent.Title")
    title:SetPoint("TOPLEFT", l.pad_x, l.pad_y)
    title:SetFontObject(fonts.page_title)
    title:SetText(page_title)

    local y = l.pad_y - title:GetHeight() - 8

    local desc = frame:CreateFontString("$parent.Desc")
    desc:SetPoint("TOPLEFT", l.pad_x, y)
    desc:SetWidth(l.text_width)
    desc:SetJustifyH("LEFT")
    desc:SetFontObject(fonts.page_desc)
    desc:SetText(page_desc)

    y = y - desc:GetHeight() - 14

    frame:Hide()

    return frame, y
end

-- a scrollable list area filling the page
local function create_scroll_area(frame, top_y)
    local l = layout

    local scroll = CreateFrame("ScrollFrame", "$parent.Scroll", frame)
    scroll:SetPoint("TOPLEFT", l.pad_x, top_y)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(l.pad_x + 20), 20)

    local content = CreateFrame("Frame", "$parent.Content", scroll)
    content:SetSize(l.list_width, 10)
    scroll:SetScrollChild(content)

    local scrollbar = CreateFrame("Slider", "$parent.ScrollBar", scroll, "UIPanelScrollBarTemplate")
    scrollbar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 6, -16)
    scrollbar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 6, 16)
    scrollbar:SetWidth(16)
    scrollbar:SetValueStep(20)
    scrollbar.scrollStep = 60
    scrollbar:SetValue(0)
    scrollbar:SetScript("OnValueChanged", function (self, value)
        scroll:SetVerticalScroll(value)
    end)

    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function (self, delta)
        scrollbar:SetValue(scrollbar:GetValue() - delta * scrollbar.scrollStep)
    end)

    -- the canvas is resized by the settings panel, so the range is recalculated on the fly
    scroll.update_range = function ()
        local range = content:GetHeight() - scroll:GetHeight()
        if range < 0 then
            range = 0
        end
        scrollbar:SetMinMaxValues(0, range)
        if scrollbar:GetValue() > range then
            scrollbar:SetValue(range)
        end
        scrollbar:SetShown(range > 0)
    end
    scroll:SetScript("OnSizeChanged", scroll.update_range)

    return scroll, content
end

local function dropdown_selected(row)
    return options.account[row.option_key]
end

local function set_dropdown_selected(row, key)
    options.account[row.option_key] = key
end

local function checkbox_text(row)
    return row.reload and (row.name .. " |cff808080(/reload)|r") or row.name
end

local function checkbox_checked(row)
    return options.account[row.option_key]
end

local reload_pages = {}
local needs_reload = false

local function update_reload_button()
    for _, frame in ipairs(reload_pages) do
        if needs_reload then
            frame.reload_button:LockHighlight()
            frame.reload_warning:Show()
        else
            frame.reload_button:UnlockHighlight()
            frame.reload_warning:Hide()
        end
    end
end

-- "/reload" on the title line, with the warning and the page' own reset button to its left
local function create_reload_button(frame, reset_button, tooltip_text)
    local l = layout

    local reload_button = CreateFrame("Button", "$parent.Reload", frame, "UIPanelButtonTemplate")
    reload_button:SetPoint("TOPRIGHT", -l.pad_x, l.pad_y)
    reload_button:SetSize(92, 24)
    reload_button:SetText("/reload")
    reload_button:SetScript("OnClick", function ()
        StaticPopup_Show("CLASSICUA_CONFIRM_RELOAD_UI")
    end)
    reload_button:SetScript("OnEnter", function (self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(tooltip_text(), nil, nil, nil, nil, true)
    end)
    reload_button:SetScript("OnLeave", function ()
        GameTooltip:Hide()
    end)
    frame.reload_button = reload_button

    reset_button:SetPoint("RIGHT", reload_button, "LEFT", -8, 0)

    local reload_warning = frame:CreateFontString("$parent.Reload_Warning")
    reload_warning:SetPoint("RIGHT", reset_button, "LEFT", -10, 0)
    reload_warning:SetJustifyH("RIGHT")
    reload_warning:SetFontObject(fonts.content)
    reload_warning:SetTextColor(1, 0.7, 0.2)
    reload_warning:SetText("Потрібне перезавантаження")
    reload_warning:Hide()
    frame.reload_warning = reload_warning

    reload_pages[#reload_pages + 1] = frame
end

options_ext_ui.mark_needs_reload = function ()
    needs_reload = true
    update_reload_button()
end

local function set_checkbox_value(row, value)
    local is_changed = checkbox_checked(row) ~= value

    options.account[row.option_key] = value

    if row.on_changed then
        row.on_changed()
    end

    if is_changed and row.reload then
        options_ext_ui.mark_needs_reload()
    end
end

local function on_checkbox_click(self)
    set_checkbox_value(rows_by_key[self.row_key], self:GetChecked())
    self.update_row_states()
end

-- rows nest more than one level deep (npc > tooltips > style), so the whole chain is walked
local function is_parent_chain_checked(parent_key)
    local row = parent_key and rows_by_key[parent_key]
    if not row then
        return true
    end
    return checkbox_checked(row) and is_parent_chain_checked(row.parent_key)
end

local function set_widget_dimmed(widget, dimmed)
    if widget.is_dropdown then
        widget:SetEnabled(not dimmed)
        local c = dimmed and 0.4 or 0.6
        widget.label:SetTextColor(c, c, c)
    elseif dimmed then
        widget:Disable()
        widget.Text:SetTextColor(0.5, 0.5, 0.5)
    else
        widget:Enable()
        widget.Text:SetTextColor(1, 1, 1)
    end
end

local function build_extra_page(frame, y)
    local l = layout

    frame.widgets = {}

    -- reset and reload buttons, sitting on the title line

    local reset_button = CreateFrame("Button", "$parent.Reset", frame, "UIPanelButtonTemplate")
    reset_button:SetSize(92, 24)
    reset_button:SetText("Скинути")
    reset_button:SetScript("OnClick", function ()
        StaticPopup_Show("CLASSICUA_CONFIRM_SETTINGS_RESET")
    end)
    frames.add_tooltip_for_frame(reset_button, "ANCHOR_LEFT",
        "Скинути всі налаштування за замовчуванням."
        .. "\n\nДеякі зміни будуть помітні лише після перезавантаження інтерфейсу гри."
    )

    create_reload_button(frame, reset_button, function ()
        return "Перезавантажити інтерфейс гри."
            .. "\n\nНалаштування з позначкою (/reload) діють лише після перезавантаження."
            .. string.format("\n\nВикористання пам'яті: %.1f Мб", utils.addon_mem_usage() / 1024)
    end)

    local function update_row_states()
        for _, w in pairs(frame.widgets) do
            set_widget_dimmed(w, options.account.disable_all_translation
                or not is_parent_chain_checked(w.parent_key))
        end
    end

    -- master switch

    local master_checkbox = frames.create_checkbox_frame(
        frame, "TOPLEFT", l.pad_x, y,
        "Вимкнути переклад",
        options.account.disable_all_translation,
        "Тимчасово вимкнути весь переклад."
            .. "\n\nДеякі зміни будуть помітні лише після перезавантаження.",
        function (self)
            options.account.disable_all_translation = self:GetChecked()
            update_row_states()
            -- fonts and the game' own strings are applied once, at load
            options_ext_ui.mark_needs_reload()
        end
    )
    master_checkbox:SetSize(28, 28)
    master_checkbox.Text:SetFontObject(fonts.master_checkbox)
    frame.master_checkbox = master_checkbox

    y = y - 32

    local separator = frame:CreateTexture(nil, "BACKGROUND")
    separator:SetPoint("TOPLEFT", l.pad_x, y)
    separator:SetSize(l.text_width, 2)
    separator:SetColorTexture(1, 1, 1, 0.15)

    y = y - 10

    -- scrollable option list

    local scroll, content = create_scroll_area(frame, y)

    local column_x, row_y, lowest_y = 0, 0, 0

    for _, row in ipairs(option_rows) do
        if row.column_break then
            if row_y < lowest_y then
                lowest_y = row_y
            end
            column_x, row_y = column_x + l.column_width, 0
        elseif row.group then
            -- breathing room above every group but the first one in its column
            if row_y < 0 then
                row_y = row_y - l.group_gap
            end

            local group_label = content:CreateFontString()
            group_label:SetPoint("TOPLEFT", column_x, row_y - 6)
            group_label:SetFontObject(fonts.group)
            group_label:SetText(row.group)

            row_y = row_y - l.group_height
        elseif row.dropdown then
            -- a dropdown under a sub option is indented one level deeper than one under a group
            local label_x = column_x + (row.sub and 2 * l.indent or l.indent) + 4

            local label = content:CreateFontString()
            label:SetPoint("TOPLEFT", label_x, row_y - 8)
            label:SetFontObject(fonts.content)
            label:SetTextColor(0.6, 0.6, 0.6)
            label:SetText(row.label)

            local dropdown_x = label_x + label:GetStringWidth() + 10

            local dropdown = frames.create_dropdown_frame(
                content, "ClassicUA_Options_Extra_" .. row.dropdown .. "_Dropdown",
                "TOPLEFT", dropdown_x, row_y,
                l.dropdown_width,
                row.values, dropdown_selected(row),
                row.tooltip,
                function (self, key) set_dropdown_selected(row, key) end
            )
            dropdown.is_dropdown = true
            dropdown.label = label
            dropdown.parent_key = row.parent_key
            frame.widgets[row.dropdown] = dropdown

            row_y = row_y - l.dropdown_height
        else
            local checkbox = frames.create_checkbox_frame(
                content, "TOPLEFT", column_x + (row.sub and l.indent or 0), row_y,
                checkbox_text(row),
                checkbox_checked(row),
                row.tooltip,
                on_checkbox_click
            )
            checkbox.row_key = row.key
            checkbox.parent_key = row.parent_key
            checkbox.update_row_states = update_row_states
            frame.widgets[row.key] = checkbox

            if row.play_button then
                local button = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
                button:SetSize(26, 21)
                button:SetPoint("LEFT", checkbox.Text, "RIGHT", 8, 0)
                local icon = button:CreateTexture(nil, "OVERLAY")
                icon:SetSize(10, 10)
                icon:SetPoint("CENTER")
                icon:SetTexture("Interface\\OptionsFrame\\VoiceChat-Play")
                button:SetScript("OnClick", row.play_button.on_click)
                frames.add_tooltip_for_frame(button, "ANCHOR_RIGHT", row.play_button.tooltip)
            end

            row_y = row_y - l.checkbox_height
        end
    end

    if row_y < lowest_y then
        lowest_y = row_y
    end

    content:SetHeight(-lowest_y + 12)
    scroll.update_range()

    -- "OnRefresh" is the Settings api name, "refresh" the legacy InterfaceOptions one
    frame.OnRefresh = function ()
        frame.master_checkbox:SetChecked(options.account.disable_all_translation)
        for _, row in ipairs(option_rows) do
            if row.key then
                frame.widgets[row.key]:SetChecked(checkbox_checked(row))
            elseif row.dropdown then
                local dropdown = frame.widgets[row.dropdown]
                dropdown:set_selected(dropdown_selected(row))
            end
        end
        update_row_states()
        scroll.update_range()
    end
    frame.refresh = frame.OnRefresh

    update_row_states()
end

-- a label with a read only box next to it, so the value can be selected and copied
local function create_copyable_row(frame, y, label_text, value_text, box_width)
    local l = layout
    local label_width = 160

    local label = frame:CreateFontString()
    label:SetPoint("TOPLEFT", l.pad_x, y - 6)
    label:SetWidth(label_width)
    label:SetJustifyH("LEFT")
    label:SetFontObject(fonts.content)
    label:SetText(label_text)

    frames.create_edit_box_frame(frame, "TOPLEFT", l.pad_x + label_width, y, box_width or 340, 28, value_text)

    return y - 30
end

local function build_character_page(frame, y)
    local l = layout

    local name = frame:CreateFontString("$parent.Name")
    name:SetPoint("TOPLEFT", l.pad_x, y)
    name:SetFontObject(fonts.group)
    name:SetText(UnitName("player"))

    local reset_button = CreateFrame("Button", "$parent.Reset", frame, "UIPanelButtonTemplate")
    reset_button:SetSize(92, 24)
    reset_button:SetText("Скинути")
    reset_button:SetScript("OnClick", function ()
        StaticPopup_Show("CLASSICUA_CONFIRM_CHARACTER_RESET")
    end)
    frames.add_tooltip_for_frame(reset_button, "ANCHOR_LEFT",
        "Скинути налаштування цього персонажа за замовчуванням."
    )

    create_reload_button(frame, reset_button, function ()
        return "Перезавантажити інтерфейс гри."
            .. "\n\nВідмінювання застосовується лише після перезавантаження."
    end)

    y = y - 28

    frame.case_edit_boxes = {}

    local cases = {
        { "н", "Називний — (Є) Хто? Що?" },
        { "р", "Родовий — (Немає) Кого? Чого?" },
        { "д", "Давальний — (Даю) Кому? Чому?" },
        { "з", "Знахідний — (Бачу) Кого? Що?" },
        { "о", "Орудний — (Пишаюся) Ким? Чим?" },
        { "м", "Місцевий — (Стою) На кому? На чому?" },
        { "к", "Кличний — (Звертання)" },
    }

    local edit_box_width = 236
    local column_x, row_y = l.pad_x, y
    local prev_edit_box

    for i, c in ipairs(cases) do
        local case_key = c[1]

        local label = frame:CreateFontString()
        label:SetPoint("TOPLEFT", column_x, row_y)
        label:SetFontObject(fonts.content)
        label:SetText(c[2])

        local edit_box = frames.create_edit_box_frame(
            frame, "TOPLEFT", column_x + 6, row_y - 18, edit_box_width, 22,
            options.character.name_cases[case_key],
            function (self)
                options.character.name_cases[self.case_key] = string.trim(self:GetText() or "")
                options_ext_ui.mark_needs_reload()
            end
        )
        edit_box:SetMaxLetters(40)
        edit_box.case_key = case_key

        edit_box:SetScript("OnTabPressed", function (self)
            if self.next_tab_focus then
                self.next_tab_focus:SetFocus()
            end
        end)

        if prev_edit_box then
            prev_edit_box.next_tab_focus = edit_box
        end
        prev_edit_box = edit_box
        frame.case_edit_boxes[case_key] = edit_box

        row_y = row_y - 48
        if i == 4 then
            row_y = y
            column_x = column_x + edit_box_width + 44
        end
    end

    frame.OnRefresh = function ()
        for case_key, edit_box in pairs(frame.case_edit_boxes) do
            edit_box:SetText(options.character.name_cases[case_key] or "")
            edit_box:SetCursorPosition(0)
        end
    end
    frame.refresh = frame.OnRefresh
end

local function build_dev_page(frame, y)
    local l = layout

    -- WoW: Forever has only its beta so far, the folder of the live realms is not known yet
    local game_sub_dir_name =
        utils.is_forever and    "_classic_beta_" or
        utils.is_classic and    "_classic_era_" or
        utils.is_tbc and        "_anniversary_" or
                                "_classic_"

    y = create_copyable_row(frame, y, "Ваш файл з даними:",
        "[тека гри]\\" .. game_sub_dir_name .. "\\WTF\\Account\\[акаунт]\\SavedVariables\\ClassicUA.lua", 460)
    y = create_copyable_row(frame, y, "Наш Discord:", "https://discord.gg/uGG83AaY3k", 460)

    y = y - 8

    frame.dev_mode_checkbox = frames.create_checkbox_frame(
        frame, "TOPLEFT", l.pad_x, y,
        "Режим розробки",
        options.account.dev_mode,
        "Запам'ятовувати відсутні переклади сутностей, які трапляються під час гри."
            .. "\n\nТакож відображає ID у підказках за відсутності перекладу.",
        function (self)
            options.account.dev_mode = self:GetChecked()
            if options.account.dev_mode then
                dev_log.record_unrecorded_errors()
                -- WoW: Forever beta, the welcome invites to dev mode, so it is done with once dev mode is on
                if utils.is_forever then
                    options.account.forever_welcome = false
                end
            end
            frame.OnRefresh()
        end
    )

    y = y - 24

    frame.dev_mode_notify_activity_checkbox = frames.create_checkbox_frame(
        frame, "TOPLEFT", l.pad_x, y,
        "Сповіщення активності",
        options.account.dev_mode_notify_activity,
        "Повідомляти в чат про кожен новий запис.",
        function (self) options.account.dev_mode_notify_activity = self:GetChecked() end
    )

    -- WoW: Forever beta, the welcome at login (see main.lua)
    if utils.is_forever and IsBetaBuild() then
        y = y - 24

        frame.forever_welcome_checkbox = frames.create_checkbox_frame(
            frame, "TOPLEFT", l.pad_x, y,
            "Не нагадувати при вході в гру",
            not options.account.forever_welcome,
            "Не показувати при вході в гру пропозицію збору даних.",
            function (self) options.account.forever_welcome = not self:GetChecked() end
        )
        frame.forever_welcome_checkbox:SetShown(not options.account.dev_mode)
    end

    y = y - 40

    local show_button = CreateFrame("Button", "$parent.Show", frame, "UIPanelButtonTemplate")
    show_button:SetPoint("TOPLEFT", l.pad_x, y)
    show_button:SetSize(140, 26)
    show_button:SetText("Показати дані")
    show_button:SetScript("OnClick", dev_log_ui.open)
    frames.add_tooltip_for_frame(show_button, "ANCHOR_RIGHT",
        "Показати накопичені дані для копіювання з гри."
        .. "\n\nЗа великого обсягу даних може спричинити короткочасне зависання."
    )

    local reset_button = CreateFrame("Button", "$parent.Reset", frame, "UIPanelButtonTemplate")
    reset_button:SetPoint("LEFT", show_button, "RIGHT", 8, 0)
    reset_button:SetSize(110, 26)
    reset_button:SetText("Очистити")
    reset_button:SetScript("OnClick", function ()
        StaticPopup_Show("CLASSICUA_CONFIRM_DEV_LOG_RESET")
    end)
    frames.add_tooltip_for_frame(reset_button, "ANCHOR_RIGHT", "Забути всі накопичені дані.")

    y = y - 42

    -- what has been collected so far, laid out in three columns

    local stats_title = frame:CreateFontString()
    stats_title:SetPoint("TOPLEFT", l.pad_x, y)
    stats_title:SetFontObject(fonts.group)
    stats_title:SetText("Накопичені дані")

    y = y - 24

    local stats = dev_log.get_stats()
    local rows_per_column = math_ceil(#stats / 3)
    frame.stat_values = {}

    for i, stat in ipairs(stats) do
        local column = math_ceil(i / rows_per_column) - 1
        local row = i - column * rows_per_column
        local x = l.pad_x + column * 210
        local row_y = y - (row - 1) * 20

        local name = frame:CreateFontString()
        name:SetPoint("TOPLEFT", x, row_y)
        name:SetFontObject(fonts.content)
        name:SetTextColor(0.6, 0.6, 0.6)
        name:SetText(stat.name)

        local value = frame:CreateFontString()
        value:SetPoint("TOPLEFT", x + 120, row_y)
        value:SetWidth(70)
        value:SetJustifyH("RIGHT")
        value:SetFontObject(fonts.content)
        frame.stat_values[i] = value
    end

    frame.OnRefresh = function ()
        frame.dev_mode_checkbox:SetChecked(options.account.dev_mode)
        frame.dev_mode_notify_activity_checkbox:SetChecked(options.account.dev_mode_notify_activity)
        if frame.forever_welcome_checkbox then
            frame.forever_welcome_checkbox:SetChecked(not options.account.forever_welcome)
            frame.forever_welcome_checkbox:SetShown(not options.account.dev_mode)
        end

        for i, stat in ipairs(dev_log.get_stats()) do
            local value = frame.stat_values[i]
            if value then
                value:SetText(stat.count > 0 and tostring(stat.count) or "|cff808080—|r")
            end
        end
    end
    frame.refresh = frame.OnRefresh
end

local pages = {
    { key = "character", frame_name = "ClassicUA_Options_Character_Frame", title = "Персонаж",
      desc = addon_table.info.player_character_desc, build_func = build_character_page },
    { key = "settings", frame_name = "ClassicUA_Options_Extra_Frame", title = "Налаштування",
      desc = "Тут можна вимкнути окремі частини перекладу.", build_func = build_extra_page },
    { key = "dev", frame_name = "ClassicUA_Options_Dev_Frame", title = "Розробка",
      desc = addon_table.info.dev_mode_desc, build_func = build_dev_page },
}

local function page_by_key(page_key)
    for _, p in ipairs(pages) do
        if p.key == page_key then
            return p
        end
    end
end

options_ext_ui.print_settings_blocked_in_combat = function ()
    DEFAULT_CHAT_FRAME:AddMessage(assets.icon_ua_inline .. " |cffffbb22ClassicUA: налаштування можна відкрити лише поза"
        .. " боєм.|r")
end

options_ext_ui.open = function (page_key)
    if InCombatLockdown() then
        options_ext_ui.print_settings_blocked_in_combat()
        return
    end

    local page = page_by_key(page_key) or page_by_key("settings")

    if page.category_id and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(page.category_id)
    elseif InterfaceAddOnsList_Update and InterfaceOptionsFrame_OpenToCategory then
        InterfaceAddOnsList_Update()
        InterfaceOptionsFrame_OpenToCategory(page.frame)
    else
        dev_log.issue("не визначено способу відкрити вікно додаткових налаштувань аддону")
    end
end

options_ext_ui.refresh = function ()
    for _, page in ipairs(pages) do
        if page.frame and page.frame.OnRefresh then
            page.frame.OnRefresh()
        end
    end
end

-- registers every page as a subcategory of the addon' options category;
-- "parent_category" is nil on clients without the Settings api
options_ext_ui.register_subcategories = function (parent_category, parent_name)
    for _, page in ipairs(pages) do
        if parent_category and Settings and Settings.RegisterCanvasLayoutSubcategory then
            local subcategory = Settings.RegisterCanvasLayoutSubcategory(parent_category, page.frame, page.frame.name)
            page.category_id = subcategory:GetID()
        elseif InterfaceOptions_AddCategory then
            page.frame.parent = parent_name
            InterfaceOptions_AddCategory(page.frame)
        else
            dev_log.issue("не визначено способу додати вікно додаткових налаштувань аддону")
        end
    end
end

options_ext_ui.reset_options = function ()
    options.reset()
    options_ext_ui.mark_needs_reload()
    options_ext_ui.refresh()
end

options_ext_ui.reset_character_options = function ()
    options.reset_character()
    options_ext_ui.mark_needs_reload()
    options_ext_ui.refresh()
end

options_ext_ui.prepare = function ()
    register_static_popup_dialogs()

    -- the settings panel needs the frames of the pages on load, their content is built when a page is first shown
    for _, page in ipairs(pages) do
        local frame, y = create_page_frame(page.frame_name, page.title, page.desc)
        frame:SetScript("OnShow", function ()
            if not frame.is_built then
                frame.is_built = true
                page.build_func(frame, y)
                update_reload_button()
                frame.OnRefresh()
            end
        end)
        page.frame = frame
    end

    -- dev_log.page_link comes back through EventRegistry when clicked, as every "addon" link does
    EventRegistry:RegisterCallback("SetItemRef", function (_, link)
        if link == dev_log.page_link_id then
            options_ext_ui.open("dev")
        end
    end)
end
