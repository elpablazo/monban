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

Try it safely: click 門 in the bar → **Try the demo**. Every rule runs on a throwaway copy; `Ctrl+Q` ends it. The demo is available until an hour before your bedtime, and ends by itself if that hour arrives.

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
| OpenRouter key | cents a month | Key stored `0600` in `~/.config/monban/`; if the judge is unreachable, half the cap once per night |
| None | free | Fixed lines; no extra minutes |

**Privacy.** Nothing leaves your machine unless you negotiate with an AI. When you do, the judge receives: your plea, the time, your name, your streak, your last few excuses and broken promises, and — if "send window names" is on (default; switch it off in 門 → Judge) — the class and title of up to 15 open windows. Windows that look private (incognito tabs, password managers) are sent as "(private)". OpenRouter requests ask providers not to store data (`data_collection: deny`); the default OpenRouter model is `deepseek/deepseek-v4.1-flash-1017`. With Claude Code the request goes to Anthropic under your own subscription, with every tool disabled.

## What it needs

Omarchy 4.5+ (Hyprland + omarchy-shell), `python3`, `jq`, PipeWire (`pw-play`), the Noto Serif CJK JP font (ships with Omarchy). `mpv` is optional (the T-10 hum). `ffmpeg` is only needed to regenerate assets in `dev/`.

## Honest limits

Monban is a commitment device, not a prison. It closes the easy doors — no settings at night, no editing files to loosen rules, no deleting or disabling the plugin (it comes back), no "reinstall to reset", one surrender per night. Anyone with a terminal, `sudo`, a TTY (Ctrl+Alt+F3) or another computer can still get around it. That's by design: the point is that your daytime self decides and your 1 a.m. self has to work hard to cheat.

## Files

| Path | What |
| --- | --- |
| `~/.config/monban/config.toml` | your name and the judge; rules are sealed in the history |
| `~/.local/state/monban/history.json` | nights, streak, sealed rules |
| `~/.local/share/monban/runtime/` | the copy of the plugin the daemon runs from |
| `~/.config/monban/.seal.json` | a copy of the sealed contract |
| `~/.config/systemd/user/monban.service` | the user service |

**Uninstall** (by day): 門 → **Uninstall Monban**, then remove the plugin from Omarchy's menu (Setup → Plugins). Your history stays in `~/.local/state/monban` in case you come back; `bin/monban-uninstall --purge` forgets everything. Removing the plugin at night does nothing: the guard restores it and finishes the night.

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

## Languages

The interface and his lines follow your Omarchy language (`~/.config/omarchy/language`). See `i18n/index.json` for the list; Spanish is the original, the rest were machine-translated with the character in mind. Fixes are very welcome: edit `i18n/<lang>/ui.json` or `lines.json` and open a PR.

## Assets and licenses

Code: MIT. Sounds are synthesized from scratch (`dev/sounds/synth.py`, deterministic: same script, same bytes). Voice clips were generated with Gemini TTS (non-deterministic; regenerating needs an OpenRouter key) and run through the same lo-fi chain (`dev/voice/gen.py`). Sounds, voice clips and ASCII art are dedicated to the public domain (CC0) to the extent possible.

## Develop

- Tests: `cd daemon && MONBAN_DRY=1 python3 -m unittest test_schedule`
- Persona prompt: edit `dev/system_prompt.md`, then `python3 dev/build_prompt.py`
- Translations: `python3 dev/translate.py <lang>` (OpenRouter key) or `MONBAN_TRANSLATE_WITH=claude …`
