#!/usr/bin/env python3
"""Synthesise TRIPOD's three sound assets.

Roblox will not play a sound until the file behind it has been uploaded, so the
game is silent by design until the ids in Config.Audio are filled in. This script
builds the exact WAVs that get uploaded:

    assets/audio/footfall.wav   0.45 s   one planted leg: a low thump plus dirt
    assets/audio/beam.wav       1.50 s   heat-ray hum, seam-free when looped
    assets/audio/horn.wav       2.50 s   a new wave arriving: two low horn notes

All three are 44.1 kHz, 16-bit, mono. Standard library only (wave, struct, math,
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

SECONDS = {"footfall.wav": 0.45, "beam.wav": 1.50, "horn.wav": 2.50}
# Peaks are deliberately below full scale: the engine already applies
# Config.Audio.FootfallVolume / BeamVolume on top of these.
TARGET_PEAK_DBFS = {"footfall.wav": -1.0, "beam.wav": -3.0, "horn.wav": -2.0}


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
        "max_step": max((abs(ints[i + 1] - ints[i]) for i in range(len(ints) - 1)), default=0) / 32768.0,
        "seam_step": abs(ints[0] - ints[-1]) / 32768.0 if ints else 0.0,
    }


def verify():
    print("")
    print("read back from disk:")
    print("  %-13s %8s %8s %9s %9s %9s %9s %9s %10s"
          % ("file", "frames", "seconds", "peak", "peak dBFS", "rms dBFS", "first", "last", "bytes"))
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
        if info["peak"] >= 1.0 or info["peak_dbfs"] > -0.001:
            problems.append("clipped at 0 dBFS")
        if name == "beam.wav":
            # Loop check: both ends near zero, and the wrap-around step is no
            # bigger than the ordinary sample-to-sample movement inside the file.
            if max(abs(info["first"]), abs(info["last"])) > 0.005:
                problems.append("loop ends not near zero")
            if info["seam_step"] > 0.25 * info["max_step"]:
                problems.append("seam step looks discontinuous")
        print("  %-13s %8d %8.3f %9.4f %9.2f %9.2f %9.4f %9.4f %10d"
              % (name, info["frames"], info["seconds"], info["peak"],
                 info["peak_dbfs"], info["rms_dbfs"], info["first"],
                 info["last"], info["bytes"]))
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
    print("audio check passed - the game stays silent until these ids are uploaded "
          "and Config.Audio.Enabled is true (see docs/audio.md).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
