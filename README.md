<p align="center">
  <img src="assets/readme/banner.png" alt="Monban, a samurai gatekeeper for your nights" width="100%">
</p>

<p align="center">
  <a href="https://plugins.omarchy.org/"><img alt="Omarchy plugin" src="https://img.shields.io/badge/Omarchy-plugin-D0331F?style=flat-square"></a>
  <img alt="Omarchy 4.5+" src="https://img.shields.io/badge/Omarchy-4.5%2B-1d1c1b?style=flat-square">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-1d1c1b?style=flat-square"></a>
  <img alt="50 languages" src="https://img.shields.io/badge/languages-50-1d1c1b?style=flat-square">
  <img alt="No telemetry" src="https://img.shields.io/badge/telemetry-none-1d1c1b?style=flat-square">
</p>

https://github.com/user-attachments/assets/d44d4cde-7694-4678-b060-ec5a257c6501

<p align="center"><sub>▶ A real night, sped up: setup, the warnings, the gate, a plea, and giving up. Sound on.</sub></p>

**Monban** (門番, *gatekeeper*) is an [Omarchy](https://omarchy.org) plugin that **locks your screen at bedtime** and **moves that bedtime a little earlier every night you keep it**, until you reach the hour you actually want to sleep. Then he holds the gate there.

You set the rules by day. By night, he enforces them. You can try to talk him out of it. He has heard every excuse.

> It's 1:40 a.m. You said "five more minutes" an hour ago.
> 門 *The gate closes at 01:15. Like yesterday. Like tomorrow.*

## How a night goes

<p align="center"><img src="assets/readme/night.png" alt="T−60 a warning, T−30 the screen turns grey, T−10 a red border and a countdown, T−0 the gate" width="100%"></p>

- **T−60** · a notification, a drum, and one line from him.
- **T−30** · your screen loses its colour. Finish the idea, not the project.
- **T−10** · a red border, a low hum, a countdown in the bar.
- **T−0** · your windows close and a full-screen gate stays down until your wake-up time.

<table>
  <tr>
    <td width="50%"><img src="assets/readme/last-ten.png" alt="The last ten minutes: the screen is grey, a red border, a notification and a countdown in the bar"></td>
    <td width="50%"><img src="assets/readme/gate.png" alt="The gate: YOU LOST, closed until 08:00"></td>
  </tr>
  <tr>
    <td align="center"><sub>T−10 · grey screen, red border, countdown in the bar</sub></td>
    <td align="center"><sub>T−0 · the gate, until your wake-up time</sub></td>
  </tr>
</table>

Every night you keep, tomorrow's cutoff moves earlier by your step (20 minutes by default). Miss it and he doesn't move. Reach your goal and he keeps you there.

## Negotiate

Press **N** at the gate (or 門 → *Ask me for more time*) and tell him why you need more minutes. He reads your excuse, the time, your streak, your recent broken promises and, if you allow it, the **names of your open windows**. Say "it's for work" with a game open and he'll know.

<p align="center"><img src="assets/readme/negotiate.png" alt="Negotiating: he sees the game behind the terminal and grants 5 minutes" width="100%"></p>

- **The code sets the ceiling.** The AI only picks a number inside it, so no prompt trick gets you more than the rules allow.
- Minutes come out of a **weekly budget** (90 min while you're moving your bedtime, 120 once you've reached it), and **half of what he gives you comes off tomorrow's cutoff**.
- Three pleas per night. Bad excuses make him angrier, and an angry gatekeeper gives less.
- No AI configured? He still answers, with fixed lines, and gives nothing.

## Give up

Press **P** at the gate. It's not a request, it's a confession:

1. Type a long sentence **letter by letter**. No pasting, no shortcuts. One mistake and you start over, while your streak shatters on screen.
2. Wait **five minutes**, with a heartbeat.
3. The gate opens for 30 minutes, and you lose your streak and tonight's progress.

<table>
  <tr>
    <td width="50%"><img src="assets/readme/give-up.png" alt="YOU GAVE UP: type the sentence letter by letter"></td>
    <td width="50%"><img src="assets/readme/wait.png" alt="It is written. Now wait. Five minutes."></td>
  </tr>
</table>

Once per night. It's there for real emergencies and for the nights you need to learn what it costs.

## He has moods

<p align="center"><img src="assets/readme/moods.png" alt="Monban's mask: asleep, watching, angry, broken, respect" width="100%"></p>

He doesn't speak your language. He grunts, mutters, laughs and shouts in old Japanese, through a lo-fi speaker. The interface, though, follows your Omarchy language: **50 languages**, Japanese included.

## Install

```sh
omarchy plugin add https://github.com/elpablazo/monban --enable
```

Monban introduces himself and asks a few questions (about two minutes):

1. what to call you,
2. when you *really* shut the computer down lately,
3. when you want to be asleep, and when you wake up,
4. how long you wind down before sleeping,
5. how much later on Friday and Saturday,
6. how fast to move your bedtime,
7. who judges your pleas.

Hold **Enter** to seal the contract. That's it: no terminal after this. Everything else lives in **門** in the bar.

<table>
  <tr>
    <td width="62%"><img src="assets/readme/welcome.png" alt="The first run: Monban introduces himself"></td>
    <td width="38%"><img src="assets/readme/panel.png" alt="門 in the bar: tonight's lock time, your road to the goal, the rules and the judge"></td>
  </tr>
  <tr>
    <td align="center"><sub>The first run</sub></td>
    <td align="center"><sub>門 in the bar, by day</sub></td>
  </tr>
</table>

**Try it first.** 門 → *Try the demo*. The clock is shifted so tonight's cut happens in front of you, and every rule runs on a throwaway copy. `Ctrl+Q` ends it. The demo is available until an hour before your bedtime.

## The rules (that's the point)

Your daytime self decides. Your 1 a.m. self complies.

- Anything **stricter** applies at once. Anything **looser** waits until tomorrow.
- From **20:00 to 08:00**, nothing can be changed.
- Tonight's time can only move **earlier**. Later is negotiated, not configured.
- Once sealed, editing the config file loosens nothing, and reinstalling keeps your contract.
- Removing or disabling the plugin at night does nothing: the guard puts it back and finishes the night.
- A new time zone counts by day only: travelling east applies at once, travelling west the next day. A night a jump east skips counts neither way.
- Behind the gate the screen still locks and turns off after your usual idle time.

## The judge (optional)

| Judge | Cost | How |
| --- | --- | --- |
| **Your Omarchy agent** (Claude Code) | your existing subscription | Runs headless with **every tool disabled**, in an empty folder |
| **OpenRouter** | cents a month | Paste a key in the setup or in 門; stored `0600` in `~/.config/monban/` |
| **None** | free | Fixed lines, no extra minutes |

If the judge can't be reached in the last hour before the cut, he gives half once that night. Earlier, ask again later.

### Privacy

**Nothing leaves your computer unless you negotiate with an AI.** When you do, the judge receives your plea, the time, your name, your streak, your last few excuses and, if *Send the AI the names of your windows* is on, the class and title of up to 15 open windows. Windows that look private (incognito tabs, password managers) are left out entirely. OpenRouter requests ask providers not to store your data (`data_collection: deny`). There is no telemetry and no account.

## What it needs

Everything ships with Omarchy 4.5+:

| Dependency | Used for |
| --- | --- |
| Hyprland + omarchy-shell (Quickshell) | the bar widget, the gate, the screen filter |
| `python3` (standard library only) | the guard that runs in the background |
| `jq`, `systemd --user` | setup and the user service |
| PipeWire (`pw-play`) | sounds and his voice |
| `noto-fonts-cjk` | the kanji |
| `mpv` *(optional)* | the low hum in the last ten minutes |
| `claude` CLI *(optional)* | the agent judge |

## Honest limits

Monban is a commitment device, not a prison. It closes the easy doors: no settings at night, no editing files to loosen rules, no deleting or disabling the plugin, no "reinstall to reset", one surrender per night. Anyone with a terminal, administrator rights, a TTY (Ctrl+Alt+F3) or another computer can still get around it. That's by design: your daytime self decides, and your 1 a.m. self has to work hard to cheat.

## Uninstall

By day (08:00–20:00):

```sh
omarchy plugin remove elpablazo.monban
```

The guard notices, stops its user service and removes it. Your history stays in `~/.local/state/monban` in case you come back. To forget everything as well:

```sh
rm -rf ~/.config/monban ~/.local/state/monban ~/.local/share/monban
```

You can also stop it from the panel first: 門 → *Uninstall Monban*. At night, removal does nothing: the guard restores the plugin and finishes the night.

## Files

| Path | What |
| --- | --- |
| `~/.config/monban/config.toml` | your name and the judge (the rules are sealed elsewhere) |
| `~/.config/monban/.seal.json` | a copy of the sealed contract |
| `~/.local/state/monban/history.json` | your nights, streak and sealed rules |
| `~/.local/share/monban/runtime/` | the copy of the plugin the guard runs from |
| `~/.config/systemd/user/monban.service` | the user service |

## Languages

The interface and his lines follow `~/.config/omarchy/language`. Spanish is the original; the other 49 were machine-translated with the character in mind. Fixes are very welcome: edit `i18n/<lang>/ui.json` or `lines.json` and open a pull request (`python3 dev/check_i18n.py` must stay at zero problems).

## Develop

```
manifest.json   Service.qml (gate, voice, negotiation, surrender)   BarWidget.qml (門 and its panel)
Onboarding.qml  Lines.qml  MonbanState.qml  AsciiArt.qml
daemon/         the guard (Python, stdlib only) and its tests
bin/            setup, uninstall, key, socket client
assets/         sounds, voice, block art, grey shader, judge prompt, icon
i18n/<lang>/    ui.json (interface) and lines.json (his words)
dev/            how every asset was made
```

- Tests: `cd daemon && MONBAN_DRY=1 python3 -m unittest test_schedule`
- Gate scenes (the cut, a plea at the cut, the surrender): `dev/gate-tests/run.sh` (Qt's `qmltestrunner`, offscreen; nothing runs for real)
- Translations: `python3 dev/check_i18n.py`, `python3 dev/translate.py <lang>`
- Judge persona: edit `dev/system_prompt.md`, then `python3 dev/build_prompt.py`
- Art: `dev/icon.sh`, `dev/readme_art.sh`, `dev/render_mask.py`, `dev/sounds/synth.py`, `dev/voice/gen.py`

## Credits and licenses

Code: [MIT](LICENSE). Sounds are synthesized from scratch (`dev/sounds/synth.py`: same script, same bytes). Voice clips were generated with Gemini TTS and run through a lo-fi chain (`dev/voice/gen.py`). Sounds, voice clips, block art and images are dedicated to the public domain (CC0) to the extent possible.

<p align="center"><sub>門 · Made for the nights you swore would be different.</sub></p>
