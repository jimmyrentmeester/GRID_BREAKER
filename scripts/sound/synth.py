"""A small offline synthesizer for the GRID_BREAKER sound set.

Everything is stereo float arrays shaped (frames, 2). Loops are rendered on a circle:
notes, reverb and echoes that run past the end come back in at the start, so a loop
has no seam and no fade.
"""
import numpy as np
from numba import njit

SR = 44_100
BPM = 108
BEAT = SR * 60 // BPM          # 24 500 frames, exactly
STEP = BEAT // 4               # a sixteenth: 6 125 frames
BAR = BEAT * 4                 # 98 000 frames


def hz(note):
    """MIDI note to frequency. A1 is 33, A4 is 69."""
    return 440.0 * 2 ** ((np.asarray(note, float) - 69) / 12)


def frames(seconds):
    return int(round(seconds * SR))


def clock(n):
    return np.arange(n) / SR


def decay(n, tau):
    return np.exp(-clock(n) / tau)


def adsr(n, a, d, s, r):
    """Attack, decay to level s, release over the last r seconds."""
    t, total = clock(n), n / SR
    e = np.minimum(1, t / max(a, 1e-4)) * (s + (1 - s) * np.exp(-np.maximum(0, t - a) / max(d, 1e-4)))
    return e * np.clip((total - t) / max(r, 1e-4), 0, 1)


def fade(x, a=0.0005, r=0.004):
    """Take the clicks off both ends."""
    n = len(x)
    e = np.minimum(1, np.minimum(np.arange(n) / max(1, a * SR), (n - 1 - np.arange(n)) / max(1, r * SR)))
    return x * (e[:, None] if x.ndim == 2 else e)


# Oscillators -----------------------------------------------------------------

@njit(cache=True)
def _blep(p, dt):
    if p < dt:
        p /= dt
        return p + p - p * p - 1.0
    if p > 1.0 - dt:
        p = (p - 1.0) / dt
        return p * p + p + p + 1.0
    return 0.0


@njit(cache=True)
def _saw(f, phase):
    out = np.empty(len(f))
    p = phase
    for i in range(len(f)):
        dt = f[i] / 44100.0
        out[i] = 2.0 * p - 1.0 - _blep(p, dt)
        p += dt
        if p >= 1.0:
            p -= 1.0
    return out


@njit(cache=True)
def _pulse(f, width, phase):
    out = np.empty(len(f))
    p = phase
    for i in range(len(f)):
        dt = f[i] / 44100.0
        q = p + 1.0 - width
        if q >= 1.0:
            q -= 1.0
        out[i] = (1.0 if p < width else -1.0) + _blep(p, dt) - _blep(q, dt)
        p += dt
        if p >= 1.0:
            p -= 1.0
    return out


def curve(f, n):
    return np.full(n, float(f)) if np.isscalar(f) or np.ndim(f) == 0 else np.asarray(f, float)


def saw(f, n, phase=0.0):
    return _saw(curve(f, n), phase)


def pulse(f, n, width=0.5, phase=0.0):
    return _pulse(curve(f, n), width, phase)


def sine(f, n, phase=0.0, fm=0.0):
    return np.sin(2 * np.pi * (np.cumsum(curve(f, n)) / SR + phase) + fm)


def supersaw(f, n, rng, voices=7, detune=0.012, width=0.9):
    """Detuned saws spread over the stereo field."""
    out = np.zeros((n, 2))
    f = curve(f, n)
    for k in np.linspace(-1, 1, voices):
        v = _saw(f * (1 + detune * k), rng.random())
        side = width * k * (1 if rng.random() > 0.5 else -1)
        out += pan(v, side)
    return out / np.sqrt(voices)


def fm(f, n, ratio, index, phase=0.0):
    """Two-operator FM. `index` may be a curve."""
    f = curve(f, n)
    return sine(f, n, phase, fm=index * sine(f * ratio, n))


def noise(n, rng, stereo=True):
    return rng.standard_normal((n, 2)) * 0.35 if stereo else rng.standard_normal(n) * 0.35


# Filters ---------------------------------------------------------------------

@njit(cache=True)
def _svf(x, cutoff, q, mode):
    """Zero-delay state variable filter: 0 low, 1 band, 2 high."""
    out = np.empty(len(x))
    a = b = 0.0
    k = 1.0 / q
    for i in range(len(x)):
        g = np.tan(np.pi * min(max(cutoff[i], 15.0), 19000.0) / 44100.0)
        h = 1.0 / (1.0 + g * (g + k))
        v3 = x[i] - b
        v1 = h * a + g * h * v3
        v2 = b + g * h * a + g * g * h * v3
        a = 2 * v1 - a
        b = 2 * v2 - b
        out[i] = v2 if mode == 0 else (v1 * k if mode == 1 else x[i] - k * v1 - v2)
    return out


def filt(x, cutoff, q=0.71, mode=0, poles=2):
    c = curve(cutoff, len(x))
    chans = [x] if x.ndim == 1 else [x[:, 0], x[:, 1]]
    out = []
    for ch in chans:
        y = _svf(ch.copy(), c, q, mode)
        if poles == 4:
            y = _svf(y, c, 0.71, mode)
        out.append(y)
    return out[0] if x.ndim == 1 else np.stack(out, 1)


def low(x, c, q=0.71, poles=2):
    return filt(x, c, q, 0, poles)


def band(x, c, q=2.0):
    return filt(x, c, q, 1)


def high(x, c, q=0.71, poles=2):
    return filt(x, c, q, 2, poles)


def drive(x, amount):
    return np.tanh(x * amount) / np.tanh(amount)


def crush(x, hold, bits=6):
    """Sample-and-hold plus fewer bits: broken data."""
    n = len(x)
    idx = (np.arange(n) // hold) * hold
    q = 2 ** bits
    return np.round(x[idx] * q) / q


# Space -----------------------------------------------------------------------

def pan(x, p):
    a = (np.clip(p, -1, 1) + 1) * np.pi / 4
    return np.stack([x * np.cos(a), x * np.sin(a)], 1) * np.sqrt(2)


def stereo(x):
    return x if x.ndim == 2 else np.stack([x, x], 1)


def widen(x, amount):
    m, s = x.mean(1), (x[:, 0] - x[:, 1]) / 2 * amount
    return np.stack([m + s, m - s], 1)


def room(seconds, rng, dark=5000.0, predelay=0.012, lowcut=180.0):
    """Impulse response: decorrelated noise that darkens as it dies."""
    n = frames(seconds)
    x = noise(n, rng) * decay(n, seconds / 5.5)[:, None]
    x = low(x, dark * (0.25 + 0.75 * decay(n, seconds / 4)))
    x = high(x, lowcut)
    x *= np.minimum(1, clock(n) / 0.006)[:, None]
    x /= np.sqrt((x ** 2).sum(0).mean())
    return np.concatenate([np.zeros((frames(predelay), 2)), x])


def echo_ir(delay, feedback, repeats, damp=0.75):
    """Ping-pong echo as an impulse response."""
    n = delay * repeats + 1
    ir = np.zeros((n + 64, 2))
    for k in range(1, repeats + 1):
        ir[delay * k, k % 2] = feedback ** (k - 1)
    return low(ir, 9000 * damp)


def convolve(x, ir, circular=False):
    n = len(x)
    if circular:
        if len(ir) > n:
            wrapped = np.zeros((n, 2))
            for s in range(0, len(ir), n):
                part = ir[s:s + n]
                wrapped[:len(part)] += part
            ir = wrapped
        size = n
    else:
        size = n + len(ir)
    y = np.fft.irfft(np.fft.rfft(x, size, axis=0) * np.fft.rfft(ir, size, axis=0), size, axis=0)
    return y


# Loops -----------------------------------------------------------------------

def swung(step, amount):
    """Every second sixteenth comes late: 0 is straight, 0.33 is a full triplet shuffle."""
    pair, part = step // 2 * 2, step % 2
    return pair + (part * (1 + amount) if part <= 1 else 1 + amount + (part - 1) * (1 - amount))


class Loop:
    """A stretch of bars you can drop sounds onto. The end is joined to the start."""

    def __init__(self, bars, step=STEP, swing=0.0):
        self.bars, self.step, self.swing = bars, step, swing
        self.n = bars * 16 * step
        self.x = np.zeros((self.n, 2))
        self.hits = {}

    def add(self, sound, step, gain=1.0, shift=0):
        """`step` counts sixteenths from the start and may be fractional."""
        sound = stereo(sound) * gain
        at = (int(round(swung(step, self.swing) * self.step)) + shift) % self.n
        for s in range(0, len(sound), self.n):
            part = sound[s:s + self.n]
            head = min(len(part), self.n - at)
            self.x[at:at + head] += part[:head]
            self.x[:len(part) - head] += part[head:]

    def hit(self, sound, step, gain=1.0, strength=None):
        """`add` a drum the core on screen pulses with, and remember when and how hard."""
        self.add(sound, step, gain)
        at = int(round(swung(step, self.swing) * self.step)) % self.n
        self.hits[at] = max(self.hits.get(at, 0), min(1, gain if strength is None else strength))

    def send(self, ir, wet):
        self.x = self.x + wet * convolve(self.x, ir, circular=True)
        return self


def pump(n, depth, every=BEAT, release=0.55):
    """Sidechain shape: everything makes way for the kick."""
    p = (np.arange(n) % every) / every
    return (1 - depth * np.clip(1 - p / release, 0, 1) ** 1.6 * np.minimum(1, p * every / 90))[:, None]


def circular(x, process, pad=SR // 2):
    """Run a filter with memory over a loop without leaving a seam."""
    return process(np.concatenate([x[-pad:], x]))[pad:]


def rms_db(x):
    return 10 * np.log10(np.mean(x ** 2) + 1e-12)
