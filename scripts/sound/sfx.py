#!/usr/bin/env python3
"""The sound effects: crystal, steel and sub, tuned to the soundtrack (A minor pentatonic).

    python3 sfx.py OUT_DIR          # 16-bit WAV, one per sound, `name_00` for pitched families

Rules: the attack sits in the first 2 ms, except where a sound is a warning or a whoosh;
nothing but sub below 120 Hz; tails are short in play and long only when the game pauses.
"""
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
import soundfile as sf

from music import crash, kick, pluck, tick
from synth import *

PENTA = [0, 3, 5, 7, 10, 12, 15, 17, 19, 22, 24, 27]


def note(i, base=57):
    return base + PENTA[min(i, len(PENTA) - 1)]


def blank(seconds):
    return np.zeros((frames(seconds), 2))


def put(x, sound, at=0.0, gain=1.0):
    s = stereo(sound) * gain
    a = frames(at)
    m = max(0, min(len(s), len(x) - a))
    x[a:a + m] += s[:m]
    return x


def space(x, rng, wet, seconds=0.8, dark=7000.0):
    y = convolve(x, room(seconds, rng, dark, 0.008))[:len(x)]
    return x + wet * y


def glass(seconds, rng, count=60, spread=0.10, lo=2200, hi=9500, tau=0.03):
    """Something brittle breaking: dozens of small inharmonic pings, dense at first."""
    x = blank(seconds)
    for _ in range(count):
        m = frames(tau * rng.uniform(1.5, 6))
        f = lo * (hi / lo) ** rng.random()
        ping = sine(f, m, rng.random()) * decay(m, tau * rng.uniform(.3, 1.2))
        put(x, pan(fade(ping, 0.0002), rng.uniform(-1, 1)), rng.exponential(spread) if rng.random() > .3 else 0, rng.uniform(.3, 1) / 6)
    n = len(x)
    return x + high(noise(n, rng), 5000) * decay(n, 0.014)[:, None] * 0.7


def boom(seconds, top=120.0, bottom=36.0, fall=0.06, tau=0.18, amount=1.6):
    n = frames(seconds)
    return stereo(drive(sine(bottom + top * decay(n, fall), n) * decay(n, tau), amount)) * np.minimum(1, clock(n) / .0008)[:, None]


def whoosh(seconds, rng, lo, hi, peak=0.5, q=1.2):
    n = frames(seconds)
    p = np.arange(n) / n
    e = np.where(p < peak, (p / peak) ** 2, ((1 - p) / (1 - peak)) ** 1.6)
    return band(noise(n, rng), lo * (hi / lo) ** p, q) * e[:, None] * 2.2


def chord(notes, seconds, rng, bright, tau, detune=0.012):
    n = frames(seconds)
    x = sum(supersaw(hz(m), n, rng, 5, detune, 1.0) for m in notes) / len(notes) ** .5
    return low(x, 220 + bright * decay(n, tau * .8), 1.0) * decay(n, tau)[:, None]


def shimmer(notes, gap, rng, seconds=0.9, tau=0.16, start=0.0):
    x = blank(seconds)
    for i, m in enumerate(notes):
        put(x, pan(pluck(m, 0.6, 3800, tau), 0.6 * (-1) ** i), start + i * gap, 0.55)
    return x


# BREACH ----------------------------------------------------------------------

def link(rng, i):
    x = blank(0.50)
    put(x, pluck(note(i) + 12, 0.42, 2200 + 260 * i, 0.075), 0, 0.85)
    put(x, pan(pluck(note(i) + 24, 0.30, 3000, 0.045), 0.4), 0.012, 0.28)
    n = frames(0.02)
    put(x, high(sine(1800 + 5200 * np.arange(n) / n, n), 1500) * decay(n, .007), 0, 0.22)      # the line snapping on
    return space(x, rng, 0.022)


def link_armored(rng):
    n = frames(0.35)
    x = fm(233, n, 2.76, 4.5 * decay(n, .03)) * decay(n, .05) + fm(1397, n, 1.71, 2 * decay(n, .02)) * decay(n, .035) * .5
    return space(stereo(fade(x)) + boom(.35, 90, 60, .02, .04) * .5, rng, 0.035, 0.6)


def link_cache(rng):
    return space(shimmer([81, 88, 93, 100], 0.028, rng, 0.7, 0.11) + glass(0.7, rng, 14, .12, 5000, 11000, .05) * .4, rng, 0.04, 1.0, 10000)


def link_worm(rng):
    n = frames(0.30)
    t = clock(n)
    f = 170 * 2 ** (1.4 * t / .3 + 0.28 * np.sin(2 * np.pi * 24 * t))
    x = low(pulse(f, n, 0.3) + saw(f * 1.01, n), 500 + 2400 * (0.5 + 0.5 * np.sin(2 * np.pi * 24 * t)), 4) * decay(n, .09)
    return space(widen(pan(drive(x, 1.6), 0.0), 1) * .7, rng, 0.02)


def pop(rng, i):
    x = blank(0.75)
    put(x, boom(.30, 230, 54, .018, .055, 2.2), 0, 0.58)
    put(x, chord([note(i) + 7, note(i) + 12, note(i) + 19], .40, rng, 3200 + 420 * i, .085), 0, 0.42)
    put(x, pluck(note(i) + 24, .5, 5200, .10), 0, 0.42)
    put(x, glass(.6, rng, 34 + 5 * i, .045 + .006 * i, 2600 + 140 * i, 10500), 0, 0.62)
    return space(drive(x, 1.15), rng, 0.028, 0.9)


def pop_slow(rng, i):
    x = blank(1.5)
    put(x, boom(.9, 130, 38, .07, .22, 2.4), 0, 0.62)
    put(x, chord([note(i) - 5, note(i), note(i) + 7], 1.1, rng, 1500 + 200 * i, .26), 0, 0.5)
    put(x, glass(1.3, rng, 60, .22, 900 + 60 * i, 5200, .09), 0, 0.6)
    put(x, whoosh(.5, rng, 2400, 160, .1), 0, 0.35)
    return space(drive(x, 1.2), rng, 0.055, 2.2, 4200)


def slow_down(rng):
    n = frames(1.0)
    fall = 2 ** (-2.6 * (1 - decay(n, .22)))
    tone = low(supersaw(330 * fall, n, rng, 5, .01), 200 + 3000 * decay(n, .2), 1.4) * decay(n, .30)[:, None]
    x = tone * 1.1 + boom(1.0, 90, 38, .15, .28) * .4 + whoosh(1.0, rng, 5200, 130, .06, 1.0) * .8
    return space(x, rng, 0.05, 1.8, 3500)


def speed_up(rng):
    n = frames(0.5)
    p = np.arange(n) / n
    x = low(supersaw(110 * 2 ** (1.6 * p ** 2), n, rng, 5, .01), 300 + 3800 * p ** 2, 1.2) * (np.sin(np.pi * p ** 1.4) ** 1.5)[:, None]
    return space(x * .6 + whoosh(.5, rng, 260, 5200, .7), rng, 0.03)


def core_hit(rng):
    n = frames(0.45)
    steel = sum(sine(f, n, rng.random()) * decay(n, tau) * g for f, tau, g in
                [(110, .09, 1), (311, .07, .6), (523, .05, .5), (1244, .035, .35), (2217, .02, .3)])
    return space(boom(.45, 220, 50, .02, .07, 2.4) * .55 + stereo(fade(steel)) * .7 + glass(.45, rng, 14, .02, 1500, 6000, .02) * .6, rng, 0.035, 0.7, 4000)


def core_breach(rng):
    x = blank(3.0)
    put(x, boom(1.8, 170, 32, .20, .45, 2.4), 0, 0.62)
    put(x, kick(1, .2, 45, 3), 0, .6)
    put(x, crash(rng, .55), 0, 0.8)
    put(x, glass(2.6, rng, 220, .35, 1500, 11000, .07), 0, 1.0)
    put(x, chord([45, 57, 64, 69, 72, 76], 2.6, rng, 7500, .75, .014), 0, 0.62)
    put(x, shimmer([81, 84, 88, 93, 96, 100], .07, rng, 1.6, .22, .10), 0, 0.42)
    put(x, whoosh(1.4, rng, 9000, 120, .04), 0, 0.5)
    return space(drive(x, 1.5), rng, 0.06, 3.2, 6000)


def dive(rng):
    """Falling into the next layer; lands on the beat of the new board."""
    n = frames(1.1)
    p = np.arange(n) / n
    wind = band(noise(n, rng), 300 + 3800 * np.sin(np.pi * p) ** 2, .9) * (np.sin(np.pi * p) ** 1.5)[:, None] * 2
    tone = low(supersaw(220 * 2 ** (-2 * p), n, rng, 5, .02), 1800 * (1 - p) + 150) * (np.sin(np.pi * p))[:, None]
    x = np.concatenate([wind + tone * .4, np.zeros((frames(.6), 2))])
    put(x, boom(.6, 110, 40, .05, .16), 0.95, .8)
    return space(x, rng, 0.04, 1.8, 4500)


def sweep_warn(rng):
    x = blank(0.55)
    for i, at in enumerate((0, .13)):
        n = frames(.12)
        s = low(pulse(hz(88), n, .25) + pulse(hz(88) * 1.012, n, .25), 4200, 1.2) * adsr(n, .002, .05, .5, .03)
        put(x, pan(s, -.5 + i), at, .5)
        put(x, tick(3520, .01), at, .5)
    return space(x, rng, 0.03, .7)


def sweep_fire(rng):
    n = frames(0.6)
    beam = supersaw(55 + 1900 * decay(n, .045), n, rng, 5, .02, 1) * decay(n, .12)[:, None]
    x = drive(low(beam, 300 + 8000 * decay(n, .09), 1.4) * 1.4, 2) * .6 + whoosh(.6, rng, 9000, 240, .05, .8) * .9
    return space(x + boom(.6, 130, 42, .03, .10) * .5, rng, 0.035, 1.0)


def clutch(rng):
    x = shimmer([81, 88, 93, 105], .045, rng, 1.2, .20)
    put(x, whoosh(.35, rng, 1200, 9000, .5), 0, .35)
    put(x, boom(.4, 160, 55, .02, .08), 0, .5)
    return space(x, rng, 0.055, 1.6, 10000)


def cut(rng):
    """The line snaps: torn data over a tritone."""
    n = frames(1.0)
    t = clock(n)
    gate = np.where((t * 34).astype(int) % 3 == 1, .25, 1) * (t < .22) + (t >= .22)
    saws = supersaw(hz(45) * (1 - .25 * t), n, rng, 5, .02) + supersaw(hz(51) * (1 - .25 * t), n, rng, 5, .02)
    torn = crush(np.clip(saws * 1.4, -1, 1), 9, 4) * (decay(n, .16) * gate)[:, None]
    blast = low(noise(n, rng), 250 + 6500 * decay(n, .07)) * decay(n, .13)[:, None] * 2.2
    x = low(torn, 6500) * 1.5 + blast * 1.1 + boom(1.0, 130, 36, .06, .22, 3) * .55 + glass(1.0, rng, 40, .05, 1200, 5000, .03) * .8
    return space(drive(x, 1.5), rng, 0.04, 1.4, 4000)


def corrupt(rng):
    n = frames(0.32)
    f = 196 * 2 ** (-3.2 * clock(n))
    x = crush(pulse(f, n, .35) * .6 + fm(f, n, 1.41, 3) * .5, 14, 3) * decay(n, .08)
    return space(low(stereo(fade(x)), 2600), rng, 0.03, .6, 3000)


def crack(rng):
    n = frames(0.30)
    x = boom(.30, 260, 120, .012, .035, 2) * .7 + glass(.30, rng, 16, .02, 1400, 6000, .018) * .8
    return space(x + band(noise(n, rng), 2400, .8) * decay(n, .010)[:, None] * 1.4, rng, 0.03, .5)


def fever(rng):
    x = blank(1.9)
    put(x, shimmer([69, 72, 76, 81, 84, 88, 93, 96], .055, rng, 1.6, .16), 0, .7)
    put(x, whoosh(.50, rng, 300, 9000, .95), 0, .6)
    put(x, boom(.9, 150, 42, .06, .20, 2), .44, .6)
    put(x, chord([57, 64, 69, 72, 76], 1.3, rng, 7000, .34, .015), .44, .5)
    put(x, crash(rng, .3), .44, .5)
    return space(drive(x, 1.2), rng, 0.045, 1.8)


def fever_end(rng):
    x = shimmer([88, 84, 81, 76, 69], .06, rng, 1.0, .10) * .7
    put(x, whoosh(.7, rng, 5000, 250, .1), 0, .4)
    return space(x, rng, 0.05, 1.4, 4500)


def draft(rng):
    x = blank(1.6)
    for i, m in enumerate((64, 69, 76)):                # three cards, three notes
        put(x, pan(pluck(m, .9, 2600, .22), -.7 + .7 * i), i * .09, .6)
        put(x, pan(tick(2637, .008), -.7 + .7 * i), i * .09, .4)
    put(x, chord([57, 64, 71], 1.4, rng, 1500, .45), 0, .3)
    return space(x, rng, 0.05, 2.2)


# Shared moments --------------------------------------------------------------

def install(rng):
    x = blank(1.1)
    put(x, core_hit(rng), 0, .7)
    for at, m in ((.02, 69), (.13, 76), (.24, 81)):
        put(x, pluck(m, .8, 4200, .16), at, .6)
    put(x, chord([57, 64, 69], .8, rng, 3500, .20), .24, .35)
    return space(x, rng, 0.035, 1.2)


def start(rng):
    x = blank(1.5)
    put(x, whoosh(.30, rng, 400, 8000, .9), 0, .5)
    put(x, boom(1.0, 160, 42, .05, .18, 2.2), .24, .55)
    put(x, chord([45, 57, 64, 69], 1.1, rng, 5200, .26, .014), .24, .5)
    put(x, glass(.8, rng, 30, .08, 3000, 10000), .24, .4)
    return space(x, rng, 0.04, 1.6)


def milestone(rng):
    x = shimmer([76, 81, 88], .07, rng, 1.2, .18)
    put(x, chord([57, 69, 76], .9, rng, 4200, .20), .14, .35)
    put(x, boom(.5, 120, 48, .03, .12), .14, .6)
    return space(x, rng, 0.045, 1.5)


def power_up(rng):
    n = frames(0.45)
    p = np.arange(n) / n
    x = blank(1.2)
    put(x, low(supersaw(hz(45 + 24 * p ** .7), n, rng, 5, .012), 400 + 5200 * p, 1.6) * np.sin(np.pi * p ** .6)[:, None], 0, .6)
    put(x, shimmer([81, 88, 93], .03, rng, .8, .15), .26, .7)
    put(x, boom(.5, 140, 50, .03, .12), .26, .6)
    return space(x, rng, 0.045, 1.3)


def win(rng):
    x = core_breach(rng) * .9
    put(x, shimmer([69, 76, 81, 84, 88, 93, 100], .10, rng, 2.4, .30), .25, .8)
    return x


def record(rng):
    x = blank(2.2)
    for i, m in enumerate((69, 72, 76, 81)):
        put(x, chord([m, m + 7, m + 12], .5 if i < 3 else 1.4, rng, 5200, .12 if i < 3 else .40), i * .11, .45)
        put(x, pluck(m + 12, .8, 4800, .18), i * .11, .5)
    put(x, boom(.9, 140, 40, .05, .2), .33, .8)
    put(x, crash(rng, .35), .33, .4)
    return space(x, rng, 0.045, 1.8)


def game_over(rng):
    n = frames(2.4)
    t = clock(n)
    f = 220 * 2 ** (-1.5 * t ** 1.4)
    x = supersaw(f, n, rng, 7, .014) + supersaw(f * 1.2, n, rng, 5, .014) * .6
    x = low(x, 160 + 3800 * decay(n, .40), 1.2) * decay(n, .62)[:, None]
    x = x * 1.3 + boom(2.4, 110, 34, .12, .45, 2.2) * .5 + whoosh(2.4, rng, 4200, 90, .03) * .4
    return space(drive(x, 1.3), rng, 0.05, 2.6, 3500)


def ram_low(rng):
    x = blank(0.8)
    for at, g in ((0, 1), (.17, .8)):
        put(x, boom(.4, 70, 50, .02, .07, 2.4), at, .9 * g)
        n = frames(.13)
        put(x, low(pulse(hz(76), n, .3) + pulse(hz(77), n, .3), 2600, 1.5) * adsr(n, .002, .06, .4, .03), at, .32 * g)
    return space(x, rng, 0.025, .8, 3500)


def ui_tap(rng):
    x = blank(0.16)
    put(x, tick(1760, .010), 0, .8)
    put(x, pluck(93, .12, 3000, .018), 0, .3)
    put(x, boom(.10, 180, 90, .006, .014), 0, .5)
    return space(x, rng, .012, .25)


def count(rng):
    x = blank(0.4)
    put(x, pluck(69, .35, 2600, .07), 0, .7)
    put(x, boom(.3, 120, 55, .02, .06), 0, .7)
    put(x, tick(2637, .010), 0, .5)
    return space(x, rng, .03, .7)


# The tap modes ---------------------------------------------------------------

def decode(rng, i):
    x = blank(0.45)
    put(x, pluck(note(i), .40, 2400 + 380 * i, .07), 0, .8)
    put(x, pluck(note(i) + 12, .30, 3600, .05), 0, .35)
    put(x, boom(.18, 190, 62, .010, .032, 2), 0, .6)
    put(x, glass(.3, rng, 9 + 2 * i, .02, 3200, 10000, .018), 0, .45)
    return space(x, rng, 0.022, .7)


def decode_worm(rng):
    x = np.concatenate([link_worm(rng), blank(.15)])
    return put(x, glass(.35, rng, 14, .03, 2400, 8000, .02), .02, .5)


def decode_big(rng):
    x = blank(1.1)
    put(x, boom(.8, 170, 46, .05, .14, 2.2), 0, .6)
    put(x, chord([57, 64, 69, 76], .9, rng, 5200, .20), 0, .42)
    put(x, shimmer([81, 88, 93, 100], .03, rng, .9, .14), 0, .55)
    put(x, glass(.9, rng, 50, .10, 3000, 11000, .04), 0, .5)
    return space(x, rng, 0.035, 1.2)


def decode_armored(rng):
    x = blank(0.8)
    put(x, link_armored(rng), 0, .8)
    put(x, boom(.6, 210, 50, .025, .09, 2.4), 0, .55)
    put(x, chord([57, 64, 69], .6, rng, 4200, .13), .01, .45)
    put(x, glass(.6, rng, 40, .05, 1800, 8500, .03), .01, .7)
    return space(drive(x, 1.2), rng, 0.03, .9)


def miss(rng):
    n = frames(0.30)
    f = 104 * 2 ** (-2.2 * clock(n))
    x = low(drive(pulse(f, n, .4) + pulse(f * 1.06, n, .4), 2), 1300, 1.4) * decay(n, .07)
    return space(stereo(fade(x)) * .8 + boom(.30, 60, 48, .02, .05) * .4, rng, .015, .4, 2500)


# Name, peak level. Families have a third value: how many steps.
SOUNDS = [
    ("link", .50, 12), ("link_armored", .34), ("link_cache", .34), ("link_worm", .30),
    ("pop", .62, 12), ("pop_slow", .70, 12), ("slow_down", .52), ("speed_up", .26),
    ("core_hit", .55), ("core_breach", .80), ("dive", .46), ("sweep_warn", .34), ("sweep_fire", .56),
    ("clutch", .55), ("cut", .80), ("corrupt", .26), ("crack", .48), ("fever", .66), ("fever_end", .34),
    ("draft", .44), ("install", .54), ("start", .62), ("milestone", .52), ("power_up", .54), ("win", .80),
    ("record", .62), ("game_over", .76), ("ram_low", .56), ("ui_tap", .26), ("count", .42),
    ("decode", .50, 8), ("decode_worm", .46), ("decode_big", .64), ("decode_armored", .62), ("miss", .42),
]


def render(job):
    name, peak, step, out = job
    rng = np.random.default_rng(zlib.crc32(f"{name}{step}".encode()))
    x = globals()[name](rng) if step is None else globals()[name](rng, step)
    x = fade(x, 0.0003, 0.06)
    x = x * peak / np.abs(x).max()
    # Cut the tail where it can no longer be heard.
    loud = np.nonzero(np.abs(x).max(1) > 0.0012)[0][-1]
    x = fade(x[:min(len(x), loud + frames(.02))], 0.0003, 0.03)
    sf.write(Path(out) / (name + (f"_{step:02d}" if step is not None else "") + ".wav"), x, SR, subtype="PCM_16")


if __name__ == "__main__":
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    jobs = [(s[0], s[1], i, out) for s in SOUNDS for i in (range(s[2]) if len(s) > 2 else [None])]
    with ProcessPoolExecutor(4) as pool:
        list(pool.map(render, jobs))
    print(len(jobs), "sounds")
