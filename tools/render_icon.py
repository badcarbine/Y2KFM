#!/usr/bin/env python3
"""Renders Y2KFM's app icon: a chrome and glass hourglass whose sand is a
colour-wheel gradient, half in each bulb, with grains falling through the neck.

A small ray marcher in numpy (signed distance fields, soft shadows, ambient
occlusion, Fresnel glass). Writes icon_1024.png and Y2KFM.icns.

    python3 tools/render_icon.py [output-folder]

Needs numpy and Pillow. Takes a few minutes on four cores.
"""
import os
import struct
import sys
from multiprocessing import Pool

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SIZE = int(os.environ.get("ICON_SIZE", 1024))   # final icon
SS = int(os.environ.get("ICON_SS", 2))           # supersampling per axis
N = SIZE * SS

# ---------------------------------------------------------------- the shapes

NECK_H = 1.05        # each bulb spans 0..NECK_H in |y|
CAP_Y = 1.17
GLASS_T = 0.014


def bulb_r(y):
    """Inner radius of the glass at height y (a surface of revolution)."""
    u = np.clip(np.abs(y) / NECK_H, 0.0, 1.0)
    return 0.065 + 0.56 * np.sin(np.pi * u * 0.82) ** 1.6


def bulb_dr(y):
    e = 1e-3
    return (bulb_r(y + e) - bulb_r(y - e)) / (2 * e)


def length2(x, z):
    return np.sqrt(x * x + z * z)


def sd_bulb(x, y, z, shrink=0.0):
    """Distance to the bulb wall (negative inside), roughly."""
    rho = length2(x, z)
    d = (rho - (bulb_r(y) - shrink)) / np.sqrt(1 + bulb_dr(y) ** 2)
    return np.maximum(d, np.abs(y) - (NECK_H + 0.03))


def sd_glass(x, y, z):
    # the outside of the glass as a solid: a thin shell could be stepped over
    return sd_bulb(x, y, z) - GLASS_T


def top_surface(rho):
    # level sand with a funnel dipping into the neck
    return 0.50 - 0.30 * np.exp(-(rho / 0.16) ** 2)


def bottom_surface(rho):
    # a mound where the stream lands
    return -0.62 + 0.22 * np.exp(-(rho / 0.30) ** 2)


def sd_sand(x, y, z):
    rho = length2(x, z)
    wall = sd_bulb(x, y, z, shrink=GLASS_T + 0.004)
    top = np.maximum.reduce([wall, (y - top_surface(rho)) * 0.6, -y + 0.02])
    bottom = np.maximum.reduce([wall, (y - bottom_surface(rho)) * 0.6, -y - NECK_H - 0.05])
    # the stream through the neck down to the mound
    stream_bot = bottom_surface(0.0) - 0.02
    sy = np.clip(y, stream_bot, 0.05)
    stream = np.sqrt(x * x + (y - sy) ** 2 + z * z) - 0.011
    return np.minimum.reduce([top, bottom, stream])


POSTS = [np.radians(a) for a in (35, 145, 270)]
POST_R = 0.76


def sd_cap(x, y, z, cy):
    # a rounded disc with a smaller step towards the glass
    rho = length2(x, z)
    def disc(r, hh, yc, round_):
        dx = rho - (r - round_)
        dy = np.abs(y - yc) - (hh - round_)
        out = np.sqrt(np.maximum(dx, 0) ** 2 + np.maximum(dy, 0) ** 2)
        return out + np.minimum(np.maximum(dx, dy), 0) - round_
    sgn = np.sign(cy)
    big = disc(0.90, 0.075, cy, 0.035)
    step = disc(0.55, 0.05, cy - sgn * 0.09, 0.02)
    return np.minimum(big, step)


def sd_posts(x, y, z):
    d = np.full_like(x, 1e9)
    for a in POSTS:
        px, pz = POST_R * np.cos(a), POST_R * np.sin(a)
        rho = length2(x - px, z - pz)
        # a turned post: thicker at the ends and in the middle
        prof = 0.042 + 0.012 * np.exp(-((y / 0.08) ** 2)) + 0.015 * np.exp(-(((np.abs(y) - 1.0) / 0.06) ** 2))
        body = np.maximum(rho - prof, np.abs(y) - 1.12)
        d = np.minimum(d, body * 0.8)
    return d


def scene(x, y, z):
    """Distance and material: 1 sand, 2 chrome."""
    s = sd_sand(x, y, z)
    c = np.minimum.reduce([sd_cap(x, y, z, CAP_Y), sd_cap(x, y, z, -CAP_Y), sd_posts(x, y, z)])
    d = np.minimum(s, c)
    mat = np.where(s < c, 1, 2)
    return d, mat


def sd_opaque(x, y, z):
    return scene(x, y, z)[0]


# ---------------------------------------------------------------- the camera

CAM = np.array([0.0, 0.95, 8.9])
TARGET = np.array([0.0, -0.04, 0.0])
FOV = np.radians(23.5)
LIGHT = np.array([-0.55, 0.75, 0.55]); LIGHT /= np.linalg.norm(LIGHT)
FILL = np.array([0.7, 0.2, 0.4]); FILL /= np.linalg.norm(FILL)


def camera_rays(px, py):
    fwd = TARGET - CAM; fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, [0, 1, 0]); right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    t = np.tan(FOV / 2)
    u = (px / N * 2 - 1) * t
    v = (1 - py / N * 2) * t
    d = fwd[None, :] + u[:, None] * right[None, :] + v[:, None] * up[None, :]
    d /= np.linalg.norm(d, axis=1, keepdims=True)
    return d


def march(f, o, d, tmax=13.5, steps=220, eps=4e-4):
    t = np.full(d.shape[0], 6.0, dtype=np.float64)   # the scene starts about here
    hit = np.zeros(d.shape[0], bool)
    alive = np.ones(d.shape[0], bool)
    for _ in range(steps):
        idx = np.nonzero(alive)[0]
        if idx.size == 0:
            break
        p = o + d[idx] * t[idx, None]
        dist = f(p[:, 0], p[:, 1], p[:, 2])
        h = dist < eps * t[idx]
        hit[idx[h]] = True
        t[idx] += np.maximum(dist, 1e-4)
        dead = h | (t[idx] > tmax)
        alive[idx[dead]] = False
    return t, hit


def normal(f, p):
    e = 6e-4
    k = np.array([[1, -1, -1], [-1, -1, 1], [-1, 1, -1], [1, 1, 1]], float)
    n = np.zeros_like(p)
    for kk in k:
        q = p + kk * e
        n += kk[None, :] * f(q[:, 0], q[:, 1], q[:, 2])[:, None]
    return n / np.linalg.norm(n, axis=1, keepdims=True)


def soft_shadow(p, l, k=10.0):
    res = np.ones(p.shape[0])
    t = np.full(p.shape[0], 0.02)
    for _ in range(48):
        q = p + l[None, :] * t[:, None]
        h = sd_opaque(q[:, 0], q[:, 1], q[:, 2])
        res = np.minimum(res, k * h / t)
        t += np.clip(h, 0.01, 0.2)
    return np.clip(res, 0, 1)


def ambient_occlusion(p, n):
    occ = np.zeros(p.shape[0])
    sca = 1.0
    for i in range(5):
        h = 0.01 + 0.06 * i
        q = p + n * h
        occ += (h - sd_opaque(q[:, 0], q[:, 1], q[:, 2])) * sca
        sca *= 0.75
    return np.clip(1 - 2.2 * occ, 0, 1)


def hsv(h, s, v):
    h = (h % 1.0) * 6
    i = np.floor(h).astype(int) % 6
    f = h - np.floor(h)
    p, q, t = v * (1 - s), v * (1 - s * f), v * (1 - s * (1 - f))
    r = np.choose(i, [v, q, p, p, t, v])
    g = np.choose(i, [t, v, v, q, p, p])
    b = np.choose(i, [p, p, t, v, v, q])
    return np.stack([r, g, b], axis=1)


def hash3(p):
    q = np.floor(p * 420).astype(np.int64)
    h = (q[:, 0] * 73856093) ^ (q[:, 1] * 19349663) ^ (q[:, 2] * 83492791)
    return ((h * 2654435761) % 4294967296) / 4294967296.0


def sand_color(p):
    hue = np.arctan2(p[:, 0], p[:, 2]) / (2 * np.pi) + 0.10 * p[:, 1]
    c = hsv(hue, 0.80 * np.ones(len(p)), 0.97 * np.ones(len(p)))
    grain = hash3(p)
    c *= (0.82 + 0.3 * grain)[:, None]
    return c


def environment(d):
    """What chrome and glass reflect: a bright studio with a violet floor."""
    y = d[:, 1]
    sky = np.array([0.92, 0.94, 1.0])
    horizon = np.array([1.0, 1.0, 1.0])
    floor = np.array([0.16, 0.10, 0.32])
    c = np.where(y[:, None] > 0, horizon + (sky - horizon) * np.clip(y, 0, 1)[:, None] ** 0.5,
                 horizon + (floor - horizon) * np.clip(-y * 3, 0, 1)[:, None])
    # two soft-box lights
    for dirv, power in (((-0.6, 0.55, 0.6), 2.4), ((0.75, 0.25, 0.3), 1.2)):
        dv = np.array(dirv); dv /= np.linalg.norm(dv)
        c += power * np.clip((d @ dv - 0.93) / 0.07, 0, 1)[:, None] ** 2
    # a colour-wheel band, echoing the sand
    band = np.exp(-((y - 0.08) / 0.05) ** 2)
    c += 0.25 * band[:, None] * hsv(np.arctan2(d[:, 0], d[:, 2]) / (2 * np.pi), np.full(len(d), 0.7), np.ones(len(d)))
    return c


# ---------------------------------------------------------------- the falling grains

rng = np.random.default_rng(1999)
GRAINS = []
for i in range(46):
    gy = rng.uniform(bottom_surface(0.0) + 0.06, -0.04)
    spread = 0.006 + 0.07 * ((-gy) / 0.5) ** 1.5
    gx, gz = rng.normal(0, spread), rng.normal(0, spread)
    GRAINS.append((gx, gy, gz, rng.uniform(0.0075, 0.013)))


def render_rows(args):
    y0, y1, bg = args
    ys, xs = np.mgrid[y0:y1, 0:N]
    px = xs.ravel() + 0.5
    py = ys.ravel() + 0.5
    d = camera_rays(px, py)
    o = CAM
    color = bg.reshape(-1, 3).astype(np.float64).copy()

    # bound: only rays that can meet the hourglass
    oc = o[None, :] + d * 8.9
    need = (np.abs(oc[:, 0]) < 1.3) & (oc[:, 1] > -1.75) & (oc[:, 1] < 1.75)
    idx = np.nonzero(need)[0]
    if idx.size == 0:
        return color.reshape(y1 - y0, N, 3)
    dd = d[idx]

    t, hit = march(sd_opaque, o, dd)
    depth = np.where(hit, t, np.inf)
    sub = color[idx]

    hi = np.nonzero(hit)[0]
    if hi.size:
        p = o + dd[hi] * t[hi, None]
        n = normal(sd_opaque, p)
        _, mat = scene(p[:, 0], p[:, 1], p[:, 2])
        sh = soft_shadow(p + n * 0.003, LIGHT)
        ao = ambient_occlusion(p, n)
        diff = np.clip(n @ LIGHT, 0, 1) * sh
        fill = np.clip(n @ FILL, 0, 1)
        v = -dd[hi]
        # sand: rough and bright
        sc = sand_color(p)
        lit = sc * (0.30 * ao + 0.95 * diff + 0.22 * fill)[:, None]
        sparkle = (hash3(p * 1.7) > 0.985) * diff * 0.8
        lit += sparkle[:, None]
        # chrome: the environment, reflected, plus a little colour from the sand
        r = dd[hi] - 2 * (dd[hi] * n).sum(1)[:, None] * n
        chrome = environment(r) * 0.82 * (0.55 + 0.45 * ao)[:, None]
        chrome *= (0.65 + 0.35 * sh)[:, None]
        fres = 0.65 + 0.35 * (1 - np.clip((n * v).sum(1), 0, 1)) ** 3
        chrome *= fres[:, None]
        sub[hi] = np.where((mat == 1)[:, None], lit, chrome)

    # the falling grains: little spheres, lit the same way
    for gx, gy, gz, gr in GRAINS:
        oc2 = o - np.array([gx, gy, gz])
        b = dd @ oc2
        c2 = oc2 @ oc2 - gr * gr
        disc = b * b - c2
        m = disc > 0
        if not m.any():
            continue
        tt = -b[m] - np.sqrt(disc[m])
        closer = tt < depth[m]
        if not closer.any():
            continue
        ids = np.nonzero(m)[0][closer]
        tt = tt[closer]
        p = o + dd[ids] * tt[:, None]
        n = (p - np.array([gx, gy, gz])) / gr
        hue = np.arctan2(gx, gz) / (2 * np.pi) + 0.10 * gy
        base = hsv(np.full(len(ids), hue), np.full(len(ids), 0.8), np.full(len(ids), 1.0))
        lum = 0.35 + 0.9 * np.clip(n @ LIGHT, 0, 1) + 0.2 * np.clip(n @ FILL, 0, 1)
        sub[ids] = base * lum[:, None]
        depth[ids] = tt

    if os.environ.get("ICON_NOGLASS"):
        color[idx] = sub
        return color.reshape(y1 - y0, N, 3)
    # the glass: Fresnel reflections and a slight tint over whatever is behind
    tg, gh = march(sd_glass, o, dd, steps=160)
    gi = np.nonzero(gh & (tg < depth + 1e-3))[0]
    if gi.size:
        p = o + dd[gi] * tg[gi, None]
        n = normal(sd_glass, p)
        cosv = np.clip(-(dd[gi] * n).sum(1), 0, 1)
        fres = 0.05 + 0.95 * (1 - cosv) ** 4
        r = dd[gi] - 2 * (dd[gi] * n).sum(1)[:, None] * n
        refl = environment(r)
        behind = sub[gi] * np.array([0.93, 0.96, 1.0]) * (0.80 + 0.20 * cosv)[:, None]
        # the far wall of the bulb reflects a little too
        behind += 0.05
        spec = np.clip(r @ LIGHT, 0, 1) ** 60 * 2.5
        sub[gi] = behind * (1 - fres)[:, None] + refl * fres[:, None] + spec[:, None]

    color[idx] = sub
    return color.reshape(y1 - y0, N, 3)


# ---------------------------------------------------------------- the background

def squircle_mask(size, inset, n=5.0):
    """The macOS icon shape (a superellipse), anti-aliased."""
    s = size * 4
    yy, xx = np.mgrid[0:s, 0:s]
    c = s / 2
    a = (s - 2 * inset * 4) / 2
    v = (np.abs(xx + 0.5 - c) / a) ** n + (np.abs(yy + 0.5 - c) / a) ** n
    m = (v <= 1).astype(np.float32)
    return np.asarray(Image.fromarray((m * 255).astype(np.uint8)).resize((size, size), Image.LANCZOS)) / 255.0


def background(size):
    yy, xx = np.mgrid[0:size, 0:size] / size
    top = np.array([0.30, 0.22, 0.62])
    bottom = np.array([0.07, 0.05, 0.20])
    g = top + (bottom - top) * yy[..., None] ** 0.9
    # a glow behind the glass
    glow = np.exp(-(((xx - 0.5) / 0.30) ** 2 + ((yy - 0.47) / 0.36) ** 2))
    g += 0.18 * glow[..., None] * np.array([0.7, 0.6, 1.0])
    # a soft shadow on the "floor" under the base
    sh = np.exp(-(((xx - 0.5) / 0.30) ** 2 + ((yy - 0.815) / 0.025) ** 2))
    g *= (1 - 0.55 * sh)[..., None]
    return g


def tonemap(c):
    c = np.clip(c, 0, None)
    c = c / (1 + 0.18 * c)                  # gentle roll-off for highlights
    return np.clip(c ** (1 / 1.0) * 1.08, 0, 1)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "."
    os.makedirs(out, exist_ok=True)
    bg = background(N)
    bands = 32
    rows = np.linspace(0, N, bands + 1).astype(int)
    jobs = [(rows[i], rows[i + 1], bg[rows[i]:rows[i + 1]]) for i in range(bands)]
    with Pool(os.cpu_count() or 4) as pool:
        parts = pool.map(render_rows, jobs)
    img = np.concatenate(parts, axis=0)
    img = tonemap(img)
    img = img.reshape(SIZE, SS, SIZE, SS, 3).mean(axis=(1, 3))

    # inside the squircle, with a thin highlight on its rim
    inset = round(100 * SIZE / 1024)         # Apple's grid: 824 x 824 in 1024
    mask = squircle_mask(SIZE, inset)
    inner = squircle_mask(SIZE, inset + 3)
    rim = np.clip(mask - inner, 0, 1)
    yy = np.mgrid[0:SIZE, 0:SIZE][0] / SIZE
    img = img * (1 - rim[..., None] * 0.6) + rim[..., None] * (0.6 * (1 - yy[..., None]) * np.array([0.9, 0.85, 1.0]))
    rgba = np.concatenate([img, mask[..., None]], axis=2)
    icon = Image.fromarray((rgba * 255 + 0.5).astype(np.uint8), "RGBA")

    # the drop shadow Apple's icons sit on
    sh = Image.fromarray((squircle_mask(SIZE, inset) * 255 * 0.45).astype(np.uint8))
    sh = sh.transform(sh.size, Image.AFFINE, (1, 0, 0, 0, 1, -12 * SIZE / 1024)).filter(ImageFilter.GaussianBlur(14 * SIZE / 1024))
    base = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    base.putalpha(sh)
    final = Image.alpha_composite(base, icon)
    final.save(os.path.join(out, "icon_1024.png"))

    # Y2KFM.icns: PNG entries at every size macOS asks for
    entries = [(b"icp4", 16), (b"icp5", 32), (b"icp6", 64), (b"ic07", 128), (b"ic08", 256),
               (b"ic09", 512), (b"ic10", 1024), (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512)]
    chunks = b""
    import io
    for tag, px in entries:
        buf = io.BytesIO()
        final.resize((px, px), Image.LANCZOS).save(buf, "PNG", optimize=True)
        data = buf.getvalue()
        chunks += tag + struct.pack(">I", len(data) + 8) + data
    with open(os.path.join(out, "Y2KFM.icns"), "wb") as f:
        f.write(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)
    print("wrote", os.path.join(out, "icon_1024.png"), "and Y2KFM.icns")


if __name__ == "__main__":
    main()
