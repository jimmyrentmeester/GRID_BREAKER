"""Analogue-style parts on top of synth.py: drifting oscillators, a driven ladder filter,
hard sync, bucket-brigade chorus, gated reverb and tape."""
import sys
from pathlib import Path

import numpy as np
from numba import njit

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from synth import *                                      # noqa: E402,F401,F403
from synth import SR, clock, convolve, curve, decay, frames, high, hz, low, noise, pan, pulse, saw, sine, stereo


@njit(cache=True)
def _ladder(x, cutoff, res, amount):
    """Four saturating stages with feedback, run at twice the sample rate."""
    out = np.empty(len(x))
    a = b = c = d = last = before = 0.0
    for i in range(len(x)):
        g = 1.0 - np.exp(-2 * np.pi * min(max(cutoff[i], 20.0), 16000.0) / 88200.0)
        for half in (0.5, 1.0):
            u = (before + (x[i] - before) * half) * amount
            u = np.tanh(u * (1 + 1.6 * res) - 4 * res * 0.5 * (d + last))
            last = d
            a += g * (u - np.tanh(a))
            b += g * (np.tanh(a) - np.tanh(b))
            c += g * (np.tanh(b) - np.tanh(c))
            d += g * (np.tanh(c) - np.tanh(d))
        before = x[i]
        out[i] = d
    return out


def ladder(x, cutoff, res=0.3, amount=1.0):
    """The sound of the era: low-pass that growls when pushed. `res` 0..1 (1 sings)."""
    c = curve(cutoff, len(x))
    if x.ndim == 1:
        return _ladder(np.ascontiguousarray(x), c, res, amount)
    return np.stack([_ladder(np.ascontiguousarray(x[:, k]), c, res, amount) for k in (0, 1)], 1)


def drift(n, rng, cents=3.0):
    """No analogue oscillator stays in tune. A frequency ratio that wanders."""
    t = clock(n)
    c = rng.normal(0, cents / 2) + sum(np.sin(2 * np.pi * (rng.uniform(.1, .9) * t + rng.random())) for _ in range(3)) * cents / 2.5
    return 2 ** (c / 1200)


def vco(f, n, rng, saws=2, cents=7.0, square=0.0, sub=0.0, spread=0.7, wander=3.0):
    """One key held down: detuned saws, a square with a moving pulse width and a sub."""
    f = curve(f, n)
    out = np.zeros((n, 2))
    for k in (np.linspace(-1, 1, saws) if saws > 1 else [0.0]):
        out += pan(saw(f * 2 ** (k * cents / 1200) * drift(n, rng, wander), n, rng.random()), k * spread)
    out /= max(1, saws) ** 0.5
    if square:
        width = 0.5 + 0.32 * np.sin(2 * np.pi * (rng.uniform(.25, .6) * clock(n) + rng.random()))
        out += stereo(_pwm(f * drift(n, rng, wander), width, rng.random())) * square
    if sub:
        out += stereo(pulse(f / 2, n, 0.5, 0.0)) * sub
    return out


@njit(cache=True)
def _pwm(f, width, phase):
    out = np.empty(len(f))
    p = phase
    for i in range(len(f)):
        dt = f[i] / 44100.0
        w = width[i]
        v = 1.0 if p < w else -1.0
        for edge, sign in ((p, 1.0), ((p - w) % 1.0, -1.0)):
            if edge < dt:
                e = edge / dt
                v += sign * (e + e - e * e - 1.0)
            elif edge > 1.0 - dt:
                e = (edge - 1.0) / dt
                v += sign * (e * e + e + e + 1.0)
        out[i] = v - (2 * w - 1)
        p += dt
        if p >= 1.0:
            p -= 1.0
    return out


@njit(cache=True)
def _sync(f, ratio, phase):
    out = np.empty(len(f) * 8)
    p, q = phase, 0.0
    for i in range(len(f)):
        for k in range(8):
            out[i * 8 + k] = 2.0 * q - 1.0
            dt = f[i] / (44100.0 * 8)
            p += dt
            q += dt * ratio[i]
            if q >= 1.0:
                q -= 1.0
            if p >= 1.0:
                p -= 1.0
                q = p * ratio[i] % 1.0
    return out


def sync(f, ratio, n, phase=0.0):
    """Hard sync: a saw forced to restart. Move `ratio` and it tears."""
    x = _sync(curve(f, n), curve(ratio, n), phase)
    y = np.fft.rfft(x)[:n // 2 + 1]
    y *= np.clip((21000 - np.linspace(0, SR / 2, len(y))) / 2000, 0, 1)
    return np.fft.irfft(y, n) / 8


def moved(x, delay):
    """Read a loop with a delay (in frames) that may change all the time."""
    n = len(x)
    at = (np.arange(n) - delay) % n
    i = at.astype(int)
    r = (at - i)[:, None]
    return x[i % n] * (1 - r) + x[(i + 1) % n] * r


def chorus(x, rate=0.55, depth=1.0, wet=0.8):
    """The chorus of an eighties string machine: left and right swing against each other."""
    n = len(x)
    turns = max(1, round(rate * n / SR))
    tri = 2 * np.abs(2 * ((np.arange(n) * turns / n) % 1) - 1) - 1
    mid = 0.0035 * SR
    a, b = moved(x, mid + tri * 0.0018 * SR * depth), moved(x, mid - tri * 0.0018 * SR * depth)
    return (x + wet * np.stack([a[:, 0], b[:, 1]], 1)) / (1 + wet * .5)


def wow(x, cents=5.0, rate=0.5):
    """Tape that does not run quite straight."""
    n = len(x)
    turns = max(1, round(rate * n / SR))
    depth = (2 ** (cents / 1200) - 1) * n / (2 * np.pi * turns)
    return moved(x, depth * (1 + np.sin(2 * np.pi * turns * np.arange(n) / n)))


def gated(seconds, rng, bright=7000.0):
    """Reverb that is cut off while it is still loud: the snare of 1984."""
    n = frames(seconds)
    e = (1 - 0.45 * np.arange(n) / n) * np.minimum(1, (n - np.arange(n)) / frames(.018)) * np.minimum(1, np.arange(n) / 90)
    x = high(low(noise(n, rng), bright), 220) * e[:, None]
    return x / np.sqrt((x ** 2).sum(0).mean())


def warm(x, amount=1.3):
    """Even and odd harmonics, no harsh edge. Has no memory, so a loop stays a loop."""
    return (np.tanh(x * amount + 0.12) - np.tanh(0.12)) / amount


def crushed(x, hold, bits):
    n = len(x)
    q = 2 ** bits
    return np.round(x[(np.arange(n) // hold) * hold] * q) / q
