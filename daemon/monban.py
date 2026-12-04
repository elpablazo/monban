#!/usr/bin/env python3
"""Monban: the night gatekeeper daemon.

Owns the schedule and the rules. Draws nothing itself: it writes a small state
file the Omarchy shell plugin (elpablazo.monban) renders, and it applies the
screen effects (night light, grayscale) and closes windows at the cutoff.

Everything works offline; the AI judge for negotiations is optional.

Files:
  ~/.config/monban/config.toml            name and judge (rules are sealed in the history)
  ~/.local/state/monban/history.json      nights, offset, streak, sealed rules (+ .json.1)
  ~/.config/monban/.seal.json, ~/.local/share/monban/seal.json   copies of the contract
  ~/.local/share/monban/runtime/          the copy of the plugin this daemon runs from
  $XDG_RUNTIME_DIR/monban/state.json      live state for the bar/overlay (1 Hz)
  $XDG_RUNTIME_DIR/monban/ctl.sock        control socket (datagram, user-only dir)
"""

from __future__ import annotations

import datetime as dt
import json
import os
import queue
import threading
import unicodedata
import urllib.error
import urllib.request
import random
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import tomllib
from pathlib import Path

HOME = Path.home()
XDG_CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config")
XDG_STATE = Path(os.environ.get("XDG_STATE_HOME") or HOME / ".local/state")
XDG_DATA = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share")
CONFIG_PATH = Path(os.environ.get("MONBAN_CONFIG", XDG_CONFIG / "monban/config.toml"))
STATE_DIR = Path(os.environ.get("MONBAN_STATE_DIR", XDG_STATE / "monban"))
_XRD = os.environ.get("XDG_RUNTIME_DIR")
RUN_DIR = Path(os.environ.get("MONBAN_RUN_DIR") or (Path(_XRD) / "monban" if _XRD else Path("/nonexistent/monban")))
HISTORY_PATH = STATE_DIR / "history.json"
LIVE_PATH = RUN_DIR / "state.json"
SOCK_PATH = RUN_DIR / "ctl.sock"
RESTART_MARK = RUN_DIR / "restart-ok"        # written by monban-setup / `monban restart` before a planned restart
# The daemon runs from its own copy of the plugin (SHARE, under XDG_DATA), so
# disabling or deleting the plugin folder at night can't take the guard away:
# the copy puts the plugin back. PLUGIN_DIR is the folder Omarchy loads.
SHARE = Path(os.environ.get("MONBAN_SHARE", Path(__file__).resolve().parent.parent))
PLUGIN_DIR = Path(os.environ.get("MONBAN_PLUGIN_DIR", SHARE))
PLUGIN_ID = os.environ.get("MONBAN_PLUGIN_ID", "")
# redundant copies of the sealed contract: deleting the history doesn't unseal it
SEAL_PATHS = [CONFIG_PATH.parent / ".seal.json", XDG_DATA / "monban/seal.json"]
UNIT_PATH = XDG_CONFIG / "systemd/user/monban.service"
SETUP_LOCK = RUN_DIR.with_name(RUN_DIR.name + ".setup.lock")     # monban-setup holds it while it works
SHADER = SHARE / "assets/shaders/grayscale.frag"
def _is_service() -> bool:
    """running as monban.service itself (not a terminal: those carry INVOCATION_ID too)"""
    try:
        return any(l.rstrip().endswith("/monban.service") for l in open("/proc/self/cgroup"))
    except OSError:
        return False


# log actions instead of doing them (tests). Never in the real service: units written before f882d5e don't
# scrub the session's environment (set-environment, environment.d), and an update never rewrites the unit
DRY = os.environ.get("MONBAN_DRY") == "1" and not _is_service()

NIGHT_BOUNDARY_HOUR = 15   # a "night" runs from 15:00 to 15:00 next day

DEFAULT_CONFIG = """\
# Monban defaults. Before sealing, this file sets everything; after, only [usuario] and [ia].

[usuario]
nombre = ""                   # para que Monban te llame por tu nombre
calma = false                 # reduce motion and flashes

[horario]
dormir = "00:00"              # hora meta para estar dormido
relajacion_min = 40           # entre apagar la compu y dormir (tele, leer…)
despertar = "08:00"
fin_de_semana_extra_min = 120 # noches de viernes y sábado
fin_de_semana_despertar_extra_min = 60

[transicion]
paso_min = 30                 # cuánto se adelanta por noche cumplida
noches_para_mantenimiento = 7 # noches seguidas en la meta para pasar a mantenimiento

[extensiones]
presupuesto_transicion_min = 90     # por semana
presupuesto_mantenimiento_min = 120
deuda_porcentaje = 50               # % de cada extensión que se cobra mañana

[corte]
# Clases de ventana (hyprctl clients) que NUNCA se cierran. Lo que corre en
# tmux o como servicio no se toca nunca: solo se cierran ventanas.
no_cerrar = []                # window classes kept open (only ones already open at the cut)
temperatura_luz = 3200        # night light a partir de T-60 (Kelvin)

[panico]
espera_min = 5
tregua_min = 30

[ia]
motor = "auto"                # agente | openrouter | ninguno | auto
modelo = ""                   # OpenRouter model id (empty: the default)
titulos = false                # send open window names to the judge
"""

# ---------------------------------------------------------------- utilities

def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


def real_now() -> dt.datetime:
    fake = os.environ.get("MONBAN_NOW") if DRY else None   # tests only: a real guard reads the real clock
    if fake:
        return dt.datetime.fromisoformat(fake) + dt.timedelta(seconds=time.monotonic() - _T0)
    return dt.datetime.now()


def now() -> dt.datetime:
    # adding even a zero shift drops `fold` (which 01:30 of a fall-back night this is)
    return real_now() + DEMO_SHIFT[0] if DEMO_SHIFT[0] else real_now()


# Interactive demo: the clock is shifted so tonight's cut happens in front of
# you; every rule runs for real on a throwaway copy of the history.
DEMO_SHIFT = [dt.timedelta(0)]
DEMO_MARGIN = dt.timedelta(minutes=60)   # the demo is over before the real T-60 warning
DEMO_STEPS = [(0, 60 * 60), (7, 30 * 60), (14, 10 * 60), (20, 20)]   # (real s since start, s before the cut)


_T0 = time.monotonic()


HHMM = re.compile(r"^([0-9]{1,2}):([0-9]{2})$", re.ASCII)


def hm(s: str) -> tuple[int, int]:
    mt = HHMM.match(str(s).strip())       # int() would take "2_3", "+23" or full-width digits
    if not mt:
        raise ValueError("bad time %r" % s)
    h, m = int(mt.group(1)), int(mt.group(2))
    if not (0 <= h < 24 and 0 <= m < 60):
        raise ValueError("bad time %r" % s)
    return h, m


def plugin_rev(d: Path) -> str:
    """The commit a plugin folder holds (omarchy installs plugins as git clones); the runtime copy keeps it in .rev."""
    try:
        if (d / ".rev").is_file():
            return (d / ".rev").read_text().strip()
        head = (d / ".git/HEAD").read_text().strip()
        if not head.startswith("ref: "):
            return head
        ref = head[5:]
        f = d / ".git" / ref
        if f.is_file():
            return f.read_text().strip()
        for line in (d / ".git/packed-refs").read_text().splitlines():
            if line.endswith(" " + ref):
                return line.split()[0]
    except OSError:
        pass
    return ""


def fetched_update(d: Path, have: str) -> bool:
    """d holds a newer commit that `omarchy plugin update` fetched (HEAD == FETCH_HEAD, no local
    edits): new screens waiting for the daytime swap, not tampering. Restoring our copy over it
    would leave the clone dirty, and every later update would refuse to fast-forward."""
    git = [sys_tool("git"), "-C", str(d)]
    try:
        out = [subprocess.run(git + a, capture_output=True, text=True, timeout=5)
               for a in (["rev-parse", "HEAD"], ["rev-parse", "--verify", "-q", "FETCH_HEAD"],
                         ["status", "--porcelain", "--untracked-files=no"])]
    except (OSError, subprocess.SubprocessError):
        return False
    head, fetched, status = (o.stdout.strip() for o in out)
    return bool(head) and head != have and head == fetched and out[2].returncode == 0 and not status


def iso(t: dt.datetime | None) -> str | None:
    return t.isoformat(timespec="seconds") if t else None


def parse(s: str | None) -> dt.datetime | None:
    """A local time we wrote, or None (also for anything a hand edit could leave behind)."""
    if not isinstance(s, str) or not s:
        return None
    try:
        t = dt.datetime.fromisoformat(s)
    except ValueError:
        return None
    # a year the guard can't have written would overflow timestamp() and date arithmetic, every tick
    return t if t.tzinfo is None and 2000 <= t.year <= 9000 else None


def tregua_left(rec: dict, t: dt.datetime) -> int:
    """Seconds of truce left, in real time when we have it (a wall clock set back must not add any)."""
    end_s = rec.get("tregua_end_s")
    if isinstance(end_s, (int, float)) and not isinstance(end_s, bool):
        return max(0, int(end_s - t.timestamp()))
    tu = parse(rec.get("tregua_until"))
    return int((tu - t).total_seconds()) if tu and tu > t else 0


def booted_after(t: dt.datetime) -> bool:
    """The kernel booted after local time t (from /proc/stat's btime)."""
    try:
        with open("/proc/stat") as f:
            btime = next(int(line.split()[1]) for line in f if line.startswith("btime "))
        return btime > t.timestamp()
    except (OSError, StopIteration, ValueError, IndexError):
        return False


LOCALTIME = os.environ.get("MONBAN_LOCALTIME") if DRY and os.environ.get("MONBAN_LOCALTIME") else "/etc/localtime"
ZONEINFO = "/usr/share/zoneinfo/"


def system_zone() -> str | None:
    """The zone /etc/localtime names right now: timedatectl swaps that link, and libc never re-reads it."""
    p = os.path.realpath(LOCALTIME)
    return p.split("/zoneinfo/", 1)[1] if "/zoneinfo/" in p and os.path.isfile(p) else None


ZONE_NAME = re.compile(r"[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+){0,2}")


def use_zone(name: str | None):
    if isinstance(name, str) and ZONE_NAME.fullmatch(name) and os.path.isfile(ZONEINFO + name):
        os.environ["TZ"] = ":" + ZONEINFO + name     # a different TZ string makes glibc load it
        time.tzset()


def atomic_write(path: Path, data: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(data)
    os.replace(tmp, path)


def sys_tool(name: str) -> str:
    """/usr/bin/<name> when it's there: enforcement never runs a look-alike from a user-writable PATH."""
    path = "/usr/bin/" + name
    return path if os.path.exists(path) else name


HYPRCTL = sys_tool("hyprctl")


def run(cmd: list[str], timeout=5) -> str:
    if DRY:
        log("DRY", " ".join(cmd))
        return ""
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout
    except Exception as e:  # noqa: BLE001 — effects are best-effort
        last = _RUN_ERR.get(cmd[0], 0)
        if time.monotonic() - last > 600:          # say it once every 10 minutes, not every second
            _RUN_ERR[cmd[0]] = time.monotonic()
            log("cmd failed", cmd[0], e)
        return ""


_RUN_ERR: dict[str, float] = {}


# ------------------------------------------------------------------- config

RULE_SECTIONS = ("horario", "transicion", "extensiones", "corte", "panico")
LIMITS = {  # sane ranges; anything outside falls back to the default
    "relajacion_min": (0, 240), "fin_de_semana_extra_min": (0, 360), "fin_de_semana_despertar_extra_min": (0, 240),
    "paso_min": (5, 90), "noches_para_mantenimiento": (1, 60), "presupuesto_transicion_min": (0, 600),
    "presupuesto_mantenimiento_min": (0, 600), "deuda_porcentaje": (0, 100), "temperatura_luz": (1000, 6500),
    "espera_min": (1, 60), "tregua_min": (1, 120),
}


# allowed clock windows (on a night axis): no 15:00 wake, no noon bedtime
TIME_RANGES = {"dormir": ("20:00", "04:00"), "despertar": ("03:00", "14:00")}


def night_min(v: str) -> int:
    """HH:MM on a night axis (noon = 0), so 23:00 < 01:00."""
    h_, m_ = hm(v)
    return (h_ * 60 + m_ - 720) % 1440


def in_range(v, lo: str, hi: str) -> bool:
    try:
        x = night_min(v)
    except (ValueError, TypeError):
        return False
    a, b = night_min(lo), night_min(hi)
    return a <= x <= b if a <= b else (x >= a or x <= b)


def coerce(cfg: dict) -> dict:
    """Every key the right type and in range: a bad value never reaches a tick."""
    base = tomllib.loads(DEFAULT_CONFIG)
    for sec, vals in base.items():
        src = cfg.get(sec) if isinstance(cfg.get(sec), dict) else {}
        for k, d in vals.items():
            if (sec, k) == ("ia", "titulos") and not isinstance(src.get(k), bool):
                # "send window names": a value we can't read (titulos = "false", 0) or none at all (a
                # missing [ia]) means the private choice, never the default that sends titles out
                vals[k] = False
                continue
            v = src.get(k, d)
            ok = type(v) is type(d)
            if ok and isinstance(d, int):
                lo, hi = LIMITS.get(k, (0, 1440))
                ok = lo <= v <= hi
            if ok and isinstance(d, str) and k in TIME_RANGES:
                ok = in_range(v, *TIME_RANGES[k])
            if ok and isinstance(d, list):
                ok = all(isinstance(x, str) for x in v)
            vals[k] = v if ok else d
    return base


_LAST_GOOD_USER: dict = {}


def setup_running() -> bool:
    """monban-setup is at work (it holds its lock while it swaps the guard's copy)."""
    import fcntl
    try:
        with open(SETUP_LOCK, "rb") as f:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            fcntl.flock(f, fcntl.LOCK_UN)
        return False
    except BlockingIOError:
        return True
    except OSError:
        return False


def own_dir(d: Path):
    """One of our folders, usable again: a file put in its place goes aside, a folder whose
    permissions were taken away gets them back (a file manager must not stop the guard)."""
    try:
        if d.is_symlink() and not d.exists():
            d.unlink()
        if d.exists() and not d.is_dir():
            d.rename(d.with_name(d.name + ".moved.%d" % time.time()))
        d.mkdir(parents=True, exist_ok=True)
        if not os.access(d, os.R_OK | os.W_OK | os.X_OK):
            os.chmod(d, 0o700)
    except OSError as e:
        log("carpeta inutilizable:", d, type(e).__name__)


# the name and judge sections of the last config that parsed: after a typo and a restart, the
# defaults ("send window names", judge "auto") must not come back on their own
def good_config() -> Path:
    return STATE_DIR / "config.last-good.json"


PRIVATE_USER = {"ia": {"titulos": False, "motor": "ninguno"}}


def load_config() -> dict:
    own_dir(CONFIG_PATH.parent)
    base = tomllib.loads(DEFAULT_CONFIG)
    base["ia"].pop("titulos", None)          # only the file can turn window names on (coerce: else off)
    try:
        if not CONFIG_PATH.exists():
            CONFIG_PATH.write_text(DEFAULT_CONFIG)
            # a deleted file is no new choice: the name and judge of the last good one come back with it
            good = _read_json(good_config())
            for sec in ("usuario", "ia"):
                vals = good.get(sec) if isinstance(good, dict) else None
                for k, v in (vals.items() if isinstance(vals, dict) else ()):
                    save_user_config(sec, k, v)
        user = tomllib.loads(CONFIG_PATH.read_text())
        _LAST_GOOD_USER.clear(); _LAST_GOOD_USER.update(user)
        keep = json.loads(json.dumps({k: user[k] for k in ("usuario", "ia") if isinstance(user.get(k), dict)}, default=str))
        if _read_json(good_config()) != keep:
            try:
                own_dir(STATE_DIR)
                atomic_write(good_config(), json.dumps(keep, ensure_ascii=False))
            except OSError:
                pass
    except Exception as e:  # noqa: BLE001 — a typo (or an unreadable file) must not kill the guard
        # keep the last good file: defaults would turn "send window names" back on
        log("config inválida, sigo con la última buena:", type(e).__name__)
        good = _read_json(good_config())
        user = dict(_LAST_GOOD_USER) or (good if isinstance(good, dict) and good else json.loads(json.dumps(PRIVATE_USER)))
    for sec, vals in user.items():
        if isinstance(vals, dict):
            base.setdefault(sec, {}).update(vals)
    return coerce(base)


def _toml(v) -> str:
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    if isinstance(v, list):
        return "[" + ", ".join(_toml(x) for x in v) + "]"
    return json.dumps(str(v), ensure_ascii=False)   # a TOML basic string is a JSON string


def save_user_config(section: str, key: str, value):
    """Rewrite one key of the config file (used for [usuario] and [ia])."""
    try:
        raw = tomllib.loads(CONFIG_PATH.read_text())
    except FileNotFoundError:
        raw = tomllib.loads(DEFAULT_CONFIG)
    except Exception:  # noqa: BLE001 — a file we can't read is kept aside, never lost; the change still applies
        good = _read_json(good_config())
        raw = json.loads(json.dumps(dict(_LAST_GOOD_USER) or (good if isinstance(good, dict) else {}) or PRIVATE_USER, default=str))
        aside = CONFIG_PATH.with_name(CONFIG_PATH.name + ".broken.%d" % time.time())
        try:
            CONFIG_PATH.rename(aside)
            log("config inválida: la guardo como", aside.name, "y escribo una nueva con el cambio")
        except OSError:
            log("config inválida: no la reescribo")
            return
    raw.setdefault(section, {})[key] = value
    out = ["# Monban. Change things from the bar (門). Once sealed, this file only holds",
           "# your name and the judge; the rules live in the sealed history.", ""]
    for sec, vals in raw.items():
        if not isinstance(vals, dict):
            continue
        out.append("[%s]" % sec)
        out += ["%s = %s" % (k, _toml(v)) for k, v in vals.items()]
        out.append("")
    atomic_write(CONFIG_PATH, "\n".join(out))
    os.chmod(CONFIG_PATH, 0o600)


# ------------------------------------------------------------------ history

def empty_history() -> dict:
    return {
        "version": 1,
        "setup": False,
        "mode": "transicion",      # transicion | mantenimiento
        "offset_min": 0,            # minutes the cutoff sits after the target cutoff
        "streak": 0,
        "at_target": 0,             # consecutive compliant nights at the target
        "strict": False,            # maintenance drifted: tighter budget
        "nights": {},               # "YYYY-MM-DD" (evening date) -> night record
        "events": [],               # notable things, newest last (bounded)
    }


SEAL_KEYS = ("setup", "rules", "settings", "offset_min", "mode", "at_target", "baseline_cutoff",
             "baseline_sleep", "streak", "best_streak", "nights_kept", "pending", "strict", "first_night",
             "baseline_offset", "goal_floor", "zone")


def _read_json(p: Path):
    try:
        return json.loads(p.read_text())
    except Exception:  # noqa: BLE001
        return None


def _int(v) -> bool:
    return isinstance(v, int) and not isinstance(v, bool)


def _day(v) -> bool:
    try:
        return isinstance(v, str) and dt.date.fromisoformat(v).isoformat() == v and 2000 <= int(v[:4]) <= 9000
    except ValueError:
        return False


def _hhmm(v) -> bool:
    try:
        return isinstance(v, str) and len(v) == 5 and hm(v) is not None
    except ValueError:
        return False


NIGHT_TIMES = ("cut_at", "tregua_until", "panic_started", "last_seen", "cutoff_seen", "wake_seen", "final_cutoff", "sleep_est")
# a mangled flag reads the strict way: graded (never graded twice), deserted, the offline grace spent
NIGHT_FLAGS = {"evaluated": True, "deserter": True, "offline_used": True}
NIGHT_COUNTS = ("extension_min", "debt_min", "panic", "late_min", "offset_at", "setup_grace_min")


def sane_night(r: dict, sealed: dict | None) -> dict:
    """One night record with every field of the type the guard expects. A broken value takes the
    seal's copy of that night when it has a good one, else the strict default."""
    sealed = sealed if isinstance(sealed, dict) else {}
    # minutes and counts of one night: never negative, never more than a day (a huge one overflowed the cut)
    count = lambda v: _int(v) and 0 <= v <= 24 * 60                          # noqa: E731
    for f in NIGHT_COUNTS:
        if f in r and not count(r[f]):
            good = sealed.get(f)
            if count(good):
                r[f] = good
            else:
                r.pop(f)
    for f, strict in NIGHT_FLAGS.items():
        if f in r and not isinstance(r[f], bool):
            r[f] = sealed[f] if isinstance(sealed.get(f), bool) else strict
    if "complied" in r and r["complied"] not in (True, False, None):
        r["complied"] = sealed.get("complied") if sealed.get("complied") in (True, False) else None
    if "anger" in r and (isinstance(r["anger"], bool) or not isinstance(r["anger"], (int, float))):
        r["anger"] = 10
    for f in NIGHT_TIMES:
        if f in r and r[f] is not None and parse(r[f]) is None:
            if parse(sealed.get(f)) is not None:
                r[f] = sealed[f]
            elif f == "last_seen":
                r[f] = None
            else:
                r.pop(f)
    if sealed:
        # the seal holds this night as of the last save: minutes won and truces come from it,
        # what was owed or lost only grows (a hand edit of the history can't open the gate).
        # A broken value in the seal itself is no evidence: the history's (already repaired) stays.
        for f, good in (("extension_min", count), ("setup_grace_min", count),
                        ("tregua_until", lambda v: parse(v) is not None),
                        ("tregua_end_s", lambda v: isinstance(v, (int, float)) and not isinstance(v, bool))):
            if f not in sealed:
                r.pop(f, None)
            elif good(sealed[f]):
                r[f] = sealed[f]
        # when the night ends and what it is graded against: an edited wake opens the gate, an edited
        # cut or last-seen turns a late night into a kept one
        for f in ("wake_seen", "cutoff_seen", "last_seen"):
            if f not in sealed:
                r.pop(f, None)
            elif sealed[f] is None or parse(sealed[f]) is not None:
                r[f] = sealed[f]
        if sealed.get("zone_skip") is True:      # a night a new zone skipped: only the guard says so
            r["zone_skip"] = True
        else:
            r.pop("zone_skip", None)
        for f in ("debt_min", "panic"):
            if count(sealed.get(f)) and sealed[f] > (r.get(f) if count(r.get(f)) else 0):
                r[f] = sealed[f]
        for f in ("cut_at", "panic_started"):
            if parse(sealed.get(f)) is not None and not r.get(f):
                r[f] = sealed[f]
        if sealed.get("deserter") is True:
            r["deserter"] = True
    if "tregua_end_s" in r:                  # a hand edit can't stretch a truce: it must match tregua_until
        tu, e = parse(r.get("tregua_until")), r["tregua_end_s"]
        if not (isinstance(e, (int, float)) and not isinstance(e, bool) and tu and abs(e - tu.timestamp()) <= 3600):
            r.pop("tregua_end_s")
    for f in ("fired", "kept"):
        if f in r:
            r[f] = [x for x in r[f] if isinstance(x, str)] if isinstance(r[f], list) else []
    if "pleas" in r:
        pleas = r["pleas"] if isinstance(r["pleas"], list) else \
            sealed["pleas"] if isinstance(sealed.get("pleas"), list) and sealed["pleas"] else [None]
        fixed = []
        for q in pleas:
            # a plea that can't be read still counts as one asked
            q = dict(q) if isinstance(q, dict) else {}
            for f, d in (("text", ""), ("reply", ""), ("verdict", "deny"), ("kind", "llm")):
                if not isinstance(q.get(f), str):
                    q[f] = d
            if not (_int(q.get("minutes")) and q["minutes"] >= 0):
                q["minutes"] = 0
            if "anger" in q and (isinstance(q["anger"], bool) or not isinstance(q["anger"], (int, float))):
                q["anger"] = 0
            if "keyword" in q and not isinstance(q["keyword"], str):
                q.pop("keyword")
            if "t" in q and parse(q["t"]) is None:
                q["t"] = None
            fixed.append(q)
        r["pleas"] = fixed
    return r


_ABSENT = object()


def _vote(copies: list):
    """What most copies of the contract say, key by key (dicts are voted inside). A value one copy
    changes, adds or drops on its own is outvoted; with no majority the first copy (the newest
    seal) stands."""
    dicts = [c for c in copies if isinstance(c, dict)]
    if dicts and len(dicts) * 2 > len(copies):
        out = {}
        for k in dict.fromkeys(k for c in dicts for k in c):
            v = _vote([c.get(k, _ABSENT) if isinstance(c, dict) else _ABSENT for c in copies])
            if v is not _ABSENT:
                out[k] = v
        return out
    tally: dict = {}
    for c in copies:
        j = None if c is _ABSENT else json.dumps(c, sort_keys=True, default=str)
        tally.setdefault(j, [0, c])[0] += 1
    n, v = max(tally.values(), key=lambda x: x[0])
    return v if n * 2 > len(copies) else copies[0]


def read_seal(h: dict | None = None) -> dict:
    """The sealed contract as its copies agree on it: both seal files and, when given, the history
    (all three are written in the same save). Editing one file alone can't loosen anything."""
    seals = [x for x in (_read_json(q) for q in SEAL_PATHS) if isinstance(x, dict) and x.get("setup")]
    if not seals:
        return {}
    seals.sort(key=lambda x: str(x.get("saved_at", "")), reverse=True)
    copies: list = [{k: v for k, v in x.items() if k != "saved_at"} for x in seals]
    if isinstance(h, dict):
        view = {k: h[k] for k in SEAL_KEYS if k in h}
        nights = h.get("nights") if isinstance(h.get("nights"), dict) else {}
        keys = {k for x in seals if isinstance(x.get("nights"), dict) for k in x["nights"]}
        view["nights"] = {k: nights[k] for k in keys if k in nights}
        if "running" in h:
            view["running"] = h["running"]
        copies.append(view)
    if len(copies) == 1:
        return copies[0]
    return _vote(copies)


def sane_history(h: dict, history_votes: bool = True) -> dict:
    """Types repaired field by field (a wrong one would fail every tick and drop the gate),
    and, against the sealed copy, the stricter of each contract value."""
    d = empty_history()
    for k, v in list(h.items()):
        if k in d and d[k] is not None and not isinstance(v, type(d[k])) and not (isinstance(d[k], int) and isinstance(v, int)):
            log("historial: campo inválido, lo repongo:", k)
            h[k] = d[k]
    seal = read_seal(h if history_votes else None)
    sealed_nights = seal.get("nights") if isinstance(seal.get("nights"), dict) else {}
    if h["mode"] not in ("transicion", "mantenimiento"):
        h["mode"] = seal.get("mode") if seal.get("mode") in ("transicion", "mantenimiento") else "transicion"
    for k in ("streak", "at_target"):
        if not (_int(h[k]) and h[k] >= 0):
            h[k] = 0
    for k in ("best_streak", "nights_kept", "broken_streak", "baseline_offset"):
        if k in h and not (_int(h[k]) and h[k] >= 0):
            h.pop(k)
    for k in ("first_night", "contract_restored"):
        if k in h and not _day(h[k]):
            h.pop(k)
    for k in ("baseline_cutoff", "baseline_sleep"):
        if k in h and h[k] is not None and not _hhmm(h[k]):
            h.pop(k)
    if "ia_day" in h and not (isinstance(h["ia_day"], dict) and all(isinstance(v, str) for v in h["ia_day"].values())):
        h.pop("ia_day")
    if "zone" in h and not (isinstance(h["zone"], str) and ZONE_NAME.fullmatch(h["zone"])):
        h.pop("zone")
    zp = h.get("zone_pending")
    if "zone_pending" in h and not (isinstance(zp, dict) and isinstance(zp.get("name"), str)
                                    and ZONE_NAME.fullmatch(zp["name"]) and _day(zp.get("applyOn"))):
        h.pop("zone_pending")
    if "news" in h:
        h["news"] = [x for x in h["news"] if isinstance(x, str)] if isinstance(h["news"], list) else []
    if "news_vars" in h:
        nv = h["news_vars"] if isinstance(h["news_vars"], dict) else {}
        h["news_vars"] = {p: {k: v for k, v in d.items() if isinstance(v, (int, str)) and not isinstance(v, bool)}
                          for p, d in nv.items() if isinstance(d, dict)}
    h["events"] = [e for e in h["events"] if isinstance(e, dict) and isinstance(e.get("kind"), str)]
    # the contract: rules by section, settings by name, each value checked like the panel checks it
    # the contract's own sections: the seal, written in the same save, is the copy to trust (a key
    # deleted or loosened in the history file by hand comes back as sealed)
    for k, typ in (("rules", dict), ("pending", list)):
        if isinstance(seal.get(k), typ):
            h[k] = json.loads(json.dumps(seal[k]))
    if isinstance(seal.get("strict"), bool):
        h["strict"] = seal["strict"]
    if isinstance(seal.get("settings"), dict) and "settings" not in h:
        h["settings"] = {}
    if "running" not in h and isinstance(seal.get("running"), dict):
        h["running"] = json.loads(json.dumps(seal["running"]))
    if "rules" in h:
        h["rules"] = {sec: v for sec, v in h["rules"].items() if sec in RULE_SECTIONS and isinstance(v, dict)} \
            if isinstance(h["rules"], dict) else seal.get("rules") if isinstance(seal.get("rules"), dict) else {}
    if "settings" in h:
        def ok(name, v):
            sec, typ, _ = Daemon.SEALED[name]
            if typ is str:
                return _hhmm(v) and (name not in TIME_RANGES or in_range(v, *TIME_RANGES[name]))
            lo, hi = LIMITS.get(name, (0, 1440))
            return _int(v) and lo <= v <= hi
        raw = h["settings"] if isinstance(h["settings"], dict) else {}
        theirs = seal.get("settings") if isinstance(seal.get("settings"), dict) else {}
        h["settings"] = {}
        for name in Daemon.SEALED:
            for v in (theirs.get(name), raw.get(name)):
                if v is not None and ok(name, v):
                    h["settings"][name] = v
                    break
    if "pending" in h:
        h["pending"] = [p for p in h["pending"] if isinstance(p, dict) and p.get("name") in Daemon.SEALED
                        and _day(p.get("applyOn")) and p.get("value") is not None
                        and (_hhmm(p["value"]) if Daemon.SEALED[p["name"]][1] is str else _int(p["value"]))] \
            if isinstance(h["pending"], list) else []
    for k, v in sealed_nights.items():                # a night wiped (or all of them): this week's come back from the seal
        if _day(k) and isinstance(v, dict) and not isinstance(h["nights"].get(k), dict):
            h["nights"][k] = json.loads(json.dumps(v))
    h["nights"] = {k: sane_night(v, sealed_nights.get(k)) for k, v in h["nights"].items()
                   if _day(k) and isinstance(v, dict)}
    run_ = h.get("running")
    if not isinstance(run_, dict) or parse(run_.get("t")) is None:
        h.pop("running", None)
    else:
        if not (run_.get("phase") is None or run_.get("phase") in PHASES):
            run_["phase"] = "cerrado"
        if not _day(run_.get("night")):
            run_.pop("night", None)
        for f in ("clean_stop", "planned"):
            if f in run_ and not isinstance(run_[f], bool):
                run_[f] = False
    h["offset_min"] = min(24 * 60, max(0, int(h.get("offset_min") or 0)))   # the cut clamps an hour before waking anyway
    if seal:
        if not h.get("setup"):                        # "never sealed" while a seal says otherwise: edited
            log("historial sin contrato pero hay sello: lo restauro")
            h.update({k: seal[k] for k in SEAL_KEYS if k in seal})
            return sane_history(h, history_votes=False)
        if _int(seal.get("offset_min")) and 0 <= seal["offset_min"] < h["offset_min"]:
            h["offset_min"] = seal["offset_min"]      # later than the seal says: never looser
        if _day(seal.get("first_night")) and seal["first_night"] < h.get("first_night", "~"):
            h["first_night"] = seal["first_night"]
        if isinstance(seal.get("zone"), str) and ZONE_NAME.fullmatch(seal["zone"]):
            h["zone"] = seal["zone"]                  # the zone the guard keeps changes only through follow_zone
    return h


def load_history() -> dict:
    """The history, or its previous copy, or — if both are gone — the sealed
    contract rebuilt from the seal copies, locked against edits until tomorrow."""
    for p in (HISTORY_PATH, HISTORY_PATH.with_suffix(".json.1")):
        h = _read_json(p)
        if isinstance(h, dict):
            if p != HISTORY_PATH:
                log("historial perdido: uso la copia anterior")
            base = empty_history()
            base.update(h)
            return sane_history(base)
        if p.exists():
            log("historial dañado:", p)
            p.rename(p.with_suffix(".corrupt.%d" % time.time()))
    seal = read_seal()
    base = empty_history()
    if seal:
        base.update({k: seal[k] for k in SEAL_KEYS if k in seal})
        if isinstance(seal.get("nights"), dict):
            base["nights"] = seal["nights"]
        base["contract_restored"] = dt.date.today().isoformat()
        log("historial borrado: restauro el contrato sellado; sin cambios hasta mañana")
        return sane_history(base, history_votes=False)     # rebuilt from the seals: it has no vote of its own
    return base


def save_history(h: dict):
    # keep the last 120 nights / 200 events
    nights = dict(sorted(h["nights"].items())[-120:])
    h["nights"] = nights
    h["events"] = h["events"][-200:]
    # the seals first, each on its own: a history that can't be written must not leave them behind
    if h.get("setup"):
        seal = {k: h[k] for k in SEAL_KEYS if k in h}
        # this week's nights too: deleting the history must not erase debt, minutes used, a surrender
        seal["nights"] = dict(sorted(h["nights"].items())[-8:])
        if isinstance(h.get("running"), dict):
            seal["running"] = h["running"]      # deleting it from the history must not hide a desertion
        seal["saved_at"] = dt.datetime.now().isoformat(timespec="seconds")
        for p in SEAL_PATHS:
            try:
                own_dir(p.parent)
                atomic_write(p, json.dumps(seal, ensure_ascii=False))
            except OSError:
                pass
    own_dir(STATE_DIR)
    if HISTORY_PATH.exists():
        os.replace(HISTORY_PATH, HISTORY_PATH.with_suffix(".json.1"))
    atomic_write(HISTORY_PATH, json.dumps(h, indent=1, ensure_ascii=False))


def add_event(h: dict, kind: str, **kw):
    h["events"].append({"t": iso(now()), "kind": kind, **kw})


def night_record(h: dict, key: str) -> dict:
    rec = h["nights"].setdefault(key, {})
    rec.setdefault("extension_min", 0)
    rec.setdefault("debt_min", 0)
    rec.setdefault("panic", 0)
    rec.setdefault("deserter", False)
    rec.setdefault("last_seen", None)
    rec.setdefault("evaluated", False)
    rec.setdefault("fired", [])
    return rec


# ----------------------------------------------------------------- schedule

def night_key(t: dt.datetime) -> str:
    d = t.date() if t.hour >= NIGHT_BOUNDARY_HOUR else t.date() - dt.timedelta(days=1)
    return d.isoformat()


def is_weekend_night(key: str) -> bool:
    return dt.date.fromisoformat(key).weekday() in (4, 5)   # Fri, Sat evenings


def target_cutoff(cfg: dict, key: str) -> dt.datetime:
    """Cutoff at the goal, before transition offset / extensions / debt."""
    d = dt.date.fromisoformat(key)
    h, m = hm(cfg["horario"]["dormir"])
    sleep_day = d + dt.timedelta(days=1) if h < 12 else d
    sleep = dt.datetime.combine(sleep_day, dt.time(h, m))
    cut = sleep - dt.timedelta(minutes=cfg["horario"]["relajacion_min"])
    # the gate never closes before 21:00, so neither does the goal: a road measured from 20:00
    # would keep "advancing" for nights after the cut stopped moving
    cut = max(cut, dt.datetime.combine(d, dt.time(21, 0)))
    if is_weekend_night(key):
        cut += dt.timedelta(minutes=cfg["horario"]["fin_de_semana_extra_min"])
    return cut


def wake_time(cfg: dict, key: str) -> dt.datetime:
    d = dt.date.fromisoformat(key) + dt.timedelta(days=1)
    h, m = hm(cfg["horario"]["despertar"])
    w = dt.datetime.combine(d, dt.time(h, m))
    if is_weekend_night(key):
        w += dt.timedelta(minutes=cfg["horario"]["fin_de_semana_despertar_extra_min"])
    return min(w, dt.datetime.combine(d, dt.time(14, 30)))    # the night ends at 15:00


def cutoff(cfg: dict, h: dict, key: str) -> dt.datetime:
    rec = h["nights"].get(key, {})
    extra = h["offset_min"] + rec.get("extension_min", 0) + rec.get("setup_grace_min", 0) - rec.get("debt_min", 0)
    c = target_cutoff(cfg, key) + dt.timedelta(minutes=extra)
    # never cut before 21:00, never past 1 h before wake
    floor = dt.datetime.combine(dt.date.fromisoformat(key), dt.time(21, 0))
    ceil = wake_time(cfg, key) - dt.timedelta(hours=1)
    return max(floor, min(c, ceil))


PHASES = ("dia", "aviso", "gris", "ultimos", "cerrado", "tregua")


def phase_at(cfg: dict, h: dict, t: dt.datetime) -> tuple[str, str, dt.datetime, dt.datetime]:
    key = night_key(t)
    c = cutoff(cfg, h, key)
    rec = h["nights"].get(key, {})
    # the wake this night was announced with: a "wake later" that applies at 08:00 belongs
    # to the next night, not to the one ending (it would close the gate again until then)
    w = parse(rec.get("wake_seen")) or wake_time(cfg, key)
    left = c.timestamp() - t.timestamp()     # real seconds: a DST jump must not swallow the warnings
    if t >= w or left > 3600:
        ph = "dia"
    elif left > 1800:
        ph = "aviso"
    elif left > 600:
        ph = "gris"
    elif left > 0:
        ph = "ultimos"
    else:
        ph = "cerrado"
    # Once the gate has fallen, it stays down until wake, whatever the wall
    # clock does (DST going back an hour, minutes granted after the cut).
    cut_at = parse(rec.get("cut_at"))
    if cut_at and cut_at - dt.timedelta(hours=3) <= t < w:
        ph = "cerrado"
    if ph == "cerrado":
        tu = parse(rec.get("tregua_until"))
        end_s = rec.get("tregua_end_s")           # real seconds: a wall clock set back (DST) doesn't replay it
        ph = "tregua" if (t.timestamp() < end_s if isinstance(end_s, (int, float)) else (tu and t < tu)) else "cerrado"
    if h.get("setup") and key < h.get("first_night", ""):
        ph = "dia"           # a night before the contract enforces nothing (sealed by day before its wake)
    return ph, key, c, w


def weekly_budget(cfg: dict, h: dict) -> int:
    e = cfg["extensiones"]
    if h["mode"] == "mantenimiento" and not h["strict"]:
        return e["presupuesto_mantenimiento_min"]
    return e["presupuesto_transicion_min"]


def week_used(h: dict, key: str) -> int:
    wk = dt.date.fromisoformat(key).isocalendar()[:2]
    return sum(r.get("extension_min", 0) for k, r in h["nights"].items()
               if dt.date.fromisoformat(k).isocalendar()[:2] == wk)


# --------------------------------------------------------------- evaluation

def evaluate_night(cfg: dict, h: dict, key: str):
    """Close the books on a finished night and move the schedule."""
    rec = night_record(h, key)
    if rec["evaluated"]:
        return
    # the cutoff the night actually had (settings may have changed since this morning)
    c = parse(rec.get("cutoff_seen")) or cutoff(cfg, h, key)
    last = parse(rec.get("last_seen"))
    if (last is None or rec.get("zone_skip") is True) and not rec["panic"] and not rec["deserter"]:
        # the guard never ran that night (installed later, laptop away…), or a new zone skipped it: neutral
        rec.update(evaluated=True, complied=None, final_cutoff=iso(c))
        log("noche", key, "sin datos")
        return
    ref = max(c, parse(rec.get("tregua_until")) or c)   # time won by negotiating after the cut is not lateness
    # real minutes: on a spring-forward night a cut inside the skipped hour falls an hour "later" on the wall
    # clock than its own time, and every tick before it would otherwise count as an hour late
    late_min = max(0, round((last.timestamp() - ref.timestamp()) / 60)) if last else 0
    complied = not rec["panic"] and not rec["deserter"] and late_min <= 5
    rec.update(evaluated=True, complied=complied, late_min=late_min,
               final_cutoff=iso(c), offset_at=h["offset_min"])
    est_sleep = (min(last, c) if last else c) + dt.timedelta(minutes=cfg["horario"]["relajacion_min"])
    rec.setdefault("sleep_est", iso(est_sleep))

    news = h.setdefault("news", [])
    prev_streak = h["streak"]
    if complied:
        h["streak"] += 1
        h["nights_kept"] = h.get("nights_kept", 0) + 1
        h["best_streak"] = max(h.get("best_streak", 0), h["streak"])
        if str(h["streak"]) in ("3", "7", "14", "30", "66"):
            news.append("streak.%d" % h["streak"])
    else:
        h["streak"] = 0
        if prev_streak >= 3:
            h["broken_streak"] = prev_streak
            news.append("streak.broken")

    step = cfg["transicion"]["paso_min"]
    if h["mode"] == "transicion":
        if complied and rec["extension_min"] == 0:
            if h["offset_min"] > 0:
                moved = min(step, h["offset_min"])           # the last step can be shorter: say the real one
                h["offset_min"] -= moved
                add_event(h, "adelanto", offset_min=h["offset_min"])
                news.append("transition.advance")
                h.setdefault("news_vars", {})["transition.advance"] = {"step": moved, "old_cutoff": c.strftime("%H:%M")}
                h["at_target"] = 0
            else:
                h["at_target"] += 1
        elif not complied:
            h["at_target"] = 0
        if h["offset_min"] == 0 and h["at_target"] >= cfg["transicion"]["noches_para_mantenimiento"]:
            h["mode"] = "mantenimiento"
            add_event(h, "mantenimiento")
            news.append("transition.maintenance_entry")
    else:
        recent = [r for k, r in sorted(h["nights"].items()) if r.get("evaluated")][-7:]
        misses = sum(1 for r in recent if r.get("complied") is False)   # None = no data, not a miss
        was = h["strict"]
        h["strict"] = misses >= 2
        if h["strict"] and not was:
            add_event(h, "deriva")
            news.append("transition.drift_warning")
            late = [int(r.get("late_min") or 0) for r in recent if r.get("complied") is False]
            h.setdefault("news_vars", {})["transition.drift_warning"] = {
                "drift_nights": misses, "drift_minutes": (round(sum(late) / len(late)) if late else 0) or ""}   # "" drops the variant

    # tomorrow pays for tonight's extension
    nxt = (dt.date.fromisoformat(key) + dt.timedelta(days=1)).isoformat()
    debt = round(rec["extension_min"] * cfg["extensiones"]["deuda_porcentaje"] / 100)
    if debt:
        night_record(h, nxt)["debt_min"] = debt
    log("noche", key, "cumplió" if complied else "NO cumplió", "offset", h["offset_min"], "racha", h["streak"])


# ------------------------------------------------------------------ effects

def user_shader_from(getoption: str) -> str:
    """The shader the user had, from `hyprctl getoption decoration:screen_shader`
    ("str: <path>" on the first line, "set: true" on the next). Only a real file
    counts: anything else would make Hyprland complain."""
    first = getoption.splitlines()[0] if getoption else ""
    prev = first[4:].strip() if first.startswith("str:") else ""
    if not prev or prev == "[[EMPTY]]" or str(SHADER) in prev:
        return ""
    return prev if os.path.isfile(os.path.expanduser(prev)) else ""


class Effects:
    def __init__(self):
        self.gray = None
        self.gray_checked = 0.0
        self.temp = None            # the temperature we left on screen (None: hyprsunset's own schedule)
        self.want = None            # the step it was for (4000 from T-60, 3000 from T-10)
        self.temp_checked = 0.0

    def grayscale(self, on: bool):
        # trust the cache; look at the compositor again once a minute
        if self.gray == on and time.monotonic() - self.gray_checked < 60:
            return
        self.gray_checked = time.monotonic()
        cur = run([HYPRCTL, "getoption", "decoration:screen_shader"])
        current_on = str(SHADER) in cur
        saved = STATE_DIR / "user-shader.txt"
        # only from a real answer: a Hyprland too slow to reply says nothing about the user's shader,
        # and saving "" over it would lose that shader in the morning
        if on and not current_on and cur.strip():
            prev = user_shader_from(cur)
            atomic_write(saved, prev)       # on disk: a restart while gray must not lose it
        try:
            user_shader = saved.read_text().strip()
        except OSError:
            user_shader = ""
        if user_shader and not os.path.isfile(os.path.expanduser(user_shader)):
            user_shader = ""
        want = str(SHADER) if on else user_shader
        if DRY:
            current_on = bool(self.gray)
        if current_on == on:
            self.gray = on
            return
        lua = "hl.config({ decoration = { screen_shader = %s } })" % json.dumps(want, ensure_ascii=False)
        run([HYPRCTL, "eval", lua])
        self.gray = on
        log("gris", "on" if on else "off")

    def sunset_temp(self) -> int | None:
        """What hyprsunset shows now, or None when it isn't running."""
        m = re.search(r"[0-9]+", run([HYPRCTL, "hyprsunset", "temperature"]))
        return int(m.group()) if m else None

    def nightlight(self, kelvin: int | None):
        if kelvin is None:
            if self.temp is not None:
                # hand control back to the hyprsunset schedule
                run(["omarchy", "restart", "hyprsunset"], timeout=10)
            self.temp = self.want = None
            return
        # a new step, or once a minute: a profile time, the Omarchy menu or the bar's toggle can
        # change the screen behind our back (like the gray, the warm light is looked at again)
        if kelvin == self.want and time.monotonic() - self.temp_checked < 60:
            return
        self.temp_checked = time.monotonic()
        cur = self.sunset_temp()
        if cur is None:
            # stock Omarchy starts hyprsunset only on demand (its own night light does this too):
            # start it, and set the temperature on a later tick
            run(["sh", "-c", "pgrep -x hyprsunset >/dev/null || { setsid uwsm-app -- hyprsunset >/dev/null 2>&1 & }"])
            self.want = None
            return
        # only ever warmer: a screen the user's own schedule already warmed further stays as it is
        goal = min(kelvin, cur) if kelvin != self.want or self.temp is None else min(self.temp, cur)
        if goal != cur:
            run([HYPRCTL, "hyprsunset", "temperature", str(goal)])
        self.temp, self.want = goal, kelvin

    def clients(self) -> list | None:
        """The windows, or None when Hyprland didn't answer (a real empty desktop is "[]")."""
        out = run([HYPRCTL, "clients", "-j"])
        try:
            got = json.loads(out) if out else None
        except json.JSONDecodeError:
            return None
        return got if isinstance(got, list) else None

    def windows_of(self, classes: list[str]) -> list[str] | None:
        cs = self.clients()
        if cs is None:
            return None
        return [c["address"] for c in cs if c.get("class") in classes and c.get("address")]

    def close_windows(self, keep: list[str]) -> int:
        """Close every window except the addresses in keep."""
        n = 0
        for c in self.clients() or []:
            if c.get("address") in keep or not c.get("mapped", True):
                continue
            addr = c.get("address")
            if addr:
                run([HYPRCTL, "dispatch", 'hl.dsp.window.close({ window = "address:%s" })' % addr])
                n += 1
        return n


def notify_argv(title: str, body: str, urgency="normal", ms: int = 9000) -> list[str]:
    icon = SHARE / "assets/icon.png"
    return ["notify-send", "-a", "Monban", "-u", urgency, "-t", str(ms)] \
        + (["-i", str(icon)] if icon.exists() else []) + ["--", title, body]


# Omarchy keeps a critical card on screen until someone dismisses it (and closing it by id is
# ignored once it shows): the guard remembers the titles of its warnings and takes them back
# itself once they speak of a cut that has come, moved, or was only a demo
NOTICES = RUN_DIR / "notices"


def notify(title: str, body: str, urgency="normal", ms: int = 9000):
    run(notify_argv(title, body, urgency, ms))
    if DRY:
        return
    try:
        RUN_DIR.mkdir(parents=True, exist_ok=True)
        with open(NOTICES, "a", encoding="utf-8") as f:
            f.write(" ".join(title.split()) + "\n")
    except OSError:
        pass


def clear_notices():
    """Take the guard's own warnings off the screen (in the background: the tick never waits on the shell)."""
    if DRY:
        return
    try:
        titles = list(dict.fromkeys(t for t in NOTICES.read_text(encoding="utf-8").splitlines() if t.strip()))
        NOTICES.unlink()
    except OSError:
        return

    def work():
        for t in titles:
            run(["omarchy-shell", "-q", "notifications", "dismiss", t])
    threading.Thread(target=work, daemon=True).start()


def sound_file(name: str) -> Path | None:
    for ext in ("ogg", "wav"):
        f = SHARE / "assets/sounds" / f"{name}.{ext}"
        if f.exists():
            return f
    return None


def play(name: str, times: int = 1, gap: float = 0.55, delay: float = 0.0):
    """Play a sound (optionally N strikes, like a clock) without blocking."""
    f = sound_file(name)
    if not f:
        return
    if DRY:
        log("DRY play", name, "x", times)
        return
    def strikes():
        time.sleep(delay)
        for i in range(times):
            if i:
                time.sleep(gap)
            try:
                subprocess.run(["pw-play", str(f)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)
            except Exception:  # noqa: BLE001 — no sound is not a reason to fail
                return
    threading.Thread(target=strikes, daemon=True).start()


class Drone:
    """The low hum of the last ten minutes."""
    def __init__(self):
        self.proc = None

    def start(self):
        if self.proc and self.proc.poll() is None:
            return
        f = sound_file("drone_loop")
        if not f or DRY:
            return
        try:
            self.proc = subprocess.Popen(["mpv", "--no-video", "--really-quiet", "--loop-file=inf", "--load-scripts=no", "--no-config", "--volume=70", str(f)],
                                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            self.proc = None   # no mpv: the hum is optional

    def stop(self):
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()
        self.proc = None


# -------------------------------------------------------------------- lines

_LINES: dict | None = None
_LINES_MTIME = 0.0
_LAST_PICK: dict[str, int] = {}

FALLBACK = {
    "escalation.t60": [{"title": "Falta una hora", "body": "Bajé la luz."}],
    "escalation.t30": [{"title": "Media hora", "body": "Me llevé el color."}],
    "escalation.t10": [{"title": "Diez minutos", "body": "Guarda."}],
    "escalation.t1": [{"title": "Uno", "body": "Suelta el teclado."}],
    "transition.advance": ["Cumpliste. Hoy cierro a las {new_cutoff}."],
    "negotiation.no_ai": ["No judge, no deal. Choose an AI by day, from 門."],
    "negotiation.limit": ["Three attempts. The gate is not a market stall."],
}


def language() -> str:
    """The Omarchy display language (~/.config/omarchy/language), mapped to
    the closest catalog we ship: es-MX → es-MX, else es, else en."""
    try:
        code = (Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config")) / "omarchy/language").read_text().strip()
    except OSError:
        code = ""
    code = code or "en"
    try:
        have = json.loads((SHARE / "i18n/index.json").read_text())
    except Exception:  # noqa: BLE001
        have = ["en", "es"]
    for c in (code, code.split("-")[0], "en", "es"):
        if c in have:
            return c
    return "en"


def weekdays() -> list[str]:
    w = lines().get("weekdays")
    return w if isinstance(w, list) and len(w) == 7 else ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]


def lines() -> dict:
    global _LINES, _LINES_MTIME
    f = SHARE / "i18n" / language() / "lines.json"
    try:
        m = f.stat().st_mtime
        if _LINES is None or (m, f) != _LINES_MTIME:
            data = json.loads(f.read_text())
            _LINES, _LINES_MTIME = (data if isinstance(data, dict) else {}), (m, f)
    except Exception:  # noqa: BLE001
        _LINES = _LINES or {}
    return _LINES or {}


# CLDR cardinal plural categories for whole counts (the same rules as Plural.js and dev/plural.py)
def _plural_within(v, lo, hi):
    return lo <= v <= hi


def plural_category(code: str, count: int) -> str:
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
        return "one" if n == 1 else "few" if _plural_within(n, 2, 4) else "other"
    if code == "pl":
        if n == 1: return "one"
        return "few" if _plural_within(n10, 2, 4) and not _plural_within(n100, 12, 14) else "many"
    if code in ("ru", "uk"):
        if n10 == 1 and n100 != 11: return "one"
        return "few" if _plural_within(n10, 2, 4) and not _plural_within(n100, 12, 14) else "many"
    if code in ("hr", "sr"):
        if n10 == 1 and n100 != 11: return "one"
        return "few" if _plural_within(n10, 2, 4) and not _plural_within(n100, 12, 14) else "other"
    if code == "sl":
        if n100 == 1: return "one"
        if n100 == 2: return "two"
        return "few" if _plural_within(n100, 3, 4) else "other"
    if code == "lt":
        if _plural_within(n100, 11, 19): return "other"
        return "one" if n10 == 1 else "few" if n10 >= 2 else "other"
    if code == "lv":
        if n10 == 0 or _plural_within(n100, 11, 19): return "zero"
        return "one" if n10 == 1 else "other"
    if code == "ro":
        if n == 1: return "one"
        return "few" if n == 0 or _plural_within(n100, 1, 19) else "other"
    if code == "ar":
        if n <= 2: return ["zero", "one", "two"][n]
        return "few" if _plural_within(n100, 3, 10) else "many" if _plural_within(n100, 11, 99) else "other"
    if code == "he":
        return "one" if n == 1 else "two" if n == 2 else "other"
    if code == "ga":
        if n <= 2: return "other" if n == 0 else "one" if n == 1 else "two"
        return "few" if _plural_within(n, 3, 6) else "many" if _plural_within(n, 7, 10) else "other"
    return "one" if n == 1 else "other"


def for_count(text, kw: dict):
    """A line whose words follow a count ({"count": "streak", "one": …, "other": …}): the form this
    language uses for that number. Anything else comes back as it was."""
    if not (isinstance(text, dict) and "count" in text):
        return text
    try:
        cat = plural_category(language(), int(kw.get(text["count"])))
    except (TypeError, ValueError):
        return None
    f = text.get(cat)
    return f if isinstance(f, str) else text.get("other") if isinstance(text.get("other"), str) else None


def _fill(text, kw: dict) -> str | None:
    import string
    text = for_count(text, kw)
    if not isinstance(text, str):
        return None
    try:
        names = [f for _, f, _, _ in string.Formatter().parse(text) if f]
    except ValueError:
        return None
    # an empty value can't fill a line ("One month, ." when no name was given): skip the variant
    if any(kw.get(n) in ("", None) for n in names):
        return None
    try:
        out = text.format(**kw)
    except (KeyError, IndexError, ValueError):
        return None
    return out


def pick(path: str, **kw):
    """Random variant at a dotted path of lines.json, never repeating the last
    one, skipping variants whose placeholders we can't fill. Returns a str or a
    {title, body} dict (formatted)."""
    node = lines()
    for part in path.split("."):
        node = node.get(part) if isinstance(node, dict) else None
        if node is None:
            break
    opts = node if isinstance(node, list) and node else FALLBACK.get(path, [path])
    idx = list(range(len(opts)))
    random.shuffle(idx)
    last = _LAST_PICK.get(path)
    if last in idx and len(idx) > 1:
        idx.remove(last)
        idx.append(last)
    for i in idx:
        o = opts[i]
        if isinstance(o, dict) and o.get("min_rank", 0) > int(kw.get("rank", 0) or 0):
            continue
        if isinstance(o, dict) and "title" in o:
            t, b = _fill(o.get("title", ""), kw), _fill(o.get("body", ""), kw)
            if t is not None and b is not None:
                _LAST_PICK[path] = i
                return {"title": t, "body": b}
        else:
            txt = o if isinstance(o, dict) and "count" in o else o.get("text", "") if isinstance(o, dict) else str(o)
            out = _fill(txt, kw)
            if out is not None:
                _LAST_PICK[path] = i
                return out
    return opts[0] if opts else ""


def say(glyph: str, path: str, urgency="normal", ms=9000, **kw):
    v = pick(path, **kw)
    if isinstance(v, dict) and v.get("title"):
        v["title"] = v["title"][:1].upper() + v["title"][1:]
    if isinstance(v, dict):
        notify(f"{glyph} {v['title']}", v["body"], urgency, ms)
    else:
        notify(f"{glyph} Monban", str(v), urgency, ms)


# -------------------------------------------------------------- negotiation

MAX_PLEAS = 3
HTTP_TIMEOUT = 12
# password managers by any part of their class ("org.keepassxc.KeePassXC", "org.gnome.World.Secrets", …)
# a private or incognito window, in the words browsers use for it in the languages Monban speaks
# (a title dropped by mistake costs nothing; one sent by mistake can't be taken back)
PRIVATE_TITLE_WORDS = ("priva", "privé", "prywat", "soukrom", "súkrom", "zasebn",
                       "incognito", "incógnito", "inkognito", "anonym", "anônim", "anonim", "anónim", "gizli",
                       "инкогнито", "секрет", "приват", "інкогніто", "נסתר", "פרטי", "خصوصی", "خاص",
                       "ناشناس", "التصفح المتخفي", "गुप्त", "निजी", "ส่วนตัว", "ไม่ระบุตัวตน", "riêng tư", "ẩn danh",
                       "シークレット", "プライベート", "无痕", "無痕", "隐身", "隱身", "隐私", "隱私", "시크릿", "비공개")
PRIVATE_CLASSES = ("1password", "keepass", "bitwarden", "seahorse", "lastpass", "enpass", "protonpass", "proton-pass",
                   "proton.pass", "passwordsafe", "world.secrets", "kwallet", "keeper", "dashlane", "nordpass")


def norm(text: str) -> str:
    t = unicodedata.normalize("NFD", text.lower())
    out, base = [], ""
    for c in t:
        cat = unicodedata.category(c)
        if cat[0] == "M":
            # accents on Latin/Greek/Cyrillic go (people skip them); Indic/Thai/Arabic marks are letters
            if base and ord(base) < 0x0530:
                continue
            out.append(c)
            continue
        base = c
        out.append(c if c.isalnum() or c.isspace() else " ")
    return " ".join(unicodedata.normalize("NFC", "".join(out)).split())


NO_SPACES = re.compile(r"[\u0E00-\u0EFF\u1000-\u109F\u1780-\u17FF\u2E80-\u9FFF\uF900-\uFAFF\uFF66-\uFF9F]")


KEYWORD_ANGER = {"gracias": 0, "perdon": 1, "me_caes_bien": 1, "quien_eres": 2, "como_te_llamas": 2,
                 "que_hay_detras": 2, "por_favor": 3, "abre": 5, "insulto": 9, "conjuro": 10}


def keyword_reply(text: str, used: list[str]) -> tuple[str, str] | None:
    """Fixed answers that skip the model (lines.json → keyword_replies)."""
    kr = lines().get("keyword_replies", {})
    n = norm(text)
    words = n.split()
    for key, spec in kr.items():
        if key.startswith("_") or key in used or not isinstance(spec, dict):
            continue
        for pat in spec.get("match", []):
            p = norm(pat)
            if NO_SPACES.search(p):
                # no word boundaries to count: the message must be (about) just the keyword
                whole = p in n and len(n.replace(" ", "")) <= len(p.replace(" ", "")) + 2
                if whole:
                    return key, random.choice(spec.get("replies") or ["..."])
                continue
            # whole words of a short message: "cómputo" is not "puto", "Gedanken" is not "danke";
            # anything longer is a real plea and goes to the judge, who reads insults and tricks in context
            if p and len(words) <= 4 and (" %s " % p) in (" %s " % n):
                return key, random.choice(spec.get("replies") or ["..."])
    return None


# ------------------------------------------------------------------- the judge
# Two ways to give Monban a mind (config [ia] motor), both optional:
#   agente     → the coding agent Omarchy already has (omarchy-default-agent;
#                Claude Code for now), run headless with every tool switched off
#   openrouter → an OpenRouter key in ~/.config/monban/openrouter.key
#   ninguno    → no AI: fixed lines and no extra minutes
# Whatever answers, the code clamps the minutes afterwards; the model only
# chooses inside the cap. With none, the offline lines answer.
PROMPT_FILE = SHARE / "assets/prompt/system.txt"
ANSWER_SCHEMA = {
    "type": "object",
    "properties": {
        "minutes": {"type": "integer"},
        "verdict": {"type": "string", "enum": ["grant", "partial", "deny"]},
        "anger": {"type": "integer"},
        "reply": {"type": "string"},
    },
    "required": ["minutes", "verdict", "anger", "reply"],
    "additionalProperties": False,
}
OPENROUTER_MODEL = "deepseek/deepseek-v4.1-flash-1017"
AGENT_TIMEOUT = 45


_AGENT = {"name": "", "at": -1e9}


def default_agent() -> str:
    """omarchy-default-agent, asked at most every 10 minutes."""
    if time.monotonic() - _AGENT["at"] > 600:
        name = run(["omarchy-default-agent"]).strip()
        # named but not installed is no judge: every plea would fail and still cost an attempt
        _AGENT.update(name=name if name and shutil.which(name) else "", at=time.monotonic())
    return _AGENT["name"]


def ai_backend(cfg: dict) -> str:
    want = str(cfg.get("ia", {}).get("motor", "auto"))
    if want == "auto":
        if (CONFIG_PATH.parent / "openrouter.key").exists():
            return "openrouter"
        if default_agent() in AGENTS:
            return "agente"
        return "ninguno"
    return want if want in ("agente", "openrouter", "ninguno") else "ninguno"


def language_name(code: str) -> str:
    """'ja' → 'Japanese (日本語)', from Omarchy's own list of languages."""
    try:
        f = Path(os.environ.get("OMARCHY_PATH", "/usr/share/omarchy")) / "default/i18n/locales.json"
        info = json.loads(f.read_text()).get(code) or {}
    except (OSError, ValueError):
        info = {}
    eng, native = info.get("englishName"), info.get("name")
    if eng:
        return eng if not native or native == eng else "%s (%s)" % (eng, native)
    return {"es": "Spanish (Español)", "en": "English"}.get(code, code)


def system_prompt(name: str, lang: str) -> str:
    # the name is the user's own text: it goes to the judge as data (context.name), never as instructions
    base = PROMPT_FILE.read_text().replace("{name}", "quien aparece como `name` en el contexto")
    # the persona is written in Spanish: say the reply language by name, in English,
    # or a bare code like "en" reads as the Spanish word for "in"
    return base + ("\n\nLANGUAGE: write `reply` in %s, always, whatever language the plea, the "
                   "context or these instructions are written in. JSON keys and enum values stay as they are." % language_name(lang))


def _inert(text: str) -> str:
    """User text can't close or open a tag of the prompt (window titles, a name, a plea)."""
    return str(text).replace("<", "‹").replace(">", "›")


def plea_turn(text) -> str:
    return "<suplica>\n%s\n</suplica>" % _inert(str(text)[:600])


def user_turn(payload: dict) -> str:
    return "<contexto>\n%s\n</contexto>\n%s" % (
        _inert(json.dumps(payload.get("context", {}), ensure_ascii=False, indent=1)), plea_turn(payload.get("plea", "")))


def parse_answer(raw) -> dict:
    v = raw
    if isinstance(v, str):
        m = re.search(r"\{.*\}", v, re.S)
        if not m:
            raise ValueError("no json in answer")
        v = json.loads(m.group(0))
    if not isinstance(v, dict) or not isinstance(v.get("reply"), str):
        raise ValueError("bad answer")
    return {"minutes": int(v.get("minutes") or 0), "verdict": str(v.get("verdict", "")),
            "anger": int(v.get("anger") or 0), "reply": v["reply"][:320]}


def call_openrouter(payload: dict, cfg: dict) -> dict:
    key = (CONFIG_PATH.parent / "openrouter.key").read_text().strip()
    if not re.fullmatch(r"[A-Za-z0-9_.-]{20,200}", key, re.ASCII):
        # the same check as monban-setkey; never let a malformed key reach an error message
        raise ValueError("openrouter.key does not hold a single key")
    ctx = payload.get("context", {})
    msgs = [{"role": "system", "content": system_prompt(ctx.get("name", ""), language())}]
    for t in payload.get("turns", [])[-12:]:
        mine = t.get("role") == "assistant"
        msgs.append({"role": "assistant" if mine else "user",
                     "content": str(t.get("content", ""))[:1200] if mine else plea_turn(t.get("content", ""))})
    msgs.append({"role": "user", "content": user_turn(payload)})
    body = {"model": cfg.get("ia", {}).get("modelo") or OPENROUTER_MODEL, "messages": msgs, "max_tokens": 600,
            "temperature": 0.85, "provider": {"data_collection": "deny"},
            "response_format": {"type": "json_schema", "json_schema": {"name": "verdict", "strict": True, "schema": ANSWER_SCHEMA}}}
    req = urllib.request.Request("https://openrouter.ai/api/v1/chat/completions", data=json.dumps(body).encode(),
                                 headers={"content-type": "application/json", "authorization": "Bearer " + key,
                                          "user-agent": "monban/1.0", "x-title": "Monban"}, method="POST")
    # the timeout is per read: an answer that drips in byte by byte would hold the plea (and every
    # plea after it) forever, so the whole answer gets a deadline and a size limit too
    deadline, buf = time.monotonic() + 2 * HTTP_TIMEOUT, b""
    with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT) as r:
        while chunk := r.read1(65536):
            buf += chunk
            if len(buf) > 4 << 20:
                raise ValueError("the judge's answer is too long")
            if time.monotonic() > deadline:
                raise TimeoutError("the judge's answer took too long")
    out = json.loads(buf.decode())
    # OpenRouter reports what goes wrong after it accepted the request (a provider down or timing
    # out, no content generated) in a 200 body: the same outage as a 502, not a judge that refused
    ch = (out.get("choices") or [None])[0] if isinstance(out, dict) else None
    err = (out.get("error") if isinstance(out, dict) else None) or (ch.get("error") if isinstance(ch, dict) else None)
    content = ((ch.get("message") or {}).get("content") if isinstance(ch, dict) else None)
    if err or not isinstance(content, str) or not content.strip():
        code = err.get("code") if isinstance(err, dict) else None
        code = code if isinstance(code, int) and not isinstance(code, bool) and 400 <= code <= 599 else 502
        raise urllib.error.HTTPError(req.full_url, code, "error in a 200 answer", None, None)
    return parse_answer(content)


AGENTS = ("claude",)   # agents that can run with no tools at all; others would let a plea read files


def agent_command(agent: str, system: str, prompt: str) -> list[str] | None:
    """A one-shot, tool-less run of the user's coding agent."""
    if agent == "claude":
        return ["claude", "-p", "--model", "haiku", "--tools", "", "--strict-mcp-config", "--no-session-persistence",
                "--setting-sources", "", "--output-format", "json", "--system-prompt", system,
                "--json-schema", json.dumps(ANSWER_SCHEMA)]      # the prompt goes on stdin
    return None


def call_agent(payload: dict) -> dict:
    agent = default_agent()
    ctx = payload.get("context", {})
    # his own earlier replies are inert too: one that echoed a plea's tags would forge a block
    history = "".join("\n[Monban] %s" % _inert(str(t.get("content", ""))[:600]) if t.get("role") == "assistant"
                      else "\n[usuario] " + plea_turn(t.get("content", ""))
                      for t in payload.get("turns", [])[-8:])
    prompt = ("Conversación previa de esta noche:%s\n\n" % history if history else "") + user_turn(payload)
    cmd = agent_command(agent, system_prompt(ctx.get("name", ""), language()), prompt)
    if not cmd:
        raise RuntimeError("agente no soportado: %r" % agent)
    RUN_DIR.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=RUN_DIR) as tmp:   # an empty, private working dir per question
        p = subprocess.run(cmd, input=prompt, capture_output=True, text=True, timeout=AGENT_TIMEOUT, cwd=tmp)
    d = json.loads(p.stdout)
    if d.get("is_error"):
        raise RuntimeError("claude: " + str(d.get("result"))[:200])
    return parse_answer(d.get("structured_output") or d.get("result", ""))


def transient(e) -> bool:
    """A network hiccup or a server outage earns the offline grace once; a judge that refuses
    (401/402/403), is misconfigured (400/404, no key, no agent) or answers garbage doesn't."""
    if isinstance(e, urllib.error.HTTPError):
        return e.code in (408, 429) or e.code >= 500       # 408: OpenRouter's own "request timed out"
    return isinstance(e, (urllib.error.URLError, TimeoutError, socket.timeout, ConnectionError, subprocess.TimeoutExpired))


def call_ai(payload: dict, cfg: dict) -> dict:
    b = ai_backend(cfg)
    if b == "openrouter":
        return call_openrouter(payload, cfg)
    if b == "agente":
        return call_agent(payload)
    raise RuntimeError("sin IA configurada")


# ------------------------------------------------------------------- daemon

class Daemon:
    def __init__(self):
        RESTART_MARK.unlink(missing_ok=True)   # a mark is for the guard being stopped, never for a later one
        self.cfg = load_config()
        try:
            self.cfg_mtime = CONFIG_PATH.stat().st_mtime
        except OSError:
            self.cfg_mtime = 0
        self.h = load_history()
        # what a reboot needs to bring the guard back: its own code and its service file
        self.own_is_runtime = False
        try:
            self.own_src = Path(__file__).read_bytes()
            self.own_is_runtime = Path(__file__).resolve() == (SHARE / "daemon/monban.py").resolve()
        except (OSError, RuntimeError):
            self.own_src = b""
        try:                                     # bytes: a service file that isn't UTF-8 must not stop the guard
            self.unit_text = UNIT_PATH.read_bytes() if UNIT_PATH.is_file() else b""
        except OSError:
            self.unit_text = b""
        # the zone the guard keeps: a restart (log out, reboot) at night must not pick up a new one
        if not isinstance(self.h.get("zone"), str) and system_zone():
            self.h["zone"] = system_zone()
        use_zone(self.h.get("zone"))
        self.seal_settings()
        self.cfg = self.effective_cfg(self.cfg)
        if self.h.get("setup") and not self.h.get("goal_floor"):
            # contracts sealed before the goal was floored at 21:00: take the difference off the
            # offset, so tonight's cut stays exactly where it was. Friday and Saturday add their extra
            # to the floored goal now: the same difference comes off that extra (queued values too),
            # or their cut would move later by it (at once when the offset can't absorb it, and for
            # good at the end of the road)
            sh, sm = hm(self.cfg["horario"]["dormir"])
            raw = (sh * 60 + sm - 720) % 1440 - self.cfg["horario"]["relajacion_min"]     # noon-based
            lift = max(0, 540 - raw)                                                          # 21:00 = 540
            self.h["offset_min"] = max(0, self.h["offset_min"] - lift)
            if lift:
                st = self.h.setdefault("settings", {})
                st["fin_de_semana_extra_min"] = max(0, self.cfg["horario"]["fin_de_semana_extra_min"] - lift)
                for p in self.h.get("pending", []):
                    if p.get("name") == "fin_de_semana_extra_min" and _int(p.get("value")):
                        p["value"] = max(0, p["value"] - lift)
                self.cfg = self.effective_cfg(self.cfg)
            self.h["goal_floor"] = True
            self.dirty = True
        self.fx = Effects()
        self.drone = Drone()
        self.results: "queue.Queue[tuple]" = queue.Queue()
        self.nego: dict = {"id": 0, "status": "idle"}
        self.demo: dict | None = None
        self.demo_epoch = 0
        self.saved_at = 0.0
        self.saved_t = None                   # the wall time of that save
        self.judge_status: dict | None = None
        self.closed_at = 0.0
        self.hold_close_until = 0.0       # a plea asked before the cut is still with the judge
        self.guarded_at = 0.0
        self.last_phase = None
        self.dirty = False
        self.stopping = False
        RUN_DIR.mkdir(parents=True, exist_ok=True)
        try:
            SOCK_PATH.unlink()
        except FileNotFoundError:
            pass
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        self.sock.bind(str(SOCK_PATH))
        self.sock.settimeout(1.0)
        self.check_desertion()

    # someone stopped us while the gate was closed?
    def check_desertion(self):
        info = self.h.get("running")
        if info and info.get("phase") not in (None, "dia") and (not info.get("clean_stop") or info.get("planned")):
            gap = now().timestamp() - parse(info["t"]).timestamp()     # real seconds: not the DST jump
            # the whole machine went down after our last tick (battery died, frozen laptop, power cut):
            # nobody stopped the guard, and a reboot brings the gate straight back
            if not info.get("clean_stop") and booted_after(parse(info["t"])):
                gap = 0
            if gap > (60 if info.get("clean_stop") else 180):
                # could be a suspend/shutdown; we only call it desertion if the
                # gate was up and we come back within the same night still in it
                ph, key, c, w = phase_at(self.cfg, self.h, now())
                if ph != "dia" and key == info.get("night"):
                    rec = night_record(self.h, key)
                    if not rec["deserter"]:
                        rec["deserter"] = True
                        add_event(self.h, "desercion", night=key, gap_s=int(gap))
                        log("deserción detectada", key)
        self.dirty = True

    def reload_config(self):
        try:
            m = CONFIG_PATH.stat().st_mtime
        except FileNotFoundError:
            return
        except OSError:
            own_dir(CONFIG_PATH.parent)
            return
        if m != self.cfg_mtime:
            self.cfg, self.cfg_mtime = self.effective_cfg(load_config()), m
            log("config recargada (el horario sellado no cambia desde el archivo)")

    def vars(self, t, key, c, w) -> dict:
        """Values for line placeholders."""
        cfg, h = self.cfg, self.h
        rec = h["nights"].get(key, {})
        dias = weekdays()
        left = max(0, int(c.timestamp() - t.timestamp()))
        return {
            "name": cfg.get("usuario", {}).get("nombre", ""),
            "cutoff": c.strftime("%H:%M"), "new_cutoff": c.strftime("%H:%M"),
            "target_cutoff": target_cutoff(cfg, key).strftime("%H:%M"),
            "wake": w.strftime("%H:%M"), "time": t.strftime("%H:%M"),
            "minutes": left // 60, "remaining": "%d:%02d" % (left // 60, left % 60),
            "streak": h["streak"], "best_streak": h.get("best_streak", h["streak"]),
            "debt": rec.get("debt_min", 0), "weekday": dias[dt.date.fromisoformat(key).weekday()],
            "budget_left": weekly_budget(cfg, h) - week_used(h, key), "budget_total": weekly_budget(cfg, h),
            "rank": self.rank()[0], "rank_title": self.rank()[1], "step": cfg["transicion"]["paso_min"],
            "reset_weekday": dias[0],          # the weekly budget starts over on Monday
            "steps_left": -(-h["offset_min"] // max(1, cfg["transicion"]["paso_min"])),
        }

    def deliver_news(self, kw: dict):
        """Progress news is told with the T-60 warning (never in the morning)."""
        if self.demo:
            return                              # the real T-60 tells it; the demo would tell it twice
        news = self.h.pop("news", [])
        # nights with no T-60 (the lid closed early) pile news up: tell each once, and only the newest streak
        last_streak = next((p for p in reversed(news) if p.startswith("streak.")), None)
        news = list(dict.fromkeys(p for p in news if not p.startswith("streak.") or p == last_streak))
        told = self.h.pop("news_vars", {})
        delay = 4
        for path in news:
            v = pick(path, **({**kw, "streak": self.h.get("broken_streak", kw.get("streak"))} if path == "streak.broken"
                              else {**kw, **told.get(path, {})}))
            if isinstance(v, dict):
                title, body = v["title"], v["body"]
            else:
                title, body = "Monban", str(v)
            gold = path.startswith("streak.") and path != "streak.broken"
            cmd = ["sh", "-c", 'sleep "$0"; shift; exec "$@"', str(delay), "_"] \
                + notify_argv(("門 " if not gold else "開 ") + title, body, ms=12000)
            if not DRY:
                subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            delay += 5
        self.dirty = True

    # Schedule settings are SEALED in the history once set up. The config file
    # no longer moves them: the only way is through the daemon, where anything
    # stricter applies at once and anything looser waits LOOSEN_DAYS days.
    LOOSEN_DAYS = 1
    SEALED = {
        # name: (section, type, stricter-when)
        "dormir": ("horario", str, "earlier"),
        "despertar": ("horario", str, "earlier"),   # anchor wake time: sleeping in is the loose side
        "relajacion_min": ("horario", int, "bigger"),
        "fin_de_semana_extra_min": ("horario", int, "smaller"),
        "fin_de_semana_despertar_extra_min": ("horario", int, "smaller"),
        "paso_min": ("transicion", int, "bigger"),
        "tregua_min": ("panico", int, "smaller"),
    }

    MIN_SLEEP_H = 7   # never let "stricter" mean less than 7 h in bed

    def pending_or_set(self, name: str):
        q = [p["value"] for p in self.h.get("pending", []) if p["name"] == name]
        return q[-1] if q else self.h.get("settings", {}).get(name, self.cfg["horario"][name])

    SLEEP_NAMES = ("dormir", "despertar", "fin_de_semana_extra_min", "fin_de_semana_despertar_extra_min")

    def sleep_windows(self, change: dict | None = None) -> tuple[int, int]:
        """Minutes in bed on a weeknight and on a Friday/Saturday, with what's queued for tomorrow
        (and `change`) applied."""
        cur = {n: self.h.get("settings", {}).get(n, self.cfg["horario"][n]) for n in self.SLEEP_NAMES}
        for p in self.h.get("pending", []):        # what's queued for tomorrow counts too
            if p["name"] in cur:
                cur[p["name"]] = p["value"]
        cur.update(change or {})
        # on a 15:00-based day bedtime (20–04) comes before wake (03–14): no modulo, no wrap
        day = lambda x: (hm(x)[0] * 60 + hm(x)[1] - 900) % 1440
        bed, wake = day(cur["dormir"]), day(cur["despertar"])
        weekend_wake = min(wake + int(cur["fin_de_semana_despertar_extra_min"]), day("14:30"))
        return wake - bed, weekend_wake - (bed + int(cur["fin_de_semana_extra_min"]))

    def sleep_window_ok(self, name: str, v, strict: bool = False) -> bool:
        """At least 7 h in bed, weekends too. A contract already under it may still move toward it
        (unless strict: a dependency check after a cancel)."""
        need = self.MIN_SLEEP_H * 60
        new = self.sleep_windows({name: v})
        if strict:
            return all(x >= need for x in new)
        old = self.sleep_windows()
        return all(x >= need or x >= o for x, o in zip(new, old))

    def effective_cfg(self, cfg: dict) -> dict:
        """Once sealed, the file only names you and picks the AI: every rule
        comes from the sealed copy in the history, then the panel's settings."""
        if hasattr(self, "h") and self.h.get("setup") and self.h.get("rules"):
            base = tomllib.loads(DEFAULT_CONFIG)
            for sec in RULE_SECTIONS:
                base[sec].update(self.h["rules"].get(sec, {}))
            base["usuario"], base["ia"] = cfg.get("usuario", {}), cfg.get("ia", {})
            cfg = coerce(base)
        sealed = self.h.get("settings") if hasattr(self, "h") and self.h.get("setup") else None
        if sealed:
            for name, val in sealed.items():
                if name in self.SEALED:
                    cfg.setdefault(self.SEALED[name][0], {})[name] = val
        cfg = coerce(cfg)
        # By night the judge is the one chosen by day, whichever way the config is rebuilt (an edited
        # file, a restart, the end of a demo): the panel can't switch it then, nor can these.
        # The name and "send window names" still follow the file.
        day = self.h.get("ia_day") if hasattr(self, "h") and self.h.get("setup") else None
        if day and hasattr(self, "cfg") and not self.can_edit(now()):
            for k in ("motor", "modelo"):
                if k in day:
                    cfg.setdefault("ia", {})[k] = day[k]
                else:
                    cfg.setdefault("ia", {}).pop(k, None)
            self.ia_frozen = True
        return cfg

    def seal_rules(self):
        raw = load_config()
        self.h["rules"] = {sec: raw[sec] for sec in RULE_SECTIONS}
        self.dirty = True

    def seal_settings(self):
        if not self.h.get("setup"):
            return                                   # nothing is sealed before the contract
        if "rules" not in self.h:
            self.seal_rules()
        if "settings" not in self.h:
            raw = load_config()
            self.h["settings"] = {n: raw[sec][n] for n, (sec, _, _) in self.SEALED.items() if n in raw.get(sec, {})}
            self.dirty = True

    def can_edit(self, t) -> bool:
        """Settings only change by day: never while the night is running."""
        ph, *_ = phase_at(self.cfg, self.h, t)
        if self.h.get("contract_restored") == t.date().isoformat():
            return False
        return ph == "dia" and not (20 <= t.hour or t.hour < 8)

    def follow_zone(self, z: str, t: dt.datetime):
        """A new system zone, seen by day. East (the clock jumps ahead) is stricter: at once, if it's day
        there too. West (the clock goes back, a later night) is looser: from tomorrow, like any loosening."""
        old = self.h.get("zone")
        if not old:
            self.h["zone"] = z
            self.dirty = True
            return
        _, k_old, c_old, _ = self.night_at(t)          # tonight, as the old zone sees it
        use_zone(z)
        t2 = now()
        west = t2 < t - dt.timedelta(minutes=1)
        pend = self.h.get("zone_pending") if isinstance(self.h.get("zone_pending"), dict) else {}
        due = pend.get("name") == z and pend.get("applyOn", "~") <= t2.date().isoformat()
        if self.can_edit(t2) and (not west or due):
            self.h["zone"] = z
            self.h.pop("zone_pending", None)
            if t2 >= c_old and not night_record(self.h, k_old)["evaluated"]:
                # a jump east past tonight's cut skips that night: it counts neither way (a flight
                # loses a night; a menu must not win one)
                night_record(self.h, k_old)["zone_skip"] = True
            add_event(self.h, "zona", zone=z)
            log("zona horaria:", old, "→", z)
            self.dirty = True
        else:
            use_zone(old)
            if west and pend.get("name") != z:
                # tomorrow where you are now: it is compared with the new zone's date (t2), never the old one's
                self.h["zone_pending"] = {"name": z, "applyOn": (t2.date() + dt.timedelta(days=1)).isoformat()}
                self.dirty = True

    def night_at(self, t):
        """Like phase_at, but by day it means the night that comes, not the one gone."""
        ph, key, c, w = phase_at(self.cfg, self.h, t)
        if ph == "dia":
            key = self.upcoming_key(t)
            c, w = cutoff(self.cfg, self.h, key), wake_time(self.cfg, key)
        return ph, key, c, w

    def upcoming_key(self, t) -> str:
        k = night_key(t)
        # after midnight the night is still running until wake; after wake, tonight is the next one
        w = parse(self.h["nights"].get(k, {}).get("wake_seen")) or wake_time(self.cfg, k)
        if t.hour < NIGHT_BOUNDARY_HOUR and (t >= w or k < self.h.get("first_night", "")):
            k = (dt.date.fromisoformat(k) + dt.timedelta(days=1)).isoformat()
        return k

    def set_start_cutoff(self, hhmm: str, key: str, t: dt.datetime | None = None):
        h_, m_ = hm(hhmm)
        d = dt.date.fromisoformat(key)
        cut = dt.datetime.combine(d + dt.timedelta(days=1) if h_ < 15 else d, dt.time(h_, m_))
        first = not self.h["setup"]
        # target_cutoff includes the weekend extra; extensions and debt stay out of it. The first
        # time, the time given is a habit ("when you really shut down lately"), not a Friday's:
        # the road starts from the weekday goal, whatever day it's sealed on
        tgt = target_cutoff(self.cfg, key)
        if first and is_weekend_night(key):
            tgt -= dt.timedelta(minutes=self.cfg["horario"]["fin_de_semana_extra_min"])
        off = max(0, round((cut - tgt).total_seconds() / 60 / 5) * 5)
        if not first:
            off = min(off, self.h["offset_min"])     # rounding to 5 must never move the cut later
        if first:
            self.seal_rules()
            self.h.pop("settings", None)
            self.h.pop("pending", None)
        self.h.update(setup=True, offset_min=off)
        if first:
            self.seal_settings()                     # the answers of this seal, not of an earlier attempt
            self.cfg = self.effective_cfg(load_config())
            self.h.update(mode="transicion", at_target=0, first_night=key, goal_floor=True,
                          ia_day={k: v for k, v in self.cfg.get("ia", {}).items() if k in ("motor", "modelo")})
            # sealing late at night must not drop the gate on unsaved work: at least an hour,
            # for tonight only (the road itself starts from the time given)
            tonight = cutoff(self.cfg, self.h, key)
            if t is not None and tonight < t + dt.timedelta(minutes=60):
                soon = t + dt.timedelta(minutes=60)
                soon = soon.replace(second=0, microsecond=0) + dt.timedelta(minutes=(5 - soon.minute % 5) % 5)
                night_record(self.h, key)["setup_grace_min"] = int((soon - tonight).total_seconds() // 60)
        self.h.setdefault("baseline_cutoff", hhmm)
        self.h.setdefault("baseline_offset", off)    # where the road started, kept past the bounded event log
        add_event(self.h, "setup", cutoff=hhmm, offset_min=off)
        log("apagar hoy:", hhmm, "offset", off)

    @staticmethod
    def _clock(v: str) -> int:
        """HH:MM as minutes on a night axis (noon = 0), so 23:00 < 01:00."""
        h_, m_ = hm(v)
        return (h_ * 60 + m_ - 720) % 1440

    def is_stricter(self, name: str, old, new) -> bool:
        if name in ("despertar", "fin_de_semana_despertar_extra_min") and new != old:
            return False      # earlier opens the gate sooner, later drifts: either way, tomorrow
        how = self.SEALED[name][2]
        if self.SEALED[name][1] is str:
            old, new = self._clock(old), self._clock(new)
        return {"earlier": new <= old, "later": new >= old, "bigger": new >= old, "smaller": new <= old}[how]

    def apply_setting(self, name: str, value, t):
        """Change a sealed setting without moving tonight's cutoff: the goal is
        where you're going, not where you are."""
        key = self.upcoming_key(t)
        before = cutoff(self.cfg, self.h, key)
        self.h["settings"][name] = value
        self.cfg = self.effective_cfg(load_config())
        if name in ("dormir", "relajacion_min") and self.h["setup"]:
            after = cutoff(self.cfg, self.h, key)
            self.h["offset_min"] = max(0, self.h["offset_min"] + round((before - after).total_seconds() / 60))
            if self.h["offset_min"] > 0 and self.h["mode"] != "transicion":
                # a stricter goal while holding the old one: walk to it again (maintenance never moves)
                self.h.update(mode="transicion", at_target=0, strict=False)
                add_event(self.h, "nueva_meta", offset_min=self.h["offset_min"])
        add_event(self.h, "ajuste", name=name, value=value)
        log("ajuste:", name, "=", value)

    def set_option(self, name: str, value: str, t):
        if isinstance(value, str) and HHMM.match(value.strip()):
            try:
                value = "%02d:%02d" % hm(value)
            except ValueError:
                pass
        if name == "cancel":      # dropping a queued loosening only makes things stricter: any hour
            if self.demo:
                return            # the demo runs on a copy: a cancel there would come back at Ctrl+Q
            self.h["pending"] = [p for p in self.h.get("pending", []) if p["name"] != value]
            # what is still queued may have been allowed only because of what was just dropped (a later
            # wake let a later bedtime or a longer weekend through): drop those too, newest first
            q, self.h["pending"] = self.h["pending"], []
            sealed = self.sleep_windows()                    # the contract as it stands, nothing queued
            self.h["pending"] = q
            need = self.MIN_SLEEP_H * 60
            def without(p):                                  # the windows if p were dropped as well
                q = self.h["pending"]
                self.h["pending"] = [x for x in q if x is not p]
                try:
                    return self.sleep_windows()
                finally:
                    self.h["pending"] = q
            while not all(x >= need or x >= o for x, o in zip(self.sleep_windows(), sealed)):
                now_w = self.sleep_windows()
                # only what takes sleep away is a suspect (a later wake only adds it)
                sleepy = [p for p in self.h["pending"] if p["name"] in self.SLEEP_NAMES
                          and any(a > b for a, b in zip(without(p), now_w))]
                if not sleepy:
                    break
                self.h["pending"].remove(sleepy[-1])
                log("cancelado también:", sleepy[-1]["name"], "(sin él quedaban menos de", self.MIN_SLEEP_H, "h)")
            return
        if not self.can_edit(t) and self.h["setup"]:
            self.h["last_refusal"] = iso(t)
            log("cambio rechazado (es de noche):", name, value)
            return
        if name == "start":
            # the first seal happens before any wake time exists: from 06:00 on, "tonight" is today's
            key = self.upcoming_key(t) if self.h["setup"] else (t - dt.timedelta(hours=6)).date().isoformat()
            soon = t + dt.timedelta(minutes=60)
            soon = soon.replace(second=0, microsecond=0) + dt.timedelta(minutes=(5 - soon.minute % 5) % 5)
            if not self.h["setup"] and soon > wake_time(self.cfg, key) - dt.timedelta(hours=1):
                # before 06:00 the running night is tonight only if an hour from now still fits before its
                # last possible cut (wake - 1 h): otherwise the gate would fall at once. Start with the next.
                key = (dt.date.fromisoformat(key) + dt.timedelta(days=1)).isoformat()
            # tonight's planned time, without minutes won or owed
            cur = (target_cutoff(self.cfg, key) + dt.timedelta(minutes=self.h["offset_min"])).strftime("%H:%M")
            # tonight's cutoff can only move EARLIER (later is negotiated, not configured)
            try:
                hm(value)
            except ValueError:
                return
            wake = self.cfg["horario"]["despertar"]
            # on the noon-based axis a wake at 12:00 or later belongs to the next day
            wake_n = night_min(wake) + (1440 if hm(wake)[0] >= 12 else 0)
            if not in_range(value, "18:00", "06:00") or night_min(value) > wake_n - 60:
                log("hora de inicio fuera de rango:", value)
                return
            if not self.h["setup"] or self._clock(value) <= self._clock(cur):
                self.set_start_cutoff(value, key, t)
            return
        if name == "earlier":
            # "close N min earlier": move the plan itself. The time on screen already has
            # tonight's debt and extensions in it; starting from it counted them twice.
            try:
                n = int(value)
            except ValueError:
                return
            if self.h["setup"] and 5 <= n <= 120 and self.h["offset_min"] > 0:
                self.h["offset_min"] = max(0, self.h["offset_min"] - n)
                add_event(self.h, "adelanto_manual", offset_min=self.h["offset_min"])
                log("adelanto manual:", n, "min, offset", self.h["offset_min"])
            return
        if name not in self.SEALED:
            return
        if not self.h.get("setup"):
            log("sin contrato todavía: las reglas se eligen al sellarlo")   # the seal takes the setup's answers
            return
        typ = self.SEALED[name][1]
        try:
            v = typ(value)
            if typ is str:
                hm(v)
        except (ValueError, TypeError):
            return
        if typ is int:
            lo, hi = LIMITS.get(name, (0, 1440))
            if not lo <= v <= hi:
                log("ajuste fuera de rango:", name, v)
                return
        elif name in TIME_RANGES and not in_range(v, *TIME_RANGES[name]):
            log("hora fuera de rango:", name, v)
            return
        old = self.h["settings"].get(name, self.cfg[self.SEALED[name][0]][name])
        if name in self.SLEEP_NAMES and not self.sleep_window_ok(name, v):
            log("rechazado: menos de", self.MIN_SLEEP_H, "h de sueño:", name, v)
            return
        pend = [p for p in self.h.get("pending", []) if p["name"] != name]
        if self.is_stricter(name, old, v):
            self.apply_setting(name, v, t)
        else:
            on = (t.date() + dt.timedelta(days=self.LOOSEN_DAYS)).isoformat()
            pend.append({"name": name, "value": v, "from": old, "applyOn": on})
            add_event(self.h, "aflojar_pedido", name=name, value=v, apply_on=on)
            log("aflojar en espera:", name, v, "→", on)
        self.h["pending"] = pend

    def apply_due(self, t):
        """Loosening requests whose waiting period is over (by day only)."""
        if not self.can_edit(t):
            return
        due = [p for p in self.h.get("pending", []) if p["applyOn"] <= t.date().isoformat()]
        if due and t.hour < NIGHT_BOUNDARY_HOUR:
            # the night that just ended keeps the wake it had, even if the guard never saw it start
            # (lid closed before T-60): a later wake applied now must not close its gate again
            rec = night_record(self.h, night_key(t))
            if not rec.get("wake_seen"):
                rec["wake_seen"] = iso(phase_at(self.cfg, self.h, t)[3])
        for p in due:
            self.apply_setting(p["name"], p["value"], t)
        if due:
            self.h["pending"] = [p for p in self.h["pending"] if p not in due]
            self.dirty = True

    # ---------------------------------------------------------- negotiation
    def stage(self, t) -> tuple[str, int, dt.datetime]:
        """Where in the night we are, and the most the code will ever give."""
        ph, key, c, w = phase_at(self.cfg, self.h, t)
        if ph == "dia":
            key, c = self.night_at(t)[1:3]     # by day: tonight's cut, not last night's
        mins = (c - t).total_seconds() / 60
        if ph in ("cerrado", "tregua"):
            return "after", 15, c
        # before the cut, minutes move the cut, and cutoff() never puts it past wake - 1 h:
        # never promise (nor charge to the week and to tomorrow) minutes that can't move it
        room = max(0, int((wake_time(self.cfg, key) - dt.timedelta(hours=1) - c).total_seconds() // 60))
        if ph == "dia" and 8 <= t.hour < 20:
            return "early", min(60, room), c
        if mins > 60:
            return "evening", min(45, room), c
        if mins > 10:
            return "winddown", min(30, room), c
        return "last_call", min(20, room), c

    def rank(self) -> tuple[int, str]:
        best = (0, "desvelado")
        for r in lines().get("ranks", []) if isinstance(lines().get("ranks"), list) else []:
            if isinstance(r, dict) and self.h["streak"] >= r.get("min_streak", 0):
                best = (r.get("id", 0), str(r.get("title", "")).replace("{name}", self.cfg["usuario"].get("nombre", "")))
        return best

    def open_windows(self) -> list[dict]:
        if not self.cfg.get("ia", {}).get("titulos", True):
            return []
        out = run([HYPRCTL, "clients", "-j"])
        act = run([HYPRCTL, "activewindow", "-j"])
        try:
            clients = json.loads(out) if out else []
            focus = (json.loads(act) or {}).get("address") if act and act.strip().startswith("{") else None
        except json.JSONDecodeError:
            return []
        wins = []
        for c in clients[:15]:
            cls = str(c.get("class", ""))
            title = str(c.get("title", ""))[:80]
            if any(w in cls.lower() for w in PRIVATE_CLASSES) or any(w in title.lower() for w in PRIVATE_TITLE_WORDS):
                continue                       # private windows are never sent, not even their class
            wins.append({"class": cls, "title": title, **({"focused": True} if c.get("address") == focus else {})})
        return wins

    def plea_history(self, key: str, text: str = "") -> dict:
        excuses, broken, red = [], [], 0
        # the judge's prompt asks how often this excuse came before: same words, mostly
        mine = set(w for w in norm(text).split() if len(w) > 2)
        same = 0
        dias = weekdays()
        for k, r in sorted(self.h["nights"].items())[-14:]:
            if k >= key:
                continue
            if r.get("complied") is False:
                red += 1
            d = dt.date.fromisoformat(k)
            for p in r.get("pleas", []):
                if p.get("kind") != "llm":
                    continue
                e = {"date": "%s %d" % (dias[d.weekday()], d.day), "text": p["text"][:140],
                     "verdict": p["verdict"], "minutes": p["minutes"], "kept": r.get("complied")}   # None: no data, not a broken promise
                excuses.append(e)
                theirs = set(w for w in norm(p["text"]).split() if len(w) > 2)
                if mine and theirs and len(mine & theirs) / len(mine | theirs) >= 0.5:
                    same += 1
                if p["minutes"] and r.get("complied") is False:
                    broken.append({"date": e["date"], "text": e["text"]})
        return {"last_excuses": excuses[-5:], "broken_promises": broken[-3:], "red_nights_last_14": red,
                "same_excuse_count": same}

    def set_nego(self, **kw):
        self.nego = {**self.nego, **kw}
        self.dirty = True

    def bump_anger(self, rec, a: int) -> int:
        """Night anger 0-10: bad pleas stack, an honest one cools it a little."""
        prev = int(rec.get("anger", 0))
        new = max(0, prev - 1) if a <= 2 else min(10, max(a, prev + (a - 2) // 2))
        rec["anger"] = new
        return new

    def plea(self, text: str, t):
        if not text or self.nego.get("status") == "pending":
            return
        ph, key, c, w = self.night_at(t)
        rec = night_record(self.h, key)
        pleas = rec.setdefault("pleas", [])
        nid = self.nego["id"] + 1
        vars_ = self.vars(t, key, c, w)

        def done(reply, minutes=0, verdict="deny", kind="fixed", anger=5):
            if minutes:
                self.grant(minutes, t)
            # canned refusals are shown, but a flood of them is not history
            if kind in ("limit", "noai", "fixed") and sum(1 for p in pleas if p["kind"] == kind) >= 3:
                pleas.pop(max(i for i, p in enumerate(pleas) if p["kind"] == kind))
            pleas.append({"t": iso(t), "text": text, "reply": reply, "minutes": minutes, "verdict": verdict, "kind": kind, "anger": anger})
            self.set_nego(id=nid, status="done", reply=reply, minutes=minutes, verdict=verdict,
                          anger=self.bump_anger(rec, anger), hit=anger,
                          attempts=sum(1 for p in pleas if p["kind"] in ("llm", "offline")))

        # 1) fixed keyword answers: free, no attempt spent
        used = [p.get("keyword") for p in pleas if p.get("keyword")]
        kw = keyword_reply(text, used)
        if kw:
            # thanks and questions cool him; an insult or a trick is what angers him (the prompt's own scale)
            done(_fill(kw[1], vars_) or kw[1], kind="keyword", anger=KEYWORD_ANGER.get(kw[0], 4))
            pleas[-1]["keyword"] = kw[0]
            return
        # 2) no judge, no deal: fixed lines, never free minutes
        backend = ai_backend(self.cfg)
        if backend == "ninguno" or (backend == "agente" and default_agent() not in AGENTS) \
                or (backend == "openrouter" and not (CONFIG_PATH.parent / "openrouter.key").is_file()):
            # no judge that could answer (none chosen, the agent uninstalled, the key gone): no attempt spent
            done(str(pick("negotiation.no_ai", **vars_)), kind="noai", anger=2)
            return
        # 3) attempts per night
        attempts = sum(1 for p in pleas if p["kind"] in ("llm", "offline"))
        if attempts >= MAX_PLEAS:
            done(str(pick("negotiation.limit", **vars_)), kind="limit", anger=7)
            return
        stage, cap, _ = self.stage(t)
        budget_left = max(0, weekly_budget(self.cfg, self.h) - week_used(self.h, key))
        cap = min(cap, budget_left)
        if cap == 0:
            path = "negotiation.budget_exhausted" if budget_left == 0 else "negotiation.after_cutoff"
            # "" skips the variants that name a number of minutes ("I give you 0 to close…")
            done(str(pick(path, **{**vars_, "minutes": ""})), kind="fixed", anger=2)   # out of minutes is not a bad plea
            return
        # 3) the model, in the background
        rnk, rtitle = self.rank()
        ctx = {
            "now": t.strftime("%H:%M"), "weekday": vars_["weekday"], "mode": "transition" if self.h["mode"] == "transicion" else "maintenance",
            "cutoff_tonight": c.strftime("%H:%M"), "minutes_to_cutoff": int((c - t).total_seconds() // 60),
            "stage": stage, "cap": cap, "budget_left": budget_left, "budget_total": weekly_budget(self.cfg, self.h),
            "granted_tonight": rec["extension_min"], "attempts_tonight": attempts + 1,
            "debt_tomorrow": round((rec["extension_min"]) * self.cfg["extensiones"]["deuda_porcentaje"] / 100),
            "streak": self.h["streak"], "rank": rnk, "rank_title": rtitle, "name": self.cfg["usuario"].get("nombre", ""),
            "anger_tonight": int(rec.get("anger", 0)),
            "open_windows": self.open_windows(), "history": self.plea_history(key, text), "lore_hint": None,
        }
        turns = []
        for p in pleas[-6:]:
            if p["kind"] == "llm":
                turns += [{"role": "user", "content": p["text"]},
                          {"role": "assistant", "content": json.dumps({"minutes": p["minutes"], "verdict": p["verdict"], "anger": p.get("anger", 0), "reply": p["reply"]}, ensure_ascii=False)}]
        self.set_nego(id=nid, status="pending", reply="", minutes=0, verdict="", attempts=attempts, cap=cap, text=text[:600])
        # asked before the cut: if the gate falls while he thinks, the windows wait for his answer
        # (the gate itself still falls; at most the judge's own time limit, then they close anyway)
        self.hold_close_until = time.monotonic() + max(AGENT_TIMEOUT, HTTP_TIMEOUT) + 5 if stage != "after" else 0.0
        payload = {"context": ctx, "plea": text, "turns": turns}

        epoch = self.demo_epoch

        def work():
            try:
                r = call_ai(payload, self.cfg)
                self.results.put((epoch, nid, text, t, cap, stage, r, None))
            except Exception as e:  # noqa: BLE001
                kind = type(e).__name__ + (" %d" % e.code if isinstance(e, urllib.error.HTTPError) else "")
                self.results.put((epoch, nid, text, t, cap, stage, None, (kind, transient(e))))
        threading.Thread(target=work, daemon=True).start()

    def finish_pleas(self):
        """Apply model answers in the main thread (the code clamps every number)."""
        while True:
            try:
                epoch, nid, text, t0, cap, stage, r, err = self.results.get_nowait()
            except queue.Empty:
                return
            if self.nego.get("id") == nid:
                self.hold_close_until = 0.0    # answered (or dropped): the gate closes windows again
            if epoch != self.demo_epoch:      # asked in a demo that has ended (or the other way round)
                if self.nego.get("id") == nid:   # never clear a newer question still waiting for its answer
                    self.nego = {"id": self.nego["id"], "status": "idle"}
                continue
            t = now()
            ph, key, c, w = self.night_at(t)
            if self.night_at(t0)[1] != key:   # that night is over (asked at 07:59, answered after the wake)
                log("respuesta tardía: esa noche ya terminó")
                if self.nego.get("id") == nid:
                    self.nego = {"id": self.nego["id"], "status": "idle"}
                continue
            rec = night_record(self.h, key)
            pleas = rec.setdefault("pleas", [])
            budget_left = max(0, weekly_budget(self.cfg, self.h) - week_used(self.h, key))
            if r and not err:
                minutes = max(0, min(int(r.get("minutes", 0)), cap, budget_left))
                verdict = "deny" if minutes == 0 else ("grant" if minutes >= cap else "partial")
                reply = str(r.get("reply", ""))[:320]
                a = max(0, min(10, int(r.get("anger", 0) or 0)))
                kind = "llm"
                self.judge_status = {"ok": True, "error": "", "at": iso(real_now()), "testing": False}
            else:
                err_text, err_transient = err if isinstance(err, tuple) else (str(err), False)
                log("el juez no respondió:", err_text)
                self.judge_status = {"ok": False, "error": err_text[:200], "at": iso(real_now()), "testing": False}
                vars_ = self.vars(t, key, c, w)
                # grace for a judge that is configured but unreachable, once, for a real plea
                # only where waiting for the network isn't an option (the last hour before the cut): by day
                # and in the evening, a judge that can't be reached is asked again later, not skipped
                if stage in ("winddown", "last_call") and not rec.get("offline_used") and len(text.strip()) >= 12 and err_transient:
                    minutes = min(cap // 2, budget_left)
                    rec["offline_used"] = minutes > 0      # half of 1 minute is nothing: the grace isn't spent
                else:
                    minutes = 0
                verdict = "partial" if minutes else "deny"
                reply = str(pick("offline.grant" if minutes else "offline.deny", **{**vars_, "minutes": minutes}))
                kind = "offline"
                a = None                          # the network failed, not the plea: his mood stays where it was
            if minutes:
                self.grant(minutes, t)
            pleas.append({"t": iso(t0), "text": text, "reply": reply, "minutes": minutes, "verdict": verdict, "kind": kind, "anger": a or 0})
            add_event(self.h, "suplica", night=key, minutes=minutes, verdict=verdict)
            self.set_nego(id=nid, status="done", reply=reply, minutes=minutes, verdict=verdict,
                          anger=self.bump_anger(rec, a) if a is not None else int(rec.get("anger", 0)), hit=a or 0,
                          attempts=sum(1 for p in pleas if p["kind"] in ("llm", "offline")))
            log("súplica:", verdict, minutes, "min")

    def grant(self, mins: int, t):
        ph, key, c, w = self.night_at(t)
        rec = night_record(self.h, key)
        if ph in ("cerrado", "tregua"):
            base = max(t, parse(rec.get("tregua_until")) or t)
            end_s = max(t.timestamp(), rec.get("tregua_end_s") or 0) + mins * 60
            rec["tregua_end_s"] = end_s
            rec["tregua_until"] = iso(base + dt.timedelta(minutes=mins))
        rec["extension_min"] += mins
        # minutes won end a surrender in progress: when they run out, he asks again or he doesn't
        # (a wait left half-done must not confirm itself at the next gate)
        rec.pop("panic_started", None)
        if rec.get("cutoff_seen"):          # graded against the cut it has now, minutes included
            rec["cutoff_seen"] = iso(cutoff(self.cfg, self.h, key))
        # the T-10 / T-1 warnings re-arm against the new cutoff
        rec["fired"] = [f for f in rec["fired"] if f not in ("ultimos", "t1")]
        if self.demo and ph not in ("cerrado", "tregua"):
            # minutes won in the demo move its cut: re-aim the shifted clock, or it waits the minutes out for real
            self.demo["cut"] = cutoff(self.cfg, self.h, key)
            self.demo["step"] = -1
        add_event(self.h, "extension", night=key, minutes=mins)
        self.dirty = True

    # ---------------------------------------------------------- commands
    def judge_test(self):
        """A harmless plea to see whether the judge answers at all."""
        if self.judge_status and self.judge_status.get("testing"):
            return
        self.judge_status = {"ok": False, "error": "", "at": iso(real_now()), "testing": True}
        payload = {"context": {"now": "12:00", "cap": 5, "budget_left": 5, "stage": "early", "name": "",
                               "anger_tonight": 0, "open_windows": [], "history": {}},
                   "plea": "Prueba de conexión: responde con 0 minutos.", "turns": []}
        cfg = self.reload_safe_cfg()

        def work():
            try:
                call_ai(payload, cfg)
                st = {"ok": True, "error": ""}
            except Exception as e:  # noqa: BLE001
                # what went wrong, never what was sent: no header (with the key) in the panel or state.json
                st = {"ok": False, "error": re.sub(r"Bearer\s+\S+", "Bearer …", str(e))[:200] or e.__class__.__name__}
            self.judge_status = {**st, "at": iso(real_now()), "testing": False}
        threading.Thread(target=work, daemon=True).start()

    def reload_safe_cfg(self) -> dict:
        self.reload_config()
        return self.cfg

    # ------------------------------------------------------------- demo
    def demo_start(self):
        if self.demo:
            return
        real = real_now()
        # never close to the real night: the demo can't become a way around it
        if self.demo_left(self.h, real) <= 0:
            log("demo rechazada: falta menos de una hora para el cierre")
            return
        key = self.upcoming_key(real)
        saved = json.loads(json.dumps(self.h))
        rec = night_record(self.h, key)
        for k in ("cut_at", "panic_started", "tregua_until", "anger", "offline_used"):
            rec.pop(k, None)
        rec.update(fired=[], pleas=[], extension_min=0, panic=0)
        self.demo = {"saved": saved, "t0": time.monotonic(), "step": -1, "cut": cutoff(self.cfg, self.h, key)}
        self.demo_epoch += 1
        self.nego = {"id": self.nego["id"], "status": "idle"}
        log("demo: empieza")

    def demo_left(self, h, real) -> int:
        """Seconds the demo may still run: it must end an hour before the real cut (the first warning)."""
        ph, key, _, _ = phase_at(self.cfg, h, real)
        if ph != "dia":
            return 0
        c = cutoff(self.cfg, h, self.upcoming_key(real))
        return max(0, int((c - DEMO_MARGIN - real).total_seconds()))

    def demo_step(self):
        el = time.monotonic() - self.demo["t0"]
        i = max(k for k, (at, _) in enumerate(DEMO_STEPS) if el >= at)
        if i != self.demo["step"]:
            self.demo["step"] = i
            at, before = DEMO_STEPS[i]
            target = self.demo["cut"] - dt.timedelta(seconds=before)
            DEMO_SHIFT[0] = dt.timedelta(0)
            DEMO_SHIFT[0] = target - now()

    def demo_end(self):
        if not self.demo:
            return
        self.h = self.demo["saved"]
        self.demo = None
        self.demo_epoch += 1
        DEMO_SHIFT[0] = dt.timedelta(0)
        self.nego = {"id": self.nego["id"], "status": "idle"}
        self.last_phase = None
        self.cfg = self.effective_cfg(load_config())   # settings changed inside the demo go with it
        self.cfg_mtime = 0
        self.dirty = True
        log("demo: termina, todo como estaba")

    def handle(self, msg: str):
        if msg == "demo":
            self.demo_start()
            return
        if msg == "name" or msg.startswith("name "):
            name = "".join(ch for ch in msg[5:] if ch.isalnum() or unicodedata.category(ch)[0] == "M" or ch in " ._-'")[:40].strip()
            save_user_config("usuario", "nombre", name)
            self.cfg_mtime = 0
            return
        if msg.startswith("judge ") and not self.can_edit(now()):
            log("cambio de juez rechazado: de noche no")
            return
        if msg.startswith("judge "):
            want = msg.split()[1] if len(msg.split()) > 1 else ""
            if want in ("agente", "openrouter", "ninguno"):
                save_user_config("ia", "motor", want)
                self.cfg_mtime = 0
                self.judge_status = None
            return
        if msg.startswith("motion "):
            save_user_config("usuario", "calma", msg.split()[1] == "on")
            self.cfg_mtime = 0
            return
        if msg.startswith("titles "):
            save_user_config("ia", "titulos", msg.split()[1] == "on")
            self.cfg_mtime = 0
            return
        if msg == "judge-test":
            self.judge_test()
            return
        if msg == "demo-end":
            self.demo_end()
            return
        if msg.startswith("plea "):
            self.plea(msg[5:].strip()[:600], now())
            return
        if msg == "nego-close":
            if self.nego.get("status") != "pending":   # closing the window doesn't cancel a question in flight
                self.nego = {"id": self.nego["id"], "status": "idle"}
            return
        parts = msg.split()
        if not parts:
            return
        cmd, args = parts[0], parts[1:]
        t = now()
        key = night_key(t)
        rec = night_record(self.h, key)
        if cmd == "setup" and args:
            # same rules as the panel: free the first time, then only earlier
            self.set_option("start", args[0], t)
        elif cmd == "set" and len(args) >= 2:
            self.set_option(args[0], args[1], t)
        elif cmd == "panic-start":
            if phase_at(self.cfg, self.h, t)[0] != "cerrado":
                log("pánico rechazado: la puerta no está cerrada")
            elif rec.get("panic", 0) >= 1:
                log("pánico rechazado: ya hubo uno esta noche")
            else:
                ps = parse(rec.get("panic_started"))
                # a repeat while the wait runs never starts it over; one left from an abandoned
                # surrender (no cancel reached us) is not a wait already served
                if not (ps and 0 <= (t.timestamp() - ps.timestamp()) < self.panic_wait_s()):
                    rec["panic_started"] = iso(t)
                    add_event(self.h, "panico_inicio", night=key)
        elif cmd == "panic-cancel":
            rec.pop("panic_started", None)
        elif cmd == "panic-confirm":
            ps = parse(rec.get("panic_started"))
            wait = self.panic_wait_s()
            if (ps and (t.timestamp() - ps.timestamp()) >= wait - 2 and rec.get("panic", 0) == 0
                    and phase_at(self.cfg, self.h, t)[0] == "cerrado" and not rec.get("evaluated")):
                rec["panic"] += 1
                rec["tregua_end_s"] = t.timestamp() + self.cfg["panico"]["tregua_min"] * 60
                rec["tregua_until"] = iso(t + dt.timedelta(minutes=self.cfg["panico"]["tregua_min"]))
                rec.pop("panic_started", None)
                if self.h["streak"] >= 3:          # grading sees 0 afterwards and wouldn't tell
                    self.h["broken_streak"] = self.h["streak"]
                    self.h.setdefault("news", []).append("streak.broken")
                self.h["streak"] = 0
                add_event(self.h, "panico", night=key)
                log("pánico concedido")
            else:
                log("panic-confirm rechazado: no esperó")
        elif cmd == "ping":
            pass
        self.dirty = True

    # -------------------------------------------------------------- tick
    def panic_wait_s(self) -> int:
        return 60 if self.demo else int(self.cfg["panico"]["espera_min"] * 60)

    def guard_runtime(self):
        """At night, the copy the guard runs from and its service file are put back if they went
        missing (a file manager, then a reboot, must not leave the machine without a guard)."""
        if setup_running():
            return                          # monban-setup is swapping the copy right now
        me = SHARE / "daemon/monban.py"
        try:
            have = me.read_bytes()
        except OSError:                     # gone, or its permissions taken away: python couldn't start it either
            have = None
        try:
            # a copy that changed is put back only by the guard that runs from it (a run from elsewhere,
            # like a developer's, has no say over what the service starts); a missing one always
            if self.own_src and have != self.own_src and (have is None or self.own_is_runtime):
                log("la copia del guardián desapareció: la regreso")
                if SHARE.is_symlink() or (SHARE.exists() and not SHARE.is_dir()):
                    SHARE.rename(SHARE.with_name(SHARE.name + ".moved.%d" % time.time()))
                own_dir(SHARE)
                own_dir(SHARE / "daemon")
                same = (PLUGIN_DIR / "daemon/monban.py").is_file() and (PLUGIN_DIR / "daemon/monban.py").read_bytes() == self.own_src
                if same and not (SHARE / "manifest.json").is_file():   # the whole copy is gone: take it from the plugin
                    try:
                        shutil.copytree(PLUGIN_DIR, SHARE, dirs_exist_ok=True, ignore=shutil.ignore_patterns(".git", "dev", "__pycache__"))
                    except OSError as e:
                        log("copia parcial del plugin:", type(e).__name__)
                tmp = SHARE / "daemon/monban.py.tmp"     # the guard itself, always from memory (a new inode: any mode)
                tmp.write_bytes(self.own_src)
                os.replace(tmp, me)
                add_event(self.h, "runtime_restaurado", night=night_key(now()))   # once it worked (no flood)
                self.dirty = True
        except OSError as e:
            log("no pude regresar la copia del guardián:", type(e).__name__)
        if not self.unit_text:
            return
        try:
            cur = UNIT_PATH.read_bytes() if UNIT_PATH.is_file() else None
        except OSError:                     # unreadable for us is unreadable for systemd
            cur = None
        wants = UNIT_PATH.parent / "graphical-session.target.wants" / UNIT_PATH.name
        try:
            if cur != self.unit_text or not wants.is_symlink():
                log("el servicio del guardián cambió de noche: lo regreso")
                if cur != self.unit_text:
                    own_dir(UNIT_PATH.parent)
                    tmp = UNIT_PATH.with_suffix(".service.tmp")
                    tmp.write_bytes(self.unit_text)
                    os.replace(tmp, UNIT_PATH)
                    run(["systemctl", "--user", "daemon-reload"])
                run(["systemctl", "--user", "enable", "monban.service"])
                if not wants.is_symlink():         # what enable makes (so a failed enable doesn't repeat every round)
                    wants.parent.mkdir(parents=True, exist_ok=True)
                    wants.symlink_to(UNIT_PATH)
                add_event(self.h, "servicio_restaurado", night=night_key(now()))
                self.dirty = True
        except OSError as e:
            log("no pude regresar el servicio del guardián:", type(e).__name__)

    def plugin_tampered(self) -> bool:
        """The plugin's screens (QML/JS) or catalogs differ from the copy the guard runs from."""
        try:
            for f in SHARE.rglob("*"):
                if f.is_file() and f.suffix in (".qml", ".js", ".json") and "dev" not in f.relative_to(SHARE).parts:
                    if (PLUGIN_DIR / f.relative_to(SHARE)).read_bytes() != f.read_bytes():
                        return True
        except OSError:
            return True
        return False

    def guard_plugin(self, ph) -> bool:
        """The gate lives in the shell plugin. At night, a disabled plugin is
        enabled again and a deleted one is put back from our copy. By day,
        a removed plugin means the user uninstalled it: the service goes too.
        By day we also pick up plugin updates. Returns True when stopping."""
        if self.demo or not PLUGIN_ID or PLUGIN_DIR.resolve() == SHARE.resolve():
            return False
        if time.monotonic() - self.guarded_at < 20:
            return False
        self.guarded_at = time.monotonic()
        # "night" for the guard = whenever settings are locked (20:00–08:00 or a night phase)
        night = not self.can_edit(now())
        if night:
            self.guard_runtime()
        if not (PLUGIN_DIR / "manifest.json").exists():
            if not night:
                log("el plugin fue quitado de día: me desinstalo")
                run(["systemctl", "--user", "disable", "monban.service"])
                UNIT_PATH.unlink(missing_ok=True)
                run(["systemctl", "--user", "daemon-reload"])
                run(["systemctl", "--user", "stop", "--no-block", "monban.service"])
                self.stopping = True
                return True
            log("el plugin desapareció de noche: lo regreso")
            add_event(self.h, "plugin_restaurado", night=night_key(now()))
            try:
                if PLUGIN_DIR.is_symlink() or (PLUGIN_DIR.exists() and not PLUGIN_DIR.is_dir()):
                    PLUGIN_DIR.rename(PLUGIN_DIR.with_name(PLUGIN_DIR.name + ".moved.%d" % time.time()))
                shutil.copytree(SHARE, PLUGIN_DIR, dirs_exist_ok=True)
            except OSError as e:
                log("no pude regresar el plugin:", type(e).__name__)
            run(["omarchy-shell", "shell", "rescanPlugins"])
            self.dirty = True
        real_night = ph != "dia" or not (8 <= now().hour < 20)
        if night and real_night and self.plugin_tampered() and not fetched_update(PLUGIN_DIR, plugin_rev(SHARE)):
            # the gate's own files emptied or changed at night: put our copy back, then reload the shell
            log("los archivos del plugin cambiaron de noche: los restauro")
            add_event(self.h, "plugin_restaurado", night=night_key(now()))
            try:
                if PLUGIN_DIR.exists() and not PLUGIN_DIR.is_dir():
                    PLUGIN_DIR.rename(PLUGIN_DIR.with_name(PLUGIN_DIR.name + ".moved.%d" % time.time()))
                for f in SHARE.rglob("*"):
                    if f.is_file() and f.suffix in (".qml", ".js", ".json") and "dev" not in f.relative_to(SHARE).parts:
                        dst = PLUGIN_DIR / f.relative_to(SHARE)
                        dst.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copyfile(f, dst)
                run(["systemd-run", "--user", "--collect", "--quiet", "omarchy-restart-shell"])
            except OSError as e:
                log("no pude restaurar el plugin:", type(e).__name__)
            self.dirty = True
        if night and real_night:
            listing = run(["omarchy-plugin-list", "--json"], timeout=10)
            try:
                mine = [p for p in json.loads(listing) if p.get("id") == PLUGIN_ID]
            except (json.JSONDecodeError, TypeError):
                mine = []
            if mine and not mine[0].get("enabled"):
                log("el plugin fue desactivado de noche: lo vuelvo a activar")
                add_event(self.h, "plugin_reactivado", night=night_key(now()))
                run(["omarchy-shell", "shell", "setPluginEnabled", PLUGIN_ID, "true"])
                self.dirty = True
            return False
        # by day: a newer plugin (omarchy plugin update) replaces our copy, then we restart.
        # (An update is not a rule change: a frozen, restored contract doesn't block it.)
        t = now()
        if ph != "dia" or not (8 <= t.hour < 20):
            return False
        try:
            if getattr(self, "update_failed", None) == (PLUGIN_DIR / "daemon/monban.py").read_bytes():
                return False      # this exact broken version was already refused
            newer = (PLUGIN_DIR / "daemon/monban.py").read_bytes() != (SHARE / "daemon/monban.py").read_bytes() \
                or (PLUGIN_DIR / "manifest.json").read_bytes() != (SHARE / "manifest.json").read_bytes() \
                or plugin_rev(PLUGIN_DIR) != plugin_rev(SHARE)      # panel or translations only
        except OSError:
            return False
        if newer and (PLUGIN_DIR / "daemon/monban.py").exists():
            tmp = SHARE.with_name(SHARE.name + ".new")
            shutil.rmtree(tmp, ignore_errors=True)
            shutil.copytree(PLUGIN_DIR, tmp, ignore=shutil.ignore_patterns(".git", "dev", "__pycache__"))
            (tmp / ".rev").write_text(plugin_rev(PLUGIN_DIR))
            # never swap in a copy that can't even start: compile it and read its manifest first
            # never swap in a copy that can't start: it must compile AND import (an import-time
            # error would crash-loop the guard with no old copy left), in a sandbox
            with tempfile.TemporaryDirectory() as box:
                env = {**os.environ, "MONBAN_DRY": "1", "XDG_RUNTIME_DIR": box, "XDG_CONFIG_HOME": box,
                       "XDG_STATE_HOME": box, "XDG_DATA_HOME": box}
                for src, rel in ((CONFIG_PATH, "monban/config.toml"), (HISTORY_PATH, "monban/history.json")):
                    if src.exists():
                        (Path(box) / rel).parent.mkdir(parents=True, exist_ok=True)
                        shutil.copyfile(src, Path(box) / rel)
                env["MONBAN_SHARE"] = str(tmp)
                env["MONBAN_PLUGIN_ID"] = ""            # no plugin guard in the sandbox: it must not touch the real plugin
                env["MONBAN_PLUGIN_DIR"] = box
                check = subprocess.run([sys.executable, "-I", "-c",
                                        "import json,sys,importlib.util as u;json.load(open(sys.argv[2]));"
                                        "s=u.spec_from_file_location('m',sys.argv[1]);m=u.module_from_spec(s);s.loader.exec_module(m);"
                                        "d=m.Daemon();d.tick()",
                                        str(tmp / "daemon/monban.py"), str(tmp / "manifest.json")],
                                       capture_output=True, text=True, timeout=30, env=env)
            shutil.rmtree(tmp / "daemon/__pycache__", ignore_errors=True)
            if check.returncode != 0:
                log("la versión nueva del plugin no compila; sigo con la actual:", check.stderr[-300:])
                shutil.rmtree(tmp, ignore_errors=True)
                self.update_failed = (PLUGIN_DIR / "daemon/monban.py").read_bytes()
                return False
            log("plugin actualizado: copio la versión nueva y reinicio")
            old = SHARE.with_name(SHARE.name + ".old")
            shutil.rmtree(old, ignore_errors=True)
            os.replace(SHARE, old)
            os.replace(tmp, SHARE)
            shutil.rmtree(old, ignore_errors=True)
            # the shell's plugin reload keeps the old panel code cached: restart the shell so the
            # update applies at once (only by day; in its own unit so our restart doesn't kill it)
            run(["systemd-run", "--user", "--collect", "--quiet", "omarchy-restart-shell"])
            self.stopping = True
            return True
        return False

    def tick(self):
        try:
            self.reload_config()
        except Exception as e:  # noqa: BLE001 — a config problem must never stop the gate
            log("config:", type(e).__name__)
        # the history or a seal deleted while we run: write them again at once
        if self.h.get("setup") and not all(p.exists() for p in (HISTORY_PATH, *SEAL_PATHS)):
            self.dirty = True
        if self.demo and self.demo_left(self.demo["saved"], real_now()) <= 0:
            log("demo: se acaba, se acerca la noche de verdad")
            self.demo_end()
        if self.demo:
            self.demo_step()
        t = now()
        self.apply_due(t)
        cfg, h = self.cfg, self.h
        ph, key, c, w = phase_at(cfg, h, t)
        # Nights before the contract's first night (or with no contract yet) are neither
        # enforced nor graded: a fresh install's first tick would lock at the bare goal before
        # "setup" arrives, and sealing at 07:30 would lock until 08:00 against last night's cut.
        presealed = not self.demo and (not h["setup"] or key < h.get("first_night", ""))
        if presealed:
            ph = "dia"
        try:
            if self.guard_plugin(ph):
                return
        except Exception as e:  # noqa: BLE001
            log("guardia del plugin falló:", repr(e))
        rec = night_record(h, key)
        if h["setup"] and not self.demo and self.can_edit(t):
            if getattr(self, "ia_frozen", False):
                self.ia_frozen = False
                self.cfg_mtime = 0              # a judge picked in the file at night applies now
            day_ia = {k: v for k, v in cfg.get("ia", {}).items() if k in ("motor", "modelo")}
            if h.get("ia_day") != day_ia:
                h["ia_day"] = day_ia
                self.dirty = True
            z = system_zone()
            if z and z != h.get("zone"):
                self.follow_zone(z, t)
            elif z and h.get("zone_pending"):
                h.pop("zone_pending")              # back home before it was due: a later trip waits its own day
                self.dirty = True

        graded = False
        # close the books on a night as soon as it's over, at its wake time (or at the first
        # tick after, if the machine was off), not at the 15:00 day boundary: you wake up
        # and the panel already shows tonight's earlier cut
        for k in list(h["nights"].keys()):
            if not h["nights"][k].get("evaluated") and (k < key or t >= (parse(h["nights"][k].get("wake_seen")) or wake_time(cfg, k))):
                if k < h.get("first_night", ""):
                    h["nights"][k].update(evaluated=True, complied=None)   # before the contract
                else:
                    evaluate_night(cfg, h, k)
                self.dirty = True
                graded = True
        if graded:
            # grading moved tonight's cut (an advance, a debt): never record or show the old one
            ph, key, c, w = phase_at(cfg, h, t)
            presealed = not self.demo and (not h["setup"] or key < h.get("first_night", ""))
            if presealed:
                ph = "dia"
            rec = night_record(h, key)

        # last time the machine was usable (not behind the gate)
        # (only during the night itself: morning use after wake doesn't count)
        if ph != "cerrado" and t < w and not presealed:
            rec["last_seen"] = iso(t)
        if (ph != "dia" or rec.get("cutoff_seen")) and t < w and rec.get("cutoff_seen") != iso(c):
            rec["cutoff_seen"] = iso(c)       # graded against this, not tomorrow's settings
            self.dirty = True
        if ph != "dia" and not rec.get("wake_seen"):
            rec["wake_seen"] = iso(w)         # and it ends at this wake, whatever applies at 08:00

        # effects, idempotent every tick. The gray and the warm light stay
        # through any truce: borrowed time looks gray.
        # A broken effect must never stop the tick: the gate depends on it.
        gray = ph in ("gris", "ultimos", "cerrado", "tregua")
        warm = cfg["corte"]["temperatura_luz"]
        for effect in (lambda: self.fx.grayscale(gray),
                       lambda: self.fx.nightlight(None if ph == "dia" else (min(warm, 3000) if ph in ("ultimos", "cerrado", "tregua") else max(warm, 4000))),
                       lambda: self.drone.start() if ph == "ultimos" else self.drone.stop()):
            try:
                effect()
            except Exception as e:  # noqa: BLE001
                log("efecto falló:", repr(e))

        # edge-triggered moments (persisted so a restart doesn't repeat them)
        def once(tag: str) -> bool:
            if tag in rec["fired"]:
                return False
            rec["fired"].append(tag)
            self.dirty = True
            return True

        kw = self.vars(t, key, c, w)
        mins_left = (c.timestamp() - t.timestamp()) / 60
        if ph == "aviso" and once("aviso"):
            # the first warning must not slip by: urgent (stays until dismissed) and loud
            say("門", "escalation.t60", "critical", 0, **kw)
            play("seal")
            play("taiko", 2, gap=0.4, delay=0.8)
            self.deliver_news(kw)
        if ph == "gris" and once("gris"):
            say("門", "escalation.t30", ms=9000, **kw)
            play("taiko", 2)
        if ph == "ultimos" and once("ultimos"):
            say("閃", "escalation.t10", "critical", 12000, **kw)
            play("taiko", 3)
        if ph == "ultimos" and mins_left <= 1 and once("t1"):
            say("閃", "escalation.t1", "critical", 60000, **kw)
        if ph == "cerrado":
            if once("corte"):
                rec["cut_at"] = iso(t)      # the shell plays the cut (with its sounds)
                add_event(h, "corte", night=key)
            # only windows of the keep list that are ALREADY open survive the night. Read from a
            # real answer: a Hyprland too busy to answer at the cut must not empty the list for good
            if "kept" not in rec:
                kept = self.fx.windows_of(cfg["corte"]["no_cerrar"])
                if kept is not None:
                    rec["kept"] = kept
                    self.dirty = True
            # keep closing windows while the gate is up (except the keep list), once it is known
            n = 0
            held = self.nego.get("status") == "pending" and time.monotonic() < self.hold_close_until
            if not self.demo and not held and "kept" in rec and time.monotonic() - self.closed_at >= 2:
                self.closed_at = time.monotonic()
                n = self.fx.close_windows(rec.get("kept", []))
            if n:
                if n != getattr(self, "_closed_logged", None):
                    log("cerré", n, "ventanas")
                    self._closed_logged = n

        if ph != self.last_phase:
            if self.last_phase in ("cerrado", "tregua") and ph == "dia" and not self.demo:
                play("gate_open")             # morning: the bar lifts
            log("fase", self.last_phase, "→", ph, "corte", c.strftime("%H:%M"))
            # past the warnings (the cut came, time was granted, the night or the demo ended): they go
            if ph in ("cerrado", "tregua", "dia"):
                clear_notices()
            self.last_phase = ph
            self.dirty = True

        if ph != h.get("running", {}).get("phase"):
            self.dirty = True
        h["running"] = {"t": iso(t), "phase": ph, "night": key, "clean_stop": False}
        self.write_live(t, ph, key, c, w, rec)
        # at night the last tick on disk must stay well inside check_desertion's 180 s crash grace;
        # the wall clock too: the monotonic one stands still in a suspend, and after a resume the
        # tick on disk would be hours old (a crash then would read as a desertion)
        every = 300 if ph == "dia" else 60
        if not self.demo and (self.dirty or time.monotonic() - self.saved_at > every
                              or self.saved_t is None or abs((t - self.saved_t).total_seconds()) > every):
            save_history(h)
            self.saved_at, self.saved_t = time.monotonic(), t
            self.dirty = False

    def write_live(self, t, ph, key, c, w, rec):
        nk = self.night_at(t)[1]          # the negotiation's night (by day: tonight)
        h, cfg = self.h, self.cfg
        last_key = max((k for k, r in h["nights"].items() if r.get("evaluated")), default=None)
        last = h["nights"].get(last_key) if last_key else None
        ps = parse(rec.get("panic_started"))
        if t >= w or (h.get("setup") and key < h.get("first_night", "")):
            # morning after (or a night from before the contract): talk about tonight, not last night
            key = (dt.date.fromisoformat(key) + dt.timedelta(days=1)).isoformat()
            c, w = cutoff(cfg, h, key), wake_time(cfg, key)
        live = {
            "t": time.time(),
            "now": iso(t),
            "phase": ph,
            "night": key,
            "cutoff": iso(c),
            "cutoffHM": c.strftime("%H:%M"),
            "targetCutoffHM": target_cutoff(cfg, key).strftime("%H:%M"),
            "wake": iso(w),
            "wakeHM": w.strftime("%H:%M"),
            "secsToCutoff": int(c.timestamp() - t.timestamp()),
            "secsToWake": int(w.timestamp() - t.timestamp()),
            "treguaLeft": tregua_left(rec, t),
            "cutAt": iso(parse(rec.get("cut_at")) - DEMO_SHIFT[0]) if rec.get("cut_at") else None,
            "demo": bool(self.demo),
            "demoLeft": self.demo_left(self.demo["saved"] if self.demo else self.h, real_now()),
            "judge": ai_backend(cfg),
            "judgeSetting": str(cfg.get("ia", {}).get("motor", "auto")),
            "openrouterKey": (CONFIG_PATH.parent / "openrouter.key").is_file(),
            "judgeStatus": self.judge_status,
            "sendTitles": bool(cfg.get("ia", {}).get("titulos", True)),
            "reduceMotion": bool(cfg.get("usuario", {}).get("calma", False)),
            "agentName": default_agent(),
            "panicUsed": rec.get("panic", 0) >= 1,
            "contractRestored": self.h.get("contract_restored") == t.date().isoformat(),
            # real epoch of wake: if the daemon dies at night the shell keeps the gate until then
            "wakeEpoch": (w - DEMO_SHIFT[0]).timestamp(),
            "panicWaitTotal": self.panic_wait_s(),
            "panicWaitReal": int(cfg["panico"]["espera_min"]),
            "panicStarted": rec.get("panic_started"),
            "panicWaitLeft": max(0, int(self.panic_wait_s() - (t.timestamp() - ps.timestamp()))) if ps and ph == "cerrado" else None,
            "panicCount": rec["panic"],
            "mode": h["mode"],
            "strict": h["strict"],
            "setup": h["setup"],
            "offsetMin": h["offset_min"],
            "atTarget": h["at_target"],
            "toMaintenance": cfg["transicion"]["noches_para_mantenimiento"],
            "streak": h["streak"],
            "baselineSleep": h.get("baseline_sleep"),
            "baselineCutoff": h.get("baseline_cutoff"),
            "baselineOffsetMin": h.get("baseline_offset", next((e.get("offset_min") for e in h.get("events", []) if e.get("kind") == "setup"), h["offset_min"])),
            "goalCutoffHM": (target_cutoff(cfg, key) - (dt.timedelta(minutes=cfg["horario"]["fin_de_semana_extra_min"]) if is_weekend_night(key) else dt.timedelta(0))).strftime("%H:%M"),
            "pending": h.get("pending", []),
            "nego": self.nego,
            "negoStage": self.stage(t)[0],
            "negoCap": min(self.stage(t)[1], max(0, weekly_budget(cfg, h) - week_used(h, nk))),
            "negoAnger": int(h["nights"].get(nk, {}).get("anger", 0)),
            "negoAttempts": sum(1 for p in h["nights"].get(nk, {}).get("pleas", []) if p.get("kind") in ("llm", "offline")),
            "negoMax": MAX_PLEAS,
            "negoLog": [{"text": p["text"], "reply": p["reply"], "minutes": p["minutes"], "verdict": p["verdict"]}
                        for p in h["nights"].get(nk, {}).get("pleas", [])][-6:],
            "bestStreak": h.get("best_streak", h["streak"]),
            "nightsKept": h.get("nights_kept", 0),
            "name": cfg.get("usuario", {}).get("nombre", ""),
            "treguaKind": ("panic" if rec.get("panic") else "extension") if tregua_left(rec, t) > 0 else "",
            "week": self.week_marks(key),
            "history": self.history_rows(key),
            "canEdit": self.can_edit(t) or not h["setup"],
            "settings": {
                "dormir": cfg["horario"]["dormir"], "despertar": cfg["horario"]["despertar"],
                "relajacion": cfg["horario"]["relajacion_min"], "finde": cfg["horario"]["fin_de_semana_extra_min"],
                "findeDespertar": cfg["horario"]["fin_de_semana_despertar_extra_min"],
                "tregua": cfg["panico"]["tregua_min"], "paso": cfg["transicion"]["paso_min"],
            },
            "budget": weekly_budget(cfg, h),
            "budgetUsed": week_used(h, key),
            "debtMin": h["nights"].get(key, {}).get("debt_min", 0),
            "extensionMin": h["nights"].get(key, {}).get("extension_min", 0),
            "weekend": is_weekend_night(key),
            "lastNight": None if not last else {
                "night": last_key,
                "complied": last.get("complied"),
                "lateMin": last.get("late_min"),
                "cutoff": last.get("final_cutoff"),
                "lastSeen": last.get("last_seen"),
                "sleepEst": last.get("sleep_est"),
                "panic": last.get("panic"),
                "deserter": last.get("deserter"),
            },
        }
        atomic_write(LIVE_PATH, json.dumps(live, ensure_ascii=False))

    def history_rows(self, key: str, n: int = 14) -> list[dict]:
        """Last n finished nights for the shell (oldest first)."""
        rows = []
        for k, r in sorted(self.h["nights"].items()):
            if k >= key or not r.get("evaluated"):
                continue
            ls = parse(r.get("last_seen"))
            fc = parse(r.get("final_cutoff"))
            rows.append({
                "night": k,
                "cutoff": fc.strftime("%H:%M") if fc else None,
                "lastSeen": ls.strftime("%H:%M") if ls else None,
                "lateMin": r.get("late_min", 0),
                "complied": r.get("complied"),
                "panic": bool(r.get("panic")),
                "deserter": bool(r.get("deserter")),      # graded red with "0 min late" otherwise
            })
        return rows[-n:]

    def week_marks(self, key: str) -> list[str]:
        """Last 7 nights, oldest first: ok | ext | red | none | today."""
        out = []
        d = dt.date.fromisoformat(key)
        for i in range(6, -1, -1):
            k = (d - dt.timedelta(days=i)).isoformat()
            r = self.h["nights"].get(k)
            if i == 0:
                out.append("today")
            elif not r or r.get("complied") is None:
                out.append("none")
            elif not r.get("complied"):
                out.append("red")
            else:
                out.append("ext" if r.get("extension_min") else "ok")
        return out

    def stop(self, *_):
        self.stopping = True

    def run(self):
        signal.signal(signal.SIGTERM, self.stop)
        signal.signal(signal.SIGINT, self.stop)
        log("Monban despierto. Config:", CONFIG_PATH, "DRY" if DRY else "")
        next_tick = 0.0
        while not self.stopping:
            if time.monotonic() >= next_tick:
                try:
                    self.tick()
                except Exception as e:  # noqa: BLE001 — never die on a bad tick
                    log("tick error:", repr(e))
                next_tick = time.monotonic() + 1.0
            try:
                self.finish_pleas()
            except Exception as e:  # noqa: BLE001
                log("plea error:", repr(e))
            try:
                data = self.sock.recv(4096)
                self.handle(data.decode(errors="replace").strip())
            except socket.timeout:
                pass
            except Exception as e:  # noqa: BLE001
                log("cmd error:", repr(e))
        if self.demo:
            self.demo_end()
        # A stop during the gate counts as desertion unless the system itself is going down.
        sysstate = run(["systemctl", "is-system-running"]).strip()
        shutting = "true" in run(["busctl", "get-property", "org.freedesktop.login1", "/org/freedesktop/login1",
                                  "org.freedesktop.login1.Manager", "PreparingForShutdown"])
        try:                                   # setup / the CLI restarting us on purpose, moments ago
            planned = time.time() - RESTART_MARK.stat().st_mtime < 30
        except OSError:
            planned = False
        RESTART_MARK.unlink(missing_ok=True)
        # once the night is under way (from the first warning), stopping the guard is
        # desertion unless the system itself is going down; before, the night would be
        # graded "kept" from the moment it was stopped
        # logging out: systemd stops us before the session target, so look for its queued stop job
        session_ending = bool(run(["systemctl", "--user", "show", "-p", "Job", "--value", "graphical-session.target"]).strip())
        t_end = now()
        by_day = self.last_phase in (None, "dia") and 8 <= t_end.hour < 20
        clean = sysstate == "stopping" or shutting or planned or session_ending or by_day
        self.h.setdefault("running", {})["clean_stop"] = clean
        self.h["running"]["planned"] = planned
        if not clean:
            key = night_key(now())
            night_record(self.h, key)["deserter"] = True
            add_event(self.h, "desercion", night=key)
        self.drone.stop()
        self.fx.grayscale(False)
        self.fx.nightlight(None)
        save_history(self.h)
        # a stop on a running night leaves its last state behind: the shell keeps (or drops) the gate
        # from it until the wake time, even if the shell restarts. A clean stop clears it.
        gone = by_day or sysstate == "stopping" or shutting or session_ending
        for f in ((LIVE_PATH, SOCK_PATH) if gone else (SOCK_PATH,)):
            f.unlink(missing_ok=True)
        log("Monban duerme.")


if __name__ == "__main__":
    if not (_XRD or os.environ.get("MONBAN_RUN_DIR")):
        sys.exit("monban: XDG_RUNTIME_DIR is not set; refusing to use a shared /tmp path")
    Daemon().run()
