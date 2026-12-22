"""Three directions for the soundtrack, one track of six layers plus an alarm layer each.

nightdrive   108 BPM   outrun: pulsing octave bass, gated snare, string machine, gliding lead
chrome       126 BPM   darksynth: distorted gallop, industrial drums, hard-sync lead, flat seconds
raincity      94.5 BPM  noir: brass swells, sequenced bass, half-time drums in a huge room

All in A minor, so the effects stay in tune with whatever is playing.
"""
from analog import *

STEPS = {"nightdrive": 6125, "chrome": 5250, "raincity": 7000}      # frames in a sixteenth
LAYERS = ["atmos", "bass", "beat", "tops", "arp", "hype", "danger"]
BARS = {"beat": 8, "tops": 8, "danger": 4}


def held(progression, bars=2):
    for i, (root, chord) in enumerate(progression):
        yield i * bars * 16, root, chord


# Drums shared by the directions --------------------------------------------------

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


def cymbal(rng, tau, tune=520.0, cut=7000.0, dirt=0.0):
    n = frames(min(2.5, tau * 6 + .01))
    m = sum(pulse(tune * r * (1 + .003 * rng.standard_normal()), n, .5, rng.random()) for r in (2, 3, 4.16, 5.43, 6.79, 8.21)) / 6
    x = stereo(high(m, cut, .9, 4)) + high(noise(n, rng), cut * 1.1) * .8
    x *= decay(n, tau)[:, None]
    return fade(np.tanh(x * (1 + dirt)) if dirt else x)


def glide(notes, bars, step, time=0.05, vibrato=0.006, start=0.25, a=.01, d=.4, s=.75, r=.06):
    """One line, played on one key at a time. Gives pitch, loudness and time since the last key."""
    n = bars * 16 * step
    f, g, age = np.full(n, 220.0), np.zeros(n), np.zeros(n)
    last = hz(notes[-1][1])
    for at, note, length in notes:
        i, m = int(at * step), min(int(length * step), n - int(at * step))
        t = clock(m)
        to = hz(note)
        wob = 1 + vibrato * np.sin(2 * np.pi * 5.6 * t) * np.clip((t - start) / .4, 0, 1)
        f[i:i + m] = np.exp(np.log(to) + (np.log(last) - np.log(to)) * np.exp(-t / time)) * wob
        g[i:i + m] = adsr(m, a, d, s, r)
        age[i:i + m] = t
        last = to
    return f, g, age


def ducked(l, depth, every=4, release=.6):
    l.x = l.x * pump(l.n, depth, every * l.step, release)
    return l


# NIGHTDRIVE ----------------------------------------------------------------------

ND = STEPS["nightdrive"]
DRIVE = [(33, [57, 60, 64, 71]), (29, [57, 60, 64, 65]), (38, [57, 62, 65, 72]), (28, [55, 59, 62, 64]),
         (33, [57, 60, 64, 71]), (29, [57, 60, 65, 69]), (31, [55, 59, 62, 69]), (28, [55, 59, 64, 69])]


def nightdrive_atmos(rng):
    l = Loop(16, ND)
    for at, root, chord in held(DRIVE):
        n = 32 * ND + frames(.9)
        for k, m in enumerate(chord):
            x = vco(hz(m), n, rng, 2, 9, .55, 0, .8)
            x = low(x, 1300 + 1500 * np.sin(np.pi * np.arange(n) / n) ** 2, .8)
            l.add(high(x, 170) * adsr(n, .35, 1, 1, .9)[:, None], at, .5)
    l.x = chorus(l.x, .5, 1.2, 1.0)
    ducked(l, .30)
    return l.send(room(2.8, rng, 5000), .045)


def nightdrive_bass(rng):
    l = Loop(16, ND)
    line = [0, 0, 12, 0, 0, 12, 0, 12, 0, 0, 12, 0, 0, 12, 7, 12]
    for at, root, _ in held(DRIVE):
        for s in range(32):
            up = line[s % 16]
            n = int(.86 * ND)
            f = hz(root + up)
            x = vco(f, n, rng, 2, 6, .45, 0, 0).mean(1)
            hit = 1.0 if s % 4 == 2 else .75 if up else .55
            swell = .75 + .35 * np.sin(2 * np.pi * (at + s) / 128)
            x = ladder(x, 260 + (1500 + 4200 * hit) * swell * decay(n, .085), .45, 1.7)
            x = np.tanh(x * 1.6) * .8 + sine(hz(root), n) * .45
            l.add(fade(x * adsr(n, .002, .18, .55, .015), r=.01), at + s, .8 + .2 * hit)
    return ducked(l, .55, 4, .5)


def nightdrive_beat(rng):
    l, plate = Loop(8, ND), Loop(8, ND)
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
    l.x += convolve(plate.x, gated(.24, rng), circular=True) * .11
    return l


def nightdrive_tops(rng):
    l = Loop(8, ND)
    for s in range(128):
        l.add(pan(cymbal(rng, .016 if s % 4 != 2 else .060).mean(1), .25), s, [.65, .32, .8, .36][s % 4] * rng.uniform(.88, 1.08))
        if s % 32 in (7, 23, 30):                         # the electric clap answers off the beat
            x = band(noise(frames(.16), rng), 1300, 1.2) * decay(frames(.16), .035)[:, None]
            l.add(fade(x), s, .7)
        if s % 16 == 10:
            l.add(pan(drumtom(69, rng, .05).mean(1), -.6), s, .22)
    return l.send(room(.5, rng, 8000), .02)


def nightdrive_arp(rng):
    l = Loop(16, ND)
    order = [0, 1, 2, 3, 4, 3, 2, 1, 0, 2, 1, 3, 2, 4, 3, 5]
    for at, _, chord in held(DRIVE):
        keys = chord + [chord[0] + 12, chord[1] + 12]
        for s in range(32):
            n = int(1.25 * ND)
            x = vco(hz(keys[order[s % 16]] + 12), n, rng, 1, 0, .9, 0, 0, 2).mean(1)
            open_ = 700 + 2600 * (.5 - .5 * np.cos(2 * np.pi * (at + s) / 256))
            x = ladder(x, 700 + 2.2 * open_ * decay(n, .11) * (1.3 if s % 4 == 0 else 1), .5, 1.0)
            l.add(pan(fade(x * decay(n, .11), r=.02), .35 * (-1) ** s), at + s, 1.0 if s % 4 == 0 else .75)
    l.x = chorus(l.x, .8, .8, .7)
    ducked(l, .30)
    return l.send(echo_ir(ND * 3, .55, 6), .40).send(room(1.8, rng, 6500), .025)


DRIVE_LEAD = [
    [(0, 76, 10), (10, 74, 2), (12, 72, 4), (16, 76, 14)], [(0, 81, 10), (10, 79, 2), (12, 76, 4), (16, 77, 8), (24, 76, 6)],
    [(0, 77, 10), (10, 76, 2), (12, 74, 4), (16, 81, 14)], [(0, 79, 10), (10, 78, 2), (12, 79, 4), (16, 83, 8), (24, 79, 6)],
    [(0, 84, 10), (10, 83, 2), (12, 81, 4), (16, 76, 14)], [(0, 81, 6), (6, 84, 6), (12, 81, 4), (16, 77, 8), (24, 81, 6)],
    [(0, 83, 10), (10, 81, 2), (12, 79, 4), (16, 74, 8), (24, 79, 6)], [(0, 76, 6), (6, 79, 6), (12, 83, 4), (16, 88, 15)],
]


def nightdrive_hype(rng):
    l = Loop(16, ND)
    notes = [(i * 32 + s, m, d) for i, p in enumerate(DRIVE_LEAD) for s, m, d in p]
    f, g, age = glide(notes, 16, ND, .045)
    x = vco(f, l.n, rng, 3, 10, .5, 0, .6)
    x = ladder(x, 2400 + 7000 * np.exp(-age / .4), .22, 1.2) * g[:, None]
    l.x += high(x, 240) * .9
    for at, root, chord in held(DRIVE):                   # brass stabs under it
        for s in (0, 6, 12, 16, 22, 27):
            n = int(2.4 * ND)
            y = sum(vco(hz(m), n, rng, 2, 10, .3, 0, .9) for m in chord[:3] + [chord[0] + 12]) / 2
            y = ladder(y, 500 + 7500 * np.minimum(1, clock(n) / .012) * decay(n, .15), .2, .9)
            l.add(fade(high(y, 200) * adsr(n, .003, .2, .4, .05)[:, None]), at + s, .55)
    for bar in (0, 8):
        l.add(cymbal(rng, .55, 420, 4200), bar * 16, .7)
    ducked(l, .28)
    return l.send(echo_ir(ND * 3, .5, 5), .26).send(room(2.4, rng, 6500), .035)


# CHROME ----------------------------------------------------------------------------

CH = STEPS["chrome"]
DARK = [(33, 0), (33, 0), (34, 1), (33, 0), (33, 0), (36, 3), (34, 1), (28, -5)]


def chrome_atmos(rng):
    """A choir that should not be there, over a machine hall."""
    l = Loop(16, CH)
    for at, root, up in held(DARK):
        n = 32 * CH + frames(.7)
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


def chrome_bass(rng):
    l = Loop(16, CH)
    for at, root, _ in held(DARK):
        for s in range(32):
            if GALLOP[s % 16] == ".":
                continue
            up = TURN[s % 16] if s >= 16 else (12 if s in (7, 15) else 0)
            n = int(.9 * CH)
            f = hz(root + up)
            x = vco(f, n, rng, 3, 13, .5, 0, .5) + stereo(sync(f, 2.0 + 2.6 * decay(n, .05), n, rng.random())) * .7
            x = ladder(x, 500 + (6500 if s % 4 == 2 else 4200) * decay(n, .08), .32, 2.6)
            x = np.tanh(high(x, 110) * 3.2) * .62
            x = low(x, 9000) * 1.15 + stereo(np.tanh(sine(f, n) * 1.6)) * .55
            l.add(fade(x * adsr(n, .002, .2, .7, .012)[:, None], r=.008), at + s)
    return ducked(l, .7, 4, .55)


def clank(rng, f=330.0, tau=.09):
    n = frames(tau * 6)
    x = sum(sine(f * r, n, rng.random()) * decay(n, tau / r ** .35) / r ** .4 for r in (1, 1.47, 2.09, 2.56, 3.39, 4.21, 5.77))
    return fade(np.tanh(pan(x, 0) * 1.4 + high(noise(n, rng), 3000) * decay(n, .006)[:, None] * 2))


def chrome_beat(rng):
    l, hall = Loop(8, CH), Loop(8, CH)
    k = thud(230, 47, .018, .10, .045, 1.2, 4.0)
    s1 = np.tanh(smack(rng, 172, .15, 1.0, 11000, 3.5) * 1.2)
    metal = clank(rng, 410, .10)
    for bar in range(8):
        a = bar * 16
        for s in (0, 4, 8, 12):
            l.add(k, a + s)
        for s in (4, 12):
            hall.add(s1, a + s, .82)
            hall.add(metal[:len(metal)], a + s, .22)
        if bar % 2:
            l.add(k, a + 14.0, .75)
        if bar % 4 == 3:
            for s in (13, 14, 15):
                hall.add(s1, a + s, .35 + .12 * (s - 13))
    hall.send(gated(.30, rng, 6000), .10)
    l.x = np.tanh((l.x + hall.x) * 1.15)
    return l


def chrome_tops(rng):
    l = Loop(8, CH)
    for s in range(128):
        l.add(cymbal(rng, .012 if s % 4 != 2 else .085, 610, 6500, 1.5), s, [.42, .34, .75, .4][s % 4])
        if s % 32 in (3, 11, 22, 27):
            l.add(pan(clank(rng, [520, 690, 390, 830][(s // 3) % 4], .05).mean(1), .7 * (-1) ** s), s, .30)
        if s % 64 in (28, 29, 30, 31, 62, 63):            # the signal breaks up
            m = CH // 2
            z = crushed(sine(hz(93 - (s % 4) * 5), m) * decay(m, .02), 7, 3)
            for h in (0, .5):
                l.add(pan(fade(z), rng.uniform(-.9, .9)), s + h, .22)
    return l.send(room(.5, rng, 7000), .02)


def chrome_arp(rng):
    l = Loop(16, CH)
    cell = [0, 12, 7, 0, 15, 12, 7, 12, 0, 12, 7, 0, 13, 12, 7, 3]
    for at, root, up in held(DARK):
        for s in range(32):
            n = int(.95 * CH)
            m = 57 + cell[s % 16] + (up if up in (1, 3) and cell[s % 16] in (0, 12) else 0)
            sweep = .5 - .5 * np.cos(2 * np.pi * (at + s) / 128)
            x = sync(hz(m), 1.5 + 2.8 * sweep + 1.2 * decay(n, .04), n)
            x = ladder(x, 900 + (3000 + 6500 * sweep) * decay(n, .08), .45, 1.8)
            l.add(pan(fade(np.tanh(x * 2) * decay(n, .085), r=.01), .5 * (-1) ** (s // 2)), at + s, 1.0 if s % 4 == 0 else .7)
    l.x = high(l.x, 260)
    ducked(l, .45)
    return l.send(echo_ir(CH * 3, .5, 5), .26).send(room(1.2, rng, 6000), .02)


CHROME_LEAD = [
    [(0, 81, 6), (6, 82, 2), (8, 81, 4), (12, 76, 4), (16, 79, 6), (22, 76, 2), (24, 75, 4), (28, 76, 4)],
    [(0, 81, 6), (6, 84, 2), (8, 82, 4), (12, 81, 4), (16, 76, 12)],
    [(0, 82, 6), (6, 84, 2), (8, 82, 4), (12, 77, 4), (16, 86, 6), (22, 84, 2), (24, 82, 8)],
    [(0, 81, 12), (12, 76, 4), (16, 81, 3), (19, 82, 3), (22, 84, 2), (24, 88, 8)],
    [(0, 93, 6), (6, 91, 2), (8, 88, 4), (12, 84, 4), (16, 88, 6), (22, 84, 2), (24, 81, 8)],
    [(0, 84, 6), (6, 86, 2), (8, 88, 4), (12, 91, 4), (16, 88, 12)],
    [(0, 86, 6), (6, 89, 2), (8, 86, 4), (12, 82, 4), (16, 89, 6), (22, 86, 2), (24, 82, 8)],
    [(0, 88, 8), (8, 83, 8), (16, 80, 8), (24, 76, 7)],
]


def chrome_hype(rng):
    l = Loop(16, CH)
    notes = [(i * 32 + s, m - 12, d) for i, p in enumerate(CHROME_LEAD) for s, m, d in p]
    f, g, age = glide(notes, 16, CH, .022, .008, .12, .004, .3, .8, .03)
    x = pan(sync(f, 1.6 + 1.5 * np.exp(-age / .16), l.n), 0) * .8 + vco(f, l.n, rng, 4, 16, .4, 0, .9)
    x = np.tanh(ladder(x, 2800 + 8000 * np.exp(-age / .35), .22, 2.0) * 2.4) * g[:, None]
    l.x += high(x, 280) * .62
    for at, root, _ in held(DARK):                        # power chords
        for s, d in ((0, 3), (3, 3), (6, 2), (16, 3), (19, 3), (22, 2), (28, 2), (30, 2)):
            n = int(d * .8 * CH)
            y = sum(vco(hz(root + 12 + m), n, rng, 3, 14, 0, 0, 1) for m in (0, 7, 12))
            y = np.tanh(ladder(np.tanh(y), 1100 + 8000 * decay(n, .12), .2, 1.4) * 2.2)
            l.add(fade(high(y, 160) * adsr(n, .002, .3, .7, .02)[:, None]), at + s, .42)
    for bar in range(0, 16, 4):
        l.add(cymbal(rng, .5, 380, 3600, 1), bar * 16, .6)
    ducked(l, .5)
    return l.send(echo_ir(CH * 3, .42, 4), .16).send(room(1.6, rng, 6000), .03)


# RAINCITY --------------------------------------------------------------------------

RC = STEPS["raincity"]
RAIN = [(33, [57, 64, 71, 72]), (29, [57, 60, 64, 69]), (38, [57, 62, 65, 69]), (33, [57, 60, 64, 71]),
        (29, [53, 60, 67, 69]), (36, [55, 60, 64, 71]), (38, [57, 62, 64, 72]), (28, [55, 59, 64, 69])]


def brass(note, n, rng, peak=2600.0, rest=850.0, attack=.30, release=1.0, dirt=1.1):
    """The big polysynth of the noir films: every note opens slowly and leans on its filter."""
    t = clock(n)
    f = hz(note) * (1 - .018 * np.exp(-t / .07)) * (1 + .004 * np.sin(2 * np.pi * 5.1 * t) * np.clip((t - .7) / .8, 0, 1))
    x = vco(f, n, rng, 2, 11, .5, 0, .8, 5)
    env = np.minimum(1, t / attack) ** 1.4 * (rest / peak + (1 - rest / peak) * np.exp(-np.maximum(0, t - attack) / .8))
    x = ladder(x, 220 + 1.7 * peak * env, .22, dirt)
    ring = x * sine(hz(note) * 1.5 + 90, n)[:, None] * np.exp(-t / .25)[:, None] * .35
    return (x + ring) * adsr(n, attack * .5, 1.5, .8, release)[:, None]


def raincity_atmos(rng):
    l = Loop(16, RC)
    for at, root, chord in held(RAIN):
        n = 32 * RC + frames(1.4)
        for k, m in enumerate(chord):
            l.add(high(brass(m, n, rng, 1500, 620, .9, 1.4), 130), at + k * .5, .5)
        l.add(low(vco(hz(root + 12), n, rng, 2, 8), 260) * adsr(n, .6, 1, 1, 1.4)[:, None], at, .5)
    wet = high(noise(l.n, rng), 2600)
    slow = .6 + .4 * np.sin(2 * np.pi * np.arange(l.n) / l.n * 5)
    l.x += circular(wet, lambda x: low(x, 7000)) * .014 * slow[:, None]      # rain on glass
    for k in range(9):                                    # signs far below
        m = frames(1.8)
        l.add(pan(fade(sine(hz([93, 88, 96, 91][k % 4]), m, 0, 1.2 * sine(hz(93) * 1.5, m) * decay(m, .3)) * decay(m, .4), r=.1), rng.uniform(-.9, .9)), k * 28 + 11, .07)
    l.x = wow(l.x, 4)
    return l.send(room(6.0, rng, 4200), .075)


def raincity_bass(rng):
    l = Loop(16, RC)
    line = [0, 0, 12, 0, 7, 0, 12, 7, 0, 0, 12, 0, 7, 12, 10, 7]
    for at, root, _ in held(RAIN):
        for s in range(32):
            n = int(.8 * RC)
            f = hz(root + line[s % 16])
            x = vco(f, n, rng, 2, 5, .6, 0, .2).mean(1)
            sweep = .5 - .5 * np.cos(2 * np.pi * (at + s) / 128)
            x = ladder(x, 260 + (1500 + 3600 * sweep) * decay(n, .075), .5, 1.4) * decay(n, .17)
            l.add(fade(x, r=.02), at + s, .95 if s % 4 == 0 else .6)
        n = 30 * RC
        x = ladder(vco(hz(root), n, rng, 2, 6).mean(1), 210, .2, 1.4) * .55 + sine(hz(root), n) * .45
        l.add(fade(x * adsr(n, .02, 1.5, .7, .4), r=.05), at, .55)
    return ducked(l, .3, 16, .2)


def raincity_beat(rng):
    l, hall = Loop(8, RC), Loop(8, RC)
    k, s1 = thud(120, 42, .035, .24, .06, .35, 1.8, .9), smack(rng, 168, .17, 1.0, 7500, 1.8)
    for bar in range(8):
        a = bar * 16
        for s in ([0, 7, 10] if bar % 2 == 0 else [0, 3, 10]):
            l.add(k, a + s, 1.0 if s == 0 else .75)
        hall.add(k, a, .25)
        l.add(s1, a + 8, .7)
        hall.add(s1, a + 8, .9)
        if bar % 4 == 3:                                  # kettle drums roll into the turn
            for i, m in enumerate((45, 45, 48, 45, 41, 40)):
                hall.add(drumtom(m, rng, .26), a + 10 + i, .7)
    l.x += hall.send(room(2.6, rng, 5000, .02), .075).x
    return l


def raincity_tops(rng):
    l = Loop(8, RC)
    for s in range(128):
        l.add(pan(cymbal(rng, .02 if s % 8 != 6 else .13, 480, 7500).mean(1), .3 * np.sin(s)), s + (.1 if s % 2 else 0), [.7, .28, .5, .34][s % 4] * rng.uniform(.75, 1.1))
        if s % 32 in (6, 13, 19, 29):
            m = frames(.12)
            l.add(pan(fade(sine(hz(81) * (1 + .5 * decay(m, .01)), m) * decay(m, .025)), .8 * (-1) ** s), s, .35)
    return l.send(echo_ir(RC * 3, .4, 4), .18).send(room(1.6, rng, 6000), .03)


def raincity_arp(rng):
    l = Loop(16, RC)
    for at, _, chord in held(RAIN):
        keys = sorted(chord) + [chord[0] + 12, chord[1] + 12]
        for i, s in enumerate(range(0, 32)):
            if s % 8 in (3, 7) and s % 16 != 15:
                continue
            n = int(2.2 * RC)
            x = vco(hz(keys[(i * 5) % 6] + 12), n, rng, 2, 6, .5, 0, .3).mean(1)
            x = ladder(x, 600 + 4600 * decay(n, .13), .4, .9) * decay(n, .17)
            l.add(pan(fade(x, a=.004, r=.03), .6 * np.sin(i * 2.1)), at + s, .9 if s % 4 == 0 else .65)
    l.x = wow(chorus(l.x, .6, 1, .8), 5, .7)
    return l.send(echo_ir(RC * 3, .6, 7), .5).send(room(3.5, rng, 5000), .04)


RAIN_LEAD = [
    [(0, 76, 14), (14, 74, 2), (16, 71, 8), (24, 72, 8)], [(0, 69, 20), (20, 72, 4), (24, 76, 8)],
    [(0, 81, 14), (14, 79, 2), (16, 77, 8), (24, 74, 8)], [(0, 76, 28)],
    [(0, 81, 14), (14, 84, 2), (16, 83, 8), (24, 79, 8)], [(0, 79, 12), (12, 76, 4), (16, 83, 15)],
    [(0, 84, 14), (14, 81, 2), (16, 77, 8), (24, 74, 8)], [(0, 76, 12), (12, 79, 4), (16, 83, 15)],
]


def raincity_hype(rng):
    l = Loop(16, RC)
    notes = [(i * 32 + s, m, d) for i, p in enumerate(RAIN_LEAD) for s, m, d in p]
    f, g, age = glide(notes, 16, RC, .075, .008, .35, .05, 1.0, .8, .12)
    x = vco(f, l.n, rng, 2, 12, .6, 0, .6, 5) + vco(f / 2, l.n, rng, 2, 10, 0, 0, .8, 5) * .5
    x = ladder(x, 700 + 6800 * np.minimum(1, age / .14) * (.35 + .65 * np.exp(-age / .9)), .25, 1.3) * g[:, None]
    l.x += high(x, 200)
    for at, root, chord in held(RAIN):
        n = 26 * RC
        for m in (root + 12, root + 19, root + 24, chord[1]):
            l.add(high(brass(m, n, rng, 3600, 900, .10, .8, 1.5), 110), at, .42)
        for s in (12, 13, 14, 15, 28, 29, 30, 31):
            l.add(drumtom([52, 48, 45, 40][s % 4], rng, .2), at + s, .22)
    for bar in (0, 8):
        l.add(cymbal(rng, .8, 360, 4000), bar * 16, .5)
    return l.send(echo_ir(RC * 3, .5, 5), .28).send(room(4.0, rng, 5500), .055)


# The alarm: RAM is running out ------------------------------------------------------

def alarm(rng, step, tone, dirt):
    """A heart, a clock that gets louder every beat, and a two-tone horn."""
    l = Loop(4, step)
    heart = thud(60, 46, .03, .07, .02, .1, 1.6, .3)
    for beat in range(16):
        l.add(heart, beat * 4, 1)
        l.add(heart, beat * 4 + 1.4, .65)
    for s in range(64):
        n = frames(.05)
        x = sine(hz([98, 94][s % 2]), n) * decay(n, .010)
        l.add(pan(fade(x), .5 * (-1) ** s), s, .12 + .26 * (s % 16) / 16)
    for bar in range(4):
        for k, m in enumerate((tone, tone + 1)):
            n = int(3.4 * step)
            x = ladder(vco(hz(m), n, rng, 3, 12, .4), 500 + 1500 * np.sin(np.pi * np.arange(n) / n), .4, dirt)
            l.add(fade(x * adsr(n, .05, 1, 1, .15)[:, None]), bar * 16 + k * 4, .20)
    return l.send(room(1.4, rng, 4500), .03)


def nightdrive_danger(rng): return alarm(rng, ND, 57, 1.2)
def chrome_danger(rng): return alarm(rng, CH, 57, 3.0)
def raincity_danger(rng): return alarm(rng, RC, 57, 1.0)


# dB RMS per layer.
LEVELS = {
    "nightdrive": dict(atmos=-26.5, bass=-19.5, beat=-19.0, tops=-31, arp=-27.0, hype=-22.5, danger=-25),
    "chrome":     dict(atmos=-28.0, bass=-18.5, beat=-18.0, tops=-30, arp=-27.0, hype=-22.5, danger=-25),
    "raincity":   dict(atmos=-23.5, bass=-20.5, beat=-20.0, tops=-32, arp=-27.0, hype=-21.5, danger=-25),
}
