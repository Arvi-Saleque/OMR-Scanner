# Draws the launcher icon (all densities + adaptive foreground), the 512px
# Play Store icon and the 1024x500 feature graphic.
# Usage: python3 tool/brand/make_icons.py <repo root> <output folder for store images>
# Needs Pillow with raqm (for Bengali text).
import sys, os
from PIL import Image, ImageDraw, ImageFont
repo = sys.argv[1]; out = sys.argv[2]
BG = (194, 37, 92); WHITE = (255, 255, 255); INK = (40, 40, 60); SOFT = (230, 214, 222)

def sheet(size, scale_box):
    """Foreground: a white answer sheet with bubbles, one row marked. scale_box = (x0,y0,x1,y1) in 0..1."""
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    x0, y0, x1, y1 = [v * size for v in scale_box]
    w = x1 - x0
    d.rounded_rectangle([x0, y0, x1, y1], radius=w * 0.1, fill=WHITE)
    # corner markers
    m = w * 0.09
    for cx, cy in [(x0 + w*0.08, y0 + w*0.08), (x1 - w*0.08 - m, y0 + w*0.08), (x0 + w*0.08, y1 - w*0.08 - m), (x1 - w*0.08 - m, y1 - w*0.08 - m)]:
        d.rectangle([cx, cy, cx + m, cy + m], fill=INK)
    rows, cols = 4, 4
    gx0, gx1 = x0 + w*0.22, x1 - w*0.22
    gy0, gy1 = y0 + (y1-y0)*0.24, y1 - (y1-y0)*0.24
    r = (gx1 - gx0) / cols * 0.34
    marked = {0: 1, 1: 3, 2: 0, 3: 2}
    for i in range(rows):
        cy = gy0 + (gy1 - gy0) * (i + 0.5) / rows
        for j in range(cols):
            cx = gx0 + (gx1 - gx0) * (j + 0.5) / cols
            if marked[i] == j:
                d.ellipse([cx-r, cy-r, cx+r, cy+r], fill=BG)
            else:
                d.ellipse([cx-r, cy-r, cx+r, cy+r], outline=SOFT, width=max(1, int(r*0.28)))
    return img

def legacy(px):
    img = Image.new('RGBA', (px, px), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, px-1, px-1], radius=px*0.22, fill=BG)
    img.alpha_composite(sheet(px, (0.24, 0.17, 0.76, 0.83)))
    return img

res = f'{repo}/android/app/src/main/res'
for name, px in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
    big = legacy(px * 4).resize((px, px), Image.LANCZOS)
    big.save(f'{res}/mipmap-{name}/ic_launcher.png')
    fg = sheet(108*4, (0.335, 0.275, 0.665, 0.725)).resize((int(108*px/48), int(108*px/48)), Image.LANCZOS)
    fg.save(f'{res}/mipmap-{name}/ic_launcher_foreground.png')
os.makedirs(f'{res}/mipmap-anydpi-v26', exist_ok=True)
open(f'{res}/mipmap-anydpi-v26/ic_launcher.xml', 'w').write('''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
''')
open(f'{res}/values/ic_launcher_background.xml', 'w').write('''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#C2255C</color>
</resources>
''')
# Play Store icon: 512 square, full bleed (Play rounds the corners itself)
p = Image.new('RGBA', (2048, 2048), BG + (255,))
p.alpha_composite(sheet(2048, (0.25, 0.18, 0.75, 0.82)))
p.resize((512, 512), Image.LANCZOS).convert('RGB').save(f'{out}/play-icon-512.png')
# Feature graphic 1024x500
fgimg = Image.new('RGB', (1024, 500), BG)
s = sheet(440, (0.16, 0.07, 0.84, 0.93)).rotate(-8, resample=Image.BICUBIC, expand=False)
fgimg.paste(s, (560, 30), s)
d = ImageDraw.Draw(fgimg)
bold = ImageFont.truetype(f'{repo}/assets/fonts/NotoSansBengali-Bold.ttf', 76, layout_engine=ImageFont.Layout.RAQM)
reg = ImageFont.truetype(f'{repo}/assets/fonts/NotoSansBengali-Regular.ttf', 34, layout_engine=ImageFont.Layout.RAQM)
d.text((60, 130), 'OMR স্ক্যানার', font=bold, fill=WHITE)
d.text((62, 250), 'ফোনেই OMR শিট আর খাতা স্ক্যান', font=reg, fill=WHITE)
d.text((62, 300), 'অফলাইন • দ্রুত • সহজ', font=reg, fill=(255, 220, 232))
fgimg.save(f'{out}/feature-graphic-1024x500.png')
