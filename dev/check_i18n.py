#!/usr/bin/env python3
"""Check every catalog in i18n/index.json against the sources.

ui.json    must have every key of en/ui.json, with the same {placeholders}
lines.json must have the structure of es/lines.json (same paths, non-empty
           lists, same placeholders) and must not keep Spanish lines
Exit code 1 when anything is wrong.  python3 dev/check_i18n.py [-v]
"""
import json, re, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import plural  # noqa: E402  (the same CLDR rules as Plural.js)

I18N = Path(__file__).resolve().parent.parent / "i18n"
PH = re.compile(r"\{\w+\}")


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


def t_keys(src):
    """Whole keys passed to lines.t(...): every dotted literal in the first
    argument (both sides of a ternary), unless the key is glued together with +."""
    out = set()
    for m in re.finditer(r"lines\.t\(", src):
        i, depth, arg = m.end(), 0, []
        while i < len(src):
            ch = src[i]
            if ch in "([{": depth += 1
            elif ch in ")]}":
                if depth == 0: break
                depth -= 1
            elif ch == "," and depth == 0: break
            arg.append(ch); i += 1
        a = "".join(arg)
        if "+" in a:          # built from pieces: the per-language check covers the whole catalog
            continue
        out |= set(re.findall(r'"([A-Za-z0-9_]+\.[A-Za-z0-9_.]+)"', a))
    return out


def main():
    verbose = "-v" in sys.argv
    langs = json.loads((I18N / "index.json").read_text())
    en_ui = json.loads((I18N / "en/ui.json").read_text())
    es_lines = json.loads((I18N / "es/lines.json").read_text())
    # identifiers (title/art_name, trigger ids, "{weekday}, {cutoff}") look the same in every language
    es_strings = {s for s in strings(es_lines) if len(s) > 14 and " " in s and not s.startswith("{")}
    src_paths = dict(walk(es_lines))
    bad = 0
    # every key the QML asks for must exist in English (the fallback of every language)
    root = I18N.parent
    used = set()
    for q in root.glob("*.qml"):
        used |= t_keys(q.read_text())
    for k in sorted(used - set(en_ui)):
        print(f"en: QML uses missing key {k}"); bad += 1
    # counted strings (lines.tn("key", n, …)) need key.<form> for every form a language's counts reach
    counted = set()
    for q in root.glob("*.qml"):
        counted |= set(re.findall(r'lines\.tn\(\s*"([A-Za-z0-9_.]+)"', q.read_text()))
    for k in sorted(counted):
        if k + ".other" not in en_ui:
            print(f"en: QML counts with missing key {k}.other"); bad += 1
    # keys of a released version (tag v*) are never removed: an updated shell can keep
    # running the previous panel, which still asks for them, until it restarts
    try:
        import subprocess
        revs = subprocess.run(["git", "-C", str(root), "tag", "-l", "v*"], capture_output=True, text=True).stdout.split()
        ever = set()
        for r in revs:
            out = subprocess.run(["git", "-C", str(root), "show", f"{r}:i18n/en/ui.json"], capture_output=True, text=True).stdout
            try: ever |= set(json.loads(out))
            except ValueError: pass
        for k in sorted(ever - set(en_ui)):
            print(f"en: key removed {k} (keep it: older panels still ask for it)"); bad += 1
    except OSError:
        pass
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
        for k in sorted(counted):
            for c in plural.categories(lang):
                if f"{k}.{c}" not in ui:
                    problems.append(f"ui missing plural form {k}.{c}")
                elif set(PH.findall(en_ui.get(k + ".other", ""))) != set(PH.findall(str(ui[f"{k}.{c}"]))):
                    problems.append(f"ui placeholders {k}.{c}")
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
            # strings that are genuinely the same words in a close language (checked by hand)
            same_ok = {"pt": {"Commit. Push. Cama.", "semana {budget_left}/{budget_total} min"},
                       "pt-BR": {"Commit. Push. Cama.", "semana {budget_left}/{budget_total} min"},
                       "ca": {"Una hora, {rank_title}"}}.get(lang, set())
            left = [s for s in strings(lines) if s in es_strings and s not in same_ok]
            if left:     # even one: a whole message ("No AI" replies) can be a single untranslated line
                problems.append(f"lines: {len(left)} strings still in Spanish: {left[0][:50]!r}")
        if any("‘" in s or "’" in s for s in strings(lines.get("panic", {}))):
            problems.append("panic sentences use typographic quotes")
        if problems:
            bad += 1
            print(f"{lang}: {len(problems)} problems" + ("".join("\n   " + x for x in problems[:40]) if verbose else f" — {problems[0]}"))
    print(f"{len(langs)} languages, {bad} with problems")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
