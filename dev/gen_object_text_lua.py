import sys, os, re, sqlite3
from xml.etree import ElementTree
import utils

def load_object_names():
    names = {}
    conn = sqlite3.connect('database/classicua.db')
    for id, expansion, name in conn.execute('SELECT id, expansion, name FROM objects'):
        names.setdefault(int(id), {})[expansion] = name
    conn.close()
    return names

def resolve_name(names, id, expansion):
    by_expansion = names.get(id)
    if not by_expansion:
        return None
    return by_expansion.get(expansion) or next(iter(by_expansion.values()))

def collect_objects():
    objects = { e: {} for e in utils.known_expansions }
    issues = []
    filename_pattern = re.compile(r'^(.+)_(\d+)\.xml$')
    names = load_object_names()

    for expansion in objects:
        folder_name = f'object_texts_{expansion}' if expansion != 'classic' else 'object_texts'
        uk_path = f'translation_from_crowdin/uk/{folder_name}/'
        en_path = f'translation_from_crowdin/en/{folder_name}/'
        print(f'Processing {uk_path}')

        by_name = {} # name -> [ (id, pages, h1) ]

        for dirpath, _, filenames in os.walk(uk_path):
            for filename in filenames:
                match = re.search(filename_pattern, filename)
                if not match:
                    issues.append(f'{expansion}: unexpected file name "{filename}"')
                    continue

                filename_name, id = match.groups()
                id = int(id)

                strings = [(s.attrib.get('name'), utils.get_clean_text(s.text))
                           for s in ElementTree.parse(os.path.join(dirpath, filename)).getroot().findall('./string')
                           if s.text]

                # TODO: like the books, the page numbers ("PAGE_1", ...) are not checked; fine until a
                # partially translated object shows up

                if not strings:
                    continue

                for _, page in strings:
                    for issue in utils.get_inline_code_issues(page):
                        issues.append(f'{expansion}: object #{id} "{filename_name.strip()}": {issue}')

                name = resolve_name(names, id, expansion)
                if not name:
                    name = filename_name.strip()
                    issues.append(f'{expansion}: object #{id} is not in the objects table of the database, '
                                  f'the file name "{name}" is used, which may lack a character ("&", ":", "?")')

                en_file = os.path.join(en_path, os.path.relpath(dirpath, uk_path), filename)
                en_pages = {}
                if os.path.isfile(en_file):
                    en_pages = {s.attrib.get('name'): s.text
                                for s in ElementTree.parse(en_file).getroot().findall('./string')}

                # page with variants comes as PAGE_<n>_1, PAGE_<n>_2... (Evenshade's Journal: its text, or
                # "<This page is missing.>" until player finds it), texts keyed by hash of raw english (cleaning changes quotes and dashes)
                pages, page_key = [], None
                for key, page in strings:
                    variant = re.fullmatch(r'(PAGE_\d+)_\d+', key)
                    if not variant:
                        pages.append(page)
                        page_key = None
                        continue
                    if variant[1] != page_key:
                        pages.append({})
                        page_key = variant[1]
                    pages[-1][utils.get_page_hash(en_pages.get(key))] = page

                h1 = utils.get_page_hash(en_pages.get('PAGE_1')) or None
                if h1 is None:
                    issues.append(f'{expansion}: object #{id} "{name}" has no english first page in {en_file}; '
                                  f'it cannot be told apart from a namesake')

                by_name.setdefault(name, []).append((id, pages, h1))

        objects[expansion] = name_objects(expansion, by_name, issues)

    return objects, issues

# objects by name, from name -> [ (id, pages, h1) ]: one object's pages with hint, namesakes told apart by first pages
def name_objects(expansion, by_name, issues, hint_suffix=''):
    objects = {}
    for name in sorted(by_name):
        variants = sorted(by_name[name])
        if len(variants) == 1:
            id, pages, _ = variants[0]
            objects[name] = (pages, f'object #{id} ({len(pages)} {"page" if len(pages) == 1 else "pages"}{hint_suffix})')
            continue

        # namesakes: each needs its own first page
        kept = []
        for id, pages, h1 in variants:
            clash = next((k for k in kept if k[2] == h1), None)
            if h1 is None or clash:
                issues.append(f'{expansion}: object #{id} "{name}" shares its first page with #{clash[0]}, '
                              f'the game cannot tell them apart; #{id} is dropped' if clash else
                              f'{expansion}: object #{id} "{name}" has no first page hash; dropped')
                continue
            kept.append((id, pages, h1))

        objects[name] = [
            (pages, f'object #{id} ({len(pages)} {"page" if len(pages) == 1 else "pages"}{hint_suffix})', h1)
            for id, pages, h1 in kept
        ]
    return objects

def collect_ai_objects(objects):
    conn = sqlite3.connect('database/classicua.db')
    names = load_object_names()
    texts = {}
    for expansion, id, name, page, variant, text, translation in conn.execute(
            'SELECT expansion, id, name, page, variant, text, translation FROM object_texts_ai'):
        texts.setdefault(expansion, {}).setdefault(int(id), (name, {}))[1].setdefault(int(page), {})[int(variant)] = (
            text, translation)

    objects_ai = { e: {} for e in utils.known_expansions }
    issues = []

    for expansion in texts:
        if expansion not in objects_ai:
            issues.append(f'{expansion}: unexpected expansion in object_texts_ai, its texts are skipped')
            continue

        by_name = {}
        for id, (name, pages) in texts[expansion].items():
            name = name or resolve_name(names, id, expansion)
            if sorted(pages) != list(range(1, len(pages) + 1)):
                issues.append(f'{expansion}: object #{id} "{name}" (AI) has pages {sorted(pages)}, not 1 to {len(pages)}; skipped')
                continue

            h1 = utils.get_page_hash(pages[1][min(pages[1])][0]) or None
            approved = objects[expansion].get(name)
            if approved and not (isinstance(approved, list) and all(h1 != v[2] for v in approved)):
                continue

            page_texts = []
            for n in sorted(pages):
                variants = [ pages[n][v] for v in sorted(pages[n]) ]
                page_texts.append(utils.get_clean_text(variants[0][1]) if len(variants) == 1 else
                                  { utils.get_page_hash(en): utils.get_clean_text(uk) for en, uk in variants })
            code_issues = [ issue for page in page_texts
                            for text in (page.values() if isinstance(page, dict) else [page])
                            for issue in utils.get_inline_code_issues(text) ]
            if code_issues:
                issues.extend(f'{expansion}: object #{id} "{name}": {issue}, the AI text is left out' for issue in code_issues)
                continue
            by_name.setdefault(name, []).append((id, page_texts, h1))

        objects_ai[expansion] = name_objects(expansion, by_name, issues, ', AI')

    return objects_ai, issues

def print_report(objects, objects_ai, issues):
    print('-' * 80)
    for expansion in objects:
        for name, entry in objects[expansion].items():
            if isinstance(entry, list):
                print(f'{expansion} "{name}" -> ' + ', '.join(hint for _, hint, _ in entry) + ' (namesakes, told apart by the first page)')
            else:
                print(f'{expansion} "{name}" -> {entry[1]}')

    print('-' * 80)
    print('Total objects:', ', '.join([f'[{e}] {len(objects[e])}' for e in objects]))
    print('AI objects:', ', '.join([f'[{e}] {len(objects_ai[e])}' for e in objects_ai]))

    print('-' * 80)
    print('ISSUES FOUND:', len(issues))
    for issue in issues:
        print(issue)

def main():
    sys.stdout.reconfigure(encoding='utf-8')

    objects, issues = collect_objects()
    objects_ai, ai_issues = collect_ai_objects(objects)
    issues.extend(ai_issues)

    for expansion in objects:
        utils.write_lua_object_text_file(
            path       = f'../entries/{expansion}',
            filename   = 'object_text',
            objects    = objects[expansion],
            objects_ai = objects_ai[expansion],
        )

    print_report(objects, objects_ai, issues)

main()
