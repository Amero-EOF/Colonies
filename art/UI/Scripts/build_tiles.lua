-- Hotbar tiles + icons (square layout, no facade). Run:
--   Aseprite.exe -b --script build_tiles.lua
-- Writes Source/<name>.aseprite + <name>.png into art/UI/.
-- Tiles are 43x43 with a 33x33 icon area at (5,5); see TileLayout.json.
local OUT = app.params.out or "D:/Dev/Roblox/Roblox Games/Colonies/art/UI/"

local function hex(h, a)
	return app.pixelColor.rgba(tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16), a or 255)
end
local function rnd(x, y, k)
	local n = (x * 374761393 + y * 668265263 + (k or 0) * 1442695041) % 2147483647
	n = (n ~ (n >> 13)) * 1274126177 % 2147483647
	return (n % 1000) / 1000
end
local BAYER = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }
local function bayer(x, y) return BAYER[(y % 4) * 4 + (x % 4) + 1] / 16 end
local function vnoise(x, y, seed, cell)
	local gx, gy = x / cell, y / cell
	local x0, y0 = math.floor(gx), math.floor(gy)
	local fx, fy = gx - x0, gy - y0
	fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
	local a = rnd(x0, y0, seed) + (rnd(x0 + 1, y0, seed) - rnd(x0, y0, seed)) * fx
	local b = rnd(x0, y0 + 1, seed) + (rnd(x0 + 1, y0 + 1, seed) - rnd(x0, y0 + 1, seed)) * fx
	return a + (b - a) * fy
end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function save(name, w, h, get)
	local spr = Sprite(w, h, ColorMode.RGB)
	local img = spr.cels[1].image
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local c = get(x, y)
			if c then img:drawPixel(x, y, c) end
		end
	end
	spr:saveAs(OUT .. "Source/" .. name .. ".aseprite")
	spr:saveCopyAs(OUT .. name .. ".png")
	spr:close()
end

------------------------------------------------------------------ tiles
local W, H, IN = 43, 43, 5 -- tile size, frame thickness (icon area 33x33 at IN,IN)
local STONE = { hex("0e0c10"), hex("1a171d"), hex("26222b"), hex("332e39"), hex("413b48"),
	hex("504958"), hex("615a6a"), hex("756d7e"), hex("8c8496"), hex("a69eae") }
local K = hex("121014")
local IRON = { hex("17141b"), hex("2a2630"), hex("443e4c"), hex("6a6474") }
local GOLD = { hex("5a3410"), hex("9c6224"), hex("e0a040"), hex("f8dc8a") }
local EMBER = { hex("6e3418"), hex("c06a26"), hex("f0b44a") }

-- distance to the tile edge with 2px chamfered corners (nil = outside)
local function depth(x, y)
	local cx, cy = math.min(x, W - 1 - x), math.min(y, H - 1 - y)
	if cx + cy < 2 then return nil end
	local d = math.min(cx, cy)
	if cx + cy < 2 + d * 2 then d = math.max(0, cx + cy - 2 - d) end
	return math.min(d, cx, cy)
end
local function lit(x, y) return x + y < W - 1 end -- light from top-left

-- frame stones: each side split into 3 blocks, mortar joints between them
local function block(x, y)
	local cx, cy = math.min(x, W - 1 - x), math.min(y, H - 1 - y)
	if cy <= cx then -- top/bottom band
		return (y < H / 2 and 0 or 10) + (x < 15 and 0 or (x < 28 and 1 or 2)), (x == 14 or x == 28)
	end
	return (x < W / 2 and 20 or 30) + (y < 15 and 0 or (y < 28 and 1 or 2)), (y == 14 or y == 28)
end

-- L-shaped iron (or gold) corner brackets riding on the frame band
local function bracket(x, y)
	local cx, cy = math.min(x, W - 1 - x), math.min(y, H - 1 - y)
	local onArm = (cx <= 8 and cy >= 1 and cy <= 3) or (cy <= 8 and cx >= 1 and cx <= 3)
	if not onArm or cx + cy < 3 then return nil end
	if (cx == 2 and cy == 2) or (cx == 7 and cy == 2) or (cy == 7 and cx == 2) then return "rivet" end
	if cx == 8 or cy == 8 then return "edge" end
	return (cy == 1 or cx == 1) and "top" or "body"
end

-- stone level for semantic shading, textured with value noise + Bayer dither
local function stone(x, y, lv, seed)
	lv = lv + (rnd(x, y, seed) - 0.5) * 0.9 + (vnoise(x, y, seed + 1, 5) - 0.5) * 1.3
		+ (vnoise(x, y, seed + 2, 2) - 0.5) * 0.5
	return STONE[clamp(math.floor(lv + bayer(x, y)), 1, #STONE)]
end

local function frame(x, y, d, raised, pressed, gold, seed)
	local l = lit(x, y)
	if pressed then l = not l end
	local id, joint = block(x, y)
	local off = (rnd(id, 7, seed) - 0.5) * 1.6
	if joint and d >= 1 and d <= 3 then return STONE[2] end
	local b = bracket(x, y)
	if b then
		local R = gold and GOLD or IRON
		if b == "rivet" then return gold and GOLD[4] or IRON[4] end
		if b == "edge" then return R[1] end
		if b == "top" then return l and R[3] or R[2] end
		return R[2]
	end
	local lv
	if raised then
		lv = ({ [1] = l and 9 or 3, [2] = l and 8 or 4, [3] = l and 7 or 5, [4] = l and 7 or 4 })[d]
	else
		lv = ({ [1] = l and 9 or 3, [2] = l and 7.5 or 4.5, [3] = 6 })[d] or 6
	end
	-- chips on the outer corners of each block
	if d == 1 and rnd(x, y, seed + 9) < 0.06 then lv = lv - 2 end
	return stone(x, y, lv + off, seed)
end

local function slot(name, sel)
	local blue = sel and { hex("172c54"), hex("223f72"), hex("335a96"), hex("5f88c4") }
		or { hex("0f1426"), hex("161d36"), hex("1f2a4c"), hex("2e3e6c") }
	local purp = sel and { hex("341a44"), hex("4c2a60"), hex("6a4282"), hex("9468b0") }
		or { hex("170e22"), hex("221532"), hex("321f48"), hex("47306a") }
	save(name, W, H, function(x, y)
		local d = depth(x, y)
		if not d then return nil end
		if d == 0 then return K end
		if d <= 3 then return frame(x, y, d, false, false, sel, 7) end
		if d == 4 then -- recess lip: ember glow when selected
			if sel then return lit(x, y) and EMBER[3] or EMBER[2] end
			return K
		end
		-- icon well: dim stained glass behind leading, darkening toward the bottom
		local wx, wy = x - IN, y - IN
		if wx == 0 or wy == 0 then return sel and hex("2a1a10") or hex("0a090c") end -- inner shadow
		local lead = (wx + wy) % 8 == 0 or (wx - wy) % 8 == 0
		if lead then return sel and hex("1c140e") or hex("09080b") end
		local pa, pb = (wx + wy) // 8, (wx - wy) // 8
		local tones = rnd(pa, pb, 21) < 0.3 and purp or blue
		local i = 2 + (rnd(pa, pb, 22) > 0.7 and 1 or 0) - (rnd(pa, pb, 23) < 0.25 and 1 or 0)
		if wx + wy >= 6 and wx + wy <= 12 then i = i + 1 end -- glare band
		i = i - math.floor((wy / 33) * 1.6 + bayer(x, y) * 0.9)
		if rnd(x, y, 24) < 0.03 then i = i + 1 end
		return tones[clamp(i, 1, 4)]
	end)
end

local function button(name, state)
	local pressed, hover = state == "pressed", state == "hover"
	save(name, W, H, function(x, y)
		local d = depth(x, y)
		if not d then return nil end
		if d == 0 then return K end
		if d <= 4 then
			if hover and d == 4 then return lit(x, y) and EMBER[3] or EMBER[2] end
			return frame(x, y, d, true, pressed, false, 11)
		end
		-- stone face: one smooth slab, faint diagonal grain, darker when pressed
		local base = pressed and 4.6 or (hover and 6.6 or 5.8)
		local wx, wy = x - IN, y - IN
		local lv = base - (wy / 33) * 0.8 + (wx + wy < 14 and 0.4 or 0)
		if pressed and (wx == 0 or wy == 0) then lv = 3 end -- sunk: shadow along top/left
		local c = stone(x, y, lv, 13)
		return c
	end)
end

slot("Slot", false)
slot("SlotSelected", true)
button("ButtonSlot", "normal")
button("ButtonSlotHover", "hover")
button("ButtonSlotPressed", "pressed")

------------------------------------------------------------------ panel
-- One backing bar under both rows (5 item slots | 5 menu buttons): stone rim, timber planks,
-- a sunk socket under each tile, and the town-hall clock tower in the middle as the divider.
local GAP, PADP = 6, 9
local ROW = W * 5 + GAP * 4
local DW, TOP = 27, 33 -- tower width; how far the tower rises above the bar
local PW, PH = PADP * 2 + ROW * 2 + DW, PADP * 2 + H
local CH = TOP + PH
local ROWX = { PADP, PADP + ROW + DW }
local WOOD = { hex("1c1008"), hex("2a180c"), hex("3a2312"), hex("4c2f18"), hex("603d20"), hex("744b28") }

local function bar(x, y) -- y relative to the bar's top edge
	local cx, cy = math.min(x, PW - 1 - x), math.min(y, PH - 1 - y)
	if cx + cy < 3 then return nil end
	local d = math.min(cx, cy, cx + cy - 3)
	local l = (x / PW) + (y / PH) < 1
	if d == 0 then return K end
	if d <= 4 then
		local id = (cy <= cx and x or y + 1000) // 22
		if cy <= cx and x % 22 == 0 then return STONE[2] end
		if cx <= 11 and cy <= 11 and cx + cy >= 4 then -- iron corner plates
			if (cx == 7 and cy == 2) or (cx == 2 and cy == 7) or (cx == 3 and cy == 3) then return IRON[4] end
			if cx == 11 or cy == 11 then return IRON[1] end
			return (cx == 1 or cy == 1) and IRON[3] or IRON[2]
		end
		return stone(x, y, ({ l and 9 or 3, l and 7.5 or 4.5, 6, 5.5 })[d] + (rnd(id, 5, 3) - 0.5) * 1.6, 3)
	end
	if d == 5 then return K end
	if d == 6 then return WOOD[1] end -- shadow under the rim
	local sy = y - PADP
	for _, rx in ipairs(ROWX) do
		local tx = x - rx + 1
		local i, ox = tx // (W + GAP), tx % (W + GAP)
		if i >= 0 and i < 5 and ox <= W + 1 and sy >= -1 and sy <= H then -- tile socket
			return (ox == 0 or sy == -1) and hex("08070a") or hex("0e0c10")
		end
		local gx = (tx - (W + 2)) % (W + GAP)
		if i >= 0 and i < 4 and (gx == 1 or gx == 2) and (sy == 3 or sy == 4 or sy == H - 5 or sy == H - 4) then
			return (gx == 1 and (sy == 3 or sy == H - 5)) and IRON[4] or IRON[2] -- studs between tiles
		end
	end
	local row, py = (y - 5) // 5, (y - 5) % 5
	if py == 4 or (x + row * 37) % 61 == 0 then return WOOD[1] end
	local lv = 3.6 + (rnd(row, (x + row * 37) // 61, 8) - 0.5) * 1.2
		+ (vnoise(x, y * 4, 9, 6) - 0.5) * 1.4 + (py == 0 and 0.8 or 0) - (py == 3 and 0.6 or 0)
	return WOOD[clamp(math.floor(lv + bayer(x, y)), 1, #WOOD)]
end

local function panel(name)
	local g, raised = {}, {}
	for y = 0, PH - 1 do
		for x = 0, PW - 1 do g[(y + TOP) * PW + x] = bar(x, y) end
	end
	local function put(x, y, c)
		if x >= 0 and y >= 0 and x < PW and y < CH then
			g[y * PW + x] = c
			raised[y * PW + x] = true
		end
	end
	local function st(x, y, lv, seed) put(x, y, stone(x, y, lv, seed or 17)) end

	-- clock tower modelled on the town hall: stone shaft with quoins, clock face, timber belfry, red pyramid roof
	local x0 = PADP + ROW
	local x1 = x0 + DW - 1
	local cx = x0 + (DW - 1) / 2
	local BEL1, BEL0 = TOP - 4, TOP - 15
	for y = TOP, CH - 2 do -- shaft: coursed stone with long/short quoins
		for x = x0, x1 do
			local lx = x - x0
			local row, ly = (y - TOP) // 5, (y - TOP) % 5
			local q = row % 2 == 0 and 4 or 2
			local lv
			if lx <= q or lx >= DW - 1 - q then
				lv = (x < cx) and 7.5 or 5.5
				if ly == 4 or lx == q or lx == DW - 1 - q then lv = 2 end
			else
				local off = (row % 2) * 4
				lv = 6 + (rnd((lx + off) // 8, row, 31) - 0.5) * 1.8 + (ly == 0 and 1 or 0)
				if ly == 4 or (lx + off) % 8 == 7 then lv = 2 end
			end
			if x == x0 then lv = 9 elseif x == x1 then lv = 3 end
			st(x, y, lv)
		end
	end
	for y = CH - 6, CH - 2 do -- plinth
		for x = x0 - 2, x1 + 2 do
			st(x, y, y == CH - 6 and 9 or ((x < cx) and 6.5 or 4.5))
		end
	end
	for x = x0 - 2, x1 + 2 do -- cornice under the belfry
		st(x, TOP - 3, 9); st(x, TOP - 2, 7); st(x, TOP - 1, 5)
	end
	for y = BEL0, BEL1 do -- belfry: timber posts, louvers
		for x = x0 + 1, x1 - 1 do
			local lx = x - x0
			local c
			if lx <= 2 or lx >= DW - 3 or (lx >= 12 and lx <= 14) then c = (lx == 1 or lx == 12) and WOOD[6] or WOOD[5]
			elseif (y - BEL0) % 3 == 2 then c = WOOD[5]
			else c = WOOD[1] end
			put(x, y, c)
		end
	end
	for _, bx in ipairs({ x0 + 7, x0 + 19 }) do -- bells
		for y = BEL0 + 3, BEL0 + 8 do
			local hw = 1 + (y - BEL0 - 3) * 0.5
			for x = math.floor(bx - hw), math.ceil(bx + hw) do
				if math.abs(x - bx) <= hw then put(x, y, (x < bx) and GOLD[4] or ((x > bx) and GOLD[2] or GOLD[3])) end
			end
		end
		put(bx, BEL0 + 2, GOLD[2])
	end
	for x = x0 - 1, x1 + 1 do put(x, BEL0 - 1, WOOD[6]); put(x, BEL1, WOOD[3]) end
	local RF = { hex("4a1612"), hex("6e211c"), hex("8a2a22"), hex("a3332b"), hex("c04a3a") }
	local RT, RB = 4, BEL0 - 2
	for y = RT, RB do -- red pyramid roof with overhang
		local hw = (DW / 2 + 3) * (y - RT) / (RB - RT)
		for x = math.floor(cx - hw), math.ceil(cx + hw) do
			local dx = x - cx
			if math.abs(dx) <= hw then
				local lv = ((dx < 0) and 4 or 2.2) + (((y - RT) % 3 == 2) and -1 or 0) + (rnd(x, y, 32) - 0.5) * 0.8
				if math.abs(dx) > hw - 1 then lv = lv + ((dx < 0) and 1 or -0.5) end
				put(x, y, RF[clamp(math.floor(lv + bayer(x, y)), 1, 5)])
			end
		end
	end
	local fx = math.floor(cx + 0.5) -- gold weathervane
	put(fx, RT - 1, GOLD[3]); put(fx, RT - 2, GOLD[4]); put(fx + 1, RT - 2, GOLD[3]); put(fx + 2, RT - 2, GOLD[2]); put(fx, RT - 3, GOLD[4])
	local ccy = TOP + 14 -- clock face
	for y = ccy - 11, ccy + 11 do
		for x = x0, x1 do
			local dx, dy = x - cx, y - ccy
			local r = math.sqrt(dx * dx + dy * dy)
			if r <= 10.6 then
				local c
				if r > 9.6 then c = K
				elseif r > 8.2 then c = (dx + dy < 0) and GOLD[4] or ((dx + dy > 4) and GOLD[2] or GOLD[3])
				elseif r > 7.4 then c = K
				else
					c = (dx + dy > 3) and hex("d8ccb0") or hex("f2ead6")
					-- short hour marks on the rim so the hands stay readable; 12/3/6/9 dark, the rest soft
					local a = math.atan(dy, dx) / (2 * math.pi) * 12
					local tick = a % 1
					if r > 6.2 and (tick < 0.12 or tick > 0.88) then
						c = (math.floor(a + 0.5) % 3 == 0) and K or hex("8d8697")
					end
				end
				put(x, y, c)
			end
		end
	end
	-- hands are not baked in: ClockHands.png is layered over the face in game
	put(fx, ccy, GOLD[3])
	-- tier plaque under the clock: dark inset with a brass frame; the number is a Silkscreen TextLabel in game
	local PL0, PL1, PY0, PY1 = x0 + 6, x1 - 6, ccy + 12, ccy + 21
	for y = PY0, PY1 do
		for x = PL0, PL1 do
			local edge = x == PL0 or x == PL1 or y == PY0 or y == PY1
			local c = edge and ((x == PL0 or y == PY0) and GOLD[4] or GOLD[2]) or hex("0e0c10")
			if (x == PL0 or x == PL1) and (y == PY0 or y == PY1) then c = K end -- clipped corners
			put(x, y, c)
		end
	end
	for x = PL0 + 1, PL1 - 1 do put(x, PY0 + 1, hex("08070a")) end -- inner top shadow
	for y = ccy + 23, CH - 7 do -- arched doorway at the foot
		for x = x0 + 8, x1 - 8 do
			local top = ccy + 23 + math.max(0, (math.abs(x - cx) - 2)) * 1.2
			if y >= top then
				local c = (y <= math.ceil(top) or x == x0 + 8 or x == x1 - 8) and K
					or (((x - x0) % 4 == 0) and WOOD[1] or WOOD[(y % 7 == 0) and 2 or 3])
				put(x, y, c)
			end
		end
	end
	-- outline the tower against the bar/sky, with a 1px drop shadow on the right
	local edge = {}
	for k in pairs(raised) do
		local x, y = k % PW, k // PW
		for _, o in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
			local nx, ny = x + o[1], y + o[2]
			if nx >= 0 and ny >= 0 and nx < PW and ny < CH and not raised[ny * PW + nx] then edge[ny * PW + nx] = true end
		end
	end
	for k in pairs(edge) do
		g[k] = K
		local x, y = k % PW, k // PW
		if y >= TOP + 6 and x > cx and x + 1 < PW and not raised[k + 1] and not edge[k + 1] and g[k + 1] then
			g[k + 1] = WOOD[1]
		end
	end
	save(name, PW, CH, function(x, y) return g[y * PW + x] end)
end
panel("HotbarPanel")

-- ClockHands.png: one sheet of 15x15 frames laid over the clock face (hub at 7,7).
-- Row 0 = minute hand, 12 frames (every 5 min); row 1 = hour hand, 24 frames (every 30 min). 12 o'clock first, clockwise.
local CF, MIN_FRAMES, HOUR_FRAMES = 15, 12, 24
local CLOCK = { PADP + ROW + 6, TOP + 7 } -- frame's top-left inside HotbarPanel
local PLAQUE = { PADP + ROW + 6, TOP + 26, DW - 12, 10 } -- x, y, w, h of the tier plaque
do
	local g = {}
	-- hand from the hub outwards: long thin minute hand, short thick hour hand
	local function hand(ox, oy, len, a, thick)
		local px, py = -math.sin(a) * 0.45, math.cos(a) * 0.45 -- half-pixel sideways for the thick hour hand
		for t = 1, len, 0.2 do
			for _, s in ipairs(thick and { -1, 1 } or { 0 }) do
				local x = math.floor(7 + math.cos(a) * t + px * s + 0.5)
				local y = math.floor(7 + math.sin(a) * t + py * s + 0.5)
				g[(oy + y) * CF * HOUR_FRAMES + ox + x] = K
			end
		end
		g[(oy + 7) * CF * HOUR_FRAMES + ox + 7] = GOLD[3] -- brass hub on top
	end
	for i = 0, MIN_FRAMES - 1 do
		hand(i * CF, 0, 5.6, i / MIN_FRAMES * 2 * math.pi - math.pi / 2, false)
	end
	for i = 0, HOUR_FRAMES - 1 do
		hand(i * CF, CF, 3.6, i / HOUR_FRAMES * 2 * math.pi - math.pi / 2, true)
	end
	save("ClockHands", CF * HOUR_FRAMES, CF * 2, function(x, y) return g[y * CF * HOUR_FRAMES + x] end)
end

------------------------------------------------------------------ icons (33x33)
local S = 33
local P = {
	K = hex("1a1009"),
	s1 = hex("4a525c"), s2 = hex("7a848e"), s3 = hex("aab4bc"), s4 = hex("dfe6ea"),
	w1 = hex("4a2c14"), w2 = hex("6e4524"), w3 = hex("94643a"), w4 = hex("b8844e"),
	l1 = hex("4e2c14"), l2 = hex("7a4520"), l3 = hex("a05e2e"), l4 = hex("c88a50"),
	g1 = hex("7a4e18"), g2 = hex("b07a28"), g3 = hex("e8b848"), g4 = hex("faea9a"),
	p1 = hex("9c7e4c"), p2 = hex("c8aa70"), p3 = hex("e8d3a0"), p4 = hex("faf0d0"),
	r1 = hex("5a1a16"), r2 = hex("8e2a22"), r3 = hex("ba4430"), r4 = hex("de7050"),
	c1 = hex("9a8058"), c2 = hex("cdb688"), c3 = hex("eadcb4"),
	f1 = hex("b8b0a8"), f2 = hex("e4ded6"), f3 = hex("ffffff"),
	glass = hex("f0c060"), glassD = hex("b07a28"),
}

-- canvas helpers: layers painted in order, then 8-neighbour outline
local function icon(name, paint)
	local g = {}
	local function set(x, y, c) if x >= 0 and y >= 0 and x < S and y < S then g[y * S + x] = c end end
	local function get(x, y) return g[y * S + x] end
	paint(set, get)
	local add = {}
	for y = 0, S - 1 do
		for x = 0, S - 1 do
			if not g[y * S + x] then
				for oy = -1, 1 do
					for ox = -1, 1 do
						local nx, ny = x + ox, y + oy
						if nx >= 0 and ny >= 0 and nx < S and ny < S then
							local c = g[ny * S + nx]
							if c and c ~= P.K then add[y * S + x] = true end
						end
					end
				end
			end
		end
	end
	for k in pairs(add) do g[k] = P.K end
	save(name, S, S, function(x, y) return g[y * S + x] end)
end

-- fill a mask with 4-tone ramp: top-left rim lit, bottom-right rim dark, optional gradient fn
local function fill(set, mask, ramp, grad)
	for y = 0, S - 1 do
		for x = 0, S - 1 do
			if mask(x, y) then
				local i = 3
				if grad then i = grad(x, y) end
				if not mask(x - 1, y) or not mask(x, y - 1) then i = i + 1 end
				if not mask(x + 1, y) or not mask(x, y + 1) then i = i - 1 end
				set(x, y, ramp[clamp(math.floor(i), 1, 4)])
			end
		end
	end
end
local function R(p, n) return { P[p .. 1], P[p .. 2], P[p .. 3], P[p .. 4] } end

-- Build: claw hammer, handle bottom-left to top-right. A = x-y (along), B = x+y (across)
icon("IconBuild", function(set)
	local handle = function(x, y)
		local A, B = x - y, x + y
		return B >= 31 and B <= 35 and A >= -24 and A <= 6
	end
	fill(set, handle, R("w"), function(x, y)
		local B, A = x + y, x - y
		local i = B <= 32 and 3.6 or (B >= 35 and 2 or 2.8)
		if A < -14 and (A % 4 == 0 or A % 4 == 1) then i = i - 0.9 end -- leather grip wraps
		return i
	end)
	for _, p in ipairs({ { -15 }, { -19 }, { -23 } }) do end
	local head = function(x, y)
		local A, B = x - y, x + y
		if A < 4 or A > 13 then return false end
		if B >= 37 and B <= 48 then return A >= 3 and A <= 14 end -- striking face, wider
		if B >= 22 and B < 37 then return true end
		if B >= 14 and B < 22 then -- claw: tapers, split down the middle
			if A >= 8 and A <= 9 then return false end
			local t = (22 - B) / 8
			return A >= 4 + t * 2 and A <= 13 - t * 2
		end
		return false
	end
	fill(set, head, R("s"), function(x, y)
		local A, B = x - y, x + y
		local i = A >= 11 and 3.5 or (A <= 5 and 2 or 2.9)
		if B >= 37 and B <= 38 then i = 1.5 end -- seam before the face
		if B >= 46 then i = 2 end
		return i
	end)
end)

-- Inventory: leather satchel with flap, buckle and carry strap
icon("IconInventory", function(set)
	local function rr(x, y, x0, y0, x1, y1, r)
		if x < x0 or x > x1 or y < y0 or y > y1 then return false end
		local cx = x < x0 + r and x0 + r or (x > x1 - r and x1 - r or x)
		local cy = y < y0 + r and y0 + r or (y > y1 - r and y1 - r or y)
		return (x - cx) ^ 2 + (y - cy) ^ 2 <= r * r + 0.5
	end
	local strap = function(x, y)
		local d = ((x - 16) / 9.5) ^ 2 + ((y - 13) / 9) ^ 2
		local d2 = ((x - 16) / 6.5) ^ 2 + ((y - 13) / 6.2) ^ 2
		return y <= 13 and d <= 1 and d2 > 1
	end
	fill(set, strap, R("l"), function() return 2.6 end)
	local body = function(x, y) return rr(x, y, 4, 12, 28, 29, 4) end
	fill(set, body, R("l"), function(x, y) return 2.8 - (y - 12) / 18 * 0.8 end)
	-- stitching just inside the body edge
	for y = 14, 27 do
		for x = 6, 26 do
			if body(x, y) and not (body(x - 2, y) and body(x + 2, y) and body(x, y - 2) and body(x, y + 2))
				and (x + y) % 3 == 0 and y > 20 then
				set(x, y, P.l4)
			end
		end
	end
	local flap = function(x, y)
		if not rr(x, y, 4, 11, 28, 22, 3) then return false end
		if y > 18 then return ((x - 16) / 12) ^ 2 + ((y - 18) / 4.5) ^ 2 <= 1 end
		return true
	end
	fill(set, flap, R("l"), function(x, y) return 3.3 - (y - 11) / 12 end)
	for x = 5, 27 do if flap(x, 21) and not flap(x, 22) or flap(x, 22) and not flap(x, 23) then set(x, 22, P.l1) end end
	-- brass buckle
	local buckle = function(x, y) return x >= 14 and x <= 18 and y >= 19 and y <= 24 end
	for y = 19, 24 do
		for x = 14, 18 do
			local edge = x == 14 or x == 18 or y == 19 or y == 24
			set(x, y, edge and ((x == 14 or y == 19) and P.g4 or P.g2) or P.l1)
		end
	end
	set(16, 21, P.g3); set(16, 22, P.g3)
	local _ = buckle
end)

-- Professions: rolled scroll with a quill
icon("IconProfessions", function(set)
	local paper = function(x, y) return x >= 8 and x <= 24 and y >= 8 and y <= 25 end
	fill(set, paper, R("p"), function(x, y) return 3.2 - (y - 8) / 18 * 0.6 end)
	for _, ly in ipairs({ 12, 15, 18, 21 }) do
		for x = 11, (ly == 21 and 17 or 21) do
			if (x + ly) % 7 ~= 0 then set(x, ly, P.p1) end
		end
	end
	local function roll(y0)
		local m = function(x, y) return x >= 5 and x <= 27 and y >= y0 and y <= y0 + 3 end
		fill(set, m, R("p"), function(x, y) return (y == y0 + 1) and 3.7 or (y == y0 + 3 and 1.6 or 2.6) end)
		for y = y0, y0 + 3 do set(5, y, P.w2); set(27, y, P.w2) end
	end
	roll(5); roll(25)
	-- quill crossing the scroll, bottom-left to top-right
	local quill = function(x, y)
		local A, B = x - y, x + y
		if B < 33 or B > 37 then return false end
		local t = A + 2 -- along
		if t < -8 or t > 30 then return false end
		local half = t < 0 and 0.6 or (t > 22 and (30 - t) / 4 or 2)
		return math.abs(B - 35) <= half
	end
	fill(set, quill, { P.f1, P.f1, P.f2, P.f3 }, function(x, y)
		return (x + y == 35) and 1 or 2.8
	end)
	set(15, 22, P.K); set(14, 23, P.K); set(13, 24, P.g2)
end)

-- Home: half-timbered cottage (town-hall style) with chimney
icon("IconHome", function(set)
	local wall = function(x, y) return x >= 7 and x <= 25 and y >= 16 and y <= 28 end
	fill(set, wall, R("c"), function() return 2.8 end)
	for y = 16, 28 do
		for x = 7, 25 do
			local beam = x == 7 or x == 25 or x == 16 or y == 16 or y == 22 or y == 28
				or (y < 22 and (x - 7 == y - 16 or 25 - x == y - 16))
			if beam then set(x, y, (x == 7 or y == 16) and P.w3 or P.w2) end
		end
	end
	-- door + window
	for y = 23, 28 do for x = 18, 22 do set(x, y, (x == 18 or y == 23) and P.w3 or P.w1) end end
	set(21, 26, P.g3)
	for y = 23, 26 do for x = 10, 13 do
		local frame = x == 10 or x == 13 or y == 23 or y == 26 or x == 11 and false
		set(x, y, frame and P.w2 or ((x == 11 and y == 24) and P.f3 or P.glass))
	end end
	set(12, 25, P.glassD)
	local chimney = function(x, y) return x >= 20 and x <= 23 and y >= 5 and y <= 12 end
	fill(set, chimney, R("r"), function(x, y) return (y % 3 == 0) and 1.5 or 2.6 end)
	local roof = function(x, y)
		if y < 4 or y > 16 then return false end
		local half = (y - 4) * 1.25 + 1
		return math.abs(x - 16) <= half and x >= 3 and x <= 29
	end
	fill(set, roof, R("r"), function(x, y)
		local i = x < 16 and 3.2 or 2.4
		if (y - 4) % 3 == 2 then i = i - 1 end -- shingle rows
		if (y - 4) % 3 ~= 2 and (x + ((y - 4) // 3) * 2) % 4 == 0 then i = i - 0.6 end
		return i
	end)
	for x = 3, 29 do if roof(x, 16) then set(x, 16, P.w1) end end
end)

-- Settings: steel cog with brass hub
icon("IconSettings", function(set)
	local cx, cy = 16, 16
	local cog = function(x, y)
		local dx, dy = x - cx, y - cy
		local r = math.sqrt(dx * dx + dy * dy)
		if r > 14.6 then return false end
		if r <= 10.8 then return r > 4.2 end
		local a = math.atan(dy, dx) / (2 * math.pi) * 8
		local f = a - math.floor(a)
		return f > 0.22 and f < 0.78
	end
	fill(set, cog, R("s"), function(x, y)
		local dx, dy = x - cx, y - cy
		local s = (-dx - dy) / 20
		local r = math.sqrt(dx * dx + dy * dy)
		local i = 2.8 + s * 1.4
		if r > 8.3 and r < 9.3 then i = i - 1 end -- groove ring
		return i
	end)
	local hub = function(x, y)
		local r = math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
		return r <= 6.2 and r > 4.2
	end
	fill(set, hub, R("g"), function(x, y) return 3 + (-(x - cx) - (y - cy)) / 10 end)
end)

-- layout for the UI code
local f = io.open(OUT .. "TileLayout.json", "w")
-- rows: tile i of row r sits at (rows[r] + i*(tile+gap), slotY) inside HotbarPanel.png
f:write(string.format('{"tile":[%d,%d],"icon":[%d,%d],"iconSize":%d,"panel":[%d,%d],"gap":%d,"slotY":%d,"rows":[%d,%d],"tower":[%d,%d],"clock":[%d,%d,%d,%d,%d],"plaque":[%d,%d,%d,%d]}\n',
	W, H, IN, IN, S, PW, CH, GAP, TOP + PADP, ROWX[1], ROWX[2], PADP + ROW, DW,
	CLOCK[1], CLOCK[2], CF, MIN_FRAMES, HOUR_FRAMES, PLAQUE[1], PLAQUE[2], PLAQUE[3], PLAQUE[4]))
f:close()
