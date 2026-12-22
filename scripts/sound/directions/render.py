#!/usr/bin/env python3
"""python3 render.py OUT_DIR [name...]   renders OUT_DIR/<direction>/{music,sfx}/*.wav"""
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import soundfile as sf

import effects
import tracks
from analog import *
from pack import MARGIN


def music(job):
    out, kit, layer = job
    name = f"{kit}_{layer}"
    x = getattr(tracks, name)(np.random.default_rng(zlib.crc32(name.encode()))).x
    x = x - x.mean(0)
    x = warm(x / np.percentile(np.abs(x), 99.8), 1.0)          # just touching the tape
    if layer in ("bass", "arp", "hype", "beat"):         # air, for the speaker of a phone
        x = x + {"bass": .8, "beat": .5}.get(layer, .9) * circular(x, lambda y: high(y, 2600))
    x -= x.mean(0)
    x = x * 10 ** ((tracks.LEVELS[kit][layer] - rms_db(x)) / 20)
    assert np.isfinite(x).all() and len(x) == tracks.BARS.get(layer, 16) * 16 * tracks.STEPS[kit]
    sf.write(out / kit / "music" / f"{layer}.wav", np.concatenate([x[-MARGIN:], x, x[:MARGIN]]), SR, subtype="PCM_24")
    return f"{name:20} peak {np.abs(x).max():.2f}"


def run(job):
    return effects.render(job) if len(job) == 5 else music(job)


if __name__ == "__main__":
    out, wanted = Path(sys.argv[1]), sys.argv[2:]
    jobs = []
    for kit in tracks.STEPS:
        for part in ("music", "sfx"):
            (out / kit / part).mkdir(parents=True, exist_ok=True)
        jobs += [(out, kit, layer) for layer in tracks.LAYERS] + effects.jobs(out, kit)
    if wanted:
        jobs = [j for j in jobs if any(w in f"{j[1]}_{j[2]}" for w in wanted)]
    with ProcessPoolExecutor(4) as pool:
        for line in pool.map(run, jobs):
            if line:
                print(line, flush=True)
