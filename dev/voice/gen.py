#!/usr/bin/env python3
"""MONBAN - voz sin palabras: grunidos, kiai y balbuceo.

1) pide tomas a Gemini TTS por OpenRouter (se guardan en raw/, se cachean)
2) las pasa por la cadena gramo() de ../sounds/synth.py (microfono de juguete)
3) el balbuceo se corta en granos silabicos (babble_NN.wav)

Uso: python3 gen.py            (necesita ~/.config/monban/openrouter.key solo la primera vez)
"""
import array, json, math, os, random, subprocess, sys, urllib.request, wave
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "sounds"))
import synth  # noqa: E402

RAW = HERE / "raw"
KEY = Path.home() / ".config/monban/openrouter.key"
MODEL = "google/gemini-3.8-flash-tts"
VOICES = ["Charon", "Fenrir"]
STYLE = ("You are an ancient, terrifying samurai gatekeeper with a deep, rough, guttural voice. "
         "Perform ONLY the vocal sound written, as a non-verbal vocalization in a Japanese samurai-film style. "
         "No extra words, no narration, no translation. ")

# categoria: [(texto, matiz)]
CATS = {
    "hmm":   [("Hmm.", "a short, low, suspicious hum while watching someone"),
              ("Mmh.", "a closed-mouth grunt of mild interest"),
              ("Hn.", "a curt nasal grunt")],
    "notice": [("Hoh?", "a sharp, surprised 'I caught that' grunt"),
               ("Ha!", "a short scornful exhale, he noticed a lie"),
               ("Heh.", "a cold half laugh, unimpressed")],
    "think": [("Hmmmmmm...", "a long, slow, low pondering hum, heavy and judging"),
              ("Nnnnnn...", "a long strained growl-hum while deliberating"),
              ("Mmmmh... hm.", "a pondering hum that ends in a decisive grunt")],
    "tch":   [("Tch.", "an irritated tongue click"),
              ("Chh!", "an annoyed hiss through teeth"),
              ("Hmph!", "an angry dismissive snort")],
    "growl": [("Grrrrrrh...", "a deep throat growl of rising anger"),
              ("Nuuuuh...", "a menacing guttural groan"),
              ("Uuurgh...", "a furious low snarl")],
    "kiai":  [("Kiaaaaa!", "a violent samurai battle shout"),
              ("Eiiii!", "a sharp sword-strike kiai"),
              ("Seiyaaa!", "a powerful kendo shout"),
              ("Haaaa!", "an explosive furious battle cry")],
    "laugh": [("Hm, hm, hm.", "a low, slow, contemptuous laugh"),
              ("Ha... ha... ha.", "a dry, mocking laugh"),
              ("Kukuku...", "a sinister villain chuckle")],
    "yield": [("Un.", "a grave nod-grunt meaning 'very well'"),
              ("Yosh.", "a firm, approving grunt"),
              ("Hm. Iku ga ii.", "a reluctant low grumble granting permission")],
    # palabras japonesas: tienen sentido en la historia, pero no hace falta entenderlas
    "no":    [("Dame da.", "a flat, final refusal"), ("Naranu.", "a grave, archaic 'it shall not be'"),
              ("Toosan.", "a cold 'I will not let you pass'"), ("Kaere.", "a curt order: go home")],
    "liar":  [("Usotsuki.", "a disgusted low accusation: liar"), ("Uso da.", "a flat, certain 'that is a lie'"),
              ("Mieteru zo.", "a menacing 'I can see it'")],
    "sleep": [("Nemure.", "a deep, slow command: sleep"), ("Neru jikan da.", "a stern 'it is time to sleep'"),
              ("Yasume.", "a heavy command: rest")],
    "fool":  [("Baka mono ga!", "a furious shout: fool!"), ("Oroka na.", "a contemptuous 'how foolish'"),
              ("Yurusan!", "an enraged roar: unforgivable!")],
    "ok":    [("Yoroshii.", "a grave, reluctant 'very well'"), ("Itte yoshi.", "a stern 'you may go'"),
              ("Mitomeru.", "a measured 'I acknowledge it'")],
}
BABBLE = [
    "Ka-ze mo na-ra, do ze ru ka. Mo-n ba-n wa, ne-mu-ra-zu.",
    "So-re wa ri-ku-tsu da. O-ma-e no ko-to-ba wa, ka-ra-ppo.",
    "Ya-mi ni ka-e-re. Mo-n wa hi-ra-ka-n. Ze-ttai ni.",
    "Na-ni wo i-u ka. Shi-zu-ka ni, ne-ro. Ko-ko wa to-o-sa-n.",
]
TAKES = 3


def tts(text, hint, voice, out):
    if out.exists():
        return
    body = {"model": MODEL, "voice": voice, "response_format": "wav",
            "instructions": STYLE + "Delivery: " + hint + ".", "input": text}
    req = urllib.request.Request("https://openrouter.ai/api/v1/audio/speech", data=json.dumps(body).encode(),
                                 headers={"Authorization": "Bearer " + KEY.read_text().strip(),
                                          "content-type": "application/json", "user-agent": "monban/1.0"})
    with urllib.request.urlopen(req, timeout=90) as r:
        out.write_bytes(r.read())
    print("  raw", out.name)


def load(path, pitch):
    """decodifica, recorta silencios y baja el tono -> floats a synth.SR"""
    af = (f"silenceremove=start_periods=1:start_threshold=-42dB:stop_periods=-1:stop_duration=0.25:stop_threshold=-42dB,"
          f"rubberband=pitch={pitch}")
    pcm = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", str(path), "-af", af, "-ac", "1",
                          "-ar", str(synth.SR), "-f", "s16le", "-"], capture_output=True, check=True).stdout
    a = array.array("h", pcm)
    return [v / 32768 for v in a]


def lofi(x, rng, hard=False):
    return synth.gramo(synth.fade(x, 0.004, 0.04), rng, hp=180, lp=3400, drive=3.0 if not hard else 6.0,
                       div=3, bits=8, horn=1500, horn_gain=0.5, wow_hz=0.7, wow_ms=0.3, noise=0.35)


def grains(x, rng):
    """corta el balbuceo en silabas: picos de energia separados por valles"""
    w = int(0.012 * synth.SR)
    env = [math.sqrt(sum(v * v for v in x[i:i + w]) / w) for i in range(0, len(x) - w, w)]
    if not env:
        return []
    th = max(env) * 0.18
    out, start = [], None
    for k, e in enumerate(env):
        if e > th and start is None:
            start = k
        elif e <= th and start is not None:
            if k - start >= 5:  # >= 60 ms
                a, b = start * w, min(len(x), (k + 1) * w)
                out.append(synth.fade(x[a:b][: int(0.22 * synth.SR)], 0.003, 0.025))
            start = None
    return out


def main():
    RAW.mkdir(exist_ok=True)
    rng = random.Random(41)
    jobs = []
    for cat, items in CATS.items():
        for i, (text, hint) in enumerate(items):
            for v in VOICES:
                for t in range(TAKES if cat in ("hmm", "notice", "tch", "kiai") else 2):
                    jobs.append((text, hint, v, RAW / f"{cat}_{i}_{v}_{t}.wav"))
    for i, text in enumerate(BABBLE):
        for v in VOICES:
            jobs.append((text, "rapid, low, muttered Japanese-sounding gibberish, grumbling to himself", v,
                         RAW / f"babble_{i}_{v}.wav"))
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(6) as ex:
        list(ex.map(lambda j: tts(*j), jobs))

    for f in sorted(HERE.glob("*.wav")):
        f.unlink()
    n = {}
    for raw in sorted(RAW.glob("*.wav")):
        cat = raw.name.split("_")[0]
        if cat == "babble":
            continue
        pitch = 0.82 if cat in ("growl", "think", "laugh", "fool") else 0.88
        x = lofi(load(raw, pitch), rng, hard=cat in ("kiai", "growl", "fool"))
        k = n[cat] = n.get(cat, 0) + 1
        synth.write_wav(str(HERE / f"{cat}_{k:02d}.wav"), x)
    g = []
    for raw in sorted(RAW.glob("babble_*.wav")):
        g += grains(load(raw, 0.86), rng)
    rng.shuffle(g)
    for k, x in enumerate(g[:60], 1):
        synth.write_wav(str(HERE / f"babble_{k:02d}.wav"), lofi(x, rng))
    n["babble"] = min(60, len(g))
    (HERE / "index.json").write_text(json.dumps(n, indent=1))
    print(n)


if __name__ == "__main__":
    main()
