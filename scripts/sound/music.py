#!/usr/bin/env python3
"""The adaptive soundtrack: darksynth. Four sectors of six layers, plus one danger layer.

skyline   a gallop of distorted bass under a hard-sync lead
undertow  broken beat, a bass that talks, everything a little sick
kernel    machine room: one note, hammering, acid on top
warden    half time and huge, for bosses

All loops share tempo (126 BPM) and key (A minor with a flat second), so any layer of any
sector fits any other, and the pentatonic sound effects are always in tune.

    python3 music.py OUT_DIR [name...]        # 24-bit WAV, one per layer, exactly N bars
"""
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
import soundfile as sf

from analog import *

# Two bars each: bass note, and what the notes above it move by.
SKYLINE = [(33, 0), (33, 0), (34, 1), (33, 0), (33, 0), (36, 3), (34, 1), (28, -5)]
UNDERTOW = [(33, 0), (33, 0), (29, -4), (34, 1), (33, 0), (36, 3), (34, 1), (28, -5)]
KERNEL = [(33, 0), (33, 0), (33, 0), (34, 1), (33, 0), (33, 0), (36, 3), (34, 1)]
WARDEN = [(33, 0), (33, 0), (29, -4), (34, 1), (33, 0), (31, -2), (29, -4), (28, -5)]


def held(progression):
    for i, (root, up) in enumerate(progression):
        yield i * 32, root, up


# Instruments -----------------------------------------------------------------

def thud(top=190.0, bottom=48.0, fall=0.022, tau=0.12, hold=0.04, click=0.5, hard=2.0, seconds=0.45):
    n = frames(seconds)
    t = clock(n)
    x = sine(bottom + top * np.exp(-t / fall) + 1100 * np.exp(-t / .0025), n) * np.minimum(1, np.exp(-(t - hold) / tau))
    x += high(np.random.default_rng(3).standard_normal(n), 2600) * np.exp(-t / .003) * click * .4
    return fade(np.tanh(x * hard) / np.tanh(hard), r=.03)


def smack(rng, tone=190.0, noise_tau=0.12, body=0.8, bright=9000.0, hard=2.0):
    n = frames(.4)
    t = clock(n)
    x = sine(tone * (1 + .8 * np.exp(-t / .012)), n) * np.exp(-t / .06) * body
    x = stereo(x + sine(tone * 1.62, n) * np.exp(-t / .035) * body * .5)
    x += high(low(noise(n, rng), bright), 1100) * (np.exp(-t / noise_tau) + 1.3 * np.exp(-t / .006))[:, None] * 1.3
    return fade(np.tanh(x * hard) / np.tanh(hard))


def drumtom(note, rng, tau=0.16):
    """Hexagonal pads: a falling sine with a breath of noise."""
    n = frames(tau * 5)
    x = sine(hz(note) * (1 + 1.1 * decay(n, .045)), n) * decay(n, tau)
    x = stereo(np.tanh(x * 2)) + band(noise(n, rng), 1900, 1) * decay(n, .03)[:, None] * .9
    return fade(x, r=.02)


def clank(rng, f=330.0, tau=.09):
    n = frames(tau * 6)
    x = sum(sine(f * r, n, rng.random()) * decay(n, tau / r ** .35) / r ** .4 for r in (1, 1.47, 2.09, 2.56, 3.39, 4.21, 5.77))
    return fade(np.tanh(pan(x, 0) * 1.4 + high(noise(n, rng), 3000) * decay(n, .006)[:, None] * 2))


def cymbal(rng, tau, tune=520.0, cut=7000.0, dirt=0.0):
    n = frames(min(2.5, tau * 6 + .01))
    m = sum(pulse(tune * r * (1 + .003 * rng.standard_normal()), n, .5, rng.random()) for r in (2, 3, 4.16, 5.43, 6.79, 8.21)) / 6
    x = stereo(high(m, cut, .9, 4)) + high(noise(n, rng), cut * 1.1) * .8
    x *= decay(n, tau)[:, None]
    return fade(np.tanh(x * (1 + dirt)) if dirt else x)


def glide(notes, bars, time=0.05, vibrato=0.006, start=0.25, a=.01, d=.4, s=.75, r=.06):
    """One line, played on one key at a time. Gives pitch, loudness and time since the last key."""
    n = bars * BAR
    f, g, age = np.full(n, 220.0), np.zeros(n), np.zeros(n)
    last = hz(notes[-1][1])
    for at, note, length in notes:
        i, m = int(at * STEP), min(int(length * STEP), n - int(at * STEP))
        t = clock(m)
        to = hz(note)
        wob = 1 + vibrato * np.sin(2 * np.pi * 5.6 * t) * np.clip((t - start) / .4, 0, 1)
        f[i:i + m] = np.exp(np.log(to) + (np.log(last) - np.log(to)) * np.exp(-t / time)) * wob
        g[i:i + m] = adsr(m, a, d, s, r)
        age[i:i + m] = t
        last = to
    return f, g, age


def ducked(l, depth, every=4, release=.6):
    l.x = l.x * pump(l.n, depth, every * STEP, release)
    return l


# Skyline: the gallop.

def skyline_atmos(rng):
    """A choir that should not be there, over a machine hall."""
    l = Loop(16)
    for at, root, up in held(SKYLINE):
        n = 32 * STEP + frames(.7)
        for m in (root + 24, root + 31, root + 36, root + (39 if up in (0, -5) else 40)):
            x = vco(hz(m), n, rng, 3, 14, 0, 0, .9, 6)
            form = sum(band(x, h, 6) * g for h, g in ((380, 1), (820, .8), (2600, .35)))
            l.add(form * adsr(n, .5, 1, 1, .7)[:, None], at, .5)
        x = np.tanh(vco(hz(root), n, rng, 3, 16, 0, 0, .8) * 1.4)
        l.add(low(high(x, 80), 420) * adsr(n, .3, 1, 1, .7)[:, None], at, .5)
    for k in range(5):                                    # a siren two blocks away
        n = frames(3.0)
        t = clock(n)
        x = ladder(vco(330 * 2 ** (.35 * np.sin(2 * np.pi * .42 * t)), n, rng, 2, 12), 1300, .5) * (np.sin(np.pi * t / 3) ** 2)[:, None]
        l.add(x, 24 + k * 51, .16)
    ducked(l, .35)
    return l.send(room(4.0, rng, 3600), .06)


GALLOP = "x.xxx.xxx.xxx.xx"
TURN = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 3, 1, 1]


def skyline_bass(rng):
    l = Loop(16)
    for at, root, _ in held(SKYLINE):
        for s in range(32):
            if GALLOP[s % 16] == ".":
                continue
            up = TURN[s % 16] if s >= 16 else (12 if s in (7, 15) else 0)
            n = int(.9 * STEP)
            f = hz(root + up)
            x = vco(f, n, rng, 3, 13, .5, 0, .5) + stereo(sync(f, 2.0 + 2.6 * decay(n, .05), n, rng.random())) * .7
            x = ladder(x, 500 + (6500 if s % 4 == 2 else 4200) * decay(n, .08), .32, 2.6)
            x = np.tanh(high(x, 110) * 3.2) * .62
            x = low(x, 9000) * 1.15 + stereo(np.tanh(sine(f, n) * 1.6)) * .55
            l.add(fade(x * adsr(n, .002, .2, .7, .012)[:, None], r=.008), at + s)
    return ducked(l, .7, 4, .55)


def skyline_beat(rng):
    l, hall = Loop(8), Loop(8)
    k = thud(230, 47, .018, .10, .045, 1.2, 4.0)
    s1 = np.tanh(smack(rng, 172, .15, 1.0, 11000, 3.5) * 1.2)
    metal = clank(rng, 410, .10)
    for bar in range(8):
        a = bar * 16
        for s in (0, 4, 8, 12):
            l.add(k, a + s)
        for s in (4, 12):
            hall.add(s1, a + s, .82)
            hall.add(metal, a + s, .22)
        if bar % 2:
            l.add(k, a + 14, .75)
        if bar % 4 == 3:
            for s in (13, 14, 15):
                hall.add(s1, a + s, .35 + .12 * (s - 13))
    hall.send(gated(.30, rng, 6000), .10)
    l.x = np.tanh((l.x + hall.x) * 1.15)
    return l


def skyline_tops(rng):
    l = Loop(8)
    for s in range(128):
        l.add(cymbal(rng, .012 if s % 4 != 2 else .085, 610, 6500, 1.5), s, [.42, .34, .75, .4][s % 4])
        if s % 32 in (3, 11, 22, 27):
            l.add(pan(clank(rng, [520, 690, 390, 830][(s // 3) % 4], .05).mean(1), .7 * (-1) ** s), s, .30)
        if s % 64 in (28, 29, 30, 31, 62, 63):            # the signal breaks up
            m = STEP // 2
            z = crushed(sine(hz(93 - (s % 4) * 5), m) * decay(m, .02), 7, 3)
            for h in (0, .5):
                l.add(pan(fade(z), rng.uniform(-.9, .9)), s + h, .22)
    return l.send(room(.5, rng, 7000), .02)


def skyline_arp(rng):
    l = Loop(16)
    cell = [0, 12, 7, 0, 15, 12, 7, 12, 0, 12, 7, 0, 13, 12, 7, 3]
    for at, root, up in held(SKYLINE):
        for s in range(32):
            n = int(.95 * STEP)
            m = 57 + cell[s % 16] + (up if up in (1, 3) and cell[s % 16] in (0, 12) else 0)
            sweep = .5 - .5 * np.cos(2 * np.pi * (at + s) / 128)
            x = sync(hz(m), 1.5 + 2.8 * sweep + 1.2 * decay(n, .04), n)
            x = ladder(x, 900 + (3000 + 6500 * sweep) * decay(n, .08), .45, 1.8)
            l.add(pan(fade(np.tanh(x * 2) * decay(n, .085), r=.01), .5 * (-1) ** (s // 2)), at + s, 1.0 if s % 4 == 0 else .7)
    l.x = high(l.x, 260)
    ducked(l, .45)
    return l.send(echo_ir(STEP * 3, .5, 5), .26).send(room(1.2, rng, 6000), .02)


SKYLINE_LEAD = [
    [(0, 81, 6), (6, 82, 2), (8, 81, 4), (12, 76, 4), (16, 79, 6), (22, 76, 2), (24, 75, 4), (28, 76, 4)],
    [(0, 81, 6), (6, 84, 2), (8, 82, 4), (12, 81, 4), (16, 76, 12)],
    [(0, 82, 6), (6, 84, 2), (8, 82, 4), (12, 77, 4), (16, 86, 6), (22, 84, 2), (24, 82, 8)],
    [(0, 81, 12), (12, 76, 4), (16, 81, 3), (19, 82, 3), (22, 84, 2), (24, 88, 8)],
    [(0, 93, 6), (6, 91, 2), (8, 88, 4), (12, 84, 4), (16, 88, 6), (22, 84, 2), (24, 81, 8)],
    [(0, 84, 6), (6, 86, 2), (8, 88, 4), (12, 91, 4), (16, 88, 12)],
    [(0, 86, 6), (6, 89, 2), (8, 86, 4), (12, 82, 4), (16, 89, 6), (22, 86, 2), (24, 82, 8)],
    [(0, 88, 8), (8, 83, 8), (16, 80, 8), (24, 76, 7)],
]


def skyline_hype(rng):
    l = Loop(16)
    notes = [(i * 32 + s, m - 12, d) for i, p in enumerate(SKYLINE_LEAD) for s, m, d in p]
    f, g, age = glide(notes, 16, .022, .008, .12, .004, .3, .8, .03)
    x = pan(sync(f, 1.6 + 1.5 * np.exp(-age / .16), l.n), 0) * .8 + vco(f, l.n, rng, 4, 16, .4, 0, .9)
    x = np.tanh(ladder(x, 2800 + 8000 * np.exp(-age / .35), .22, 2.0) * 2.4) * g[:, None]
    l.x += high(x, 280) * .62
    for at, root, _ in held(SKYLINE):                        # power chords
        for s, d in ((0, 3), (3, 3), (6, 2), (16, 3), (19, 3), (22, 2), (28, 2), (30, 2)):
            n = int(d * .8 * STEP)
            y = sum(vco(hz(root + 12 + m), n, rng, 3, 14, 0, 0, 1) for m in (0, 7, 12))
            y = np.tanh(ladder(np.tanh(y), 1100 + 8000 * decay(n, .12), .2, 1.4) * 2.2)
            l.add(fade(high(y, 160) * adsr(n, .002, .3, .7, .02)[:, None]), at + s, .42)
    for bar in range(0, 16, 4):
        l.add(cymbal(rng, .5, 380, 3600, 1), bar * 16, .6)
    ducked(l, .5)
    return l.send(echo_ir(STEP * 3, .42, 4), .16).send(room(1.6, rng, 6000), .03)


# Undertow: a broken beat and a bass that talks.

def undertow_atmos(rng):
    l = Loop(16)
    for at, root, up in held(UNDERTOW):
        n = 2 * BAR + frames(.9)
        t = clock(n)
        for m in (root + 12, root + 19, root + 24, 72 if up != 1 else 74):
            x = vco(hz(m), n, rng, 3, 22, .3, 0, 1, 9)              # badly out of tune, on purpose
            x = low(x, 500 + 700 * np.sin(np.pi * np.arange(n) / n) ** 2, 1.1)
            l.add(high(x, 120) * adsr(n, .8, 1, 1, .9)[:, None], at, .4)
        ring = sine(hz(root + 36), n) * sine(hz(root + 36) * 1.06, n) * (np.sin(np.pi * t / t[-1]) ** 4)
        l.add(pan(ring, rng.uniform(-.6, .6)), at, .10)
    for k in range(6):                                    # breaths that run backwards
        n = frames(1.4)
        p = np.arange(n) / n
        x = band(noise(n, rng), 500 + 2200 * p, 2.5) * (p ** 3)[:, None]
        l.add(fade(x, r=.03), k * 43 + 9, .55)
    ducked(l, .30, 8, .4)
    return l.send(room(4.5, rng, 3000), .06)


# step, up, length, wobbles per sixteenth, vowel
TALK = [[(0, 0, 2, 1, 0), (2, 0, 1, 1, 0), (3, 12, 1, 1, 2), (6, 0, 2, 2, 1), (9, 0, 1, 1, 0), (10, 1, 2, 1, 2), (13, 0, 3, 3, 1)],
        [(0, 0, 2, 1, 0), (2, 0, 1, 1, 0), (3, 12, 1, 1, 2), (6, 3, 2, 2, 2), (8, 0, 1, 1, 0), (10, 6, 2, 2, 1), (12, 5, 1, 1, 1), (13, 3, 1, 1, 2), (14, 1, 2, 4, 0)]]
VOWELS = [(320, 800), (640, 1180), (480, 1900)]


def undertow_bass(rng):
    l = Loop(16)
    for at, root, _ in held(UNDERTOW):
        for bar, part in enumerate(TALK):
            for s, up, length, rate, vowel in part:
                n = int(length * STEP * .94)
                f = hz(root + up) * (1 + .5 * np.exp(-clock(n) / .008))
                wob = .5 + .5 * np.cos(2 * np.pi * rate * np.arange(n) / (STEP * length))
                x = vco(f, n, rng, 4, 18, .4, 0, .8) + stereo(sync(f, 1.5 + 2.5 * wob, n, rng.random())) * .8
                x = np.tanh(x * 1.6)
                a, b = VOWELS[vowel]
                x = ladder(x, 250 + 3800 * wob ** 2, .4, 2.2) + band(x, a * (.7 + .5 * wob), 5) * .7 + band(x, b * (.7 + .5 * wob), 6) * .6
                x = low(np.tanh(high(x, 110) * 2.6), 8500) * .62 + stereo(np.tanh(sine(f, n) * 1.5)) * .58
                l.add(fade(x * adsr(n, .003, .4, .85, .015)[:, None], r=.01), at + bar * 16 + s)
    return ducked(l, .35, 8, .25)


def undertow_beat(rng):
    l, hall = Loop(8), Loop(8)
    k = thud(210, 48, .020, .11, .045, 1.0, 3.6)
    s1 = np.tanh(smack(rng, 184, .12, 1.0, 10500, 3.2) * 1.2)
    ghost = smack(rng, 240, .03, .5, 8000, 2.5)
    for bar in range(8):
        a = bar * 16
        for s in ([0, 3, 10] if bar % 2 == 0 else [0, 6, 7, 10]):
            l.add(k, a + s, 1.0 if s in (0, 10) else .85)
        for s in (4, 12):
            hall.add(s1, a + s, .85)
        for s, g in ((7, .20), (9, .26), (15, .24)):
            l.add(ghost, a + s, g)
        if bar % 4 == 3:
            for s, g in ((13, .35), (14, .5), (14.5, .45), (15, .65), (15.5, .6)):
                hall.add(s1[:frames(.09)], a + s, g)
    hall.send(gated(.20, rng, 6500), .09)
    l.x = np.tanh((l.x + hall.x) * 1.15)
    return l


def undertow_tops(rng):
    l = Loop(8)
    for s in range(128):
        late = .14 if s % 2 else 0
        l.add(pan(cymbal(rng, .014 if s % 8 != 6 else .12, 560, 6200, 2).mean(1), .3 * (-1) ** s), s + late, [.6, .3, .46, .36][s % 4] * rng.uniform(.8, 1.15))
        if s % 32 in (5, 14, 21, 30):
            l.add(pan(clank(rng, [300, 455, 365, 610][s % 4], .07).mean(1), .8 * (-1) ** (s // 5)), s, .34)
        if s % 64 in (24, 25, 26, 27, 56, 58, 59):         # a dial tone falls over
            m = int(STEP * .8)
            l.add(pan(fade(crushed(pulse(hz(81 + (s % 5) * 3), m, .5) * decay(m, .03), 9, 3)), rng.uniform(-1, 1)), s, .16)
    return l.send(room(.6, rng, 6500), .025)


def undertow_arp(rng):
    l = Loop(16)
    cell = [0, 7, 12, 3, 10]
    for at, root, up in held(UNDERTOW):
        for i, s in enumerate(range(0, 32, 3)):            # threes over four
            n = int(2.4 * STEP)
            m = 69 + cell[i % 5] + (up if up in (1, 3) and cell[i % 5] in (0, 12) else 0)
            x = sync(hz(m) / 2, 3.2 + 1.8 * decay(n, .07) + np.sin(2 * np.pi * (at + s) / 256), n)
            x = ladder(x * (1 + .5 * sine(hz(m) * 1.41, n)), 700 + 5200 * decay(n, .10), .5, 1.6)
            l.add(pan(fade(np.tanh(x * 1.8) * decay(n, .12), r=.02), .6 * (-1) ** i), at + s, .95)
            l.add(pan(fade(np.tanh(x * 1.8) * decay(n, .05), r=.02), -.6 * (-1) ** i), at + s + 1, .4)
    l.x = high(l.x, 240)
    ducked(l, .30, 8, .4)
    return l.send(echo_ir(STEP * 4, .5, 5), .30).send(room(2.2, rng, 4500), .035)


UNDERTOW_LEAD = [
    [(0, 76, 3), (3, 75, 3), (6, 76, 2), (8, 81, 6), (16, 79, 3), (19, 76, 3), (22, 75, 2), (24, 72, 7)],
    [(0, 76, 3), (3, 75, 3), (6, 76, 2), (8, 84, 6), (16, 82, 3), (19, 81, 3), (22, 76, 2), (24, 81, 7)],
    [(0, 77, 3), (3, 76, 3), (6, 77, 2), (8, 84, 6), (16, 81, 3), (19, 77, 3), (22, 76, 2), (24, 72, 7)],
    [(0, 77, 3), (3, 82, 3), (6, 86, 2), (8, 82, 6), (16, 77, 3), (19, 74, 3), (22, 77, 2), (24, 82, 7)],
    [(0, 88, 3), (3, 87, 3), (6, 88, 2), (8, 81, 6), (16, 84, 3), (19, 81, 3), (22, 79, 2), (24, 76, 7)],
    [(0, 79, 3), (3, 84, 3), (6, 88, 2), (8, 91, 6), (16, 88, 3), (19, 84, 3), (22, 83, 2), (24, 79, 7)],
    [(0, 82, 3), (3, 86, 3), (6, 89, 2), (8, 86, 6), (16, 82, 3), (19, 81, 3), (22, 77, 2), (24, 74, 7)],
    [(0, 76, 3), (3, 80, 3), (6, 83, 2), (8, 88, 6), (16, 86, 3), (19, 83, 3), (22, 80, 2), (24, 76, 7)],
]


def undertow_hype(rng):
    l = Loop(16)
    notes = [(i * 32 + s, m - 12, d) for i, p in enumerate(UNDERTOW_LEAD) for s, m, d in p]
    f, g, age = glide(notes, 16, .035, .010, .10, .004, .35, .8, .03)
    talk = .5 + .5 * np.cos(2 * np.pi * age / (STEP * 2 / SR))
    x = vco(f, l.n, rng, 4, 20, .5, 0, .9) + pan(sync(f, 1.4 + 1.8 * talk, l.n), 0) * .8
    x = np.tanh(ladder(x, 1500 + 6500 * talk * np.exp(-age / .8), .35, 2.0) * 2.2) * g[:, None]
    l.x += high(x, 260) * .62
    for at, root, _ in held(UNDERTOW):                    # torn chords around the snare
        for s, d in ((0, 2), (3, 1), (10, 2), (16, 2), (22, 1), (23, 1), (26, 2), (30, 2)):
            n = int(d * .85 * STEP)
            y = np.tanh(sum(vco(hz(root + 12 + m), n, rng, 3, 18, 0, 0, 1) for m in (0, 7, 12)))
            y = np.tanh(ladder(y, 900 + 8000 * decay(n, .10), .3, 1.6) * 2.4)
            l.add(fade(high(y, 160) * adsr(n, .002, .3, .7, .015)[:, None]), at + s, .42)
    for bar in (0, 4, 8, 12):
        l.add(cymbal(rng, .55, 350, 3400, 1.2), bar * 16, .55)
    ducked(l, .30, 8, .35)
    return l.send(echo_ir(STEP * 3, .45, 5), .20).send(room(1.9, rng, 5500), .03)


# Kernel: the machine room.

def kernel_atmos(rng):
    l = Loop(16)
    for at, root, up in held(KERNEL):
        n = 2 * BAR + frames(.4)
        for m in (root + 12, root + 19, root + 24):
            x = np.tanh(vco(hz(m), n, rng, 3, 15, .4, 0, 1, 5) * 1.5)
            l.add(high(low(x, 620, 1.2), 110) * adsr(n, .15, 1, 1, .4)[:, None], at, .4)
        x = band(noise(n, rng), 1400, 1.5)                 # steam, cut into eighths
        chop = np.where((np.arange(n) // (STEP * 2)) % 2 == 1, 1.0, .12)
        l.add(x * np.convolve(chop, np.ones(300) / 300, "same")[:, None] * adsr(n, .02, 1, 1, .4)[:, None], at, .30)
    for k in range(7):                                    # doors, far away
        l.add(pan(low(clank(rng, 110 + 24 * (k % 3), .35).mean(1), 1500), rng.uniform(-.9, .9)), k * 37 + 5, .55)
    ducked(l, .5)
    return l.send(room(3.6, rng, 3400), .06)


HAMMER = [0, 0, 12, 0, 0, 0, 12, 0, 0, 0, 12, 0, 0, 10, 12, 0]


def kernel_bass(rng):
    l = Loop(16)
    for at, root, _ in held(KERNEL):
        for s in range(32):
            if s % 4 == 0:
                continue
            up = HAMMER[s % 16] if s < 28 else [0, 1, 3, 1][s % 4]
            n = int(.82 * STEP)
            f = hz(root + up)
            x = vco(f, n, rng, 2, 9, .8, 0, .3).mean(1) + sine(f, n, 0, 3.5 * decay(n, .03) * sine(f * 2, n)) * .8
            x = ladder(x, 420 + (7000 if up == 12 else 3600) * decay(n, .05), .5, 3.0)
            x = np.tanh(high(x, 100) * 3.6) * .62
            x = low(x, 8500) + np.tanh(sine(f if up != 12 else f / 2, n) * 1.8) * .62
            l.add(fade(x * adsr(n, .002, .10, .55, .012), r=.008), at + s, [0, .85, 1.0, .9][s % 4])
    return ducked(l, .6, 4, .45)


def kernel_beat(rng):
    l, hall = Loop(8), Loop(8)
    k = thud(260, 46, .017, .10, .05, 1.6, 6.0)
    c = np.tanh(smack(rng, 205, .08, .35, 12000, 4) * 1.3)
    plate = clank(rng, 260, .14)
    for bar in range(8):
        a = bar * 16
        for s in (0, 4, 8, 12):
            l.add(k, a + s)
            hall.add(k, a + s, .30)
        for s in (4, 12):
            l.add(c, a + s, 1.0)
        l.add(plate, a + (7 if bar % 2 else 11), .30)
        if bar % 4 == 3:
            for s in (13, 14, 15):
                l.add(k, a + s, .7)
    rumble = hall.send(room(.9, rng, 700, .02, 38), .09).x
    l.x = np.tanh((l.x + rumble * pump(l.n, .85)) * 1.2)
    return l


def kernel_tops(rng):
    l = Loop(8)
    for s in range(128):
        if s % 4 == 2:
            l.add(cymbal(rng, .11, 640, 6000, 2.5), s, .85)
        l.add(cymbal(rng, .010, 700, 7500, 2), s, [.5, .4, .3, .45][s % 4])
        if s % 16 in (3, 6, 9, 14):
            l.add(pan(clank(rng, 740 if s % 32 < 16 else 880, .03).mean(1), .6 * (-1) ** (s // 3)), s, .30)
        if s % 32 in (15, 31):
            m = STEP
            z = crushed(noise(m, rng), 5, 3) * np.where((np.arange(m) // (m // 4)) % 2, 0, 1)[:, None]
            l.add(fade(high(z, 1800)), s, .35)
    return l.send(room(.4, rng, 8000), .02)


ACID = [(0, 1), (12, 0), (0, 0), (3, 1), (0, 0), (12, 1), (10, 0), (0, 0), (1, 1), (0, 0), (15, 1), (12, 0), (0, 0), (13, 1), (12, 0), (3, 0)]


def kernel_arp(rng):
    """The acid line, one voice from start to end, through a filter close to screaming."""
    l = Loop(16)
    n = l.n
    f, c, g = np.empty(n), np.empty(n), np.empty(n)
    last = hz(57.0)
    for s in range(256):
        a = s * STEP
        t = clock(STEP)
        up, accent = ACID[(s * 3) % 16 if s % 64 >= 48 else s % 16]
        to = hz(57 + up)
        slide = s % 16 in (6, 11, 14)
        f[a:a + STEP] = to + (last - to) * np.exp(-t / (.03 if slide else .001))
        sweep = .5 - .5 * np.cos(2 * np.pi * s / 128)
        c[a:a + STEP] = 420 + 1300 * sweep + (2200 + 4200 * accent) * (.4 + .6 * sweep) * np.exp(-t / (.10 if accent else .05))
        g[a:a + STEP] = (.7 + .3 * accent) * adsr(STEP, .002, .15, .55, .001 if slide else .02)
        last = to
    raw = saw(f, n) * .8 + pulse(f, n, .5) * .4
    pad = SR // 2
    x = ladder(np.concatenate([raw[-pad:], raw]), np.concatenate([c[-pad:], c]), .86, 1.6)[pad:]
    x = np.tanh(x * 4.5) * g
    l.x = circular(stereo(x), lambda y: high(y, 200)) * pump(n, .35)
    return l.send(echo_ir(STEP * 3, .5, 5), .24).send(room(1.3, rng, 5000), .02)


def kernel_hype(rng):
    l = Loop(16)
    riffs = [[(0, 69, 3), (3, 69, 3), (6, 72, 2), (8, 69, 6), (16, 70, 3), (19, 69, 3), (22, 67, 2), (24, 69, 7)],
             [(0, 69, 3), (3, 69, 3), (6, 76, 2), (8, 75, 6), (16, 74, 3), (19, 72, 3), (22, 70, 2), (24, 69, 7)]]
    for i, (at, root, up) in enumerate(held(KERNEL)):
        for s, note, length in riffs[i % 2]:
            n = int(length * STEP * .95)
            bend = hz(note + (up if up in (1, 3) else 0) - 9 * decay(n, .04))        # the hoover falls into its note
            x = vco(bend, n, rng, 5, 22, .6, .4, 1) + pan(sync(bend, 1.5 + 1.2 * decay(n, .15), n), 0) * .7
            x = np.tanh(ladder(np.tanh(x), 1400 + 7500 * decay(n, .25), .3, 1.8) * 2.4)
            l.add(fade(high(x, 220) * adsr(n, .004, .4, .75, .04)[:, None]), at + s, .55)
        n = 2 * BAR                                       # the alarm of the building itself
        t = np.arange(n) / n
        x = ladder(vco(hz(81 + 7 * np.abs(2 * ((t * 4) % 1) - 1)), n, rng, 2, 10, .5), 2600, .4, 1.6)
        l.add(fade(high(x, 500), a=.01, r=.01), at, .10 if i % 2 else .05)
    for s in range(2, 256, 4):
        l.add(cymbal(rng, .16, 420, 4500, 2), s, .28)
    for bar in (0, 4, 8, 12):
        l.add(cymbal(rng, .5, 370, 3600, 1.4), bar * 16, .6)
    ducked(l, .5)
    return l.send(echo_ir(STEP * 3, .4, 4), .15).send(room(1.5, rng, 6000), .03)


# Warden: half time and huge. For bosses.

def warden_atmos(rng):
    l = Loop(16)
    for at, root, up in held(WARDEN):
        n = 2 * BAR + frames(1.0)
        top = 72 if up not in (1, -5) else 74 if up == 1 else 71
        for m in (root + 12, root + 19, root + 24, top):       # men's voices, too many of them
            x = vco(hz(m), n, rng, 4, 17, 0, 0, 1, 7)
            sung = sum(band(x, h, 5) * g for h, g in ((330, 1), (700, .9), (2450, .4)))
            l.add(sung * adsr(n, .35, 1, 1, 1.0)[:, None], at, .55)
        x = np.tanh(vco(hz(root), n, rng, 3, 14, .4, 0, .6) * 1.8)
        l.add(low(high(x, 70), 360) * adsr(n, .1, 1, 1, 1.0)[:, None], at, .5)
    ducked(l, .25, 8, .4)
    return l.send(room(4.8, rng, 3400), .07)


# step, up, length: short ones are choked
CHUG = [(0, 0, 3), (3, 0, .8), (4, 0, .8), (6, 0, 1.6), (8, 0, 3), (11, 0, .8), (12, 1, 1.8), (14, 0, 1.8),
        (16, 0, 3), (19, 0, .8), (20, 0, .8), (22, 0, .8), (23, 0, .8), (24, 3, 1.8), (26, 1, 1.8), (28, 0, 3.8)]


def warden_bass(rng):
    l = Loop(16)
    for at, root, _ in held(WARDEN):
        for s, up, length in CHUG:
            n = int(length * STEP * .95)
            f = hz(root + up)
            x = vco(f, n, rng, 4, 14, .4, 0, .6) + vco(f * 1.4983, n, rng, 2, 9, 0, 0, .9) * .55 + stereo(sync(f, 1.5 + decay(n, .1), n)) * .5
            short = length < 1
            x = ladder(np.tanh(x * 1.5), 450 + (3000 if short else 6500) * decay(n, .05 if short else .22), .25, 2.6)
            x = low(np.tanh(high(x, 95) * 3.4), 8000) * .62 + stereo(np.tanh(sine(f, n) * 1.7)) * .60
            l.add(fade(x * adsr(n, .002, .5, .8, .02)[:, None], r=.012), at + s)
    return ducked(l, .30, 8, .25)


def warden_beat(rng):
    l, hall = Loop(8), Loop(8)
    k = thud(200, 43, .022, .17, .06, 1.1, 4.5, .6)
    big = np.tanh(smack(rng, 150, .22, 1.2, 9500, 3.2) * 1.2)
    plate = clank(rng, 180, .22)
    for bar in range(8):
        a = bar * 16
        for s in ([0, 3, 6, 11] if bar % 2 == 0 else [0, 4, 6, 14]):
            l.add(k, a + s, 1.0 if s == 0 else .85)
        hall.add(big, a + 8, 1.0)
        hall.add(plate, a + 8, .30)
        if bar % 4 == 1:
            hall.add(plate, a + 14, .35)
        if bar % 4 == 3:                                   # both feet, then the whole rack
            for s in range(10, 16):
                l.add(k, a + s, .62)
            for i, s in enumerate((12, 13, 14, 15)):
                hall.add(drumtom(50 - 3 * i, rng, .2), a + s, .8)
    hall.send(gated(.42, rng, 5500), .10).send(room(1.6, rng, 4500), .03)
    l.x = np.tanh((l.x + hall.x) * 1.15)
    return l


def warden_tops(rng):
    l = Loop(8)
    for s in range(128):
        l.add(cymbal(rng, .013 if s % 4 else .07, 500, 6000, 2), s, [.75, .28, .42, .3][s % 4])
        if s % 8 == 0:                                     # the clock on the wall
            l.add(pan(clank(rng, [980, 735][(s // 8) % 2], .035).mean(1), [-.5, .5][(s // 8) % 2]), s, .42)
        if s % 32 in (11, 27, 30):
            l.add(pan(clank(rng, 233, .12).mean(1), rng.uniform(-.8, .8)), s, .30)
    return l.send(room(1.0, rng, 6500), .035)


def warden_arp(rng):
    l = Loop(16)
    cell = [12, 0, 13, 0, 12, 0, 7, 0, 12, 0, 15, 0, 13, 12, 7, 6]
    for at, root, up in held(WARDEN):
        for s in range(32):                                # machine strings, sawing
            n = int(.8 * STEP)
            m = 57 + cell[s % 16] + (up if up in (1, -2) and cell[s % 16] in (0, 12) else 0)
            x = vco(hz(m), n, rng, 4, 13, .3, 0, .9) + stereo(sync(hz(m), 2 + decay(n, .04), n, rng.random())) * .4
            x = np.tanh(ladder(x, 1000 + 6500 * decay(n, .06), .3, 1.6) * 1.8) * adsr(n, .003, .07, .4, .02)[:, None]
            l.add(fade(high(x, 230)), at + s, 1.0 if s % 16 in (0, 2, 6, 10, 12) else .55)
    return l.send(echo_ir(STEP * 2, .4, 4), .18).send(room(1.8, rng, 5000), .035)


WARDEN_LEAD = [
    [(0, 81, 11), (12, 82, 4), (16, 81, 8), (24, 76, 7)], [(0, 84, 11), (12, 82, 4), (16, 81, 15)],
    [(0, 81, 11), (12, 84, 4), (16, 89, 8), (24, 84, 7)], [(0, 86, 11), (12, 89, 4), (16, 86, 8), (24, 82, 7)],
    [(0, 88, 11), (12, 89, 4), (16, 88, 8), (24, 81, 7)], [(0, 86, 11), (12, 83, 4), (16, 79, 8), (24, 86, 7)],
    [(0, 84, 7), (8, 81, 7), (16, 89, 8), (24, 88, 7)], [(0, 88, 7), (8, 83, 7), (16, 80, 7), (24, 76, 4), (28, 80, 4)],
]


def warden_hype(rng):
    l = Loop(16)
    notes = [(i * 32 + s, m - 12, d) for i, p in enumerate(WARDEN_LEAD) for s, m, d in p]
    f, g, age = glide(notes, 16, .045, .012, .22, .006, .6, .85, .06)
    x = vco(f, l.n, rng, 4, 15, .5, 0, .9) + vco(f / 2, l.n, rng, 3, 15, 0, 0, .9) * .8 + pan(sync(f, 1.5 + 1.8 * np.exp(-age / .3), l.n), 0) * .7
    x = np.tanh(ladder(x, 2000 + 7500 * np.exp(-age / .6), .22, 1.8) * 2.2) * g[:, None]
    l.x += high(x, 200) * .62
    for at, root, _ in held(WARDEN):
        for s, d in ((0, 7), (8, 4), (12, 4), (16, 7), (24, 2), (26, 2), (28, 4)):
            n = int(d * .92 * STEP)
            y = np.tanh(sum(vco(hz(root + 12 + m), n, rng, 3, 16, 0, 0, 1) for m in (0, 7, 12)))
            y = np.tanh(ladder(y, 900 + 7500 * decay(n, .28), .2, 1.6) * 2.4)
            l.add(fade(high(y, 130) * adsr(n, .003, .6, .75, .04)[:, None]), at + s, .45)
    for bar in range(0, 16, 2):
        l.add(cymbal(rng, .7, 330, 3200, 1.3), bar * 16, .6)
    ducked(l, .22, 8, .35)
    return l.send(echo_ir(STEP * 3, .4, 4), .16).send(room(2.4, rng, 5000), .04)


def common_danger(rng):
    """A heart, a clock that gets louder every beat, and a two-tone horn."""
    l = Loop(4)
    heart = thud(60, 46, .03, .07, .02, .1, 1.6, .3)
    for beat in range(16):
        l.add(heart, beat * 4, 1)
        l.add(heart, beat * 4 + 1.4, .65)
    for s in range(64):
        n = frames(.05)
        x = sine(hz([98, 94][s % 2]), n) * decay(n, .010)
        l.add(pan(fade(x), .5 * (-1) ** s), s, .12 + .26 * (s % 16) / 16)
    for bar in range(4):
        for k, m in enumerate((57, 58)):
            n = int(3.4 * STEP)
            x = ladder(vco(hz(m), n, rng, 3, 12, .4), 500 + 1500 * np.sin(np.pi * np.arange(n) / n), .4, 3.0)
            l.add(fade(x * adsr(n, .05, 1, 1, .15)[:, None]), bar * 16 + k * 4, .20)
    return l.send(room(1.4, rng, 4500), .03)


# Loudness of every layer, in dB RMS, for a full mix with the weight of a mastered track.
LEVELS = {"atmos": -28.0, "bass": -18.5, "beat": -18.0, "tops": -30.0, "arp": -27.0, "hype": -22.5, "danger": -25.0}
SECTORS = ["skyline", "undertow", "kernel", "warden"]
LAYERS = ["atmos", "bass", "beat", "tops", "arp", "hype"]
ALL = [f"{s}_{l}" for s in SECTORS for l in LAYERS] + ["common_danger"]
AIR = {"bass": 0.8, "beat": 0.5, "arp": 0.9, "hype": 0.9}    # so it cuts through on a phone speaker


def render(name, out):
    layer = name.split("_")[1]
    x = globals()[name](np.random.default_rng(zlib.crc32(name.encode()))).x
    x = x - x.mean(0)
    x = warm(x / np.percentile(np.abs(x), 99.8), 1.0)        # just touching the tape
    if layer in AIR:
        x = x + AIR[layer] * circular(x, lambda y: high(y, 2600))
    x -= x.mean(0)
    x = x * 10 ** ((LEVELS[layer] - rms_db(x)) / 20)
    if not np.isfinite(x).all():
        raise ValueError(name)
    sf.write(Path(out) / f"{name}.wav", x, SR, subtype="PCM_24")
    return f"{name:18} bars {len(x) / BAR:g}  peak {np.abs(x).max():.2f}"


if __name__ == "__main__":
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    wanted = sys.argv[2:] or ALL
    with ProcessPoolExecutor(4) as pool:
        for line in pool.map(render, wanted, [out] * len(wanted)):
            print(line, flush=True)
