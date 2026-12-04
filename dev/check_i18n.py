#!/usr/bin/env python3
"""Check every catalog in i18n/index.json against the sources.

ui.json    must have every key of en/ui.json, with the same {placeholders}
lines.json must have the structure of es/lines.json (same paths, non-empty
           lists, same placeholders) and must not keep Spanish lines
plural objects ({"count": "streak", "one": "…", "other": "…"}, a line whose words follow a
           number) must count by a number the line is filled with, have "other" and every
           form the language reaches for that number, no other keys, and the placeholders of
           the English line (a form may leave the count out: "ليلة واحدة")
Exit code 1 when anything is wrong.  python3 dev/check_i18n.py [-v]
"""
import json, re, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import plural  # noqa: E402  (the same CLDR rules as Plural.js)

I18N = Path(__file__).resolve().parent.parent / "i18n"
PH = re.compile(r"\{\w+\}")


# Placeholders filled with a plain number, the only ones a plural object can count by: the daemon's
# vars(), news_vars and pick(**kw) calls; the shell's root.vars() and the lines.pick callers in
# BarWidget.qml. Never "late", "extra", "remaining", "wait_left" or "hours_slept": those arrive
# written out ("22 min", "1 h", "9:41", "7.5").
COUNT_VARS = {"minutes", "asked", "cap", "budget_left", "budget_total", "debt", "steps_left", "step", "streak",
              "best_streak", "excuse_count", "relock_count", "grace", "drift_minutes", "drift_nights",
              "uptime_days", "total_hours", "years_since_1879", "wins"}
# counts never shown as 0 (a 0 there drops the variant, or the line is never said then): the forms
# only 0 reaches (Arabic "zero") can't be needed
NEVER_ZERO = {"minutes", "asked", "cap", "debt", "step", "streak", "drift_minutes", "drift_nights", "excuse_count",
              "relock_count", "grace", "uptime_days", "years_since_1879"}
# where the renderers (Lines.qml pick/fill, monban.py pick/_fill) read a plural object: a variant in a
# list, or the text/title/body of an item in one ({"at": 105, "text": {…}})
PLURAL_FIELDS = ("text", "title", "body")


def is_plural(o):
    return isinstance(o, dict) and ("count" in o or any(k in plural.ORDER for k in o))


def forms_needed(lang, var):
    """The forms a count of `var` reaches in this language ("other" always: it is the fallback)."""
    lo = 1 if var in NEVER_ZERO else 0
    seen = {"other"} | {plural.category(lang, n) for n in range(lo, 1001)}
    return [c for c in plural.ORDER if c in seen]


def en_placeholders(en):
    if isinstance(en, str):
        return set(PH.findall(en))
    return set().union(*(set(PH.findall(v)) for k, v in en.items() if k in plural.ORDER and isinstance(v, str)))


def check_plural(lang, path, obj, en):
    """Problems of one plural object, against the English line at the same place."""
    out = []
    if not (isinstance(en, str) or is_plural(en)):
        return [f"plural {path}: English has no line here"]
    want = en_placeholders(en)
    var = obj.get("count")
    if not isinstance(var, str) or var not in COUNT_VARS:
        out.append(f"plural {path}: count {var!r} is not a number the lines are filled with")
    elif "{%s}" % var not in want:
        out.append(f"plural {path}: counts {{{var}}}, which the English line doesn't have")
    for k in obj:
        if k != "count" and k not in plural.ORDER:
            out.append(f"plural {path}: unknown key {k!r}")
        elif k in plural.ORDER and k not in plural.categories(lang):
            out.append(f"plural {path}: form {k!r} is never used in {lang} ({'/'.join(plural.categories(lang))})")
        elif k in plural.ORDER and isinstance(var, str) and k not in forms_needed(lang, var):
            # (the shell reads an empty count as 0: a "zero" form without the number would be said for it)
            out.append(f"plural {path}: form {k!r} is never reached: {{{var}}} is never 0 when shown")
    if not (isinstance(obj.get("other"), str) and obj["other"]):
        out.append(f"plural {path}: no \"other\" form")
    if isinstance(var, str):
        for c in forms_needed(lang, var):
            if c not in obj and c != "other":
                out.append(f"plural {path}: missing form {c!r} (e.g. {plural.examples(lang, c, 3)}; "
                           "write it out even when it reads like \"other\")")
    for k, v in obj.items():
        if k not in plural.ORDER:
            continue
        if not (isinstance(v, str) and v):
            out.append(f"plural {path}.{k}: empty or not a string")
            continue
        have = set(PH.findall(v))
        if not have <= want or not (want - {"{%s}" % var}) <= have:
            out.append(f"plural {path}.{k}: placeholders {sorted(have)} vs English {sorted(want)}")
    return out


def plurals(node, en, path="", parent_list=False, field_ok=False):
    """(path, object, English at that path) for every plural object, and (path, None, None) for one
    the renderers would never read (outside a list variant or its text/title/body)."""
    if is_plural(node):
        yield path, (node if (parent_list or field_ok) else None), en
        return
    if isinstance(node, dict):
        for k, v in node.items():
            if k.startswith("_"):
                continue
            e = en.get(k) if isinstance(en, dict) else None
            yield from plurals(v, e, f"{path}.{k}" if path else k, False, parent_list and k in PLURAL_FIELDS)
    elif isinstance(node, list):
        for i, v in enumerate(node):
            e = en[i] if isinstance(en, list) and i < len(en) else None
            yield from plurals(v, e, f"{path}[{i}]", True, False)


def walk(node, path=""):
    if isinstance(node, dict) and not is_plural(node):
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
    en_lines = json.loads((I18N / "en/lines.json").read_text())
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
            # a form no count of this language reaches is a mistake (English's own are kept everywhere)
            for c in plural.ORDER:
                if f"{k}.{c}" in ui and c not in plural.categories(lang) and f"{k}.{c}" not in en_ui:
                    problems.append(f"ui plural form {k}.{c} is never used in {lang}")
        for p, obj, en in plurals(lines, en_lines):
            if obj is None:
                problems.append(f"plural {p}: no renderer reads a plural object here (only a list variant, or its text/title/body)")
            else:
                problems += check_plural(lang, p, obj, en)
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
