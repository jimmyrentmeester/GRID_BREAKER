#!/usr/bin/env python3
"""The adaptive soundtrack: outrun. Four sectors of six layers, plus one danger layer.

skyline   the coast road: pulsing octave bass, gated snare, gliding lead
undertow  the side streets: electro beat, a bass that slinks, a lead with a throat
kernel    the chase: a sequencer that never lifts its foot
warden    half time and huge, for bosses

All loops share tempo (108 BPM) and key (A minor), so any layer of any sector fits any
other, and the pentatonic sound effects are always in tune.

    python3 music.py OUT_DIR [name...]        # 24-bit WAV, one per layer, exactly N bars
"""
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
import soundfile as sf

from analog import *

# Two bars each: bass note and chord, voiced close together so they move little.
SKYLINE = [(33, [57, 60, 64, 71]), (29, [57, 60, 64, 65]), (38, [57, 62, 65, 72]), (28, [55, 59, 62, 64]),
           (33, [57, 60, 64, 71]), (29, [57, 60, 65, 69]), (31, [55, 59, 62, 69]), (28, [55, 59, 64, 69])]
UNDERTOW = [(33, [57, 60, 64, 67]), (28, [55, 59, 64, 67]), (29, [57, 60, 65, 69]), (38, [57, 62, 65, 69]),
            (33, [57, 60, 64, 67]), (31, [55, 59, 62, 67]), (38, [57, 60, 62, 65]), (28, [55, 59, 62, 64])]
KERNEL = [(33, [57, 60, 64, 69]), (33, [57, 60, 64, 67]), (29, [57, 60, 65, 69]), (31, [55, 59, 62, 67]),
          (33, [57, 60, 64, 69]), (36, [55, 60, 64, 67]), (38, [57, 62, 65, 69]), (28, [55, 59, 64, 67])]
WARDEN = [(33, [57, 60, 64, 69]), (29, [57, 60, 65, 69]), (34, [58, 62, 65, 70]), (28, [55, 59, 64, 67]),
          (33, [57, 60, 64, 69]), (29, [57, 60, 65, 69]), (34, [58, 62, 65, 70]), (28, [55, 59, 62, 64])]


def held(progression):
    for i, (root, chord) in enumerate(progression):
        yield i * 32, root, chord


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


# Skyline: the coast road.

def skyline_atmos(rng):
    l = Loop(16)
    for at, root, chord in held(SKYLINE):
        n = 32 * STEP + frames(.9)
        for k, m in enumerate(chord):
            x = vco(hz(m), n, rng, 2, 9, .55, 0, .8)
            x = low(x, 1300 + 1500 * np.sin(np.pi * np.arange(n) / n) ** 2, .8)
            l.add(high(x, 170) * adsr(n, .35, 1, 1, .9)[:, None], at, .5)
    l.x = chorus(l.x, .5, 1.2, 1.0)
    ducked(l, .30)
    return l.send(room(2.8, rng, 5000), .045)


def skyline_bass(rng):
    l = Loop(16)
    line = [0, 0, 12, 0, 0, 12, 0, 12, 0, 0, 12, 0, 0, 12, 7, 12]
    for at, root, _ in held(SKYLINE):
        for s in range(32):
            up = line[s % 16]
            n = int(.86 * STEP)
            f = hz(root + up)
            x = vco(f, n, rng, 2, 6, .45, 0, 0).mean(1)
            hit = 1.0 if s % 4 == 2 else .75 if up else .55
            swell = .75 + .35 * np.sin(2 * np.pi * (at + s) / 128)
            x = ladder(x, 260 + (1500 + 4200 * hit) * swell * decay(n, .085), .45, 1.7)
            x = np.tanh(x * 1.6) * .8 + sine(hz(root), n) * .45
            l.add(fade(x * adsr(n, .002, .18, .55, .015), r=.01), at + s, .8 + .2 * hit)
    return ducked(l, .55, 4, .5)


def skyline_beat(rng):
    l, plate = Loop(8), Loop(8)
    k, s1 = thud(170, 50, .020, .11, .035, .7, 1.8), smack(rng, 196, .10, .9, 9500)
    for bar in range(8):
        a = bar * 16
        for s in [0, 4, 8, 12] + ([14] if bar % 4 == 1 else []):
            l.add(k, a + s, 1.0 if s != 14 else .7)
        for s in (4, 12):
            l.add(s1, a + s, .75)
            plate.add(s1, a + s, 1)
        if bar == 3:
            for s, m in ((14, 50), (15, 45)):
                plate.add(drumtom(m, rng), a + s, .5)
        if bar == 7:
            for i, m in enumerate((57, 57, 52, 52, 48, 45)):
                x = drumtom(m, rng)
                l.add(x, a + 10 + i, .8)
                plate.add(x, a + 10 + i, .6)
    l.add(cymbal(rng, .55, 420, 4000), 0, .5)              # a crash where the loop, and a new track, begins
    l.x += convolve(plate.x, gated(.24, rng), circular=True) * .11
    return l


def skyline_tops(rng):
    l = Loop(8)
    for s in range(128):
        l.add(pan(cymbal(rng, .016 if s % 4 != 2 else .060).mean(1), .25), s, [.65, .32, .8, .36][s % 4] * rng.uniform(.88, 1.08))
        if s % 32 in (7, 23, 30):                         # the electric clap answers off the beat
            x = band(noise(frames(.16), rng), 1300, 1.2) * decay(frames(.16), .035)[:, None]
            l.add(fade(x), s, .7)
        if s % 16 == 10:
            l.add(pan(drumtom(69, rng, .05).mean(1), -.6), s, .22)
    return l.send(room(.5, rng, 8000), .02)


def skyline_arp(rng):
    l = Loop(16)
    order = [0, 1, 2, 3, 4, 3, 2, 1, 0, 2, 1, 3, 2, 4, 3, 5]
    for at, _, chord in held(SKYLINE):
        keys = chord + [chord[0] + 12, chord[1] + 12]
        for s in range(32):
            n = int(1.25 * STEP)
            x = vco(hz(keys[order[s % 16]] + 12), n, rng, 1, 0, .9, 0, 0, 2).mean(1)
            open_ = 700 + 2600 * (.5 - .5 * np.cos(2 * np.pi * (at + s) / 256))
            x = ladder(x, 700 + 2.2 * open_ * decay(n, .11) * (1.3 if s % 4 == 0 else 1), .5, 1.0)
            l.add(pan(fade(x * decay(n, .11), r=.02), .35 * (-1) ** s), at + s, 1.0 if s % 4 == 0 else .75)
    l.x = chorus(l.x, .8, .8, .7)
    ducked(l, .30)
    return l.send(echo_ir(STEP * 3, .55, 6), .40).send(room(1.8, rng, 6500), .025)


SKYLINE_LEAD = [
    [(0, 76, 10), (10, 74, 2), (12, 72, 4), (16, 76, 14)], [(0, 81, 10), (10, 79, 2), (12, 76, 4), (16, 77, 8), (24, 76, 6)],
    [(0, 77, 10), (10, 76, 2), (12, 74, 4), (16, 81, 14)], [(0, 79, 10), (10, 78, 2), (12, 79, 4), (16, 83, 8), (24, 79, 6)],
    [(0, 84, 10), (10, 83, 2), (12, 81, 4), (16, 76, 14)], [(0, 81, 6), (6, 84, 6), (12, 81, 4), (16, 77, 8), (24, 81, 6)],
    [(0, 83, 10), (10, 81, 2), (12, 79, 4), (16, 74, 8), (24, 79, 6)], [(0, 76, 6), (6, 79, 6), (12, 83, 4), (16, 88, 15)],
]


def skyline_hype(rng):
    l = Loop(16)
    notes = [(i * 32 + s, m, d) for i, p in enumerate(SKYLINE_LEAD) for s, m, d in p]
    f, g, age = glide(notes, 16, .045)
    x = vco(f, l.n, rng, 3, 10, .5, 0, .6)
    x = ladder(x, 2400 + 7000 * np.exp(-age / .4), .22, 1.2) * g[:, None]
    l.x += high(x, 240) * .9
    for at, root, chord in held(SKYLINE):                   # brass stabs under it
        for s in (0, 6, 12, 16, 22, 27):
            n = int(2.4 * STEP)
            y = sum(vco(hz(m), n, rng, 2, 10, .3, 0, .9) for m in chord[:3] + [chord[0] + 12]) / 2
            y = ladder(y, 500 + 7500 * np.minimum(1, clock(n) / .012) * decay(n, .15), .2, .9)
            l.add(fade(high(y, 200) * adsr(n, .003, .2, .4, .05)[:, None]), at + s, .55)
    for bar in (0, 8):
        l.add(cymbal(rng, .55, 420, 4200), bar * 16, .7)
    ducked(l, .28)
    return l.send(echo_ir(STEP * 3, .5, 5), .26).send(room(2.4, rng, 6500), .035)


# Undertow: the side streets. An electro beat with holes in it.

def undertow_atmos(rng):
    l = Loop(16)
    for at, root, chord in held(UNDERTOW):
        n = 2 * BAR + frames(1.2)
        for m in chord:
            x = vco(hz(m), n, rng, 2, 13, .5, 0, .9, 5)
            x = low(x, 800 + 1100 * np.sin(np.pi * np.arange(n) / n) ** 2, .9)
            l.add(high(x, 160) * adsr(n, .7, 1, 1, 1.2)[:, None], at, .5)
        x = sine(hz(chord[-1] + 12), n, 0, .8 * sine(hz(chord[-1] + 12) * 2, n))       # a thin glass string on top
        l.add(pan(x * adsr(n, 1.4, 1, 1, 1.2), rng.uniform(-.5, .5)), at, .10)
    for k in range(6):                                    # tyres on a wet road
        n = frames(3.2)
        p = np.arange(n) / n
        x = band(noise(n, rng, False), 500 + 900 * np.sin(np.pi * p), .9) * np.sin(np.pi * p) ** 2
        side = np.clip(2 * p - 1, -1, 1) * (-1) ** k
        l.add(np.stack([x * (1 - side) / 2, x * (1 + side) / 2], 1), k * 42 + 5, .75)
    l.x = chorus(l.x, .4, 1.4, 1.0)
    ducked(l, .22, 8, .4)
    return l.send(room(3.6, rng, 4000), .055)


# step, up, length
SLINK = [[(0, 0, 2.5), (3, 0, 1), (6, 12, 1), (7, 10, 1), (8, 0, 1.5), (11, 0, 1), (13, 7, 1), (14, 10, 2)],
         [(0, 0, 2.5), (3, 0, 1), (6, 12, 1), (7, 15, 1), (8, 12, 1.5), (10, 10, 1), (11, 7, 1), (13, 3, 1), (14, 0, 1), (15, -2, 1)]]


def undertow_bass(rng):
    l = Loop(16)
    for at, root, _ in held(UNDERTOW):
        for bar, part in enumerate(SLINK):
            for s, up, length in part:
                n = int(length * STEP * .92)
                f = hz(root + up) * (1 + .03 * np.exp(-clock(n) / .02))
                x = vco(f, n, rng, 2, 7, .7, .25, 0).mean(1) + sine(f, n, 0, 2.6 * decay(n, .06) * sine(f, n)) * .7
                x = ladder(x, 280 + (5600 if up > 6 else 3400) * decay(n, .13), .55, 1.8)
                x = np.tanh(x * 1.8) * .8 + sine(f if up < 12 else f / 2, n) * .5
                l.add(fade(x * adsr(n, .002, .3, .65, .02), r=.012), at + bar * 16 + s, .9)
    return ducked(l, .30, 8, .3)


def undertow_beat(rng):
    l, plate = Loop(8), Loop(8)
    k, s1 = thud(160, 49, .022, .13, .04, .7, 2.0), smack(rng, 188, .10, .9, 9500)
    claps = band(noise(frames(.2), rng), 1400, 1.0) * decay(frames(.2), .04)[:, None] * 1.8
    for bar in range(8):
        a = bar * 16
        for s in ([0, 3, 10] if bar % 2 == 0 else [0, 6, 10, 13]):
            l.add(k, a + s, 1.0 if s in (0, 10) else .8)
        for s in (4, 12):
            l.add(s1, a + s, .7)
            plate.add(s1, a + s, 1)
            l.add(fade(claps), a + s, .5)
        if bar % 2:
            plate.add(drumtom(48, rng, .12), a + 7, .5)
        if bar % 4 == 3:
            for i, (s, m) in enumerate(((10, 60), (11, 57), (13, 52), (14, 48), (15, 45))):
                x = drumtom(m, rng)
                l.add(x, a + s, .7)
                plate.add(x, a + s, .5)
    l.add(cymbal(rng, .55, 420, 4000), 0, .5)              # a crash where the loop, and a new track, begins
    l.x += convolve(plate.x, gated(.22, rng, 6500), circular=True) * .10
    return l


def undertow_tops(rng):
    l = Loop(8)
    for s in range(128):
        late = .12 if s % 2 else 0
        l.add(pan(cymbal(rng, .015 if s % 8 != 6 else .10).mean(1), .3 * (-1) ** s), s + late, [.7, .3, .55, .4][s % 4] * rng.uniform(.8, 1.12))
        if s % 16 in (2, 5, 10, 13):                       # the cowbell of a cheap drum machine
            n = frames(.16)
            x = band(pulse(562, n, .5) + pulse(845, n, .5), 1700, 1.2) * decay(n, .035)
            l.add(pan(fade(x), .55 * (-1) ** (s // 5)), s, .26)
    return l.send(echo_ir(STEP * 3, .35, 3), .10).send(room(.6, rng, 8000), .02)


def undertow_arp(rng):
    l = Loop(16)
    for at, _, chord in held(UNDERTOW):
        keys = [chord[0], chord[2], chord[1] + 12, chord[3], chord[2] + 12]
        for i, s in enumerate(range(0, 32, 3)):            # threes over four
            n = int(2.6 * STEP)
            x = vco(hz(keys[i % 5] + 12), n, rng, 2, 8, .8, 0, .3, 2).mean(1)
            x = ladder(x, 800 + (3200 + 2200 * np.sin(np.pi * (at + s) / 256)) * decay(n, .16), .5, 1.0) * decay(n, .20)
            l.add(pan(fade(x, r=.03), .5 * (-1) ** i), at + s, .95)
            l.add(pan(fade(x, r=.03), -.5 * (-1) ** i), at + s + 1.5, .30)
    l.x = chorus(l.x, .7, 1, .8)
    ducked(l, .22, 8, .4)
    return l.send(echo_ir(STEP * 4, .5, 6), .36).send(room(2.4, rng, 5500), .035)


UNDERTOW_LEAD = [
    [(0, 76, 3), (3, 79, 3), (6, 81, 8), (16, 79, 3), (19, 76, 3), (22, 74, 9)], [(0, 74, 3), (3, 76, 3), (6, 79, 8), (16, 76, 3), (19, 74, 3), (22, 71, 9)],
    [(0, 72, 3), (3, 76, 3), (6, 81, 8), (16, 84, 3), (19, 81, 3), (22, 77, 9)], [(0, 77, 3), (3, 81, 3), (6, 86, 8), (16, 84, 3), (19, 81, 3), (22, 82, 9)],
    [(0, 88, 3), (3, 86, 3), (6, 84, 8), (16, 81, 3), (19, 79, 3), (22, 76, 9)], [(0, 86, 3), (3, 84, 3), (6, 83, 8), (16, 79, 3), (19, 83, 3), (22, 86, 9)],
    [(0, 84, 3), (3, 81, 3), (6, 77, 8), (16, 81, 3), (19, 84, 3), (22, 86, 9)], [(0, 83, 3), (3, 79, 3), (6, 76, 8), (16, 79, 3), (19, 83, 3), (22, 88, 9)],
]


def undertow_hype(rng):
    l = Loop(16)
    notes = [(i * 32 + s, m, d) for i, p in enumerate(UNDERTOW_LEAD) for s, m, d in p]
    f, g, age = glide(notes, 16, .040, .007, .20, .006, .4, .8, .05)
    talk = 1.7 + 1.5 * np.exp(-age / .22)
    x = vco(f, l.n, rng, 3, 10, .4, 0, .6) + pan(sync(f, talk, l.n), 0) * .55         # half string machine, half throat
    l.x += high(ladder(x, 2000 + 7000 * np.exp(-age / .45), .28, 1.2) * g[:, None], 240) * .9
    for at, root, chord in held(UNDERTOW):
        for s, d in ((3, 1.5), (6, 2.5), (14, 1.5), (19, 1.5), (22, 2.5), (30, 1.5)):
            n = int(d * STEP)
            y = sum(vco(hz(m), n, rng, 2, 10, .3, 0, .9) for m in chord + [chord[0] + 12]) / 2.2
            y = ladder(y, 500 + 7500 * np.minimum(1, clock(n) / .010) * decay(n, .13), .25, 1.0)
            l.add(fade(high(y, 200) * adsr(n, .003, .2, .5, .04)[:, None]), at + s, .60)
    for bar in (0, 8):
        l.add(cymbal(rng, .55, 420, 4200), bar * 16, .7)
    ducked(l, .22, 8, .4)
    return l.send(echo_ir(STEP * 3, .5, 5), .26).send(room(2.4, rng, 6000), .035)


# Kernel: the chase. The sequencer never lifts its foot.

def kernel_atmos(rng):
    l = Loop(16)
    for at, root, chord in held(KERNEL):
        n = 2 * BAR + frames(.5)
        for m in chord:
            x = vco(hz(m), n, rng, 3, 14, .4, 0, 1, 4)
            x = low(x, 1200 + 900 * np.sin(2 * np.pi * np.arange(n) / (BAR / 2)), 1.0)      # the filter breathes with the beat
            l.add(high(x, 180) * adsr(n, .06, 1, 1, .5)[:, None], at, .45)
    for k in range(4):                                    # sirens in the mirror
        n = frames(4.0)
        t = clock(n)
        x = ladder(vco(hz(76) * 2 ** (.22 * np.sin(2 * np.pi * .5 * t)), n, rng, 2, 10, .4), 1700, .4) * (np.sin(np.pi * t / 4) ** 2)[:, None]
        l.add(x, 40 + k * 64, .16)
    l.x = chorus(l.x, .6, 1.1, 1.0)
    ducked(l, .45)
    return l.send(room(2.6, rng, 4500), .045)


CHASE = [0, 0, 12, 0, 0, 12, 0, 0, 12, 0, 0, 12, 0, 10, 12, 7]


def kernel_bass(rng):
    l = Loop(16)
    for at, root, _ in held(KERNEL):
        for s in range(32):
            up = CHASE[s % 16]
            for half, g in ((0, 1.0), (.5, .55)):           # every sixteenth is struck twice
                n = int(.44 * STEP)
                f = hz(root + up)
                x = vco(f, n, rng, 2, 7, .5, 0, 0).mean(1)
                sweep = .5 - .5 * np.cos(2 * np.pi * (at + s) / 128)
                x = ladder(x, 320 + (2600 + 4800 * sweep) * (1.25 if up else 1) * decay(n, .045), .48, 1.9)
                x = np.tanh(x * 1.9) * .8 + sine(hz(root), n) * .45
                l.add(fade(x * adsr(n, .002, .10, .6, .010), r=.006), at + s + half, g * (.85 + .15 * (s % 4 == 2)))
    return ducked(l, .60, 4, .5)


def kernel_beat(rng):
    l, plate = Loop(8), Loop(8)
    k, s1 = thud(180, 50, .018, .10, .04, .9, 2.6), smack(rng, 204, .11, .9, 10500, 2.4)
    for bar in range(8):
        a = bar * 16
        for s in [0, 4, 8, 12] + ([7] if bar % 2 else []) + ([14] if bar % 4 == 2 else []):
            l.add(k, a + s, 1.0 if s % 4 == 0 else .7)
        for s in (4, 12):
            l.add(s1, a + s, .8)
            plate.add(s1, a + s, 1)
        if bar % 2:
            for s, m in ((10, 55), (11, 50)):
                plate.add(drumtom(m, rng, .12), a + s, .5)
        if bar % 4 == 3:
            for i in range(8):                             # snare roll into the next four
                l.add(s1[:frames(.10)], a + 12 + i / 2, .25 + .06 * i)
    l.add(cymbal(rng, .55, 420, 4000), 0, .5)              # a crash where the loop, and a new track, begins
    l.x += convolve(plate.x, gated(.20, rng, 7500), circular=True) * .11
    return l


def kernel_tops(rng):
    l = Loop(8)
    for s in range(128):
        if s % 4 == 2:
            l.add(cymbal(rng, .085, 540), s, .75)
        l.add(pan(cymbal(rng, .013).mean(1), .25 * (-1) ** s), s, [.6, .42, .3, .46][s % 4] * rng.uniform(.9, 1.1))
        l.add(pan(high(noise(frames(.05), rng, False), 6500) * decay(frames(.05), .012), -.4), s + .5, .22)
        if s % 32 in (6, 14, 22, 27, 30):
            l.add(pan(drumtom(72 - (s % 32) // 6, rng, .05).mean(1), .6 * (-1) ** (s // 4)), s, .24)
    return l.send(room(.4, rng, 8500), .02)


def kernel_arp(rng):
    l = Loop(16)
    order = [0, 2, 4, 5, 4, 2, 1, 3, 5, 3, 1, 2, 4, 5, 3, 1]
    for at, _, chord in held(KERNEL):
        keys = chord + [chord[0] + 12, chord[1] + 12]
        for s in range(32):
            n = int(.95 * STEP)
            sweep = .5 - .5 * np.cos(2 * np.pi * (at + s) / 128)
            m = hz(keys[order[s % 16]] + 12)
            x = vco(m, n, rng, 1, 0, .7, 0, 0, 2).mean(1) + sync(m, 1.4 + 1.6 * sweep + .8 * decay(n, .04), n) * .6
            x = ladder(x, 900 + (2400 + 6000 * sweep) * decay(n, .09), .5, 1.2)
            l.add(pan(fade(x * decay(n, .09), r=.012), .4 * (-1) ** (s // 2)), at + s, 1.0 if s % 3 == 0 else .7)
    l.x = chorus(l.x, .8, .7, .6)
    ducked(l, .35)
    return l.send(echo_ir(STEP * 3, .5, 5), .32).send(room(1.5, rng, 6500), .022)


KERNEL_LEAD = [
    [(0, 81, 2), (2, 81, 2), (4, 84, 2), (6, 81, 2), (8, 88, 6), (14, 86, 2), (16, 84, 4), (20, 83, 4), (24, 81, 7)],
    [(0, 81, 2), (2, 81, 2), (4, 84, 2), (6, 81, 2), (8, 91, 6), (14, 88, 2), (16, 86, 4), (20, 84, 4), (24, 88, 7)],
    [(0, 81, 2), (2, 84, 2), (4, 89, 4), (8, 88, 4), (12, 84, 4), (16, 81, 6), (22, 84, 2), (24, 77, 7)],
    [(0, 79, 2), (2, 83, 2), (4, 86, 4), (8, 91, 4), (12, 86, 4), (16, 83, 6), (22, 86, 2), (24, 79, 7)],
    [(0, 93, 6), (6, 91, 2), (8, 88, 4), (12, 84, 4), (16, 88, 4), (20, 84, 4), (24, 81, 7)],
    [(0, 91, 6), (6, 88, 2), (8, 84, 4), (12, 79, 4), (16, 84, 4), (20, 88, 4), (24, 91, 7)],
    [(0, 89, 6), (6, 86, 2), (8, 81, 4), (12, 77, 4), (16, 81, 4), (20, 86, 4), (24, 89, 7)],
    [(0, 88, 4), (4, 83, 4), (8, 86, 4), (12, 83, 4), (16, 88, 2), (18, 86, 2), (20, 88, 2), (22, 91, 2), (24, 91, 7)],
]


def kernel_hype(rng):
    l = Loop(16)
    notes = [(i * 32 + s, m - 12, d) for i, p in enumerate(KERNEL_LEAD) for s, m, d in p]
    f, g, age = glide(notes, 16, .020, .007, .16, .004, .35, .8, .03)
    x = vco(f, l.n, rng, 3, 12, .5, 0, .8) + vco(f * 2, l.n, rng, 2, 9, 0, 0, .8) * .45
    l.x += high(np.tanh(ladder(x, 2600 + 8000 * np.exp(-age / .35), .22, 1.4) * 1.5) * g[:, None], 240) * .8
    for at, root, chord in held(KERNEL):
        for s in (0, 3, 6, 8, 11, 14, 16, 19, 22, 24, 27, 30):
            n = int(1.6 * STEP)
            y = sum(vco(hz(m), n, rng, 2, 11, .3, 0, .9) for m in chord + [chord[0] + 12]) / 2.2
            y = ladder(y, 500 + 8000 * np.minimum(1, clock(n) / .008) * decay(n, .10), .2, 1.1)
            l.add(fade(high(y, 220) * adsr(n, .003, .15, .4, .03)[:, None]), at + s, .50)
    for bar in (0, 4, 8, 12):
        l.add(cymbal(rng, .5, 420, 4200), bar * 16, .6)
    ducked(l, .35)
    return l.send(echo_ir(STEP * 3, .45, 4), .22).send(room(2.0, rng, 6500), .03)


# Warden: half time and huge. For bosses.

def warden_atmos(rng):
    l = Loop(16)
    for at, root, chord in held(WARDEN):
        n = 2 * BAR + frames(1.2)
        t = clock(n)
        for m in [root + 12, root + 19] + chord[1:]:           # an organ in an empty stadium
            x = vco(hz(m), n, rng, 2, 12, .6, .3, .9, 4)
            x = low(x, 700 + 1400 * np.exp(-t / 1.2), .9)
            l.add(high(x, 110) * adsr(n, .05, 2, .8, 1.1)[:, None], at, .4)
        x = np.tanh(vco(hz(root), n, rng, 3, 13, 0, 0, .7) * 1.4)
        l.add(low(high(x, 60), 330) * adsr(n, .2, 1, 1, 1.0)[:, None], at, .5)
    l.x = chorus(l.x, .35, 1.2, .8)
    ducked(l, .22, 8, .4)
    return l.send(room(4.2, rng, 4000), .06)


# step, up, length
STOMP = [(0, 0, 1.6), (2, 0, .9), (3, 12, .9), (5, 0, .9), (6, 0, 1.6), (8, 0, 1.6), (10, 12, .9), (11, 0, .9), (13, 0, .9), (14, 1, 1.8),
         (16, 0, 1.6), (18, 0, .9), (19, 12, .9), (21, 0, .9), (22, 0, 1.6), (24, 7, 1.6), (26, 5, 1.6), (28, 3, 1.6), (30, 1, 1.6)]


def warden_bass(rng):
    l = Loop(16)
    for at, root, _ in held(WARDEN):
        for s, up, length in STOMP:
            n = int(length * STEP * .92)
            f = hz(root + up)
            x = vco(f, n, rng, 3, 10, .6, 0, .3) + stereo(sync(f, 1.4 + 1.4 * decay(n, .08), n)) * .4
            x = ladder(x, 300 + 5600 * decay(n, .12 if length > 1 else .06), .45, 2.2)
            x = high(np.tanh(x * 2.4), 90) * .66 + stereo(np.tanh(sine(f if up < 12 else f / 2, n) * 1.4)) * .52
            l.add(fade(x * adsr(n, .002, .3, .7, .02)[:, None], r=.012), at + s)
    return ducked(l, .30, 8, .3)


def warden_beat(rng):
    l, plate = Loop(8), Loop(8)
    k, big = thud(170, 45, .024, .19, .05, .9, 2.8, .6), smack(rng, 160, .18, 1.1, 9000, 2.6)
    for bar in range(8):
        a = bar * 16
        for s in ([0, 3, 6] if bar % 2 == 0 else [0, 6, 10, 14]):
            l.add(k, a + s, 1.0 if s == 0 else .85)
        l.add(big, a + 8, .85)
        plate.add(big, a + 8, 1.2)
        if bar % 2:
            for s, m in ((12, 50), (13, 47)):
                plate.add(drumtom(m, rng, .2), a + s, .6)
        if bar % 4 == 3:                                   # all the way round the kit
            for i, m in enumerate((57, 57, 53, 53, 50, 50, 45, 45)):
                x = drumtom(m, rng, .2)
                l.add(x, a + 12 + i / 2, .7)
                plate.add(x, a + 12 + i / 2, .6)
    l.add(cymbal(rng, .55, 420, 4000), 0, .5)              # a crash where the loop, and a new track, begins
    l.x += convolve(plate.x, gated(.42, rng, 6500), circular=True) * .13
    return l


def warden_tops(rng):
    l = Loop(8)
    for s in range(128):
        l.add(cymbal(rng, .015 if s % 4 else .06, 500), s, [.8, .3, .5, .34][s % 4])
        if s % 4 == 0:                                     # the clock
            n = frames(.08)
            x = sine(hz([93, 88][(s // 4) % 2]), n, 0, 1.4 * decay(n, .01) * sine(hz(93) * 1.5, n)) * decay(n, .018)
            l.add(pan(fade(x), [-.5, .5][(s // 4) % 2]), s, .42)
        if s % 32 in (15, 31):
            l.add(cymbal(rng, .18, 460, 5500), s, .5)
    return l.send(room(.9, rng, 7000), .03)


def warden_arp(rng):
    l = Loop(16)
    for at, root, chord in held(WARDEN):
        cell = [chord[0], chord[0] + 12, chord[1], chord[0] + 12, chord[2], chord[0] + 12, chord[1], chord[3]]
        for s in range(32):                                # machine strings
            n = int(.85 * STEP)
            x = vco(hz(cell[s % 8] + 12), n, rng, 3, 12, .5, 0, .9)
            x = ladder(x, 900 + 6200 * decay(n, .07), .35, 1.3) * adsr(n, .003, .08, .4, .02)[:, None]
            l.add(fade(high(x, 230)), at + s, 1.0 if s % 8 in (0, 3, 6) else .6)
    l.x = chorus(l.x, .6, .9, .7)
    return l.send(echo_ir(STEP * 2, .4, 4), .20).send(room(2.0, rng, 5500), .035)


WARDEN_LEAD = [
    [(0, 81, 11), (12, 83, 4), (16, 84, 8), (24, 76, 7)], [(0, 81, 11), (12, 84, 4), (16, 89, 8), (24, 84, 7)],
    [(0, 86, 11), (12, 84, 4), (16, 82, 8), (24, 77, 7)], [(0, 79, 11), (12, 83, 4), (16, 88, 15)],
    [(0, 88, 11), (12, 86, 4), (16, 84, 8), (24, 81, 7)], [(0, 89, 11), (12, 88, 4), (16, 84, 8), (24, 81, 7)],
    [(0, 86, 7), (8, 89, 7), (16, 94, 8), (24, 89, 7)], [(0, 91, 7), (8, 88, 7), (16, 83, 7), (24, 79, 4), (28, 83, 4)],
]


def warden_hype(rng):
    l = Loop(16)
    notes = [(i * 32 + s, m - 12, d) for i, p in enumerate(WARDEN_LEAD) for s, m, d in p]
    f, g, age = glide(notes, 16, .055, .009, .25, .008, .6, .85, .06)
    x = vco(f, l.n, rng, 3, 12, .5, 0, .8) + vco(f / 2, l.n, rng, 2, 11, .4, 0, .8) * .6 + vco(f * 2, l.n, rng, 2, 9, 0, 0, .8) * .4
    l.x += high(np.tanh(ladder(x, 2200 + 7600 * np.exp(-age / .6), .22, 1.4) * 1.5) * g[:, None], 200) * .85
    for at, root, chord in held(WARDEN):                  # brass, both hands
        for s, d in ((0, 5), (6, 2), (8, 6), (16, 5), (22, 2), (24, 2), (26, 2), (28, 4)):
            n = int(d * .92 * STEP)
            y = sum(vco(hz(m), n, rng, 2, 12, .3, 0, .9) for m in [root + 12, root + 19] + chord) / 2.4
            y = np.tanh(ladder(y, 450 + 7500 * np.minimum(1, clock(n) / .014) * decay(n, .26), .2, 1.3) * 1.4)
            l.add(fade(high(y, 130) * adsr(n, .004, .5, .65, .05)[:, None]), at + s, .55)
    for bar in range(0, 16, 4):
        l.add(cymbal(rng, .7, 380, 3800), bar * 16, .7)
    ducked(l, .22, 8, .35)
    return l.send(echo_ir(STEP * 3, .45, 4), .20).send(room(2.8, rng, 5500), .045)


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
LEVELS = {"atmos": -26.5, "bass": -19.5, "beat": -19.0, "tops": -31.0, "arp": -27.0, "hype": -22.5, "danger": -25.0}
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
