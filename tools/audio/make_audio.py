#!/usr/bin/env python3
"""Synthesise TRIPOD's five sound assets.

Roblox will not play a sound until the file behind it has been uploaded, so the
game is silent by design until the ids in Config.Audio are filled in. This script
builds the exact WAVs that get uploaded:

    assets/audio/footfall.wav   0.45 s   one planted leg: a low thump plus dirt
    assets/audio/beam.wav       1.50 s   heat-ray hum, seam-free when looped
    assets/audio/horn.wav       2.50 s   a new wave arriving: two low horn notes
    assets/audio/awaken.wav     3.50 s   unfolding from the crater: a rising groan
    assets/audio/crash.wav      2.50 s   the hull failing and hitting the ground

All five are 44.1 kHz, 16-bit, mono. Standard library only (wave, struct, math,
random, hashlib) and a fixed random seed per file, so two runs produce
byte-identical output. No numpy, no ffmpeg: this has to run on a bare machine.

    python3 tools/audio/make_audio.py            # write, then read back and check
    python3 tools/audio/make_audio.py --verify   # only read back and check

The read-back is not decoration: it re-opens each WAV with the wave module and
reports frame count, duration, peak and dBFS, and fails if anything is clipped,
mis-sized or (for the loop) has a seam.
"""

import hashlib
import math
import random
import struct
import sys
import wave
from pathlib import Path

SAMPLE_RATE = 44100
TAU = 2.0 * math.pi
INT16_MAX = 32767.0
ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "assets" / "audio"

SECONDS = {
    "footfall.wav": 0.45,
    "beam.wav": 1.50,
    "horn.wav": 2.50,
    "awaken.wav": 3.50,
    "crash.wav": 2.50,
}
# Peaks are deliberately below full scale: the engine already applies
# Config.Audio volumes on top of these, and nothing may clip above -0.5 dBFS.
TARGET_PEAK_DBFS = {
    "footfall.wav": -1.0,
    "beam.wav": -3.0,
    "horn.wav": -2.0,
    "awaken.wav": -1.0,
    "crash.wav": -1.0,
}


# --------------------------------------------------------------------------- #
# small DSP helpers (no numpy)
# --------------------------------------------------------------------------- #
def db_to_lin(db):
    return 10.0 ** (db / 20.0)


def lin_to_db(x):
    return 20.0 * math.log10(max(x, 1e-12))


def normalize(sig, peak=1.0):
    m = max(abs(v) for v in sig)
    if m <= 0.0:
        return list(sig)
    g = peak / m
    return [v * g for v in sig]


def lowpass(sig, cutoff, passes=1):
    """Cascaded one-pole low pass. Soft 6 dB/oct per pass - enough to shape
    noise into 'dirt' or 'breath' without dragging in a filter library."""
    a = 1.0 - math.exp(-TAU * cutoff / SAMPLE_RATE)
    out = list(sig)
    for _ in range(passes):
        y = 0.0
        for i, x in enumerate(out):
            y += a * (x - y)
            out[i] = y
    return out


def highpass(sig, cutoff):
    """One-pole high pass. Only used to strip DC / sub-audible offset from the
    two one-shots, so a decaying tone does not leave the speaker resting off
    centre."""
    a = math.exp(-TAU * cutoff / SAMPLE_RATE)
    out = [0.0] * len(sig)
    prev_x = prev_y = 0.0
    for i, x in enumerate(sig):
        y = a * (prev_y + x - prev_x)
        out[i] = y
        prev_x, prev_y = x, y
    return out


def bandpass(sig, low, high, passes=2):
    """Low passed at 'high' minus low passed at 'low': a band with 12 dB/oct
    skirts when passes=2. Both halves see the same source, so they cancel
    cleanly outside the band."""
    hi = lowpass(sig, high, passes)
    lo = lowpass(sig, low, passes)
    return normalize([h - l for h, l in zip(hi, lo)])


def exp_env(n, attack_s, tau_s, curve=1.0):
    """Fast attack, exponential decay. Multiplied into noise bursts and thumps."""
    atk = max(1, int(attack_s * SAMPLE_RATE))
    out = [0.0] * n
    for i in range(n):
        a = 1.0 if i >= atk else (i / atk) ** curve
        t = i / SAMPLE_RATE
        out[i] = a * math.exp(-t / tau_s)
    return out


def clamp01(x):
    return 0.0 if x < 0.0 else (1.0 if x > 1.0 else x)


def smoothstep(x):
    x = clamp01(x)
    return x * x * (3.0 - 2.0 * x)


def raised_cos_edge(n, edge):
    """C' continuous 0 -> 1 -> 0 window: flat in the middle, a raised-cosine
    ramp of 'edge' samples at each end. Used on the loop and as micro fades, so
    no file ever starts or stops on a step discontinuity."""
    w = [1.0] * n
    for i in range(min(edge, n // 2)):
        g = 0.5 - 0.5 * math.cos(math.pi * i / edge)
        w[i] = g
        w[n - 1 - i] = g
    return w


# --------------------------------------------------------------------------- #
# 1. footfall - a heavy impact, not a click
# --------------------------------------------------------------------------- #
def make_footfall():
    """One leg landing. Three layers:

    1. the mass: a sine whose pitch falls 70 -> 35 Hz (it is the pitch *drop*
       that reads as weight, not the level);
    2. grit: band passed noise around 260-1200 Hz, gone in ~40 ms - the ground
       giving way under the foot;
    3. air: the same noise low passed under 120 Hz, a chest thump that outlasts
       the grit.

    Exponential decay on everything, soft saturation on the sum, 0.45 s total.
    """
    n = int(round(SAMPLE_RATE * SECONDS["footfall.wav"]))
    rng = random.Random(0x10F7A11)

    # --- layer 1: the mass ---------------------------------------------------
    f_hi, f_lo = 70.0, 35.0
    tau_pitch, tau_amp = 0.100, 0.115
    thump = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        f = f_lo + (f_hi - f_lo) * math.exp(-t / tau_pitch)
        phase += TAU * f / SAMPLE_RATE
        atk = min(1.0, t / 0.004)
        env = atk * math.exp(-t / tau_amp)
        # A second harmonic that dies faster: the knock of ground, not a note.
        knock = 0.20 * math.exp(-t / 0.055) * math.sin(2.0 * phase)
        thump[i] = (math.sin(phase) + knock) * env
    thump = normalize(thump)

    # --- layers 2 and 3: noise ----------------------------------------------
    white = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    grit = bandpass(white, 260.0, 1200.0, passes=2)
    air = normalize(lowpass(white, 120.0, passes=3))

    grit_env = exp_env(n, 0.0015, 0.040)
    air_env = exp_env(n, 0.0030, 0.070)

    mix = []
    for i in range(n):
        mix.append(
            thump[i]
            + 0.26 * grit[i] * grit_env[i]
            + 0.34 * air[i] * air_env[i]
        )
    # Rounds the peaks and adds just enough upper harmonics to feel solid.
    sat = math.tanh(1.35)
    mix = [math.tanh(1.35 * v) / sat for v in mix]
    # DC last, *after* the saturation: tanh squashes an asymmetric peak harder
    # than its trough and would otherwise leave a small offset behind. 18 Hz is
    # below the 35 Hz floor of the thump, so the weight survives (-1 dB at 35).
    mix = highpass(mix, 18.0)
    mix = normalize(mix, db_to_lin(TARGET_PEAK_DBFS["footfall.wav"]))

    # No click on either end: 1.5 ms in, 30 ms out.
    fin = int(0.0015 * SAMPLE_RATE)
    fout = int(0.030 * SAMPLE_RATE)
    for i in range(fin):
        mix[i] *= 0.5 - 0.5 * math.cos(math.pi * i / fin)
    for k in range(fout):
        # k counts backwards from the last sample: gain 0 at the end, 1 where
        # the fade begins, so the file lands exactly on silence.
        mix[n - 1 - k] *= 0.5 - 0.5 * math.cos(math.pi * k / fout)
    return mix


# --------------------------------------------------------------------------- #
# 2. beam - a loop, so every frequency is an integer multiple of 1/duration
# --------------------------------------------------------------------------- #
def periodic_saw_table(k, total, harmonics, tilt):
    """One period of a band limited saw at harmonic k of the loop fundamental.

    The loop is 'total' samples long, so any component at k * (1/duration) Hz
    repeats exactly after 'total' samples. Working in harmonic indices instead
    of Hz is what makes the file seam-free *by construction* rather than by
    crossfading. Returns a table of length total/gcd(k, total) that is indexed
    by (n mod length).
    """
    g = math.gcd(k, total)
    period = total // g
    tbl = [0.0] * period
    for h in range(1, harmonics + 1):
        amp = math.exp(-tilt * (h - 1)) / h
        step = TAU * (k * h) / total
        for j in range(period):
            tbl[j] += amp * math.sin(step * j)
    return normalize(tbl)


def make_beam():
    """Sustained heat-ray hum, 1.5 s, meant to loop under the harvest.

    Two saws two loop steps apart (53.33 / 54.67 Hz - a 1.33 Hz beat, exactly
    two cycles per loop), a 220 Hz body, slow tremolo. Everything is an integer
    harmonic of 0.667 Hz, so sample N-1 flows into sample 0 with no step at all;
    the ends are then ramped to zero over 100 ms so the loop also has no
    audible swell discontinuity. A saw is built additively (1/h, HF tilt) so
    there is no aliasing fizz at the top.
    """
    n = int(round(SAMPLE_RATE * SECONDS["beam.wav"]))  # 66150; 1/duration = 2/3 Hz
    k_a, k_b, k_body = 80, 82, 330  # 53.33 Hz, 54.67 Hz, 220.0 Hz

    saw_a = periodic_saw_table(k_a, n, harmonics=20, tilt=0.12)
    saw_b = periodic_saw_table(k_b, n, harmonics=20, tilt=0.12)
    body = periodic_saw_table(k_body, n, harmonics=5, tilt=0.20)
    pa, pb, pbody = len(saw_a), len(saw_b), len(body)

    sig = [0.0] * n
    for i in range(n):
        u = i / n
        # slow tremolo: two cycles per loop (1.33 Hz) plus a faint faster one
        trem = (1.0
                - 0.20 * (0.5 - 0.5 * math.cos(TAU * 2 * u))
                - 0.06 * (0.5 - 0.5 * math.cos(TAU * 5 * u)))
        x = (0.55 * saw_a[i % pa]
             + 0.55 * saw_b[i % pb]
             + 0.80 * body[i % pbody])
        sig[i] = x * trem

    sig = normalize(sig, db_to_lin(TARGET_PEAK_DBFS["beam.wav"]))
    # 100 ms raised-cosine ramp at each end: C' continuous, so the loop point
    # has no step and no slope break. Values at both ends end up at ~0.
    edge = int(0.10 * SAMPLE_RATE)
    win = raised_cos_edge(n, edge)
    return [s * w for s, w in zip(sig, win)]


# --------------------------------------------------------------------------- #
# 3. horn - a new wave arriving
# --------------------------------------------------------------------------- #
def make_horn():
    """Two low horn notes a fifth apart (A2 110 Hz, then E3 164.81 Hz), slow
    raised-cosine attack, long release, breath noise and a small chiff at each
    entry. Additive partials at 1/h^1.15 with three slightly detuned oscillators
    per note give the usual brass chorus."""
    n = int(round(SAMPLE_RATE * SECONDS["horn.wav"]))
    rng = random.Random(0x30A2C0DE)
    dur = n / SAMPLE_RATE

    a2 = 110.0
    e3 = a2 * 2.0 ** (7.0 / 12.0)  # equal-tempered fifth = 164.81 Hz
    # (frequency, start, attack, release start)
    notes = ((a2, 0.00, 0.40, 2.05), (e3, 1.05, 0.32, 2.05))
    # Three oscillators, all detuned the same way and with unequal weights.
    # Symmetric detune (+x% and -x%) is the trap: both partners reach antiphase
    # together, so the fundamental falls ~4 dB on a fixed schedule. Independent
    # one-sided beats drift apart instead, and the weights stop any full null.
    detunes = ((1.0000, 1.00), (1.0035, 0.20), (1.0062, 0.12))
    partials = [(h, math.exp(-(h - 1) / 10.0) / (h ** 1.15)) for h in range(1, 9)]
    vib_rate, vib_depth = 5.1, 0.05  # ~4 cents of vibrato, not a wobble

    def env(t, t0, attack, rel):
        if t < t0:
            return 0.0
        a = min(1.0, (t - t0) / attack)
        shape = 0.5 - 0.5 * math.cos(math.pi * a)
        if t < rel:
            return shape
        u = min(1.0, (t - rel) / (dur - rel))
        return shape * (0.5 + 0.5 * math.cos(math.pi * u))

    sig = [0.0] * n
    level = [0.0] * n  # for the breath, tracked while we are in here anyway
    for i in range(n):
        t = i / SAMPLE_RATE
        vib = math.sin(TAU * vib_rate * t)
        s = 0.0
        lvl = 0.0
        for f0, t0, attack, rel in notes:
            e = env(t, t0, attack, rel)
            if e <= 0.0:
                continue
            lvl += e
            for det, weight in detunes:
                base = TAU * f0 * det * t
                for h, amp in partials:
                    s += e * weight * amp * math.sin(base * h + vib_depth * h * vib)
        sig[i] = s
        level[i] = min(1.0, lvl)

    # Breath: band limited noise that follows the notes, plus a short chiff at
    # each entry so the note sounds blown, not switched on.
    white = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    breath = bandpass(white, 700.0, 2600.0, passes=2)
    chiff = [0.0] * n
    for _, t0, _, _ in notes:
        start = int(t0 * SAMPLE_RATE)
        for i in range(start, n):
            dt = (i - start) / SAMPLE_RATE
            chiff[i] = max(chiff[i], math.exp(-dt / 0.09))
    for i in range(n):
        sig[i] += 0.075 * breath[i] * level[i] + 0.05 * breath[i] * chiff[i]

    sat = math.tanh(1.20)
    sig = [math.tanh(1.20 * v) / sat for v in sig]
    sig = highpass(sig, 25.0)  # far below the 110 Hz fundamental; kills DC only
    sig = normalize(sig, db_to_lin(TARGET_PEAK_DBFS["horn.wav"]))

    fin, fout = int(0.003 * SAMPLE_RATE), int(0.010 * SAMPLE_RATE)
    for i in range(fin):
        sig[i] *= 0.5 - 0.5 * math.cos(math.pi * i / fin)
    for k in range(fout):
        sig[n - 1 - k] *= 0.5 - 0.5 * math.cos(math.pi * k / fout)
    return sig


# --------------------------------------------------------------------------- #
# 4. awaken - the machine unfolding out of its crater
# --------------------------------------------------------------------------- #
def make_awaken():
    """~3.5 s of a machine coming up. Three strands, all rising:

    1. the sub: a sine climbing 30 -> 60 Hz, with a little second harmonic;
    2. the hull: five inharmonic modes around 300-500 Hz, bending up ~4% as the
       metal strains, each with its own slow creak so it groans rather than hums;
    3. the servo: a whine that enters late and climbs 520 -> 1850 Hz.

    It is played under a 3.4 s reveal, so it has to start near silent and be at
    full level when it ends: the global swell never decays. Only the final 6 ms
    ramp down, and that exists solely so stopping the sound cannot click.
    """
    n = int(round(SAMPLE_RATE * SECONDS["awaken.wav"]))
    rng = random.Random(0xA3A4E11)
    dur = n / SAMPLE_RATE

    def swell(t):
        # near silent at 0, full by dur - 0.2 s, then held to the very end
        return min(1.0, t / (dur - 0.20)) ** 2.2

    # --- 1. the sub, 30 -> 60 Hz --------------------------------------------
    sub = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        f = 30.0 * (60.0 / 30.0) ** (t / dur)
        phase += TAU * f / SAMPLE_RATE
        sub[i] = (math.sin(phase) + 0.18 * math.sin(2.0 * phase)) * swell(t)

    # --- 2. the hull: 300-500 Hz modes, growing and creaking -----------------
    modes = (
        # frequency, creak rate, creak depth, phase offset
        (307.0, 3.1, 0.35, 0.0),
        (359.0, 4.7, 0.30, 1.1),
        (421.0, 2.3, 0.40, 2.2),
        (467.0, 5.9, 0.25, 0.7),
        (499.0, 3.7, 0.30, 2.9),
    )
    metal = [0.0] * n
    for f0, creak_hz, depth, ph in modes:
        for i in range(n):
            t = i / SAMPLE_RATE
            gate = smoothstep((t - 0.35) / (dur - 0.55)) ** 1.4
            creak = 1.0 - depth * (0.5 - 0.5 * math.cos(TAU * creak_hz * t + ph))
            # phase(t) = f0 * (t + 0.02 t^2/dur): +4% frequency by the end
            bend = TAU * f0 * (t + 0.02 * t * t / dur)
            metal[i] += gate * creak * math.sin(bend + ph)
    metal = normalize(metal)

    # --- 3. the servo whine, entering late and climbing ----------------------
    servo = [0.0] * n
    servo_start = 1.65
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        if t < servo_start:
            continue
        u = (t - servo_start) / (dur - servo_start)
        f = 520.0 * (1850.0 / 520.0) ** u
        phase += TAU * f / SAMPLE_RATE * (1.0 + 0.006 * math.sin(TAU * 7.0 * t))
        env = smoothstep(u * 2.2) * (0.35 + 0.65 * u)
        servo[i] = (math.sin(phase) + 0.25 * math.sin(2.0 * phase)
                    + 0.08 * math.sin(3.0 * phase)) * env
    servo = normalize(servo)

    # --- 4. air: a low rumble and a grind under everything -------------------
    white = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    rumble = normalize(lowpass(white, 150.0, passes=3))
    grind = bandpass(white, 300.0, 900.0, passes=2)

    mix = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        e = swell(t)
        mix[i] = (sub[i]
                  + 0.55 * metal[i]
                  + 0.34 * servo[i]
                  + 0.25 * rumble[i] * e
                  + 0.08 * grind[i] * e)

    sat = math.tanh(1.10)
    mix = [math.tanh(1.10 * v) / sat for v in mix]
    mix = highpass(mix, 15.0)  # below the 30 Hz floor; only strips DC
    mix = normalize(mix, db_to_lin(TARGET_PEAK_DBFS["awaken.wav"]))

    # Ends at full level on purpose: 6 ms to zero is a stop guard, not a fade.
    fout = int(0.006 * SAMPLE_RATE)
    for k in range(fout):
        mix[n - 1 - k] *= 0.5 - 0.5 * math.cos(math.pi * k / fout)
    return mix


# --------------------------------------------------------------------------- #
# 5. crash - the hull failing and hitting the ground
# --------------------------------------------------------------------------- #
def make_crash():
    """~2.5 s of a hull failing. It is played over a 4.2 s collapse, so it is
    allowed to end early; it just has to be spent by then.

    1. one huge impact: 55 -> 32 Hz, a 1.5 ms attack, gone in about a second;
    2. a broadband crack at the moment of failure, then a debris tail of
       filtered noise that keeps settling, over a low rumble;
    3. four metallic clanks inside the first second, each a short inharmonic
       ring, quieter than the last.
    """
    n = int(round(SAMPLE_RATE * SECONDS["crash.wav"]))
    rng = random.Random(0xC7A5B00)
    dur = n / SAMPLE_RATE

    sig = [0.0] * n

    # --- 1. the impact -------------------------------------------------------
    f_hi, f_lo, tau_pitch, tau_amp = 55.0, 32.0, 0.12, 0.30
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        f = f_lo + (f_hi - f_lo) * math.exp(-t / tau_pitch)
        phase += TAU * f / SAMPLE_RATE
        atk = min(1.0, t / 0.0015)
        env = atk * math.exp(-t / tau_amp)
        sig[i] += (math.sin(phase) + 0.25 * math.sin(2.0 * phase)) * env

    # --- 2. crack, debris, rumble --------------------------------------------
    white = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    crack = bandpass(white, 900.0, 6000.0, passes=2)
    debris = bandpass(white, 220.0, 2400.0, passes=2)
    rumble = normalize(lowpass(white, 130.0, passes=3))
    env_crack = exp_env(n, 0.0005, 0.035)
    env_debris = exp_env(n, 0.004, 0.55)
    env_rumble = exp_env(n, 0.002, 0.50)
    for i in range(n):
        t = i / SAMPLE_RATE
        # the pile keeps settling: a slow wobble so the tail is not one flat hiss
        wob = 1.0 - 0.18 * (0.5 - 0.5 * math.cos(TAU * 3.7 * t))
        sig[i] += (0.28 * crack[i] * env_crack[i]
                   + 0.26 * debris[i] * env_debris[i] * wob
                   + 0.35 * rumble[i] * env_rumble[i])

    # --- 3. metallic clanks --------------------------------------------------
    for ci, t0 in enumerate((0.16, 0.34, 0.55, 0.78)):
        base = rng.uniform(430.0, 610.0)
        decay = rng.uniform(0.075, 0.135)
        amp = 0.38 * (0.82 ** ci)
        start = int(t0 * SAMPLE_RATE)
        stop = min(n, start + int(0.45 * SAMPLE_RATE))
        for i in range(start, stop):
            tt = (i - start) / SAMPLE_RATE
            e = math.exp(-tt / decay) * min(1.0, tt / 0.001)
            ring = (math.sin(TAU * base * tt)
                    + math.sin(TAU * base * 1.61 * tt)
                    + math.sin(TAU * base * 2.53 * tt))
            sig[i] += amp * e * ring / 3.0

    sat = math.tanh(1.25)
    sig = [math.tanh(1.25 * v) / sat for v in sig]
    sig = highpass(sig, 18.0)
    sig = normalize(sig, db_to_lin(TARGET_PEAK_DBFS["crash.wav"]))

    fin, fout = int(0.001 * SAMPLE_RATE), int(0.030 * SAMPLE_RATE)
    for i in range(fin):
        sig[i] *= 0.5 - 0.5 * math.cos(math.pi * i / fin)
    for k in range(fout):
        sig[n - 1 - k] *= 0.5 - 0.5 * math.cos(math.pi * k / fout)
    return sig


# --------------------------------------------------------------------------- #
# WAV I/O and the read-back check
# --------------------------------------------------------------------------- #
def write_wav(path, samples):
    ints = [int(round(max(-1.0, min(1.0, v)) * INT16_MAX)) for v in samples]
    for v in ints:
        if not -32768 <= v <= 32767:
            raise ValueError("sample out of int16 range in %s" % path.name)
    payload = struct.pack("<%dh" % len(ints), *ints)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SAMPLE_RATE)
        w.writeframes(payload)


def inspect(path):
    """Read the file back off disk, exactly as an uploader would, and report."""
    raw_bytes = path.read_bytes()
    with wave.open(str(path), "rb") as w:
        channels = w.getnchannels()
        width = w.getsampwidth()
        rate = w.getframerate()
        frames = w.getnframes()
        payload = w.readframes(frames)
    ints = struct.unpack("<%dh" % frames, payload) if frames else ()
    peak = max((abs(v) for v in ints), default=0) / 32768.0
    rms = math.sqrt(sum(v * v for v in ints) / len(ints)) / 32768.0 if ints else 0.0
    dc = sum(ints) / len(ints) / 32768.0 if ints else 0.0

    def window_rms(seg):
        if not seg:
            return 0.0
        return math.sqrt(sum(v * v for v in seg) / len(seg)) / 32768.0

    head = window_rms(ints[:int(0.05 * rate)])
    tail = window_rms(ints[-int(0.10 * rate):])
    peak_index = max(range(len(ints)), key=lambda i: abs(ints[i])) if ints else 0
    return {
        "path": path,
        "frames": frames,
        "seconds": frames / float(rate),
        "rate": rate,
        "channels": channels,
        "width": width,
        "peak": peak,
        "peak_dbfs": lin_to_db(peak),
        "rms_dbfs": lin_to_db(rms),
        "dc": dc,
        "bytes": len(raw_bytes),
        "sha256": hashlib.sha256(raw_bytes).hexdigest(),
        "first": ints[0] / 32768.0 if ints else 0.0,
        "last": ints[-1] / 32768.0 if ints else 0.0,
        # first 50 ms and last 100 ms: "starts near silent" / "ends at full
        # level" / "decays to silence" are claims this script has to prove.
        "head_dbfs": lin_to_db(head),
        "tail_dbfs": lin_to_db(tail),
        "peak_time": peak_index / float(rate),
        "max_step": max((abs(ints[i + 1] - ints[i]) for i in range(len(ints) - 1)), default=0) / 32768.0,
        "seam_step": abs(ints[0] - ints[-1]) / 32768.0 if ints else 0.0,
    }


def verify():
    print("")
    print("read back from disk:")
    print("  %-13s %8s %8s %9s %9s %9s %9s %9s %8s %8s %10s"
          % ("file", "frames", "seconds", "peak", "peak dBFS", "rms dBFS",
             "first", "last", "head dB", "tail dB", "bytes"))
    ok = True
    for name in SECONDS:
        path = OUT_DIR / name
        if not path.exists():
            print("  MISSING: %s" % path)
            ok = False
            continue
        info = inspect(path)
        problems = []
        if info["channels"] != 1:
            problems.append("not mono")
        if info["width"] != 2:
            problems.append("not 16-bit")
        if info["rate"] != SAMPLE_RATE:
            problems.append("not 44100 Hz")
        if abs(info["seconds"] - SECONDS[name]) > 0.001:
            problems.append("duration %.3fs" % info["seconds"])
        if info["peak"] >= 1.0 or info["peak_dbfs"] > -0.5:
            problems.append("peak above -0.5 dBFS")
        if name == "beam.wav":
            # Loop check: both ends near zero, and the wrap-around step is no
            # bigger than the ordinary sample-to-sample movement inside the file.
            if max(abs(info["first"]), abs(info["last"])) > 0.005:
                problems.append("loop ends not near zero")
            if info["seam_step"] > 0.25 * info["max_step"]:
                problems.append("seam step looks discontinuous")
        if name == "awaken.wav":
            # It plays under a 3.4 s reveal: silence at t=0, full at 3.5 s.
            if info["head_dbfs"] > -45.0:
                problems.append("starts too loud (%.1f dBFS in the first 50 ms)"
                                % info["head_dbfs"])
            if info["tail_dbfs"] < -20.0:
                problems.append("does not end at full level (%.1f dBFS in the last 100 ms)"
                                % info["tail_dbfs"])
        if name == "crash.wav":
            # Played over a 4.2 s collapse, but must be spent by 2.5 s.
            if info["peak_time"] > 0.20:
                problems.append("impact is not at the start (peak at %.2f s)"
                                % info["peak_time"])
            if info["tail_dbfs"] > -40.0:
                problems.append("does not decay to silence (%.1f dBFS in the last 100 ms)"
                                % info["tail_dbfs"])
        print("  %-13s %8d %8.3f %9.4f %9.2f %9.2f %9.4f %9.4f %8.1f %8.1f %10d"
              % (name, info["frames"], info["seconds"], info["peak"],
                 info["peak_dbfs"], info["rms_dbfs"], info["first"],
                 info["last"], info["head_dbfs"], info["tail_dbfs"],
                 info["bytes"]))
        if problems:
            print("      FAIL: " + ", ".join(problems))
            ok = False
    print("")
    return ok


def main(argv):
    if "--verify" not in argv:
        OUT_DIR.mkdir(parents=True, exist_ok=True)
        builders = (
            ("footfall.wav", make_footfall),
            ("beam.wav", make_beam),
            ("horn.wav", make_horn),
            ("awaken.wav", make_awaken),
            ("crash.wav", make_crash),
        )
        for name, fn in builders:
            samples = fn()
            expected = int(round(SAMPLE_RATE * SECONDS[name]))
            if len(samples) != expected:
                raise SystemExit("%s: %d samples, expected %d" % (name, len(samples), expected))
            path = OUT_DIR / name
            write_wav(path, samples)
            print("wrote %s  (%d frames, %.3f s)" % (path.relative_to(ROOT), len(samples), len(samples) / SAMPLE_RATE))

    ok = verify()
    for name in SECONDS:
        path = OUT_DIR / name
        if path.exists():
            print("  sha256 %s  %s" % (inspect(path)["sha256"], name))
    print("")
    if not ok:
        print("audio check FAILED")
        return 1
    print("audio check passed - uploading these ids replaces the bundled fallbacks; "
          "the beam is the only kind with no fallback, so firing stays silent "
          "until uploaded (see docs/audio.md).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
