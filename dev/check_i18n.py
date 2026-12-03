#!/usr/bin/env python3
"""Check every catalog in i18n/index.json against the sources.

ui.json    must have every key of en/ui.json, with the same {placeholders}
lines.json must have the structure of es/lines.json (same paths, non-empty
           lists, same placeholders) and must not keep Spanish lines
Exit code 1 when anything is wrong.  python3 dev/check_i18n.py [-v]
"""
import json, re, sys
from pathlib import Path

I18N = Path(__file__).resolve().parent.parent / "i18n"
PH = re.compile(r"\{[a-z_]+\}")


def walk(node, path=""):
    if isinstance(node, dict):
        for k, v in node.items():
            yield from walk(v, f"{path}.{k}" if path else k)
    else:
        yield path, node


def strings(node):
    if isinstance(node, str):
        yield node
    elif isinstance(node, list):
        for x in node:
            yield from strings(x)
    elif isinstance(node, dict):
        for k, x in node.items():
            if k != "match" and not k.startswith("_"):     # _notes are for translators, not users
                yield from strings(x)


def main():
    verbose = "-v" in sys.argv
    langs = json.loads((I18N / "index.json").read_text())
    en_ui = json.loads((I18N / "en/ui.json").read_text())
    es_lines = json.loads((I18N / "es/lines.json").read_text())
    # identifiers (title/art_name, trigger ids, "{weekday}, {cutoff}") look the same in every language
    es_strings = {s for s in strings(es_lines) if len(s) > 14 and " " in s and not s.startswith("{")}
    src_paths = dict(walk(es_lines))
    bad = 0
    for lang in langs:
        problems = []
        try:
            ui = json.loads((I18N / lang / "ui.json").read_text())
            lines = json.loads((I18N / lang / "lines.json").read_text())
        except Exception as e:  # noqa: BLE001
            print(f"{lang}: unreadable ({e})"); bad += 1; continue
        for k, v in en_ui.items():
            if k not in ui:
                problems.append(f"ui missing {k}")
            elif set(PH.findall(v)) != set(PH.findall(str(ui[k]))):
                problems.append(f"ui placeholders {k}")
        paths = dict(walk(lines))
        for p, v in src_paths.items():
            if p.endswith("_meta") or "._meta" in p:
                continue
            if p not in paths:
                problems.append(f"lines missing {p}")
            elif isinstance(v, list) and not paths[p]:
                problems.append(f"lines empty {p}")
            elif isinstance(v, (str, list)):
                a = set(PH.findall(json.dumps(v, ensure_ascii=False)))
                b = set(PH.findall(json.dumps(paths[p], ensure_ascii=False)))
                if a != b and not p.endswith("watch_words"):
                    problems.append(f"lines placeholders {p}")
        if lang != "es":
            left = [s for s in strings(lines) if s in es_strings]
            if len(left) > 3:
                problems.append(f"lines: {len(left)} strings still in Spanish")
        if any("‘" in s or "’" in s for s in strings(lines.get("panic", {}))):
            problems.append("panic sentences use typographic quotes")
        if problems:
            bad += 1
            print(f"{lang}: {len(problems)} problems" + ("".join("\n   " + x for x in problems[:40]) if verbose else f" — {problems[0]}"))
    print(f"{len(langs)} languages, {bad} with problems")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
