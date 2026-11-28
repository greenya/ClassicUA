import math
import re
from pathlib import Path
from xml.etree import ElementTree

known_expansions = ('classic', 'sod', 'forever', 'tbc', 'wrath', 'cata', 'mists')
known_expansions_inclusion = {
    # this should match expansion TOC files
    'classic'   : ('classic',),
    'sod'       : ('classic', 'sod'),
    'forever'   : ('classic', 'sod', 'forever'),
    'tbc'       : ('classic', 'tbc'),
    'wrath'     : ('classic', 'tbc', 'wrath'),
    'cata'      : ('classic', 'tbc', 'wrath', 'cata'),
    'mists'     : ('classic', 'tbc', 'wrath', 'cata', 'mists'),
}
known_sides = ('alliance', 'horde', 'both')

is_str_and_has_only_ascii_chars =\
    lambda s: isinstance(s, str) and s == s.encode(encoding='utf-8').decode('ascii', errors='ignore')

def get_quest_filename(quest_id, quest_title):
    valid_chars = frozenset('-.() abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789')
    return ''.join(c for c in quest_title if c in valid_chars) + '_' + str(quest_id)

def get_clean_text(text):
    '''
    Cleans up given text.

    Examples:
    ```
    * 'ab c' -> (no changes)
    * '\\nabc' -> (no changes)
    * 'abc\\n\\n\\nabc' -> (no changes)
    * ' ' -> ''
    * ' abc ' -> ' abc'
    * 'abc\\n' -> 'abc'
    * 'abc \\n abc' -> 'abc\\n abc'
    * 'ab\u2019c' -> "ab'c"
    * 'a \u201Dbc\u201D' -> 'a "bc"'
    * 'ab \u2013 c' -> 'ab \u2014 c'
    ```
    '''

    lines = text.split('\n')

    last_non_empty_line_idx = -1
    for i in range(len(lines)):
        lines[i] = lines[i]\
            .rstrip()\
            .replace('\u2019', "'")\
            .replace('\u201D', '"')\
            .replace('\u2013', '\u2014')

        if lines[i]:
            last_non_empty_line_idx = i

    return '\n'.join(lines[:last_non_empty_line_idx + 1]) if last_non_empty_line_idx >= 0 else ''

inline_code_pattern = re.compile(r'\{[^{}]+\}')
known_inline_code_pattern = re.compile(
    r"^\{(ім'я|Ім'я|ІМ'Я)(:[нрдзомк])?\}$"
    r"|^\{(раса|Раса|РАСА|клас|Клас|КЛАС)(:м?[нрдзомк])?\}$"
    r"|^\{стать:[^:]*:[^:]*\}$"
)
optional_block_pattern = re.compile(r'\[[^\]]*#[^\]]*\]')

# chat text may also name its target: {ціль:к}
known_chat_inline_code_pattern = re.compile(r"^\{(ціль|Ціль|ЦІЛЬ)(:[нрдзомк])?\}$")

def get_inline_code_issues(text, is_chat=False) -> list:
    # removing number templates {1} from optional blocks, so they won't trigger issues
    text = optional_block_pattern.sub(lambda m: re.sub(r'\{\d+\}', '', m.group(0)), text)

    return [
        f'unknown code {code}'
        for code in inline_code_pattern.findall(text)
        if not known_inline_code_pattern.match(code) and not (is_chat and known_chat_inline_code_pattern.match(code))
    ]

def drop_ai_strings_with_code_issues(strings, issues, where, is_chat=False):
    kept = []
    for string in strings:
        code_issues = get_inline_code_issues(string['uk'], is_chat)
        issues.extend(f'[!] {where}: {issue}, the AI text is left out' for issue in code_issues)
        if not code_issues:
            kept.append(string)
    return kept

def get_strings_map_from_xml_file(filename) -> map | list:
    result, issues = {}, []

    for s in ElementTree.parse(filename).getroot().findall('./string'):
        if not s.text: continue

        name = s.attrib["name"]
        text = s.text

        if not name:
            issues.append(f'[!] {filename} has string without name. Each string must have unique name within the file. String text: "{text}". The string is skipped.')
            continue

        if name in result:
            issues.append(f'[!] {filename} has string with duplicated name ("{name}"). This new string is skipped.')

        result[name] = get_clean_text(s.text)

    return result, issues

def build_strings_list(en_strings_map: map, uk_strings_map: list, hash_func: callable = None, code_func: callable = None) -> list | list:
    result, issues = [], []
    all_en_hashes, all_en_codes = [], []

    for name in uk_strings_map:
        if name not in en_strings_map:
            issues.append(f'[!] String name "{name}" is found in UK strings, but not found in EN strings. This string is skipped.')
            continue

        uk = uk_strings_map[name]
        en = en_strings_map[name]

        if uk == en:
            continue

        en_hash = hash_func(en) if hash_func else None
        en_code = None
        if code_func:
            en_code, en_code_error = code_func(en)
            issues += [en_code_error] if en_code_error is not None else []

        if en_hash in all_en_hashes:
            issues.append(f'[!] Text hash {en_hash} collision -- new data skipped: "{en}", "{uk}"')
            continue

        if en_code in all_en_codes:
            issues.append(f'[!] Text code "{en_code}" collision -- new data skipped: "{en}", "{uk}"')
            continue

        result.append({
            'en'        : en,
            'uk'        : uk,
            'en_hash'   : en_hash,
            'en_code'   : en_code,
        })

    return result, issues

def keep_dynamic_text_codes(strings):
    for string in strings:
        # gender pair is dynamic even if its words give same letters: <laddie/lassie> -> "le", no dot
        if '.' not in string['en_code'] and not re.search(r'<[^<>]*/[^<>]*>', string['en']):
            # remove en_code if translation doesn't have dynamic codes
            string['en_code'] = None
        else:
            # limit en_code length to MAX_TEXT_CODE_LENGTH
            string['en_code'] = string['en_code'][:MAX_TEXT_CODE_LENGTH]

def build_ai_strings_list(texts: list, approved_strings: list) -> list | list:
    en_strings_map = { f'AI_{i}': get_clean_text(en) for i, (en, _) in enumerate(texts) }
    uk_strings_map = { f'AI_{i}': get_clean_text(uk) for i, (_, uk) in enumerate(texts) }
    strings, issues = build_strings_list(en_strings_map, uk_strings_map, get_text_hash, get_text_code)

    approved_hashes = { s['en_hash'] for s in approved_strings }
    strings = [ s for s in strings if s['en_hash'] not in approved_hashes ]
    keep_dynamic_text_codes(strings)
    return strings, issues

def write_xml_quest_file(filename, title, objective, description, progress, completion):
    with open(filename, mode='w', encoding='utf-8', newline='\n') as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n')
        f.write('<resources>\n')
        f.write(f'<string name="TITLE"><![CDATA[{title}]]></string>\n')
        if objective:
            f.write(f'<string name="OBJECTIVE"><![CDATA[{objective}]]></string>\n')
        if description:
            f.write(f'<string name="DESCRIPTION"><![CDATA[{description}]]></string>\n')
        if progress:
            f.write(f'<string name="PROGRESS"><![CDATA[{progress}]]></string>\n')
        if completion:
            f.write(f'<string name="COMPLETION"><![CDATA[{completion}]]></string>\n')
        f.write('</resources>\n')

def write_lua_autogenerated_file_comment(f):
    f.write('-- -------------------------------- --\n')
    f.write('-- AUTOGENERATED FILE. DO NOT EDIT. --\n')
    f.write('-- -------------------------------- --\n\n')

def write_lua_assign_or_copy_table_code(f, var):
    f.write(f'if addonTable.{var} then\n')
    f.write(f'    for k, v in pairs({var}) do addonTable.{var}[k] = v end\n')
    f.write('else\n')
    f.write(f'    addonTable.{var} = {var}\n')
    f.write('end\n')

def write_lua_assign_or_merge_table_one_level_code(f, var):
    f.write(f'if addonTable.{var} then\n')
    f.write(f'    for k, v in pairs({var}) do\n')
    f.write(f'        if type(addonTable.{var}[k]) == "table" and type(v) == "table" then\n')
    f.write(f'            for vk, vv in pairs(v) do\n')
    f.write(f'                if type(vv) == "table" and type(addonTable.{var}[k][vk]) == "table" then\n')
    f.write(f'                    -- a block\'s "!code" adds to the earlier expansion\'s codes, not replaces them\n')
    f.write(f'                    for ck, cv in pairs(vv) do\n')
    f.write(f'                        addonTable.{var}[k][vk][ck] = cv\n')
    f.write(f'                    end\n')
    f.write(f'                else\n')
    f.write(f'                    addonTable.{var}[k][vk] = vv\n')
    f.write(f'                end\n')
    f.write(f'            end\n')
    f.write(f'        else\n')
    f.write(f'            addonTable.{var}[k] = v\n')
    f.write(f'        end\n')
    f.write(f'    end\n')
    f.write('else\n')
    f.write(f'    addonTable.{var} = {var}\n')
    f.write('end\n')

def write_lua_quest_file(path, filename, var, quests):
    Path(path).mkdir(parents=True, exist_ok=True)
    with open(f'{path}/{filename}.lua', mode='w', encoding='utf-8', newline='\n') as f:
        write_lua_autogenerated_file_comment(f)
        f.write('local _, addonTable = ...\n\n')
        f.write('local ' + var + ' = { -- [id] = { title, description, objective, progress, completion, tasks = { [objective line] = text }, ai = true if AI translated a text }\n')

        for q in quests:
            id, en, ai, title, objective, description, progress, completion, tasks = q.values()

            title = f'[===[{title}]===]'
            objective = f'[===[{objective}]===]' if objective else 'nil'
            description = f'[===[{description}]===]' if description else 'nil'
            progress = f'[===[{progress}]===]' if progress else 'nil'
            completion = f'[===[{completion}]===]' if completion else 'nil'

            f.write(f'[{id}] = ' + '{ en="' + en.replace('"', r'\"') + '",' + (' ai=true,' if ai else '') + '\n')
            f.write(f'{title},\n')
            f.write(f'{description},\n')
            f.write(f'{objective},\n')
            f.write(f'{progress},\n')
            f.write(f'{completion},\n')
            tasks = ['["' + task_en.replace('\\', '\\\\').replace('"', r'\"') + f'"] = [===[{task}]===]'
                     for task_en, task in tasks.items()]
            if len(tasks) == 1:
                f.write(f'tasks = {{ {tasks[0]} }},\n')
            elif tasks:
                f.write('tasks = {\n' + ''.join(f'{task},\n' for task in tasks) + '},\n')
            f.write('},\n')

        f.write('}\n\n')
        write_lua_assign_or_copy_table_code(f, var)

ai_table_comment = 'the same for the texts AI has translated, not approved yet'

def write_lua_item_text_file(path, filename, item_texts, item_texts_ai):
    Path(path).mkdir(parents=True, exist_ok=True)
    with open(f'{path}/{filename}.lua', mode='w', encoding='utf-8', newline='\n') as f:
        write_lua_autogenerated_file_comment(f)
        f.write('local _, addonTable = ...\n\n')

        for var, rows, comment in (
            ('item_text', item_texts, '[id] = { page1, page2 (optional), page3 (optional), ... }'),
            ('item_text_ai', item_texts_ai, ai_table_comment),
        ):
            if var == 'item_text_ai':
                f.write('\n')
            f.write(f'local {var} = {{ -- {comment}\n')

            for id in rows:
                pages, hint = rows[id]

                f.write(f'[{id}] = ' + '{' + f' -- {hint}\n')
                for page in pages:
                    f.write(f'[===[{page}]===],\n')
                f.write('},\n')

            f.write('}\n\n')
            write_lua_assign_or_copy_table_code(f, var)

def write_lua_object_text_file(path, filename, objects, objects_ai):
    Path(path).mkdir(parents=True, exist_ok=True)
    with open(f'{path}/{filename}.lua', mode='w', encoding='utf-8', newline='\n') as f:
        write_lua_autogenerated_file_comment(f)
        f.write('local _, addonTable = ...\n\n')

        def write_pages(pages):
            for page in pages:
                if isinstance(page, str):
                    f.write(f'[===[{page}]===],\n')
                else:
                    f.write('{\n' + ''.join(f'[{h}]=[===[{text}]===],\n' for h, text in page.items()) + '},\n')

        for var, rows, comment in (
            ('object_text', objects, '[name] = { page1, page2 (optional), ... }, a page the game shows one text or another'
                ' in being { [hash of the english]=text, ... }, or a list of namesakes { { pages..., h1=hash of the'
                ' english page 1 }, ... }'),
            ('object_text_ai', objects_ai, ai_table_comment),
        ):
            if var == 'object_text_ai':
                f.write('\n')
            f.write(f'local {var} = {{ -- {comment}\n')

            for name in rows:
                entry = rows[name]
                key = '"' + name.replace('\\', '\\\\').replace('"', '\\"') + '"'

                if isinstance(entry, list):
                    f.write(f'[{key}] = ' + '{ -- namesakes, told apart by the first page\n')
                    for pages, hint, h1 in entry:
                        f.write('{' + f' -- {hint}\n')
                        write_pages(pages)
                        f.write(f'h1={h1} ' + '},\n')
                    f.write('},\n')
                else:
                    pages, hint = entry
                    f.write(f'[{key}] = ' + '{' + f' -- {hint}\n')
                    write_pages(pages)
                    f.write('},\n')

            f.write('}\n\n')
            write_lua_assign_or_copy_table_code(f, var)

def write_lua_npc_file(path, filename, npcs):
    Path(path).mkdir(parents=True, exist_ok=True)
    with open(f'{path}/{filename}.lua', mode='w', encoding='utf-8', newline='\n') as f:
        write_lua_autogenerated_file_comment(f)
        f.write('local _, addonTable = ...\n\n')
        f.write('local npc = { -- [id] = { title, description (optional), feminine=title and feminine_tag=description'
            + ' of a female model (optional) }\n')

        for id in npcs:
            npc, hint = npcs[id]
            f.write('[' + str(id) + '] = { "' + npc.name.replace('"', r'\"') + '"')

            if npc.desc:
                f.write(', "' + npc.desc.replace('"', r'\"') + '"')

            if npc.name_en:
                f.write(', en="' + npc.name_en.replace('"', r'\"') + '"')

            if npc.name_feminine:
                f.write(', feminine="' + npc.name_feminine.replace('"', r'\"') + '"')

            if npc.desc_feminine:
                f.write(', feminine_tag="' + npc.desc_feminine.replace('"', r'\"') + '"')

            f.write(' },' + f' -- {hint}\n')

        f.write('}\n\n')
        write_lua_assign_or_copy_table_code(f, 'npc')

def write_lua_zone_file(path, filename, zones):
    Path(path).mkdir(parents=True, exist_ok=True)
    with open(f'{path}/{filename}.lua', mode='w', encoding='utf-8', newline='\n') as f:
        write_lua_autogenerated_file_comment(f)
        f.write('local _, addonTable = ...\n\n')
        f.write('addonTable.zone = { -- [key] = text\n')

        for key in zones:
            value = zones[key]
            f.write('["' + key.replace('"', r'\"') + '"] = ' + '"' + value.replace('"', r'\"') + '",\n')

        f.write('}\n')

def write_lua_talent_tree_file(path, filename, talents):
    Path(path).mkdir(parents=True, exist_ok=True)
    with open(f'{path}/{filename}.lua', mode='w', encoding='utf-8', newline='\n') as f:
        write_lua_autogenerated_file_comment(f)
        f.write('local _, addonTable = ...\n\n')
        f.write('addonTable.talent_tree = { -- [talent id] = { spell id of rank 1, rank 2, ... }\n')

        group = None
        for t in talents:
            if (t['class'], t['tab']) != group:
                group = (t['class'], t['tab'])
                f.write(f'\n-- {t["class"]}: {t["tab"]}\n')

            f.write(f'[{t["id"]}] = ' + '{ ' + ', '.join(str(r) for r in t['ranks']) + ' },\n')

        f.write('}\n')

def write_lua_misc_file(path, filename, misc):
    Path(path).mkdir(parents=True, exist_ok=True)
    with open(f'{path}/{filename}.lua', mode='w', encoding='utf-8', newline='\n') as f:
        write_lua_autogenerated_file_comment(f)
        f.write('local _, addonTable = ...\n\n')
        f.write('addonTable.misc = { -- [key] = text\n')

        for key in misc:
            value = misc[key]
            f.write('["' + key.replace('"', r'\"') + '"] = ' + '"' + value.replace('"', r'\"') + '",\n')

        f.write('}\n')

def write_lua_glossary_file(path, filename, glossary):
    Path(path).mkdir(parents=True, exist_ok=True)
    with open(f'{path}/{filename}.lua', mode='w', encoding='utf-8', newline='\n') as f:
        write_lua_autogenerated_file_comment(f)
        f.write('local _, addonTable = ...\n\n')
        f.write('addonTable.glossary = { -- [key] = text\n')

        for key in glossary:
            value = glossary[key]
            f.write('["' + key.replace('"', r'\"') + '"] = ' + '"' + value.replace('"', r'\"') + '",\n')

        f.write('}\n')

def write_lua_gossip_file(path, filename, gossip, gossip_ai):
    Path(path).mkdir(parents=True, exist_ok=True)
    with open(f'{path}/{filename}.lua', mode='w', encoding='utf-8', newline='\n') as f:
        write_lua_autogenerated_file_comment(f)
        f.write('local _, addonTable = ...\n\n')
        write_lua_gossip_table(f, 'gossip', gossip,
            '[npc_id] = { [hash]=translation, ..., [!code]={...} (optional) }, ... }')
        f.write('\n')
        write_lua_gossip_table(f, 'gossip_ai', gossip_ai,
            ai_table_comment + ', an object\'s own under ["o<id>"]')

def write_lua_gossip_table(f, var, gossip, comment):
    f.write(f'local {var} = {{ -- {comment}\n')

    for npc_id in gossip:
        npc_name = gossip[npc_id]['name']
        npc_strings = gossip[npc_id]['strings']

        key = npc_id if npc_id.isdigit() else f'"{npc_id}"'
        f.write(f'[{key}] = ' + '{' + (f' -- {npc_name}' if npc_name else '') + '\n')

        has_en_codes = False

        for string in npc_strings:
            en = string['en']
            uk = string['uk']
            en_hash = string['en_hash']
            en_code = string['en_code']

            if en_code:
                has_en_codes = True

            for s in en.split('\n'):
                f.write(f'--{' ' + s if s else ''}\n')

            f.write(f'[{en_hash}] = [===[{uk}]===],\n')

        if has_en_codes:
            f.write('["!code"] = {\n')

            for string in npc_strings:
                en_hash = string['en_hash']
                en_code = string['en_code']
                if en_code:
                    f.write(f'["{en_code}"] = {en_hash},\n')

            f.write('},\n')

        f.write('},\n')

    f.write('}\n\n')
    write_lua_assign_or_merge_table_one_level_code(f, var)

def write_lua_chat_file(path, filename, chats, chats_ai):
    Path(path).mkdir(parents=True, exist_ok=True)
    with open(f'{path}/{filename}.lua', mode='w', encoding='utf-8', newline='\n') as f:
        write_lua_autogenerated_file_comment(f)
        f.write('local _, addonTable = ...\n\n')
        write_lua_chat_table(f, 'chat', chats,
            '[npc_name_en] = { [1] = npc_name_uk (optional), [hash]=translation, ..., [!code]={ [code]=hash, ...} (optional) }')
        f.write('\n')
        write_lua_chat_table(f, 'chat_ai', chats_ai, ai_table_comment)

def write_lua_chat_table(f, var, chats, comment):
    f.write(f'local {var} = {{ -- {comment}\n')

    for npc_name in chats:
        npc_name_uk = chats[npc_name]['uk']
        npc_strings = chats[npc_name]['strings']

        if npc_name_uk:
            f.write('["' + npc_name.replace('"', r'\"') + '"] = { "' + npc_name_uk.replace('"', r'\"') + '",\n')
        else:
            f.write('["' + npc_name.replace('"', r'\"') + '"] = {\n')

        has_en_codes = False

        for string in npc_strings:
            text_en = string['en']
            text_uk = string['uk']
            en_hash = string['en_hash']
            en_code = string['en_code']

            if en_code:
                has_en_codes = True

            for s in text_en.split('\n'):
                f.write(f'--{' ' + s if s else ''}\n')

            f.write(f'[{en_hash}] = [===[{text_uk}]===],\n')

        if has_en_codes:
            f.write('["!code"] = {\n')

            for string in npc_strings:
                en_hash = string['en_hash']
                en_code = string['en_code']
                if en_code:
                    f.write(f'["{en_code}"] = {en_hash},\n')

            f.write('},\n')

        f.write('},\n')

    f.write('}\n\n')
    write_lua_assign_or_merge_table_one_level_code(f, var)

# [!] Any changes made to string_hash() func must be kept in sync with Lua impl
def string_hash(text: str) -> int:
    if not text:
        return 0

    counter = 1
    text_len = len(text)
    for i in range(0, text_len, 3):
        counter = math.fmod(counter * 8161, 4294967279) +\
            (ord(text[i]) * 16776193) +\
            ((ord(text[i+1]) if text_len > i+1 else (text_len - (i+1) + 256)) * 8372226) +\
            ((ord(text[i+2]) if text_len > i+2 else (text_len - (i+1) + 256)) * 3932164)

    return int(math.fmod(counter, 4294967291))

# [!] Any changes made to get_text_hash() func must be kept in sync with Lua impl
def get_text_hash(text: str) -> int:
    if not isinstance(text, str):
        return 0
    # any run of spaces, NBSPs and line breaks as one space, like Lua's %s (Python's '\s' matches more)
    text = re.sub(r'[ \t\n\r\f\v\u00A0]+', ' ', text).strip().lower()
    return string_hash(text)

known_gossip_dynamic_seq_with_multiple_words_for_get_text_code = (
    ("night elf", "nightelf"),
    ("blood elf", "bloodelf"),
    ("death knight", "deathknight"),
    ("demon hunter", "demonhunter"),
    ("void elf", "voidelf"),
    ("lightforged draenei", "lightforgeddraenei"),
    ("dark iron dwarf", "darkirondwarf"),
    ("kul tiran", "kultiran"),
    ("highmountain tauren", "highmountaintauren"),
    ("mag'har orc", "magharorc"),
    ("zandalari troll", "zandalaritroll"),
    ("high order skyborne", "highorderskyborne"),
    ("windshaper skyborne", "windshaperskyborne"),
)
MAX_TEXT_CODE_LENGTH = 42

# [!] Any changes made to get_text_code() func must be kept in sync with Lua impl in main.lua
def get_text_code(text) -> (str, str):
    text = text.lower()
    for p in known_gossip_dynamic_seq_with_multiple_words_for_get_text_code:
        text = text.replace(p[0], p[1])
    # double dash stands between two words (warlock--you), hyphen inside one (boss-lady)
    text = re.sub(r'-{2,}', ' ', text)

    # A gender template whose variants are more than one word (<Son/Young lady>) renders to ".-".
    text = re.sub(r'<[^<>]*/[^<>]*>',
                  lambda m: '<multiword>' if ' ' in m.group(0) else m.group(0), text)

    # "{1}" marks a spot where original text has a dynamic number, e.g. ("Number of Necropolises remaining: {1}").
    text = re.sub(r'\{\d+\}', '<number>', text)

    # A template keeps its slash (<his/her>); an ordinary word does not
    words = re.findall(r"""(<[\w\-'/]+>|\w[\w\-']*\w)""", text)  # words of at least 2 word-characters, punctuation allowed inside (boss-lady, ma'am)
    result = list()
    for word in words:
        if len(word) > 0:
            if word.startswith('<') and word.endswith('>'):
                # It should be <class>, <race>, <name>, <target> or gender-specific text (<his/her>)
                template_type = word[1:-1]
                if template_type in ('class', 'race'):
                    result.append('..')
                elif template_type in ('name', 'target', 'rank', 'number', 'multiword'):
                    result.append('.-')
                elif '/' in template_type:  # Gender-specific text
                    male_word, female_word = template_type.split('/')
                    if male_word[0] == female_word[0]:
                        result.append(male_word[0])
                    else:
                        result.append('.')
                    if male_word[-1] == female_word[-1]:
                        result.append(male_word[-1])
                    else:
                        result.append('.')
                else:
                    # tag the game shows as written (<snort>): its words, as the addon reads them
                    for tag_word in re.findall(r"\w[\w\-']*\w", template_type):
                        result += [tag_word[0], tag_word[-1]]
            else:
                word = word.strip("<>")
                result.append(word[0])
                result.append(word[-1])

    return ''.join(result), None
