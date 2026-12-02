# 門番 Monban

**A samurai gatekeeper for your nights.** An [Omarchy](https://omarchy.org) shell plugin that walks your bedtime earlier, night by night, and then keeps it there.

By day, you set the rules. By night, he enforces them.

- **T-60**: a warning, and a drum.
- **T-30**: the colour drains from your screen.
- **T-10**: a red border, a low hum, a countdown in the bar.
- **T-0**: the cut. Your windows close and a full-screen gate stays down until you wake.
- **Negotiate**: ask for minutes. He reads your excuse and the windows you have open, and he gets angrier with every bad one. The code sets the maximum; the AI only chooses inside it.
- **Give up**: type a long sentence letter by letter while your streak shatters, wait five minutes, and lose everything you earned.

He doesn't speak your language. He grunts, mutters, laughs and shouts in old Japanese. The interface itself follows your Omarchy language (50+ languages).

## Install

```sh
omarchy plugin add https://github.com/elpablazo/monban --enable
```

Then Monban introduces himself and asks a few questions: when you really shut down lately, your goal, how long you wind down, weekends, how fast to move, and who judges your pleas. Hold Enter to seal the contract. That's it — no terminal after this.

Try it safely by day: click 門 in the bar → **Try the demo**. Every rule runs on a throwaway copy; `Ctrl+Q` ends it.

## The rules (the point of it)

Your daytime self decides; your 1 a.m. self complies.

- Anything **stricter** applies at once. Anything **looser** waits until tomorrow.
- From **20:00 to 08:00** nothing can be changed.
- Tonight's time can only move **earlier**. Later is negotiated, not configured.
- Once sealed, editing the config file loosens nothing. Reinstalling keeps your contract.
- Each night you keep, the cutoff moves earlier (15–30 min) until you reach your goal; then he holds it there.
- Negotiated minutes come out of a weekly budget, and half of them are taken back tomorrow.

## The judge (optional)

| Option | Cost | Notes |
| --- | --- | --- |
| Your Omarchy agent (Claude Code) | your subscription | Run headless with **all tools disabled** |
| OpenRouter key | cents a month | Key stored `0600` in `~/.config/monban/` |
| None | free | Fixed lines; offline grace once per night |

**Privacy:** when you negotiate, the judge receives your plea, the time, your streak and recent excuses, and the **classes and titles of your open windows** (private/incognito titles are hidden). Nothing is sent anywhere unless you negotiate with an AI. Nothing else leaves your machine.

## What it needs

Omarchy (Hyprland + omarchy-shell), `python3`, PipeWire (`pw-play`). `mpv` is optional (the T-10 hum).

## Files

| Path | What |
| --- | --- |
| `~/.config/monban/config.toml` | your name and the judge; rules are sealed in the history |
| `~/.local/state/monban/history.json` | nights, streak, sealed rules |
| `~/.config/systemd/user/monban.service` | the daemon, pointing at this plugin folder |

Uninstall (by day): `bin/monban-uninstall` (add `--purge` to forget everything), then `omarchy plugin remove elpablazo.monban`. If you only remove the plugin, the daemon finishes the night and removes itself in the morning.

## Layout

```
manifest.json  Service.qml  BarWidget.qml  Onboarding.qml  Lines.qml  ...
daemon/        the guard (Python, stdlib only) and its tests
bin/           setup, uninstall, socket client, dev CLI
assets/        sounds, voice, ASCII masks, grayscale shader, judge prompt
i18n/<lang>/   ui.json (interface) and lines.json (his words)
dev/           how every asset was made: synth.py, voice/gen.py, translate.py, design bible
```

Tests: `cd daemon && MONBAN_DRY=1 python3 -m unittest test_schedule`

## Credits

Sounds are synthesized from scratch (`dev/sounds/synth.py`). Voice clips were generated with Gemini TTS and processed through the same lo-fi chain (`dev/voice/gen.py`). Translations were machine-made with care for the character; corrections welcome.

MIT licensed.
