"""Generates warm, melodic, multi-section 16-bar arcade ride music loops (32 kHz 16-bit mono WAV).
Pure Python stdlib (no numpy required). Seamless circular-buffer reverb/echo wraparound.
Run: python3 tools/gen_ride_music.py
"""
from array import array
import math
import os
import random
import wave

SR = 32000
TAU = 2.0 * math.pi
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")

WT_N = 4096
WT_MASK = WT_N - 1
SIN_WT = [math.sin(TAU * i / WT_N) for i in range(WT_N)]

MAJ = (0, 2, 4, 5, 7, 9, 11)
MIN = (0, 2, 3, 5, 7, 8, 10)


def deg(scale: tuple, d: int) -> int:
    return (d // 7) * 12 + scale[d % 7]


def chord_deg(scale: tuple, root_d: int, ext: tuple = (0, 2, 4, 6)) -> tuple:
    """Smoothly voice-led diatonic chord in compact keyboard register [0..14] semitones."""
    bass = deg(scale, root_d) % 12
    tones = []
    for e in ext:
        semi = deg(scale, root_d + e)
        while semi >= 15:
            semi -= 12
        while semi < 0:
            semi += 12
        if semi not in tones:
            tones.append(semi)
    tones.sort()
    return (bass, tones)


def note_freq(midi: float) -> float:
    return 440.0 * (2.0 ** ((midi - 69.0) / 12.0))


def one_pole_lp(buf: array, cutoff_hz: float) -> array:
    a = 1.0 - math.exp(-TAU * cutoff_hz / SR)
    out = array("f", [0.0]) * len(buf)
    s = 0.0
    for i, x in enumerate(buf):
        s += a * (x - s)
        out[i] = s
    return out


_CACHE: dict = {}


def render_voice(kind: str, midi: int, dur: float, vol: float) -> array:
    key = (kind, midi, round(dur, 4), round(vol, 4))
    if key in _CACHE:
        return _CACHE[key]
    n = max(1, int(SR * dur))
    f = note_freq(midi)
    out = array("f", [0.0]) * n
    wt = SIN_WT
    mask = WT_MASK
    step_base = f * WT_N / SR

    if kind == "epiano":
        att = max(1, int(0.008 * SR))
        rel_start = max(att, int(n * 0.78))
        ph = 0.0
        for i in range(n):
            t = i / SR
            env = (i / att) if i < att else math.exp(-t * 2.1)
            if i > rel_start:
                r = (i - rel_start) / max(1, n - rel_start)
                env *= (1.0 - r) * (1.0 - r)
            tine = math.exp(-t * 9.5)
            warm = math.exp(-t * 3.2)
            s = (
                wt[int(ph) & mask] * 0.72
                + wt[int(ph * 2.001) & mask] * 0.24 * warm
                + wt[int(ph * 3.0) & mask] * 0.11 * tine
                + wt[int(ph * 4.0) & mask] * 0.04 * tine
            )
            out[i] = s * env * vol
            ph += step_base
    elif kind in ("lead_tropical", "lead_adventure", "lead_drive", "lead_crystal", "lead_groove"):
        att = max(1, int((0.010 if kind != "lead_adventure" else 0.005) * SR))
        rel_len = max(1, int(min(0.075 * SR, n * 0.24)))
        rel_start = max(att, n - rel_len)
        ph_a = 0.0
        ph_b = 0.0
        if kind == "lead_tropical":
            harms = ((1, 0.68), (2, 0.34), (3, 0.16), (4, 0.07), (5, 0.03))
            decay, detune, vib_hz, vib_depth = 1.35, 1.0022, 5.4, 0.0032
        elif kind == "lead_adventure":
            harms = ((1, 0.72), (2, 0.18), (3, 0.26), (4, 0.06), (5, 0.05))
            decay, detune, vib_hz, vib_depth = 1.65, 1.0018, 5.0, 0.0028
        elif kind == "lead_drive":
            harms = ((1, 0.58), (2, 0.36), (3, 0.24), (4, 0.15), (5, 0.09), (6, 0.05))
            decay, detune, vib_hz, vib_depth = 1.15, 1.0032, 5.8, 0.0036
        elif kind == "lead_crystal":
            harms = ((1, 0.66), (2, 0.32), (3, 0.14), (4, 0.10), (6, 0.04))
            decay, detune, vib_hz, vib_depth = 1.25, 1.0035, 5.2, 0.0030
        else:
            harms = ((1, 0.64), (2, 0.34), (3, 0.20), (4, 0.09), (5, 0.04))
            decay, detune, vib_hz, vib_depth = 1.30, 1.0026, 5.5, 0.0030
        max_h = int((SR * 0.42) / max(20.0, f))
        active_h = [(h, a) for (h, a) in harms if h <= max_h]
        for i in range(n):
            t = i / SR
            env = (i / att) if i < att else (0.28 + 0.72 * math.exp(-(t - att / SR) * decay))
            if i >= rel_start:
                r = (i - rel_start) / rel_len
                env *= 0.5 * (1.0 + math.cos(math.pi * r))
            vib_amt = min(1.0, max(0.0, (t - 0.09) * 5.0))
            vib = 1.0 + vib_depth * vib_amt * math.sin(TAU * vib_hz * t)
            bright = 0.55 + 0.45 * math.exp(-t * 3.8)
            s = 0.0
            for h, amp in active_h:
                w = amp if h <= 2 else amp * bright
                s += (wt[int(ph_a * h) & mask] + wt[int(ph_b * h) & mask]) * 0.5 * w
            out[i] = s * env * vol
            ph_a += step_base * vib
            ph_b += step_base * detune * vib
    elif kind == "bass":
        att = max(1, int(0.004 * SR))
        rel_len = max(1, int(min(0.035 * SR, n * 0.22)))
        rel_start = max(att, n - rel_len)
        ph = 0.0
        for i in range(n):
            t = i / SR
            env = (i / att) if i < att else math.exp(-t * 3.4)
            if i >= rel_start:
                env *= 1.0 - (i - rel_start) / rel_len
            pluck = math.exp(-t * 11.0)
            s = (
                wt[int(ph) & mask] * 0.72
                + wt[int(ph * 2.0) & mask] * (0.34 + 0.16 * pluck)
                + wt[int(ph * 3.0) & mask] * (0.12 + 0.14 * pluck)
                + wt[int(ph * 4.0) & mask] * 0.06 * pluck
            )
            out[i] = s * env * vol
            ph += step_base
    elif kind == "arp":
        att = max(1, int(0.003 * SR))
        ph = 0.0
        for i in range(n):
            t = i / SR
            env = ((i / att) if i < att else 1.0) * math.exp(-t * 7.5)
            s = wt[int(ph) & mask] * 0.74 + wt[int(ph * 2.0) & mask] * 0.22 + wt[int(ph * 3.0) & mask] * 0.08 * math.exp(-t * 14.0)
            out[i] = s * env * vol
            ph += step_base
    elif kind == "pad":
        att = max(1, int(min(0.09 * SR, n * 0.25)))
        rel_len = max(1, int(min(0.12 * SR, n * 0.28)))
        rel_start = max(att, n - rel_len)
        ph1 = 0.0
        ph2 = 0.0
        for i in range(n):
            env = (i / att) if i < att else 1.0
            if i >= rel_start:
                r = (i - rel_start) / rel_len
                env *= 0.5 * (1.0 + math.cos(math.pi * r))
            s = (
                (wt[int(ph1) & mask] + wt[int(ph2) & mask]) * 0.36
                + (wt[int(ph1 * 2.0) & mask] + wt[int(ph2 * 2.0) & mask]) * 0.14
            )
            out[i] = s * env * vol
            ph1 += step_base * 0.9975
            ph2 += step_base * 1.0025

    _CACHE[key] = out
    return out


def make_drums(seed: int = 7) -> dict:
    rng = random.Random(seed)
    kn = int(0.19 * SR)
    kick = array("f", [0.0]) * kn
    ph = 0.0
    for i in range(kn):
        t = i / SR
        freq = 46.0 + 108.0 * math.exp(-t * 36.0)
        ph += freq * WT_N / SR
        body = SIN_WT[int(ph) & WT_MASK] * math.exp(-t * 13.5)
        click = SIN_WT[int(ph * 2.7) & WT_MASK] * math.exp(-t * 95.0) * 0.22
        env = min(1.0, i / max(1, int(0.002 * SR)))
        kick[i] = (body + click) * env

    sn = int(0.16 * SR)
    raw_noise = array("f", [rng.uniform(-1.0, 1.0) for _ in range(sn)])
    lp_n = one_pole_lp(raw_noise, 4600.0)
    lp_lo = one_pole_lp(lp_n, 420.0)
    snare = array("f", [0.0]) * sn
    ph_s = 0.0
    for i in range(sn):
        t = i / SR
        freq = 135.0 + 75.0 * math.exp(-t * 42.0)
        ph_s += freq * WT_N / SR
        tone = SIN_WT[int(ph_s) & WT_MASK] * math.exp(-t * 28.0) * 0.48
        bp = (lp_n[i] - lp_lo[i]) * math.exp(-t * 21.0) * 0.68
        snare[i] = tone + bp

    hn = int(0.055 * SR)
    h_raw = array("f", [rng.uniform(-1.0, 1.0) for _ in range(hn)])
    h_hi = one_pole_lp(h_raw, 8200.0)
    h_lo = one_pole_lp(h_hi, 2600.0)
    hat = array("f", [0.0]) * hn
    for i in range(hn):
        t = i / SR
        hat[i] = (h_hi[i] - h_lo[i]) * math.exp(-t * 62.0) * min(1.0, i / 48.0)

    ohn = int(0.15 * SR)
    oh_raw = array("f", [rng.uniform(-1.0, 1.0) for _ in range(ohn)])
    oh_hi = one_pole_lp(oh_raw, 8500.0)
    oh_lo = one_pole_lp(oh_hi, 2400.0)
    ohat = array("f", [0.0]) * ohn
    for i in range(ohn):
        t = i / SR
        ohat[i] = (oh_hi[i] - oh_lo[i]) * math.exp(-t * 20.0) * min(1.0, i / 64.0)

    return {"kick": kick, "snare": snare, "hat": hat, "ohat": ohat}


DRUMS = make_drums()


def put_wrap(buf: array, clip: array, start_idx: int, gain: float = 1.0) -> None:
    total = len(buf)
    idx = start_idx % total
    clen = len(clip)
    if idx + clen <= total:
        if gain == 1.0:
            for i in range(clen):
                buf[idx + i] += clip[i]
        else:
            for i in range(clen):
                buf[idx + i] += clip[i] * gain
    else:
        for i in range(clen):
            buf[(idx + i) % total] += clip[i] * gain


def render_song(
    filename: str,
    bpm: float,
    key_midi: int,
    chords: list,
    melody_events: list,
    lead_kind: str = "lead_tropical",
    swing: float = 0.08,
    arp_pattern: tuple = (0, 1, 2, 3, 2, 1, 3, 2),
) -> None:
    bars = len(chords)
    step_sec = 60.0 / bpm / 4.0
    total = int(round(SR * step_sec * 16 * bars))
    dry = array("f", [0.0]) * total
    wet_src = array("f", [0.0]) * total

    def step_sample(s16_global: int) -> int:
        sw = (swing * step_sec) if (s16_global % 2 == 1) else 0.0
        return int(round((s16_global * step_sec + sw) * SR))

    for bar in range(bars):
        bass_root, chord_tones = chords[bar]
        base16 = bar * 16
        is_chorus = bar >= 8
        is_fill = (bar % 8 == 7)

        if is_chorus:
            for iv in chord_tones[:3]:
                pad_clip = render_voice("pad", key_midi + 12 + iv, step_sec * 16.2, 0.055)
                put_wrap(wet_src, pad_clip, step_sample(base16))

        comp_hits = ((0, 3.6, 1.0), (3, 2.6, 0.82), (6, 3.8, 0.94), (10, 2.8, 0.86), (12, 3.6, 0.92))
        for st_off, dur16, vel in comp_hits:
            pos = step_sample(base16 + st_off)
            for k_i, iv in enumerate(chord_tones):
                v = 0.082 * vel * (0.94 if k_i > 0 else 1.0)
                ep = render_voice("epiano", key_midi + 12 + iv, step_sec * dur16, v)
                put_wrap(dry, ep, pos)
                put_wrap(wet_src, ep, pos, 0.45)

        for s16 in range(16):
            g16 = base16 + s16
            pos = step_sample(g16)

            if s16 in (0, 8) or (s16 == 10 and bar % 2 == 1) or (is_chorus and s16 == 4):
                put_wrap(dry, DRUMS["kick"], pos, 0.48 if s16 in (0, 8) else 0.36)
            if s16 in (4, 12):
                put_wrap(dry, DRUMS["snare"], pos, 0.36)
                put_wrap(wet_src, DRUMS["snare"], pos, 0.14)
            elif is_fill and s16 in (13, 14, 15):
                put_wrap(dry, DRUMS["snare"], pos, 0.20 + 0.06 * (s16 - 12))
            if s16 % 4 == 2:
                put_wrap(dry, DRUMS["ohat"], pos, 0.11 if is_chorus else 0.085)
            else:
                put_wrap(dry, DRUMS["hat"], pos, 0.085 if (s16 % 2 == 0) else 0.055)

            bass_note = None
            bass_dur = 1.9
            bass_vel = 0.28
            if s16 == 0:
                bass_note, bass_dur, bass_vel = bass_root, 2.6, 0.31
            elif s16 == 3:
                bass_note, bass_dur, bass_vel = bass_root + 12, 1.4, 0.22
            elif s16 == 6:
                bass_note, bass_dur, bass_vel = bass_root + 7, 1.9, 0.25
            elif s16 == 8:
                bass_note, bass_dur, bass_vel = bass_root, 2.4, 0.29
            elif s16 == 11:
                bass_note, bass_dur, bass_vel = bass_root + 12, 1.4, 0.22
            elif s16 == 14:
                next_root = chords[(bar + 1) % bars][0]
                bass_note, bass_dur, bass_vel = (bass_root + 7 if abs(next_root - bass_root) > 4 else next_root), 1.8, 0.24
            if bass_note is not None:
                bclip = render_voice("bass", key_midi - 12 + bass_note, step_sec * bass_dur, bass_vel)
                put_wrap(dry, bclip, pos)

            if is_chorus or (s16 % 2 == 0):
                arp_iv = chord_tones[arp_pattern[s16 % len(arp_pattern)] % len(chord_tones)]
                oct_lift = 24 if (is_chorus and s16 % 4 == 2) else 12
                aclip = render_voice("arp", key_midi + oct_lift + arp_iv, step_sec * 1.6, 0.062 if is_chorus else 0.048)
                put_wrap(wet_src, aclip, pos, 0.9)
                put_wrap(dry, aclip, pos, 0.45)

    for st16, note_off, dur16, vel in melody_events:
        pos = step_sample(st16)
        mclip = render_voice(lead_kind, key_midi + 12 + note_off, step_sec * dur16, 0.24 * vel)
        put_wrap(dry, mclip, pos, 1.0)
        put_wrap(wet_src, mclip, pos, 0.65)
        if st16 >= 128 and dur16 >= 3.5:
            hclip = render_voice("epiano", key_midi + 24 + note_off, step_sec * dur16, 0.055 * vel)
            put_wrap(wet_src, hclip, pos, 0.8)

    wet_lp = one_pole_lp(wet_src, 3400.0)
    d1 = int(round(step_sec * 3.0 * SR))
    d2 = int(round(step_sec * 6.0 * SR))
    d_room = int(round(0.027 * SR))

    mixed = array("f", [0.0]) * total
    for i in range(total):
        echo = (
            wet_lp[(i - d_room) % total] * 0.18
            + wet_lp[(i - d1) % total] * 0.24
            + wet_lp[(i - d2) % total] * 0.11
        )
        mixed[i] = dry[i] + echo

    mean_dc = sum(mixed) / total
    peak = 1e-6
    sq_sum = 0.0
    for i in range(total):
        v = math.tanh((mixed[i] - mean_dc) * 1.15)
        mixed[i] = v
        sq_sum += v * v
        av = abs(v)
        if av > peak:
            peak = av

    scale = 0.86 / peak
    pcm = array("h", [0]) * total
    for i in range(total):
        s = int(round(mixed[i] * scale * 32767.0))
        pcm[i] = -32767 if s < -32767 else (32767 if s > 32767 else s)

    out_path = os.path.join(OUT, filename)
    with wave.open(out_path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())
    dur_s = total / SR
    rms_db = 20.0 * math.log10(max(1e-6, math.sqrt(sq_sum / total) * scale))
    seam = abs(pcm[0] - pcm[-1]) / 32767.0
    print(f"Saved {filename}: {dur_s:.2f}s ({total} samples), RMS={rms_db:.1f}dBFS, seam={seam:.4f}")


def deg_phrase(scale: tuple, bars_degrees: list) -> list:
    """Converts per-bar list of (substep_0_15, scale_degree, dur_16ths[, vel]) into semitone events."""
    evs = []
    for b_idx, bar_list in enumerate(bars_degrees):
        base = b_idx * 16
        for item in bar_list:
            st, d_idx, dur = item[0], item[1], item[2]
            vel = item[3] if len(item) > 3 else 1.0
            evs.append((base + st, deg(scale, d_idx), dur, vel))
    return evs


def build_all() -> None:
    # 1. BEACH / SUNSET / MEADOW / PORT / STADIUM ("Coastline Breeze" - G Major, 130 BPM)
    # Progression A: I - V - vi - IV | I - V - IV - V
    # Progression B: IV - V - iii - vi | ii - V - I - V
    chords_beach = [
        chord_deg(MAJ, 0), chord_deg(MAJ, 4, (0, 2, 4, 8)), chord_deg(MAJ, 5), chord_deg(MAJ, 3),
        chord_deg(MAJ, 0), chord_deg(MAJ, 4, (0, 2, 4, 8)), chord_deg(MAJ, 3), chord_deg(MAJ, 4, (0, 3, 4, 6)),
        chord_deg(MAJ, 3), chord_deg(MAJ, 4, (0, 2, 4, 8)), chord_deg(MAJ, 2), chord_deg(MAJ, 5),
        chord_deg(MAJ, 1), chord_deg(MAJ, 4),                chord_deg(MAJ, 0), chord_deg(MAJ, 4, (0, 2, 4, 8)),
    ]
    mel_beach = deg_phrase(MAJ, [
        # Section A: Sunny, breezy call-and-response (degrees: 4=D5, 5=E5, 7=G5, 9=B5, 8=A5)
        [(0, 4, 3.0), (3, 5, 2.0), (6, 7, 3.5), (10, 9, 3.0), (13, 8, 2.8)],
        [(0, 8, 4.0), (4, 6, 2.5), (7, 5, 2.5), (10, 6, 3.0), (13, 8, 2.8)],
        [(0, 7, 3.0), (3, 6, 2.0), (6, 5, 3.5), (10, 7, 3.0), (13, 9, 2.8)],
        [(0, 8, 5.5), (6, 7, 3.5), (10, 5, 3.0), (13, 4, 2.8)],
        [(0, 4, 3.0), (3, 5, 2.0), (6, 7, 3.0), (9, 8, 2.0), (11, 9, 4.5)],
        [(0, 8, 3.5), (4, 9, 2.5), (7, 11, 3.5), (11, 9, 2.5), (14, 8, 2.0)],
        [(0, 9, 3.5), (4, 8, 2.5), (7, 7, 3.5), (11, 5, 2.5), (14, 7, 2.0)],
        [(0, 8, 5.5), (6, 6, 3.0), (10, 8, 3.0), (13, 9, 2.8)],
        # Section B Chorus: Soaring horizon melody!
        [(0, 9, 4.5, 1.08), (5, 8, 2.5, 1.05), (8, 9, 3.5, 1.08), (12, 11, 3.8, 1.12)],
        [(0, 10, 3.5, 1.08), (4, 9, 2.5, 1.05), (7, 8, 4.5, 1.06), (12, 9, 3.5, 1.06)],
        [(0, 8, 4.5, 1.06), (5, 6, 2.5, 1.02), (8, 8, 3.5, 1.06), (12, 10, 3.8, 1.10)],
        [(0, 9, 5.5, 1.08), (6, 8, 3.0, 1.04), (10, 7, 3.0, 1.04), (13, 6, 2.8, 1.02)],
        [(0, 7, 3.5, 1.05), (4, 8, 2.5, 1.05), (7, 9, 4.5, 1.08), (12, 8, 3.5, 1.05)],
        [(0, 9, 3.5, 1.08), (4, 10, 2.5, 1.10), (7, 11, 5.0, 1.12), (13, 9, 2.8, 1.06)],
        [(0, 8, 3.0, 1.06), (3, 7, 4.5, 1.08), (8, 6, 3.5, 1.04), (12, 7, 3.8, 1.06)],
        [(0, 8, 5.5, 1.05), (6, 6, 3.5, 1.0), (10, 5, 3.0, 0.98), (13, 6, 2.5, 0.98)],
    ])
    render_song("music_beach.wav", 130, 55, chords_beach, mel_beach, "lead_tropical", swing=0.07)

    # 2. JUNGLE / AUTUMN / RUINS / SWAMP ("Emerald Canopy" - F Major, 126 BPM)
    chords_jungle = [
        chord_deg(MAJ, 0), chord_deg(MAJ, 4), chord_deg(MAJ, 5), chord_deg(MAJ, 3),
        chord_deg(MAJ, 0), chord_deg(MAJ, 4), chord_deg(MAJ, 3), chord_deg(MAJ, 4, (0, 3, 4, 6)),
        chord_deg(MAJ, 3), chord_deg(MAJ, 4), chord_deg(MAJ, 2), chord_deg(MAJ, 5),
        chord_deg(MAJ, 1), chord_deg(MAJ, 4), chord_deg(MAJ, 0), chord_deg(MAJ, 4),
    ]
    mel_jungle = deg_phrase(MAJ, [
        [(0, 5, 3.0), (3, 7, 2.5), (6, 8, 3.5), (10, 7, 3.0), (13, 5, 2.8)],
        [(0, 4, 3.5), (4, 5, 2.5), (7, 7, 4.5), (12, 5, 3.5)],
        [(0, 5, 3.0), (3, 7, 2.5), (6, 9, 3.5), (10, 8, 3.0), (13, 7, 2.8)],
        [(0, 8, 5.0), (6, 7, 3.5), (10, 5, 3.0), (13, 4, 2.8)],
        [(0, 5, 3.0), (3, 7, 2.5), (6, 8, 3.0), (9, 9, 2.5), (12, 10, 3.8)],
        [(0, 9, 3.5), (4, 8, 2.5), (7, 7, 4.0), (12, 8, 3.5)],
        [(0, 8, 3.5), (4, 7, 2.5), (7, 5, 3.5), (11, 7, 4.5)],
        [(0, 8, 5.5), (6, 7, 3.5), (10, 8, 3.0), (13, 9, 2.5)],
        # Chorus
        [(0, 10, 4.5, 1.08), (5, 9, 2.5, 1.05), (8, 8, 3.5, 1.06), (12, 10, 3.8, 1.10)],
        [(0, 9, 4.0, 1.08), (4, 8, 2.5, 1.04), (7, 7, 4.5, 1.06), (12, 8, 3.5, 1.05)],
        [(0, 9, 4.5, 1.07), (5, 8, 2.5, 1.04), (8, 7, 3.5, 1.05), (12, 9, 3.8, 1.08)],
        [(0, 8, 5.5, 1.06), (6, 7, 3.5, 1.04), (10, 5, 5.0, 1.02)],
        [(0, 6, 3.5, 1.05), (4, 7, 2.5, 1.05), (7, 8, 4.5, 1.08), (12, 10, 3.8, 1.10)],
        [(0, 9, 3.5, 1.08), (4, 10, 2.5, 1.08), (7, 11, 5.0, 1.12), (13, 9, 2.8, 1.06)],
        [(0, 10, 4.0, 1.08), (4, 8, 3.0, 1.05), (8, 7, 7.0, 1.06)],
        [(0, 8, 5.0, 1.04), (6, 7, 3.5, 1.0), (10, 5, 3.0, 0.98), (13, 7, 2.5, 0.98)],
    ])
    render_song("music_jungle.wav", 126, 53, chords_jungle, mel_jungle, "lead_adventure", swing=0.09)

    # 3. VOLCANO / CANYON / CRYSTAL MINE / CASTLE ("Crimson Horizon" - E Natural Minor / G Major, 136 BPM)
    # In E Natural Minor (MIN): 0=Em7, 5=Cmaj7, 6=D7, 4=Bm7, 3=Am7, 2=Gmaj7
    chords_volcano = [
        chord_deg(MIN, 0), chord_deg(MIN, 5), chord_deg(MIN, 6), chord_deg(MIN, 4),
        chord_deg(MIN, 0), chord_deg(MIN, 5), chord_deg(MIN, 3), chord_deg(MIN, 6),
        chord_deg(MIN, 5), chord_deg(MIN, 6), chord_deg(MIN, 2), chord_deg(MIN, 0),
        chord_deg(MIN, 3), chord_deg(MIN, 4), chord_deg(MIN, 5), chord_deg(MIN, 6),
    ]
    mel_volcano = deg_phrase(MIN, [
        [(0, 4, 3.0), (3, 6, 2.5), (6, 7, 3.5), (10, 8, 3.0), (13, 7, 2.8)],
        [(0, 9, 4.5), (5, 8, 2.5), (8, 7, 3.5), (12, 6, 3.5)],
        [(0, 8, 4.0), (4, 7, 2.5), (7, 6, 3.5), (11, 7, 4.5)],
        [(0, 6, 5.0), (6, 5, 3.5), (10, 4, 5.0)],
        [(0, 4, 3.0), (3, 6, 2.5), (6, 7, 3.0), (9, 8, 2.5), (12, 9, 3.8)],
        [(0, 11, 4.5), (5, 10, 2.5), (8, 9, 3.5), (12, 8, 3.5)],
        [(0, 9, 4.0), (4, 8, 2.5), (7, 7, 4.0), (12, 6, 3.5)],
        [(0, 8, 6.0), (6, 7, 3.0), (10, 8, 3.0), (13, 9, 2.8)],
        # Heroic Chorus
        [(0, 9, 4.5, 1.08), (5, 8, 2.5, 1.05), (8, 9, 3.5, 1.08), (12, 11, 3.8, 1.12)],
        [(0, 10, 4.0, 1.08), (4, 9, 2.5, 1.05), (7, 8, 4.5, 1.06), (12, 9, 3.5, 1.06)],
        [(0, 11, 5.0, 1.10), (6, 10, 3.0, 1.06), (10, 9, 3.0, 1.06), (13, 8, 2.8, 1.04)],
        [(0, 9, 5.5, 1.06), (6, 7, 3.5, 1.04), (10, 6, 5.0, 1.02)],
        [(0, 7, 3.5, 1.05), (4, 8, 2.5, 1.05), (7, 9, 4.5, 1.08), (12, 10, 3.5, 1.08)],
        [(0, 11, 4.5, 1.10), (5, 10, 2.5, 1.08), (8, 9, 3.5, 1.06), (12, 8, 3.5, 1.05)],
        [(0, 9, 4.0, 1.08), (4, 10, 3.0, 1.08), (8, 11, 7.0, 1.12)],
        [(0, 10, 5.5, 1.06), (6, 8, 3.5, 1.04), (10, 7, 3.0, 1.0), (13, 6, 2.5, 0.98)],
    ])
    render_song("music_volcano.wav", 136, 52, chords_volcano, mel_volcano, "lead_drive", swing=0.04)

    # 4. ICE / AURORA ("Starlight Glacier" - E Major, 128 BPM)
    chords_ice = [
        chord_deg(MAJ, 0), chord_deg(MAJ, 4, (0, 2, 4, 8)), chord_deg(MAJ, 5), chord_deg(MAJ, 3, (0, 2, 4, 8)),
        chord_deg(MAJ, 0), chord_deg(MAJ, 4, (0, 2, 4, 8)), chord_deg(MAJ, 5), chord_deg(MAJ, 3, (0, 2, 4, 8)),
        chord_deg(MAJ, 3), chord_deg(MAJ, 4, (0, 2, 4, 8)), chord_deg(MAJ, 2), chord_deg(MAJ, 5),
        chord_deg(MAJ, 1), chord_deg(MAJ, 4, (0, 2, 4, 8)), chord_deg(MAJ, 0), chord_deg(MAJ, 4, (0, 2, 4, 8)),
    ]
    mel_ice = deg_phrase(MAJ, [
        [(0, 6, 4.5), (5, 5, 2.5), (8, 4, 4.0), (12, 6, 3.8)],
        [(0, 8, 5.0), (6, 6, 3.5), (10, 5, 5.0)],
        [(0, 6, 3.5), (4, 7, 2.5), (7, 9, 4.5), (12, 8, 3.8)],
        [(0, 7, 5.5), (6, 6, 3.5), (10, 5, 5.0)],
        [(0, 6, 4.0), (4, 7, 2.5), (7, 9, 4.0), (12, 11, 3.8)],
        [(0, 10, 4.5), (5, 9, 2.5), (8, 8, 4.0), (12, 6, 3.8)],
        [(0, 7, 4.0), (4, 6, 2.5), (7, 5, 4.0), (12, 4, 3.8)],
        [(0, 5, 5.5), (6, 6, 3.5), (10, 7, 3.0), (13, 8, 2.8)],
        # Chorus
        [(0, 9, 5.0, 1.08), (6, 8, 3.0, 1.05), (10, 9, 3.0, 1.08), (13, 11, 2.8, 1.12)],
        [(0, 10, 4.5, 1.08), (5, 9, 2.5, 1.05), (8, 8, 7.0, 1.06)],
        [(0, 9, 4.5, 1.08), (5, 8, 2.5, 1.05), (8, 7, 3.5, 1.05), (12, 9, 3.8, 1.08)],
        [(0, 8, 5.5, 1.06), (6, 7, 3.5, 1.04), (10, 6, 5.0, 1.02)],
        [(0, 7, 4.0, 1.05), (4, 8, 2.5, 1.06), (7, 9, 4.5, 1.08), (12, 10, 3.8, 1.10)],
        [(0, 11, 5.0, 1.12), (6, 10, 3.0, 1.08), (10, 9, 3.0, 1.06), (13, 8, 2.8, 1.04)],
        [(0, 9, 4.5, 1.08), (5, 7, 3.5, 1.05), (9, 6, 6.5, 1.06)],
        [(0, 8, 5.5, 1.05), (6, 7, 3.5, 1.02), (10, 6, 5.0, 0.98)],
    ])
    render_song("music_ice.wav", 128, 52, chords_ice, mel_ice, "lead_crystal", swing=0.05)

    # 5. MENU / NEON CITY / LAB / CANDY ("Neon Grand Prix" - D Major City-Pop Groove, 124 BPM)
    # Royal Road City-Pop Progression: IVmaj7 - V6 - iii7 - vi7 | ii7 - V7 - Imaj7 - V6
    chords_menu = [
        chord_deg(MAJ, 3), chord_deg(MAJ, 4, (0, 2, 4, 8)), chord_deg(MAJ, 2), chord_deg(MAJ, 5),
        chord_deg(MAJ, 1), chord_deg(MAJ, 4),                chord_deg(MAJ, 0), chord_deg(MAJ, 4, (0, 2, 4, 8)),
        chord_deg(MAJ, 3), chord_deg(MAJ, 4, (0, 2, 4, 8)), chord_deg(MAJ, 2), chord_deg(MAJ, 5),
        chord_deg(MAJ, 1), chord_deg(MAJ, 4),                chord_deg(MAJ, 0), chord_deg(MAJ, 4, (0, 2, 4, 8)),
    ]
    mel_menu = deg_phrase(MAJ, [
        [(0, 9, 3.5), (4, 8, 2.5), (7, 7, 3.5), (11, 9, 4.5)],
        [(0, 8, 4.5), (5, 7, 2.5), (8, 6, 3.5), (12, 8, 3.5)],
        [(0, 9, 4.5), (5, 11, 3.0), (9, 9, 3.5), (13, 8, 2.8)],
        [(0, 7, 5.5), (6, 5, 3.5), (10, 7, 5.0)],
        [(0, 8, 3.5), (4, 9, 2.5), (7, 10, 4.0), (12, 9, 3.5)],
        [(0, 8, 4.0), (4, 7, 2.5), (7, 6, 4.0), (12, 8, 3.5)],
        [(0, 7, 6.0), (6, 9, 3.5), (10, 8, 5.0)],
        [(0, 8, 5.0), (6, 7, 3.5), (10, 8, 3.0), (13, 9, 2.8)],
        # Chorus
        [(0, 10, 4.5, 1.08), (5, 9, 2.5, 1.05), (8, 10, 3.5, 1.08), (12, 12, 3.8, 1.12)],
        [(0, 11, 4.5, 1.10), (5, 9, 2.5, 1.06), (8, 8, 7.0, 1.06)],
        [(0, 9, 4.5, 1.08), (5, 11, 2.5, 1.08), (8, 12, 4.0, 1.10), (12, 11, 3.5, 1.08)],
        [(0, 9, 5.5, 1.06), (6, 8, 3.5, 1.04), (10, 7, 5.0, 1.04)],
        [(0, 8, 3.5, 1.06), (4, 9, 2.5, 1.06), (7, 10, 4.5, 1.08), (12, 11, 3.5, 1.10)],
        [(0, 12, 4.5, 1.12), (5, 11, 2.5, 1.08), (8, 9, 4.0, 1.06), (12, 8, 3.5, 1.05)],
        [(0, 9, 4.0, 1.08), (4, 8, 3.0, 1.05), (8, 7, 7.0, 1.08)],
        [(0, 8, 5.5, 1.05), (6, 7, 3.5, 1.02), (10, 6, 3.0, 1.0), (13, 8, 2.5, 1.0)],
    ])
    render_song("music_menu.wav", 124, 50, chords_menu, mel_menu, "lead_groove", swing=0.08)


if __name__ == "__main__":
    build_all()
