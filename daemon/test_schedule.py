"""Schedule/rules tests. Run: python3 -m unittest daemon/test_schedule.py"""
import datetime as dt
import os
import sys
import tempfile
import tomllib
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
os.environ["MONBAN_DRY"] = "1"
import monban as M  # noqa: E402

CFG = tomllib.loads(M.DEFAULT_CONFIG)
T = dt.datetime.fromisoformat


class Schedule(unittest.TestCase):
    def h(self, **kw):
        h = M.empty_history()
        h.update(kw)
        return h

    def test_night_key_boundary(self):
        self.assertEqual(M.night_key(T("2026-12-02T23:00")), "2026-12-02")
        self.assertEqual(M.night_key(T("2026-12-03T02:00")), "2026-12-02")
        self.assertEqual(M.night_key(T("2026-12-03T15:00")), "2026-12-03")

    def test_the_last_advance_says_the_real_minutes(self):
        h = self.h(offset_min=10)
        r = M.night_record(h, "2026-12-02")
        r["last_seen"] = "2026-12-02T23:00:00"
        M.evaluate_night(CFG, h, "2026-12-02")
        self.assertEqual(h["offset_min"], 0)
        self.assertEqual(h["news_vars"]["transition.advance"]["step"], 10)

    def test_weekday_cutoff(self):  # Wed 2026-12-02
        self.assertEqual(M.cutoff(CFG, self.h(), "2026-12-02"), T("2026-12-02T23:20"))
        self.assertEqual(M.wake_time(CFG, "2026-12-02"), T("2026-12-03T08:00"))

    def test_weekend_cutoff(self):  # Fri 2026-12-04
        self.assertEqual(M.cutoff(CFG, self.h(), "2026-12-04"), T("2026-12-05T01:20"))
        self.assertEqual(M.wake_time(CFG, "2026-12-04"), T("2026-12-05T09:00"))

    def test_offset_and_clamp(self):
        h = self.h(offset_min=150)
        self.assertEqual(M.cutoff(CFG, h, "2026-12-02"), T("2026-12-03T01:50"))
        h = self.h(offset_min=900)  # clamp: 1 h before wake
        self.assertEqual(M.cutoff(CFG, h, "2026-12-02"), T("2026-12-03T07:00"))

    def test_phases(self):
        h = self.h()
        cases = {"21:00": "dia", "22:20": "aviso", "22:50": "gris", "23:10": "ultimos"}
        for hhmm, want in cases.items():
            self.assertEqual(M.phase_at(CFG, h, T("2026-12-02T" + hhmm))[0], want, hhmm)
        self.assertEqual(M.phase_at(CFG, h, T("2026-12-03T01:00"))[0], "cerrado")
        self.assertEqual(M.phase_at(CFG, h, T("2026-12-03T08:01"))[0], "dia")

    def test_tregua(self):
        h = self.h()
        M.night_record(h, "2026-12-02")["tregua_until"] = "2026-12-03T00:30:00"
        self.assertEqual(M.phase_at(CFG, h, T("2026-12-03T00:10"))[0], "tregua")
        self.assertEqual(M.phase_at(CFG, h, T("2026-12-03T00:31"))[0], "cerrado")

    def test_transition_advances_on_compliance(self):
        h = self.h(offset_min=150)
        r = M.night_record(h, "2026-12-02")
        r["last_seen"] = "2026-12-03T01:50:00"
        M.evaluate_night(CFG, h, "2026-12-02")
        self.assertTrue(r["complied"])
        self.assertEqual(h["offset_min"], 120)
        self.assertEqual(h["streak"], 1)

    def test_late_does_not_advance(self):
        h = self.h(offset_min=150, streak=4)
        r = M.night_record(h, "2026-12-02")
        r["last_seen"] = "2026-12-03T02:30:00"
        M.evaluate_night(CFG, h, "2026-12-02")
        self.assertFalse(r["complied"])
        self.assertEqual(h["offset_min"], 150)
        self.assertEqual(h["streak"], 0)

    def test_extension_complies_but_does_not_advance_and_creates_debt(self):
        h = self.h(offset_min=60)
        r = M.night_record(h, "2026-12-02")
        r["extension_min"] = 40
        r["last_seen"] = "2026-12-03T01:00:00"   # 23:20 + 60 + 40 = 01:00
        M.evaluate_night(CFG, h, "2026-12-02")
        self.assertTrue(r["complied"])
        self.assertEqual(h["offset_min"], 60)
        self.assertEqual(h["nights"]["2026-12-03"]["debt_min"], 20)

    def test_panic_breaks(self):
        h = self.h()
        r = M.night_record(h, "2026-12-02")
        r["panic"] = 1
        M.evaluate_night(CFG, h, "2026-12-02")
        self.assertFalse(r["complied"])

    def test_maintenance_after_7_at_target(self):
        h = self.h(offset_min=0)
        d = dt.date(2026, 12, 1)
        for i in range(7):
            k = (d + dt.timedelta(days=i)).isoformat()
            M.night_record(h, k)["last_seen"] = M.iso(M.cutoff(CFG, h, k) - dt.timedelta(minutes=5))
            M.evaluate_night(CFG, h, k)
        self.assertEqual(h["mode"], "mantenimiento")

    def test_drift_sets_strict(self):
        h = self.h(mode="mantenimiento")
        d = dt.date(2026, 12, 1)
        for i in range(3):
            k = (d + dt.timedelta(days=i)).isoformat()
            M.night_record(h, k)["last_seen"] = M.iso(M.cutoff(CFG, h, k) + dt.timedelta(minutes=60))
            M.evaluate_night(CFG, h, k)
        self.assertTrue(h["strict"])
        self.assertEqual(M.weekly_budget(CFG, h), 90)


class Commands(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        M.CONFIG_PATH = base / "config.toml"
        M.STATE_DIR = base / "state"
        M.HISTORY_PATH = M.STATE_DIR / "history.json"
        M.RUN_DIR = base / "run"
        M.LIVE_PATH = M.RUN_DIR / "state.json"
        M.SOCK_PATH = M.RUN_DIR / "ctl.sock"
        M.SEAL_PATHS = [base / "seal-a.json", base / "seal-b.json"]
        M.RESTART_MARK = M.RUN_DIR / "restart-ok"
        M.UNIT_PATH = base / "monban.service"
        M.SETUP_LOCK = base / "setup.lock"
        M.LOCALTIME = str(base / "localtime")       # no zone: the guard keeps the process's own
        M.NOTICES = M.RUN_DIR / "notices"

    def tearDown(self):
        self.tmp.cleanup()

    def test_warnings_taken_back(self):
        """Omarchy keeps critical cards up: the guard dismisses its own, each title once, and only once."""
        calls, started = [], []
        dry, run, Thread = M.DRY, M.run, M.threading.Thread

        class Rec(Thread):
            def start(self):
                super().start(); started.append(self)
        M.DRY, M.run, M.threading.Thread = False, (lambda cmd, timeout=5: calls.append(cmd) or ""), Rec
        try:
            M.notify("門 Una hora", "x", "critical", 0)
            M.notify("閃 Uno", "y", "critical", 60000)
            M.notify("閃 Uno", "z", "critical", 60000)
            calls.clear()
            M.clear_notices()
            for t in started:
                t.join(2)
            self.assertEqual([c[-1] for c in calls], ["門 Una hora", "閃 Uno"])
            self.assertTrue(all(c[:4] == ["omarchy-shell", "-q", "notifications", "dismiss"] for c in calls))
            self.assertFalse(M.NOTICES.exists())
            calls.clear(); M.clear_notices()
            self.assertEqual(calls, [])
        finally:
            M.DRY, M.run, M.threading.Thread = dry, run, Thread

    def test_warnings_go_past_the_cut(self):
        seen = []
        clear = M.clear_notices
        M.clear_notices = lambda: seen.append(M.now())
        os.environ["MONBAN_NOW"] = "2026-12-02T18:00"
        try:
            d = M.Daemon()
            d.handle("setup 01:50")
            d.tick()
            c = M.parse(__import__("json").loads(M.LIVE_PATH.read_text())["cutoff"])
            seen.clear()
            for at, phase in ((c - dt.timedelta(minutes=50), "aviso"), (c - dt.timedelta(minutes=5), "ultimos")):
                os.environ["MONBAN_NOW"] = at.isoformat(timespec="minutes")
                d.tick()
                self.assertEqual(d.last_phase, phase)
            self.assertEqual(seen, [])          # the warnings stay while they still hold
            os.environ["MONBAN_NOW"] = (c + dt.timedelta(minutes=1)).isoformat(timespec="minutes")
            d.tick()
            self.assertEqual(d.last_phase, "cerrado")
            self.assertEqual(len(seen), 1)
        finally:
            M.clear_notices = clear
            del os.environ["MONBAN_NOW"]

    def test_setup_offset_from_real_bedtime(self):
        os.environ["MONBAN_NOW"] = "2026-12-02T18:00"
        try:
            d = M.Daemon()
            d.handle("setup 01:50")
            self.assertEqual(d.h["offset_min"], 150)  # 01:50 vs 23:20
            d.tick()
            self.assertTrue(M.LIVE_PATH.exists())
        finally:
            del os.environ["MONBAN_NOW"]

    def test_panic_requires_wait(self):
        os.environ["MONBAN_NOW"] = "2026-12-03T01:00"
        try:
            d = M.Daemon()
            d.handle("panic-start")
            d.handle("panic-confirm")
            key = "2026-12-02"
            self.assertEqual(d.h["nights"][key]["panic"], 0)
            d.h["nights"][key]["panic_started"] = "2026-12-03T00:50:00"
            d.handle("panic-confirm")
            self.assertEqual(d.h["nights"][key]["panic"], 1)
            self.assertEqual(M.phase_at(d.cfg, d.h, M.now())[0], "tregua")
        finally:
            del os.environ["MONBAN_NOW"]


class JudgeLanguage(unittest.TestCase):
    def test_reply_language_is_named_in_english(self):
        self.assertIn("in English", M.system_prompt("Ana", "en"))
        if (M.Path("/usr/share/omarchy/default/i18n/locales.json")).exists():
            self.assertIn("Japanese", M.system_prompt("Ana", "ja"))
        self.assertNotIn("código", M.system_prompt("Ana", "en").split("LANGUAGE:")[1])


class PluginRev(unittest.TestCase):
    def test_reads_loose_and_packed_refs_and_runtime_copy(self):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            d = M.Path(tmp)
            (d / ".git/refs/heads").mkdir(parents=True)
            (d / ".git/HEAD").write_text("ref: refs/heads/main\n")
            self.assertEqual(M.plugin_rev(d), "")
            (d / ".git/packed-refs").write_text("# pack\nabc123 refs/heads/main\n")
            self.assertEqual(M.plugin_rev(d), "abc123")
            (d / ".git/refs/heads/main").write_text("def456\n")
            self.assertEqual(M.plugin_rev(d), "def456")
            (d / ".rev").write_text("fff\n")
            self.assertEqual(M.plugin_rev(d), "fff")


class Shader(unittest.TestCase):
    def test_reads_only_a_real_user_shader(self):
        self.assertEqual(M.user_shader_from("str: \nset: true"), "")
        self.assertEqual(M.user_shader_from("str: [[EMPTY]]\nset: false"), "")
        self.assertEqual(M.user_shader_from("str: /nonexistent/x.frag\nset: true"), "")
        with tempfile.NamedTemporaryFile(suffix=".frag") as f:
            self.assertEqual(M.user_shader_from("str: %s\nset: true" % f.name), f.name)


class AntiCheat(Commands):
    def daemon_at(self, when):
        os.environ["MONBAN_NOW"] = when
        M._T0 = __import__("time").monotonic()
        d = M.Daemon()
        d.handle("setup 01:30")
        return d

    def tearDown(self):
        os.environ.pop("MONBAN_NOW", None)
        M.DEMO_SHIFT[0] = M.dt.timedelta(0)
        super().tearDown()

    def test_start_only_earlier(self):
        d = self.daemon_at("2026-12-02T18:00")
        d.handle("set start 02:30")
        self.assertEqual(M.cutoff(d.cfg, d.h, "2026-12-02").strftime("%H:%M"), "01:30")
        d.handle("set start 01:00")
        self.assertEqual(M.cutoff(d.cfg, d.h, "2026-12-02").strftime("%H:%M"), "01:00")

    def test_loosening_waits_a_day(self):
        d = self.daemon_at("2026-12-02T18:00")
        d.handle("set fin_de_semana_extra_min 60")      # stricter: at once
        self.assertEqual(d.cfg["horario"]["fin_de_semana_extra_min"], 60)
        d.handle("set fin_de_semana_extra_min 120")     # looser: tomorrow
        self.assertEqual(d.cfg["horario"]["fin_de_semana_extra_min"], 60)
        self.assertEqual(d.h["pending"][0]["applyOn"], "2026-12-03")
        d.handle("set fin_de_semana_extra_min 30")      # stricter: immediate, drops the request
        self.assertEqual(d.cfg["horario"]["fin_de_semana_extra_min"], 30)
        self.assertEqual(d.h["pending"], [])

    def test_the_weekend_keeps_seven_hours_too(self):
        d = self.daemon_at("2026-12-02T18:00")         # 00:00–08:00; Fri/Sat 02:00–09:00
        d.handle("set fin_de_semana_extra_min 240")     # Fri/Sat 04:00–09:00: refused
        self.assertEqual(d.h.get("pending", []), [])
        d.handle("set fin_de_semana_despertar_extra_min 180")   # 02:00–11:00: fine, queued
        self.assertEqual(d.h["pending"][0]["value"], 180)

    def test_wake_changes_always_wait_a_day(self):
        d = self.daemon_at("2026-12-02T18:00")
        d.handle("set fin_de_semana_extra_min 60")      # (so the weekend keeps 7 h with an earlier wake)
        d.handle("set despertar 09:00")                 # sleeping in: waits
        self.assertEqual(d.cfg["horario"]["despertar"], "08:00")
        d.handle("set despertar 07:30")                 # earlier would lift the gate sooner: waits too
        self.assertEqual(d.cfg["horario"]["despertar"], "08:00")
        self.assertEqual(d.h["pending"][0]["value"], "07:30")
        d.handle("set despertar 06:30")                 # would leave < 7 h: refused
        self.assertEqual(d.h["pending"][0]["value"], "07:30")

    def test_cancelling_a_wake_drops_the_weekend_it_allowed(self):
        d = self.daemon_at("2026-12-02T18:00")         # Fri/Sat 02:00–09:00: exactly 7 h
        d.handle("set despertar 08:30")                 # queued: weekend 02:00–09:30
        d.handle("set fin_de_semana_extra_min 135")     # 02:15–09:30, 7 h 15: queued too
        self.assertEqual(len(d.h["pending"]), 2)
        d.handle("set cancel despertar")                # without the later wake: 02:15–09:00, 6 h 45
        self.assertEqual(d.h["pending"], [])

    def test_an_hour_typed_without_its_zero_is_kept(self):
        d = self.daemon_at("2026-12-02T18:00")
        d.handle("set fin_de_semana_extra_min 60")      # (so the weekend keeps 7 h with a later bedtime)
        d.handle("set dormir 0:30")                     # later: queued, written as 00:30
        self.assertEqual(d.h["pending"][0]["value"], "00:30")
        M.save_history(d.h)
        self.assertEqual(M.load_history()["pending"][0]["value"], "00:30")   # a restart keeps it

    def test_a_hand_edited_history_follows_the_seal(self):
        d = self.daemon_at("2026-12-03T01:00")         # Wednesday night, behind the T-30
        key = "2026-12-02"
        M.night_record(d.h, key)
        M.save_history(d.h)
        raw = M.json.loads(M.HISTORY_PATH.read_text())
        raw["settings"]["dormir"] = "04:00"             # looser, and valid
        raw.pop("rules", None); raw.pop("running", None)
        raw["nights"][key]["extension_min"] = 400
        raw["nights"][key]["tregua_until"] = "2026-12-03T07:00:00"
        M.HISTORY_PATH.write_text(M.json.dumps(raw))
        h = M.load_history()
        self.assertEqual(h["settings"]["dormir"], "00:00")
        self.assertEqual(h["nights"][key]["extension_min"], 0)
        self.assertNotIn("tregua_until", h["nights"][key])

    def test_a_night_from_before_the_contract_is_day(self):
        # sealed on a Sunday at 08:30, before Saturday night's wake (08:00 + 60): nothing is closed
        d = self.daemon_at("2026-12-06T08:30")
        t = M.now()
        self.assertEqual(M.phase_at(d.cfg, d.h, t)[0], "dia")
        self.assertTrue(d.can_edit(t))
        self.assertEqual(d.upcoming_key(t), "2026-12-06")

    def test_a_later_wake_applied_in_the_morning_keeps_the_night_open(self):
        d = self.daemon_at("2026-12-08T10:05")         # Tuesday by day
        d.handle("set fin_de_semana_extra_min 60")
        d.handle("set despertar 09:00")                 # for Wednesday on
        os.environ["MONBAN_NOW"] = "2026-12-09T08:05"   # the lid was closed all night; opened at 08:05
        M._T0 = __import__("time").monotonic()
        d.tick()
        self.assertEqual(d.cfg["horario"]["despertar"], "09:00")
        self.assertEqual(M.phase_at(d.cfg, d.h, M.now())[0], "dia")

    def test_sealing_on_a_friday_starts_the_road_from_the_habit(self):
        d = self.daemon_at("2026-12-04T18:00")         # Friday: "lately I shut down at 01:30"
        self.assertEqual(d.h["offset_min"], 130)        # from the weekday goal 23:20, as on any other day
        self.assertEqual(M.cutoff(d.cfg, d.h, "2026-12-07").strftime("%H:%M"), "01:30")   # Monday: the habit
        self.assertEqual(M.cutoff(d.cfg, d.h, "2026-12-04").strftime("%H:%M"), "03:30")   # Friday: + the extra

    def test_sealing_late_gives_tonight_an_hour_not_the_whole_road(self):
        d = self.daemon_at("2026-12-03T01:30")         # Wednesday night, sealing "01:30" at 01:30
        self.assertEqual(d.h["offset_min"], 130)        # 23:20 → 01:30, not → 02:30
        self.assertEqual(M.cutoff(d.cfg, d.h, "2026-12-02").strftime("%H:%M"), "02:30")   # tonight: an hour
        self.assertEqual(M.cutoff(d.cfg, d.h, "2026-12-03").strftime("%H:%M"), "01:30")   # tomorrow: the road

    def test_a_second_onboarding_seals_its_own_answers(self):
        os.environ["MONBAN_NOW"] = "2026-12-02T18:00"
        M._T0 = __import__("time").monotonic()
        M.Daemon()                                      # the guard ran once before any seal
        M.CONFIG_PATH.write_text(M.CONFIG_PATH.read_text().replace('dormir = "00:00"', 'dormir = "23:00"'))
        d = M.Daemon()
        d.handle("setup 01:30")
        self.assertEqual(d.h["settings"]["dormir"], "23:00")
        self.assertEqual(d.cfg["horario"]["dormir"], "23:00")

    def test_a_goal_before_21_is_measured_from_21(self):
        cfg = M.coerce({**CFG, "horario": {**CFG["horario"], "dormir": "21:30", "relajacion_min": 90}})
        self.assertEqual(M.target_cutoff(cfg, "2026-12-02").strftime("%H:%M"), "21:00")
        self.assertEqual(M.target_cutoff(cfg, "2026-12-04").strftime("%H:%M"), "23:00")   # Friday: 21:00 + 120

    def test_won_minutes_dont_become_offset(self):
        d = self.daemon_at("2026-12-02T18:00")         # tonight 01:30
        d.grant(60, M.now())
        d.handle("set start 01:15")
        self.assertEqual(d.h["offset_min"], 115)        # 23:20 + 115 = 01:15, the 60 won stay apart

    def test_night_graded_with_its_own_cutoff(self):
        d = self.daemon_at("2026-12-02T18:00")
        rec = M.night_record(d.h, "2026-12-02")
        c = M.cutoff(d.cfg, d.h, "2026-12-02")
        rec["cutoff_seen"] = M.iso(c)
        rec["last_seen"] = M.iso(c)
        d.h["offset_min"] -= 60                         # moved earlier the next morning
        M.evaluate_night(d.cfg, d.h, "2026-12-02")
        self.assertTrue(rec["complied"])

    def test_no_surrender_outside_the_gate(self):
        d = self.daemon_at("2026-12-02T18:00")
        d.handle("panic-start")
        self.assertNotIn("panic_started", M.night_record(d.h, d.night_at(M.now())[1]))

    def test_demo_is_throwaway(self):
        d = self.daemon_at("2026-12-02T16:00")
        before = M.json.dumps(d.h, sort_keys=True)
        d.handle("demo")
        self.assertTrue(d.demo)
        d.demo["t0"] -= 30                     # jump to the last 20 s...
        d.tick()
        M.DEMO_SHIFT[0] += M.dt.timedelta(seconds=30)   # ...and past the cut
        d.tick()
        ph = M.phase_at(d.cfg, d.h, M.now())[0]
        self.assertEqual(ph, "cerrado")
        d.handle("panic-start")
        d.handle("demo-end")
        self.assertEqual(M.json.dumps(d.h, sort_keys=True), before)
        self.assertEqual(M.DEMO_SHIFT[0], M.dt.timedelta(0))

    def test_config_file_cannot_loosen_any_rule(self):
        d = self.daemon_at("2026-12-02T18:00")
        txt = M.CONFIG_PATH.read_text().replace("presupuesto_transicion_min = 90", "presupuesto_transicion_min = 600")
        txt = txt.replace('no_cerrar = []', 'no_cerrar = ["firefox"]')
        M.CONFIG_PATH.write_text(txt)
        d.cfg_mtime = 0
        d.reload_config()
        self.assertEqual(d.cfg["extensiones"]["presupuesto_transicion_min"], 90)
        self.assertNotIn("firefox", d.cfg["corte"]["no_cerrar"])

    def test_bad_config_values_fall_back(self):
        cfg = M.coerce({"corte": {"temperatura_luz": "3200"}, "panico": {"espera_min": -4}, "horario": {"dormir": "25:99"}})
        self.assertEqual(cfg["corte"]["temperatura_luz"], 3200)
        self.assertEqual(cfg["panico"]["espera_min"], 5)
        self.assertEqual(cfg["horario"]["dormir"], "00:00")

    def test_daytime_grant_goes_to_tonight(self):
        d = self.daemon_at("2026-12-03T10:00")      # morning after the night of the 2nd
        d.grant(15, M.now())
        self.assertEqual(d.h["nights"]["2026-12-03"]["extension_min"], 15)
        self.assertEqual(d.h["nights"].get("2026-12-02", {}).get("extension_min", 0), 0)

    def test_minutes_won_after_cut_are_not_lateness(self):
        d = self.daemon_at("2026-12-02T18:00")
        rec = M.night_record(d.h, "2026-12-02")
        c = M.cutoff(d.cfg, d.h, "2026-12-02")
        rec["tregua_until"] = M.iso(c + M.dt.timedelta(minutes=20))
        rec["last_seen"] = M.iso(c + M.dt.timedelta(minutes=19))
        M.evaluate_night(d.cfg, d.h, "2026-12-02")
        self.assertTrue(rec["complied"])

    def test_deleted_history_keeps_the_contract(self):
        d = self.daemon_at("2026-12-02T18:00")
        d.handle("set dormir 23:30")
        M.save_history(d.h)
        M.HISTORY_PATH.unlink()
        M.HISTORY_PATH.with_suffix(".json.1").unlink(missing_ok=True)
        h = M.load_history()
        self.assertTrue(h["setup"])
        self.assertEqual(h["settings"]["dormir"], "23:30")
        d2 = M.Daemon()
        self.assertFalse(d2.can_edit(M.dt.datetime.combine(M.dt.date.today(), M.dt.time(10, 0))))

    def test_a_mangled_history_still_guards_and_stays_strict(self):
        d = self.daemon_at("2026-12-03T01:00")
        rec = M.night_record(d.h, "2026-12-02")
        rec.update(panic=1, extension_min=30, pleas=[{"t": "2026-12-03T00:50:00", "text": "a", "reply": "b",
                                                      "minutes": 30, "verdict": "partial", "kind": "llm"}])
        M.save_history(d.h)
        raw = M.json.loads(M.HISTORY_PATH.read_text())
        n = raw["nights"]["2026-12-02"]
        n.update(panic="x", extension_min=None, evaluated="yes", cut_at="2026-13-45T99:00:00",
                 last_seen=5, fired={"a": 1}, pleas=True)
        raw.update(streak="7", first_night=True, settings={"dormir": "99:99"}, rules="x", events=[1, {"kind": 2}])
        M.HISTORY_PATH.write_text(M.json.dumps(raw))
        d2 = M.Daemon()
        r2 = d2.h["nights"]["2026-12-02"]
        self.assertEqual((r2["panic"], r2["extension_min"]), (1, 30))     # the seal's copy, not a fresh night
        self.assertEqual(len(r2["pleas"]), 1)                               # still one plea asked
        self.assertIs(r2["evaluated"], False)                                # as sealed (the night is still on)
        self.assertEqual(d2.h["settings"]["dormir"], "00:00")
        d2.tick()
        d2.handle("plea necesito diez minutos para guardar")
        self.assertEqual(d2.cfg["horario"]["dormir"], "00:00")

    def test_one_panic_a_night(self):
        d = self.daemon_at("2026-12-03T01:00")
        rec = d.h["nights"]["2026-12-02"] = M.night_record(d.h, "2026-12-02")
        rec["panic"] = 1
        d.handle("panic-start")
        self.assertNotIn("panic_started", rec)

    def test_no_judge_no_minutes(self):
        d = self.daemon_at("2026-12-02T18:00")
        M.save_user_config("ia", "motor", "ninguno")
        d.cfg_mtime = 0
        d.reload_config()
        d.handle("plea necesito media hora para terminar un informe importante")
        self.assertEqual(d.nego["status"], "done")
        self.assertEqual(d.nego["minutes"], 0)

    def test_start_must_be_a_night_time(self):
        d = self.daemon_at("2026-12-02T18:00")
        d.handle("set start 13:00")
        self.assertEqual(M.cutoff(d.cfg, d.h, "2026-12-02").strftime("%H:%M"), "01:30")

    def test_out_of_range_settings_refused(self):
        d = self.daemon_at("2026-12-02T18:00")
        d.handle("set fin_de_semana_despertar_extra_min -900")
        d.handle("set tregua_min -500")
        self.assertEqual(d.cfg["horario"]["fin_de_semana_despertar_extra_min"], 60)
        self.assertEqual(d.cfg["panico"]["tregua_min"], 30)

    def test_gate_stays_down_after_the_cut(self):
        d = self.daemon_at("2026-12-02T18:00")
        rec = M.night_record(d.h, "2026-12-02")
        c = M.cutoff(d.cfg, d.h, "2026-12-02")
        rec["cut_at"] = M.iso(c)
        # the clock goes back an hour (DST): still shut
        self.assertEqual(M.phase_at(d.cfg, d.h, c - M.dt.timedelta(minutes=40))[0], "cerrado")

    def test_late_sealing_gives_an_hour(self):
        os.environ["MONBAN_NOW"] = "2026-12-03T01:30"
        M._T0 = __import__("time").monotonic()
        d = M.Daemon()
        d.handle("setup 01:00")
        c = M.cutoff(d.cfg, d.h, "2026-12-02")
        self.assertGreaterEqual(c, M.dt.datetime(2026, 12, 3, 2, 30))

    def fresh(self, when):
        os.environ["MONBAN_NOW"] = when
        M._T0 = __import__("time").monotonic()
        return M.Daemon()

    def test_nothing_is_enforced_before_sealing(self):
        d = self.fresh("2026-12-02T23:30")              # goal cut 23:00 is already past
        d.tick()
        self.assertNotIn("cut_at", M.night_record(d.h, "2026-12-02"))
        d.handle("setup 02:00")
        d.tick()
        self.assertEqual(M.phase_at(d.cfg, d.h, M.now())[0], "dia")
        self.assertEqual(M.cutoff(d.cfg, d.h, "2026-12-02").strftime("%H:%M"), "02:00")

    def test_sealing_in_the_morning_is_for_tonight(self):
        d = self.fresh("2026-12-03T07:30")              # before the 08:00 wake
        d.handle("setup 02:00")
        d.tick()
        self.assertEqual(M.cutoff(d.cfg, d.h, "2026-12-03"), M.dt.datetime(2026, 12, 4, 2, 0))
        self.assertNotIn("cut_at", M.night_record(d.h, "2026-12-02"))
        os.environ["MONBAN_NOW"] = "2026-12-03T09:00"; M._T0 = __import__("time").monotonic()
        d.tick()
        r = M.night_record(d.h, "2026-12-02")
        self.assertTrue(r.get("evaluated"))
        self.assertIsNone(r.get("complied"))                              # graded neutral, not "late"

    def test_wake_after_noon_still_seals(self):
        d = self.fresh("2026-12-02T18:00")
        M.save_user_config("usuario", "nombre", "Ana")
        d.cfg["horario"]["despertar"] = "13:00"; d.cfg["horario"]["dormir"] = "05:00"
        d.handle("setup 06:00")
        self.assertTrue(d.h["setup"])

    def test_wake_later_applied_in_the_morning_does_not_reclose_the_gate(self):
        d = self.daemon_at("2026-12-02T20:45")
        rec = M.night_record(d.h, "2026-12-02")
        c = M.cutoff(d.cfg, d.h, "2026-12-02")
        rec.update(cut_at=M.iso(c), cutoff_seen=M.iso(c), wake_seen="2026-12-03T08:00:00")
        d.cfg["horario"]["despertar"] = "09:00"           # the queued "wake later" just applied
        self.assertEqual(M.phase_at(d.cfg, d.h, M.dt.datetime(2026, 12, 3, 8, 30))[0], "dia")

    def test_only_network_and_server_failures_earn_the_offline_grace(self):
        import urllib.error, io
        err = lambda code: urllib.error.HTTPError("u", code, "x", {}, io.BytesIO())
        self.assertFalse(M.transient(err(401)))
        self.assertFalse(M.transient(err(402)))
        self.assertFalse(M.transient(err(400)))
        self.assertTrue(M.transient(err(503)))
        self.assertTrue(M.transient(urllib.error.URLError("down")))
        self.assertFalse(M.transient(ValueError("garbage")))
        self.assertFalse(M.transient(FileNotFoundError("no key")))

    def test_seven_hours_count_what_is_queued_and_never_wrap(self):
        d = self.daemon_at("2026-12-02T10:00")
        d.h["settings"].update(dormir="04:00", despertar="12:00")
        self.assertFalse(d.sleep_window_ok("despertar", "03:00"))   # wake before bed is not 23 h
        d.h["settings"].update(dormir="00:00", despertar="08:00")
        d.h["pending"] = [{"name": "dormir", "value": "01:00", "applyOn": "2026-12-03"}]
        self.assertFalse(d.sleep_window_ok("despertar", "07:00"))   # 01:00 → 07:00 is 6 h

    def test_judge_chosen_by_day_survives_a_night_restart_and_follows_the_file_by_day(self):
        d = self.daemon_at("2026-12-02T18:00")
        M.save_user_config("ia", "motor", "ninguno"); d.cfg_mtime = 0; d.tick()
        self.assertEqual(d.h["ia_day"]["motor"], "ninguno")
        M.save_user_config("ia", "motor", "openrouter")              # edited at night...
        os.environ["MONBAN_NOW"] = "2026-12-02T22:00"; M._T0 = __import__("time").monotonic()
        d2 = M.Daemon()                                              # ...and the guard restarted
        self.assertEqual(d2.cfg["ia"]["motor"], "ninguno")
        os.environ["MONBAN_NOW"] = "2026-12-03T10:00"; M._T0 = __import__("time").monotonic()
        d2.tick(); d2.tick()
        self.assertEqual(d2.cfg["ia"]["motor"], "openrouter")       # the morning after, the file wins

    def test_cancelling_the_queued_wake_drops_the_bedtime_it_allowed(self):
        d = self.daemon_at("2026-12-02T10:00")
        d.handle("set fin_de_semana_extra_min 60")                   # (so the weekend keeps 7 h too)
        d.handle("set despertar 09:00")
        d.handle("set dormir 01:30")                                 # 7.5 h only with the queued 09:00
        names = [p["name"] for p in d.h["pending"]]
        self.assertIn("dormir", names)
        d.handle("set cancel despertar")
        self.assertEqual(d.h["pending"], [])

    def test_tonight_after_a_later_wake_is_the_next_night(self):
        d = self.daemon_at("2026-12-02T20:45")
        M.night_record(d.h, "2026-12-02")["wake_seen"] = "2026-12-03T08:00:00"
        d.cfg["horario"]["despertar"] = "09:00"
        self.assertEqual(d.upcoming_key(M.dt.datetime(2026, 12, 3, 8, 30)), "2026-12-03")

    def test_opening_the_laptop_late_doesnt_make_tonight_late(self):
        def at(when):
            os.environ["MONBAN_NOW"] = when; M._T0 = __import__("time").monotonic()
        d = self.daemon_at("2026-12-08T18:00")
        d.handle("setup 23:50")
        for when in ("2026-12-08T21:00", "2026-12-08T22:00"):
            at(when); d.tick()
        for when in ("2026-12-09T23:30", "2026-12-09T23:31", "2026-12-10T08:10"):   # off all day, opened late
            at(when); d.tick()
        self.assertNotEqual(M.night_record(d.h, "2026-12-09").get("complied"), False)

    def test_minutes_won_move_the_cut_the_night_is_graded_against(self):
        d = self.daemon_at("2026-12-02T18:00")
        rec = M.night_record(d.h, "2026-12-02")
        c = M.cutoff(d.cfg, d.h, "2026-12-02")
        rec["cutoff_seen"] = M.iso(c)
        d.grant(75, M.now())
        self.assertEqual(rec["cutoff_seen"], M.iso(c + M.dt.timedelta(minutes=75)))

    def test_night_is_graded_at_wake_not_at_15h(self):
        d = self.daemon_at("2026-12-02T20:45")
        before = M.cutoff(d.cfg, d.h, "2026-12-03")
        rec = M.night_record(d.h, "2026-12-02")
        c = M.cutoff(d.cfg, d.h, "2026-12-02")
        rec.update(last_seen=M.iso(c - M.dt.timedelta(seconds=1)), cutoff_seen=M.iso(c), cut_at=M.iso(c))
        os.environ["MONBAN_NOW"] = "2026-12-03T07:30"           # still the night: not yet
        M._T0 = __import__("time").monotonic()
        d.tick()
        self.assertFalse(M.night_record(d.h, "2026-12-02")["evaluated"])
        os.environ["MONBAN_NOW"] = "2026-12-03T13:23"           # the machine comes back at midday
        M._T0 = __import__("time").monotonic()
        d.tick()
        self.assertTrue(M.night_record(d.h, "2026-12-02")["complied"])
        step = d.cfg["transicion"]["paso_min"]
        self.assertEqual(M.cutoff(d.cfg, d.h, "2026-12-03"), before - M.dt.timedelta(minutes=step))
        self.assertEqual(d.night_at(M.now())[2], before - M.dt.timedelta(minutes=step))

    def test_demo_refused_close_to_the_cut(self):
        d = self.daemon_at("2026-12-03T00:45")       # cut 01:30: the real T-60 has passed
        d.handle("demo")
        self.assertIsNone(d.demo)

    def test_demo_in_the_evening_ends_before_the_real_night(self):
        d = self.daemon_at("2026-12-02T20:15")
        c = M.cutoff(d.cfg, d.h, "2026-12-02")
        d.handle("demo")
        if c - M.real_now() <= M.DEMO_MARGIN:
            self.assertIsNone(d.demo)
            return
        self.assertTrue(d.demo)
        M._T0 -= (c - M.real_now() - M.DEMO_MARGIN).total_seconds() + 1   # real clock reaches T-60
        d.tick()
        self.assertIsNone(d.demo)
        self.assertEqual(M.DEMO_SHIFT[0], M.dt.timedelta(0))

    def test_goal_change_keeps_tonight(self):
        d = self.daemon_at("2026-12-02T18:00")
        d.handle("set dormir 23:30")
        self.assertEqual(M.cutoff(d.cfg, d.h, "2026-12-02").strftime("%H:%M"), "01:30")
        self.assertEqual(M.target_cutoff(d.cfg, "2026-12-02").strftime("%H:%M"), "22:50")

    def test_config_file_cannot_loosen(self):
        d = self.daemon_at("2026-12-02T18:00")
        M.CONFIG_PATH.write_text(M.CONFIG_PATH.read_text().replace('dormir = "00:00"', 'dormir = "03:00"'))
        d.cfg_mtime = 0
        d.reload_config()
        self.assertEqual(d.cfg["horario"]["dormir"], "00:00")

    def test_no_edits_at_night(self):
        d = self.daemon_at("2026-12-02T22:30")
        d.handle("set relajacion_min 90")
        self.assertEqual(d.cfg["horario"]["relajacion_min"], 40)


class SealVote(unittest.TestCase):
    """The contract lives in three copies (two seals and the history): one edited file is outvoted."""
    setUp = Commands.setUp
    tearDown = Commands.tearDown

    def sealed(self):
        import json
        os.environ["MONBAN_NOW"] = "2026-12-07T18:00"
        self.addCleanup(os.environ.pop, "MONBAN_NOW", None)
        d = M.Daemon()
        self.addCleanup(d.sock.close)
        d.handle("setup 01:00")
        d.h.setdefault("settings", {})["relajacion_min"] = 40
        M.night_record(d.h, "2026-12-07")["extension_min"] = 10
        M.save_history(d.h)
        self.json = json
        return d

    def edit(self, path, fn):
        o = self.json.loads(path.read_text()); fn(o); path.write_text(self.json.dumps(o))

    def test_one_seal_cannot_loosen(self):
        self.sealed()
        def loosen(o):
            o["settings"]["relajacion_min"] = 0
            o["nights"]["2026-12-07"]["extension_min"] = 240
            o["pending"] = [{"name": "dormir", "value": "03:00", "applyOn": "2026-12-08"}]
            o["rules"]["transicion"].pop("paso_min", None)
            o["saved_at"] = "2099-01-01T00:00:00"          # and claims to be the newest
        for seal in M.SEAL_PATHS:
            with self.subTest(seal=seal.name):
                snap = seal.read_text()
                self.edit(seal, loosen)
                h = M.load_history()
                self.assertEqual(h["settings"]["relajacion_min"], 40)
                self.assertEqual(h["nights"]["2026-12-07"]["extension_min"], 10)
                self.assertEqual(h.get("pending", []), [])
                self.assertIn("paso_min", h["rules"]["transicion"])
                seal.write_text(snap)

    def test_edited_history_outvoted(self):
        self.sealed()
        self.edit(M.HISTORY_PATH, lambda o: o["settings"].update(relajacion_min=0))
        self.assertEqual(M.load_history()["settings"]["relajacion_min"], 40)

    def test_history_gone_seals_rebuild(self):
        self.sealed()
        M.HISTORY_PATH.unlink()
        M.HISTORY_PATH.with_suffix(".json.1").unlink(missing_ok=True)
        h = M.load_history()
        self.assertTrue(h["setup"])
        self.assertEqual(h["settings"]["relajacion_min"], 40)

    def test_huge_minutes_dont_crash_the_cut(self):
        self.sealed()
        for f in ("debt_min", "extension_min", "setup_grace_min"):
            with self.subTest(field=f):
                for p in [M.HISTORY_PATH, *M.SEAL_PATHS]:
                    self.edit(p, lambda o: o["nights"]["2026-12-07"].update({f: 10 ** 12}))
                h = M.load_history()
                M.cutoff(CFG, h, "2026-12-07")          # must not overflow


class Plurals(unittest.TestCase):
    def test_a_line_takes_the_form_for_its_count(self):
        old = M.language
        try:
            M.language = lambda: "ru"
            line = {"count": "n", "one": "{n} ночь", "few": "{n} ночи", "many": "{n} ночей", "other": "{n} ночи"}
            self.assertEqual([M._fill(line, {"n": k}) for k in (1, 3, 5, 21, 22, 111)],
                             ["1 ночь", "3 ночи", "5 ночей", "21 ночь", "22 ночи", "111 ночей"])
            self.assertIsNone(M._fill(line, {"n": ""}))          # no count: the variant is skipped
            M.language = lambda: "en"
            self.assertEqual(M._fill({"count": "n", "one": "{n} night", "other": "{n} nights"}, {"n": 1}), "1 night")
        finally:
            M.language = old

    def test_the_guard_counts_like_the_checker(self):
        sys.path.insert(0, str(Path(__file__).parent.parent / "dev"))
        import plural
        for code in ("en", "fr", "pt", "pl", "ru", "sl", "lt", "lv", "ro", "ar", "he", "ga", "ja", "is", "fil"):
            self.assertEqual([M.plural_category(code, n) for n in range(300)], [plural.category(code, n) for n in range(300)], code)


if __name__ == "__main__":
    unittest.main()
