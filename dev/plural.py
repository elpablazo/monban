"""CLDR cardinal plural categories for whole counts: a port of Plural.js (from Omarchy's shell),
used by check_i18n.py to know which forms each language needs."""


def _within(v, lo, hi):
    return lo <= v <= hi


def category(code: str, count: int) -> str:
    n = abs(int(count)); n10 = n % 10; n100 = n % 100; millions = n != 0 and n % 1000000 == 0
    if code in ("ja", "ko", "zh-CN", "zh-TW", "th", "vi", "id", "ms"):
        return "other"
    if code in ("hi", "bn", "fa", "si"):
        return "one" if n <= 1 else "other"
    if code in ("fr", "pt-BR"):
        return "one" if n <= 1 else "many" if millions else "other"
    if code in ("ca", "es-MX", "it", "pt"):
        return "one" if n == 1 else "many" if millions else "other"
    if code == "fil":
        return "other" if n10 in (4, 6, 9) else "one"
    if code == "is":
        return "one" if n10 == 1 and n100 != 11 else "other"
    if code in ("cs", "sk"):
        return "one" if n == 1 else "few" if _within(n, 2, 4) else "other"
    if code == "pl":
        if n == 1: return "one"
        return "few" if _within(n10, 2, 4) and not _within(n100, 12, 14) else "many"
    if code in ("ru", "uk"):
        if n10 == 1 and n100 != 11: return "one"
        return "few" if _within(n10, 2, 4) and not _within(n100, 12, 14) else "many"
    if code in ("hr", "sr"):
        if n10 == 1 and n100 != 11: return "one"
        return "few" if _within(n10, 2, 4) and not _within(n100, 12, 14) else "other"
    if code == "sl":
        if n100 == 1: return "one"
        if n100 == 2: return "two"
        return "few" if _within(n100, 3, 4) else "other"
    if code == "lt":
        if _within(n100, 11, 19): return "other"
        return "one" if n10 == 1 else "few" if n10 >= 2 else "other"
    if code == "lv":
        if n10 == 0 or _within(n100, 11, 19): return "zero"
        return "one" if n10 == 1 else "other"
    if code == "ro":
        if n == 1: return "one"
        return "few" if n == 0 or _within(n100, 1, 19) else "other"
    if code == "ar":
        if n <= 2: return ["zero", "one", "two"][n]
        return "few" if _within(n100, 3, 10) else "many" if _within(n100, 11, 99) else "other"
    if code == "he":
        return "one" if n == 1 else "two" if n == 2 else "other"
    if code == "ga":
        if n <= 2: return "other" if n == 0 else "one" if n == 1 else "two"
        return "few" if _within(n, 3, 6) else "many" if _within(n, 7, 10) else "other"
    return "one" if n == 1 else "other"


ORDER = ["zero", "one", "two", "few", "many", "other"]


def categories(code: str) -> list[str]:
    """The forms a count of nights or minutes can reach (0–1000; a million nights never comes)."""
    seen = {"other"} | {category(code, n) for n in range(1001)}
    return [c for c in ORDER if c in seen]


def examples(code: str, cat: str, k: int = 4) -> list[int]:
    return [n for n in range(200) if category(code, n) == cat][:k]
