#!/usr/bin/env python3
"""The sound effects, played on the instruments of the soundtrack (A minor pentatonic).

    python3 sfx.py OUT_DIR          # 16-bit WAV, one per sound, `name_00` for pitched families

Every effect is built from five voices: `tone`, `hit`, `bits`, `stab` and `sweep`. Rules: the
attack sits in the first 2 ms, except where a sound is a warning or a whoosh; tails are short
in play and long only when the game pauses.
"""
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
import soundfile as sf

from analog import *
from music import clank, cymbal, smack, thud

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


def space(x, rng, wet, sec=0.8, echo=0.0):
    """A small hall, and an echo in time with the music."""
    if echo:
        x = np.concatenate([x, blank(STEP * 9 / SR)])
        x = x + echo * convolve(x, echo_ir(STEP * 3, .42, 3))[:len(x)]
    sec *= .8
    x = np.concatenate([x, blank(sec * .5)])
    return x + wet * .8 * convolve(x, room(sec, rng, 5000, .008))[:len(x)]


# Voices -----------------------------------------------------------------------

def tone(m, sec, bright, tau, rng):
    """The voice of the grid: hard sync, distortion, a filter that snaps shut."""
    n = frames(sec)
    x = sync(hz(m), 1.4 + bright / 2200 * decay(n, tau * .7), n)
    x = np.tanh(ladder(x, 500 + bright * 1.6 * decay(n, tau), .4, 2.2) * 2.2) * decay(n, tau)
    return fade(pan(x, 0) + vco(hz(m), n, rng, 2, 14) * decay(n, tau * .7)[:, None] * .35, r=.02)


def hit(size, rng):
    """Distorted kick, snare and steel at once. `size` 0..1."""
    x = blank(.35 + .5 * size)
    put(x, thud(260, 44 + 14 * (1 - size), .016, .05 + .12 * size, .02, 1.2, 4.0, .3 + .5 * size), 0, .8)
    put(x, smack(rng, 190 - 60 * size, .03 + .12 * size, .7, 10000, 4), 0, .5)
    return put(x, clank(rng, 520 - 260 * size, .04 + .08 * size), 0, .4)


def bits(sec, count, rng, top=1.0):
    """Broken data: `count` crushed blips scattered over `sec`."""
    x = blank(sec)
    for _ in range(count):
        n = frames(rng.choice([.012, .02, .035, .05]))
        f = rng.choice([880, 1320, 1760, 2640, 3520]) * top
        y = crushed(sine(f, n, 0, 3 * sine(f * 1.41, n)), int(rng.integers(3, 11)), 3)
        put(x, pan(fade(y, r=.002), rng.uniform(-1, 1)), rng.exponential(sec / 7), rng.uniform(.06, .20))
    return x


def stab(notes, sec, bright, tau, rng):
    """A power chord through too much gain."""
    n = frames(sec)
    x = sum(vco(hz(m), n, rng, 3, 15, 0, 0, 1) for m in notes) / len(notes) ** .5
    x = ladder(np.tanh(x * 1.5), 300 + bright * 1.3 * decay(n, tau), .25, 2.0)
    return high(np.tanh(x * 2.6), 90) * decay(n, tau)[:, None] * .8


def sweep(a, b, sec, rng, bend=1.0):
    """From `a` to `b` Hz, tearing on the way."""
    n = frames(sec)
    p = (np.arange(n) / n) ** bend
    x = pan(sync(np.minimum(a, b) * 1.0, 1.0 + np.maximum(a, b) / np.minimum(a, b) * ((1 - p) if a > b else p), n), 0)
    x = x + vco(a * (b / a) ** p, n, rng, 3, 20) * .6
    return np.tanh(ladder(x, 6500, .3, 1.8) * 2)


def air(sec, rng, lo, hi, peak=.5, res=.45):
    """Noise through a filter that travels."""
    n = frames(sec)
    p = np.arange(n) / n
    e = np.where(p < peak, (p / max(peak, 1e-3)) ** 2, ((1 - p) / (1 - peak)) ** 1.6)
    return ladder(noise(n, rng) * 1.6, lo * (hi / lo) ** p, res, 1.2) * e[:, None]


def run_up(notes, gap, rng, sec=1.0, bright=3600, tau=.12, start=0.0):
    x = blank(sec)
    for i, m in enumerate(notes):
        put(x, tone(m, .5, bright, tau, rng), start + i * gap, .55)
    return x


# BREACH -----------------------------------------------------------------------

def link(rng, i):
    x = put(blank(.42), tone(note(i) + 12, .40, 2200 + 240 * i, .070, rng), 0, .9)
    put(x, tone(note(i) + 24, .2, 3000, .025, rng), 0, .25)
    return space(x, rng, .018, .6, .16)


def link_armored(rng):
    x = put(blank(.4), clank(rng, 262, .07), 0, .6)
    put(x, tone(45, .3, 1500, .05, rng), 0, .8)
    return space(x, rng, .03, .6)


def link_cache(rng):
    return space(run_up((81, 88, 93, 100), .032, rng, .6, 4200, .08), rng, .03, 1.0, .25)


def link_worm(rng):
    n = frames(.30)
    t = clock(n)
    f = 240 * 2 ** (1.5 * t / .3 + .35 * np.sin(2 * np.pi * 22 * t))
    x = ladder(vco(f, n, rng, 2, 15, .6), 1200 + 5200 * (.5 + .5 * np.sin(2 * np.pi * 22 * t)), .6, 1.6)
    return space(x * decay(n, .10)[:, None], rng, .02)


def pop(rng, i):
    x = blank(.7)
    put(x, hit(.25, rng), 0, .62)
    put(x, stab([note(i), note(i) + 7, note(i) + 12], .42, 3000 + 450 * i, .095, rng), 0, .55)
    put(x, sweep(hz(note(i) + 36), hz(note(i) + 7), .16, rng, .5) * decay(frames(.16), .04)[:, None], 0, .30)
    put(x, bits(.6, 10 + 2 * i, rng, 1 + .05 * i), .015, .8)
    return space(np.tanh(x * 1.2), rng, .025, .8)


def pop_slow(rng, i):
    x = blank(1.4)
    put(x, hit(.9, rng), 0, .75)
    put(x, stab([note(i) - 12, note(i) - 5, note(i)], 1.2, 1700 + 200 * i, .30, rng), 0, .6)
    put(x, sweep(hz(note(i) + 24), hz(note(i) - 17), .8, rng, .5) * decay(frames(.8), .16)[:, None], 0, .28)
    put(x, bits(1.3, 22, rng, .45), .03, .8)
    return space(np.tanh(x * 1.2), rng, .05, 2.0)


def slow_down(rng):
    n = frames(1.0)
    f = 440 * 2 ** (-3.2 * (1 - decay(n, .24)))
    x = ladder(vco(f, n, rng, 3, 12, .5), 220 + 4200 * decay(n, .22), .6, 1.4) * decay(n, .34)[:, None]
    put(x, hit(1, rng), 0, .35)
    return space(x + air(1.0, rng, 6000, 140, .04) * .5, rng, .045, 1.8)


def speed_up(rng):
    n = frames(.5)
    p = np.arange(n) / n
    x = ladder(vco(80 * 2 ** (2.4 * p ** 2), n, rng, 3, 12, .5), 260 + 4800 * p ** 2, .6, 1.4) * (np.sin(np.pi * p ** 1.6) ** 1.3)[:, None]
    return space(x + air(.5, rng, 260, 6500, .75) * .5, rng, .025)


def core_hit(rng):
    x = put(blank(.5), hit(.5, rng), 0, .8)
    put(x, stab([33, 45, 52], .4, 2600, .08, rng), 0, .6)
    put(x, clank(rng, 220, .06), 0, .35)
    return space(np.tanh(x * 1.3), rng, .03, .8)


def core_breach(rng):
    x = blank(2.6)
    put(x, hit(1, rng), 0, 1.0)
    put(x, hit(1, rng), STEP * 2 / SR, .5)
    put(x, stab([33, 45, 52, 57, 64, 69], 2.5, 6500, .85, rng), 0, .85)
    put(x, sweep(hz(105), hz(33), 1.1, rng, .45) * decay(frames(1.1), .26)[:, None], 0, .35)
    put(x, bits(2.2, 70, rng, .9), 0, 1.0)
    put(x, cymbal(rng, .5, 400, 3800), 0, .8)
    put(x, run_up((69, 72, 76, 81, 84, 88), STEP / SR, rng, 1.6, 4200, .16), STEP / SR, .42)
    return space(np.tanh(x * 1.4), rng, .05, 2.8)


def dive(rng):
    n = frames(1.1)
    p = np.arange(n) / n
    x = ladder(vco(330 * 2 ** (-3 * p), n, rng, 3, 18, .4), 3200 * (1 - p) + 180, .5, 1.5) * np.sin(np.pi * p)[:, None] * .7
    x = np.concatenate([x + air(1.1, rng, 5200, 200, .5) * .7, blank(.6)])
    put(x, hit(.8, rng), .95, 1.0)
    return space(x, rng, .035, 1.8)


def sweep_warn(rng):
    x = blank(.5)
    for i, at in enumerate((0, .13)):
        n = frames(.11)
        y = ladder(vco(hz(88 - i), n, rng, 2, 14, .9), 3800, .4, 1.6) * adsr(n, .002, .05, .6, .02)[:, None]
        put(x, y, at, .5)
    return space(x, rng, .025, .7)


def sweep_fire(rng):
    n = frames(.55)
    beam = sweep(3200, 60, .55, rng, .35) * decay(n, .13)[:, None]
    x = beam + air(.55, rng, 9000, 260, .03) * .8
    put(x, hit(.6, rng), 0, .55)
    return space(np.tanh(x * 1.4), rng, .03, 1.0)


def clutch(rng):
    x = run_up((81, 88, 93, 100), .05, rng, 1.0, 4800, .14)
    put(x, stab([57, 64, 69], .9, 4200, .20, rng), 0, .5)
    put(x, hit(.3, rng), 0, .6)
    return space(x, rng, .045, 1.6, .25)


def cut(rng):
    n = frames(1.0)
    t = clock(n)
    gate = np.where((t * 38).astype(int) % 3 == 1, .15, 1) * (t < .24) + (t >= .24)
    x = np.tanh(vco(hz(45) * (1 - .35 * t), n, rng, 3, 20) + vco(hz(51) * (1 - .35 * t), n, rng, 3, 20))
    x = crushed(np.tanh(ladder(x, 500 + 6000 * decay(n, .15), .4, 2.5) * 2), 5, 5) * (decay(n, .20) * gate)[:, None]
    put(x, hit(1, rng), 0, 1.0)
    put(x, sweep(2600, 90, .4, rng, .4) * decay(frames(.4), .09)[:, None], 0, .5)
    put(x, bits(.9, 26, rng, .5), 0, .9)
    return space(np.tanh(x * 1.5), rng, .035, 1.4)


def corrupt(rng):
    n = frames(.32)
    f = 220 * 2 ** (-3.4 * clock(n))
    x = crushed(np.tanh(ladder(vco(f, n, rng, 2, 25, .8), 1900, .5, 2) * 2), 12, 3) * decay(n, .085)[:, None]
    return space(x, rng, .025, .6)


def crack(rng):
    x = put(blank(.35), clank(rng, 440, .05), 0, .8)
    put(x, hit(.1, rng), 0, .7)
    put(x, bits(.3, 10, rng), 0, .9)
    return space(x, rng, .025, .6)


def fever(rng):
    x = blank(2.0)
    s = STEP / SR
    put(x, run_up((57, 60, 64, 69, 72, 76, 81, 84), s * .5, rng, 1.2, 4200, .10), 0, .6)
    put(x, air(s * 4, rng, 300, 9000, .95), 0, .6)
    put(x, hit(1, rng), s * 4, .9)
    put(x, stab([45, 57, 64, 69, 76], 1.4, 7000, .42, rng), s * 4, .85)
    put(x, sweep(220, 1760, .5, rng, .6) * decay(frames(.5), .15)[:, None], s * 4, .25)
    put(x, cymbal(rng, .35, 420, 4200), s * 4, .6)
    return space(np.tanh(x * 1.3), rng, .04, 1.8)


def fever_end(rng):
    x = run_up((81, 76, 72, 69, 57), .07, rng, .9, 2200, .08)
    return space(put(x, air(.7, rng, 5000, 220, .1), 0, .4), rng, .045, 1.4)


def draft(rng):
    x = blank(1.5)
    for i, m in enumerate((57, 64, 71)):
        put(x, tone(m + 12, .9, 2600, .20, rng), i * STEP / SR, .6)
    put(x, stab([45, 57, 64, 71], 1.4, 1500, .5, rng), 0, .5)
    return space(x, rng, .045, 2.0, .2)


# Shared moments ---------------------------------------------------------------

def install(rng):
    x = put(blank(1.0), hit(.5, rng), 0, .8)
    put(x, stab([45, 57, 64, 69], .9, 4600, .24, rng), .0, .65)
    put(x, run_up((69, 76, 81), .09, rng, .8, 4000, .12), .05, .6)
    return space(x, rng, .03, 1.2)


def start(rng):
    x = put(blank(1.7), air(.32, rng, 300, 8500, .92), 0, .6)
    put(x, hit(1, rng), .30, .9)
    put(x, stab([33, 45, 57, 64, 69], 1.3, 5600, .36, rng), .30, .85)
    return space(np.tanh(x * 1.2), rng, .035, 1.6)


def milestone(rng):
    x = run_up((69, 76, 81), STEP / SR, rng, 1.1, 4200, .14)
    put(x, stab([57, 64, 69], .8, 4200, .2, rng), 2 * STEP / SR, .5)
    return space(put(x, hit(.3, rng), 2 * STEP / SR, .5), rng, .04, 1.4)


def power_up(rng):
    n = frames(.4)
    p = np.arange(n) / n
    x = blank(1.1)
    put(x, sweep(110, 880, .4, rng, .8) * np.sin(np.pi * p ** .7)[:, None], 0, .5)
    put(x, run_up((81, 88, 93), .035, rng, .7, 4600, .12), .26, .7)
    return space(put(x, hit(.3, rng), .26, .6), rng, .04, 1.2)


def win(rng):
    x = core_breach(rng) * .9
    return put(x, run_up((69, 76, 81, 84, 88, 93, 100), STEP / SR, rng, 2.2, 4600, .22), .25, .7)


def record(rng):
    x = blank(2.2)
    s = STEP / SR
    for i, m in enumerate((57, 60, 64, 69)):
        put(x, stab([m, m + 7, m + 12], .4 if i < 3 else 1.5, 5200, .10 if i < 3 else .45, rng), i * s, .7)
    put(x, hit(.9, rng), 3 * s, .8)
    put(x, cymbal(rng, .35, 420, 4200), 3 * s, .5)
    return space(np.tanh(x * 1.1), rng, .04, 1.8)


def game_over(rng):
    n = frames(2.4)
    t = clock(n)
    f = 220 * 2 ** (-1.8 * t ** 1.3)
    x = sum(vco(f * r, n, rng, 3, 14, .3) for r in (.5, 1, 1.2, 1.5)) / 2
    x = ladder(x, 180 + 4600 * decay(n, .42), .4, 1.5) * decay(n, .70)[:, None]
    put(x, hit(1, rng), 0, .8)
    return space(np.tanh(x * 1.4), rng, .045, 2.6)


def ram_low(rng):
    x = blank(.7)
    for at, g in ((0, 1), (.17, .8)):
        n = frames(.13)
        y = ladder(vco(hz(69), n, rng, 2, 10, .7) + vco(hz(70), n, rng, 2, 10, .7), 2400, .4, 1.6) * adsr(n, .003, .06, .5, .02)[:, None]
        put(x, y, at, .4 * g)
        put(x, thud(80, 52, .02, .06, .02, .2, 2.4, .3), at, .7 * g)
    return space(x, rng, .02, .8)


def ui_tap(rng):
    x = put(blank(.14), tone(81, .12, 3200, .014, rng), 0, .8)
    return space(put(x, tone(57, .10, 1200, .012, rng), 0, .5), rng, .010, .25)


def count(rng):
    x = put(blank(.4), tone(69, .35, 2600, .07, rng), 0, .8)
    return space(put(x, hit(.1, rng), 0, .4), rng, .025, .7)


# The tap modes ----------------------------------------------------------------

def decode(rng, i):
    x = put(blank(.42), tone(note(i), .40, 2600 + 380 * i, .075, rng), 0, .85)
    put(x, tone(note(i) + 12, .25, 3800, .04, rng), 0, .35)
    put(x, hit(.05, rng), 0, .42)
    return space(put(x, bits(.25, 4 + i, rng), .01, .6), rng, .02, .6)


def decode_worm(rng):
    x = np.concatenate([link_worm(rng), blank(.1)])
    return put(x, hit(.1, rng), .02, .4)


def decode_big(rng):
    x = put(blank(1.0), hit(.7, rng), 0, .8)
    put(x, stab([45, 57, 64, 69], .9, 5200, .24, rng), 0, .7)
    put(x, run_up((81, 88, 93, 100), .035, rng, .8, 4600, .10), 0, .5)
    return space(np.tanh(x * 1.2), rng, .03, 1.2)


def decode_armored(rng):
    x = put(blank(.7), clank(rng, 262, .09), 0, .6)
    put(x, hit(.6, rng), 0, .8)
    put(x, stab([45, 52, 57], .6, 4200, .14, rng), 0, .65)
    return space(np.tanh(put(x, bits(.6, 16, rng), .01, .9) * 1.2), rng, .028, .9)


def miss(rng):
    n = frames(.26)
    f = 116 * 2 ** (-2.4 * clock(n))
    x = np.tanh(ladder(vco(f, n, rng, 2, 40, .8), 1300, .5, 2.2) * 2) * decay(n, .07)[:, None]
    return space(x, rng, .012, .4)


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
    x = fade(high(x, 28), 0.0003, 0.06)
    if not np.isfinite(x).all():
        raise ValueError(name)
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
