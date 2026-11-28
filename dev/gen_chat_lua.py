import sys, os, re
import sqlite3
import utils

def resolve_npc_name_pair(npc_exp: str, npc_id: int, db_npcs: dict) -> tuple:
    # the name of chat file's own expansion, older ones as a fallback
    for exp in reversed(utils.known_expansions_inclusion[npc_exp]):
        name_pair = db_npcs.get((exp, npc_id))
        if name_pair:
            return name_pair

    return None, None

def collect_chats():
    database_path = 'database/classicua.db'
    print(f'Using {database_path} to resolve npc names')

    conn = sqlite3.connect(database_path)
    db_npcs = {
        (exp, id): (name_en, name_uk) for exp, id, name_en, name_uk in conn.execute('SELECT expansion, id, name, name_ua FROM npcs')
    }

    chats = { e: {} for e in utils.known_expansions }
    issues = []

    filename_pattern = re.compile(r'^([^_]+)_(\d+)\.xml$')

    for expansion in chats:
        chats_folder_name = f'chats_{expansion}' if expansion != 'classic' else 'chats'
        chats_path_en = f'translation_from_crowdin/en/{chats_folder_name}/'
        chats_path_uk = f'translation_from_crowdin/uk/{chats_folder_name}/'

        print(f'Processing {chats_path_uk}')

        for dirpath, _, filenames in os.walk(chats_path_uk):
            for filename in filenames:
                if not filename.lower().endswith('.xml'):
                    continue

                print(f'- {filename}')

                npc_name_en, npc_name_uk = None, None

                if filename == 'common.xml':
                    npc_name_en = '!common'
                elif filename == 'player.xml':
                    npc_name_en = '!player'
                else:
                    re_search_result = re.search(filename_pattern, filename)
                    if not re_search_result:
                        issues.append(f'[!] Bad filename format for [{expansion}] "{filename}". File skipped.')
                        continue

                    npc_name_from_filename, npc_id = re_search_result.groups()
                    npc_id = int(npc_id)
                    npc_name_en, npc_name_uk = resolve_npc_name_pair(expansion, npc_id, db_npcs)

                    if not npc_name_en:
                        npc_name_en = npc_name_from_filename

                uk_strings_map, uk_strings_issues = utils.get_strings_map_from_xml_file(os.path.join(dirpath, filename))
                if not uk_strings_map: continue
                issues.extend(uk_strings_issues)

                filename_sub_path = f'{dirpath}/{filename}'.replace(chats_path_uk, '').replace(filename, '')
                filename_sub_path = '' if filename_sub_path == '/' else filename_sub_path
                en_strings_map, en_strings_issues = utils.get_strings_map_from_xml_file(os.path.join(chats_path_en, filename_sub_path, filename))
                if not en_strings_map: continue
                issues.extend(en_strings_issues)

                npc_chats, npc_chats_issues = utils.build_strings_list(
                    en_strings_map  = en_strings_map,
                    uk_strings_map  = uk_strings_map,
                    hash_func       = utils.get_text_hash,
                    code_func       = utils.get_text_code,
                )
                issues.extend(npc_chats_issues)

                if not npc_chats:
                    continue

                if not npc_name_uk and npc_name_en not in [ '!common', '!player' ]:
                    issues.append(f'[?] Missing translation for [{expansion}] {npc_name_en}')

                utils.keep_dynamic_text_codes(npc_chats)

                if npc_name_en not in chats[expansion]:
                    chats[expansion][npc_name_en] = {
                        'uk'        : npc_name_uk,
                        'strings'   : [],
                    }

                npc_row = chats[expansion][npc_name_en]
                npc_row['strings'].extend(npc_chats)
                npc_row['strings'] = sorted(npc_row['strings'], key=lambda s: s['en'])

        chats[expansion] = dict(sorted(chats[expansion].items()))

    return chats, issues

def collect_ai_chats(chats):
    conn = sqlite3.connect('database/classicua.db')
    # npc with no approved chats is named from npcs table (lowest id among namesakes)
    db_npc_names_uk = {}
    for exp, name_en, name_uk in conn.execute("SELECT expansion, name, name_ua FROM npcs WHERE name_ua != '' ORDER BY id"):
        db_npc_names_uk.setdefault((exp, name_en), name_uk)

    texts = {}
    for expansion, npc_name, text, translation in conn.execute('SELECT expansion, npc, text, translation FROM chats_ai'):
        texts.setdefault(expansion, {}).setdefault(npc_name, []).append((text, translation))

    chats_ai = { e: {} for e in utils.known_expansions }
    issues = []

    for expansion in texts:
        if expansion not in chats_ai:
            issues.append(f'[!] Unexpected expansion "{expansion}" in chats_ai. Its texts are skipped.')
            continue

        for npc_name, npc_texts in texts[expansion].items():
            approved = chats[expansion].get(npc_name)
            npc_chats, npc_chats_issues = utils.build_ai_strings_list(npc_texts, approved['strings'] if approved else [])
            issues.extend(f'{issue} (AI, [{expansion}] {npc_name})' for issue in npc_chats_issues)
            npc_chats = utils.drop_ai_strings_with_code_issues(npc_chats, issues, f'Chat [{expansion}] {npc_name}', is_chat=True)
            if not npc_chats:
                continue

            npc_name_uk = approved['uk'] if approved else None
            if not npc_name_uk and not npc_name.startswith('!'):
                for exp in reversed(utils.known_expansions_inclusion[expansion]):
                    npc_name_uk = npc_name_uk or db_npc_names_uk.get((exp, npc_name))
                if not npc_name_uk:
                    issues.append(f'[?] Missing translation for [{expansion}] {npc_name} (AI chats)')

            chats_ai[expansion][npc_name] = {
                'uk'        : npc_name_uk,
                'strings'   : sorted(npc_chats, key=lambda s: s['en']),
            }

        chats_ai[expansion] = dict(sorted(chats_ai[expansion].items()))

    return chats_ai, issues

def print_report(chats, chats_ai, issues):
    print('-' * 80)

    total_texts = 0
    for expansion in chats:
        for npc_name in chats[expansion]:
            npc_strings = chats[expansion][npc_name]['strings']
            print(f'npc [{expansion}] \"{npc_name}\": {len(npc_strings)}')
            total_texts += len(npc_strings)

    print('-' * 80)
    print('Total npcs:', ', '.join([f'[{e}] {len(chats[e])}' for e in chats]))
    print(f'Total chats texts: {total_texts}')
    print('AI chats texts:', ', '.join(
        [f'[{e}] {sum(len(npc["strings"]) for npc in chats_ai[e].values())}' for e in chats_ai]))

    if issues:
        print('-' * 80)
        print('ISSUES FOUND:')
        for text in issues:
            print(text)

def main():
    sys.stdout.reconfigure(encoding='utf-8')

    chats, issues = collect_chats()
    chats_ai, ai_issues = collect_ai_chats(chats)
    issues.extend(ai_issues)

    for expansion in chats:
        utils.write_lua_chat_file(f'../entries/{expansion}', 'chat', chats[expansion], chats_ai[expansion])

    print_report(chats, chats_ai, issues)

main()
