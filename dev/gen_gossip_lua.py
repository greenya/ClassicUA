import sys, os, re
import sqlite3
import utils

def collect_gossip():
    gossip = { e: {} for e in utils.known_expansions }
    issues = []

    filename_pattern = re.compile(r'^([^_]+)_(o?\d+)\.xml$')

    for expansion in gossip:
        gossip_folder_name = f'gossip_{expansion}' if expansion != 'classic' else 'gossip'
        gossip_path_en = f'translation_from_crowdin/en/{gossip_folder_name}/'
        gossip_path_uk = f'translation_from_crowdin/uk/{gossip_folder_name}/'

        print(f'Processing {gossip_path_uk}')

        for dirpath, _, filenames in os.walk(gossip_path_uk):
            for filename in filenames:
                if not filename.lower().endswith('.xml'):
                    continue

                print(f'- {filename}')

                npc_name, npc_id = None, None

                if filename == 'common.xml':
                    npc_id = '!common'
                else:
                    re_search_result = re.search(filename_pattern, filename)
                    if not re_search_result:
                        issues.append(f'[!] Bad filename format for [{expansion}] "{filename}". File skipped.')
                        continue

                    npc_name, npc_id = re_search_result.groups()

                    if npc_id in gossip[expansion]:
                        issues.append(f'[!] Duplicated npc #{npc_id} via {filename}. File skipped.')
                        continue

                uk_strings_map, uk_strings_issues = utils.get_strings_map_from_xml_file(os.path.join(dirpath, filename))
                if not uk_strings_map: continue
                issues.extend(uk_strings_issues)

                filename_sub_path = f'{dirpath}/{filename}'.replace(gossip_path_uk, '').replace(filename, '')
                filename_sub_path = '' if filename_sub_path == '/' else filename_sub_path
                en_strings_map, en_strings_issues = utils.get_strings_map_from_xml_file(os.path.join(gossip_path_en, filename_sub_path, filename))
                if not en_strings_map: continue
                issues.extend(en_strings_issues)

                npc_gossip_strings, npc_gossip_issues = utils.build_strings_list(
                    en_strings_map  = en_strings_map,
                    uk_strings_map  = uk_strings_map,
                    hash_func       = utils.get_text_hash,
                    code_func       = utils.get_text_code,
                )
                issues.extend(npc_gossip_issues)

                if not npc_gossip_strings:
                    continue

                for string in npc_gossip_strings:
                    for issue in utils.get_inline_code_issues(string['uk']):
                        issues.append(f'[!] Gossip [{expansion}] {filename}: {issue}')

                utils.keep_dynamic_text_codes(npc_gossip_strings)

                gossip[expansion][npc_id] = {
                    'name'      : npc_name,
                    'strings'   : sorted(npc_gossip_strings, key=lambda s: s['en']),
                }

        gossip[expansion] = dict(sorted(gossip[expansion].items()))

    return gossip, issues

def collect_ai_gossip(gossip):
    conn = sqlite3.connect('database/classicua.db')
    texts = {}
    for expansion, npc, kind, name, text, translation in conn.execute(
            'SELECT expansion, npc, type, name, text, translation FROM gossips_ai'):
        key = f'o{npc}' if kind == 'object' else str(npc)
        npc_texts = texts.setdefault(expansion, {}).setdefault(key, { 'name': name, 'texts': [] })
        npc_texts['texts'].append((text, translation))

    gossip_ai = { e: {} for e in utils.known_expansions }
    issues = []

    for expansion in texts:
        if expansion not in gossip_ai:
            issues.append(f'[!] Unexpected expansion "{expansion}" in gossips_ai. Its texts are skipped.')
            continue

        for key, npc_texts in texts[expansion].items():
            approved = gossip[expansion].get(key)
            strings, strings_issues = utils.build_ai_strings_list(npc_texts['texts'], approved['strings'] if approved else [])
            issues.extend(f'{issue} (AI, [{expansion}] {key})' for issue in strings_issues)
            strings = utils.drop_ai_strings_with_code_issues(strings, issues, f'Gossip [{expansion}] {key}')
            if not strings:
                continue

            gossip_ai[expansion][key] = {
                'name'      : npc_texts['name'],
                'strings'   : sorted(strings, key=lambda s: s['en']),
            }

        gossip_ai[expansion] = dict(sorted(gossip_ai[expansion].items()))

    return gossip_ai, issues

def print_report(gossip, gossip_ai, issues):
    print('-' * 80)

    total_texts = 0
    for expansion in gossip:
        for npc_id in gossip[expansion]:
            npc_name = gossip[expansion][npc_id]['name']
            npc_strings = gossip[expansion][npc_id]['strings']
            print(f'npc [{expansion}] #{npc_id} {npc_name}: {len(npc_strings)}')
            total_texts += len(npc_strings)

    print('-' * 80)
    print('Total npcs:', ', '.join([f'[{e}] {len(gossip[e])}' for e in gossip]))
    print('Total gossip texts:', total_texts)
    print('AI gossip texts:', ', '.join(
        [f'[{e}] {sum(len(npc["strings"]) for npc in gossip_ai[e].values())}' for e in gossip_ai]))

    if issues:
        print('-' * 80)
        print('ISSUES FOUND:')
        for text in issues:
            print(text)

def main():
    sys.stdout.reconfigure(encoding='utf-8')

    gossip, issues = collect_gossip()
    gossip_ai, ai_issues = collect_ai_gossip(gossip)
    issues.extend(ai_issues)

    for expansion in gossip:
        utils.write_lua_gossip_file(f'../entries/{expansion}', 'gossip', gossip[expansion], gossip_ai[expansion])

    print_report(gossip, gossip_ai, issues)

main()
