"""Composite mockup of the square hotbar: 5 item slots | 5 menu buttons, plus state strip.
Run: py -3.14 preview_tiles.py [out.png]"""
import json
import sys
from pathlib import Path
from PIL import Image

UI = Path(__file__).resolve().parent.parent
L = json.loads((UI / "TileLayout.json").read_text())
GAP, SLOT_Y, ROWS, PAD, SCALE = L["gap"], L["slotY"], L["rows"], 8, 4
load = lambda n: Image.open(UI / f"{n}.png").convert("RGBA")

panel = load("HotbarPanel")
slot, sel = load("Slot"), load("SlotSelected")
btn, hov, prs = load("ButtonSlot"), load("ButtonSlotHover"), load("ButtonSlotPressed")
icons = [load(f"Icon{n}") for n in ("Build", "Inventory", "Professions", "Home", "Settings")]
tw, th = slot.size
pw, ph = panel.size

w, h = PAD * 2 + pw, PAD * 2 + ph
img = Image.new("RGBA", (w, h), (74, 110, 52, 255))
img.alpha_composite(panel, (PAD, PAD))
for r, (tile_for, icon_for) in enumerate((
    (lambda i: sel if i == 1 else slot, lambda i: None),
    (lambda i: hov if i == 0 else btn, lambda i: icons[i]),
)):
    for i in range(5):
        x, y = PAD + ROWS[r] + i * (tw + GAP), PAD + SLOT_Y
        img.alpha_composite(tile_for(i), (x, y))
        if icon_for(i):
            img.alpha_composite(icon_for(i), (x + 5, y + 5))

out = Path(sys.argv[1]) if len(sys.argv) > 1 else UI / "Preview_Tiles.png"
img.resize((w * SCALE, h * SCALE), Image.Resampling.NEAREST).save(out)
print(out)
