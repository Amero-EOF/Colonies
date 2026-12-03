# Hotbar side ornaments: a sculpted stone gargoyle crouched on a corbel.
# Run: py -3.14 gargoyle.py  -> art/UI/HotbarSideLeft.png + HotbarSideRight.png (mirrored)
# Each body part is a mask; its shading comes from a dome height field lit from the upper left,
# quantised onto the same 10-tone stone ramp as build_ui.lua with Bayer dithering.
import math
import os

import numpy as np
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
W, H = 60, 112
SS = 4  # supersampling for smooth masks

def hx(h):
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))

RAMP = [hx(c) for c in ("0e0c10", "1a171d", "26222b", "332e39", "413b48", "504958", "615a6a", "756d7e", "8c8496", "a69eae")]
OUTLINE = hx("121014")
AMBER, EMBER, MOUTH = hx("f0b44a"), hx("a8622a"), hx("0c0b0e")
MOSS = [hx("2c3720"), hx("3c4a2a")]
BAYER = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
LIGHT = np.array([-0.55, -0.7, 0.55])
LIGHT /= np.linalg.norm(LIGHT)

rng = np.random.default_rng(7)
noise = rng.random((H, W))


def smooth_noise(cell, seed):
    r = np.random.default_rng(seed).random((H // cell + 2, W // cell + 2))
    img = Image.fromarray((r * 255).astype(np.uint8)).resize(((W // cell + 2) * cell, (H // cell + 2) * cell), Image.BICUBIC)
    return np.asarray(img, dtype=float)[:H, :W] / 255


grain = smooth_noise(4, 3) - 0.5


class Mask:
    def __init__(self):
        self.img = Image.new("L", (W * SS, H * SS), 0)
        self.d = ImageDraw.Draw(self.img)

    def poly(self, pts):
        self.d.polygon([(x * SS, y * SS) for x, y in pts], fill=255)
        return self

    def ellipse(self, cx, cy, rx, ry):
        self.d.ellipse([(cx - rx) * SS, (cy - ry) * SS, (cx + rx) * SS, (cy + ry) * SS], fill=255)
        return self

    def limb(self, pts, r0, r1):
        # tapered capsule chain through pts, radius r0 -> r1
        n = len(pts) - 1
        for i in range(n):
            (x0, y0), (x1, y1) = pts[i], pts[i + 1]
            steps = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
            for s in range(steps + 1):
                t = (i + s / steps) / n
                r = r0 + (r1 - r0) * t
                x, y = x0 + (x1 - x0) * s / steps, y0 + (y1 - y0) * s / steps
                self.ellipse(x, y, r, r)
        return self

    def bezier(self, p0, p1, p2, r0, r1, n=12):
        pts = []
        for i in range(n + 1):
            t = i / n
            pts.append(((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0],
                        (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]))
        return self.limb(pts, r0, r1)

    def array(self):
        return np.asarray(self.img.resize((W, H), Image.BOX), dtype=float) / 255 > 0.5

    def soft(self):
        return np.asarray(self.img.resize((W, H), Image.BOX), dtype=float) / 255


def height(mask_soft, radius):
    # blurred mask -> dome; distance-like height without scipy
    img = Image.fromarray((mask_soft * 255).astype(np.uint8)).resize((W * 2, H * 2), Image.BILINEAR)
    from PIL import ImageFilter
    h = np.asarray(img.filter(ImageFilter.GaussianBlur(radius * 2)), dtype=float) / 255
    h = np.asarray(Image.fromarray((h * 255).astype(np.uint8)).resize((W, H), Image.BOX), dtype=float) / 255
    return np.sqrt(np.clip(h, 0, 1))


# ---- parts (back to front). tone = base ramp index; relief = dome strength; blur = roundness
parts = []


def part(name, mask, tone, relief=4.0, blur=2.0, flat=0.0):
    parts.append(dict(name=name, mask=mask, tone=tone, relief=relief, blur=blur, flat=flat))


# wing: membrane between finger bones, rising behind the back (scalloped trailing edge)
wing = Mask().poly([(31, 34), (27, 17), (21, 7), (13, 2), (4, 2), (8, 8), (1, 14), (7, 18), (1, 26), (8, 29), (4, 38),
                    (12, 38), (12, 47), (19, 43), (24, 50), (28, 44)])
part("wing", wing, 3.2, relief=1.6, blur=3.0)
bones = (Mask().limb([(31, 34), (27, 17), (21, 7)], 2.0, 1.4)
         .limb([(21, 7), (4, 2)], 1.1, 0.5).limb([(21, 7), (2, 14)], 0.9, 0.4)
         .limb([(21, 8), (2, 26)], 0.9, 0.4).limb([(22, 9), (5, 38)], 0.9, 0.4).limb([(24, 12), (12, 47)], 0.9, 0.4))
part("wingbone", bones, 5.4, relief=3, blur=1.0)
claw_w = Mask().poly([(20, 5), (23, 0), (23, 7)])
part("wingclaw", claw_w, 7.5, relief=2, blur=0.6)

# far arm + far foot (in shadow)
far = Mask().limb([(41, 44), (43, 58), (46, 73)], 3.4, 2.6).ellipse(45, 75, 4, 2.8)
part("fararm", far, 3.2, relief=3)

# haunch: big crouched thigh with the shin folded under
haunch = Mask().ellipse(23, 61, 11, 10).limb([(23, 60), (32, 66)], 8, 5)
part("haunch", haunch, 5.8, relief=5, blur=3.2)

# torso: hunched back, deep chest, tucked belly
torso = Mask().poly([(22, 36), (28, 30), (36, 29), (43, 33), (47, 40), (48, 48), (45, 56), (38, 62), (28, 63), (19, 57),
                     (17, 46)])
part("torso", torso, 5.0, relief=5, blur=3.5)
abs_ = Mask().ellipse(43, 46, 3.2, 3).ellipse(42, 52, 3, 2.6).ellipse(40, 57, 2.8, 2.3)
part("abs", abs_, 5.4, relief=3, blur=1.2)

# shin + foot gripping the cap, toes over the edge
shin = Mask().limb([(31, 66), (25, 74)], 4.2, 3.4).poly([(20, 72), (36, 73), (38, 78), (19, 78)])
part("leg", shin, 5.6, relief=4, blur=1.8)

# near arm: deltoid, bicep, forearm down to the hand on the ledge
arm = (Mask().ellipse(37, 37, 7, 6.5).limb([(38, 40), (44, 53)], 5.0, 3.8).limb([(44, 53), (48, 64), (50, 73)], 4.0, 3.0))
part("arm", arm, 6.8, relief=5, blur=2.2)
hand = Mask().poly([(45, 71), (54, 71), (57, 75), (57, 78), (44, 78)])
part("hand", hand, 6.6, relief=3, blur=1.2)

# neck + head: heavy brow, pointed ear, snarling open jaw
neck = Mask().limb([(36, 34), (41, 27)], 6, 5)
part("neck", neck, 5.4, relief=4, blur=2.4)
head = Mask().poly([(35, 22), (37, 16), (42, 12), (48, 13), (52, 16), (56, 19), (59, 21), (59, 24), (55, 25), (50, 26),
                    (45, 29), (39, 30), (36, 27)])
part("head", head, 6.8, relief=4, blur=2.0)
jaw = Mask().poly([(42, 28), (49, 27), (55, 28), (58, 30), (57, 32), (50, 33), (44, 33), (40, 31)])
part("jaw", jaw, 5.4, relief=3, blur=1.4)
ear = Mask().poly([(38, 18), (29, 13), (32, 17), (30, 20), (37, 23)])
part("ear", ear, 5.0, relief=2, blur=1.0)
horn1 = Mask().bezier((40, 15), (34, 12), (31, 3), 2.0, 0.5)
horn2 = Mask().bezier((45, 13), (42, 7), (43, 1), 1.7, 0.5)
part("horn", horn1, 6.6, relief=3, blur=0.8)
part("horn2", horn2, 7.2, relief=3, blur=0.8)

# tail: from the rump, over the cap, curling down the plinth face to a spade tip
tail = Mask().bezier((17, 64), (6, 66), (5, 82), 2.4, 1.6).bezier((5, 82), (4, 94), (11, 97), 1.6, 1.0)
tail.poly([(8, 95), (14, 93), (15, 99), (11, 101)])

# ---- plinth: moulded cap, carved corbel with a lancet niche, stepped base
plinth = []
cap = Mask().poly([(1, 78), (58, 78), (58, 84), (1, 84)])
block = Mask().poly([(6, 85), (53, 85), (53, 101), (6, 101)])
base = Mask().poly([(2, 102), (57, 102), (57, 111), (2, 111)])


def render():
    rgb = np.zeros((H, W, 3), dtype=np.uint8)
    alpha = np.zeros((H, W), dtype=bool)
    owner = np.full((H, W), -1)
    tone = np.zeros((H, W))

    def shade(mask_obj, base, relief, blur, idx):
        m = mask_obj.array()
        h = height(mask_obj.soft(), blur)
        gy, gx = np.gradient(h)
        n = np.dstack([-gx * relief, -gy * relief, np.ones_like(h)])
        n /= np.linalg.norm(n, axis=2, keepdims=True)
        lit = n @ LIGHT
        t = base + (lit - 0.6) * 10 + grain * 1.0 + (noise - 0.5) * 0.5
        tone[m] = t[m]
        owner[m] = idx
        alpha[m] = True

    def block_shade(mask_obj, base, idx, top=1.5, bottom=-1.5, left=0.8, right=-1.2):
        m = mask_obj.array()
        ys, xs = np.nonzero(m)
        y0, y1, x0, x1 = ys.min(), ys.max(), xs.min(), xs.max()
        t = np.full((H, W), base) + grain * 1.6 + (noise - 0.5) * 0.9
        yy, xx = np.mgrid[0:H, 0:W]
        t = t + np.where(yy == y0, top, 0) + np.where(yy == y1, bottom, 0)
        t = t + np.where(xx == x0, left, 0) + np.where(xx == x1, right, 0)
        tone[m] = t[m]
        owner[m] = idx
        alpha[m] = True

    # plinth first (figure sits on it)
    block_shade(cap, 6.0, 100, top=2.0, bottom=-2.5)
    block_shade(block, 4.8, 101)
    block_shade(base, 5.0, 102, top=1.5)
    # carved cracks on the block
    for (x, y) in [(12, 88), (13, 89), (13, 90), (14, 91), (45, 94), (46, 95), (46, 96), (47, 97)]:
        tone[y, x] -= 2.2

    for i, p in enumerate(parts):
        shade(p["mask"], p["tone"], p["relief"], p["blur"], i)
    shade(tail, 4.6, 3.5, 1.0, len(parts))

    # contact shadows: a back part darkens where a front part sits just above/right of it
    front = owner.copy()
    # selective outline: a behind part goes dark where a front part borders it
    for dy, dx in [(-1, 0), (1, 0), (0, 1), (0, -1)]:
        sh = np.roll(np.roll(front, dy, 0), dx, 1)
        mask = (owner >= 0) & (sh > owner) & (sh >= 0) & (owner < 100) | ((owner >= 100) & (sh >= 0) & (sh < 100))
        tone[mask] -= 3.0
    # cast shadow down/right of each part onto parts behind
    for dy, dx, amt in [(-2, 0, 1.2), (-1, 1, 1.0), (-3, 1, 0.6)]:
        sh = np.roll(np.roll(front, dy, 0), dx, 1)
        tone[(owner >= 0) & (owner < 100) & (sh > owner)] -= amt
    # rim light on edges facing the upper left
    for dy, dx in [(1, 0), (0, 1), (1, 1)]:
        sh = np.roll(np.roll(front, dy, 0), dx, 1)
        tone[(owner >= 0) & (owner < 100) & (sh != owner) & ((sh < owner) | (sh == -1))] += 1.6
    # shadow under the figure on the cap top
    for x in range(14, 56):
        if owner[77, x] >= 0 and owner[77, x] < 100:
            for y in (78, 79):
                tone[y, x] -= 1.8 if y == 78 else 0.9

    yy, xx = np.mgrid[0:H, 0:W]
    bay = np.array(BAYER).reshape(4, 4)[yy % 4, xx % 4] / 16
    q = np.clip(np.floor(tone + bay), 0, 9).astype(int)
    pal = np.array(RAMP, dtype=np.uint8)
    rgb[alpha] = pal[q[alpha]]

    def px(x, y, c):
        rgb[y, x] = c
        alpha[y, x] = True

    # niche with a candle
    # pointed lancet niche with a lit moulding
    def arch_top(dx):
        return 88 + 6 * (dx / 6.5) ** 1.7
    for y in range(88, 101):
        for x in range(23, 37):
            dx = abs(x - 29.5)
            if dx <= 6.5 and y >= arch_top(dx):
                px(x, y, RAMP[1] if x > 29 else RAMP[2])
    for x in range(22, 38):
        dx = abs(x - 29.5)
        if dx <= 7.5:
            px(x, int(arch_top(min(dx, 6.5))) - 1, RAMP[7] if x <= 29 else RAMP[5])
    for y in range(94, 101):
        px(22, y, RAMP[7]); px(37, y, RAMP[3])
    px(29, 93, AMBER); px(30, 93, AMBER); px(29, 94, EMBER); px(30, 94, EMBER)
    for y in range(95, 101):
        px(29, y, RAMP[7]); px(30, y, RAMP[6])
    # moss on the base ledge
    for x in range(2, 58):
        if noise[3, x] < 0.4:
            px(x, 102, MOSS[int(noise[5, x] * 2)])
    # mouth: dark gape with fangs
    for x, y0, y1 in [(50, 27, 28), (51, 27, 28), (52, 27, 29), (53, 27, 29), (54, 27, 29), (55, 28, 29), (56, 28, 29)]:
        for y in range(y0, y1 + 1):
            px(x, y, MOUTH)
    for x, y in [(51, 26), (54, 26), (56, 27), (52, 29), (55, 30)]:
        px(x, y, RAMP[9])
    px(57, 22, RAMP[1])  # nostril
    # brow shadow + glowing eye
    for x in range(46, 52):
        px(x, 18, RAMP[2])
    px(48, 19, AMBER); px(49, 19, AMBER); px(50, 19, EMBER)
    # claws: hand over the cap edge, toes, highlights
    for x, y in [(55, 79), (56, 79), (57, 79), (52, 79), (53, 79), (58, 77), (49, 79)]:
        px(x, y, RAMP[8])
    for x, y in [(57, 80), (54, 80)]:
        px(x, y, RAMP[6])
    for x in (21, 26, 31, 36):
        px(x, 78, RAMP[8])
    # knuckle separations
    for x, y in [(48, 74), (51, 74), (54, 75), (24, 76), (29, 76), (34, 76)]:
        px(x, y, RAMP[3])

    # outline
    a = alpha.copy()
    edge = np.zeros_like(a)
    for dy, dx in [(1, 0), (-1, 0), (0, 1), (0, -1)]:
        edge |= np.roll(np.roll(a, dy, 0), dx, 1)
    edge &= ~a
    edge[0, :] &= a[1, :]
    rgb[edge] = OUTLINE
    alpha |= edge

    img = np.dstack([rgb, np.where(alpha, 255, 0).astype(np.uint8)])
    return Image.fromarray(img, "RGBA")


left = render()
left.save(os.path.join(OUT, "HotbarSideLeft.png"))
left.transpose(Image.FLIP_LEFT_RIGHT).save(os.path.join(OUT, "HotbarSideRight.png"))
left.resize((W * 6, H * 6), Image.NEAREST).save(os.path.join(OUT, "Preview_SideZoom.png"))
print("ok", left.size)
