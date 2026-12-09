"""Synthetic phone photos of a marked question paper (Effy Tech website) + ground truth.

usage: python3 -I gen_paper_photos.py page.jpg sets.json set_index exam_code mnist_dir outdir [N]

page.jpg: the printed page (A4, any resolution) as the website made it, code strip included.
sets.json: what the website saved to qs_exam_sets (layout per set).
mnist_dir: t10k-images-idx3-ubyte.gz + t10k-labels-idx1-ubyte.gz, used as handwritten roll digits.
"""
import gzip
import json
import math
import random
import struct
import sys

import cv2
import numpy as np

page_path, sets_path, set_index, exam_code, mnist_dir, outdir = sys.argv[1:7]
set_index, exam_code = int(set_index), int(exam_code)
base = cv2.imread(page_path)
layout = [s for s in json.load(open(sets_path)) if s["set_index"] == set_index][0]["layout"]
PX = base.shape[1] / layout["page"][0]  # px per mm

with gzip.open(f"{mnist_dir}/t10k-images-idx3-ubyte.gz") as f:
    _, n, r, c = struct.unpack(">IIII", f.read(16))
    MNIST = np.frombuffer(f.read(), np.uint8).reshape(n, r, c)
with gzip.open(f"{mnist_dir}/t10k-labels-idx1-ubyte.gz") as f:
    f.read(8)
    LABELS = np.frombuffer(f.read(), np.uint8)


def circle_of(b):
    x, y, w, h = b[:4]
    return (x + w / 2) * PX, (y + h / 2) * PX, min(w, h) / 2 * PX


def mark(img, b, rng, kind, color):
    cx, cy, R = circle_of(b)
    if kind == "full":
        rad = R * rng.uniform(0.72, 0.98)
        off = rng.uniform(-0.12, 0.12, 2) * R
        pts = []
        for k in range(18):
            t = 2 * math.pi * k / 18
            rr = rad * rng.uniform(0.9, 1.05)
            pts.append([cx + off[0] + rr * math.cos(t), cy + off[1] + rr * math.sin(t)])
        cv2.fillPoly(img, [np.array(pts, np.int32)], color, lineType=cv2.LINE_AA)
    elif kind == "tick":  # a light dot
        cv2.circle(img, (int(cx), int(cy)), int(R * 0.5), color, -1, cv2.LINE_AA)
    elif kind == "stray":  # a short accidental stroke
        ang = rng.uniform(0, math.pi)
        ln = R * rng.uniform(0.6, 0.9)
        p1 = (int(cx - ln * math.cos(ang)), int(cy - ln * math.sin(ang)))
        p2 = (int(cx + ln * math.cos(ang)), int(cy + ln * math.sin(ang)))
        cv2.line(img, p1, p2, color, max(2, int(R * 0.3)), cv2.LINE_AA)
    elif kind in ("slash", "tick", "cross"):  # a pen line through the circle: not a fill
        lw = max(2, int(R * 0.22))
        def line(a, b):
            cv2.line(img, (int(cx + a[0] * R), int(cy + a[1] * R)), (int(cx + b[0] * R), int(cy + b[1] * R)), color, lw, cv2.LINE_AA)
        j = rng.uniform(-0.15, 0.15, 4)
        if kind == "slash":
            line((-0.9 + j[0], 0.8 + j[1]), (0.9 + j[2], -0.8 + j[3]))
        elif kind == "tick":
            line((-0.7 + j[0], 0.0 + j[1]), (-0.15, 0.7))
            line((-0.15, 0.7), (0.9 + j[2], -0.9 + j[3]))
        else:
            line((-0.85, -0.85), (0.85, 0.85))
            line((-0.85, 0.85), (0.85, -0.85))
    elif kind == "half":  # half the circle filled
        a0 = rng.uniform(0, 360)
        cv2.ellipse(img, (int(cx), int(cy)), (int(R * 0.9), int(R * 0.9)), a0, 0, 180, color, -1, cv2.LINE_AA)
    elif kind == "smudge":
        cv2.circle(img, (int(cx), int(cy)), int(R * 0.8), (215, 215, 215), -1, cv2.LINE_AA)


def write_digit(img, box, d_img, rng, color):
    x, y, w, h = [v * PX for v in box]
    size = int(h * rng.uniform(0.62, 0.85))
    g = cv2.resize(d_img, (size, size), interpolation=cv2.INTER_LINEAR).astype(np.float32) / 255
    ox = int(x + (w - size) / 2 + rng.uniform(-0.12, 0.12) * w)
    oy = int(y + (h - size) / 2 + rng.uniform(-0.1, 0.1) * h)
    a = np.clip(g * 1.3, 0, 1)[:, :, None]
    region = img[oy:oy + size, ox:ox + size].astype(np.float32)
    img[oy:oy + size, ox:ox + size] = (region * (1 - a) + np.array(color, np.float32) * a).astype(np.uint8)


def make_case(name, seed, rot=0, tilt=0.12, shadow=0.0, curl=0.0, sag=0.0, side=0.0, wrongway=False, pen=(30, 30, 30), scale=1.0, roll_len=3):
    rng = np.random.default_rng(seed)
    img = base.copy()
    truth = {"examCode": exam_code, "setIndex": set_index, "questions": []}
    for q in layout["questions"]:
        b = q["b"]
        r = rng.random()
        a, o = rng.choice(4, 2, replace=False)
        if wrongway:
            # the person's test sheet: ticks, slashes, crosses, half fills, alone or beside a fill
            kind = ["slash", "tick", "cross", "half"][int(rng.integers(4))]
            if r < 0.06:
                truth["questions"].append({"status": "blank"})
            elif r < 0.30:
                mark(img, b[a], rng, kind, pen)
                truth["questions"].append({"status": "wrongway_" + kind})
            elif r < 0.50:
                mark(img, b[a], rng, "full", pen)
                mark(img, b[o], rng, kind if kind != "half" else "slash", pen)
                truth["questions"].append({"status": "fill_plus_" + (kind if kind != "half" else "slash")})
            else:
                mark(img, b[a], rng, "full", pen)
                truth["questions"].append({"status": "ok", "value": int(a)})
            continue
        if r < 0.06:
            truth["questions"].append({"status": "blank"})
        elif r < 0.10:
            mark(img, b[a], rng, "full", pen)
            mark(img, b[o], rng, "full", pen)
            truth["questions"].append({"status": "multiple"})
        elif r < 0.13:
            mark(img, b[a], rng, "tick", pen)
            # a half-size dot: may be flagged, read as the answer, or missed; never another option
            truth["questions"].append({"status": "dot", "value": int(a)})
        elif r < 0.18:
            mark(img, b[a], rng, "full", pen)
            mark(img, b[o], rng, "stray", pen)
            # board rule cancels it, but a short stroke over the printed letter can go unseen
            truth["questions"].append({"status": "stray", "value": int(a)})
        elif r < 0.22:
            mark(img, b[a], rng, "full", pen)
            mark(img, b[o], rng, "smudge", pen)
            truth["questions"].append({"status": "ok", "value": int(a)})
        else:
            mark(img, b[a], rng, "full", pen)
            truth["questions"].append({"status": "ok", "value": int(a)})
    # roll: roll_len digits written from the first box
    digits = []
    for i in range(roll_len):
        k = int(rng.integers(len(LABELS)))
        write_digit(img, layout["roll"][i], MNIST[k], rng, pen)
        digits.append(int(LABELS[k]))
    truth["rollDigits"] = digits

    h, w = img.shape[:2]
    if curl:
        ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
        dy = curl * PX * np.sin(xs / w * math.pi) * np.sin(ys / h * math.pi * 2)
        img = cv2.remap(img, xs, ys + dy, cv2.INTER_LINEAR, borderValue=(255, 255, 255))

    if sag or side:
        # paper not lying flat: the middle of the page bulges, the corners stay put
        ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
        bump = np.sin(ys / h * math.pi) * (0.6 + 0.4 * np.sin(xs / w * math.pi))
        img = cv2.remap(img, xs + side * PX * bump, ys + sag * PX * bump, cv2.INTER_LINEAR, borderValue=(255, 255, 255))

    W, H = 3000, 4000
    pw = W * 0.72 * scale
    ph = pw * h / w
    if abs(rot) == 90:
        pw, ph = pw * 0.7 * max(scale, 0.85) / scale, ph * 0.7 * max(scale, 0.85) / scale
    cx, cy = W / 2 + rng.uniform(-80, 80), H / 2 + rng.uniform(-80, 80)
    corners = np.array([[-pw / 2, -ph / 2], [pw / 2, -ph / 2], [pw / 2, ph / 2], [-pw / 2, ph / 2]])
    corners[0, 0] *= 1 - tilt
    corners[1, 0] *= 1 - tilt
    ang = math.radians(rot + rng.uniform(-6, 6))
    rm = np.array([[math.cos(ang), -math.sin(ang)], [math.sin(ang), math.cos(ang)]])
    corners = corners @ rm.T + [cx, cy]
    src = np.float32([[0, 0], [w, 0], [w, h], [0, h]])
    M = cv2.getPerspectiveTransform(src, np.float32(corners))
    bgcol = rng.integers(60, 140, 3).tolist()
    photo = cv2.warpPerspective(img, M, (W, H), borderMode=cv2.BORDER_CONSTANT, borderValue=bgcol)
    noise = rng.normal(0, 12, (H, W, 1))
    mask = cv2.warpPerspective(np.ones((h, w), np.uint8), M, (W, H))[:, :, None]
    photo = np.where(mask > 0, photo, np.clip(photo + noise, 0, 255)).astype(np.float32)
    gx = np.linspace(0, 1, W)[None, :, None]
    gy = np.linspace(0, 1, H)[:, None, None]
    light = 0.85 + 0.15 * gx - 0.1 * gy
    if shadow:
        light = light * (1 - shadow * (gx < 0.5) * np.clip((0.5 - gx) * 8, 0, 1))
    photo = photo * light
    photo = cv2.GaussianBlur(photo, (0, 0), 1.6)
    photo += rng.normal(0, 4, photo.shape)
    photo = np.clip(photo, 0, 255).astype(np.uint8)
    cv2.imwrite(f"{outdir}/{name}.jpg", photo, [cv2.IMWRITE_JPEG_QUALITY, 85])
    json.dump(truth, open(f"{outdir}/{name}.json", "w"))


cases = [
    dict(name="clean", seed=1),
    dict(name="upside_down", seed=2, rot=180),
    dict(name="landscape", seed=3, rot=90, scale=0.8),
    dict(name="steep_tilt", seed=4, tilt=0.25),
    dict(name="shadow", seed=5, shadow=0.45),
    dict(name="blue_pen", seed=6, pen=(150, 60, 20)),
    dict(name="paper_curl", seed=7, curl=1.8),
    dict(name="small_in_frame", seed=8, scale=0.6, roll_len=2),
]
cases += [
    dict(name="sag3", seed=11, sag=3),
    dict(name="sag5", seed=12, sag=5, tilt=0.2),
    dict(name="sag6_side2", seed=13, sag=6, side=2),
    dict(name="sag_down5", seed=14, sag=-5, rot=180),
    dict(name="sag4_curl", seed=15, sag=4, curl=1.5, side=-1.5),
    dict(name="wrongway1", seed=21, wrongway=True),
    dict(name="wrongway2", seed=22, wrongway=True, sag=4, tilt=0.2),
    dict(name="wrongway3", seed=23, wrongway=True, pen=(150, 60, 20), shadow=0.4),
    dict(name="wrongway4", seed=24, wrongway=True, scale=0.65, rot=180),
    dict(name="wrongway5", seed=25, wrongway=True, pen=(90, 90, 90), sag=-3),
    dict(name="blank_roll", seed=26, wrongway=True, roll_len=0, tilt=0.2),
]
for c in (cases if len(sys.argv) <= 7 else []):
    make_case(**c)
    print("made", c["name"])

if len(sys.argv) > 7:
    rnd = random.Random(99)
    for k in range(int(sys.argv[7])):
        make_case(
            name=f"rand{k:02d}",
            seed=100 + k,
            rot=rnd.choice([0, 0, 0, 180, 90, -90]),
            tilt=rnd.uniform(0.0, 0.25),
            shadow=rnd.choice([0, 0, 0.3, 0.5]),
            curl=rnd.uniform(0, 2.0),
            pen=rnd.choice([(30, 30, 30), (150, 60, 20), (90, 90, 90)]),
            scale=rnd.uniform(0.6, 1.05),
            roll_len=rnd.choice([1, 2, 3, 3]),
        )
        print("made rand", k)
