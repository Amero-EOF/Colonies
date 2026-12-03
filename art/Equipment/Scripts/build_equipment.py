"""Generate equipment textures, .bbmodel files, OBJ exports and a Studio JSON manifest
from equipment_spec.txt.  Run: py -3 build_equipment.py"""
import json, os, random, base64, io, uuid
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # art/Equipment
SPEC = os.path.join(ROOT, "Scripts", "equipment_spec.txt")
PX = 16  # Blockbench units / texture pixels per stud

# ---------------------------------------------------------------- textures (16x16)
def clamp(c): return tuple(max(0, min(255, int(v))) for v in c)
def shade(c, k): return clamp((c[0] * k, c[1] * k, c[2] * k))

def tex_noise(base, var=0.08, seed=0):
    r = random.Random(seed); im = Image.new("RGBA", (16, 16))
    for y in range(16):
        for x in range(16):
            im.putpixel((x, y), shade(base, 1 + r.uniform(-var, var)) + (255,))
    return im

def tex_grain(base, seed, vertical=True, knot=True):
    r = random.Random(seed); im = tex_noise(base, 0.05, seed)
    for i in range(16):
        if r.random() < 0.35:
            for j in range(16):
                p = (i, j) if vertical else (j, i)
                im.putpixel(p, shade(base, 0.82 + r.uniform(-.04, .04)) + (255,))
    if knot:
        kx, ky = r.randrange(3, 13), r.randrange(3, 13)
        for d in [(0, 0), (1, 0), (0, 1)]:
            im.putpixel((kx + d[0], ky + d[1]), shade(base, 0.62) + (255,))
    return im

def tex_planks(base, seed):
    im = tex_grain(base, seed, vertical=False)
    for y in (0, 5, 10, 15):
        for x in range(16): im.putpixel((x, y), shade(base, 0.6) + (255,))
    r = random.Random(seed)
    for row in range(3):
        x = r.randrange(2, 14)
        for y in range(row * 5 + 1, row * 5 + 5): im.putpixel((x, y), shade(base, 0.65) + (255,))
    return im

def tex_cobble(base, seed):
    r = random.Random(seed); im = Image.new("RGBA", (16, 16), shade(base, 0.55) + (255,))
    for _ in range(9):
        x0, y0, w, h = r.randrange(0, 13), r.randrange(0, 13), r.randrange(3, 7), r.randrange(3, 6)
        k = r.uniform(0.85, 1.15)
        for y in range(y0, min(16, y0 + h)):
            for x in range(x0, min(16, x0 + w)):
                edge = y == y0 or x == x0
                im.putpixel((x, y), shade(base, k * (1.12 if edge else 1) + r.uniform(-.04, .04)) + (255,))
        for y in range(y0, min(16, y0 + h)): im.putpixel((min(15, x0 + w - 1), y), shade(base, k * 0.8) + (255,))
    return im

def tex_metal(base, seed, patina=None, rivets=False):
    r = random.Random(seed); im = tex_noise(base, 0.05, seed)
    for x in range(16): im.putpixel((x, 0), shade(base, 1.25) + (255,)); im.putpixel((x, 15), shade(base, 0.7) + (255,))
    for y in range(16): im.putpixel((0, y), shade(base, 1.15) + (255,)); im.putpixel((15, y), shade(base, 0.75) + (255,))
    for _ in range(4):  # highlight streaks
        y = r.randrange(2, 14); x0 = r.randrange(1, 9)
        for x in range(x0, x0 + r.randrange(3, 7)): im.putpixel((x, y), shade(base, 1.2) + (255,))
    if patina:
        for _ in range(14):
            x, y = r.randrange(1, 15), r.randrange(1, 15)
            im.putpixel((x, y), shade(patina, r.uniform(.9, 1.1)) + (255,))
            if r.random() < .5: im.putpixel((min(15, x + 1), y), shade(patina, .95) + (255,))
    if rivets:
        for p in [(2, 2), (13, 2), (2, 13), (13, 13)]:
            im.putpixel(p, shade(base, 1.4) + (255,)); im.putpixel((p[0] + 1, p[1] + 1), shade(base, .55) + (255,))
    return im

def tex_wool(base, seed):
    r = random.Random(seed); im = tex_noise(base, 0.04, seed)
    for _ in range(22):  # curls
        x, y = r.randrange(0, 15), r.randrange(0, 15)
        im.putpixel((x, y), shade(base, 1.08) + (255,)); im.putpixel((x + 1, y + 1), shade(base, 0.86) + (255,))
    return im

def tex_leather(base, seed, stitch=True):
    im = tex_noise(base, 0.07, seed)
    if stitch:
        for i in range(1, 15, 3):
            for p in [(i, 1), (i, 14), (1, i), (14, i)]: im.putpixel(p, (226, 196, 140, 255))
    return im

def tex_bone(base, seed):
    r = random.Random(seed); im = tex_noise(base, 0.05, seed)
    for _ in range(3):
        x, y = r.randrange(2, 14), r.randrange(2, 14)
        for i in range(r.randrange(2, 5)):
            im.putpixel((min(15, x + i), min(15, y + (i % 2))), shade(base, 0.72) + (255,))
    for x in range(16): im.putpixel((x, 15), shade(base, 0.8) + (255,))
    return im

def tex_bricks(base, mortar, seed):
    r = random.Random(seed); im = Image.new("RGBA", (16, 16), mortar + (255,))
    for row in range(4):
        off = 0 if row % 2 == 0 else 4
        for b in range(-1, 3):
            x0 = b * 8 + off; k = r.uniform(0.88, 1.12)
            for y in range(row * 4, row * 4 + 3):
                for x in range(max(0, x0), min(16, x0 + 7)):
                    im.putpixel((x, y), shade(base, k * (1.1 if y == row * 4 else 1) + r.uniform(-.03, .03)) + (255,))
    return im

def tex_twine(base, seed):
    im = tex_noise(base, 0.05, seed)
    for y in range(16):
        for x in range(16):
            if (x + y) % 4 == 0: im.putpixel((x, y), shade(base, 0.7) + (255,))
    return im

TEX = {
    "wood": tex_grain((122, 84, 50), 1),
    "darkwood": tex_grain((84, 56, 34), 2),
    "grip": tex_twine((96, 62, 38), 3),          # leather wrap
    "twine": tex_twine((176, 150, 98), 4),
    "woodhead": tex_planks((156, 112, 66), 5),
    "stone": tex_cobble((128, 128, 128), 6),
    "copper": tex_metal((206, 116, 64), 7, patina=(86, 168, 140)),
    "patina": tex_metal((78, 156, 130), 8, patina=(196, 112, 62)),
    "iron": tex_metal((150, 150, 158), 9, rivets=True),
    "wool": tex_wool((236, 226, 200), 10),
    "wooldark": tex_wool((200, 180, 146), 11),
    "leather": tex_leather((128, 80, 46), 12),
    "leatherdark": tex_leather((86, 52, 30), 13),
    "planks": tex_planks((170, 124, 74), 14),
    "bone": tex_bone((232, 226, 204), 15),
    "boneplate": tex_bone((196, 186, 160), 16),
    "clay": tex_bricks((178, 92, 58), (120, 80, 62), 17),
    "clayband": tex_metal((92, 76, 70), 18, rivets=True),
    "copperplate": tex_metal((206, 116, 64), 19, patina=(86, 168, 140), rivets=True),
}
# texture approximations for Studio when no image upload is available
AVG = {}
for n, im in TEX.items():
    px = list(im.getdata()); AVG[n] = [round(sum(p[i] for p in px) / len(px)) for i in range(3)]
RBX_MAT = {"wood": "Wood", "darkwood": "Wood", "grip": "Fabric", "twine": "Fabric", "woodhead": "WoodPlanks",
           "stone": "Cobblestone", "copper": "Metal", "patina": "CorrodedMetal", "iron": "Metal", "wool": "Fabric",
           "wooldark": "Fabric", "leather": "Leather", "leatherdark": "Leather", "planks": "WoodPlanks", "bone": "Limestone",
           "boneplate": "Limestone", "clay": "Brick", "clayband": "Metal", "copperplate": "Metal"}

# ---------------------------------------------------------------- spec
TOOL_TIERS = {"Wooden": {"head": "woodhead", "trim": "darkwood"},
              "Stone": {"head": "stone", "trim": "twine"},
              "Copper": {"head": "copper", "trim": "patina"}}
TOOL_ROLE = {"grip": "grip", "handle": "wood"}
ARMOR_MAT = {"Wool": ("wool", "wooldark"), "Leather": ("leather", "leatherdark"), "Wooden": ("planks", "darkwood"),
             "Bone": ("boneplate", "bone"), "ReinforcedClay": ("clay", "clayband"), "Copper": ("copperplate", "patina")}
TEXNAMES = set(TEX)

tools, armor_base, armor_extra = {}, {}, {}
for line in open(SPEC):
    t = line.split()
    if not t or t[0].startswith("#"): continue
    if t[0] == "T":
        tools.setdefault(t[1], []).append((t[2], t[3], list(map(float, t[4:10]))))
    elif t[0] == "A":
        armor_base.setdefault(t[1], []).append((t[2], t[3], t[4], list(map(float, t[5:11])), len(t) > 11))
    elif t[0] == "E":
        armor_extra.setdefault((t[1], t[2]), []).append((t[3], t[4], t[5], list(map(float, t[6:12])), len(t) > 12))

def mirror(name, bp, box):
    x0, y0, z0, x1, y1, z1 = box
    return name.replace("Right", "Left"), bp.replace("Right", "Left"), [-x1, y0, z0, -x0, y1, z1]

items = {}  # id -> {"kind", "parts":[{name,tex,bp,box}]}
for tier, tt in TOOL_TIERS.items():
    for typ, parts in tools.items():
        ps = []
        for role, name, box in parts:
            tex = TOOL_ROLE.get(role) or tt[role]
            ps.append({"name": name, "tex": tex, "box": box})
        items[tier + typ] = {"kind": "Tool", "parts": ps}
for mat, (main, acc) in ARMOR_MAT.items():
    for slot in ("Helmet", "Chestplate", "Leggings", "Boots"):
        ps = []
        for role, bp, name, box, m in armor_base[slot] + armor_extra.get((mat, slot), []):
            tex = {"main": main, "accent": acc}.get(role, role)
            assert tex in TEXNAMES, tex
            ps.append({"name": name, "tex": tex, "bp": bp, "box": box})
            if m:
                n2, b2, bx2 = mirror(name, bp, box); ps.append({"name": n2, "tex": tex, "bp": b2, "box": bx2})
        items[mat + slot] = {"kind": "Armor", "parts": ps}

# ---------------------------------------------------------------- writers
FACES = {"north": (0, 1, 2), "south": (0, 1, 2), "east": (2, 1, 0), "west": (2, 1, 0), "up": (0, 2, 1), "down": (0, 2, 1)}

def face_uv(box, face, seed):
    sx, sy, sz = (box[3] - box[0]) * PX, (box[4] - box[1]) * PX, (box[5] - box[2]) * PX
    w, h = {"north": (sx, sy), "south": (sx, sy), "east": (sz, sy), "west": (sz, sy), "up": (sx, sz), "down": (sx, sz)}[face]
    w, h = max(1, min(16, round(w))), max(1, min(16, round(h)))
    r = random.Random(seed); u, v = r.randint(0, 16 - w), r.randint(0, 16 - h)
    return [u, v, u + w, v + h]

def png_b64(im):
    b = io.BytesIO(); im.save(b, "PNG"); return "data:image/png;base64," + base64.b64encode(b.getvalue()).decode()

def write_bbmodel(iid, item, path):
    used = sorted({p["tex"] for p in item["parts"]}); tidx = {n: i for i, n in enumerate(used)}
    textures = [{"path": "", "name": n + ".png", "folder": "", "namespace": "", "id": str(i), "width": 16, "height": 16,
                 "uv_width": 16, "uv_height": 16, "particle": False, "render_mode": "default", "render_sides": "auto",
                 "frame_time": 1, "frame_order_type": "loop", "frame_order": "", "frame_interpolate": False,
                 "visible": True, "internal": True, "saved": True, "uuid": str(uuid.uuid4()), "source": png_b64(TEX[n])}
                for i, n in enumerate(used)]
    els, groups = [], {}
    for k, p in enumerate(item["parts"]):
        b = [v * PX for v in p["box"]]
        u = str(uuid.uuid4())
        els.append({"name": p["name"], "box_uv": False, "rescale": False, "locked": False, "render_order": "default",
                    "allow_mirror_modeling": True, "from": b[:3], "to": b[3:], "autouv": 0, "color": k % 8,
                    "origin": [0, 0, 0], "faces": {f: {"uv": face_uv(p["box"], f, k * 7 + i), "texture": tidx[p["tex"]]}
                                                   for i, f in enumerate(FACES)}, "type": "cube", "uuid": u})
        groups.setdefault(p.get("bp", "Handle" if p["name"] == "Handle" else iid), []).append(u)
    outliner = [{"name": g, "origin": [0, 0, 0], "color": 0, "uuid": str(uuid.uuid4()), "export": True,
                 "isOpen": False, "locked": False, "visibility": True, "autouv": 0, "children": ch}
                for g, ch in groups.items()]
    d = {"meta": {"format_version": "5.0", "model_format": "free", "box_uv": False}, "name": iid,
         "model_identifier": "", "visible_box": [1, 1, 0], "variable_placeholders": "", "variable_placeholder_buttons": [],
         "timeline_setups": [], "unhandled_root_fields": {}, "resolution": {"width": 16, "height": 16},
         "elements": els, "outliner": outliner, "textures": textures}
    json.dump(d, open(path, "w"))

def write_obj(iid, item, objpath):
    """OBJ in studs (Roblox import scale 1:1), Roblox axes (+Y up, front -Z), one material per texture."""
    used = sorted({p["tex"] for p in item["parts"]})
    base = os.path.splitext(objpath)[0]; mtl = os.path.basename(base) + ".mtl"
    L = ["mtllib " + mtl]; vi = 1; vti = 1
    for p in item["parts"]:
        x0, y0, z0, x1, y1, z1 = p["box"]
        L.append("o " + p["name"])
        corners = [(x, y, z) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)]
        for c in corners: L.append("v %.4f %.4f %.4f" % c)
        L += ["vt 0 0", "vt 1 0", "vt 1 1", "vt 0 1"]
        L.append("usemtl " + p["tex"])
        quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
        for q in quads:
            L.append("f " + " ".join("%d/%d" % (vi + a, vti + j) for j, a in enumerate(q)))
        vi += 8; vti += 4
    open(objpath, "w").write("\n".join(L) + "\n")
    M = []
    for n in used:
        M += ["newmtl " + n, "Kd 1 1 1", "map_Kd ../Textures/%s.png" % n, ""]
    open(base + ".mtl", "w").write("\n".join(M))

os.makedirs(os.path.join(ROOT, "Textures"), exist_ok=True)
for n, im in TEX.items(): im.save(os.path.join(ROOT, "Textures", n + ".png"))
manifest = {"textures": {n: {"rgb": AVG[n], "mat": RBX_MAT[n]} for n in TEX}, "items": {}}
for iid, item in items.items():
    sub = "Tools" if item["kind"] == "Tool" else "Armor"
    write_bbmodel(iid, item, os.path.join(ROOT, sub, iid + ".bbmodel"))
    write_obj(iid, item, os.path.join(ROOT, "Export", iid + ".obj"))
    manifest["items"][iid] = {"kind": item["kind"], "parts": [[p["name"], p["tex"], p.get("bp", ""), [round(v, 4) for v in p["box"]]] for p in item["parts"]]}
json.dump(manifest, open(os.path.join(ROOT, "Export", "equipment_manifest.json"), "w"), separators=(",", ":"))
print(len(items), "items;", sum(len(i["parts"]) for i in items.values()), "parts;", len(TEX), "textures")
