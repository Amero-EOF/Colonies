# Turn a generated illustration into a pixel-art hotbar side piece.
# Run: py -3.14 pixelize.py <src.png> -> art/UI/Pixel_GargoyleLeft.png (+Right mirror, +5x preview)
# Steps: key out the flat background, crop, box-downscale to fit 90x147, quantise to a small
# palette (no dithering), drop orphan pixels, add a 1px dark outline.
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TW, TH = 90, 147
COLORS = 14

src = Image.open(sys.argv[1]).convert("RGB")
a = np.asarray(src, dtype=float)
# background = median of the border pixels; key anything close to it
border = np.concatenate([a[0], a[-1], a[:, 0], a[:, -1]])
bg = np.median(border, axis=0)
dist = np.linalg.norm(a - bg, axis=2)
fg = dist > float(sys.argv[2]) if len(sys.argv) > 2 else dist > 28
ys, xs = np.nonzero(fg)
box = (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)
# flatten fine stone grain so it doesn't become pixel noise; keep the big forms
img = src.crop(box).filter(ImageFilter.MedianFilter(7)).filter(ImageFilter.MedianFilter(7))
m = Image.fromarray((fg * 255).astype(np.uint8)).crop(box)
s = min(TW / img.width, TH / img.height)
w, h = max(1, round(img.width * s)), max(1, round(img.height * s))
small = img.resize((w, h), Image.Resampling.BOX)
msmall = np.asarray(m.resize((w, h), Image.Resampling.BOX), dtype=float) / 255 > 0.5

# quantise opaque pixels only
q = small.quantize(colors=COLORS, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
pal = np.array((q.getpalette() or [])[: COLORS * 3]).reshape(-1, 3)
idx = np.asarray(q).astype(int)
idx = np.where(msmall, idx, -1)
for _ in range(2):  # orphan cleanup
    out = idx.copy()
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            if idx[y, x] < 0:
                continue
            nb = [idx[y - 1, x], idx[y + 1, x], idx[y, x - 1], idx[y, x + 1]]
            if idx[y, x] not in nb:
                v, c = np.unique([n for n in nb if n >= 0], return_counts=True)
                if len(c) and c.max() >= 3:
                    out[y, x] = v[c.argmax()]
    idx = out

# fill enclosed background holes (carving gaps) with the darkest palette tone
outside = np.zeros((h + 2, w + 2), dtype=bool)
outside[0, :] = outside[-1, :] = True
outside[:, 0] = outside[:, -1] = True
opaque = np.pad(idx >= 0, 1)
while True:
    grown = outside.copy()
    for dy, dx in [(1, 0), (-1, 0), (0, 1), (0, -1)]:
        grown |= np.roll(np.roll(outside, dy, 0), dx, 1)
    grown &= ~opaque
    grown[0, :] = grown[-1, :] = True
    grown[:, 0] = grown[:, -1] = True
    if (grown == outside).all():
        break
    outside = grown
holes = (~outside & ~opaque)[1:-1, 1:-1]
idx[holes] = int(np.argmin(pal.sum(axis=1)))

canvas = np.zeros((TH, TW, 4), dtype=np.uint8)
ox, oy = (TW - w) // 2, TH - h  # bottom-aligned, centred
alpha = idx >= 0
rgb = pal[np.clip(idx, 0, None)].astype(np.uint8)
canvas[oy:oy + h, ox:ox + w, :3][alpha] = rgb[alpha]
canvas[oy:oy + h, ox:ox + w, 3][alpha] = 255
A = np.pad(canvas[:, :, 3] > 0, 1)
edge = np.zeros_like(A)
for dy, dx in [(1, 0), (-1, 0), (0, 1), (0, -1)]:
    edge |= np.roll(np.roll(A, dy, 0), dx, 1)
edge = (edge & ~A)[1:-1, 1:-1]
canvas[edge] = (12, 10, 16, 255)

left = Image.fromarray(canvas, "RGBA")
left.save(os.path.join(OUT, "Pixel_GargoyleLeft.png"))
left.transpose(Image.Transpose.FLIP_LEFT_RIGHT).save(os.path.join(OUT, "Pixel_GargoyleRight.png"))
prev = Image.new("RGBA", (TW, TH), (60, 90, 60, 255))
prev.alpha_composite(left)
prev.resize((TW * 5, TH * 5), Image.Resampling.NEAREST).save(os.path.join(OUT, "Preview_PixelGargoyle.png"))
print("ok", (w, h), "bg", bg.round())
