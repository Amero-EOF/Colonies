# Rebuild hotbar pieces from Canva-generated illustrations (art/UI/src/*.png) as pixel art.
# Run from art/UI: py -3.14 Scripts/hud_canva.py
# Writes Slot/SlotSelected/ButtonSlot/ButtonSlotHover/ButtonSlotPressed/HotbarBar into art/UI/canva/
# (the live files are untouched) plus Preview_CanvaHud.png assembled with HotbarLayout.json.
import json
import os

import numpy as np
from PIL import Image, ImageEnhance

from pixelize import pixelize

UI = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SRC = os.path.join(UI, "src")
OUT = os.path.join(UI, "canva")
os.makedirs(OUT, exist_ok=True)
L = json.load(open(os.path.join(UI, "HotbarLayout.json")))
SW, SH = L["slot"]
BW, BH = L["size"]


def save(img, name):
    img.save(os.path.join(OUT, name + ".png"))
    return img


def recolor_outline(img, rgb):
    # only the outer 1px ring (opaque pixels touching transparency), not dark interior pixels
    a = np.asarray(img).copy()
    op = np.pad(a[..., 3] > 0, 1)
    ring = (op & ~(op & np.roll(op, 1, 0) & np.roll(op, -1, 0) & np.roll(op, 1, 1) & np.roll(op, -1, 1)))[1:-1, 1:-1]
    a[ring, :3] = rgb
    return Image.fromarray(a, "RGBA")


def shade(img, f):
    a = np.asarray(img).copy()
    rgb = Image.fromarray(a[..., :3])
    a[..., :3] = np.asarray(ImageEnhance.Brightness(rgb).enhance(f))
    return Image.fromarray(a, "RGBA")


slot = save(pixelize(os.path.join(SRC, "slot.png"), SW, SH, colors=16, smooth=0, stretch=True), "Slot")
save(recolor_outline(slot, (178, 115, 242)), "SlotSelected")
btn = save(pixelize(os.path.join(SRC, "button.png"), SW, SH, colors=12, smooth=0, stretch=True), "ButtonSlot")
save(shade(btn, 1.25), "ButtonSlotHover")
pressed = Image.new("RGBA", (SW, SH))
pressed.alpha_composite(shade(btn, 0.8), (0, 1))
save(pressed, "ButtonSlotPressed")

# Facade: Canva arcade as the wall, old bar's XP track and clock tower kept on top so the layout holds
old = Image.open(os.path.join(UI, "HotbarBar.png")).convert("RGBA")
wall = pixelize(os.path.join(SRC, "frame.png"), BW, BH, colors=16, smooth=5, fill_holes=True, stretch=True)
bar = Image.new("RGBA", (BW, BH))
bar.alpha_composite(wall)
fx, fy, fw, fh = L["xp"]["fill"]
bar.alpha_composite(old.crop((0, fy - 3, BW, fy + fh + 3)), (0, fy - 3))
tower_x0 = L["slotX"][4] + SW
tower_x1 = L["slotX"][5]
bar.alpha_composite(old.crop((tower_x0, 0, tower_x1, BH)), (tower_x0, 0))
save(bar, "HotbarBar")

# Preview: bar + slots + buttons + icons + flipped gargoyles, 3x on a grass-ish ground
icons = ["IconBuild", "IconInventory", "IconProfessions", "IconHome", "IconSettings"]
gl = Image.open(os.path.join(UI, "HotbarSideLeft.png"))
gr = Image.open(os.path.join(UI, "HotbarSideRight.png"))
ov = 6
W = BW + 2 * (gl.width - ov)
H = max(BH, gl.height)
hud = Image.new("RGBA", (W, H), (58, 84, 56, 255))
bx = gl.width - ov
hud.alpha_composite(bar, (bx, H - BH))
xp = Image.open(os.path.join(UI, "XpFill.png")).resize((int(fw * 0.6), fh), Image.Resampling.NEAREST)
hud.alpha_composite(xp, (bx + fx, H - BH + fy))
for i, x in enumerate(L["slotX"]):
    piece = (slot if i != 1 else Image.open(os.path.join(OUT, "SlotSelected.png"))) if i < 5 else btn
    hud.alpha_composite(piece, (bx + x, H - BH + L["slotY"]))
    if i >= 5:
        ic = Image.open(os.path.join(UI, icons[i - 5] + ".png"))
        hud.alpha_composite(ic, (bx + x + L["icon"][0], H - BH + L["slotY"] + L["icon"][1]))
hud.alpha_composite(gl, (0, H - gl.height))
hud.alpha_composite(gr, (W - gr.width, H - gr.height))
hud.resize((W * 3, H * 3), Image.Resampling.NEAREST).save(os.path.join(UI, "Preview_CanvaHud.png"))
print("ok", W, H)
