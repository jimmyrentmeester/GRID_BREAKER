#!/usr/bin/env python3
"""The adaptive soundtrack: four sectors of six layers, plus one danger layer.

All loops share tempo (126 BPM) and key (A minor), so any layer of any sector fits any
other, and the pentatonic sound effects are always in tune.

    python3 music.py OUT_DIR        # 24-bit WAV, one per layer, exactly N bars
"""
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
import soundfile as sf

from synth import *

# Chords as MIDI notes, voiced close together so they move little.
AM, F, C, G = [57, 60, 64, 67, 71], [57, 60, 64, 65, 72], [55, 60, 64, 67, 74], [55, 59, 62, 69, 74]
DM, EM = [57, 60, 62, 65, 69], [55, 59, 62, 64, 71]
AM9, FM7, E7 = [52, 57, 60, 64, 71], [53, 57, 60, 64, 69], [52, 56, 59, 62, 68]

# Two bars per chord.
SKYLINE = [(33, AM), (29, F), (36, C), (31, G), (33, AM), (29, F), (38, DM), (28, EM)]
UNDERTOW = [(33, AM9), (33, AM), (38, DM), (29, FM7), (33, AM9), (36, C), (38, DM), (28, EM)]
KERNEL = [(33, AM9), (33, AM9), (33, FM7), (33, AM9), (33, AM9), (33, G), (33, FM7), (33, EM)]
WARDEN = [(33, AM), (33, AM9), (29, FM7), (28, E7), (33, AM), (36, C), (29, FM7), (28, E7)]


# Instruments -----------------------------------------------------------------

def kick(click=0.6, tail=0.135, tone=52.0, hard=1.8):
    n = frames(0.42)
    t = clock(n)
    body = sine(tone + 150 * np.exp(-t / 0.026) + 700 * np.exp(-t / 0.0035), n)
    body *= np.minimum(1, np.exp(-(t - 0.05) / tail))
    tick = high(np.random.default_rng(1).standard_normal(n), 3500) * np.exp(-t / 0.0022) * click
    return fade(drive(body * 1.05 + tick * 0.4, hard), r=0.03)


def clap(rng, bright=1.0):
    n = frames(0.30)
    t = clock(n)
    e = sum(np.where(t >= d, np.exp(-np.maximum(0, t - d) / tau), 0) * g
            for d, tau, g in [(0, .004, .7), (.011, .004, .7), (.022, .005, .8), (.031, .070, 1)])
    x = band(noise(n, rng), 1500 * bright, 0.9) * 1.6 + high(noise(n, rng), 5200) * 0.35
    return fade(drive(x * e[:, None] * 2.0, 1.5))


def snare(rng, tone=188.0, length=0.13):
    n = frames(0.34)
    t = clock(n)
    body = sine(tone * (1 + 0.9 * np.exp(-t / 0.011)), n) * np.exp(-t / 0.055)
    rattle = high(low(noise(n, rng), 9500), 1400) * np.exp(-t / length)[:, None]
    return fade(drive(stereo(body) * 0.8 + rattle * 1.5, 2.2))


METAL = np.array([2.0, 3.0, 4.16, 5.43, 6.79, 8.21])


def hat(rng, tau, tune=540.0):
    n = frames(min(0.5, tau * 7))
    metal = sum(pulse(tune * r * (1 + 0.004 * rng.standard_normal()), n, 0.5, rng.random()) for r in METAL) / 6
    x = stereo(high(metal, 7200, 1.0, 4)) * 1.1 + high(noise(n, rng), 8800) * 0.7
    return fade(x * decay(n, tau)[:, None])


def crash(rng, tau=0.8):
    n = frames(tau * 5)
    metal = np.stack([sum(pulse(410 * r * (1 + 0.02 * rng.standard_normal()), n, 0.5, rng.random())
                          for r in METAL) / 6 for _ in range(2)], 1)
    return fade((high(metal, 4200, 0.7, 4) + high(noise(n, rng), 5200)) * decay(n, tau)[:, None], a=0.002)


def tom(f, tau=0.12):
    n = frames(tau * 6)
    return fade(drive(fm(f * (1 + 0.6 * decay(n, 0.02)), n, 1.47, 1.6 * decay(n, 0.03)) * decay(n, tau), 1.5))


def tick(f, tau=0.012):
    n = frames(0.08)
    return fade(fm(f, n, 2.76, 2.2 * decay(n, 0.008)) * decay(n, tau))


def pad(chord, bars, rng, bright=1100.0, detune=0.009, octave=0, attack=0.9):
    n = bars * BAR + frames(1.2)
    x = np.zeros((n, 2))
    for note in chord:
        x += supersaw(hz(note + octave), n, rng, 5, detune)
    lfo = 1 + 0.35 * np.sin(2 * np.pi * np.arange(n) / (bars * BAR) + rng.random())
    x = high(low(x, bright * lfo, 0.9), 190)
    return x * adsr(n, attack, 1, 1, 1.2)[:, None] / len(chord) ** 0.5


def pluck(note, length, bright=2600.0, tau=0.09, rng=None):
    """Glass with a synth heart: FM on top of a filtered saw. The voice of the grid."""
    n = frames(length)
    f = hz(note)
    glass = fm(f, n, 3.0, 1.9 * decay(n, 0.045)) * decay(n, tau * 1.5)
    heart = low(saw(f * 1.003, n) + saw(f * 0.997, n, 0.4), 260 + bright * decay(n, tau * 0.6), 1.6) * decay(n, tau)
    return fade(glass * 0.55 + heart * 0.5, r=0.02)


def rolling_bass(note, steps, accent):
    n = int(steps * STEP)
    f = hz(note)
    x = saw(f, n) * 0.6 + pulse(f * 1.004, n, 0.36, 0.3) * 0.5
    x = low(x, 130 + (700 + 1500 * accent) * decay(n, 0.055), 1.5, 4)
    x = drive(x * 1.5, 1.8) * 0.62 + sine(f, n) * 0.62
    return fade(x * adsr(n, 0.002, 0.16, 0.45, 0.02), r=0.012)


def growl(note, steps, rate, rng, bright=1500.0):
    """Reese with a synced wobble; the sub stays clean and in the middle."""
    n = int(steps * STEP)
    f = hz(note)
    wob = 0.5 - 0.5 * np.cos(2 * np.pi * np.arange(n) / (STEP * rate))
    x = supersaw(f, n, rng, 4, 0.011, 0.8) + supersaw(f * 2, n, rng, 3, 0.008, 0.9) * 0.45
    x = low(x, 160 + bright * wob ** 1.5, 2.2, 4)
    x = high(drive(x * 2.2, 2.4), 120) * 0.50
    x += stereo(sine(f, n) * 0.72)
    return fade(x * adsr(n, 0.004, 1, 1, 0.03)[:, None], r=0.02)


def lead(notes, bars, rng, voices=6, bright=4200.0, glide=0.018, octave=0):
    """One continuous line. `notes` is [(step, midi, steps)]."""
    n = bars * BAR
    f, g = np.full(n, hz(69.0)), np.zeros(n)
    c = np.zeros(n)
    last = hz(notes[-1][1] + octave)
    for step, note, length in notes:
        a, m = int(step * STEP), int(length * STEP)
        m = min(m, n - a)
        to = hz(note + octave)
        t = clock(m)
        vib = 1 + 0.0045 * np.sin(2 * np.pi * 5.4 * t) * np.clip((t - 0.18) / 0.25, 0, 1)
        f[a:a + m] = (to + (last - to) * np.exp(-t / glide)) * vib
        g[a:a + m] = adsr(m, 0.006, 0.35, 0.72, 0.045)
        c[a:a + m] = bright * (0.42 + 0.58 * np.exp(-t / 0.22))
        last = to
    x = supersaw(f, n, rng, voices, 0.010, 0.75) + stereo(pulse(f / 2, n, 0.3)) * 0.25
    return high(low(x, np.maximum(c, 300), 1.1), 260) * g[:, None]


def riser(bars, rng, top=9000.0):
    n = bars * BAR
    p = np.arange(n) / n
    x = band(noise(n, rng), 300 + top * p ** 2.2, 1.6) * 2 + stereo(saw(hz(45 + 24 * p), n)) * 0.10 * p[:, None]
    return fade(x * (p ** 2.4)[:, None], r=0.01)


# Layers ----------------------------------------------------------------------

def bars_of(progression):
    for i, (root, chord) in enumerate(progression):
        yield i * 32, root, chord


def skyline_atmos(rng):
    l = Loop(16)
    for at, root, chord in bars_of(SKYLINE):
        l.add(pad(chord, 2, rng, 1250), at)
        l.add(low(pad([root + 24], 2, rng, 500), 420), at, 0.8)
        for k in range(4):                           # distant glints
            l.add(pan(pluck(chord[rng.integers(5)] + 24, 1.0, 1200, 0.3), rng.uniform(-.8, .8)),
                  at + rng.integers(32), 0.10)
    l.x *= pump(l.n, 0.28)
    return l.send(room(4.2, rng, 4200), 0.05)


def skyline_bass(rng):
    l = Loop(16)
    for at, root, _ in bars_of(SKYLINE):
        for bar in range(2):
            for s in range(16):
                if s % 4 == 0:
                    continue                          # leave the beat to the kick
                note = root + (12 if s in (7, 15) else 0)
                if bar == 1 and s >= 14:
                    note = root + 7
                l.add(rolling_bass(note, 0.94, 1.0 if s % 4 == 2 else 0.35), at + bar * 16 + s)
    return l


def skyline_beat(rng):
    l = Loop(8)
    k, c = kick(), clap(rng)
    verb = room(0.9, rng, 6000)
    wet = Loop(8)
    for beat in range(32):
        l.add(k, beat * 4)
        if beat % 2:
            wet.add(c, beat * 4, 0.52)
    for s, g in [(118, .25), (122, .35), (125, .28), (126, .45), (127, .5)]:   # the turn
        wet.add(snare(rng, 210, .06), s, g * 0.7)
    l.x += wet.send(verb, 0.035).x
    return l


def skyline_tops(rng):
    l = Loop(8)
    for s in range(128):
        if s % 4 == 2:
            l.add(hat(rng, 0.075), s, 0.75)
        else:
            l.add(pan(hat(rng, 0.018).mean(1), 0.25), s + (0.10 if s % 2 else 0), [0.42, 0.30, 0, 0.36][s % 4] * rng.uniform(.8, 1.1))
        if s % 16 in (3, 6, 11, 14):
            l.add(pan(tick(1760 if s % 32 < 16 else 1319), -0.5), s, 0.32)
    return l.send(room(0.6, rng, 9000), 0.02)


ARP = [0, 2, 4, 1, 3, 2, 4, 3, 0, 3, 4, 2, 1, 4, 3, 2]


def skyline_arp(rng):
    l = Loop(16)
    for at, _, chord in bars_of(SKYLINE):
        for s in range(32):
            note = chord[ARP[s % 16]] + 12 + (12 if s % 8 == 6 else 0)
            open_ = 1500 + 1500 * np.sin(np.pi * (at + s) / 256) ** 2
            l.add(pan(pluck(note, 0.42, open_, 0.075), 0.55 * np.sin(s * 1.7)), at + s, 0.9 if s % 4 == 0 else 0.62)
    l.x *= pump(l.n, 0.35)
    return l.send(echo_ir(STEP * 3, 0.55, 6), 0.42).send(room(2.2, rng, 6000), 0.03)


HOOK = [
    [(0, 76, 6), (6, 74, 2), (8, 72, 4), (12, 69, 4), (16, 72, 6), (22, 74, 2), (24, 76, 8)],
    [(0, 81, 6), (6, 79, 2), (8, 76, 4), (12, 72, 4), (16, 74, 6), (22, 72, 2), (24, 69, 8)],
    [(0, 79, 6), (6, 76, 2), (8, 79, 4), (12, 81, 4), (16, 79, 6), (22, 76, 2), (24, 74, 8)],
    [(0, 74, 6), (6, 76, 2), (8, 79, 4), (12, 83, 4), (16, 81, 6), (22, 79, 2), (24, 76, 8)],
    [(0, 76, 6), (6, 74, 2), (8, 72, 4), (12, 69, 4), (16, 72, 6), (22, 74, 2), (24, 76, 8)],
    [(0, 81, 6), (6, 84, 2), (8, 83, 4), (12, 79, 4), (16, 81, 6), (22, 79, 2), (24, 76, 8)],
    [(0, 77, 6), (6, 76, 2), (8, 74, 4), (12, 69, 4), (16, 74, 6), (22, 76, 2), (24, 77, 8)],
    [(0, 79, 6), (6, 76, 2), (8, 71, 4), (12, 74, 4), (16, 76, 8), (24, 83, 4), (28, 79, 4)],
]


def skyline_hype(rng):
    l = Loop(16)
    notes = [(i * 32 + s, n, d) for i, part in enumerate(HOOK) for s, n, d in part]
    l.add(lead(notes, 16, rng), 0, 0.62)
    for at, _, chord in bars_of(SKYLINE):
        for s in (0, 3, 6, 10, 14, 16, 19, 22, 26, 28):
            n = int(1.7 * STEP)
            x = sum(supersaw(hz(m + 12), n, rng, 5, 0.012, 1.0) for m in chord[:4]) / 2
            x = high(low(x, 500 + 5200 * decay(n, 0.07), 1.2), 320) * adsr(n, .002, .12, .4, .03)[:, None]
            l.add(fade(x), at + s, 0.34)
    for bar in (0, 8):
        l.add(crash(rng), bar * 16, 0.55)
    l.add(riser(1, rng), 15 * 16, 0.5)
    l.x *= pump(l.n, 0.38)
    return l.send(echo_ir(STEP * 3, 0.45, 5), 0.20).send(room(2.0, rng, 6500), 0.028)


# Undertow: broken beat, growling bass, everything a little under water.

def undertow_atmos(rng):
    l = Loop(16)
    for at, root, chord in bars_of(UNDERTOW):
        l.add(pad(chord, 2, rng, 700, 0.013, 0, 1.2), at)
        l.add(pad([chord[-1] + 12], 2, rng, 1500, 0.006, 0, 1.6), at, 0.35)
    n = l.n
    swell = 0.5 - 0.5 * np.cos(2 * np.pi * np.arange(n) / (4 * BAR))
    air = circular(noise(n, rng), lambda x: band(x, 700, 0.8))
    l.x += air * (0.02 + 0.06 * swell)[:, None]
    for k in range(10):                              # sonar
        l.add(pan(sine(hz([81, 76, 88][k % 3]), frames(1.2)) * decay(frames(1.2), 0.22), rng.uniform(-.9, .9)),
              k * 25 + 7, 0.09)
    l.x *= pump(l.n, 0.2, BEAT * 2)
    return l.send(room(5.0, rng, 3200), 0.06)


GROWL = [[(0, 0, 3, 3), (4, 0, 2, 2), (7, 0, 3, 1.5), (11, 12, 1, 1), (12, 0, 4, 2)],
         [(0, 0, 3, 3), (4, 0, 2, 2), (7, 0, 2, 1), (10, 7, 2, 1), (12, 10, 2, 2), (14, 12, 2, 1)]]


def undertow_bass(rng):
    l = Loop(16)
    for at, root, _ in bars_of(UNDERTOW):
        for bar, part in enumerate(GROWL):
            for s, up, length, rate in part:
                l.add(growl(root + up, length * 0.96, rate, rng, 1300 + 900 * (up > 0)), at + bar * 16 + s)
    l.x *= pump(l.n, 0.25, BAR // 2, 0.25)
    return l


def undertow_beat(rng):
    l, wet = Loop(8), Loop(8)
    k, s1 = kick(0.6, 0.15, 50), snare(rng)
    ghost = snare(rng, 230, 0.035)
    for bar in range(8):
        a = bar * 16
        for s in ([0, 6, 10] if bar % 2 == 0 else [0, 3, 10, 13]):
            l.add(k, a + s, 1.0 if s == 0 else 0.86)
        for s in (4, 12):
            wet.add(s1, a + s, 0.80)
        for s, g in [(7, .20), (9, .28), (15, .22)]:
            wet.add(ghost, a + s + 0.12, g)
    for s, g in [(120, .3), (121, .35), (123, .45), (125, .5), (126, .6), (127, .7)]:
        wet.add(ghost, s, g)
    l.x += wet.send(room(0.7, rng, 7000), 0.04).x
    return l


def undertow_tops(rng):
    l = Loop(8)
    for s in range(128):
        swing = 0.16 if s % 2 else 0
        l.add(pan(hat(rng, 0.022 if s % 8 != 6 else 0.11, 480).mean(1), 0.3 * (-1) ** s), s + swing,
              [0.55, 0.25, 0.42, 0.30][s % 4] * rng.uniform(.75, 1.15))
        if s % 32 in (5, 14, 19, 27, 29):
            l.add(pan(tom(hz([57, 64, 69][s % 3]), 0.05), 0.7 * (-1) ** s), s, 0.30)
        if s % 64 in (30, 31, 61, 62, 63):            # stutter
            l.add(pan(crush(tick(2637, 0.02), 6, 4), rng.uniform(-1, 1)), s, 0.22)
    return l.send(room(0.8, rng, 8000), 0.03)


def undertow_arp(rng):
    l = Loop(16)
    for at, _, chord in bars_of(UNDERTOW):
        for i, s in enumerate(range(0, 32, 3)):       # threes over four
            n = frames(0.30)
            f = hz(chord[[0, 2, 1, 4, 3][i % 5]] + 12)
            x = low(pulse(f, n, 0.28) + pulse(f * 1.006, n, 0.4, .3), 350 + 2600 * decay(n, 0.05), 3.0) * decay(n, 0.075)
            bell = fm(f * 2, n, 1.41, 1.3 * decay(n, 0.05)) * decay(n, 0.08)
            l.add(pan(fade(x * 0.6 + bell * 0.35, r=.02), 0.6 * (-1) ** i), at + s, 0.9)
            if i % 4 == 3:
                l.add(pan(fade(bell, r=.02), -0.6 * (-1) ** i), at + s + 1, 0.4)
    return l.send(echo_ir(STEP * 4, 0.5, 5), 0.38).send(room(3.0, rng, 4500), 0.04)


def undertow_hype(rng):
    l = Loop(16)
    vowels = [(730, 1090, 2440), (570, 840, 2410), (440, 1020, 2240), (300, 870, 2240)]
    for at, _, chord in bars_of(UNDERTOW):
        for i, (s, length) in enumerate([(0, 2), (3, 2), (6, 3), (12, 1), (14, 1), (16, 2), (19, 2), (22, 5), (29, 1), (30, 2)]):
            n = int(length * STEP * 0.92)
            x = sum(supersaw(hz(m + 12), n, rng, 5, 0.012, 1.0) for m in chord[1:]) / 2
            v = vowels[i % 4]
            y = sum(band(x, h, 6) * g for h, g in zip(v, (1.0, .8, .5)))
            y = drive(y * 1.6 + high(low(x, 6500), 1800) * 0.25, 1.6) * adsr(n, .004, .2, .6, .03)[:, None]
            l.add(fade(y), at + s, 0.6)
    top = [(0, 88, 3), (3, 86, 3), (6, 84, 2), (8, 86, 3), (11, 81, 5), (16, 84, 3), (19, 86, 3), (22, 88, 2), (24, 91, 3), (27, 88, 5)]
    low_ = [(0, 86, 3), (3, 84, 3), (6, 81, 2), (8, 84, 3), (11, 81, 5), (16, 79, 3), (19, 81, 3), (22, 84, 2), (24, 86, 3), (27, 81, 5)]
    notes = [(i * 32 + s, m, d) for i in range(8) for s, m, d in (low_ if i in (2, 3, 6, 7) else top)]
    l.add(lead(notes, 16, rng, 4, 3600, 0.03, -12), 0, 0.5)
    for bar in (0, 8):
        l.add(crash(rng, 0.7), bar * 16, 0.5)
    l.add(riser(1, rng, 7000), 15 * 16, 0.5)
    l.x *= pump(l.n, 0.25, BEAT * 2, 0.4)
    return l.send(echo_ir(STEP * 3, 0.45, 5), 0.25).send(room(2.4, rng, 5500), 0.03)


# Kernel: one note, hard kick, acid.

def kernel_atmos(rng):
    l = Loop(16)
    for at, _, chord in bars_of(KERNEL):
        l.add(pad(chord, 2, rng, 900, 0.018, 0, 0.6), at)
    n = l.n
    drone = stereo(drive(fm(np.round(hz(33) * n / SR) * SR / n, n, 1.0, 1.0 + 0.8 * np.sin(2 * np.pi * 4 * np.arange(n) / n)), 2))
    l.x += circular(drone, lambda x: high(low(x, 900), 140)) * 0.16
    for k in range(12):                              # steel, far away
        m = frames(1.6)
        x = fm(hz([57, 64, 69, 76][k % 4]), m, 3.53, 3 * decay(m, 0.2)) * decay(m, 0.35)
        l.add(pan(fade(x, r=.05), rng.uniform(-1, 1)), k * 21 + 9, 0.10)
    l.x *= pump(l.n, 0.42)
    return l.send(room(4.5, rng, 3800), 0.05)


def kernel_bass(rng):
    l = Loop(16)
    for at, root, chord in bars_of(KERNEL):
        for s in range(32):
            if s % 4 == 0:
                continue
            up = 0 if s % 16 < 12 else [0, 3, 0, 10][s % 4]
            n = int(0.96 * STEP)
            f = hz(root + up)
            x = low(drive(saw(f, n) * 1.4, 2.5), 180 + 900 * decay(n, 0.04), 1.8, 4) * 0.7 + sine(f, n) * 0.7
            l.add(fade(x * adsr(n, .003, .12, .55, .02), r=.012), at + s, [0, .7, 1.0, .8][s % 4])
    return l


def kernel_beat(rng):
    l, wet = Loop(8), Loop(8)
    k = kick(1.0, 0.13, 50, 2.6)
    for beat in range(32):
        l.add(k, beat * 4)
        wet.add(k, beat * 4, 0.22)
        if beat % 2:
            wet.add(clap(rng, 0.85), beat * 4, 0.45)
    wet.send(room(0.8, rng, 900, 0.02, 40), 0.05)      # rumble behind the kick
    l.x += wet.x * pump(l.n, 0.8)
    for s in (55, 63, 119, 125, 126, 127):
        l.add(tom(hz(45), 0.09), s, 0.5)
    return l


def kernel_tops(rng):
    l = Loop(8)
    for s in range(128):
        if s % 4 == 2:
            l.add(hat(rng, 0.10, 610), s, 0.9)
        l.add(hat(rng, 0.013, 640), s, [0.5, 0.35, 0.3, 0.45][s % 4])
        if s % 16 in (0, 3, 6, 9, 12, 14):
            x = crush(fm(hz(81 if s % 32 < 16 else 84), frames(.07), 2.41, 2.5 * decay(frames(.07), .02)) * decay(frames(.07), .02), 3, 5)
            l.add(pan(fade(x), 0.6 * (-1) ** (s // 3)), s, 0.26)
    return l.send(room(0.5, rng, 9000), 0.025)


ACID = [(0, 1), (12, 0), (0, 0), (3, 1), (0, 0), (12, 1), (10, 0), (0, 0), (0, 1), (0, 0), (15, 1), (12, 0), (0, 0), (7, 1), (10, 0), (3, 0)]


def kernel_arp(rng):
    """The acid line, one voice from start to end, with slides and accents."""
    l = Loop(16)
    n = l.n
    f, c, g = np.empty(n), np.empty(n), np.empty(n)
    last = hz(57.0)
    for s in range(256):
        a = s * STEP
        t = clock(STEP)
        up, accent = ACID[(s * 3 + (s // 64)) % 16 if s % 64 >= 48 else s % 16]
        to = hz(45 + up)
        slide = s % 16 in (6, 11, 15)
        f[a:a + STEP] = to + (last - to) * np.exp(-t / (0.035 if slide else 0.001))
        sweep = 0.5 - 0.5 * np.cos(2 * np.pi * s / 256)
        c[a:a + STEP] = 260 + 900 * sweep + (1300 + 2300 * accent) * (0.45 + 0.55 * sweep) * np.exp(-t / (0.10 if accent else 0.055))
        g[a:a + STEP] = (0.75 + 0.25 * accent) * adsr(STEP, .002, .15, .5, .001 if slide else .02)
        last = to
    raw = stereo(saw(f, n))
    x = circular(np.concatenate([raw, c[:, None]], 1), lambda y: stereo(low(y[:, 0], y[:, 2], 5.5, 4)))
    x = drive(x * 0.9, 2.6) * g[:, None]
    l.x = circular(x, lambda y: high(y, 170)) * pump(n, 0.3)
    return l.send(echo_ir(STEP * 3, 0.5, 5), 0.24).send(room(1.6, rng, 5000), 0.02)


def kernel_hype(rng):
    l = Loop(16)
    for i, (at, _, chord) in enumerate(bars_of(KERNEL)):
        for s, note, length in [(0, 69, 6), (8, 72, 2), (10, 69, 4), (16, 74, 6), (24, 76, 2), (26, 72 if i % 2 else 79, 5)]:
            n = int(length * STEP)
            bend = hz(note - 7 * decay(n, 0.045))      # the hoover falls into its note
            x = supersaw(bend, n, rng, 7, 0.017, 1.0) + supersaw(bend / 2, n, rng, 3, 0.01) * 0.7
            x = high(low(drive(x, 1.4), 900 + 4200 * decay(n, 0.25), 1.3), 280)
            l.add(fade(x * adsr(n, .006, .4, .7, .06)[:, None]), at + s, 0.5)
    for s in range(0, 256, 2):
        l.add(hat(rng, 0.13, 390), s, 0.30 if s % 4 else 0.45)
    for bar in (0, 4, 8, 12):
        l.add(crash(rng, 0.6), bar * 16, 0.5)
    l.add(riser(2, rng, 10000), 14 * 16, 0.55)
    l.x *= pump(l.n, 0.45)
    return l.send(echo_ir(STEP * 3, 0.4, 4), 0.18).send(room(1.8, rng, 6000), 0.03)


# Warden: half time and heavy. For bosses.

def warden_atmos(rng):
    l = Loop(16)
    for at, root, chord in bars_of(WARDEN):
        n = 2 * BAR + frames(0.8)
        x = sum(supersaw(hz(m), n, rng, 6, 0.011, 1.0) for m in chord) / 2
        choir = sum(band(x, h, 5) * g for h, g in [(420, 1.0), (980, .7), (2500, .35)])
        l.add(choir * adsr(n, .5, 1, 1, .8)[:, None], at, 1.3)
        l.add(high(low(pad([root + 12, root + 19], 2, rng, 600, 0.014), 700), 90), at, 0.6)
    l.x *= pump(l.n, 0.25, BAR // 2, 0.4)
    return l.send(room(4.8, rng, 3600), 0.06)


def warden_bass(rng):
    l = Loop(16)
    riff = [(0, 0, 2), (2.99, 0, 1), (4, 0, 1), (6, 12, 1), (7, 0, 2), (10, 3, 2), (12, 0, 1), (14, -2, 2),
            (16, 0, 2), (19, 0, 1), (20, 0, 1), (22, 12, 1), (23, 10, 1), (24, 7, 2), (26, 3, 2), (28, 0, 4)]
    for at, root, _ in bars_of(WARDEN):
        for s, up, length in riff:
            n = int(length * STEP * 0.92)
            f = hz(root + up)
            x = supersaw(f, n, rng, 4, 0.009, 0.5) + supersaw(f * 1.5, n, rng, 2, 0.006, 0.8) * 0.45
            x = low(drive(x * 3, 3), 300 + 2400 * decay(n, 0.09), 1.1, 4)
            x = high(x, 95) * 0.55 + stereo(sine(f, n)) * 0.72
            l.add(fade(x * adsr(n, .003, .3, .7, .03)[:, None], r=.015), at + s)
    return l


def warden_beat(rng):
    l, wet = Loop(8), Loop(8)
    k = kick(0.8, 0.22, 48, 2.6)
    big = snare(rng, 165, 0.19)
    for bar in range(8):
        a = bar * 16
        for s in ([0, 3, 6] if bar % 2 == 0 else [0, 6, 11, 14]):
            l.add(k, a + s, 1.0 if s in (0, 6) else 0.85)
        wet.add(big, a + 8, 1.0)
        wet.add(clap(rng, 0.8), a + 8, 0.5)
        if bar % 4 == 3:
            for i, s in enumerate((10, 12, 13, 14, 15)):
                wet.add(tom(hz(50 - i * 2), 0.16), a + s, 0.75)
    l.x += wet.send(room(1.5, rng, 5000), 0.05).x
    return l


def warden_tops(rng):
    l = Loop(8)
    for s in range(128):
        l.add(hat(rng, 0.016 if s % 4 else 0.05, 520), s, [0.65, .25, .4, .3][s % 4])
        if s % 4 == 0:                                 # the clock
            l.add(pan(tick([2093, 1568][(s // 4) % 2], 0.018), [-.4, .4][(s // 4) % 2]), s, 0.55)
        if s % 32 in (11, 27, 30):
            m = frames(0.5)
            x = fm(196, m, 2.73, 4 * decay(m, .06)) * decay(m, .10)
            l.add(pan(fade(x, r=.05), rng.uniform(-.8, .8)), s, 0.28)
    return l.send(room(1.0, rng, 7500), 0.03)


def warden_arp(rng):
    l = Loop(16)
    for at, _, chord in bars_of(WARDEN):
        cell = [chord[0], chord[2], chord[1], chord[2], chord[3], chord[2], chord[1], chord[2]]
        for s in range(32):                            # machine strings
            n = int(0.8 * STEP)
            f = hz(cell[s % 8] + 12)
            x = supersaw(f, n, rng, 5, 0.010, 0.9)
            x = high(low(x, 900 + 3400 * decay(n, 0.04), 1.0), 240) * adsr(n, .004, .06, .35, .02)[:, None]
            l.add(fade(x), at + s, 1.0 if s % 8 in (0, 3, 6) else 0.6)
    return l.send(echo_ir(STEP * 2, 0.4, 4), 0.16).send(room(1.9, rng, 5500), 0.035)


def warden_hype(rng):
    l = Loop(16)
    for i, (at, root, chord) in enumerate(bars_of(WARDEN)):
        n = 28 * STEP
        t = clock(n)
        x = supersaw(hz(root + 12), n, rng, 7, 0.013, 1.0) + supersaw(hz(root + 19), n, rng, 5, 0.012, 1.0) * .7 + supersaw(hz(root + 24), n, rng, 5, 0.012, 1.0) * .6
        x = low(drive(x * 1.5, 2.2), 180 + 3600 * np.minimum(1, t / 0.12) * np.exp(-t / 0.75), 1.2)
        l.add(fade(high(x, 110) * adsr(n, .02, .9, .35, .4)[:, None]), at, 0.55)
    war = [(0, 81, 3), (3, 84, 3), (6, 83, 2), (8, 81, 6), (14, 79, 2), (16, 76, 3), (19, 79, 3), (22, 81, 2), (24, 76, 8)]
    war2 = [(0, 81, 3), (3, 77, 3), (6, 76, 2), (8, 77, 6), (14, 76, 2), (16, 80, 3), (19, 83, 3), (22, 86, 2), (24, 83, 8)]
    order = [war, war, war2, None, war, war, war2, None]
    notes = []
    for i, part in enumerate(order):
        if part:
            keep = part if part is war else part[:5]
            notes += [(i * 32 + s, m, d) for s, m, d in keep]
    notes += [(3 * 32 + s, m, d) for s, m, d in [(0, 80, 6), (8, 83, 6), (16, 86, 6), (24, 83, 8)]]
    notes += [(7 * 32 + s, m, d) for s, m, d in [(0, 80, 6), (8, 83, 6), (16, 88, 14)]]
    l.add(lead(sorted(notes), 16, rng, 6, 4600, 0.02), 0, 0.55)
    for bar in (0, 4, 8, 12):
        l.add(crash(rng, 0.9), bar * 16, 0.6)
    l.add(riser(1, rng, 9000), 15 * 16, 0.5)
    l.x *= pump(l.n, 0.2, BAR // 2, 0.3)
    return l.send(echo_ir(STEP * 3, 0.4, 4), 0.16).send(room(2.4, rng, 5500), 0.035)


def common_danger(rng):
    """RAM is running out: a heart, a clock that doubles, and a tone that never stops climbing."""
    l = Loop(4)
    n = l.n
    heart = frames(0.32)
    thump = low(sine(46 + 40 * decay(heart, .03), heart) * decay(heart, .085), 260)
    for beat in range(16):
        l.add(drive(thump, 1.6), beat * 4, 1.0)
        l.add(drive(thump, 1.6), beat * 4 + 1.4, 0.65)
    for s in range(64):
        l.add(pan(tick([2637, 2093][s % 2], 0.010), [-.5, .5][s % 2]), s, 0.16 + 0.30 * (s % 16) / 16)
    p = np.arange(n) / n
    climb = np.zeros((n, 2))
    for k in range(5):                                 # Shepard tone: loops yet always rises
        q = (p + k) / 5
        climb += stereo(np.sin(2 * np.pi * np.cumsum(110 * 2 ** (q * 5)) / SR)) * (np.sin(np.pi * q) ** 2)[:, None] * 0.055
    l.x += climb
    return l.send(room(1.2, rng, 5000), 0.02)


# Loudness of every layer, in dB RMS, for a full mix with the weight of a mastered track.
LEVELS = {
    "atmos": -27.0, "bass": -20.0, "beat": -19.0, "tops": -30.5, "arp": -27.5, "hype": -23.5, "danger": -25.0,
}
SECTORS = ["skyline", "undertow", "kernel", "warden"]
LAYERS = ["atmos", "bass", "beat", "tops", "arp", "hype"]
ALL = [f"{s}_{l}" for s in SECTORS for l in LAYERS] + ["common_danger"]


def render(name, out):
    rng = np.random.default_rng(zlib.crc32(name.encode()))
    x = globals()[name](rng).x
    x = x - x.mean(0)
    if name.endswith(("arp", "hype", "beat")):         # air, so it cuts through on a phone speaker
        x = x + 0.8 * circular(x, lambda y: high(y, 3800))
    x = x * 10 ** ((LEVELS[name.split("_")[1]] - rms_db(x)) / 20)
    sf.write(Path(out) / f"{name}.wav", x, SR, subtype="PCM_24")
    return f"{name:18} bars {len(x) / BAR:g}  peak {np.abs(x).max():.2f}"


if __name__ == "__main__":
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    wanted = sys.argv[2:] or ALL
    with ProcessPoolExecutor(4) as pool:
        for line in pool.map(render, wanted, [out] * len(wanted)):
            print(line, flush=True)
