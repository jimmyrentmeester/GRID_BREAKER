#!/usr/bin/env python3
"""GRID_BREAKER app icon generator: a core crystal, split by the line you draw.

    python3 scripts/makeicon.py            writes every icon in the asset catalog
    python3 scripts/makeicon.py --out DIR  writes them to DIR instead

Needs numpy and Pillow. Ray traced with the same ideas as BreachShaders.metal
(paired planes, glowing edges, a hot heart), but at rest and at one size: 1024 px.
Output is opaque RGB, because the App Store refuses an alpha channel.
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image

SIZE = 1024
SAMPLES = 2                       # per axis
CATALOG = Path(__file__).resolve().parent.parent / "App/GRID_BREAKER/Assets.xcassets"

STYLES = {
    "classic": dict(crystal=(0.10, 0.80, 1.00), deep=(0.10, 0.16, 0.95), beam=(1.00, 0.10, 0.62),
                    top=(0.050, 0.040, 0.150), bottom=(0.008, 0.008, 0.030)),
    "gold": dict(crystal=(1.00, 0.66, 0.14), deep=(0.62, 0.20, 0.02), beam=(1.00, 0.52, 0.10),
                 top=(0.120, 0.075, 0.018), bottom=(0.020, 0.012, 0.004)),
    "red": dict(crystal=(1.00, 0.12, 0.16), deep=(0.50, 0.01, 0.10), beam=(1.00, 0.78, 0.55),
                top=(0.130, 0.020, 0.035), bottom=(0.022, 0.005, 0.008)),
}


def unit(v):
    v = np.asarray(v, np.float32)
    return v / np.linalg.norm(v)


def rotation(x, y, z):
    cx, sx, cy, sy, cz, sz = np.cos(x), np.sin(x), np.cos(y), np.sin(y), np.cos(z), np.sin(z)
    rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    rz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return (rz @ ry @ rx).astype(np.float32)


# Screen space: x right, y up, z towards the viewer.
CUT = unit((-0.62, 0.76, 0.20))   # normal of the cut; the line runs lower left to upper right
ALONG = unit((0.76, 0.62, 0.0))   # the cut as seen on screen
CUT_SIDE = unit(np.cross(CUT, ALONG))
GAP = 0.125                       # how far each half has moved


def gem_planes():
    """An elongated octahedron, turned so that its facets catch the light differently."""
    signs = [(a, b, c) for a in (-1, 1) for b in (-1, 1) for c in (-1, 1)]
    turn = rotation(0.36, 0.42, 0.02)
    planes = []
    for s in signs:
        n = np.array(s, np.float32) / np.array((0.90, 1.16, 0.90), np.float32)
        length = np.linalg.norm(n)
        planes.append((turn @ (n / length), 1 / length))
    return planes


def trace(planes, origin, ray):
    """Entry and exit of parallel or bent rays through a convex solid."""
    near = np.full(origin.shape[:-1], -1e3, np.float32)
    far = np.full_like(near, 1e3)
    face = np.zeros(near.shape, np.int8)
    for i, (n, h) in enumerate(planes):
        d = ray @ n
        q = h - origin @ n
        d = np.where(np.abs(d) < 1e-6, 1e-6, d)
        t = q / d
        entering = (d < 0) & (t > near)
        near = np.where(entering, t, near)
        face = np.where(entering, i, face)
        far = np.where(d > 0, np.minimum(far, t), far)
    return near, far, face


def edge(planes, p):
    """Distance from a surface point to the nearest other face."""
    d = np.stack([h - p @ n for n, h in planes])
    return np.partition(d, 1, axis=0)[1]


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def blur(image, radius):
    """Gaussian blur of a square plane through the frequency domain, padded so that light
    leaving one side does not come back in at the other."""
    pad = radius * 4
    wide = np.pad(image, pad, mode="edge")
    f = np.fft.fftfreq(wide.shape[0])
    g = np.exp(-2 * (np.pi * radius * f) ** 2)
    soft = np.fft.irfft2(np.fft.rfft2(wide) * g[:, None] * g[None, :wide.shape[1] // 2 + 1], wide.shape)
    return soft[pad:-pad, pad:-pad]


def tint(c, amount):
    return np.asarray(c, np.float32) * amount[..., None]


def half(side, origin, ray, style):
    """One half of the crystal: colour and coverage per ray."""
    shift = CUT * GAP * side
    planes = gem_planes() + [(-CUT * side, 0.0)]
    o = origin - shift
    near, far, face = trace(planes, o, ray)
    hit = far > near
    normals = np.stack([n for n, _ in planes]).astype(np.float32)
    N = normals[face]
    p = o + ray * near[..., None]

    # Bend the ray on the way in, so that the back edges sit where glass would put them.
    bent = ray - N * 0.32 * (1 + (ray * N).sum(-1, keepdims=True))
    bent /= np.linalg.norm(bent, axis=-1, keepdims=True)
    _, out, _ = trace(planes, p - bent * 1e-3, bent)
    b = p + bent * np.clip(out, 0, 4)[..., None]

    c, deep, beam = style["crystal"], style["deep"], style["beam"]
    key = np.clip(N @ unit((-0.55, 0.75, 0.62)), 0, 1)
    rim = np.clip(1 - np.abs(N[..., 2]), 0, 1) ** 2
    front = edge(planes, p)
    line = smooth(0.034, 0.012, front)
    back = smooth(0.030, 0.004, edge(planes, b))
    is_cut = face == len(planes) - 1
    # Light of the line, falling off through the glass on either side of the cut.
    heat = np.exp(-np.abs(p @ CUT) * 6.5) + 0.45 * np.exp(-np.abs(b @ CUT) * 5.0)

    rgb = tint(deep, 0.16 + 0.34 * (1 - key))
    rgb += tint(c, 0.03 + 1.05 * key ** 3 + 0.22 * rim)
    rgb += tint(beam, 0.85 * heat)
    rgb += tint(c, 0.38 * back)
    rgb += tint(c, 1.25 * line) + tint((1, 1, 1), 0.60 * smooth(0.020, 0.004, front))
    hot = tint(beam, 0.75 + 1.1 * np.exp(-np.abs(p @ CUT_SIDE) * 3)) + 0.10
    rgb = np.where(is_cut[..., None], hot, rgb)
    return rgb * hit[..., None], hit


def background(x, y, style):
    """A square tunnel that runs away behind the crystal."""
    r = np.hypot(x, y)
    top, bottom = (np.asarray(style[k], np.float32) for k in ("top", "bottom"))
    rgb = bottom + (top - bottom) * np.exp(-r * r * 1.1)[..., None]
    m = np.maximum(np.abs(x), np.abs(y)) + 1e-4
    depth = 1 / m
    ring = np.abs((depth * 1.55 + 0.30) % 1 - 0.5) / (1.55 * depth * depth) # in screen units
    fade = smooth(0.30, 1.0, m)
    rail = np.minimum(np.abs(np.abs(x / m) - 1 / 3), np.abs(np.abs(y / m) - 1 / 3)) * m
    diagonal = np.abs(np.abs(x) - np.abs(y)) * 0.7
    lines = smooth(0.010, 0.002, ring) + 0.55 * smooth(0.008, 0.002, np.minimum(rail, diagonal))
    return rgb + tint(style["crystal"], lines * fade * 0.17)


def render(style, dark=False):
    n = SIZE * SAMPLES
    axis = ((np.arange(n) + 0.5) / n * 2 - 1).astype(np.float32)
    x, y = np.meshgrid(axis, -axis)
    zoom = 1.40
    origin = np.stack([x * zoom, y * zoom, np.full_like(x, 3)], -1)
    ray = np.stack([x * 0.10, y * 0.10, np.full_like(x, -1)], -1)
    origin[..., :2] -= ray[..., :2] * 3
    ray /= np.linalg.norm(ray, axis=-1, keepdims=True)

    rgb = np.zeros((n, n, 3), np.float32) if dark else background(x, y, style)

    across = (x * -ALONG[1] + y * ALONG[0]) # distance to the line on screen
    along = x * ALONG[0] + y * ALONG[1]
    taper = np.clip(1 - np.abs(along) / 1.50, 0, 1) ** 0.6
    glow = np.exp(-np.abs(across) / 0.050) * 0.55 + np.exp(-np.abs(across) / 0.18) * 0.16
    rgb += tint(style["beam"], glow * taper)

    for side in (-1, 1):
        colour, hit = half(side, origin, ray, style)
        rgb = np.where(hit[..., None], colour, rgb)

    core = smooth(0.030 * 1.0, 0.012, np.abs(across) / np.maximum(taper, 0.05))
    halo = np.exp(-(across / 0.040) ** 2)
    rgb += tint(style["beam"], halo * taper * 1.1)
    rgb = rgb * (1 - core[..., None]) + core[..., None] * 2.2

    rgb = rgb.reshape(SIZE, SAMPLES, SIZE, SAMPLES, 3).mean((1, 3))
    bright = np.clip(rgb - 0.62, 0, 3)
    for radius, amount in ((6, 0.26), (20, 0.20), (60, 0.20)):
        rgb += amount * np.stack([blur(bright[..., i], radius) for i in range(3)], -1)
    rgb = 1 - np.exp(-1.25 * rgb)     # soft shoulder: hot parts go white, not flat
    return np.clip(rgb, 0, 1) ** (1 / 1.12)


def save(rgb, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    noise = np.random.default_rng(7).uniform(-0.5, 0.5, rgb.shape)      # no banding in the dark parts
    Image.fromarray(np.clip(rgb * 255 + noise + 0.5, 0, 255).astype(np.uint8), "RGB").save(path)
    print("wrote", path)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, default=CATALOG)
    out = parser.parse_args().out
    for name, style in (("AppIcon", "classic"), ("AppIconMonolith", "gold"), ("AppIconWanted", "red")):
        folder = out / f"{name}.appiconset"
        save(render(STYLES[style]), folder / "icon1024.png")
        # The shop cannot read an app icon back out of the catalog, so it gets a small copy.
        preview = out / f"{name}Preview.imageset/preview.png"
        preview.parent.mkdir(parents=True, exist_ok=True)
        Image.open(folder / "icon1024.png").resize((132, 132), Image.LANCZOS).save(preview)
        dark = render(STYLES[style], dark=True)
        save(dark, folder / "icon1024-dark.png")
        # iOS colours the tinted version itself, from the brightness alone.
        grey = dark @ np.array((0.30, 0.55, 0.15), np.float32)
        save(np.repeat(grey[..., None], 3, -1), folder / "icon1024-tinted.png")


if __name__ == "__main__":
    main()
