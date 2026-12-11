"""Generates the game's original sound effects and music loops (16-bit mono WAV).
Run: python3 tools/gen_audio.py  (writes into assets/audio/)"""
import numpy as np, wave, os
SR = 22050
OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'audio')
rng = np.random.default_rng(3)

def save(name, x, sr=SR):
    x = np.clip(x, -1, 1)
    d = (x * 32000).astype(np.int16)
    with wave.open(os.path.join(OUT, name), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr); w.writeframes(d.tobytes())

def t(d): return np.arange(int(SR * d)) / SR
def env(n, a=0.005, r=None):
    e = np.ones(n); ai = max(1, int(a * SR)); e[:ai] = np.linspace(0, 1, ai)
    if r is None: e *= np.linspace(1, 0, n) ** 2
    return e
def sweep(f0, f1, d, kind='sq'):
    tt = t(d); f = np.geomspace(f0, f1, len(tt)); ph = 2 * np.pi * np.cumsum(f) / SR
    if kind == 'sq': return np.sign(np.sin(ph))
    if kind == 'tri': return 2 / np.pi * np.arcsin(np.sin(ph))
    if kind == 'saw': return 2 * ((ph / (2 * np.pi)) % 1) - 1
    return np.sin(ph)
def noise(d): return rng.uniform(-1, 1, int(SR * d))
def lp(x, a):
    y = np.zeros_like(x); s = 0
    for i, v in enumerate(x): s += a * (v - s); y[i] = s
    return y

save('beep.wav', sweep(440, 440, .22) * env(len(t(.22))) * .4)
save('go.wav', sweep(880, 880, .5) * env(len(t(.5))) * .4)
save('fruit.wav', sweep(990, 1400, .1, 'tri') * env(len(t(.1))) * .5)
b = sweep(520, 1040, .22, 'tri') * env(len(t(.22))); save('box.wav', b * .5)
n = len(t(.55)); save('boost.wav', (lp(noise(.55), .35) * .7 + sweep(180, 620, .55, 'saw') * .25) * env(n))
n = len(t(.8)); save('boom.wav', (lp(noise(.8), .08) * 1.6 + sweep(110, 35, .8, 'saw') * .4) * env(n))
n = len(t(.5)); save('hit.wav', (lp(noise(.5), .15) * .8 + sweep(520, 90, .5, 'saw') * .3) * env(n))
n = len(t(.3)); save('shoot.wav', lp(noise(.3), .5) * env(n) * .7)
save('drop.wav', sweep(320, 150, .14) * env(len(t(.14))) * .35)
save('shield.wav', sweep(500, 1300, .4, 'sin') * env(len(t(.4))) * .5)
save('spark.wav', sweep(1500, 1700, .07) * env(len(t(.07))) * .25)
save('lap.wav', np.concatenate([sweep(660, 660, .13, 'tri') * env(len(t(.13))), sweep(880, 880, .2, 'tri') * env(len(t(.2)))]) * .5)
notes = [523, 659, 784, 1046, 1318]
save('win.wav', np.concatenate([sweep(f, f, .2, 'tri') * env(len(t(.2))) for f in notes] + [sweep(1568, 1568, .6, 'tri') * env(len(t(.6)))]) * .5)
save('click.wav', sweep(700, 900, .05, 'tri') * env(len(t(.05))) * .35)
save('land.wav', lp(noise(.18), .2) * env(len(t(.18))) * .6)

# ---------- music loops ----------
def note_f(m): return 440 * 2 ** ((m - 69) / 12)
def synth(midi, d, kind, vol, decay=4.0):
    tt = t(d); f = note_f(midi); ph = 2 * np.pi * f * tt
    if kind == 'sq': w = np.sign(np.sin(ph)) * .6 + np.sign(np.sin(ph * 2.003)) * .15
    elif kind == 'tri': w = 2 / np.pi * np.arcsin(np.sin(ph))
    elif kind == 'pl': w = np.where((ph / (2 * np.pi)) % 1 < .25, 1, -1) * .6
    elif kind == 'mar': w = np.sin(ph) * np.exp(-tt * 9) + np.sin(ph * 4) * np.exp(-tt * 20) * .3
    else: w = np.sin(ph)
    e = np.exp(-tt * decay) * np.minimum(1, tt / .004)
    return w * e * vol

def song(name, bpm, key, scale, prog, melody, lead='sq', bass='tri', bars=8, swing=0.0):
    step = 60 / bpm / 4  # 16th notes
    total = int(SR * step * 16 * bars)
    out = np.zeros(total + SR)
    def put(x, start):
        s = int(start * SR); out[s:s + len(x)] += x
    for bar in range(bars):
        root = key + prog[bar % len(prog)]
        for s16 in range(16):
            tm = (bar * 16 + s16) * step + (swing * step if s16 % 2 else 0)
            # drums
            if s16 % 8 == 0: put(sweep(150, 45, .14, 'sin') * env(len(t(.14))) * .7, tm)
            if s16 % 8 == 4: put(lp(noise(.12), .5) * env(len(t(.12))) * .35, tm)
            if s16 % 2 == 1: put(lp(noise(.03), .9) * env(len(t(.03))) * .12, tm)
            # bass
            if s16 % 4 in (0, 3) if bass != 'none' else False:
                put(synth(root - 12 + (12 if s16 % 8 == 3 else 0), step * 2, bass, .32, 6), tm)
            # chord stabs
            if s16 % 4 == 2:
                for iv in (0, scale[2], scale[4]):
                    put(synth(root + 12 + iv, step * 1.5, 'mar', .07, 10), tm)
            # melody
            m = melody[(bar % 4) * 16 + s16] if len(melody) >= 64 else melody[s16 % len(melody)]
            if m is not None:
                put(synth(key + 24 + m, step * 2.2, lead, .13, 5), tm)
    out = out[:total]
    out = out / max(1e-6, np.abs(out).max()) * .8
    save(name, out)

maj = [0, 2, 4, 5, 7, 9, 11]
mnr = [0, 2, 3, 5, 7, 8, 10]
_ = None
mel_beach = [12,_,_,9, _,7,_,9, 12,_,14,_, 16,_,14,12,  9,_,_,7, _,4,_,7, 9,_,12,_, 9,_,7,_,
             12,_,_,9, _,7,_,9, 12,_,14,_, 16,_,19,_,  17,_,16,14, _,12,_,14, 12,_,_,_, _,_,_,_]
mel_jungle = [7,_,10,_, 12,_,10,7, _,5,_,7, _,_,3,_,  7,_,10,_, 12,_,15,_, 14,_,12,10, 12,_,_,_,
              7,_,10,_, 12,_,10,7, _,5,_,7, 10,_,12,_, 15,_,14,_, 12,_,10,_, 7,_,_,_, _,_,_,_]
mel_volcano = [0,_,3,_, 7,_,6,_, 7,_,10,_, 7,_,3,_,  0,_,3,_, 7,_,8,_, 7,_,3,_, 2,_,_,_,
               0,_,3,_, 7,_,6,_, 7,_,10,_, 12,_,10,_, 8,_,7,_, 3,_,2,_, 0,_,_,_, _,_,_,_]
mel_ice = [16,_,_,14, 12,_,_,_, 11,_,12,_, 14,_,_,_,  12,_,_,11, 9,_,_,_, 7,_,9,_, 11,_,_,_,
           16,_,_,14, 12,_,_,_, 11,_,12,_, 14,_,16,_, 19,_,_,17, 16,_,14,_, 12,_,_,_, _,_,_,_]
mel_menu = [12,_,16,_, 19,_,16,_, 21,_,19,_, 16,_,_,_,  14,_,17,_, 21,_,17,_, 19,_,_,_, _,_,_,_,
            12,_,16,_, 19,_,16,_, 21,_,19,_, 16,_,12,_, 14,_,16,_, 14,_,11,_, 12,_,_,_, _,_,_,_]
song('music_beach.wav', 150, 55, maj, [0, 5, 7, 5, 0, 5, 7, 0], mel_beach, 'sq', 'tri', swing=.15)
song('music_jungle.wav', 140, 50, mnr, [0, 0, 5, 3, 0, 0, 7, 5], mel_jungle, 'mar', 'tri', swing=.2)
song('music_volcano.wav', 160, 45, mnr, [0, 3, 5, 3, 0, 8, 7, 7], mel_volcano, 'saw' if False else 'pl', 'sq')
song('music_ice.wav', 138, 52, maj, [0, 9, 5, 7, 0, 9, 5, 7], mel_ice, 'tri', 'tri')
song('music_menu.wav', 124, 55, maj, [0, 5, 0, 7, 0, 5, 7, 0], mel_menu, 'mar', 'tri', swing=.1)
print('audio done')

# 0.13: driving feedback loops — kerb rumble (tyres drumming over the kerb blocks) and wall scrape
def kerb_sounds():
    d = 0.6; tt = t(d); n = len(tt)
    thump = np.zeros(n)
    period = int(SR / 18)  # 18 kerb blocks per second at racing speed
    for k in range(0, n, period):
        m = min(period, n - k)
        thump[k:k + m] += np.exp(-np.arange(m) / (SR * 0.012)) * np.sin(2 * np.pi * 70 * np.arange(m) / SR)
    buzz = lp(rng.uniform(-1, 1, n), 0.06) * 0.8
    x = thump * 0.8 + buzz * 0.5 * (0.6 + 0.4 * np.sin(2 * np.pi * 18 * tt))
    save('rumble.wav', x / np.max(np.abs(x)) * 0.8)
    d = 0.5; n = len(t(d))
    x = lp(rng.uniform(-1, 1, n), 0.55) * 0.6 + lp(rng.uniform(-1, 1, n), 0.12) * 0.6
    x *= 0.75 + 0.25 * np.sin(2 * np.pi * 31 * t(d))
    save('scrape.wav', x / np.max(np.abs(x)) * 0.7)
kerb_sounds()
