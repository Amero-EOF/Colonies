# Turn a generated illustration into pixel art.
# CLI: py -3.14 pixelize.py <src.png> [threshold] -> art/UI/Pixel_GargoyleLeft.png (+Right mirror, +5x preview)
# Steps: key out the flat background, crop, smooth fine grain, box-downscale, quantise to a small
# palette (no dithering), drop orphan pixels, fill enclosed holes, add a 1px dark outline.
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUTLINE = (12, 10, 16, 255)


def grow(m):
    g = m.copy()
    for dy, dx in [(1, 0), (-1, 0), (0, 1), (0, -1)]:
        g |= np.roll(np.roll(m, dy, 0), dx, 1)
    return g


def pixelize(path, tw, th, colors=14, thresh=28.0, smooth=7, fill_holes=True, outline=True, stretch=False):
    """Tight RGBA pixel art no bigger than tw x th (exactly tw x th when stretch)."""
    src = Image.open(path).convert("RGB")
    a = np.asarray(src, dtype=float)
    border = np.concatenate([a[0], a[-1], a[:, 0], a[:, -1]])
    bg = np.median(border, axis=0)
    fg = np.linalg.norm(a - bg, axis=2) > thresh
    ys, xs = np.nonzero(fg)
    box = (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)
    img = src.crop(box)
    for _ in range(2 if smooth else 0):  # flatten fine grain so it doesn't become pixel noise
        img = img.filter(ImageFilter.MedianFilter(smooth))
    m = Image.fromarray((fg * 255).astype(np.uint8)).crop(box)
    if stretch:
        w, h = tw, th
    else:
        s = min(tw / img.width, th / img.height)
        w, h = max(1, round(img.width * s)), max(1, round(img.height * s))
    small = img.resize((w, h), Image.Resampling.BOX)
    msmall = np.asarray(m.resize((w, h), Image.Resampling.BOX), dtype=float) / 255 > 0.5

    q = small.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    pal = np.array((q.getpalette() or [])[: colors * 3]).reshape(-1, 3)
    idx = np.where(msmall, np.asarray(q).astype(int), -1)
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

    if fill_holes:  # enclosed background gaps (carving) -> darkest tone
        opaque = np.pad(idx >= 0, 1)
        outside = np.zeros_like(opaque)
        outside[0, :] = outside[-1, :] = outside[:, 0] = outside[:, -1] = True
        while True:
            g = (grow(outside) & ~opaque) | outside
            if (g == outside).all():
                break
            outside = g
        idx[(~outside & ~opaque)[1:-1, 1:-1]] = int(np.argmin(pal.sum(axis=1)))

    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    alpha = idx >= 0
    rgba[..., :3][alpha] = pal[idx[alpha]]
    rgba[..., 3][alpha] = 255
    if outline:
        A = np.pad(alpha, 1)
        rgba[(grow(A) & ~A)[1:-1, 1:-1]] = OUTLINE
    return Image.fromarray(rgba, "RGBA")


if __name__ == "__main__":
    TW, TH = 90, 147
    fig = pixelize(sys.argv[1], TW - 2, TH - 1, thresh=float(sys.argv[2]) if len(sys.argv) > 2 else 28.0)
    canvas = Image.new("RGBA", (TW, TH))
    canvas.alpha_composite(fig, ((TW - fig.width) // 2, TH - fig.height))
    canvas.save(os.path.join(OUT, "Pixel_GargoyleLeft.png"))
    canvas.transpose(Image.Transpose.FLIP_LEFT_RIGHT).save(os.path.join(OUT, "Pixel_GargoyleRight.png"))
    prev = Image.new("RGBA", (TW, TH), (60, 90, 60, 255))
    prev.alpha_composite(canvas)
    prev.resize((TW * 5, TH * 5), Image.Resampling.NEAREST).save(os.path.join(OUT, "Preview_PixelGargoyle.png"))
    print("ok", fig.size)
