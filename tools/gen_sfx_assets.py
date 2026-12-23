#!/usr/bin/env python3
"""
Procedural Crisp 16-bit 22050Hz Mono .wav SFX Synthesizer & Verifier
for "Rob and thief" (Godot 4.6.1).

Pure Python 3.12 stdlib only (wave, struct, math, random, pathlib, argparse, sys).
Generates all 24 gameplay / combat / stealth / UI sound effects under assets/audio/sfx/.
"""

from __future__ import annotations

import argparse
import math
import random
import struct
import sys
import wave
from pathlib import Path
from typing import Callable, Dict, List, Tuple

SAMPLE_RATE = 22050
TWO_PI = 2.0 * math.pi


# =============================================================================
# 1. DSP Synthesis Primitives (Oscillators, Envelopes, Biquad/1-Pole Filters)
# =============================================================================

def clamp(x: float, lo: float = -1.0, hi: float = 1.0) -> float:
    return lo if x < lo else (hi if x > hi else x)


def soft_clip(x: float, drive: float = 1.4) -> float:
    return math.tanh(x * drive)


def env_ad(t: float, attack: float, decay: float, curve: float = 2.2) -> float:
    if t < 0.0:
        return 0.0
    if t < attack:
        return t / max(attack, 1e-5)
    rem = t - attack
    if rem >= decay:
        return 0.0
    return (1.0 - rem / max(decay, 1e-5)) ** curve


def env_exp(t: float, attack: float, tau: float) -> float:
    if t < 0.0:
        return 0.0
    if t < attack:
        return t / max(attack, 1e-5)
    return math.exp(-(t - attack) / max(tau, 1e-5))


def one_pole_lowpass(samples: List[float], cutoff_hz: float) -> List[float]:
    rc = 1.0 / (TWO_PI * max(cutoff_hz, 10.0))
    dt = 1.0 / SAMPLE_RATE
    alpha = dt / (rc + dt)
    out = [0.0] * len(samples)
    y = 0.0
    for i, x in enumerate(samples):
        y += alpha * (x - y)
        out[i] = y
    return out


def one_pole_highpass(samples: List[float], cutoff_hz: float) -> List[float]:
    lp = one_pole_lowpass(samples, cutoff_hz)
    return [x - l for x, l in zip(samples, lp)]


def biquad_bandpass(samples: List[float], center_hz: float, q: float = 2.5) -> List[float]:
    w0 = TWO_PI * clamp(center_hz, 30.0, SAMPLE_RATE * 0.46) / SAMPLE_RATE
    sin_w0 = math.sin(w0)
    cos_w0 = math.cos(w0)
    alpha = sin_w0 / (2.0 * max(q, 0.2))
    b0 = alpha
    b1 = 0.0
    b2 = -alpha
    a0 = 1.0 + alpha
    a1 = -2.0 * cos_w0
    a2 = 1.0 - alpha

    b0 /= a0
    b1 /= a0
    b2 /= a0
    a1 /= a0
    a2 /= a0

    out = [0.0] * len(samples)
    x1 = x2 = y1 = y2 = 0.0
    for i, x0 in enumerate(samples):
        y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1 = x1, x0
        y2, y1 = y1, y0
        out[i] = y0
    return out


def finalize_pcm(samples: List[float], target_peak: float = 0.88) -> bytes:
    """Remove DC offset, apply smooth micro-fades at ends, normalize peak, pack 16-bit PCM."""
    n = len(samples)
    if n == 0:
        raise ValueError("Empty sample buffer")
    mean = sum(samples) / n
    cleaned = [s - mean for s in samples]

    fade_in = min(48, n // 8)
    fade_out = min(180, n // 4)
    for i in range(fade_in):
        cleaned[i] *= i / max(fade_in, 1)
    for i in range(fade_out):
        cleaned[n - 1 - i] *= i / max(fade_out, 1)

    peak = max(abs(s) for s in cleaned)
    scale = (target_peak / peak) if peak > 1e-6 else 1.0
    buf = bytearray(n * 2)
    for i, s in enumerate(cleaned):
        iv = int(round(clamp(s * scale, -1.0, 1.0) * 32767.0))
        struct.pack_into("<h", buf, i * 2, iv)
    return bytes(buf)


def write_wav(path: Path, samples: List[float], target_peak: float = 0.88) -> int:
    path.parent.mkdir(parents=True, exist_ok=True)
    pcm = finalize_pcm(samples, target_peak=target_peak)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm)
    return path.stat().st_size


# =============================================================================
# 2. 24 Procedural Gameplay SFX Patches
# =============================================================================

def sfx_step_walk() -> List[float]:
    rng = random.Random(101)
    n = int(0.14 * SAMPLE_RATE)
    noise = one_pole_lowpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 360.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 95.0 - 42.0 * min(1.0, t / 0.09)
        phase += TWO_PI * freq / SAMPLE_RATE
        thump = math.sin(phase) * env_exp(t, 0.003, 0.028)
        scuff = noise[i] * env_ad(t - 0.008, 0.006, 0.085, 1.8)
        out[i] = 0.65 * thump + 0.55 * scuff
    return out


def sfx_step_sprint() -> List[float]:
    rng = random.Random(102)
    n = int(0.16 * SAMPLE_RATE)
    grit = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 720.0, q=1.4)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 145.0 * math.exp(-t * 16.0) + 48.0
        phase += TWO_PI * freq / SAMPLE_RATE
        punch = math.sin(phase) * env_exp(t, 0.002, 0.036)
        sole = grit[i] * env_exp(t, 0.002, 0.042)
        out[i] = soft_clip(0.85 * punch + 0.75 * sole, 1.5)
    return out


def sfx_lockpick_tick() -> List[float]:
    rng = random.Random(103)
    n = int(0.13 * SAMPLE_RATE)
    scrape = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 3400.0, q=4.0)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # Twin tumbler pin clicks
        c1 = math.sin(TWO_PI * 2480.0 * t + 1.5 * math.sin(TWO_PI * 3910.0 * t)) * env_exp(t, 0.001, 0.010)
        c2 = math.sin(TWO_PI * 3220.0 * t + 1.3 * math.sin(TWO_PI * 4850.0 * t)) * env_exp(t - 0.048, 0.001, 0.012)
        out[i] = 0.75 * c1 + 0.85 * c2 + 0.35 * scrape[i] * env_ad(t, 0.005, 0.09, 1.5)
    return out


def sfx_door_open() -> List[float]:
    rng = random.Random(104)
    n = int(0.38 * SAMPLE_RATE)
    noise = one_pole_lowpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 900.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        latch = (math.sin(TWO_PI * 980.0 * t) + noise[i]) * env_exp(t, 0.001, 0.014)
        creak_env = env_ad(t - 0.055, 0.04, 0.27, 1.4)
        freq = 215.0 + 85.0 * math.sin(TWO_PI * 3.2 * t) + 18.0 * math.sin(TWO_PI * 29.0 * t)
        phase += TWO_PI * freq / SAMPLE_RATE
        creak = (0.65 * math.sin(phase) + 0.35 * math.sin(2.0 * phase)) * creak_env
        out[i] = 0.85 * latch + 0.55 * creak
    return out


def sfx_door_smash() -> List[float]:
    rng = random.Random(105)
    n = int(0.55 * SAMPLE_RATE)
    raw_noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    wood_crack = biquad_bandpass(raw_noise, 1150.0, q=1.1)
    low_boom = one_pole_lowpass(raw_noise, 240.0)
    out = [0.0] * n
    phase = 0.0
    splinter_times = (0.0, 0.038, 0.082, 0.145, 0.215)
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 125.0 * math.exp(-t * 11.0) + 36.0
        phase += TWO_PI * freq / SAMPLE_RATE
        sub = math.sin(phase) * env_exp(t, 0.002, 0.095)
        cracks = sum(env_exp(t - st, 0.001, 0.026) for st in splinter_times) * wood_crack[i]
        body = low_boom[i] * env_exp(t, 0.004, 0.14)
        out[i] = soft_clip(1.1 * sub + 0.95 * cracks + 0.8 * body, 1.8)
    return out


def sfx_glass_cut() -> List[float]:
    rng = random.Random(106)
    n = int(0.42 * SAMPLE_RATE)
    hiss = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 4300.0, q=5.5)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        score_env = env_ad(t, 0.035, 0.31, 1.2)
        freq = 2980.0 + 160.0 * math.sin(TWO_PI * 13.0 * t)
        phase += TWO_PI * freq / SAMPLE_RATE
        squeak = math.sin(phase) * 0.32 * score_env
        pop = math.sin(TWO_PI * 460.0 * (t - 0.34)) * env_exp(t - 0.34, 0.001, 0.018)
        out[i] = 0.9 * hiss[i] * score_env + squeak + 0.65 * pop
    return out


def sfx_glass_break() -> List[float]:
    rng = random.Random(107)
    n = int(0.62 * SAMPLE_RATE)
    hp_noise = one_pole_highpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 2200.0)
    shards: List[Tuple[float, float, float, float]] = []
    for k in range(18):
        onset = 0.003 * k + rng.uniform(0.0, 0.18)
        f1 = rng.uniform(1950.0, 6600.0)
        f2 = f1 * rng.uniform(1.31, 1.73)
        tau = rng.uniform(0.025, 0.075)
        shards.append((onset, f1, f2, tau))
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        burst = hp_noise[i] * env_exp(t, 0.001, 0.085)
        tinkle = 0.0
        for onset, f1, f2, tau in shards:
            if t >= onset:
                dt = t - onset
                e = math.exp(-dt / tau)
                if e > 0.003:
                    tinkle += (math.sin(TWO_PI * f1 * dt) + 0.6 * math.sin(TWO_PI * f2 * dt)) * e
        out[i] = soft_clip(0.95 * burst + 0.22 * tinkle, 1.5)
    return out


def sfx_melee_swing() -> List[float]:
    rng = random.Random(108)
    n = int(0.22 * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    mid = biquad_bandpass(raw, 620.0, q=1.5)
    hi = biquad_bandpass(raw, 1350.0, q=2.0)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        u = t / 0.22
        bell = math.sin(math.pi * clamp(u, 0.0, 1.0)) ** 1.6
        mix = (1.0 - u) * hi[i] + u * mid[i]
        air_sub = math.sin(TWO_PI * (190.0 - 90.0 * u) * t) * 0.25 * bell
        out[i] = (mix + air_sub) * bell
    return out


def sfx_hit_ko_thud() -> List[float]:
    rng = random.Random(109)
    n = int(0.28 * SAMPLE_RATE)
    slap = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 950.0, q=1.4)
    out = [0.0] * n
    p1 = p2 = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        f1 = 195.0 * math.exp(-t * 22.0) + 50.0
        f2 = 430.0 * math.exp(-t * 14.0) + 190.0
        p1 += TWO_PI * f1 / SAMPLE_RATE
        p2 += TWO_PI * f2 / SAMPLE_RATE
        meat = math.sin(p1) * env_exp(t, 0.001, 0.055)
        bonk = math.sin(p2) * env_exp(t, 0.002, 0.038) * 0.48
        crack = slap[i] * env_exp(t, 0.001, 0.022)
        out[i] = soft_clip(1.0 * meat + bonk + 0.85 * crack, 1.7)
    return out


def sfx_hit_blade() -> List[float]:
    rng = random.Random(110)
    n = int(0.25 * SAMPLE_RATE)
    hiss = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 2900.0, q=2.2)
    out = [0.0] * n
    p_low = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        p_low += TWO_PI * (160.0 * math.exp(-t * 20.0) + 55.0) / SAMPLE_RATE
        thud = math.sin(p_low) * env_exp(t, 0.001, 0.040)
        steel = (
            math.sin(TWO_PI * 2120.0 * t) + 0.5 * math.sin(TWO_PI * 3390.0 * t)
        ) * env_exp(t, 0.001, 0.055)
        slash = hiss[i] * env_exp(t, 0.001, 0.035)
        out[i] = soft_clip(0.75 * thud + 0.55 * steel + 0.90 * slash, 1.6)
    return out


def sfx_shot_silenced() -> List[float]:
    rng = random.Random(111)
    n = int(0.20 * SAMPLE_RATE)
    puff = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 1500.0, q=1.6)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 540.0 * math.exp(-t * 36.0) + 95.0
        phase += TWO_PI * freq / SAMPLE_RATE
        pew = math.sin(phase) * env_exp(t, 0.001, 0.026)
        gas = puff[i] * env_exp(t, 0.001, 0.024)
        slide_clack = math.sin(TWO_PI * 1950.0 * (t - 0.036)) * env_exp(t - 0.036, 0.001, 0.009)
        out[i] = soft_clip(0.95 * pew + 0.75 * gas + 0.45 * slide_clack, 1.5)
    return out


def sfx_shot_ak47() -> List[float]:
    rng = random.Random(112)
    n = int(0.38 * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    crack = biquad_bandpass(raw, 1750.0, q=1.0)
    tail = one_pole_lowpass(raw, 680.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 210.0 * math.exp(-t * 25.0) + 46.0
        phase += TWO_PI * freq / SAMPLE_RATE
        chest = math.sin(phase) * env_exp(t, 0.001, 0.048)
        snap = crack[i] * env_exp(t, 0.0005, 0.032)
        echo = tail[i] * env_exp(t, 0.004, 0.115)
        bolt = math.sin(TWO_PI * 2350.0 * (t - 0.055)) * env_exp(t - 0.055, 0.001, 0.012)
        out[i] = soft_clip(1.35 * chest + 1.25 * snap + 0.75 * echo + 0.25 * bolt, 2.1)
    return out


def sfx_shot_barrett() -> List[float]:
    rng = random.Random(113)
    n = int(0.85 * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    blast = one_pole_lowpass(raw, 950.0)
    rumble = one_pole_lowpass(raw, 210.0)
    crack = biquad_bandpass(raw, 2100.0, q=1.2)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 135.0 * math.exp(-t * 12.0) + 29.0
        phase += TWO_PI * freq / SAMPLE_RATE
        cannon_sub = math.sin(phase) * env_exp(t, 0.001, 0.18)
        muzzle = blast[i] * env_exp(t, 0.001, 0.095)
        supersonic = crack[i] * env_exp(t, 0.0005, 0.038)
        thunder = rumble[i] * env_exp(t - 0.03, 0.02, 0.28)
        ring = math.sin(TWO_PI * 785.0 * t) * env_exp(t, 0.005, 0.14) * 0.18
        out[i] = soft_clip(1.5 * cannon_sub + 1.2 * muzzle + 1.1 * supersonic + 0.95 * thunder + ring, 2.4)
    return out


def sfx_reload_click() -> List[float]:
    rng = random.Random(114)
    n = int(0.44 * SAMPLE_RATE)
    scrape = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 1850.0, q=2.2)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # 1) Mag release at 0.02s, 2) Mag seat lock at 0.18s, 3) Slide rack at 0.31s
        m_out = (math.sin(TWO_PI * 620.0 * (t - 0.02)) + scrape[i]) * env_exp(t - 0.02, 0.001, 0.022)
        m_in = (math.sin(TWO_PI * 940.0 * (t - 0.18)) + 0.8 * math.sin(TWO_PI * 1880.0 * (t - 0.18))) * env_exp(
            t - 0.18, 0.001, 0.020
        )
        rack1 = scrape[i] * env_ad(t - 0.29, 0.012, 0.055, 1.4)
        rack2 = (math.sin(TWO_PI * 1420.0 * (t - 0.345)) + scrape[i]) * env_exp(t - 0.345, 0.001, 0.024)
        out[i] = soft_clip(0.75 * m_out + 0.95 * m_in + 0.7 * rack1 + 0.95 * rack2, 1.6)
    return out


def sfx_item_pickup() -> List[float]:
    rng = random.Random(115)
    n = int(0.18 * SAMPLE_RATE)
    rustle = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 1400.0, q=1.8)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        n1 = math.sin(TWO_PI * 587.33 * t) * env_exp(t, 0.002, 0.036)
        n2 = (math.sin(TWO_PI * 880.0 * (t - 0.055)) + 0.35 * math.sin(TWO_PI * 1760.0 * (t - 0.055))) * env_exp(
            t - 0.055, 0.002, 0.048
        )
        grab = rustle[i] * env_exp(t, 0.002, 0.028)
        out[i] = 0.75 * n1 + 0.85 * n2 + 0.40 * grab
    return out


def sfx_heavy_thud() -> List[float]:
    rng = random.Random(116)
    n = int(0.42 * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    low = one_pole_lowpass(raw, 220.0)
    clank = biquad_bandpass(raw, 520.0, q=3.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 92.0 * math.exp(-t * 14.0) + 31.0
        phase += TWO_PI * freq / SAMPLE_RATE
        impact1 = math.sin(phase) * env_exp(t, 0.002, 0.085)
        bounce2 = math.sin(TWO_PI * 54.0 * (t - 0.14)) * env_exp(t - 0.14, 0.002, 0.045) * 0.45
        metal = (clank[i] + 0.4 * math.sin(TWO_PI * 365.0 * t)) * env_exp(t, 0.001, 0.055)
        out[i] = soft_clip(1.2 * impact1 + bounce2 + 0.65 * low[i] * env_exp(t, 0.003, 0.09) + 0.5 * metal, 1.8)
    return out


def sfx_cash_lever() -> List[float]:
    rng = random.Random(117)
    n = int(0.72 * SAMPLE_RATE)
    noise = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 2600.0, q=2.5)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # Heavy mechanical lever clunk at 0.02s -> Cash register CHA-CHING bell at 0.16s!
        clunk = (math.sin(TWO_PI * 165.0 * t) + 0.6 * math.sin(TWO_PI * 390.0 * t)) * env_exp(t - 0.01, 0.002, 0.045)
        ching_t = t - 0.16
        bell = (
            0.70 * math.sin(TWO_PI * 1318.5 * ching_t)
            + 0.55 * math.sin(TWO_PI * 2637.0 * ching_t)
            + 0.35 * math.sin(TWO_PI * 3951.1 * ching_t)
        ) * env_exp(ching_t, 0.001, 0.21)
        coins = noise[i] * (
            0.5 * env_exp(t - 0.16, 0.002, 0.04)
            + 0.4 * env_exp(t - 0.23, 0.002, 0.04)
            + 0.3 * env_exp(t - 0.30, 0.002, 0.05)
        )
        out[i] = soft_clip(0.85 * clunk + 0.95 * bell + 0.55 * coins, 1.5)
    return out


def sfx_police_siren() -> List[float]:
    n = int(1.10 * SAMPLE_RATE)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Urgent dual-cycle yelp/wail sweep between 660 Hz and 1260 Hz
        lfo = 0.5 - 0.5 * math.cos(TWO_PI * 1.82 * t)
        freq = 660.0 + 600.0 * lfo
        phase += TWO_PI * freq / SAMPLE_RATE
        tone = 0.72 * math.sin(phase) + 0.22 * math.sin(2.0 * phase) + 0.08 * math.sin(3.0 * phase)
        env = min(1.0, t / 0.04) * min(1.0, (1.10 - t) / 0.06)
        out[i] = soft_clip(tone * env, 1.3)
    return out


def sfx_taser_zap() -> List[float]:
    rng = random.Random(119)
    n = int(0.38 * SAMPLE_RATE)
    spark = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 3100.0, q=2.8)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # 52 Hz high-voltage arc pulse train
        cyc = (t * 52.0) % 1.0
        pulse = math.exp(-cyc * 7.5)
        buzz = 1.0 if math.sin(TWO_PI * 104.0 * t) >= 0.0 else -1.0
        arc = (0.65 * spark[i] + 0.35 * buzz * math.sin(TWO_PI * 2450.0 * t)) * pulse
        env = min(1.0, t / 0.01) * min(1.0, (0.38 - t) / 0.04)
        out[i] = soft_clip(arc * env, 1.8)
    return out


def sfx_cuff_ratchet() -> List[float]:
    rng = random.Random(120)
    n = int(0.36 * SAMPLE_RATE)
    metal_noise = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 3600.0, q=4.5)
    teeth = (0.01, 0.048, 0.084, 0.118, 0.150, 0.182, 0.245)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        s = 0.0
        for idx, tt in enumerate(teeth):
            if t >= tt:
                dt = t - tt
                f = 2750.0 + 140.0 * idx
                tau = 0.018 if idx == len(teeth) - 1 else 0.009
                s += (math.sin(TWO_PI * f * dt) + 0.7 * metal_noise[i]) * math.exp(-dt / tau)
        out[i] = soft_clip(s * 0.7, 1.6)
    return out


def sfx_car_engine() -> List[float]:
    rng = random.Random(121)
    n = int(0.90 * SAMPLE_RATE)
    chug = one_pole_lowpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 320.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        if t < 0.20:
            # Starter cranking -> ignition flare!
            rpm_hz = 38.0 + 18.0 * math.sin(TWO_PI * 9.0 * t)
        elif t < 0.45:
            u = (t - 0.20) / 0.25
            rpm_hz = 55.0 + 58.0 * math.sin(math.pi * u)
        else:
            rpm_hz = 68.0 + 3.0 * math.sin(TWO_PI * 6.5 * t)
        phase += TWO_PI * rpm_hz / SAMPLE_RATE
        # Rich 4-stroke harmonic purr
        cyl = (
            0.60 * math.sin(phase)
            + 0.38 * math.sin(2.0 * phase)
            + 0.22 * math.sin(3.0 * phase)
            + 0.12 * math.sin(4.0 * phase)
        )
        am = 0.78 + 0.22 * math.sin(2.0 * phase)
        env = min(1.0, t / 0.03) * min(1.0, (0.90 - t) / 0.08)
        out[i] = soft_clip((cyl * am + 0.35 * chug[i]) * env, 1.5)
    return out


def sfx_ui_click() -> List[float]:
    n = int(0.07 * SAMPLE_RATE)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 1280.0 * math.exp(-t * 32.0) + 520.0
        phase += TWO_PI * freq / SAMPLE_RATE
        out[i] = math.sin(phase) * env_exp(t, 0.001, 0.015)
    return out


def sfx_player_hurt() -> List[float]:
    rng = random.Random(123)
    n = int(0.26 * SAMPLE_RATE)
    crunch = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 820.0, q=1.5)
    out = [0.0] * n
    p_hit = p_vox = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        p_hit += TWO_PI * (165.0 * math.exp(-t * 18.0) + 48.0) / SAMPLE_RATE
        p_vox += TWO_PI * (290.0 - 115.0 * min(1.0, t / 0.22)) / SAMPLE_RATE
        hit = math.sin(p_hit) * env_exp(t, 0.001, 0.055)
        grunt = (0.65 * math.sin(p_vox) + 0.35 * math.sin(2.0 * p_vox)) * env_ad(t - 0.01, 0.015, 0.19, 1.6)
        out[i] = soft_clip(0.95 * hit + 0.55 * grunt + 0.70 * crunch[i] * env_exp(t, 0.001, 0.04), 1.7)
    return out


def sfx_ping_mark() -> List[float]:
    n = int(0.34 * SAMPLE_RATE)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # Crisp high-tech sonar/hacker ping: G6 (1567.98 Hz) -> C7 (2093.00 Hz)
        p1 = (math.sin(TWO_PI * 1567.98 * t) + 0.30 * math.sin(TWO_PI * 3135.96 * t)) * env_exp(t, 0.002, 0.045)
        p2 = (math.sin(TWO_PI * 2093.00 * (t - 0.055)) + 0.25 * math.sin(TWO_PI * 4186.01 * (t - 0.055))) * env_exp(
            t - 0.055, 0.002, 0.085
        )
        out[i] = 0.75 * p1 + 0.90 * p2
    return out


def sfx_bullet_whiz() -> List[float]:
    """Supersonic bullet snap + fast Doppler flyby whistle."""
    rng = random.Random(125)
    n = int(0.22 * SAMPLE_RATE)
    air = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 2200.0, q=1.8)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        u = t / 0.22
        bell = math.sin(math.pi * clamp(u, 0.0, 1.0)) ** 1.8
        # Fast Doppler sweep 2650 Hz -> 520 Hz
        freq = 2650.0 * math.exp(-u * 1.65)
        phase += TWO_PI * freq / SAMPLE_RATE
        snap = air[i] * env_exp(t - 0.04, 0.001, 0.018)
        whiz = (0.7 * math.sin(phase) + 0.55 * air[i]) * bell
        out[i] = soft_clip(0.95 * whiz + 0.85 * snap, 1.6)
    return out


def sfx_heartbeat_low_hp() -> List[float]:
    """Deep visceral LUB-DUB chest pulse for low-HP state."""
    rng = random.Random(126)
    n = int(0.68 * SAMPLE_RATE)
    thump_noise = one_pole_lowpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 140.0)
    out = [0.0] * n
    p1 = p2 = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # LUB at 0.03s (64 -> 38 Hz), DUB at 0.23s (76 -> 42 Hz)
        f1 = 68.0 * math.exp(-max(0.0, t - 0.03) * 14.0) + 36.0
        f2 = 78.0 * math.exp(-max(0.0, t - 0.23) * 16.0) + 40.0
        p1 += TWO_PI * f1 / SAMPLE_RATE
        p2 += TWO_PI * f2 / SAMPLE_RATE
        lub = (math.sin(p1) + 0.35 * math.sin(2.0 * p1) + 0.3 * thump_noise[i]) * env_ad(t - 0.02, 0.015, 0.14, 2.0)
        dub = (math.sin(p2) + 0.30 * math.sin(2.0 * p2) + 0.25 * thump_noise[i]) * env_ad(t - 0.22, 0.012, 0.12, 2.2)
        out[i] = soft_clip(1.10 * lub + 0.90 * dub, 1.6)
    return out


def sfx_hitmarker_tick() -> List[float]:
    """Ultra-crisp FPS hitmarker confirmation tick."""
    rng = random.Random(127)
    n = int(0.075 * SAMPLE_RATE)
    snap = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 2400.0, q=2.5)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 1850.0 * math.exp(-t * 48.0) + 380.0
        phase += TWO_PI * freq / SAMPLE_RATE
        out[i] = soft_clip((0.75 * math.sin(phase) + 0.85 * snap[i]) * env_exp(t, 0.0008, 0.014), 1.7)
    return out


def sfx_headshot_ding() -> List[float]:
    """Satisfying metallic helmet CRACK-DING! for lethal headshots / KOs."""
    rng = random.Random(128)
    n = int(0.32 * SAMPLE_RATE)
    crunch = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 1900.0, q=2.0)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        impact = crunch[i] * env_exp(t, 0.001, 0.020)
        bell = (
            0.70 * math.sin(TWO_PI * 2349.32 * t)
            + 0.48 * math.sin(TWO_PI * 3520.00 * t)
            + 0.25 * math.sin(TWO_PI * 4978.03 * t)
        ) * env_exp(t - 0.006, 0.001, 0.085)
        out[i] = soft_clip(0.90 * impact + 0.95 * bell, 1.6)
    return out


def sfx_armor_deflect() -> List[float]:
    """Metallic ricochet CLANG-pwing! when SWAT riot helmet / armor blocks hit."""
    rng = random.Random(129)
    n = int(0.25 * SAMPLE_RATE)
    spark = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 3200.0, q=3.2)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Upward ricochet pitch bend 1380 -> 2180 Hz
        freq = 1380.0 + 800.0 * min(1.0, t / 0.16)
        phase += TWO_PI * freq / SAMPLE_RATE
        clang = (math.sin(phase) + 0.6 * math.sin(1.62 * phase)) * env_exp(t, 0.001, 0.065)
        clack = spark[i] * env_exp(t, 0.001, 0.022)
        out[i] = soft_clip(0.85 * clang + 0.80 * clack, 1.7)
    return out


def sfx_pocket_stash() -> List[float]:
    """Tactile canvas pouch / zipper rustle when stashing held loot with [B]."""
    rng = random.Random(130)
    n = int(0.20 * SAMPLE_RATE)
    cloth = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 1150.0, q=1.4)
    zip_hiss = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 3400.0, q=3.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        phase += TWO_PI * (240.0 + 180.0 * (t / 0.20)) / SAMPLE_RATE
        pat = math.sin(phase) * env_exp(t - 0.08, 0.003, 0.032) * 0.45
        swish = cloth[i] * env_ad(t, 0.02, 0.14, 1.4) + 0.55 * zip_hiss[i] * env_ad(t - 0.03, 0.015, 0.10, 1.6)
        out[i] = soft_clip(swish + pat, 1.5)
    return out


# =============================================================================
# 3. Wave 5 Deep Simulation, Minigame, Gadget & Night Summary SFX (14 Patches)
# =============================================================================

def sfx_drawer_slide() -> List[float]:
    """Smooth wooden drawer runner glide + brass pull clink & soft end stop."""
    rng = random.Random(201)
    n = int(0.34 * SAMPLE_RATE)
    wood_rub = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 580.0, q=1.6)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        pull_clink = math.sin(TWO_PI * 2180.0 * t) * env_exp(t, 0.001, 0.012) * 0.45
        glide = wood_rub[i] * env_ad(t - 0.015, 0.04, 0.24, 1.3)
        stop_thock = math.sin(TWO_PI * (155.0 - 50.0 * min(1.0, max(0.0, t - 0.24) / 0.08)) * t) * env_exp(
            t - 0.24, 0.002, 0.028
        )
        out[i] = soft_clip(pull_clink + 0.85 * glide + 0.75 * stop_thock, 1.5)
    return out


def sfx_safe_dial_tick() -> List[float]:
    """Precision rotary combination safe brass detent tick."""
    rng = random.Random(202)
    n = int(0.068 * SAMPLE_RATE)
    click = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 3200.0, q=3.5)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        detent = (math.sin(TWO_PI * 2950.0 * t) + 0.55 * math.sin(TWO_PI * 920.0 * t)) * env_exp(t, 0.0006, 0.009)
        out[i] = soft_clip(0.85 * detent + 0.75 * click[i] * env_exp(t, 0.0005, 0.007), 1.6)
    return out


def sfx_safe_unlock_clunk() -> List[float]:
    """Heavy steel vault 3-bolt retraction clunk."""
    rng = random.Random(203)
    n = int(0.48 * SAMPLE_RATE)
    metal = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 1350.0, q=2.2)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        c1 = (math.sin(TWO_PI * 240.0 * t) + 0.7 * metal[i]) * env_exp(t - 0.01, 0.001, 0.036)
        c2 = (math.sin(TWO_PI * 340.0 * (t - 0.14)) + 0.8 * metal[i]) * env_exp(t - 0.14, 0.001, 0.042)
        c3 = (
            math.sin(TWO_PI * 165.0 * (t - 0.28))
            + 0.5 * math.sin(TWO_PI * 780.0 * (t - 0.28))
            + 0.6 * metal[i]
        ) * env_exp(t - 0.28, 0.002, 0.065)
        out[i] = soft_clip(0.85 * c1 + 0.90 * c2 + 1.05 * c3, 1.7)
    return out


def sfx_wire_spark() -> List[float]:
    """Car hotwire copper spark snap & electric sizzle."""
    rng = random.Random(204)
    n = int(0.22 * SAMPLE_RATE)
    sizzle = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 3800.0, q=2.4)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        pop1 = (sizzle[i] + 0.5 * math.sin(TWO_PI * 1850.0 * t)) * env_exp(t, 0.0005, 0.025)
        pop2 = (sizzle[i] + 0.4 * math.sin(TWO_PI * 120.0 * t)) * env_exp(t - 0.065, 0.001, 0.048)
        out[i] = soft_clip(1.0 * pop1 + 0.85 * pop2, 1.8)
    return out


def sfx_pos_beep() -> List[float]:
    """Crisp BLACKBOX POS keypad / transaction approved chirp."""
    n = int(0.13 * SAMPLE_RATE)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        b1 = math.sin(TWO_PI * 1760.0 * t) * env_exp(t, 0.001, 0.026)
        b2 = math.sin(TWO_PI * 2349.32 * (t - 0.045)) * env_exp(t - 0.045, 0.001, 0.036)
        out[i] = 0.75 * b1 + 0.90 * b2
    return out


def sfx_pos_denied() -> List[float]:
    """POS terminal overcharge / card locked double error buzz."""
    n = int(0.32 * SAMPLE_RATE)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        tone = (
            0.65 * math.sin(TWO_PI * 185.0 * t)
            + 0.35 * math.sin(TWO_PI * 370.0 * t)
            + 0.22 * math.sin(TWO_PI * 555.0 * t)
        )
        gate = env_ad(t, 0.008, 0.11, 1.2) + env_ad(t - 0.15, 0.008, 0.14, 1.2)
        out[i] = soft_clip(tone * gate, 1.8)
    return out


def sfx_light_switch_click() -> List[float]:
    """Snappy wall rocker switch click."""
    rng = random.Random(207)
    n = int(0.08 * SAMPLE_RATE)
    snap = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 2500.0, q=3.0)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        click = (math.sin(TWO_PI * 2150.0 * t) + 0.8 * snap[i]) * env_exp(t, 0.0005, 0.010)
        housing = math.sin(TWO_PI * 420.0 * t) * env_exp(t, 0.001, 0.016) * 0.45
        out[i] = soft_clip(click + housing, 1.6)
    return out


def sfx_breaker_thunk() -> List[float]:
    """Industrial master breaker lever throw + power-down transformer drop."""
    rng = random.Random(208)
    n = int(0.38 * SAMPLE_RATE)
    clank = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 980.0, q=1.8)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        lever = (math.sin(TWO_PI * 145.0 * t) + clank[i]) * env_exp(t, 0.001, 0.042)
        freq = 190.0 * math.exp(-max(0.0, t - 0.03) * 6.5) + 34.0
        phase += TWO_PI * freq / SAMPLE_RATE
        power_down = (0.7 * math.sin(phase) + 0.3 * math.sin(2.0 * phase)) * env_ad(t - 0.03, 0.02, 0.31, 1.5)
        out[i] = soft_clip(1.05 * lever + 0.65 * power_down, 1.7)
    return out


def sfx_gas_hiss() -> List[float]:
    """Pressurized sleep-gas canister valve crack + sustained HVAC gas jet hiss."""
    rng = random.Random(209)
    n = int(0.85 * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    jet_hi = biquad_bandpass(raw, 3400.0, q=1.6)
    jet_mid = biquad_bandpass(raw, 1450.0, q=1.2)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        valve = math.sin(TWO_PI * 1680.0 * t) * env_exp(t, 0.001, 0.018) * 0.6
        env = env_ad(t - 0.01, 0.05, 0.78, 1.15)
        flutter = 0.84 + 0.16 * math.sin(TWO_PI * 11.0 * t)
        out[i] = soft_clip(valve + (0.75 * jet_hi[i] + 0.45 * jet_mid[i]) * env * flutter, 1.5)
    return out


def sfx_camera_beep() -> List[float]:
    """Security camera / alarm keypad warning chirp."""
    n = int(0.14 * SAMPLE_RATE)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        env = env_ad(t, 0.004, 0.11, 1.6)
        tone = 0.80 * math.sin(TWO_PI * 2489.02 * t) + 0.25 * math.sin(TWO_PI * 4978.03 * t)
        out[i] = tone * env
    return out


def sfx_cash_rain() -> List[float]:
    """Crisp fluttering paper bills + coin cascade for SellZoneLever3D payout fountain."""
    rng = random.Random(211)
    n = int(0.78 * SAMPLE_RATE)
    paper = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 2300.0, q=1.7)
    flutters = [0.02 + 0.052 * k for k in range(12)]
    chimes = [(0.06 + 0.085 * k, 1567.98 + 260.0 * (k % 4)) for k in range(7)]
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        rustle = sum(env_exp(t - ft, 0.003, 0.026) for ft in flutters) * paper[i]
        sparkle = 0.0
        for ct, cf in chimes:
            if t >= ct:
                dt = t - ct
                sparkle += (math.sin(TWO_PI * cf * dt) + 0.4 * math.sin(TWO_PI * cf * 2.0 * dt)) * math.exp(-dt / 0.055)
        out[i] = soft_clip(0.65 * rustle + 0.32 * sparkle, 1.5)
    return out


def sfx_summary_stamp() -> List[float]:
    """Authoritative ink-stamp THWACK-BOOM for Night Summary S/A/B/C rank seal."""
    rng = random.Random(212)
    n = int(0.38 * SAMPLE_RATE)
    slap = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 1250.0, q=1.4)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 165.0 * math.exp(-t * 18.0) + 40.0
        phase += TWO_PI * freq / SAMPLE_RATE
        thud = math.sin(phase) * env_exp(t, 0.001, 0.075)
        paper_slap = slap[i] * env_exp(t, 0.001, 0.028)
        brass = math.sin(TWO_PI * 523.25 * t) * env_exp(t, 0.002, 0.09) * 0.25
        out[i] = soft_clip(1.25 * thud + 0.95 * paper_slap + brass, 1.8)
    return out


def sfx_blowtorch_loop() -> List[float]:
    """Roaring blue-flame butane blowtorch loop."""
    rng = random.Random(213)
    n = int(0.75 * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    roar = biquad_bandpass(raw, 480.0, q=1.1)
    hiss = biquad_bandpass(raw, 2900.0, q=1.5)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        env = min(1.0, t / 0.04) * min(1.0, (0.75 - t) / 0.05)
        mod = 0.85 + 0.15 * math.sin(TWO_PI * 19.0 * t)
        out[i] = soft_clip((0.85 * roar[i] + 0.65 * hiss[i]) * mod * env, 1.5)
    return out


def sfx_electronics_dent() -> List[float]:
    """Fragile TV/microwave/crypto casing crunch + piezo spark on hard impact."""
    rng = random.Random(214)
    n = int(0.30 * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    crunch = biquad_bandpass(raw, 1650.0, q=1.6)
    glass = one_pole_highpass(raw, 2800.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        phase += TWO_PI * (150.0 * math.exp(-t * 20.0) + 52.0) / SAMPLE_RATE
        body = math.sin(phase) * env_exp(t, 0.001, 0.048)
        crack = crunch[i] * env_exp(t, 0.001, 0.036) + 0.55 * glass[i] * env_exp(t - 0.015, 0.001, 0.030)
        zap = math.sin(TWO_PI * 2650.0 * (t - 0.04)) * env_exp(t - 0.04, 0.001, 0.022) * 0.45
        out[i] = soft_clip(0.90 * body + 0.95 * crack + zap, 1.7)
    return out


# =============================================================================
# 4. Championship Round 1 SFX: Workbench Repair, Arcade, Smoke & Decoy (5 Patches)
# =============================================================================

def sfx_wrench_repair() -> List[float]:
    """Ratchet wrench clicks + quick solder sizzle + bright restored chime."""
    rng = random.Random(301)
    n = int(0.44 * SAMPLE_RATE)
    metal = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 3100.0, q=3.2)
    out = [0.0] * n
    clicks = (0.01, 0.055, 0.10, 0.145, 0.20, 0.25)
    for i in range(n):
        t = i / SAMPLE_RATE
        ratchet = 0.0
        for idx, ct in enumerate(clicks):
            if t >= ct:
                dt = t - ct
                f = 2200.0 + 180.0 * idx
                ratchet += (math.sin(TWO_PI * f * dt) + 0.75 * metal[i]) * math.exp(-dt / 0.011)
        chime = (
            0.65 * math.sin(TWO_PI * 1046.50 * (t - 0.29))
            + 0.45 * math.sin(TWO_PI * 1567.98 * (t - 0.29))
        ) * env_exp(t - 0.29, 0.002, 0.085)
        out[i] = soft_clip(0.70 * ratchet + 0.95 * chime, 1.6)
    return out


def sfx_arcade_jingle() -> List[float]:
    """Retro 8-bit/16-bit arcade voucher coin-in + winning perk arpeggio."""
    n = int(0.68 * SAMPLE_RATE)
    notes = [
        (0.02, 0.09, 523.25),   # C5
        (0.11, 0.09, 659.25),   # E5
        (0.20, 0.09, 783.99),   # G5
        (0.29, 0.09, 987.77),   # B5
        (0.38, 0.26, 1046.50),  # C6
    ]
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        s = 0.0
        for t0, dur, freq in notes:
            if t0 <= t <= t0 + dur + 0.06:
                dt = t - t0
                # Chiptune pulse + octave triangle shimmer
                sq = 1.0 if math.sin(TWO_PI * freq * dt) >= 0.0 else -1.0
                sub = math.sin(TWO_PI * (freq * 0.5) * dt)
                shimmer = math.sin(TWO_PI * (freq * 2.0) * dt)
                e = env_ad(dt, 0.004, dur + 0.04, 1.5)
                s += (0.45 * sq + 0.40 * sub + 0.25 * shimmer) * e
        out[i] = soft_clip(s, 1.35)
    return out


def sfx_smoke_chirp() -> List[float]:
    """Sharp 3180 Hz piezo ceiling smoke/gas detector warning double-chirp."""
    n = int(0.24 * SAMPLE_RATE)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        e1 = env_ad(t - 0.01, 0.003, 0.075, 1.2)
        e2 = env_ad(t - 0.11, 0.003, 0.095, 1.2)
        carrier = 0.80 * math.sin(TWO_PI * 3180.0 * t) + 0.25 * math.sin(TWO_PI * 6360.0 * t)
        out[i] = soft_clip(carrier * (e1 + e2), 1.5)
    return out


def sfx_decoy_ring() -> List[float]:
    """Frantic mechanical twin-bell brass wind-up alarm clock clatter."""
    rng = random.Random(304)
    n = int(0.58 * SAMPLE_RATE)
    clatter = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 2800.0, q=3.0)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # 26 Hz mechanical striker hammer hitting twin inharmonic brass bells
        strike_cyc = (t * 26.0) % 1.0
        hammer = math.exp(-strike_cyc * 5.2)
        bells = (
            0.62 * math.sin(TWO_PI * 1845.0 * t)
            + 0.54 * math.sin(TWO_PI * 2490.0 * t)
            + 0.32 * math.sin(TWO_PI * 3710.0 * t)
            + 0.35 * clatter[i]
        )
        env = min(1.0, t / 0.015) * min(1.0, (0.58 - t) / 0.05)
        out[i] = soft_clip(bells * hammer * env, 1.65)
    return out


def sfx_glass_score_trace() -> List[float]:
    """Crystalline diamond-wheel scoring trace for tactile glass-cut minigame."""
    rng = random.Random(305)
    n = int(0.36 * SAMPLE_RATE)
    grit = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 4550.0, q=5.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        env = env_ad(t, 0.025, 0.31, 1.15)
        freq = 3350.0 + 280.0 * (t / 0.36) + 85.0 * math.sin(TWO_PI * 17.0 * t)
        phase += TWO_PI * freq / SAMPLE_RATE
        sing = (0.42 * math.sin(phase) + 0.88 * grit[i]) * env
        snap = math.sin(TWO_PI * 1450.0 * (t - 0.30)) * env_exp(t - 0.30, 0.001, 0.016) * 0.55
        out[i] = soft_clip(sing + snap, 1.5)
    return out


# =============================================================================
# 5. Wave C1 Guard Dog, Sleep Meat Bait & Laser Security Tripwire SFX (4 Patches)
# =============================================================================

def sfx_dog_growl() -> List[float]:
    """Low guttural Doberman throat snarl warning when sniffing a player hiding in a bush."""
    rng = random.Random(401)
    dur = 0.54
    n = int(dur * SAMPLE_RATE)
    raw_noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    throat_lo = biquad_bandpass(raw_noise, 360.0, q=2.2)
    snarl_hi = biquad_bandpass(raw_noise, 980.0, q=2.6)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Guttural vocal-fold pitch contour 78 -> 94 -> 72 Hz with 29 Hz uvular trill
        f0 = 76.0 + 18.0 * math.sin(math.pi * (t / dur)) + 5.0 * math.sin(TWO_PI * 29.0 * t)
        phase += TWO_PI * f0 / SAMPLE_RATE
        trill = 0.62 + 0.38 * math.sin(TWO_PI * 29.0 * t)
        glottal = (
            0.65 * math.sin(phase)
            + 0.48 * math.sin(2.0 * phase + 0.3)
            + 0.34 * math.sin(3.0 * phase + 0.7)
            + 0.22 * math.sin(4.0 * phase)
        )
        formant_rasp = 0.85 * throat_lo[i] + 0.52 * snarl_hi[i]
        env = min(1.0, t / 0.045) * min(1.0, (dur - t) / 0.075)
        out[i] = soft_clip((0.72 * glottal + 0.78 * formant_rasp) * trill * env, 1.65)
    return out


def sfx_dog_bark() -> List[float]:
    """Aggressive double Doberman chest bark ('RUFF-WOOF!') alerting nearby villa guards."""
    rng = random.Random(402)
    dur = 0.46
    n = int(dur * SAMPLE_RATE)
    raw_noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    chest_formant = biquad_bandpass(raw_noise, 590.0, q=2.0)
    bite_formant = biquad_bandpass(raw_noise, 1220.0, q=2.5)
    out = [0.0] * n
    p1 = 0.0
    p2 = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        s = 0.0
        # Bark 1: sharp warning 'RUFF!' (0.00..0.17s)
        if t < 0.18:
            dt = t
            f1 = 148.0 + 175.0 * math.exp(-dt * 22.0)
            p1 += TWO_PI * f1 / SAMPLE_RATE
            e1 = env_ad(dt, 0.008, 0.155, 1.35)
            vocal1 = 0.70 * math.sin(p1) + 0.50 * math.sin(2.0 * p1) + 0.30 * math.sin(3.0 * p1)
            s += (0.80 * vocal1 + 0.90 * chest_formant[i] + 0.55 * bite_formant[i]) * e1
        # Bark 2: deeper heavy chest 'WOOF!' (0.20..0.45s)
        if t >= 0.20:
            dt2 = t - 0.20
            f2 = 132.0 + 210.0 * math.exp(-dt2 * 19.0)
            p2 += TWO_PI * f2 / SAMPLE_RATE
            e2 = env_ad(dt2, 0.009, 0.23, 1.30)
            vocal2 = 0.75 * math.sin(p2) + 0.54 * math.sin(2.0 * p2) + 0.34 * math.sin(3.0 * p2)
            s += (0.88 * vocal2 + 0.96 * chest_formant[i] + 0.60 * bite_formant[i]) * e2
        out[i] = soft_clip(s, 1.75)
    return out


def sfx_meat_chomp_sleep() -> List[float]:
    """Two eager juicy steak chomps followed by a drowsy descending sedative puppy sigh."""
    rng = random.Random(403)
    dur = 0.62
    n = int(dur * SAMPLE_RATE)
    raw_noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    chew_mid = biquad_bandpass(raw_noise, 760.0, q=1.9)
    chew_wet = biquad_bandpass(raw_noise, 1850.0, q=2.8)
    sigh_air = biquad_bandpass(raw_noise, 540.0, q=1.8)
    out = [0.0] * n
    sigh_phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Two juicy jaw chomps at t=0.01s and t=0.15s
        c1 = (
            0.65 * math.sin(TWO_PI * (165.0 - 70.0 * min(1.0, max(0.0, t - 0.01) / 0.09)) * max(0.0, t - 0.01))
            + 0.85 * chew_mid[i]
            + 0.70 * chew_wet[i]
        ) * env_exp(t - 0.01, 0.003, 0.042)
        c2 = (
            0.68 * math.sin(TWO_PI * (155.0 - 65.0 * min(1.0, max(0.0, t - 0.15) / 0.09)) * max(0.0, t - 0.15))
            + 0.88 * chew_mid[i]
            + 0.72 * chew_wet[i]
        ) * env_exp(t - 0.15, 0.003, 0.046)
        # Drowsy descending yawn-sigh (t=0.30..0.60s: 265 -> 112 Hz)
        sigh = 0.0
        if t >= 0.30:
            ds = t - 0.30
            prog = min(1.0, ds / 0.29)
            f_sigh = 265.0 - 153.0 * prog
            sigh_phase += TWO_PI * f_sigh / SAMPLE_RATE
            e_sigh = env_ad(ds, 0.035, 0.25, 1.35)
            sigh = (0.58 * math.sin(sigh_phase) + 0.26 * math.sin(2.0 * sigh_phase) + 0.42 * sigh_air[i]) * e_sigh
        out[i] = soft_clip(0.95 * c1 + 1.0 * c2 + 0.92 * sigh, 1.65)
    return out


def sfx_laser_hum_trip() -> List[float]:
    """Electric 120 Hz security laser hum snapping into an urgent dual-tone tripwire alarm chirp."""
    rng = random.Random(404)
    dur = 0.44
    n = int(dur * SAMPLE_RATE)
    zap_snap = biquad_bandpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 2900.0, q=3.0)
    out = [0.0] * n
    p_hi = 0.0
    p_lo = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Underlying 120/240 Hz optical grid hum + initial beam-break electric snap
        hum = (0.45 * math.sin(TWO_PI * 120.0 * t) + 0.28 * math.sin(TWO_PI * 240.0 * t)) * env_ad(t, 0.008, 0.38, 1.2)
        snap = zap_snap[i] * env_exp(t - 0.005, 0.0008, 0.024) * 0.90
        # Rapid 3-pulse sci-fi security trip sweep (2420 -> 980 Hz)
        alarm = 0.0
        if t >= 0.035:
            da = t - 0.035
            cyc = (da * 11.5) % 1.0
            f_a = 2420.0 - 1340.0 * cyc
            p_hi += TWO_PI * f_a / SAMPLE_RATE
            p_lo += TWO_PI * (f_a * 0.75) / SAMPLE_RATE
            gate = math.exp(-cyc * 2.1) * min(1.0, (dur - t) / 0.045)
            alarm = (0.62 * math.sin(p_hi) + 0.42 * math.sin(p_lo)) * gate
        out[i] = soft_clip(0.65 * hum + snap + 0.95 * alarm, 1.65)
    return out


# =============================================================================
# 6. Wave C2 Tactical Duffle, Cyber-Decoder Lock & Police Interceptor Siren SFX (3 Patches)
# =============================================================================

def sfx_duffle_zip() -> List[float]:
    """Heavy canvas duffle bag brass-tooth zipper pull + taut fabric swish & clasp clink."""
    rng = random.Random(501)
    dur = 0.34
    n = int(dur * SAMPLE_RATE)
    raw_noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    teeth_hi = biquad_bandpass(raw_noise, 3350.0, q=3.2)
    canvas_mid = biquad_bandpass(raw_noise, 920.0, q=1.5)
    out = [0.0] * n
    tooth_phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Accelerating brass zipper tooth ratchet (78 -> 148 teeth/sec across 0.01..0.24s)
        zip_sound = 0.0
        if 0.01 <= t <= 0.25:
            dz = t - 0.01
            rate = 78.0 + 70.0 * (dz / 0.24)
            tooth_phase += rate / SAMPLE_RATE
            cyc = tooth_phase % 1.0
            tooth_gate = 0.35 + 0.65 * math.exp(-cyc * 4.5)
            e_zip = env_ad(dz, 0.018, 0.22, 1.2)
            zip_sound = (0.92 * teeth_hi[i] * tooth_gate + 0.55 * canvas_mid[i]) * e_zip
        # Crisp brass pull-tab end-stop clink + canvas thump at t=0.245s
        clink = (
            0.55 * math.sin(TWO_PI * 2520.0 * max(0.0, t - 0.245))
            + 0.35 * math.sin(TWO_PI * 3780.0 * max(0.0, t - 0.245))
        ) * env_exp(t - 0.245, 0.001, 0.022)
        pat = math.sin(TWO_PI * 165.0 * max(0.0, t - 0.24)) * env_exp(t - 0.24, 0.003, 0.032) * 0.48
        out[i] = soft_clip(zip_sound + clink + pat, 1.65)
    return out


def sfx_decoder_lock() -> List[float]:
    """Cyber-oscilloscope 3-stage harmonic parity lock chime + RFID induction pulse."""
    dur = 0.50
    n = int(dur * SAMPLE_RATE)
    tones = [
        (0.00, 0.14, 880.00),    # Stage 1: A5
        (0.11, 0.14, 1318.51),   # Stage 2: E6
        (0.22, 0.24, 1760.00),   # Stage 3: A6 parity lock!
    ]
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # Warm 220 Hz RFID induction coil carrier pulse
        coil = (0.32 * math.sin(TWO_PI * 220.0 * t) + 0.18 * math.sin(TWO_PI * 440.0 * t)) * env_ad(t, 0.02, 0.42, 1.3)
        chime = 0.0
        for t0, d_len, freq in tones:
            if t >= t0:
                dt = t - t0
                e = env_exp(dt, 0.003, d_len * 0.58)
                chime += (
                    0.62 * math.sin(TWO_PI * freq * dt)
                    + 0.30 * math.sin(TWO_PI * (freq * 1.5) * dt)
                    + 0.22 * math.sin(TWO_PI * (freq * 2.0) * dt)
                ) * e
        out[i] = soft_clip(coil + 0.92 * chime, 1.55)
    return out


def sfx_interceptor_siren() -> List[float]:
    """Urgent Police Interceptor dual-horn pursuit yelp siren (640 <-> 1480 Hz)."""
    dur = 0.96
    n = int(dur * SAMPLE_RATE)
    out = [0.0] * n
    p_main = 0.0
    p_detune = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Fast 3.2 Hz pursuit Yelp modulation curve (distinct from slow distant station wail)
        mod = 0.5 - 0.5 * math.cos(TWO_PI * 3.125 * t)
        freq = 640.0 + 840.0 * (mod ** 0.85)
        p_main += TWO_PI * freq / SAMPLE_RATE
        p_detune += TWO_PI * (freq * 1.008) / SAMPLE_RATE
        horn = (
            0.64 * math.sin(p_main)
            + 0.34 * math.sin(p_detune)
            + 0.28 * math.sin(2.0 * p_main)
            + 0.14 * math.sin(3.0 * p_main)
        )
        env = min(1.0, t / 0.035) * min(1.0, (dur - t) / 0.055)
        out[i] = soft_clip(horn * env, 1.55)
    return out


# =============================================================================
# 7. Wave C3 Armored Convoy, Spike Blowout, Blowtorch & Smoke Alarm SFX (4 Patches)
# =============================================================================

def sfx_truck_horn_alarm() -> List[float]:
    """Deep twin-trumpet armored bank truck air-horn blast + vault security klaxon."""
    dur = 0.64
    n = int(dur * SAMPLE_RATE)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # Dual heavy air-horn blasts (0.00..0.28s and 0.32..0.63s) on D3/F#3/A3 brass chord
        g1 = env_ad(t, 0.015, 0.27, 1.15) if t < 0.30 else 0.0
        g2 = env_ad(t - 0.32, 0.015, 0.30, 1.15) if t >= 0.32 else 0.0
        gate = g1 + g2
        brass = 0.0
        for f_base, w in ((146.83, 0.58), (185.00, 0.46), (220.00, 0.36)):
            brass += w * (
                0.65 * math.sin(TWO_PI * f_base * t)
                + 0.38 * math.sin(TWO_PI * (2.0 * f_base) * t)
                + 0.24 * math.sin(TWO_PI * (3.0 * f_base) * t)
                + 0.14 * math.sin(TWO_PI * (4.0 * f_base) * t)
            )
        klaxon = 0.28 * math.sin(TWO_PI * 740.0 * t) * (0.5 + 0.5 * math.sin(TWO_PI * 14.0 * t))
        out[i] = soft_clip((brass + klaxon) * gate, 1.70)
    return out


def sfx_spike_tire_blowout() -> List[float]:
    """Steel hollow-spike puncture crunch + heavy armored tire blowout & pressurized air hiss."""
    rng = random.Random(601)
    dur = 0.58
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    metal_rip = biquad_bandpass(raw, 2150.0, q=2.4)
    air_jet = biquad_bandpass(raw, 3100.0, q=1.5)
    rubber_tear = biquad_bandpass(raw, 420.0, q=1.6)
    out = [0.0] * n
    sub_phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Initial steel spike puncture clack (t=0.00..0.05s)
        puncture = (metal_rip[i] + 0.5 * math.sin(TWO_PI * 1680.0 * t)) * env_exp(t, 0.0008, 0.022)
        # Explosive rubber tire detonation at t=0.03s (195 -> 48 Hz sub-thump)
        boom = 0.0
        if t >= 0.025:
            db = t - 0.025
            f_sub = 48.0 + 150.0 * math.exp(-db * 24.0)
            sub_phase += TWO_PI * f_sub / SAMPLE_RATE
            boom = (0.90 * math.sin(sub_phase) + 0.75 * rubber_tear[i]) * env_exp(db, 0.002, 0.095)
        # High-pressure compressed-air tire deflation hiss (t=0.05..0.58s)
        hiss = (0.85 * air_jet[i] + 0.35 * rubber_tear[i]) * env_ad(t - 0.045, 0.015, 0.50, 1.45)
        out[i] = soft_clip(0.95 * puncture + 1.15 * boom + 0.90 * hiss, 1.80)
    return out


def sfx_blowtorch_hiss() -> List[float]:
    """Pressurized oxy-acetylene blue cutting flame hiss + molten steel slag crackle."""
    rng = random.Random(602)
    dur = 0.62
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    plasma_hi = biquad_bandpass(raw, 3650.0, q=1.8)
    roar_mid = biquad_bandpass(raw, 1320.0, q=1.5)
    sparks = biquad_bandpass(raw, 4650.0, q=4.2)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # Piezo ignition pop at t=0.005s + steady pressurized flame roar with 23 Hz flutter
        ignite = (sparks[i] + 0.6 * math.sin(TWO_PI * 2450.0 * t)) * env_exp(t - 0.004, 0.0006, 0.018)
        flutter = 0.80 + 0.20 * math.sin(TWO_PI * 23.0 * t + 0.4 * math.sin(TWO_PI * 7.0 * t))
        crackle_gate = 1.0 if ((int(t * 37.0) * 17) % 7 == 0) else 0.18
        jet = (0.78 * plasma_hi[i] + 0.68 * roar_mid[i] + 0.55 * sparks[i] * crackle_gate) * flutter
        env = min(1.0, t / 0.025) * min(1.0, (dur - t) / 0.055)
        out[i] = soft_clip(0.85 * ignite + 1.05 * jet * env, 1.70)
    return out


def sfx_smoke_chirp_alarm() -> List[float]:
    """Urgent ceiling fire/smoke detector 3-pulse temporal piezo shriek (never a police car siren!)."""
    dur = 0.66
    n = int(dur * SAMPLE_RATE)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # 3 rapid piercing UL ceiling piezo pulses (3180 Hz + 3255 Hz dual-resonator beat + 6360 Hz overtone)
        g = (
            env_ad(t - 0.01, 0.004, 0.15, 1.15)
            + env_ad(t - 0.22, 0.004, 0.15, 1.15)
            + env_ad(t - 0.43, 0.004, 0.19, 1.15)
        )
        piezo = (
            0.62 * math.sin(TWO_PI * 3180.0 * t)
            + 0.44 * math.sin(TWO_PI * 3255.0 * t)
            + 0.22 * math.sin(TWO_PI * 6360.0 * t)
        )
        out[i] = soft_clip(piezo * g, 1.60)
    return out


# =============================================================================
# 4. Wave G2 Interactive World Physics Clutter & Shatter Foley (4 Patches)
# =============================================================================

def sfx_clutter_rattle() -> List[float]:
    """Galvanized trash-can / mug / cone multi-bounce street & desk clutter clatter."""
    rng = random.Random(401)
    dur = 0.34
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    tin_mid = biquad_bandpass(raw, 860.0, q=2.4)
    tin_hi = biquad_bandpass(raw, 2140.0, q=2.8)
    hits = [
        (0.003, 1.00, 410.0, 745.0, 0.052),
        (0.088, 0.68, 468.0, 890.0, 0.042),
        (0.168, 0.44, 520.0, 1020.0, 0.034),
        (0.236, 0.26, 560.0, 1140.0, 0.028),
    ]
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        s = 0.0
        for h_t, amp, f1, f2, tau in hits:
            if t >= h_t:
                dt = t - h_t
                e = env_exp(dt, 0.0008, tau)
                ring = 0.58 * math.sin(TWO_PI * f1 * dt) + 0.42 * math.sin(TWO_PI * f2 * dt)
                s += amp * (0.65 * ring + 0.55 * tin_mid[i] + 0.35 * tin_hi[i]) * e
        out[i] = soft_clip(s, 1.65)
    return out


def sfx_glass_shard_tinkle() -> List[float]:
    """Sparkling crystalline wine-bottle / pane shard scatter & floor tinkle."""
    rng = random.Random(402)
    dur = 0.36
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    crisp_hi = biquad_bandpass(raw, 4600.0, q=2.6)
    chimes = [
        (0.002, 1.00, 2680.0, 4190.0, 0.038),
        (0.046, 0.78, 3240.0, 5120.0, 0.034),
        (0.098, 0.64, 2910.0, 4680.0, 0.032),
        (0.155, 0.50, 3580.0, 5640.0, 0.028),
        (0.218, 0.36, 3890.0, 6080.0, 0.025),
    ]
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        s = 0.0
        for c_t, amp, f1, f2, tau in chimes:
            if t >= c_t:
                dt = t - c_t
                e = env_exp(dt, 0.0005, tau)
                bell = 0.62 * math.sin(TWO_PI * f1 * dt) + 0.44 * math.sin(TWO_PI * f2 * dt)
                s += amp * (0.72 * bell + 0.48 * crisp_hi[i]) * e
        out[i] = soft_clip(s, 1.55)
    return out


def sfx_wood_splinter_crack() -> List[float]:
    """Snappy fibrous wood splinter crack + dry timber knock."""
    rng = random.Random(403)
    dur = 0.28
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    fiber_snap = biquad_bandpass(raw, 1750.0, q=1.8)
    wood_body = biquad_bandpass(raw, 420.0, q=2.0)
    snaps = [(0.002, 1.0, 0.024), (0.044, 0.72, 0.020), (0.092, 0.48, 0.018)]
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 240.0 * math.exp(-t * 16.0) + 78.0
        phase += TWO_PI * freq / SAMPLE_RATE
        thock = math.sin(phase) * env_exp(t, 0.0008, 0.048)
        crack = sum(amp * env_exp(t - st, 0.0004, tau) for st, amp, tau in snaps) * (
            0.80 * fiber_snap[i] + 0.55 * wood_body[i]
        )
        out[i] = soft_clip(0.95 * thock + 1.10 * crack, 1.75)
    return out


def sfx_cardboard_thud() -> List[float]:
    """Hollow corrugated shipping box thump + kraft flap & packing-tape rustle."""
    rng = random.Random(404)
    dur = 0.26
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    box_hollow = biquad_bandpass(raw, 285.0, q=2.1)
    flap_rustle = biquad_bandpass(raw, 1950.0, q=1.5)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 158.0 * math.exp(-t * 19.0) + 56.0
        phase += TWO_PI * freq / SAMPLE_RATE
        thump = (0.78 * math.sin(phase) + 0.55 * box_hollow[i]) * env_exp(t, 0.0012, 0.055)
        bounce2 = (0.35 * math.sin(TWO_PI * 112.0 * max(0.0, t - 0.105)) + 0.35 * box_hollow[i]) * env_exp(
            t - 0.105, 0.0015, 0.036
        )
        rustle = flap_rustle[i] * (env_ad(t, 0.004, 0.085, 1.5) + 0.45 * env_ad(t - 0.10, 0.004, 0.075, 1.6))
        out[i] = soft_clip(1.10 * thump + 0.70 * bounce2 + 0.52 * rustle, 1.65)
    return out


# =============================================================================
# 5. Season 3 Wave Q1 Surface-Aware Footstep & Command Van Foley (4 Patches)
# =============================================================================

def sfx_step_metal() -> List[float]:
    """Tactile boot step on diamond-plate steel Command Van ramp & cargo deck."""
    rng = random.Random(501)
    dur = 0.16
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    plate_mid = biquad_bandpass(raw, 640.0, q=2.6)
    tread_hi = biquad_bandpass(raw, 1920.0, q=2.4)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 210.0 * math.exp(-t * 28.0) + 118.0
        phase += TWO_PI * freq / SAMPLE_RATE
        heel = math.sin(phase) * env_exp(t, 0.0008, 0.032)
        ring = (0.55 * math.sin(TWO_PI * 585.0 * t) + 0.35 * math.sin(TWO_PI * 930.0 * t)) * env_exp(t, 0.001, 0.026)
        scrape = (0.65 * plate_mid[i] + 0.42 * tread_hi[i]) * env_exp(t - 0.012, 0.002, 0.030)
        out[i] = soft_clip(0.95 * heel + 0.52 * ring + 0.75 * scrape, 1.65)
    return out


def sfx_step_wood() -> List[float]:
    """Warm hollow hardwood plank step inside suburban houses & mansions."""
    rng = random.Random(502)
    dur = 0.15
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    plank = biquad_bandpass(raw, 360.0, q=2.2)
    scuff = biquad_bandpass(raw, 1180.0, q=1.8)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 165.0 * math.exp(-t * 26.0) + 82.0
        phase += TWO_PI * freq / SAMPLE_RATE
        thock = (0.82 * math.sin(phase) + 0.60 * plank[i]) * env_exp(t, 0.001, 0.034)
        toe = scuff[i] * env_exp(t - 0.022, 0.002, 0.024) * 0.45
        out[i] = soft_clip(1.10 * thock + toe, 1.60)
    return out


def sfx_step_grass() -> List[float]:
    """Soft dewy lawn & yard foliage boot rustle."""
    rng = random.Random(503)
    dur = 0.17
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    turf_lo = biquad_bandpass(raw, 240.0, q=1.4)
    blades_hi = biquad_bandpass(raw, 3150.0, q=1.5)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        pad = turf_lo[i] * env_exp(t, 0.003, 0.036)
        brush = blades_hi[i] * env_ad(t, 0.012, 0.125, 1.45)
        out[i] = soft_clip(0.85 * pad + 0.95 * brush, 1.55)
    return out


def sfx_step_concrete() -> List[float]:
    """Crisp rubber-sole tap & grit scuff on warehouse concrete & wet asphalt."""
    rng = random.Random(504)
    dur = 0.14
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    grit = biquad_bandpass(raw, 2450.0, q=1.9)
    tap = biquad_bandpass(raw, 720.0, q=1.8)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 195.0 * math.exp(-t * 32.0) + 68.0
        phase += TWO_PI * freq / SAMPLE_RATE
        heel = (0.75 * math.sin(phase) + 0.55 * tap[i]) * env_exp(t, 0.0007, 0.024)
        sole_grit = grit[i] * env_exp(t - 0.018, 0.002, 0.026) * 0.58
        out[i] = soft_clip(1.05 * heel + sole_grit, 1.60)
    return out


# =============================================================================
# Season 5 Wave K1 — Combat Mechanics, Hitbox Overhaul & Anti-Slippery AI SFX
# =============================================================================

def sfx_melee_whoosh() -> List[float]:
    """Fast volumetric swept melee arc whoosh with crisp Doppler air-slice transient."""
    rng = random.Random(601)
    dur = 0.24
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    air_hi = biquad_bandpass(raw, 1950.0, q=1.7)
    air_mid = biquad_bandpass(raw, 780.0, q=1.4)
    air_lo = biquad_bandpass(raw, 310.0, q=1.3)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        u = clamp(t / dur, 0.0, 1.0)
        # Asymmetric whip envelope peaking early (~75ms) so tap/combo swings feel snappy
        whip = env_ad(t, 0.042, 0.195, 1.55)
        freq = 320.0 - 195.0 * (u ** 0.85)
        phase += TWO_PI * freq / SAMPLE_RATE
        doppler = (
            (1.0 - u) * 1.15 * air_hi[i]
            + (1.0 - abs(u - 0.45)) * 1.05 * air_mid[i]
            + u * 0.85 * air_lo[i]
        )
        sub_whip = math.sin(phase) * 0.34 * whip
        snap = air_hi[i] * env_exp(t - 0.032, 0.002, 0.024) * 0.65
        out[i] = soft_clip((doppler + sub_whip) * whip + snap, 1.65)
    return out


def sfx_shove_thud() -> List[float]:
    """Punchy RMB shoulder-shove / cloth-rustle body check impact."""
    rng = random.Random(602)
    dur = 0.26
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    cloth = biquad_bandpass(raw, 1280.0, q=1.5)
    chest_noise = biquad_bandpass(raw, 340.0, q=1.4)
    out = [0.0] * n
    p_sub = 0.0
    p_mid = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        f_sub = 175.0 * math.exp(-t * 28.0) + 46.0
        f_mid = 310.0 * math.exp(-t * 20.0) + 92.0
        p_sub += TWO_PI * f_sub / SAMPLE_RATE
        p_mid += TWO_PI * f_mid / SAMPLE_RATE
        thump = math.sin(p_sub) * env_exp(t, 0.0008, 0.062)
        sternum = math.sin(p_mid) * env_exp(t, 0.0012, 0.036) * 0.55
        jacket_rush = cloth[i] * env_ad(t, 0.008, 0.145, 1.7) * 0.78
        impact_air = chest_noise[i] * env_exp(t, 0.001, 0.045) * 0.72
        scuff = cloth[i] * env_exp(t - 0.095, 0.004, 0.045) * 0.36
        out[i] = soft_clip(1.15 * thump + sternum + jacket_rush + impact_air + scuff, 1.75)
    return out


def sfx_heavy_thwack() -> List[float]:
    """Charged heavy LMB strike: sub-bass skull/rib crunch + hardwood/steel crack transient."""
    rng = random.Random(603)
    dur = 0.34
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    crack_hi = biquad_bandpass(raw, 2150.0, q=1.8)
    wood_mid = biquad_bandpass(raw, 690.0, q=2.1)
    boom_lo = one_pole_lowpass(raw, 240.0)
    out = [0.0] * n
    p1 = 0.0
    p2 = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        f1 = 235.0 * math.exp(-t * 25.0) + 42.0
        f2 = 560.0 * math.exp(-t * 18.0) + 148.0
        p1 += TWO_PI * f1 / SAMPLE_RATE
        p2 += TWO_PI * f2 / SAMPLE_RATE
        sub_slam = math.sin(p1) * env_exp(t, 0.0006, 0.088)
        resonant_thwack = (math.sin(p2) * 0.62 + wood_mid[i] * 0.85) * env_exp(t, 0.0009, 0.044)
        snap = crack_hi[i] * env_exp(t, 0.0005, 0.019) * 1.15
        secondary = boom_lo[i] * env_exp(t - 0.014, 0.002, 0.095) * 0.75
        out[i] = soft_clip(1.22 * sub_slam + resonant_thwack + snap + secondary, 1.85)
    return out


def sfx_backstab_crit() -> List[float]:
    """Stealth ambush / backstab critical strike: lethal precision sting + deep knockout punch."""
    rng = random.Random(604)
    dur = 0.32
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    slice_hi = biquad_bandpass(raw, 3450.0, q=2.6)
    punch_mid = biquad_bandpass(raw, 880.0, q=1.7)
    out = [0.0] * n
    p_sub = 0.0
    p_zing = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        f_sub = 210.0 * math.exp(-t * 24.0) + 48.0
        f_zing = 1320.0 + 920.0 * math.exp(-t * 16.0)
        p_sub += TWO_PI * f_sub / SAMPLE_RATE
        p_zing += TWO_PI * f_zing / SAMPLE_RATE
        ambush_sub = math.sin(p_sub) * env_exp(t, 0.0007, 0.072)
        crit_chime = (
            math.sin(p_zing) * 0.58
            + math.sin(TWO_PI * 2640.0 * t) * 0.34
            + math.sin(TWO_PI * 3960.0 * t) * 0.18
        ) * env_exp(t, 0.001, 0.095)
        blade_whisper = slice_hi[i] * env_exp(t, 0.0006, 0.032) * 0.92
        thud = punch_mid[i] * env_exp(t, 0.001, 0.028) * 0.80
        out[i] = soft_clip(1.10 * ambush_sub + 0.88 * crit_chime + blade_whisper + thud, 1.75)
    return out


def sfx_phone_fumble() -> List[float]:
    """Interrupted 911 police call: cut dial-beep + plastic smartphone clatter/drop."""
    rng = random.Random(605)
    dur = 0.30
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    plastic_hi = biquad_bandpass(raw, 2380.0, q=2.4)
    case_mid = biquad_bandpass(raw, 940.0, q=2.0)
    out = [0.0] * n
    p_drop = 0.0
    bounces = ((0.052, 1.00), (0.118, 0.68), (0.176, 0.44), (0.224, 0.26))
    for i in range(n):
        t = i / SAMPLE_RATE
        # Abruptly pitch-bent / choked 911 keypad tone in first 55ms
        f_beep = 1240.0 - 480.0 * clamp(t / 0.055, 0.0, 1.0)
        p_drop += TWO_PI * f_beep / SAMPLE_RATE
        choked_tone = (
            0.65 * math.sin(p_drop) + 0.45 * math.sin(TWO_PI * 770.0 * t)
        ) * env_ad(t, 0.002, 0.054, 1.4)
        # Plastic smartphone slap & rapid floor/hand fumble clicks
        clatter = 0.0
        for bt, b_gain in bounces:
            if t >= bt:
                dt = t - bt
                e = env_exp(dt, 0.0006, 0.018)
                shell = math.sin(TWO_PI * (1480.0 - 320.0 * b_gain) * dt) * 0.45
                clatter += b_gain * (plastic_hi[i] * 0.95 + case_mid[i] * 0.70 + shell) * e
        out[i] = soft_clip(0.95 * choked_tone + 1.08 * clatter, 1.68)
    return out


# =============================================================================
# Season 6 Wave T1 — Thief Simulator 2 x Crime Simulator Burglary & Chop-Shop SFX
# =============================================================================

def sfx_drone_hum() -> List[float]:
    """Smooth quiet tactical quadcopter brushless rotor hum + dual-blade harmonic purr."""
    rng = random.Random(701)
    dur = 0.48
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    rotor_air = biquad_bandpass(raw, 1450.0, q=2.2)
    out = [0.0] * n
    p1 = p2 = p3 = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Gentle smooth fade-in/out envelope so looped or pulsed drone hover never clicks
        env = math.sin(math.pi * clamp(t / dur, 0.0, 1.0)) ** 0.45
        mod = 1.0 + 0.025 * math.sin(TWO_PI * 7.5 * t)
        f1 = 186.0 * mod
        f2 = 374.0 * mod
        f3 = 558.0 * mod
        p1 += TWO_PI * f1 / SAMPLE_RATE
        p2 += TWO_PI * f2 / SAMPLE_RATE
        p3 += TWO_PI * f3 / SAMPLE_RATE
        blade_tone = 0.58 * math.sin(p1) + 0.34 * math.sin(p2) + 0.18 * math.sin(p3)
        flutter = (0.72 + 0.28 * math.sin(TWO_PI * 28.0 * t)) * rotor_air[i] * 0.42
        out[i] = soft_clip((blade_tone + flutter) * env, 1.45)
    return out


def sfx_drone_chirp() -> List[float]:
    """Crisp dual-pulse ultrasonic piezo decoy chirp ([R] Sonic Chirp lure)."""
    rng = random.Random(702)
    dur = 0.30
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    sparkle = biquad_bandpass(raw, 3600.0, q=4.0)
    out = [0.0] * n
    p1 = p2 = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        sig = 0.0
        for onset, f_start, f_end in ((0.008, 1680.0, 2940.0), (0.125, 1920.0, 3420.0)):
            if t >= onset:
                dt = t - onset
                if dt < 0.098:
                    u = dt / 0.098
                    freq = f_start + (f_end - f_start) * (u ** 0.75)
                    p1 += TWO_PI * freq / SAMPLE_RATE
                    p2 += TWO_PI * (freq * 1.5) / SAMPLE_RATE
                    e = env_ad(dt, 0.005, 0.090, 1.5)
                    sig += (0.74 * math.sin(p1) + 0.28 * math.sin(p2) + 0.22 * sparkle[i]) * e
        out[i] = soft_clip(sig * 1.15, 1.55)
    return out


def sfx_pickpocket_zip() -> List[float]:
    """Stealthy silk-pouch zipper slide + soft leather coin/key lift transient."""
    rng = random.Random(703)
    dur = 0.26
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    zip_teeth = biquad_bandpass(raw, 3250.0, q=2.8)
    cloth_rub = biquad_bandpass(raw, 920.0, q=1.6)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # Rapid micro-ratchet zipper teeth modulation across first 150ms
        zip_env = env_ad(t, 0.015, 0.145, 1.35)
        teeth_mod = 0.55 + 0.45 * math.sin(TWO_PI * (145.0 + 90.0 * (t / dur)) * t)
        zipper = zip_teeth[i] * teeth_mod * zip_env * 1.05
        fabric = cloth_rub[i] * env_ad(t, 0.010, 0.190, 1.5) * 0.65
        # Subtle brass key / card clink at completion (t=0.165s)
        clink = 0.0
        if t >= 0.162:
            dt = t - 0.162
            clink = (
                0.55 * math.sin(TWO_PI * 2780.0 * dt)
                + 0.35 * math.sin(TWO_PI * 4190.0 * dt)
            ) * env_exp(dt, 0.0008, 0.028)
        out[i] = soft_clip(zipper + fabric + clink, 1.65)
    return out


def sfx_signal_clone() -> List[float]:
    """Rolling-code RF Key-Fob Relay capture: frequency-lock warble + double confirmation beep."""
    rng = random.Random(704)
    dur = 0.36
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    rf_static = biquad_bandpass(raw, 2450.0, q=3.2)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        sig = 0.0
        if t < 0.19:
            # Fast rolling-code FSK data sweep locking onto 433MHz carrier harmonic
            hop = int(t / 0.024)
            f_hop = 920.0 + ((hop * 271) % 880)
            phase += TWO_PI * f_hop / SAMPLE_RATE
            e = env_ad(t, 0.010, 0.178, 1.2)
            sig += (0.62 * math.sin(phase) + 0.38 * rf_static[i]) * e
        for bt, bf in ((0.200, 1480.0), (0.268, 1980.0)):
            if t >= bt:
                dt = t - bt
                e_b = env_exp(dt, 0.0015, 0.036)
                sig += (0.78 * math.sin(TWO_PI * bf * dt) + 0.24 * math.sin(TWO_PI * bf * 2.0 * dt)) * e_b
        out[i] = soft_clip(sig * 1.12, 1.60)
    return out


def sfx_impact_wrench() -> List[float]:
    """Pneumatic chop-shop F1 pit-crew impact wrench burst (4 rapid metallic anvil hits + air exhaust)."""
    rng = random.Random(705)
    dur = 0.34
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    air_hiss = biquad_bandpass(raw, 2850.0, q=1.7)
    anvil_mid = biquad_bandpass(raw, 1180.0, q=2.5)
    out = [0.0] * n
    p_mot = 0.0
    hit_times = (0.012, 0.072, 0.132, 0.192)
    for i in range(n):
        t = i / SAMPLE_RATE
        # High-RPM air-turbine whine + pneumatic exhaust tail
        f_mot = 540.0 + 210.0 * clamp(t / 0.22, 0.0, 1.0)
        p_mot += TWO_PI * f_mot / SAMPLE_RATE
        motor = (0.34 * math.sin(p_mot) + 0.52 * air_hiss[i]) * env_ad(t, 0.012, 0.305, 1.4)
        # 4 sharp steel lug-nut hammer blows
        blows = 0.0
        for ht in hit_times:
            if t >= ht:
                dt = t - ht
                e = env_exp(dt, 0.0005, 0.021)
                ring = (
                    0.65 * math.sin(TWO_PI * 1640.0 * dt)
                    + 0.42 * math.sin(TWO_PI * 2520.0 * dt)
                    + 0.78 * anvil_mid[i]
                )
                blows += ring * e
        out[i] = soft_clip(motor + 0.95 * blows, 1.80)
    return out


def sfx_wire_snip() -> List[float]:
    """Precision insulated-cutter copper alarm-wire snip + subtle micro-relay disarm click."""
    rng = random.Random(706)
    dur = 0.20
    n = int(dur * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    snap_hi = biquad_bandpass(raw, 3850.0, q=2.8)
    jaw_mid = biquad_bandpass(raw, 1340.0, q=2.2)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # Crisp hardened-steel diagonal cutter jaw meet at t=0.008s
        snip = 0.0
        if t >= 0.006:
            dt = t - 0.006
            snip = (
                0.95 * snap_hi[i] * env_exp(dt, 0.0004, 0.011)
                + 0.72 * jaw_mid[i] * env_exp(dt, 0.0006, 0.018)
                + 0.65 * math.sin(TWO_PI * (2420.0 * math.exp(-dt * 28.0) + 620.0) * dt) * env_exp(dt, 0.0004, 0.016)
            )
        # Quiet SmartAlarmBox internal relay disarm tick at t=0.088s
        relay = 0.0
        if t >= 0.088:
            dt2 = t - 0.088
            relay = (
                0.48 * math.sin(TWO_PI * 1160.0 * dt2) + 0.40 * jaw_mid[i]
            ) * env_exp(dt2, 0.0005, 0.014)
        out[i] = soft_clip(1.20 * snip + relay, 1.72)
    return out


SFX_MANIFEST: List[Tuple[str, Callable[[], List[float]]]] = [
    ("step_walk.wav", sfx_step_walk),
    ("step_sprint.wav", sfx_step_sprint),
    ("lockpick_tick.wav", sfx_lockpick_tick),
    ("door_open.wav", sfx_door_open),
    ("door_smash.wav", sfx_door_smash),
    ("glass_cut.wav", sfx_glass_cut),
    ("glass_break.wav", sfx_glass_break),
    ("melee_swing.wav", sfx_melee_swing),
    ("hit_ko_thud.wav", sfx_hit_ko_thud),
    ("hit_blade.wav", sfx_hit_blade),
    ("shot_silenced.wav", sfx_shot_silenced),
    ("shot_ak47.wav", sfx_shot_ak47),
    ("shot_barrett.wav", sfx_shot_barrett),
    ("reload_click.wav", sfx_reload_click),
    ("item_pickup.wav", sfx_item_pickup),
    ("heavy_thud.wav", sfx_heavy_thud),
    ("cash_lever.wav", sfx_cash_lever),
    ("police_siren.wav", sfx_police_siren),
    ("taser_zap.wav", sfx_taser_zap),
    ("cuff_ratchet.wav", sfx_cuff_ratchet),
    ("car_engine.wav", sfx_car_engine),
    ("ui_click.wav", sfx_ui_click),
    ("player_hurt.wav", sfx_player_hurt),
    ("ping_mark.wav", sfx_ping_mark),
    ("bullet_whiz.wav", sfx_bullet_whiz),
    ("heartbeat_low_hp.wav", sfx_heartbeat_low_hp),
    ("hitmarker_tick.wav", sfx_hitmarker_tick),
    ("headshot_ding.wav", sfx_headshot_ding),
    ("armor_deflect.wav", sfx_armor_deflect),
    ("pocket_stash.wav", sfx_pocket_stash),
    ("drawer_slide.wav", sfx_drawer_slide),
    ("safe_dial_tick.wav", sfx_safe_dial_tick),
    ("safe_unlock_clunk.wav", sfx_safe_unlock_clunk),
    ("wire_spark.wav", sfx_wire_spark),
    ("pos_beep.wav", sfx_pos_beep),
    ("pos_denied.wav", sfx_pos_denied),
    ("light_switch_click.wav", sfx_light_switch_click),
    ("breaker_thunk.wav", sfx_breaker_thunk),
    ("gas_hiss.wav", sfx_gas_hiss),
    ("camera_beep.wav", sfx_camera_beep),
    ("cash_rain.wav", sfx_cash_rain),
    ("summary_stamp.wav", sfx_summary_stamp),
    ("blowtorch_loop.wav", sfx_blowtorch_loop),
    ("electronics_dent.wav", sfx_electronics_dent),
    ("wrench_repair.wav", sfx_wrench_repair),
    ("arcade_jingle.wav", sfx_arcade_jingle),
    ("smoke_chirp.wav", sfx_smoke_chirp),
    ("decoy_ring.wav", sfx_decoy_ring),
    ("glass_score_trace.wav", sfx_glass_score_trace),
    ("dog_growl.wav", sfx_dog_growl),
    ("dog_bark.wav", sfx_dog_bark),
    ("meat_chomp_sleep.wav", sfx_meat_chomp_sleep),
    ("laser_hum_trip.wav", sfx_laser_hum_trip),
    ("duffle_zip.wav", sfx_duffle_zip),
    ("decoder_lock.wav", sfx_decoder_lock),
    ("interceptor_siren.wav", sfx_interceptor_siren),
    ("truck_horn_alarm.wav", sfx_truck_horn_alarm),
    ("spike_tire_blowout.wav", sfx_spike_tire_blowout),
    ("blowtorch_hiss.wav", sfx_blowtorch_hiss),
    ("smoke_chirp_alarm.wav", sfx_smoke_chirp_alarm),
    ("clutter_rattle.wav", sfx_clutter_rattle),
    ("glass_shard_tinkle.wav", sfx_glass_shard_tinkle),
    ("wood_splinter_crack.wav", sfx_wood_splinter_crack),
    ("cardboard_thud.wav", sfx_cardboard_thud),
    ("step_metal.wav", sfx_step_metal),
    ("step_wood.wav", sfx_step_wood),
    ("step_grass.wav", sfx_step_grass),
    ("step_concrete.wav", sfx_step_concrete),
    ("melee_whoosh.wav", sfx_melee_whoosh),
    ("shove_thud.wav", sfx_shove_thud),
    ("heavy_thwack.wav", sfx_heavy_thwack),
    ("backstab_crit.wav", sfx_backstab_crit),
    ("phone_fumble.wav", sfx_phone_fumble),
    ("drone_hum.wav", sfx_drone_hum),
    ("drone_chirp.wav", sfx_drone_chirp),
    ("pickpocket_zip.wav", sfx_pickpocket_zip),
    ("signal_clone.wav", sfx_signal_clone),
    ("impact_wrench.wav", sfx_impact_wrench),
    ("wire_snip.wav", sfx_wire_snip),
]


def verify_wav_file(wav_path: Path) -> Dict[str, float]:
    if not wav_path.is_file():
        raise FileNotFoundError(f"Missing SFX WAV file: {wav_path}")
    with wave.open(str(wav_path), "rb") as wf:
        ch = wf.getnchannels()
        sw = wf.getsampwidth()
        sr = wf.getframerate()
        nf = wf.getnframes()
        comptype = wf.getcomptype()
        raw = wf.readframes(nf)

    if ch != 1 or sw != 2 or sr != SAMPLE_RATE or comptype != "NONE":
        raise ValueError(f"{wav_path.name}: expected mono 16-bit PCM @ {SAMPLE_RATE}Hz, got ch={ch} sw={sw} sr={sr} comp={comptype}")
    if nf < int(0.05 * SAMPLE_RATE) or len(raw) != nf * 2:
        raise ValueError(f"{wav_path.name}: invalid frame count {nf}")

    samples = struct.unpack(f"<{nf}h", raw)
    peak = max(abs(s) for s in samples)
    rms = math.sqrt(sum(s * s for s in samples) / nf)
    if peak < 8000 or rms < 350.0:
        raise ValueError(f"{wav_path.name}: waveform too quiet/silent (peak={peak}, rms={rms:.1f})")

    return {"duration_s": nf / SAMPLE_RATE, "peak": float(peak), "rms": rms}


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate & verify 24 procedural .wav SFX assets.")
    parser.add_argument("--verify", action="store_true", help="Generate and strictly verify all 24 .wav SFX files.")
    parser.add_argument("--verify-only", action="store_true", help="Verify existing .wav SFX files without regenerating.")
    args = parser.parse_args()

    project_root = Path(__file__).resolve().parent.parent
    sfx_root = project_root / "assets" / "audio" / "sfx"

    if not args.verify_only:
        total_bytes = 0
        for filename, synth_fn in SFX_MANIFEST:
            total_bytes += write_wav(sfx_root / filename, synth_fn())
        print(f"[gen_sfx_assets] Generated {len(SFX_MANIFEST)} .wav SFX under '{sfx_root}' ({total_bytes:,} bytes total).")

    if args.verify or args.verify_only:
        for filename, _ in SFX_MANIFEST:
            target = sfx_root / filename
            stats = verify_wav_file(target)
            print(
                f"  [OK] {filename:<20} | size={target.stat().st_size:>6} B "
                f"| dur={stats['duration_s']:.2f}s | peak={int(stats['peak']):>5} | rms={stats['rms']:>6.1f}"
            )
        print(f"[gen_sfx_assets] VERIFY PASSED: {len(SFX_MANIFEST)}/{len(SFX_MANIFEST)} 16-bit 22050Hz mono .wav SFX valid.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
