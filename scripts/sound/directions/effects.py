"""The effects for each direction. Every effect is written once, in terms of a handful of
voices; a direction supplies the voices. So the effects are played on the same instruments
as the music, with the same echo time."""
import zlib

import soundfile as sf

from analog import *
from sfx import SOUNDS, blank, note, put
from tracks import STEPS, brass, clank, cymbal, drumtom, smack, thud


class Nightdrive:
    """Pulse waves through a resonant filter, laser toms, gated noise."""
    step = STEPS["nightdrive"]
    dark = 6500

    def tone(self, m, sec, bright, tau, rng):
        n = frames(sec)
        x = vco(hz(m), n, rng, 2, 9, .8, 0, .7, 2)
        return fade(ladder(x, 450 + 1.9 * bright * decay(n, tau * .9), .58, 1.1) * decay(n, tau)[:, None] * 1.3, r=.02)

    def hit(self, size, rng):
        x = blank(.35 + .5 * size)
        put(x, drumtom(38 + 10 * (1 - size), rng, .07 + .12 * size), 0, .9)
        burst = high(low(noise(frames(.05 + .16 * size), rng), 8500), 500)
        return put(x, fade(burst, r=.012), .004, .55)

    def bits(self, sec, count, rng, top=1.0):
        x = blank(sec)
        for _ in range(count):
            n = frames(rng.uniform(.03, .10))
            f = rng.uniform(900, 3400) * top
            y = pulse(f * (.25 + .75 * decay(n, .018)), n, .3) * decay(n, .02)
            put(x, pan(fade(y), rng.uniform(-1, 1)), rng.exponential(sec / 7), rng.uniform(.05, .16))
        return low(x, 9000)

    def stab(self, notes, sec, bright, tau, rng):
        n = frames(sec)
        x = sum(vco(hz(m), n, rng, 2, 11, .4, 0, .9) for m in notes) / len(notes) ** .5
        return ladder(x, 400 + 1.7 * bright * np.minimum(1, clock(n) / .008) * decay(n, tau * .9), .25, 1.1) * decay(n, tau)[:, None]

    def sweep(self, a, b, sec, rng, bend=1.0):
        n = frames(sec)
        p = (np.arange(n) / n) ** bend
        x = vco(a * (b / a) ** p, n, rng, 2, 12, .7)
        return ladder(x, np.clip(a * (b / a) ** p * 5, 300, 9000), .55, 1.2)


class Chrome(Nightdrive):
    """Hard sync, distortion, steel and broken data."""
    step = STEPS["chrome"]
    dark = 5000

    def tone(self, m, sec, bright, tau, rng):
        n = frames(sec)
        x = sync(hz(m), 1.4 + bright / 2200 * decay(n, tau * .7), n)
        x = np.tanh(ladder(x, 500 + bright * 1.6 * decay(n, tau), .4, 2.2) * 2.2) * decay(n, tau)
        return fade(pan(x, 0) + vco(hz(m), n, rng, 2, 14) * decay(n, tau * .7)[:, None] * .35, r=.02)

    def hit(self, size, rng):
        x = blank(.35 + .5 * size)
        put(x, thud(260, 44 + 14 * (1 - size), .016, .05 + .12 * size, .02, 1.2, 4.0, .3 + .5 * size), 0, .8)
        put(x, smack(rng, 190 - 60 * size, .03 + .12 * size, .7, 10000, 4), 0, .5)
        return put(x, clank(rng, 520 - 260 * size, .04 + .08 * size), 0, .4)

    def bits(self, sec, count, rng, top=1.0):
        x = blank(sec)
        for _ in range(count):
            n = frames(rng.choice([.012, .02, .035, .05]))
            f = rng.choice([880, 1320, 1760, 2640, 3520]) * top
            y = crushed(sine(f, n, 0, 3 * sine(f * 1.41, n)), int(rng.integers(3, 11)), 3)
            put(x, pan(fade(y, r=.002), rng.uniform(-1, 1)), rng.exponential(sec / 7), rng.uniform(.06, .20))
        return x

    def stab(self, notes, sec, bright, tau, rng):
        n = frames(sec)
        x = sum(vco(hz(m), n, rng, 3, 15, 0, 0, 1) for m in notes) / len(notes) ** .5
        x = ladder(np.tanh(x * 1.5), 300 + bright * 1.3 * decay(n, tau), .25, 2.0)
        return high(np.tanh(x * 2.6), 90) * decay(n, tau)[:, None] * .8

    def sweep(self, a, b, sec, rng, bend=1.0):
        n = frames(sec)
        p = (np.arange(n) / n) ** bend
        x = pan(sync(np.minimum(a, b) * 1.0, 1.0 + np.maximum(a, b) / np.minimum(a, b) * ((1 - p) if a > b else p), n), 0)
        x = x + vco(a * (b / a) ** p, n, rng, 3, 20) * .6
        return np.tanh(ladder(x, 6500, .3, 1.8) * 2)


class Raincity(Nightdrive):
    """Brass, soft pulses with tape echo, deep thunder, electric rain."""
    step = STEPS["raincity"]
    dark = 5200

    def tone(self, m, sec, bright, tau, rng):
        n = frames(sec)
        x = vco(hz(m), n, rng, 2, 7, .5, .15, .5, 4)
        x = ladder(x, 450 + 1.7 * bright * np.minimum(1, clock(n) / .005) * decay(n, tau), .42, 1.0) * decay(n, tau * 1.25)[:, None]
        bell = sine(hz(m + 12), n, 0, 1.1 * decay(n, .05) * sine(hz(m) * 3, n)) * decay(n, tau)
        return fade(x * 1.2 + pan(bell, 0) * .22, r=.03)

    def hit(self, size, rng):
        x = blank(.5 + .8 * size)
        put(x, thud(130, 40 + 16 * (1 - size), .03, .08 + .24 * size, .03, .4, 2.2, .4 + .8 * size), 0, .9)
        crackle = low(noise(frames(.3 + .5 * size), rng), 500 + 4200 * decay(frames(.3 + .5 * size), .05 + .05 * size))
        return put(x, crackle * decay(len(crackle), .05 + .10 * size)[:, None], 0, 1.1)

    def bits(self, sec, count, rng, top=1.0):
        x = blank(sec)
        for _ in range(count):
            n = frames(rng.uniform(.02, .12))
            f = 1500 * 4 ** rng.random() * top
            y = sine(f, n, 0, 1.6 * decay(n, .01) * sine(f * 1.5, n)) * decay(n, .02)
            put(x, pan(fade(y), rng.uniform(-1, 1)), rng.exponential(sec / 5), rng.uniform(.04, .15))
        return x + high(noise(len(x), rng), 4500) * (np.random.default_rng(5).random(len(x)) > .985)[:, None] * decay(len(x), sec / 6)[:, None] * 1.4

    def stab(self, notes, sec, bright, tau, rng):
        n = frames(sec)
        x = sum(brass(m, n, rng, bright, 500, .035, .2, 1.3) for m in notes) / len(notes) ** .5
        return x * np.minimum(1, 1.3 * decay(n, tau * 1.3))[:, None]


KITS = {"nightdrive": Nightdrive(), "chrome": Chrome(), "raincity": Raincity()}
SPACE = {"nightdrive": 1.0, "chrome": .8, "raincity": 1.7}


def space(k, x, rng, wet, sec=.8, echo=0.0):
    name = type(k).__name__.lower()
    size = SPACE[name]
    if echo:
        x = np.concatenate([x, blank(k.step * 9 / SR)])
        x = x + echo * convolve(x, echo_ir(k.step * 3, .42, 3))[:len(x)]
    x = np.concatenate([x, blank(sec * size * .5)])
    return x + wet * size * convolve(x, room(sec * size, rng, k.dark, .008))[:len(x)]


def air(sec, rng, lo, hi, peak=.5, res=.45):
    """Noise through a filter that travels."""
    n = frames(sec)
    p = np.arange(n) / n
    e = np.where(p < peak, (p / max(peak, 1e-3)) ** 2, ((1 - p) / (1 - peak)) ** 1.6)
    return ladder(noise(n, rng) * 1.6, lo * (hi / lo) ** p, res, 1.2) * e[:, None]


def run_up(k, notes, gap, rng, sec=1.0, bright=3600, tau=.12, start=0.0):
    x = blank(sec)
    for i, m in enumerate(notes):
        put(x, k.tone(m, .5, bright, tau, rng), start + i * gap, .55)
    return x


# BREACH -------------------------------------------------------------------------------

def link(k, rng, i):
    x = put(blank(.42), k.tone(note(i) + 12, .40, 2200 + 240 * i, .070, rng), 0, .9)
    put(x, k.tone(note(i) + 24, .2, 3000, .025, rng), 0, .25)
    return space(k, x, rng, .018, .6, .16)


def link_armored(k, rng):
    x = put(blank(.4), clank(rng, 262, .07), 0, .6)
    put(x, k.tone(45, .3, 1500, .05, rng), 0, .8)
    return space(k, x, rng, .03, .6)


def link_cache(k, rng):
    return space(k, run_up(k, (81, 88, 93, 100), .032, rng, .6, 4200, .08), rng, .03, 1.0, .25)


def link_worm(k, rng):
    n = frames(.30)
    t = clock(n)
    f = 240 * 2 ** (1.5 * t / .3 + .35 * np.sin(2 * np.pi * 22 * t))
    x = ladder(vco(f, n, rng, 2, 15, .6), 1200 + 5200 * (.5 + .5 * np.sin(2 * np.pi * 22 * t)), .6, 1.6)
    return space(k, x * decay(n, .10)[:, None], rng, .02)


def pop(k, rng, i):
    x = blank(.7)
    put(x, k.hit(.25, rng), 0, .62)
    put(x, k.stab([note(i), note(i) + 7, note(i) + 12], .42, 3000 + 450 * i, .095, rng), 0, .55)
    put(x, k.sweep(hz(note(i) + 36), hz(note(i) + 7), .16, rng, .5) * decay(frames(.16), .04)[:, None], 0, .30)
    put(x, k.bits(.6, 10 + 2 * i, rng, 1 + .05 * i), .015, .8)
    return space(k, np.tanh(x * 1.2), rng, .025, .8)


def pop_slow(k, rng, i):
    x = blank(1.4)
    put(x, k.hit(.9, rng), 0, .75)
    put(x, k.stab([note(i) - 12, note(i) - 5, note(i)], 1.2, 1700 + 200 * i, .30, rng), 0, .6)
    put(x, k.sweep(hz(note(i) + 24), hz(note(i) - 17), .8, rng, .5) * decay(frames(.8), .16)[:, None], 0, .28)
    put(x, k.bits(1.3, 22, rng, .45), .03, .8)
    return space(k, np.tanh(x * 1.2), rng, .05, 2.0)


def slow_down(k, rng):
    n = frames(1.0)
    f = 440 * 2 ** (-3.2 * (1 - decay(n, .24)))
    x = ladder(vco(f, n, rng, 3, 12, .5), 220 + 4200 * decay(n, .22), .6, 1.4) * decay(n, .34)[:, None]
    put(x, k.hit(1, rng), 0, .35)
    return space(k, x + air(1.0, rng, 6000, 140, .04) * .5, rng, .045, 1.8)


def speed_up(k, rng):
    n = frames(.5)
    p = np.arange(n) / n
    x = ladder(vco(80 * 2 ** (2.4 * p ** 2), n, rng, 3, 12, .5), 260 + 4800 * p ** 2, .6, 1.4) * (np.sin(np.pi * p ** 1.6) ** 1.3)[:, None]
    return space(k, x + air(.5, rng, 260, 6500, .75) * .5, rng, .025)


def core_hit(k, rng):
    x = put(blank(.5), k.hit(.5, rng), 0, .8)
    put(x, k.stab([33, 45, 52], .4, 2600, .08, rng), 0, .6)
    put(x, clank(rng, 220, .06), 0, .35)
    return space(k, np.tanh(x * 1.3), rng, .03, .8)


def core_breach(k, rng):
    x = blank(2.6)
    put(x, k.hit(1, rng), 0, 1.0)
    put(x, k.hit(1, rng), k.step * 2 / SR, .5)
    put(x, k.stab([33, 45, 52, 57, 64, 69], 2.5, 6500, .85, rng), 0, .85)
    put(x, k.sweep(hz(105), hz(33), 1.1, rng, .45) * decay(frames(1.1), .26)[:, None], 0, .35)
    put(x, k.bits(2.2, 70, rng, .9), 0, 1.0)
    put(x, cymbal(rng, .5, 400, 3800), 0, .8)
    put(x, run_up(k, (69, 72, 76, 81, 84, 88), k.step / SR, rng, 1.6, 4200, .16), k.step / SR, .42)
    return space(k, np.tanh(x * 1.4), rng, .05, 2.8)


def dive(k, rng):
    n = frames(1.1)
    p = np.arange(n) / n
    x = ladder(vco(330 * 2 ** (-3 * p), n, rng, 3, 18, .4), 3200 * (1 - p) + 180, .5, 1.5) * np.sin(np.pi * p)[:, None] * .7
    x = np.concatenate([x + air(1.1, rng, 5200, 200, .5) * .7, blank(.6)])
    put(x, k.hit(.8, rng), .95, 1.0)
    return space(k, x, rng, .035, 1.8)


def sweep_warn(k, rng):
    x = blank(.5)
    for i, at in enumerate((0, .13)):
        n = frames(.11)
        y = ladder(vco(hz(88 - i), n, rng, 2, 14, .9), 3800, .4, 1.6) * adsr(n, .002, .05, .6, .02)[:, None]
        put(x, y, at, .5)
    return space(k, x, rng, .025, .7)


def sweep_fire(k, rng):
    n = frames(.55)
    beam = k.sweep(3200, 60, .55, rng, .35) * decay(n, .13)[:, None]
    x = beam + air(.55, rng, 9000, 260, .03) * .8
    put(x, k.hit(.6, rng), 0, .55)
    return space(k, np.tanh(x * 1.4), rng, .03, 1.0)


def clutch(k, rng):
    x = run_up(k, (81, 88, 93, 100), .05, rng, 1.0, 4800, .14)
    put(x, k.stab([57, 64, 69], .9, 4200, .20, rng), 0, .5)
    put(x, k.hit(.3, rng), 0, .6)
    return space(k, x, rng, .045, 1.6, .25)


def cut(k, rng):
    n = frames(1.0)
    t = clock(n)
    gate = np.where((t * 38).astype(int) % 3 == 1, .15, 1) * (t < .24) + (t >= .24)
    x = np.tanh(vco(hz(45) * (1 - .35 * t), n, rng, 3, 20) + vco(hz(51) * (1 - .35 * t), n, rng, 3, 20))
    x = crushed(np.tanh(ladder(x, 500 + 6000 * decay(n, .15), .4, 2.5) * 2), 5, 5) * (decay(n, .20) * gate)[:, None]
    put(x, k.hit(1, rng), 0, 1.0)
    put(x, k.sweep(2600, 90, .4, rng, .4) * decay(frames(.4), .09)[:, None], 0, .5)
    put(x, k.bits(.9, 26, rng, .5), 0, .9)
    return space(k, np.tanh(x * 1.5), rng, .035, 1.4)


def corrupt(k, rng):
    n = frames(.32)
    f = 220 * 2 ** (-3.4 * clock(n))
    x = crushed(np.tanh(ladder(vco(f, n, rng, 2, 25, .8), 1900, .5, 2) * 2), 12, 3) * decay(n, .085)[:, None]
    return space(k, x, rng, .025, .6)


def crack(k, rng):
    x = put(blank(.35), clank(rng, 440, .05), 0, .8)
    put(x, k.hit(.1, rng), 0, .7)
    put(x, k.bits(.3, 10, rng), 0, .9)
    return space(k, x, rng, .025, .6)


def fever(k, rng):
    x = blank(2.0)
    s = k.step / SR
    put(x, run_up(k, (57, 60, 64, 69, 72, 76, 81, 84), s * .5, rng, 1.2, 4200, .10), 0, .6)
    put(x, air(s * 4, rng, 300, 9000, .95), 0, .6)
    put(x, k.hit(1, rng), s * 4, .9)
    put(x, k.stab([45, 57, 64, 69, 76], 1.4, 7000, .42, rng), s * 4, .85)
    put(x, k.sweep(220, 1760, .5, rng, .6) * decay(frames(.5), .15)[:, None], s * 4, .25)
    put(x, cymbal(rng, .35, 420, 4200), s * 4, .6)
    return space(k, np.tanh(x * 1.3), rng, .04, 1.8)


def fever_end(k, rng):
    x = run_up(k, (81, 76, 72, 69, 57), .07, rng, .9, 2200, .08)
    return space(k, put(x, air(.7, rng, 5000, 220, .1), 0, .4), rng, .045, 1.4)


def draft(k, rng):
    x = blank(1.5)
    for i, m in enumerate((57, 64, 71)):
        put(x, k.tone(m + 12, .9, 2600, .20, rng), i * k.step / SR, .6)
    put(x, k.stab([45, 57, 64, 71], 1.4, 1500, .5, rng), 0, .5)
    return space(k, x, rng, .045, 2.0, .2)


# Shared moments ------------------------------------------------------------------------

def install(k, rng):
    x = put(blank(1.0), k.hit(.5, rng), 0, .8)
    put(x, k.stab([45, 57, 64, 69], .9, 4600, .24, rng), .0, .65)
    put(x, run_up(k, (69, 76, 81), .09, rng, .8, 4000, .12), .05, .6)
    return space(k, x, rng, .03, 1.2)


def start(k, rng):
    x = put(blank(1.7), air(.32, rng, 300, 8500, .92), 0, .6)
    put(x, k.hit(1, rng), .30, .9)
    put(x, k.stab([33, 45, 57, 64, 69], 1.3, 5600, .36, rng), .30, .85)
    return space(k, np.tanh(x * 1.2), rng, .035, 1.6)


def milestone(k, rng):
    x = run_up(k, (69, 76, 81), k.step / SR, rng, 1.1, 4200, .14)
    put(x, k.stab([57, 64, 69], .8, 4200, .2, rng), 2 * k.step / SR, .5)
    return space(k, put(x, k.hit(.3, rng), 2 * k.step / SR, .5), rng, .04, 1.4)


def power_up(k, rng):
    n = frames(.4)
    p = np.arange(n) / n
    x = blank(1.1)
    put(x, k.sweep(110, 880, .4, rng, .8) * np.sin(np.pi * p ** .7)[:, None], 0, .5)
    put(x, run_up(k, (81, 88, 93), .035, rng, .7, 4600, .12), .26, .7)
    return space(k, put(x, k.hit(.3, rng), .26, .6), rng, .04, 1.2)


def win(k, rng):
    x = core_breach(k, rng) * .9
    return put(x, run_up(k, (69, 76, 81, 84, 88, 93, 100), k.step / SR, rng, 2.2, 4600, .22), .25, .7)


def record(k, rng):
    x = blank(2.2)
    s = k.step / SR
    for i, m in enumerate((57, 60, 64, 69)):
        put(x, k.stab([m, m + 7, m + 12], .4 if i < 3 else 1.5, 5200, .10 if i < 3 else .45, rng), i * s, .7)
    put(x, k.hit(.9, rng), 3 * s, .8)
    put(x, cymbal(rng, .35, 420, 4200), 3 * s, .5)
    return space(k, np.tanh(x * 1.1), rng, .04, 1.8)


def game_over(k, rng):
    n = frames(2.4)
    t = clock(n)
    f = 220 * 2 ** (-1.8 * t ** 1.3)
    x = sum(vco(f * r, n, rng, 3, 14, .3) for r in (.5, 1, 1.2, 1.5)) / 2
    x = ladder(x, 180 + 4600 * decay(n, .42), .4, 1.5) * decay(n, .70)[:, None]
    put(x, k.hit(1, rng), 0, .8)
    return space(k, np.tanh(x * 1.4), rng, .045, 2.6)


def ram_low(k, rng):
    x = blank(.7)
    for at, g in ((0, 1), (.17, .8)):
        n = frames(.13)
        y = ladder(vco(hz(69), n, rng, 2, 10, .7) + vco(hz(70), n, rng, 2, 10, .7), 2400, .4, 1.6) * adsr(n, .003, .06, .5, .02)[:, None]
        put(x, y, at, .4 * g)
        put(x, thud(80, 52, .02, .06, .02, .2, 2.4, .3), at, .7 * g)
    return space(k, x, rng, .02, .8)


def ui_tap(k, rng):
    x = put(blank(.14), k.tone(81, .12, 3200, .014, rng), 0, .8)
    return space(k, put(x, k.tone(57, .10, 1200, .012, rng), 0, .5), rng, .010, .25)


def count(k, rng):
    x = put(blank(.4), k.tone(69, .35, 2600, .07, rng), 0, .8)
    return space(k, put(x, k.hit(.1, rng), 0, .4), rng, .025, .7)


# The tap modes ---------------------------------------------------------------------------

def decode(k, rng, i):
    x = put(blank(.42), k.tone(note(i), .40, 2600 + 380 * i, .075, rng), 0, .85)
    put(x, k.tone(note(i) + 12, .25, 3800, .04, rng), 0, .35)
    put(x, k.hit(.05, rng), 0, .42)
    return space(k, put(x, k.bits(.25, 4 + i, rng), .01, .6), rng, .02, .6)


def decode_worm(k, rng):
    x = np.concatenate([link_worm(k, rng), blank(.1)])
    return put(x, k.hit(.1, rng), .02, .4)


def decode_big(k, rng):
    x = put(blank(1.0), k.hit(.7, rng), 0, .8)
    put(x, k.stab([45, 57, 64, 69], .9, 5200, .24, rng), 0, .7)
    put(x, run_up(k, (81, 88, 93, 100), .035, rng, .8, 4600, .10), 0, .5)
    return space(k, np.tanh(x * 1.2), rng, .03, 1.2)


def decode_armored(k, rng):
    x = put(blank(.7), clank(rng, 262, .09), 0, .6)
    put(x, k.hit(.6, rng), 0, .8)
    put(x, k.stab([45, 52, 57], .6, 4200, .14, rng), 0, .65)
    return space(k, np.tanh(put(x, k.bits(.6, 16, rng), .01, .9) * 1.2), rng, .028, .9)


def miss(k, rng):
    n = frames(.26)
    f = 116 * 2 ** (-2.4 * clock(n))
    x = np.tanh(ladder(vco(f, n, rng, 2, 40, .8), 1300, .5, 2.2) * 2) * decay(n, .07)[:, None]
    return space(k, x, rng, .012, .4)


def jobs(out, kit):
    return [(out, kit, s[0], s[1], i) for s in SOUNDS for i in (range(s[2]) if len(s) > 2 else [None])]


def render(job):
    out, kit, name, peak, i = job
    rng = np.random.default_rng(zlib.crc32(f"{kit}{name}{i}".encode()))
    x = globals()[name](KITS[kit], rng) if i is None else globals()[name](KITS[kit], rng, i)
    x = high(x, 28)
    if not np.isfinite(x).all():
        raise ValueError(f"{kit} {name}")
    x = fade(x, .0003, .06) * peak / np.abs(x).max()
    loud = np.nonzero(np.abs(x).max(1) > .0012)[0][-1]
    x = fade(x[:min(len(x), loud + frames(.02))], .0003, .03)
    sf.write(out / kit / "sfx" / (name + (f"_{i:02d}" if i is not None else "") + ".wav"), x, SR, subtype="PCM_16")
