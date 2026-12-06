"""Generates synthetic phone photos of filled answer sheets + ground truth.

usage: python3 -I gen_photos.py sheet.pdf layout.json outdir
"""
import json
import math
import random
import sys

import cv2
import numpy as np
import pymupdf

pdf, layout_path, outdir = sys.argv[1:4]
DPI = 300
PX = DPI / 25.4

page = pymupdf.open(pdf)[0].get_pixmap(dpi=DPI)
base = np.frombuffer(page.samples, np.uint8).reshape(page.h, page.w, page.n)[:, :, :3].copy()
base = cv2.cvtColor(base, cv2.COLOR_RGB2BGR)
layout = json.load(open(layout_path))
R = layout["bubbleRadius"]


def fill_bubble(img, x, y, rng, kind="full", color=(30, 30, 30)):
    cx, cy = x * PX, y * PX
    if kind == "full":
        rad = R * rng.uniform(0.82, 1.08) * PX
        off = rng.uniform(-0.35, 0.35, 2) * PX
        n = 18
        pts = []
        for k in range(n):
            t = 2 * math.pi * k / n
            rr = rad * rng.uniform(0.88, 1.05)
            pts.append([cx + off[0] + rr * math.cos(t), cy + off[1] + rr * math.sin(t)])
        cv2.fillPoly(img, [np.array(pts, np.int32)], color, lineType=cv2.LINE_AA)
    elif kind == "tick":  # a small light mark / dot
        cv2.circle(img, (int(cx), int(cy)), int(R * 0.45 * PX), color, -1, cv2.LINE_AA)
    elif kind == "stray":  # a short accidental pen stroke (~5-10% of the centre)
        ang = rng.uniform(0, math.pi)
        ln = rng.uniform(1.0, 1.6) * PX / 2
        ox, oy = rng.uniform(-0.6, 0.6, 2) * PX
        p1 = (int(cx + ox - ln * math.cos(ang)), int(cy + oy - ln * math.sin(ang)))
        p2 = (int(cx + ox + ln * math.cos(ang)), int(cy + oy + ln * math.sin(ang)))
        cv2.line(img, p1, p2, color, max(2, int(0.45 * PX)), cv2.LINE_AA)
    elif kind == "scribble":  # thin pen scribble over the printed letter
        pts = [(cx + rng.uniform(-0.9, 0.9) * PX, cy + rng.uniform(-0.9, 0.9) * PX) for _ in range(5)]
        cv2.polylines(img, [np.array(pts, np.int32)], False, color, max(2, int(0.3 * PX)), cv2.LINE_AA)
    elif kind == "outline":  # student traces over the printed circle, no fill
        cv2.circle(img, (int(cx), int(cy)), int(R * PX), color, max(2, int(0.4 * PX)), cv2.LINE_AA)
    elif kind == "smudge":  # light dirt / finger smudge, not ink
        cv2.circle(img, (int(cx), int(cy)), int(R * 0.8 * PX), (205, 205, 205), -1, cv2.LINE_AA)
    elif kind == "erased":  # rubbed-out pencil: faint gray
        cv2.circle(img, (int(cx), int(cy)), int(R * 0.9 * PX), (175, 175, 175), -1, cv2.LINE_AA)


def make_case(name, seed, rot=0, tilt=0.12, shadow=0.0, curl=0.0, pen=(30, 30, 30), scale=1.0):
    rng = np.random.default_rng(seed)
    img = base.copy()
    truth = []
    for g in layout["groups"]:
        bubbles = g["bubbles"]
        kind = g["kind"]
        r = rng.random()
        exp = {"kind": kind, "index": g["index"]}
        if kind == "question":
            if r < 0.06:
                exp.update(status="blank", value=None)
            elif r < 0.10:
                a, b = rng.choice(len(bubbles), 2, replace=False)
                fill_bubble(img, *bubbles[a][:2], rng, color=pen)
                fill_bubble(img, *bubbles[b][:2], rng, color=pen)
                exp.update(status="multiple", value=None)
            elif r < 0.13:
                a = rng.integers(len(bubbles))
                fill_bubble(img, *bubbles[a][:2], rng, "tick", color=pen)
                exp.update(status="uncertain", value=None)
            elif r < 0.16:
                a, b = rng.choice(len(bubbles), 2, replace=False)
                fill_bubble(img, *bubbles[a][:2], rng, color=pen)
                fill_bubble(img, *bubbles[b][:2], rng, "erased")
                exp.update(status="ok_or_uncertain", value=int(bubbles[a][2]))
            elif r < 0.22:
                a, b = rng.choice(len(bubbles), 2, replace=False)
                fill_bubble(img, *bubbles[a][:2], rng, color=pen)
                fill_bubble(img, *bubbles[b][:2], rng, "stray", color=pen)
                exp.update(status="multiple", value=None)
            elif r < 0.27:
                a, b = rng.choice(len(bubbles), 2, replace=False)
                fill_bubble(img, *bubbles[a][:2], rng, color=pen)
                fill_bubble(img, *bubbles[b][:2], rng, "smudge")
                exp.update(status="ok", value=int(bubbles[a][2]))
            elif r < 0.31:
                a, b = rng.choice(len(bubbles), 2, replace=False)
                fill_bubble(img, *bubbles[a][:2], rng, color=pen)
                fill_bubble(img, *bubbles[b][:2], rng, "scribble", color=pen)
                exp.update(status="multiple", value=None)
            elif r < 0.35:
                a, b = rng.choice(len(bubbles), 2, replace=False)
                fill_bubble(img, *bubbles[a][:2], rng, color=pen)
                fill_bubble(img, *bubbles[b][:2], rng, "outline", color=pen)
                exp.update(status="ok", value=int(bubbles[a][2]))
            else:
                a = rng.integers(len(bubbles))
                fill_bubble(img, *bubbles[a][:2], rng, color=pen)
                exp.update(status="ok", value=int(bubbles[a][2]))
        else:
            a = rng.integers(len(bubbles))
            fill_bubble(img, *bubbles[a][:2], rng, color=pen)
            exp.update(status="ok", value=int(bubbles[a][2]))
        truth.append(exp)

    # Paper curl: vertical sine displacement across the page.
    h, w = img.shape[:2]
    if curl:
        ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
        dy = curl * PX * np.sin(xs / w * math.pi) * np.sin(ys / h * math.pi * 2)
        img = cv2.remap(img, xs, ys + dy, cv2.INTER_LINEAR, borderValue=(255, 255, 255))

    # Place the page in a photo with perspective.
    W, H = 3000, 4000
    pw = W * 0.72 * scale  # sheet fills most of the frame
    ph = pw * h / w
    if abs(rot) == 90:
        # Landscape: the sheet's long side must fit the frame width.
        pw, ph = pw * 0.7 * max(scale, 0.85) / scale, ph * 0.7 * max(scale, 0.85) / scale
    cx, cy = W / 2 + rng.uniform(-80, 80), H / 2 + rng.uniform(-80, 80)
    corners = np.array([[-pw / 2, -ph / 2], [pw / 2, -ph / 2], [pw / 2, ph / 2], [-pw / 2, ph / 2]])
    # Keystone: top edge narrower.
    corners[0, 0] *= 1 - tilt
    corners[1, 0] *= 1 - tilt
    ang = math.radians(rot + rng.uniform(-6, 6))
    rm = np.array([[math.cos(ang), -math.sin(ang)], [math.sin(ang), math.cos(ang)]])
    corners = corners @ rm.T + [cx, cy]
    src = np.float32([[0, 0], [w, 0], [w, h], [0, h]])
    M = cv2.getPerspectiveTransform(src, np.float32(corners))
    bgcol = rng.integers(60, 140, 3).tolist()
    photo = cv2.warpPerspective(img, M, (W, H), borderMode=cv2.BORDER_CONSTANT, borderValue=bgcol)
    # Table texture outside the sheet.
    noise = rng.normal(0, 12, (H, W, 1))
    mask = cv2.warpPerspective(np.ones((h, w), np.uint8), M, (W, H))[:, :, None]
    photo = np.where(mask > 0, photo, np.clip(photo + noise, 0, 255)).astype(np.float32)
    # Lighting: gradient + shadow band.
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
    dict(name="small_in_frame", seed=8, scale=0.6),
]
for c in (cases if len(sys.argv) <= 4 else []):
    make_case(**c)
    print("made", c["name"])

if len(sys.argv) > 4:
    # Extra random cases: python3 gen_photos.py sheet.pdf layout.json out N
    rnd = random.Random(99)
    for k in range(int(sys.argv[4])):
        make_case(
            name=f"rand{k:02d}",
            seed=100 + k,
            rot=rnd.choice([0, 0, 0, 180, 90, -90]),
            tilt=rnd.uniform(0.0, 0.25),
            shadow=rnd.choice([0, 0, 0.3, 0.5]),
            curl=rnd.uniform(0, 2.0),
            pen=rnd.choice([(30, 30, 30), (150, 60, 20), (90, 90, 90)]),
            scale=rnd.uniform(0.6, 1.05),
        )
        print("made rand", k)
