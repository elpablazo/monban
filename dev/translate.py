#!/usr/bin/env python3
"""Translate Monban's catalogs into every language Omarchy ships.

Source: i18n/es/lines.json (the character, written in Spanish) and
i18n/en/ui.json (the interface). Output: i18n/<code>/{lines,ui}.json and
i18n/index.json. Uses OpenRouter (key in ~/.config/monban/openrouter.key).

  python3 dev/translate.py              # every missing language
  python3 dev/translate.py ja fr        # just these (overwrites)

Rules for the model: keep keys, structure, {placeholders}, kanji glyphs and
the "match" keyword lists' purpose (they are what users TYPE, so they are
rewritten as the words a speaker of that language would type, not
translated literally). Voice: cold, terse, archaic gatekeeper; no slang.
"""
import json, os, re, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
I18N = ROOT / "i18n"
KEY_FILE = Path.home() / ".config/monban/openrouter.key"
LOCALES = json.loads(Path("/usr/share/omarchy/default/i18n/locales.json").read_text())
STRONG = "google/gemini-3.8-flash"            # the languages most people will see
CHEAP = "deepseek/deepseek-v4.1-flash-1017"
STRONG_SET = set(os.environ.get("MONBAN_STRONG", "en ja pt fr it ko").split())
SKIP = {"es", "es-MX"}                          # the source (es-MX falls back to es)

GUIDE = """You translate the text of MONBAN, a sleep-enforcement program whose voice is an
ancient samurai gatekeeper: cold, terse, precise, dry humour, never slang, never
emoji. Translate into {lang} ({english}). Output ONLY the JSON, same keys and
structure as the input. Never translate keys. Keep every {{placeholder}} exactly.
Keep kanji (門 閂 許 半 否 怒 破 悶 斬 考 番) and symbols as they are. Keep line breaks
and the bullet "·". Times like 20:00 stay as they are.
For objects with a "match" list: those are words the USER might type in
{english} to trigger that reply (greetings, insults, tricks); write the
natural equivalents a speaker of {english} would type, lowercase, without
accents if the language uses them optionally. For "at" numbers, keep them.
Short lines must stay short. Sound like a person, not a translation.
Address the user informally, always (French "tu", German "du", Hindi "तुम", Spanish "tú"...).
"The bar" always means the desktop's top status bar (panel) where 門 sits, never a pub or a counter.
"Streak" (racha) is the run of nights kept: translate it, never leave the English or Spanish word."""


CLAUDE = os.environ.get("MONBAN_TRANSLATE_WITH") == "claude"   # use the local Claude Code CLI instead


def ask_claude(model, lang, english, payload):
    import subprocess, tempfile
    with tempfile.TemporaryDirectory() as tmp:
        p = subprocess.run(["claude", "-p", "--model", model, "--tools", "", "--strict-mcp-config", "--no-session-persistence",
                            "--setting-sources", "", "--system-prompt", GUIDE.format(lang=lang, english=english),
                            json.dumps(payload, ensure_ascii=False)], capture_output=True, text=True, timeout=900,
                           cwd=tmp, stdin=subprocess.DEVNULL)
    m = re.search(r"\{.*\}", p.stdout, re.S)
    if not m:
        raise ValueError("no json: " + (p.stdout or p.stderr)[:200])
    return json.loads(m.group(0))


def ask(model, lang, english, payload):
    if CLAUDE:
        return ask_claude("sonnet" if model == STRONG else "haiku", lang, english, payload)
    body = {"model": model, "temperature": 0.4, "max_tokens": 12000,
            "response_format": {"type": "json_object"},
            "messages": [{"role": "system", "content": GUIDE.format(lang=lang, english=english)},
                         {"role": "user", "content": json.dumps(payload, ensure_ascii=False)}]}
    req = urllib.request.Request("https://openrouter.ai/api/v1/chat/completions", data=json.dumps(body).encode(),
                                 headers={"authorization": "Bearer " + KEY_FILE.read_text().strip(), "content-type": "application/json",
                                          "user-agent": "monban/1.0", "x-title": "Monban i18n"})
    with urllib.request.urlopen(req, timeout=600) as r:
        txt = json.loads(r.read())["choices"][0]["message"]["content"]
    m = re.search(r"\{.*\}", txt, re.S)
    return json.loads(m.group(0))


def same_shape(a, b, path=""):
    """Keys and placeholders must survive. A line may come back with forms per count
    ({"count": var, "one": …, "other": …}, see dev/check_i18n.py), in either catalog."""
    def forms(x):
        return [v for k, v in x.items() if k != "count"] if isinstance(x, dict) and "count" in x else None
    if forms(a) is not None or forms(b) is not None:
        want = set(re.findall(r"\{[a-z_]+\}", " ".join(forms(a) or [a] if isinstance(a, (str, dict)) else [])))
        for f in forms(b) or [b]:
            if not isinstance(f, str) or not set(re.findall(r"\{[a-z_]+\}", f)) <= want:
                raise ValueError("forms differ at " + path)
        return
    if isinstance(a, dict):
        if not isinstance(b, dict) or set(a) != set(b):
            raise ValueError("keys differ at " + path)
        for k in a:
            same_shape(a[k], b[k], path + "." + k)
    elif isinstance(a, list):
        if not isinstance(b, list):
            raise ValueError("list expected at " + path)
        if path.endswith(".match") or path.endswith("watch_words"):
            return
        if len(a) != len(b):
            raise ValueError("length differs at " + path)
        for i, (x, y) in enumerate(zip(a, b)):
            same_shape(x, y, path + "[%d]" % i)
    elif isinstance(a, str):
        if not isinstance(b, str):
            raise ValueError("string expected at " + path)
        if set(re.findall(r"\{[a-z_]+\}", a)) != set(re.findall(r"\{[a-z_]+\}", b)):
            raise ValueError("placeholders differ at " + path)


def chunks(d, size=12000):
    """Split a top-level dict into pieces small enough to come back whole."""
    out, cur, n = [], {}, 0
    for k, v in d.items():
        s = len(json.dumps(v, ensure_ascii=False))
        if cur and n + s > size:
            out.append(cur); cur, n = {}, 0
        cur[k] = v; n += s
    if cur:
        out.append(cur)
    return out


def translate(code):
    info = LOCALES[code]
    model = STRONG if code in STRONG_SET else CHEAP
    lines = json.loads((I18N / "es/lines.json").read_text())
    ui = json.loads((I18N / "en/ui.json").read_text())
    out_dir = I18N / code
    out_dir.mkdir(exist_ok=True)
    only = os.environ.get("MONBAN_ONLY_KEYS")       # a file of ui keys: refresh just those, keep the rest
    if only:
        keys = set(Path(only).read_text().split())
        ui = {k: v for k, v in ui.items() if k in keys}
    for name, src in (("ui", ui), ("lines", lines)):
        if code == "en" and name == "ui":
            continue
        only_lines = os.environ.get("MONBAN_ONLY_LINES")   # comma-separated dotted paths of lines.json
        if only and name == "lines" and not only_lines:
            continue
        if only_lines and name == "lines":
            have = json.loads((out_dir / "lines.json").read_text())
            for path in only_lines.split(","):
                node = src
                for part in path.split("."):
                    node = node[part]
                part = {"x": node}
                for attempt in range(3):
                    try:
                        t = ask(model, info["name"], info["englishName"], part)
                        same_shape(part, t) if not path.endswith("watch_words") else None
                        break
                    except Exception as e:  # noqa: BLE001
                        if attempt == 2:
                            raise RuntimeError(f"{code}/{path}: {e}")
                tgt = have
                keys = path.split(".")
                for k in keys[:-1]:
                    tgt = tgt.setdefault(k, {})
                tgt[keys[-1]] = t["x"]
            (out_dir / "lines.json").write_text(json.dumps(have, ensure_ascii=False, indent=1))
            continue
        result = json.loads((out_dir / "ui.json").read_text()) if only and (out_dir / "ui.json").exists() else {}
        for part in chunks(src):
            for attempt in range(3):
                try:
                    t = ask(model, info["name"], info["englishName"], part)
                    same_shape(part, t)
                    result.update(t)
                    break
                except Exception as e:  # noqa: BLE001
                    if attempt == 2:
                        raise RuntimeError(f"{code}/{name}: {e}")
        (out_dir / f"{name}.json").write_text(json.dumps(result, ensure_ascii=False, indent=1))
    return code


def main():
    want = sys.argv[1:] or [c for c in LOCALES if c not in SKIP]
    done, failed = [], []
    with ThreadPoolExecutor(int(os.environ.get("MONBAN_JOBS", "8"))) as ex:
        for code, fut in [(c, ex.submit(translate, c)) for c in want]:
            try:
                fut.result(); done.append(code); print("ok", code, flush=True)
            except Exception as e:  # noqa: BLE001
                failed.append(code); print("FAIL", code, e, flush=True)
    have = sorted(p.name for p in I18N.iterdir() if p.is_dir() and (p / "lines.json").exists() and (p / "ui.json").exists())
    (I18N / "index.json").write_text(json.dumps(have))
    print("languages:", len(have), "failed:", failed)


if __name__ == "__main__":
    main()
