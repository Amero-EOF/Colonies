# Hotbar side ornaments: a sculpted stone gargoyle crouched on a corbel.
# Run: py -3.14 gargoyle.py  -> art/UI/HotbarSideLeft.png + HotbarSideRight.png (mirrored)
# Shapes are designed on a 60-unit grid and drawn at K x that, then cel-shaded (no dithering)
# on a hue-shifted stone ramp (cool shadows, warm lights), cleaned of orphan pixels and outlined.
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
K = 1.5  # design units -> pixels
FIG_H = 82  # design units: the figure sits on the corbel top (design y=78, shifted down by OY)
OY = 4  # headroom so the horns aren't clipped
DY = 0  # extra offset while building a group of parts (the head is dropped onto the shoulders)
W = int(60 * K)
PLINTH_H = 24
H = int(FIG_H * K) + PLINTH_H
TOP = int(FIG_H * K)
SS = 4


def hx(h):
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


RAMP = [hx(c) for c in ("0f0d14", "1b1822", "2a2633", "3a3543", "4b4553", "5d5762", "716a72", "878079", "a09684",
                        "bcae94")]
OUTLINE = hx("0c0a10")
AMBER, EMBER, MOUTH = hx("ffc45a"), hx("c0702a"), hx("120c10")
MOSS = [hx("2c3720"), hx("3c4a2a"), hx("4f5e34")]
LIGHT = np.array([-0.55, -0.75, 0.6])
LIGHT /= np.linalg.norm(LIGHT)


class Mask:
    def __init__(self):
        self.img = Image.new("L", (W * SS, H * SS), 0)
        self.d = ImageDraw.Draw(self.img)

    def poly(self, pts):
        self.d.polygon([(x * K * SS, (y + OY + DY) * K * SS) for x, y in pts], fill=255)
        return self

    def ellipse(self, cx, cy, rx, ry):
        f = K * SS
        cy += OY + DY
        self.d.ellipse([(cx - rx) * f, (cy - ry) * f, (cx + rx) * f, (cy + ry) * f], fill=255)
        return self

    def limb(self, pts, r0, r1):
        n = len(pts) - 1
        for i in range(n):
            (x0, y0), (x1, y1) = pts[i], pts[i + 1]
            steps = int(max(abs(x1 - x0), abs(y1 - y0)) * 4) + 1
            for s in range(steps + 1):
                t = (i + s / steps) / n
                r = r0 + (r1 - r0) * t
                self.ellipse(x0 + (x1 - x0) * s / steps, y0 + (y1 - y0) * s / steps, r, r)
        return self

    def bezier(self, p0, p1, p2, r0, r1, n=16):
        pts = [((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0],
                (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]) for t in (i / n for i in range(n + 1))]
        return self.limb(pts, r0, r1)

    def soft(self):
        return np.asarray(self.img.resize((W, H), Image.Resampling.BOX), dtype=float) / 255

    def array(self):
        return self.soft() > 0.5


def dome(mask_obj, blur):
    img = mask_obj.img.resize((W * 2, H * 2), Image.Resampling.BOX).filter(ImageFilter.GaussianBlur(blur * K * 2))
    h = np.asarray(img.resize((W, H), Image.Resampling.BOX), dtype=float) / 255
    return np.sqrt(np.clip(h, 0, 1))


parts = []


def part(mask, tone, relief=4.0, blur=2.0):
    parts.append((mask, tone, relief, blur))


# ---- figure (back to front), in design units
wing = Mask().poly([(31, 34), (27, 17), (21, 7), (13, 2), (4, 2), (8, 7), (1, 13), (7, 17), (1, 25), (8, 28), (3, 37),
                    (12, 37), (12, 47), (19, 43), (24, 50), (28, 44)])
part(wing, 3.0, 1.6, 3.0)
bones = (Mask().limb([(31, 34), (27, 17), (21, 7)], 1.6, 1.1)
         .limb([(21, 7), (4, 2)], 0.8, 0.35).limb([(21, 7), (2, 13)], 0.7, 0.3)
         .limb([(21, 8), (2, 25)], 0.7, 0.3).limb([(22, 9), (4, 37)], 0.7, 0.3).limb([(24, 12), (12, 47)], 0.7, 0.3))
part(bones, 5.2, 3, 0.8)
part(Mask().poly([(20, 5), (23, 0), (23.5, 7)]), 7.5, 2, 0.5)

part(Mask().limb([(42, 42), (37, 56), (42, 73)], 3.4, 2.4).ellipse(43, 75.5, 4, 2.5), 2.8, 3)  # far arm, elbow back
part(Mask().ellipse(23, 61, 11, 10).limb([(23, 60), (32, 66)], 8, 5), 5.6, 5, 3.2)  # haunch
part(Mask().poly([(22, 36), (28, 30), (36, 29), (43, 33), (47, 40), (48, 48), (45, 56), (38, 62), (28, 63), (19, 57),
                  (17, 46)]), 4.8, 5, 3.5)  # torso
part(Mask().ellipse(43.5, 45, 3, 2.8).ellipse(42.5, 50.5, 2.9, 2.5).ellipse(41, 55.5, 2.7, 2.3), 5.2, 3, 1.0)  # belly plates
for i in range(4):  # spine knobs
    part(Mask().ellipse(23 + i * 3.4, 37 - i * 2.2, 1.4, 1.2), 6.0, 2, 0.6)
part(Mask().limb([(31, 66), (25, 74)], 4.2, 3.2).poly([(20, 72), (36, 73), (38, 78), (19, 78)]), 5.4, 4, 1.8)  # leg+foot
part(Mask().ellipse(39, 38, 7, 6.5).bezier((40, 41), (42, 50), (36, 56), 5.4, 3.8), 7.0, 5, 2.2)  # deltoid + bicep bulging forward, elbow back
part(Mask().ellipse(35.5, 56.5, 3.6, 3.4).bezier((36, 57), (44, 59), (49, 72), 3.9, 2.6), 6.0, 5, 1.8)  # elbow + curved forearm
part(Mask().poly([(46, 71), (53, 70), (57, 74), (58, 78), (45, 78)]), 6.4, 3, 1.2)  # hand
DY = 5
part(Mask().limb([(36, 34), (41, 28)], 6, 5), 5.0, 4, 2.4)  # neck
part(Mask().poly([(35, 22), (37, 16), (42, 12), (48, 13), (52, 16), (56, 19), (59, 21), (59, 24), (55, 25), (50, 26),
                  (45, 29), (39, 30), (36, 27)]), 6.6, 4, 2.0)  # head
part(Mask().poly([(42, 29), (49, 30), (55, 32), (57, 34), (55, 35.5), (49, 35), (43, 34), (40, 31)]), 5.0, 3, 1.4)  # open jaw
part(Mask().poly([(46, 27), (58, 25.5), (55, 32), (47, 30)]), -3, 0, 0.5)  # mouth cavity
part(Mask().poly([(38, 18), (28, 12), (31, 17), (29, 20), (37, 23)]), 4.6, 2, 1.0)  # ear
part(Mask().bezier((40, 15), (34, 12), (31, 3), 1.8, 0.4), 6.4, 3, 0.7)  # horns
part(Mask().bezier((45, 13), (42, 7), (43, 1), 1.5, 0.4), 7.0, 3, 0.7)
part(Mask().limb([(45, 17), (53, 18.5)], 1.3, 0.9), 7.6, 2, 0.5)  # heavy brow ridge
DY = 0
tail = (Mask().bezier((16, 58), (3, 54), (3, 70), 2.4, 1.8).bezier((3, 70), (2, 80), (3, 88), 1.8, 1.2)
        .bezier((3, 88), (4, 94), (9, 93), 1.2, 0.8)
        .poly([(8, 90.5), (12.5, 92), (9, 96.5), (9.5, 93)]))
part(tail, 4.4, 3.5, 0.9)


def render():
    tone = np.zeros((H, W))
    owner = np.full((H, W), -1)
    for i, (m, base, relief, blur) in enumerate(parts):
        a = m.array()
        h = dome(m, blur)
        gy, gx = np.gradient(h)
        n = np.dstack([-gx * relief, -gy * relief, np.ones_like(h)])
        n /= np.linalg.norm(n, axis=2, keepdims=True)
        lit = n @ LIGHT
        t = base + (lit - 0.6) * 9
        tone[a] = t[a]
        owner[a] = i

    # selective inner outline where a front part overlaps a back one; cast shadow below/right of front parts
    for dy, dx in [(-1, 0), (1, 0), (0, 1), (0, -1)]:
        sh = np.roll(np.roll(owner, dy, 0), dx, 1)
        tone[(owner >= 0) & (sh > owner)] -= 2.6
    for dy, dx in [(-2, 0), (-1, 1), (-2, 1), (-3, 0)]:
        sh = np.roll(np.roll(owner, dy, 0), dx, 1)
        tone[(owner >= 0) & (sh > owner)] -= 0.9
    # rim light on upper-left edges
    for dy, dx in [(1, 0), (0, 1), (1, 1)]:
        sh = np.roll(np.roll(owner, dy, 0), dx, 1)
        tone[(owner >= 0) & (sh < owner)] += 1.3

    q = np.clip(np.round(tone), 0, 9).astype(int)
    q[owner < 0] = -1
    # orphan cleanup: a lone pixel takes the colour shared by 3+ of its 4 neighbours
    for _ in range(2):
        out = q.copy()
        for y in range(1, H - 1):
            for x in range(1, W - 1):
                if q[y, x] < 0:
                    continue
                nb = [q[y - 1, x], q[y + 1, x], q[y, x - 1], q[y, x + 1]]
                if q[y, x] not in nb:
                    vals, counts = np.unique([v for v in nb if v >= 0], return_counts=True)
                    if len(counts) and counts.max() >= 3:
                        out[y, x] = vals[counts.argmax()]
        q = out

    rgb = np.zeros((H, W, 3), dtype=np.uint8)
    alpha = q >= 0
    pal = np.array(RAMP, dtype=np.uint8)
    rgb[alpha] = pal[q[alpha]]

    def px(x, y, c):
        if 0 <= x < W and 0 <= y < H:
            rgb[y, x] = c
            alpha[y, x] = True

    def D(x, y, dy=0):  # design units -> pixel
        return int(round(x * K)), int(round((y + OY + dy) * K))

    figure = alpha.copy()
    plinth_px = px

    def px(x, y, c):  # plinth draws only behind the figure
        if 0 <= x < W and 0 <= y < H and not figure[y, x]:
            plinth_px(x, y, c)

    # ---- corbel plinth (pixel units, below TOP)
    rng = np.random.default_rng(5)
    for y in range(TOP, H):
        for x in range(W):
            if y < TOP + 7:  # moulded cap, overhanging
                if 1 <= x <= W - 2:
                    t = 7 if y == TOP else (6 if y < TOP + 3 else (5 if y < TOP + 6 else 2))
                    if x == 1:
                        t = min(t + 1, 8)
                    px(x, y, RAMP[t])
            elif y < H - 6:  # block
                if 8 <= x <= W - 9:
                    t = 5 if x < 11 else (3 if x > W - 12 else 4)
                    px(x, y, RAMP[t])
            else:  # base ledge
                if 3 <= x <= W - 4:
                    px(x, y, RAMP[6 if y == H - 6 else 4])
    # mortar joint + blocks
    for x in range(8, W - 8):
        px(x, TOP + 13, RAMP[2])
    for y in range(TOP + 7, TOP + 13):
        px(24, y, RAMP[2]); px(66, y, RAMP[2])
    # contact shadow under the figure on the cap
    for x in range(W):
        if owner[TOP - 1, x] >= 0:
            px(x, TOP, RAMP[4])
    # carved lancet niche with a candle
    cx = W // 2
    for y in range(TOP + 7, H - 6):
        for x in range(cx - 7, cx + 8):
            dx = abs(x - cx + 0.5)
            top = TOP + 8 + 5 * (dx / 7) ** 1.6
            if dx <= 7 and y >= top:
                px(x, y, RAMP[1] if x >= cx else RAMP[2])
            elif dx <= 8 and abs(y - top) < 1 and y >= TOP + 8:
                px(x, y, RAMP[7] if x < cx else RAMP[5])
    for y in range(H - 12, H - 6):
        px(cx - 1, y, RAMP[8]); px(cx, y, RAMP[7])
    px(cx - 1, H - 14, AMBER); px(cx, H - 14, AMBER); px(cx - 1, H - 13, EMBER); px(cx, H - 13, AMBER)
    px(cx, H - 15, AMBER)
    for (x, y) in [(cx - 2, H - 13), (cx + 1, H - 13), (cx - 2, H - 12), (cx + 1, H - 12)]:
        px(x, y, hx("5a3a2a"))  # warm glow on the niche walls
    # cracks
    for x, y in [(14, TOP + 15), (15, TOP + 16), (15, TOP + 17), (16, TOP + 18), (73, TOP + 9), (74, TOP + 10),
                 (74, TOP + 11)]:
        px(x, y, RAMP[1])
    # moss along the base ledge and in the cap's corners
    for x in range(3, W - 3):
        r = rng.random()
        if r < 0.55:
            px(x, H - 6, MOSS[int(r * 5) % 3])
            if r < 0.2:
                px(x, H - 7, MOSS[0])

    # dark seam wherever the figure (tail, claws, feet) overlaps the stone
    for dy, dx in [(1, 0), (-1, 0), (0, 1), (0, -1)]:
        nb = np.roll(np.roll(figure, dy, 0), dx, 1)
        seam = nb & ~figure & alpha
        seam[:TOP, :] = False
        rgb[seam] = OUTLINE
    px = plinth_px

    # ---- face details (design units -> pixels)
    for xd, yd, down in [(50, 26.6, 1), (55.5, 26.0, 1), (51.5, 30.8, -1), (54.5, 31.6, -1)]:  # two upper fangs, one lower
        x, y = D(xd, yd, 5)
        px(x, y, RAMP[9]); px(x, y + down, RAMP[8]); px(x, y + 2 * down, RAMP[7])
    x, y = D(58, 22, 5)
    px(x, y, RAMP[1]); px(x - 1, y, RAMP[2])  # nostril
    ex, ey = D(48.6, 19.6, 5)
    for x, y, c in [(ex, ey, AMBER), (ex + 1, ey, AMBER), (ex + 2, ey, EMBER), (ex - 1, ey, EMBER),
                    (ex, ey + 1, EMBER), (ex + 1, ey + 1, EMBER)]:
        px(x, y, c)
    for x in range(ex - 2, ex + 4):  # socket shadow under the brow
        px(x, ey - 1, RAMP[1])
    # claws hooking over the cap edge
    for xd in (50, 53, 56):
        x, y = D(xd, 78)
        px(x, y + 1, RAMP[8]); px(x + 1, y + 2, RAMP[7]); px(x + 1, y + 3, RAMP[5])
    for xd in (21, 26, 31, 36):
        x, y = D(xd, 78)
        px(x, y - 1, RAMP[8])

    # outer outline
    a = np.pad(alpha, 1)
    edge = np.zeros_like(a)
    for dy, dx in [(1, 0), (-1, 0), (0, 1), (0, -1)]:
        edge |= np.roll(np.roll(a, dy, 0), dx, 1)
    edge = (edge & ~a)[1:-1, 1:-1]
    rgb[edge] = OUTLINE
    alpha |= edge
    return Image.fromarray(np.dstack([rgb, np.where(alpha, 255, 0).astype(np.uint8)]), "RGBA")


left = render()
left.save(os.path.join(OUT, "HotbarSideLeft.png"))
left.transpose(Image.Transpose.FLIP_LEFT_RIGHT).save(os.path.join(OUT, "HotbarSideRight.png"))
left.resize((W * 5, H * 5), Image.Resampling.NEAREST).save(os.path.join(OUT, "Preview_SideZoom.png"))
print("ok", left.size)
