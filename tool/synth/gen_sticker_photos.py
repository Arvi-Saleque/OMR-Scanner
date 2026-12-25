"""Synthetic phone photos of the handwritten roll/marks sticker + ground truth.

usage: python3 -I gen_sticker_photos.py sticker.json mnist_dir outdir [N] [seed]

sticker.json: dart run tool/dump_sticker_layout.dart [examCode] > sticker.json
mnist_dir: t10k-images-idx3-ubyte.gz + t10k-labels-idx1-ubyte.gz. The test set's
writers are not in the digit model's training data.

Each photo: the sticker (printed boxes light grey, as the app prints them),
3-6 roll digits and 1-3 marks digits from MNIST in a random pen colour and
thickness, placed off-centre and often over the box line; on a page of random
brightness, turned up to 12 degrees, with perspective, uneven light, a sharp
shadow edge in 30% of photos, blur, noise and JPEG. Writes NNN.jpg and
NNN.json ({"roll": [digit|null x6], "marks": [digit|null x3]}).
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
from PIL import Image, ImageDraw, ImageFilter

layout_path, mnist_dir, outdir = sys.argv[1:4]
N = int(sys.argv[4]) if len(sys.argv) > 4 else 50
SEED = int(sys.argv[5]) if len(sys.argv) > 5 else 1
S = json.load(open(layout_path))
rng = random.Random(SEED)
nrng = np.random.default_rng(SEED)
R = 20  # render px per mm

with gzip.open(f"{mnist_dir}/t10k-images-idx3-ubyte.gz") as f:
    _, n, r, c = struct.unpack(">IIII", f.read(16))
    MNIST = np.frombuffer(f.read(), np.uint8).reshape(n, r, c)
with gzip.open(f"{mnist_dir}/t10k-labels-idx1-ubyte.gz") as f:
    f.read(8)
    LABELS = np.frombuffer(f.read(), np.uint8)


def homog(src, dst):
    a = []
    for (x, y), (u, v) in zip(src, dst):
        a += [[x, y, 1, 0, 0, 0, -u * x, -u * y, -u], [0, 0, 0, x, y, 1, -v * x, -v * y, -v]]
    _, _, vt = np.linalg.svd(np.array(a, float))
    return (vt[-1] / vt[-1, -1]).reshape(3, 3)


V2 = S.get("v") == 2
PRINTED = S.get("printedRoll", len(S["roll"]))
ROLL_BOXES = S["roll"][len(S["roll"]) - PRINTED:]


def render(roll, marks, half=False):
    img = Image.new("L", (round(S["w"] * R), round(S["h"] * R)), 245)
    d = ImageDraw.Draw(img)
    for (x, y, w, h) in S["markers"]:
        d.rectangle([x * R, y * R, (x + w) * R - 1, (y + h) * R - 1], fill=15)
    st = S["strip"]
    for i, b in enumerate(st["bits"]):
        if b:
            cx, cy, c = st["x0"] + i * st["pitch"], st["y"], st["cell"] / 2
            d.rectangle([(cx - c) * R, (cy - c) * R, (cx + c) * R - 1, (cy + c) * R - 1], fill=15)
    for (x, y, w, h) in ROLL_BOXES + S["marks"] + ([S["half"]] if V2 else []):
        d.rectangle([x * R, y * R, (x + w) * R, (y + h) * R], outline=S["boxGrey"], width=max(1, round(S["boxLine"] * R)))
    for (x, y, w, h) in S.get("text", []):  # printed labels, roughly
        d.rectangle([x * R, y * R, (x + w) * R, (y + h) * R], fill=150)
    ink = np.zeros((img.height, img.width))

    def put(box, idx):
        x, y, w, h = box
        g = Image.fromarray(MNIST[idx])
        g = g.crop(g.getbbox())
        sc = rng.uniform(0.5, 0.85) * h * R / g.height
        g = g.resize((max(1, round(g.width * sc)), max(1, round(g.height * sc))), Image.BILINEAR)
        t = rng.random()
        if t < 0.35:
            g = g.filter(ImageFilter.MinFilter(5))  # ballpoint
        elif t < 0.55:
            g = g.filter(ImageFilter.MaxFilter(3))  # felt pen
        a = np.asarray(g, float) / 255
        cx = (x + w / 2 + rng.uniform(-1.2, 1.2) * w / 8.4) * R
        cy = (y + h / 2 + rng.uniform(-1.0, 1.0) * h / 10) * R
        x0, y0 = round(cx - a.shape[1] / 2), round(cy - a.shape[0] / 2)
        ys = slice(max(0, y0), min(ink.shape[0], y0 + a.shape[0]))
        xs = slice(max(0, x0), min(ink.shape[1], x0 + a.shape[1]))
        ink[ys, xs] = np.maximum(ink[ys, xs], a[ys.start - y0:ys.stop - y0, xs.start - x0:xs.stop - x0])

    for box, idx in list(zip(S["roll"], roll)) + list(zip(S["marks"], marks)):
        if idx is not None:
            put(box, idx)
    if half:  # a tick (or a cross) in the "½" box, by hand
        x, y, w, h = S["half"]
        t = Image.new("L", (round(w * R), round(h * R)), 0)
        td = ImageDraw.Draw(t)
        lw = max(2, round(rng.uniform(0.3, 0.6) * R))
        j = lambda: rng.uniform(-0.15, 0.15) * w * R
        if rng.random() < 0.7:
            pts = [(0.2 * w * R + j(), 0.55 * h * R + j()), (0.42 * w * R + j(), 0.8 * h * R + j()), (0.85 * w * R + j(), 0.2 * h * R + j())]
            td.line(pts, fill=255, width=lw, joint="curve")
        else:
            td.line([(0.2 * w * R + j(), 0.2 * h * R + j()), (0.8 * w * R + j(), 0.8 * h * R + j())], fill=255, width=lw)
            td.line([(0.8 * w * R + j(), 0.2 * h * R + j()), (0.2 * w * R + j(), 0.8 * h * R + j())], fill=255, width=lw)
        a = np.asarray(t, float) / 255
        x0, y0 = round(x * R), round(y * R)
        ink[y0:y0 + a.shape[0], x0:x0 + a.shape[1]] = np.maximum(ink[y0:y0 + a.shape[0], x0:x0 + a.shape[1]], a)
    pen = rng.uniform(40, 120)  # a blue ballpoint photographs light
    base = np.asarray(img, float)
    return base * (1 - ink) + np.minimum(base, pen) * ink


def photo(sticker):
    pw, ph = 2000, 1500
    ppm = rng.uniform(0.5, 0.9) * pw / S["w"]
    ang = np.radians(rng.uniform(-12, 12))
    cx, cy = pw / 2 + rng.uniform(-120, 120), ph / 2 + rng.uniform(-100, 100)
    corners = [(0, 0), (S["w"], 0), (S["w"], S["h"]), (0, S["h"])]
    pts = []
    for (x, y) in corners:
        dx, dy = (x - S["w"] / 2) * ppm, (y - S["h"] / 2) * ppm
        dx *= 1 + rng.uniform(-0.06, 0.06)
        dy *= 1 + rng.uniform(-0.06, 0.06)
        pts.append((cx + dx * np.cos(ang) - dy * np.sin(ang) + rng.uniform(-18, 18),
                    cy + dx * np.sin(ang) + dy * np.cos(ang) + rng.uniform(-18, 18)))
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


os.makedirs(outdir, exist_ok=True)
NR, NM = len(S["roll"]), len(S["marks"])
for k in range(N):
    half = False
    if V2:
        # the roll fills the printed boxes (the last PRINTED places); marks 1-2 digits, often a ½ tick
        roll = [None] * (NR - PRINTED) + [rng.randrange(len(MNIST)) for _ in range(PRINTED)]
        nm = rng.choice([1, 2, 2, 2])
        marks = [rng.randrange(len(MNIST)) for _ in range(nm)] + [None] * (NM - nm)
        if nm < NM and rng.random() < 0.5:
            marks = marks[nm:] + marks[:nm]
        half = rng.random() < 0.4
    else:
        nroll = rng.choice([3, 4, 4, 5, 6, 6, 6])
        roll = [rng.randrange(len(MNIST)) for _ in range(nroll)] + [None] * (6 - nroll)
        nm = rng.choice([1, 2, 2, 2, 3])
        marks = [rng.randrange(len(MNIST)) for _ in range(nm)] + [None] * (3 - nm)
        if rng.random() < 0.5:
            marks = marks[nm:] + marks[:nm]  # written in the right-hand boxes
    jpg = photo(render(roll, marks, half))
    name = f"{outdir}/{k:03d}"
    open(f"{name}.jpg", "wb").write(jpg)
    label = lambda i: None if i is None else int(LABELS[i])
    truth = {"roll": [label(i) for i in roll], "marks": [label(i) for i in marks]}
    if V2:
        truth["half"] = half
    json.dump(truth, open(f"{name}.json", "w"))
print(f"wrote {N} photos to {outdir}")
