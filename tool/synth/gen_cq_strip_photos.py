"""Synthetic phone photos of the website's CQ bubble strip + ground truth.

usage: python3 -I gen_cq_strip_photos.py layout.json font.ttf mnist_dir outdir [N] [seed]

layout.json: {"full": buildCqStripLayout(...), "scan": cqStripScanLayout(...)}
as the website's src/lib/omr/cq-strip-layout.ts makes them (a copy for 6 roll
digits is in test/fixtures/cq_strip_layout_6.json).
font.ttf: a Bengali font for the grey digits inside the bubbles.
mnist_dir: t10k-images-idx3-ubyte.gz + t10k-labels-idx1-ubyte.gz (digits
written in the small boxes next to each row; the app does not read them).

Each photo: the strip printed as the website prints it (black corners, code
cells and bubble rings, light grey digits in the bubbles, pink frames), each
roll and marks row filled with a pen in one bubble, the way students and
teachers fill them (most of the bubble, sometimes over its ring). A quarter of
the photos also get one thing that has to be looked at: a light or half fill,
two filled bubbles in a row, a tick in a second bubble, or a row left empty.
5% of strips have the roll printed solid (strips printed with names). Then
the same photo treatment as the sticker photos: turn, perspective, uneven
light, a shadow edge, blur, noise and JPEG.

Writes NNN.jpg and NNN.json:
{"roll": [d|null...], "marks": [d|null x3], "half": bool,
 "trouble": {"group": "roll"|"marks"|"half", "row": i, "kind": ...} | null}
Needs numpy and Pillow only.
"""
import gzip
import io
import json
import os
import random
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

layout_path, font_path, mnist_dir, outdir = sys.argv[1:5]
N = int(sys.argv[5]) if len(sys.argv) > 5 else 50
SEED = int(sys.argv[6]) if len(sys.argv) > 6 else 1
L = json.load(open(layout_path))["full"]
W, H = 194, 62
rng = random.Random(SEED)
nrng = np.random.default_rng(SEED)
R = 20  # render px per mm
RADIUS = 1.9

INK = (17, 17, 17)
FRAME = (214, 51, 108)
BUBBLE_TEXT = (196, 196, 196)

with gzip.open(f"{mnist_dir}/t10k-images-idx3-ubyte.gz") as f:
    _, n, r, c = struct.unpack(">IIII", f.read(16))
    MNIST = np.frombuffer(f.read(), np.uint8).reshape(n, r, c)
with gzip.open(f"{mnist_dir}/t10k-labels-idx1-ubyte.gz") as f:
    f.read(8)
    LABELS = np.frombuffer(f.read(), np.uint8)
BY_DIGIT = [np.flatnonzero(LABELS == d) for d in range(10)]


def homog(src, dst):
    a = []
    for (x, y), (u, v) in zip(src, dst):
        a += [[x, y, 1, 0, 0, 0, -u * x, -u * y, -u], [0, 0, 0, x, y, 1, -v * x, -v * y, -v]]
    _, _, vt = np.linalg.svd(np.array(a, float))
    return (vt[-1] / vt[-1, -1]).reshape(3, 3)


def font(size_mm, bold=False):
    return ImageFont.truetype(font_path, max(6, round(size_mm * R * 1.0)))


def printed(solid_roll):
    img = Image.new("RGB", (W * R, H * R), (250, 250, 248))
    d = ImageDraw.Draw(img)
    for m in L["markers"]:
        d.rectangle([m["x"] * R, m["y"] * R, (m["x"] + m["w"]) * R - 1, (m["y"] + m["h"]) * R - 1], fill=INK)
    for c in L["codeCells"]:
        if c["filled"]:
            d.rectangle([c["x"] * R, c["y"] * R, (c["x"] + c["w"]) * R - 1, (c["y"] + c["h"]) * R - 1], fill=INK)
    for f in L["frames"]:
        d.rounded_rectangle([f["x"] * R, f["y"] * R, (f["x"] + f["w"]) * R, (f["y"] + f["h"]) * R],
                            radius=1.5 * R, outline=FRAME, width=round(0.35 * R))
    for (x1, y, x2) in L["lines"]:
        d.line([x1 * R, y * R, x2 * R, y * R], fill=FRAME, width=round(0.2 * R))
    small = font(2.3)
    for g in L["groups"]:
        if g.get("box"):
            b = g["box"]
            d.rounded_rectangle([b["x"] * R, b["y"] * R, (b["x"] + b["w"]) * R, (b["y"] + b["h"]) * R],
                                radius=0.6 * R, outline=FRAME, width=round(0.3 * R))
        for bub in g["bubbles"]:
            cx, cy = bub["center"]["x"] * R, bub["center"]["y"] * R
            rr = RADIUS * R
            solid = g["kind"] == "roll" and solid_roll is not None and solid_roll[g["index"]] == bub["value"]
            d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=INK if solid else None, outline=INK,
                      width=round(0.25 * R))
            if not solid:
                d.text((cx, cy), bub["label"], fill=BUBBLE_TEXT, font=small, anchor="mm")
    for lab in L["labels"]:
        if not lab["text"]:
            continue
        anchor = {"left": "lm", "right": "rm", "center": "mm"}[lab["align"]]
        d.text((lab["anchor"]["x"] * R, lab["anchor"]["y"] * R), lab["text"], fill=INK,
               font=font(lab["sizeMm"]), anchor=anchor)
    return np.asarray(img.convert("L"), float)


def fill_mask(cx, cy, cover, over):
    """A pen fill of one bubble: scribbled strokes covering about `cover` of it."""
    m = Image.new("L", (W * R, H * R), 0)
    d = ImageDraw.Draw(m)
    rr = RADIUS * R * (1 + over)
    width = rng.randint(round(0.35 * R), round(0.7 * R))
    # back-and-forth strokes across the bubble, stopping when enough is covered
    rows = int(cover * 9) + 1
    ang = rng.uniform(-0.4, 0.4)
    top = -rr + rng.uniform(0, 0.15) * rr
    for k in range(rows):
        t = top + k * (2 * rr) / 9
        half = np.sqrt(max(rr * rr - t * t, 0)) * rng.uniform(0.85, 1.05)
        x1, x2 = -half, half
        p1 = (cx + x1 * np.cos(ang) - t * np.sin(ang), cy + x1 * np.sin(ang) + t * np.cos(ang))
        p2 = (cx + x2 * np.cos(ang) - t * np.sin(ang), cy + x2 * np.sin(ang) + t * np.cos(ang))
        d.line([p1, p2], fill=255, width=width)
    if cover > 0.9:
        d.ellipse([cx - rr * 0.92, cy - rr * 0.92, cx + rr * 0.92, cy + rr * 0.92], fill=255)
    return np.asarray(m, float) / 255


def tick_mask(cx, cy):
    m = Image.new("L", (W * R, H * R), 0)
    d = ImageDraw.Draw(m)
    s = RADIUS * R
    d.line([(cx - 0.6 * s, cy), (cx - 0.1 * s, cy + 0.5 * s), (cx + 0.7 * s, cy - 0.6 * s)], fill=255,
           width=round(0.35 * R))
    return np.asarray(m, float) / 255


def digit_ink(box, digit):
    """A handwritten digit in a row's small box (what the student also writes)."""
    ink = np.zeros((H * R, W * R))
    g = Image.fromarray(MNIST[rng.choice(BY_DIGIT[digit])])
    g = g.crop(g.getbbox())
    sc = rng.uniform(3.0, 4.0) * R / g.height
    g = g.resize((max(1, round(g.width * sc)), max(1, round(g.height * sc))), Image.BILINEAR)
    a = np.asarray(g, float) / 255
    cx = (box["x"] + box["w"] / 2 + rng.uniform(-0.6, 0.6)) * R
    cy = (box["y"] + box["h"] / 2 + rng.uniform(-0.4, 0.4)) * R
    x0, y0 = round(cx - a.shape[1] / 2), round(cy - a.shape[0] / 2)
    ink[y0:y0 + a.shape[0], x0:x0 + a.shape[1]] = a
    return ink


def strip(truth):
    base = printed(truth.get("solid"))
    ink = np.zeros_like(base)
    light = np.zeros_like(base)  # a light fill (pencil-like) gets its own darkness
    groups = {(g["kind"], g["index"]): g for g in L["groups"]}
    trouble = truth["trouble"]

    def centre(kind, i, v):
        b = groups[(kind, i)]["bubbles"][v]["center"]
        return b["x"] * R + rng.uniform(-0.25, 0.25) * R, b["y"] * R + rng.uniform(-0.25, 0.25) * R

    def good(kind, i, v):
        nonlocal ink
        cx, cy = centre(kind, i, v)
        ink = np.maximum(ink, fill_mask(cx, cy, rng.uniform(0.8, 1.0), rng.uniform(-0.1, 0.25)))

    rows = [("roll", i, v) for i, v in enumerate(truth["roll"])] + [("marks", i, v) for i, v in enumerate(truth["marks"])]
    for kind, i, v in rows:
        g = groups[(kind, i)]
        if v is None:
            continue
        if kind == "roll" and truth.get("solid"):
            continue  # printed solid
        t = trouble if trouble and trouble["group"] == kind and trouble["row"] == i else None
        if t and t["kind"] == "light":
            cx, cy = centre(kind, i, v)
            light = np.maximum(light, fill_mask(cx, cy, rng.uniform(0.7, 1.0), 0))
        elif t and t["kind"] == "half_fill":
            cx, cy = centre(kind, i, v)
            ink = np.maximum(ink, fill_mask(cx, cy, rng.uniform(0.3, 0.45), 0))
        else:
            good(kind, i, v)
            if t and t["kind"] == "double":
                good(kind, i, t["other"])
            elif t and t["kind"] == "tick":
                cx, cy = centre(kind, i, t["other"])
                ink = np.maximum(ink, tick_mask(cx, cy))
        if g.get("box") and rng.random() < 0.8:
            ink = np.maximum(ink, digit_ink(g["box"], v))
    if truth["half"]:
        good("half", 0, 0)
    # a name scribbled on the name line
    nx, ny = L["nameAnchor"]["x"], L["nameAnchor"]["y"]
    for k in range(rng.randint(3, 8)):
        x = (nx + 2 + k * 6 + rng.uniform(0, 2)) * R
        d = ImageDraw.Draw(m := Image.new("L", (W * R, H * R), 0))
        d.arc([x, (ny - 1.5) * R, x + 5 * R, (ny + 1) * R], rng.uniform(0, 180), rng.uniform(200, 360), fill=255,
              width=round(0.3 * R))
        ink = np.maximum(ink, np.asarray(m, float) / 255)
    pen = rng.uniform(30, 110)
    out = base * (1 - ink) + np.minimum(base, pen) * ink
    lp = rng.uniform(150, 185)
    return out * (1 - light) + np.minimum(out, lp) * light


def photo(sticker):
    pw, ph = 2000, 1500
    ppm = rng.uniform(0.6, 0.92) * pw / W
    ang = np.radians(rng.uniform(-10, 10))
    if rng.random() < 0.15:
        ang += np.pi  # upside down
    cx, cy = pw / 2 + rng.uniform(-80, 80), ph / 2 + rng.uniform(-100, 100)
    corners = [(0, 0), (W, 0), (W, H), (0, H)]
    pts = []
    for (x, y) in corners:
        dx, dy = (x - W / 2) * ppm, (y - H / 2) * ppm
        dx *= 1 + rng.uniform(-0.05, 0.05)
        dy *= 1 + rng.uniform(-0.05, 0.05)
        pts.append((cx + dx * np.cos(ang) - dy * np.sin(ang) + rng.uniform(-15, 15),
                    cy + dx * np.sin(ang) + dy * np.cos(ang) + rng.uniform(-15, 15)))
    hm = homog(corners, pts)
    mp = np.diag([R, R, 1]) @ np.linalg.inv(hm)
    mp = tuple((mp / mp[2, 2]).reshape(-1)[:8])
    src = Image.fromarray(np.clip(sticker, 0, 255).astype(np.uint8))
    bg = Image.new("L", (pw, ph), rng.randint(170, 235))
    bg.paste(src.transform((pw, ph), Image.PERSPECTIVE, mp, Image.BILINEAR, fillcolor=0), (0, 0),
             Image.new("L", src.size, 255).transform((pw, ph), Image.PERSPECTIVE, mp, Image.BILINEAR, fillcolor=0))
    a = np.asarray(bg, float)
    yy, xx = np.mgrid[0:ph, 0:pw]
    g = 1 - rng.uniform(0, 0.35) * (xx / pw if rng.random() < 0.5 else yy / ph)
    if rng.random() < 0.3:
        g *= 1 - 0.3 * (xx > rng.uniform(0.3, 0.8) * pw)  # sharp shadow edge
    a = a * g * rng.uniform(0.75, 1.0)
    im = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(rng.uniform(0.2, 1.3)))
    a = np.asarray(im, float) + nrng.normal(0, rng.uniform(2, 6), (ph, pw))
    buf = io.BytesIO()
    Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).save(buf, "JPEG", quality=rng.randint(70, 92))
    return buf.getvalue()


nroll = sum(1 for g in L["groups"] if g["kind"] == "roll")
os.makedirs(outdir, exist_ok=True)
for k in range(N):
    roll = [rng.randrange(10) for _ in range(nroll)]
    marks_value = rng.choice([rng.randrange(0, 20), rng.randrange(0, 100), rng.randrange(0, 100), rng.randrange(0, 160)])
    marks = [marks_value // 100, marks_value // 10 % 10, marks_value % 10]
    # the teacher often leaves leading places empty ("৭" only in units)
    if marks[0] == 0 and rng.random() < 0.7:
        marks[0] = None
        if marks[1] == 0 and rng.random() < 0.7:
            marks[1] = None
    truth = {"roll": roll, "marks": marks, "half": rng.random() < 0.3, "trouble": None, "solid": None}
    if rng.random() < 0.05:
        truth["solid"] = roll
    if rng.random() < 0.25:
        kind = rng.choice(["light", "half_fill", "double", "tick", "empty"])
        group = "roll" if rng.random() < 0.6 else "marks"
        rows = truth[group]
        row = rng.choice([i for i, v in enumerate(rows) if v is not None])
        other = rng.choice([d for d in range(10) if d != rows[row]])
        if group == "roll" and truth["solid"]:
            kind = "none"
        if kind == "empty":
            if group == "roll":
                rows[row] = None
            else:
                kind = "none"
        if kind != "none":
            truth["trouble"] = {"group": group, "row": row, "kind": kind, "other": other}
    jpg = photo(strip(truth))
    name = f"{outdir}/{k:03d}"
    open(f"{name}.jpg", "wb").write(jpg)
    json.dump({kk: v for kk, v in truth.items()}, open(f"{name}.json", "w"))
print(f"wrote {N} photos to {outdir}")
