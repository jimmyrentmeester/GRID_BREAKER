#!/usr/bin/env python3
"""Cuts the App Store preview from a filmed run (capture.sh with GB_FILM) and puts the game's own sound under it.

  python3 scripts/screenshots/preview.py <iphone|ipad> <film.mp4> <output.mp4>

A simulator films without sound and stalls at busy moments. A stall shows the same frame several times while
the game hardly moves on, so the repeats go out. The film has to be 30 fps, 886 x 1920 or 1200 x 1600.
Needs ffmpeg and numpy. The times below belong to the takes of 2026-12-23: watch a new take and write them again.
"""
import subprocess, sys
from pathlib import Path
import numpy as np

APP = Path(__file__).resolve().parents[2] / 'App/GRID_BREAKER'
FPS, RATE, SAME = 30, 48000, 0.15
KIND, FILM, OUT = sys.argv[1:4]
# keep: parts of the film. lines: a line is let go, with how many daemons. draft and dive: the exploit choice.
TAKES = {
    'iphone': dict(size=(886, 1920), keep=[(2.95, 14.2), (15.2, 26.6)], fever=20.37, breach=[11.43, 25.47], draft=13.0, dive=15.95,
                   lines=[(3.80, 1), (6.45, 6), (8.10, 2), (10.40, 6), (20.35, 5), (22.15, 5), (24.40, 6)]),
    'ipad': dict(size=(1200, 1600), keep=[(0.0, 12.2), (13.2, 26.6)], fever=6.43, breach=[9.23, 25.47], draft=10.9, dive=13.8,
                 lines=[(3.17, 4), (6.40, 5), (8.10, 6), (16.40, 8), (19.00, 6), (21.87, 6), (24.43, 6)]),
}


def read(path):
    """A sound file as stereo floats."""
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', str(path), '-ac', '2', '-ar', str(RATE), '-f', 'f32le', '-'],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.float32).reshape(-1, 2)


def kept_frames(take):
    """Indices of the frames that stay: inside the parts, and at most two of the same in a row."""
    w, h = take['size'][0] // 4, take['size'][1] // 4
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', FILM, '-vf', f'scale={w}:{h},format=gray', '-f', 'rawvideo', '-'],
                         capture_output=True, check=True).stdout
    small = np.frombuffer(raw, np.uint8).reshape(-1, h, w).astype(np.int16)
    keep, same = [], 0
    for i in range(len(small)):
        same = same + 1 if i and np.abs(small[i] - small[i - 1]).mean() < SAME else 0
        if same < 2 and any(a <= i / FPS < b for a, b in take['keep']):
            keep.append(i)
    return keep


def soundtrack(take, keep):
    length = int(len(keep) / FPS * RATE)
    at = lambda t: int(np.searchsorted(keep, t * FPS) / FPS * RATE)     # film time to a sample of the cut
    mix = np.zeros((length + RATE * 4, 2), np.float32)

    def play(name, t, gain, late=0.0):
        s, i = read(APP / f'Sounds/{name}.flac'), at(t) + int(late * RATE)
        s = s[:max(0, len(mix) - i)]
        mix[i:i + len(s)] += s * gain

    # Music as the game mixes it: the drums leave during the exploit choice, and the Warden has his own track.
    turn, calm = at(take['dive']), at(take['draft'])
    ramp = lambda points: np.interp(np.arange(length), *zip(*points)).astype(np.float32)[:, None]
    beat = 60 / 108 * RATE
    for sector, on in (('kernel', ramp([(calm, 1), (turn, 1), (turn + 1, 0)])), ('warden', ramp([(turn, 0), (turn + 1, 1)]))):
        for layer, level in dict(atmos=.7, bass=1, beat=1, tops=1, arp=1, hype=.8).items():
            loop = read(APP / f'Music/{sector}_{layer}.mp3')
            bars = 8 if layer in ('beat', 'tops') else 16
            loop = loop[:int(bars * 4 * beat)]
            part = np.resize(loop, (length, 2))
            drums = ramp([(calm - 1, 1), (calm + RATE // 3, 0), (turn - 1, 0), (turn, 1)]) if layer in ('beat', 'hype') else 1
            mix[:length] += part * on * drums * level * .55

    for t, size in take['lines']:
        for n in range(size):
            play(f'pop_{n:02d}', t, .5, n * .065)
        play(f'core_hit_0{size % 3}', t, .6, size * .065 + .05)
    play('fever', take['fever'], .8, .1)
    for t in take['breach']:
        play('core_breach', t, .9)
    play('draft', take['draft'], .6); play('install', take['dive'], .6, -.35); play('dive', take['dive'], .7); play('warden', take['dive'], .6, .5)
    mix = mix[:length]
    mix *= ramp([(0, 0), (RATE // 20, 1), (length - RATE, 1), (length - 1, 0)])
    return np.tanh(mix * .8)


take = TAKES[KIND]
w, h = take['size']
keep = kept_frames(take)
seconds = len(keep) / FPS
assert 15 <= seconds <= 30, f'Apple takes 15 to 30 seconds, this is {seconds:.1f}'
wav = Path(OUT).with_suffix('.f32')
wav.write_bytes(soundtrack(take, keep).astype('<f4').tobytes())
reader = subprocess.Popen(['ffmpeg', '-v', 'error', '-i', FILM, '-f', 'rawvideo', '-pix_fmt', 'yuv420p', '-'], stdout=subprocess.PIPE)
writer = subprocess.Popen(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'yuv420p', '-s', f'{w}x{h}', '-r', str(FPS), '-i', '-',
                           '-f', 'f32le', '-ar', str(RATE), '-ac', '2', '-i', str(wav), '-c:v', 'libx264', '-profile:v', 'high', '-level', '4.0',
                           '-b:v', '11M', '-maxrate', '12M', '-bufsize', '12M', '-pix_fmt', 'yuv420p', '-af', 'loudnorm=I=-16:TP=-1.5:LRA=11',
                           '-c:a', 'aac', '-b:a', '256k', '-ar', str(RATE), '-movflags', '+faststart', '-shortest', OUT], stdin=subprocess.PIPE)
wanted, size, i = set(keep), w * h * 3 // 2, 0
while len(frame := reader.stdout.read(size)) == size:
    if i in wanted:
        writer.stdin.write(frame)
    i += 1
writer.stdin.close()
if reader.wait() or writer.wait():
    sys.exit('ffmpeg failed')
wav.unlink()
print(f'{OUT}: {seconds:.1f} s, {i - len(keep)} of {i} frames left out')
