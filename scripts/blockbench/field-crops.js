// Builds the Field Crops Blockbench project: pixel-art PLANES (zero-thickness cubes) using
// art/crops/atlas.png, plus a few rectangular prisms (carrot tops, potatoes).
// 1 unit = 1 sprite pixel; a 16 px sprite is 16 units. Each "<Crop><Stage>" group is one plant,
// laid out side by side (group origin = plant base centre). Exported by scripts/export-field-crops.py.
// Run in Blockbench: fetch(file).then(t => new Function('params', t)({ atlas: '<abs path>' }))
const ATLAS = params.atlas
const CROPS = ['Wheat', 'Carrot', 'Potato']
// Prism colour swatches in the atlas (4x4 px each, x = 48 + i%4*4, y = floor(i/4)*4)
const SW = { orange: 0, rust: 1, tan: 2, potato: 3, dirt: 4, leaf: 5 }

Undo.initEdit({ outliner: true, elements: [], textures: [] })
;[...Cube.all].forEach((c) => c.remove())
;[...Group.all].forEach((g) => g.remove())
;[...Texture.all].forEach((t) => t.remove())
Project.texture_width = 64
Project.texture_height = 48
const tex = new Texture({ name: 'atlas' }).fromPath(ATLAS).add(false)

const out = []
// A vertical sprite plane: 16 px wide, rotated `ry` degrees about Y, tilted `rx` (lean outward)
function plane(group, ox, crop, stage, ry, opt = {}) {
	const w = opt.w ?? 16
	const h = opt.h ?? 16
	const dx = opt.dx ?? 0
	const dz = opt.dz ?? 0
	const u = (stage - 1) * 16
	const v = CROPS.indexOf(crop) * 16
	const c = new Cube({
		name: `Plane ${crop}${stage}`,
		from: [ox + dx - w / 2, 0, dz],
		to: [ox + dx + w / 2, h, dz],
		origin: [ox + dx, 0, dz],
		rotation: [opt.rx ?? 0, ry, 0],
	}).addTo(group).init()
	for (const f of ['east', 'west', 'up', 'down']) c.faces[f].texture = null
	for (const f of ['north', 'south']) {
		c.faces[f].texture = tex.uuid
		c.faces[f].uv = [u, v, u + 16, v + 16]
	}
	out.push(c)
}
// A rectangular prism in one swatch colour, centred on (x, z) in the plant's frame
function prism(group, ox, swatch, size, pos, ry = 0) {
	const i = SW[swatch]
	const su = 48 + (i % 4) * 4
	const sv = Math.floor(i / 4) * 4
	const [sx, sy, sz] = size
	const [px, py, pz] = pos
	const c = new Cube({
		name: `Prism ${swatch}`,
		from: [ox + px - sx / 2, py, pz - sz / 2],
		to: [ox + px + sx / 2, py + sy, pz + sz / 2],
		origin: [ox + px, py + sy / 2, pz],
		rotation: [0, ry, 0],
	}).addTo(group).init()
	for (const f in c.faces) {
		c.faces[f].texture = tex.uuid
		c.faces[f].uv = [su + 1, sv + 1, su + 3, sv + 3]
	}
	out.push(c)
}

let slot = 0
for (const crop of CROPS) {
	for (let stage = 1; stage <= 3; stage++) {
		const ox = slot++ * 24
		const g = new Group({ name: `${crop}${stage}`, origin: [ox, 0, 0] }).addTo().init()
		if (crop === 'Wheat') {
			// Dense stalks: three planes in a hash, 60 degrees apart
			for (const ry of [0, 60, -60]) plane(g, ox, crop, stage, ry)
		} else if (crop === 'Carrot') {
			// Crossed fronds, plus orange carrot shoulders poking out of the soil once ripe
			plane(g, ox, crop, stage, 45)
			plane(g, ox, crop, stage, -45)
			if (stage === 3) {
				prism(g, ox, 'orange', [3, 2, 3], [0, -1, 0])
				prism(g, ox, 'rust', [2, 1, 2], [0, 1, 0])
				prism(g, ox, 'orange', [2, 2, 2], [4, -1, 2], 30)
			}
		} else {
			// Low bush: crossed planes plus two outward-leaning planes; potatoes at the base when ripe
			plane(g, ox, crop, stage, 45)
			plane(g, ox, crop, stage, -45)
			if (stage >= 2) {
				plane(g, ox, crop, stage, 0, { rx: -25, h: 12, dz: -2 })
				plane(g, ox, crop, stage, 180, { rx: -25, h: 12, dz: 2 })
			}
			if (stage === 3) {
				prism(g, ox, 'potato', [3, 2, 3], [-4, 0, 3], 20)
				prism(g, ox, 'tan', [2, 2, 2], [4, 0, -3], -35)
				prism(g, ox, 'potato', [2, 1.5, 3], [3, 0, 4], 60)
			}
		}
	}
}
Undo.finishEdit('Field crop planes', { outliner: true, elements: out, textures: [tex] })
Canvas.updateAll()
return { groups: Group.all.length, cubes: Cube.all.length, planes: out.filter((c) => c.name.startsWith('Plane')).length }
