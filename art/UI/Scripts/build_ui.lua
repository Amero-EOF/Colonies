-- Builds hotbar UI art. Run: Aseprite.exe -b --script build_ui.lua
-- Outputs .aseprite sources + .png next to art/UI/.
local OUT = app.params.out or "D:/Dev/Roblox/Roblox Games/Colonies/art/UI/"

local function hex(h, a)
	return app.pixelColor.rgba(tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16), a or 255)
end

local P = {
	K = hex("1a1009"), -- outline
	D = hex("3b2414"), -- dark wood
	W = hex("5c3a1e"), -- wood
	L = hex("7a5230"), -- light wood
	G = hex("d9a441"), -- gold
	g = hex("9c6b24"), -- dark gold
	Y = hex("f2d27a"), -- gold highlight
	I = hex("2a1a10"), -- slot well
	J = hex("1f130b"), -- slot well shadow
	S = hex("b8c0c7"), -- steel
	s = hex("6d767e"), -- dark steel
	H = hex("a8743c"), -- handle
	h = hex("6e4a24"), -- handle shade
	B = hex("a0703a"), -- leather
	b = hex("6e4a24"), -- leather shade
	U = hex("c8955a"), -- leather highlight
	P = hex("e8d3a0"), -- parchment
	p = hex("b89a62"), -- parchment shade
	t = hex("6b4a2b"), -- ink
	R = hex("a3332b"), -- wax seal / roof
	r = hex("6e211c"), -- roof shade
}

local function save(name, w, h, fn)
	local spr = Sprite(w, h, ColorMode.RGB)
	local img = spr.cels[1].image
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local c = fn(x, y)
			if c then img:drawPixel(x, y, c) end
		end
	end
	spr:saveAs(OUT .. "Source/" .. name .. ".aseprite")
	spr:saveCopyAs(OUT .. name .. ".png")
	spr:close()
end

local function fromMap(name, rows)
	save(name, #rows[1], #rows, function(x, y)
		local ch = rows[y + 1]:sub(x + 1, x + 1)
		return P[ch]
	end)
end

-- distance to edge, nil on the cut corner pixels
local function ring(x, y, w, h)
	local d = math.min(x, y, w - 1 - x, h - 1 - y)
	if (x == 0 or x == w - 1) and (y == 0 or y == h - 1) then return nil end
	return d
end
local function topLeft(x, y, w, h)
	return math.min(x, y) <= math.min(w - 1 - x, h - 1 - y)
end
local function rnd(x, y, k)
	local n = (x * 374761393 + y * 668265263 + (k or 0) * 1442695041) % 2147483647
	n = (n ~ (n >> 13)) * 1274126177 % 2147483647
	return (n % 1000) / 1000
end

-- gothic stone palette
local ST = {
	K = hex("121014"), -- outline
	M = hex("1e1b22"), -- mortar
	d = hex("2f2b35"), -- deep stone
	D = hex("3d3944"), -- dark stone
	W = hex("524d5a"), -- stone
	L = hex("6c6676"), -- light stone
	Y = hex("8d8697"), -- stone highlight
	I = hex("16141a"), -- well
	J = hex("0c0b0e"), -- well shadow
	F = hex("231f28"), -- iron
	f = hex("3a3540"), -- iron highlight
	A = hex("f0b44a"), -- candle glow
	a = hex("a8622a"), -- ember
	Q = hex("5a3a7a"), -- gem
	q = hex("8a63b0"), -- gem shine
}
local function stoneShade(x, y, k)
	local r = rnd(x, y, k)
	if r < 0.08 then return ST.D end
	if r > 0.94 then return ST.L end
	return ST.W
end

-- 10-tone stone ramp; bake() re-renders stone colours through it with dithered noise
local RAMP = { hex("0e0c10"), hex("1a171d"), hex("26222b"), hex("332e39"), hex("413b48"),
	hex("504958"), hex("615a6a"), hex("756d7e"), hex("8c8496"), hex("a69eae") }
local SIDX = { [ST.M] = 2, [ST.d] = 4, [ST.D] = 5, [ST.W] = 6, [ST.L] = 7, [ST.Y] = 9 }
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
local function texture(w, h, grid, adj, seed)
	for k, c in pairs(grid) do
		local base = SIDX[c]
		if base then
			local x, y = k % w, k // w
			local lv = base + (adj and adj[k] or 0)
				+ (rnd(x, y, seed) - 0.5) * 0.9
				+ (vnoise(x, y, seed + 1, 5) - 0.5) * 1.4
				+ (vnoise(x, y, seed + 2, 2) - 0.5) * 0.6
			local q = math.floor(lv + bayer(x, y))
			grid[k] = RAMP[math.max(1, math.min(#RAMP, q))]
		end
	end
end

local function bake(name, w, h, grid, outline, adj, seed)
	texture(w, h, grid, adj, seed or 1)
	if outline then
		local add = {}
		for y = 0, h - 1 do
			for x = 0, w - 1 do
				if not grid[y * w + x] then
					for _, o in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
						local nx, ny = x + o[1], y + o[2]
						if nx >= 0 and ny >= 0 and nx < w and ny < h and grid[ny * w + nx] then
							add[y * w + x] = true
						end
					end
				end
			end
		end
		for k in pairs(add) do grid[k] = ST.K end
	end
	save(name, w, h, function(x, y) return grid[y * w + x] end)
end

-- Lancet slot: pointed arch with a rose window over a square icon well.
local SW, SH, SPRING = 43, 73, 30
local R = (SPRING * SPRING + 21 * 21) / 42
local ICON_X, ICON_Y = 5, 34
local function inside(x, y, k)
	if y >= SPRING then return x >= k and x <= SW - 1 - k and y <= SH - 1 - k end
	local r = R - k
	local dl, dr = (x - R) ^ 2 + (y - SPRING) ^ 2, (x - (SW - 1 - R)) ^ 2 + (y - SPRING) ^ 2
	return dl <= r * r and dr <= r * r
end
local function depth(x, y)
	if not inside(x, y, 0) then return nil end
	local k = 0
	while k < 6 and inside(x, y, k + 1) do k = k + 1 end
	return k
end

local function frameJoint(x, y)
	if y < SPRING then
		local seg = (-math.atan(y - SPRING, x - 21)) / math.pi * 7
		return seg % 1 < 0.12
	end
	return (y - SPRING) % 11 == 10
end
local function frameOff(x, y)
	local id
	if y < SPRING then id = math.floor((-math.atan(y - SPRING, x - 21)) / math.pi * 7)
	else id = 100 + ((y - SPRING) // 11) * 2 + (x < 21 and 0 or 1) end
	return (rnd(id, 3, 11) - 0.5) * 1.8
end
local function frameFinish(x, y, d, c, adj)
	if d and d >= 1 and d <= 3 and c ~= ST.K then
		if frameJoint(x, y) and d >= 2 then return ST.M end
		adj[y * SW + x] = frameOff(x, y)
	end
	return c
end

local function slot(name, sel)
	local g, adj = {}, {}
	local ruby, blue = sel and hex("c8402e") or hex("5e1a26"), sel and hex("3f7fd0") or hex("1c3466")
	local blu = sel and { hex("2c4680"), hex("3a5a9e"), hex("5a80c8"), hex("9cc0f0") } or { hex("10152a"), hex("1a2240"), hex("26325e"), hex("3a4c86") }
	local purp = sel and { hex("5a2c68"), hex("7a3e88"), hex("a060b0"), hex("d098e0") } or { hex("1e1028"), hex("2e1a3e"), hex("42275a"), hex("5e3a80") }
	for y = 0, SH - 1 do
		for x = 0, SW - 1 do
			local d = depth(x, y)
			local c
			if d then
				local lit = x <= 21 and (SH - 1 - y) > x
				if d == 0 then c = ST.K
				elseif d == 1 then c = lit and ST.Y or ST.d
				elseif d == 2 then c = lit and ST.L or ST.D
				elseif d == 3 then
					c = lit and stoneShade(x, y, 1) or ST.D
				elseif d == 4 then c = sel and (lit and ST.A or ST.a) or ST.K
				elseif y == 29 or y == 32 then c = ST.K
				elseif y == 30 then c = ST.L
				elseif y == 31 then c = ST.D
				elseif y > 32 then
					-- icon well: dark glass with a faint lattice
					local lat = (x + y) % 7 == 0 or (x - y) % 7 == 0
					local t = (y - 33) / 34 + (rnd(x, y, 13) - 0.5) * 0.25 + bayer(x, y) * 0.35
					if sel then c = lat and hex("3a2a1c") or ((t > 0.75) and hex("1a1210") or hex("241a15"))
					else c = lat and hex("1d1a24") or ((t > 0.75) and hex("100e13") or ST.I) end
					if x == 5 or y == 33 then c = ST.J end
				else
					local rx, ry = x - 21, y - 18
					local r = math.sqrt(rx * rx + ry * ry)
					if r <= 4.6 then
						if r < 1.6 then c = sel and ST.A or ST.q
						elseif r < 2.4 then c = ST.K
						else
							local seg = (math.atan(ry, rx) / (2 * math.pi) * 8) % 8
							if seg % 1 < 0.18 then c = ST.K
							else c = (math.floor(seg) % 2 == 0) and ruby or blue end
						end
					elseif r <= 5.6 then c = (rx + ry < 0) and ST.L or ST.D
					elseif r <= 6.4 then c = ST.K
					else
						if (x + y) % 5 == 0 or (x - y) % 5 == 0 then c = ST.J
						else
							local pa, pb = (x + y) // 5, (x - y) // 5
							local tones = (rnd(pa, pb, 9) < 0.3) and purp or blu
							local i = 2 + ((rnd(pa, pb, 10) > 0.65) and 1 or ((rnd(pa, pb, 10) < 0.25) and -1 or 0))
							if x + y >= 24 and x + y <= 31 then i = i + 1 end
							if rnd(x, y, 12) < 0.06 then i = i + 1 end
							c = tones[math.max(1, math.min(4, i))]
						end
					end
				end
			end
			g[y * SW + x] = frameFinish(x, y, d, c, adj)
		end
	end
	bake(name, SW, SH, g, false, adj, 7)
end

slot("Slot", false)
slot("SlotSelected", true)

-- Raised stone push-button in the same lancet silhouette (menu slots on the right).
local function button(name, state)
	local g, adj = {}, {}
	local pressed, hover = state == "pressed", state == "hover"
	local qx, qy = 21, 18
	local function quat(x, y)
		for _, o in ipairs({ { 0, -3 }, { 0, 3 }, { -3, 0 }, { 3, 0 } }) do
			if (x - qx - o[1]) ^ 2 + (y - qy - o[2]) ^ 2 <= 7.5 then return true end
		end
		return false
	end
	for y = 0, SH - 1 do
		for x = 0, SW - 1 do
			local d = depth(x, y)
			local c
			if d then
				local lit = x <= 21 and (SH - 1 - y) > x
				if pressed then lit = not lit end
				if d == 0 then c = ST.K
				elseif d == 1 then c = lit and ST.L or ST.d
				elseif d <= 3 then c = lit and ST.L or ST.D
				elseif d == 4 then c = hover and (lit and ST.A or ST.a) or ST.K
				elseif d == 5 then c = lit and ST.L or ST.D
				else
					local base = pressed and ST.D or (hover and ST.L or ST.W)
					c = (rnd(x, y, 4) < 0.07) and (pressed and ST.d or ST.D) or base
					if y == 30 or y == 31 then
						c = (y == 30) and ST.f or ST.F
						if (x == 9 or x == 33) then c = hover and ST.A or ST.L end
					elseif y == 29 or y == 32 then c = ST.K
					elseif quat(x, y) then
						c = ST.d
						if not quat(x - 1, y - 1) then c = ST.d
						elseif not quat(x + 1, y + 1) then c = ST.W end
						if c == ST.d and quat(x - 1, y - 1) then c = ST.D end
						if (x - qx) ^ 2 + (y - qy) ^ 2 <= 2 then c = hover and ST.A or ST.q end
					end
				end
			end
			g[y * SW + x] = frameFinish(x, y, d, c, adj)
		end
	end
	bake(name, SW, SH, g, false, adj, 7)
end
button("ButtonSlot", "normal")
button("ButtonSlotHover", "hover")
button("ButtonSlotPressed", "pressed")

-- Cathedral facade backdrop (full native size; no slicing).
local NSLOT, SPLIT = 10, 5 -- 5 custom hotbar slots | 5 menu buttons
local ENDW, BW, DW, TOP = 10, 7, 25, 52
local BAR_H = TOP + 4 + SH + 7
local slotsX, piers = {}, {}
local cx0 = 0
table.insert(piers, { x = cx0, w = ENDW, shaft = TOP - 6, tip = TOP - 23 })
cx0 = ENDW
local splitX
for i = 1, NSLOT do
	slotsX[i] = cx0
	cx0 = cx0 + SW
	if i < NSLOT then
		if i == SPLIT then
			splitX = cx0
			table.insert(piers, { x = cx0, w = DW, shaft = TOP - 14, tip = 1, center = true })
			cx0 = cx0 + DW
		else
			table.insert(piers, { x = cx0, w = BW, shaft = TOP - 5, tip = TOP - 19 })
			cx0 = cx0 + BW
		end
	end
end
table.insert(piers, { x = cx0, w = ENDW, shaft = TOP - 6, tip = TOP - 23 })
local BAR_W = cx0 + ENDW
local SLOT_Y = TOP + 4

local g, adj, raised = {}, {}, {}
local raising = false
local function put(x, y, c, a)
	if x >= 0 and y >= 0 and x < BAR_W and y < BAR_H then
		local k = y * BAR_W + x
		g[k] = c
		adj[k] = a
		if raising then raised[k] = true end
	end
end
-- wall: timber planking like the town hall's upper storey (right half a shade darker)
local WOOD = { hex("24150b"), hex("33200f"), hex("442b16"), hex("56371c"), hex("6a4524"), hex("7f552d"), hex("946638") }
for y = TOP, BAR_H - 2 do
	for x = 1, BAR_W - 2 do
		local right = x > splitX
		local PH = 6
		local row = (y - TOP - 3) // PH
		local ly = (y - TOP - 3) % PH
		local plankLen = 34
		local off = math.floor(rnd(row, 1, 21) * plankLen)
		local pid = (x + off) // plankLen
		local lx = (x + off) % plankLen
		local lv = 4.2 + (rnd(pid, row, 22) - 0.5) * 1.6 - (right and 0.8 or 0)
			+ (vnoise(x * 0.25, y * 3, row * 7 + pid, 3) - 0.5) * 1.8 -- stretched grain
			+ (rnd(x, y, 23) - 0.5) * 0.5
		if ly == 0 then lv = lv + 1.1 elseif ly == PH - 2 then lv = lv - 0.8 end
		local c = WOOD[math.max(1, math.min(#WOOD, math.floor(lv + bayer(x, y))))]
		if ly == PH - 1 or lx == 0 then c = WOOD[1] end
		if (lx == 2 or lx == plankLen - 3) and ly == 2 then c = ST.f end -- nail heads
		if rnd(pid, row, 24) < 0.25 and lx == 10 + math.floor(rnd(pid, row, 25) * 12) and ly >= 1 and ly <= 3 then
			c = WOOD[2] -- knot
		end
		local a = 0
		-- heavy timber beam along the top
		if y <= TOP + 2 then c = ({ hex("8f6438"), hex("5c3a1e"), ST.K })[y - TOP + 1] end
		if y >= BAR_H - 6 then
			local p = y - (BAR_H - 6)
			c = ({ ST.K, ST.Y, ST.L, ST.W, ST.D })[p + 1] or ST.d
			a = (rnd(x // 9, 0, 26) - 0.5) * 1.5
			if (x + 4) % 9 == 0 and p >= 1 then c = ST.M; a = 0 end
		end
		if y >= BAR_H - 5 and c ~= ST.K and c ~= ST.M and rnd(x, y, 15) < 0.18 then
			c = (rnd(x, y, 17) < 0.5) and hex("2f3a26") or hex("435232") -- moss/grime at the base
		end
		put(x, y, c, a)
	end
end
raising = true
-- gables (wimpergs) over each slot
for i = 1, NSLOT do
	local cx = slotsX[i] + 21
	local apex = TOP - 16
	for y = apex, TOP + 10 do
		local hw = (y - apex) * 0.95
		for x = math.floor(cx - hw - 1), math.ceil(cx + hw + 1) do
			local ax = math.abs(x - cx)
			if ax <= hw then
				if ax > hw - 3 then
					local edge = ax > hw - 1
					put(x, y, edge and ((x < cx) and ST.Y or ST.L) or ((x < cx) and ST.L or ST.D))
				elseif y < TOP then
					local tr = math.sqrt((x - cx) ^ 2 + (y - (TOP - 5)) ^ 2)
					put(x, y, (tr <= 2.2) and ST.K or (tr <= 3.3 and ST.L or ST.d))
				end
			elseif ax <= hw + 1 and (y - apex) % 4 == 2 and y < TOP + 4 then
				put(x, y, ST.L) -- crocket
			end
		end
	end
	put(cx, apex - 1, ST.Y); put(cx, apex - 2, ST.L); put(cx, apex - 3, ST.Y)
	put(cx - 1, apex - 2, ST.L); put(cx + 1, apex - 2, ST.L)
end
local function spire(x0, w, shaft, tip)
	local cx = x0 + (w - 1) / 2
	for y = tip, shaft - 1 do
		local hw = (w / 2) * (y - tip) / (shaft - tip)
		for x = x0 - 1, x0 + w do
			local ax = math.abs(x - cx)
			if ax <= hw + 0.01 then put(x, y, (x < cx) and ST.Y or ((x > cx) and ST.D or ST.L))
			elseif ax <= hw + 1 and (y - tip) % 3 == 1 then put(x, y, ST.L) end
		end
	end
	local fx = math.floor(cx + 0.5)
	put(fx, tip - 1, ST.L); put(fx, tip - 2, ST.Y)
end
-- piers: buttress shafts with pinnacle spires
for _, p in ipairs(piers) do
	local cx = p.x + (p.w - 1) / 2
	for y = p.shaft, p.center and -1 or BAR_H - 7 do
		for x = p.x, p.x + p.w - 1 do
			local c
			if p.center then
				c = (x <= p.x + 1) and ST.Y or ((x >= p.x + p.w - 2) and ST.D or ST.L)
				if (y - p.shaft) % 9 == 8 and x > p.x + 1 and x < p.x + p.w - 2 then c = ST.W end
			else
				c = (x == p.x) and ST.L or ((x == p.x + p.w - 1) and ST.d or ST.W)
			end
			local band = (y - p.shaft) % 22
			if band == 0 then c = ST.Y elseif band == 1 then c = ST.D end
			put(x, y, c)
		end
	end
	if p.w >= 10 and not p.center then
		for y = p.shaft + 6, p.shaft + 16 do
			for x = p.x + 2, p.x + p.w - 3 do
				local top = p.shaft + 6 + math.abs(x - cx) * 0.9
				if y >= top then put(x, y, (y == math.ceil(top)) and ST.K or ST.I) end
			end
		end
	end
	if p.center then
		-- clock tower modelled on the town hall: stone shaft with quoins, clock face, timber belfry, red pyramid roof
		local x0, x1 = p.x, p.x + p.w - 1
		local BEL0, BEL1 = 17, TOP - 20
		for y = BEL1 + 1, BAR_H - 7 do
			for x = x0, x1 do
				local lx = x - x0
				local row = (y - BEL1 - 1) // 5
				local ly = (y - BEL1 - 1) % 5
				local quoin = lx <= 2 or lx >= p.w - 3
				local c, a = ST.W, 0
				if quoin then
					local long = row % 2 == 0
					local inner = (x < cx) and (long and 4 or 2) or (p.w - 1 - (long and 4 or 2))
					if (x < cx and lx <= (long and 4 or 2)) or (x > cx and lx >= p.w - 1 - (long and 4 or 2)) then
						c = (x < cx) and ST.L or ST.W; a = 0.8
						if ly == 4 or lx == inner then c = ST.M end
					end
				end
				if c == ST.W then
					local off = (row % 2) * 4
					local bx = (lx + off) // 8
					a = (rnd(bx, row, 31) - 0.5) * 1.8
					if ly == 4 or (lx + off) % 8 == 7 then c = ST.M; a = 0 end
					if ly == 0 then a = a + 1 end
				end
				if x == x0 then c = ST.Y elseif x == x1 then c = ST.d end
				put(x, y, c, a)
			end
		end
		-- cornice under the belfry
		for x = x0 - 2, x1 + 2 do
			put(x, BEL1 + 1, ST.Y, 0); put(x, BEL1 + 2, ST.L, 0); put(x, BEL1 + 3, ST.D, 0)
		end
		-- belfry: dark timber posts, louvers, gold bell
		local WD = { hex("24150b"), hex("3b2414"), hex("5c3a1e"), hex("7a5230") }
		for y = BEL0, BEL1 do
			for x = x0 + 1, x1 - 1 do
				local lx = x - x0
				local c
				if lx <= 2 or lx >= p.w - 4 or (lx >= 11 and lx <= 13) then c = (lx == 1 or lx == 11) and WD[4] or WD[3]
				elseif (y - BEL0) % 3 == 2 then c = WD[4]
				else c = WD[1] end
				put(x, y, c)
			end
		end
		for _, bx in ipairs({ x0 + 7, x0 + 17 }) do -- bells
			for y = BEL0 + 3, BEL0 + 9 do
				local hw = 1 + (y - BEL0 - 3) * 0.45
				for x = math.floor(bx - hw), math.ceil(bx + hw) do
					if math.abs(x - bx) <= hw then put(x, y, (x < bx) and P.Y or ((x > bx) and P.g or P.G)) end
				end
			end
			put(bx, BEL0 + 2, P.g)
		end
		for x = x0 - 1, x1 + 1 do put(x, BEL0 - 1, WD[4]); put(x, BEL1, WD[2]) end
		-- red pyramid roof with overhang and gold weathervane
		local RF = { hex("4a1612"), hex("6e211c"), hex("8a2a22"), hex("a3332b"), hex("c04a3a") }
		local RT, RB = 3, BEL0 - 2
		for y = RT, RB do
			local hw = (p.w / 2 + 3) * (y - RT) / (RB - RT)
			for x = math.floor(cx - hw), math.ceil(cx + hw) do
				local dx = x - cx
				if math.abs(dx) <= hw then
					local lv = (dx < 0) and 4 or 2.2
					lv = lv + (((y - RT) % 3 == 2) and -1 or 0) + (rnd(x, y, 32) - 0.5) * 0.8
					if math.abs(dx) > hw - 1 then lv = lv + ((dx < 0) and 1 or -0.5) end
					put(x, y, RF[math.max(1, math.min(5, math.floor(lv + bayer(x, y))))])
				end
			end
		end
		local fx = math.floor(cx + 0.5)
		put(fx, RT - 1, P.G); put(fx, RT - 2, P.Y); put(fx + 1, RT - 2, P.G); put(fx + 2, RT - 2, P.g); put(fx, RT - 3, P.Y)
		-- clock face
		local ccy = TOP + 15
		local ang = { math.rad(-60), math.rad(90) } -- hour, minute (screen angles)
		for y = ccy - 11, ccy + 11 do
			for x = x0, x1 do
				local dx, dy = x - cx, y - ccy
				local r = math.sqrt(dx * dx + dy * dy)
				local c
				if r <= 10.6 then
					if r > 9.6 then c = ST.K
					elseif r > 8.2 then c = (dx + dy < 0) and P.Y or ((dx + dy > 4) and P.g or P.G)
					elseif r > 7.4 then c = ST.K
					else
						c = (dx + dy > 3) and hex("d8ccb0") or hex("f2ead6")
						local a = math.atan(dy, dx)
						local tick = (a / (2 * math.pi) * 12) % 1
						if r > 5.6 and (tick < 0.12 or tick > 0.88) then c = ST.K end
					end
				end
				if c then put(x, y, c, 0) end
			end
		end
		local function hand(len, a, col)
			for t = 0, len, 0.25 do
				put(math.floor(cx + math.cos(a) * t + 0.5), math.floor(ccy + math.sin(a) * t + 0.5), col, 0)
			end
		end
		hand(4.5, math.rad(-30) - math.pi / 2 + math.rad(90), ST.K)
		hand(6.5, -math.pi / 2, ST.K)
		put(math.floor(cx + 0.5), ccy, P.G, 0)
		-- arched doorway at the foot of the tower
		for y = ccy + 15, BAR_H - 8 do
			for x = x0 + 6, x1 - 6 do
				local top = ccy + 15 + math.max(0, (math.abs(x - cx) - 2)) * 1.2
				if y >= top then
					local c = (y <= math.ceil(top) or x == x0 + 6 or x == x1 - 6) and ST.K
						or ((math.floor(x - x0) % 4 == 0) and WD[1] or WD[2 + ((y % 7 == 0) and 0 or 1)])
					put(x, y, c, 0)
				end
			end
		end
	else
		spire(p.x, p.w, p.shaft, p.tip)
	end
end
-- exp bar track running the full width of the facade
local XP_H, XP_X0 = 11, 2
local XP_Y0, XP_W = TOP - XP_H, BAR_W - 4
for y = XP_Y0, XP_Y0 + XP_H - 1 do
	for x = XP_X0, XP_X0 + XP_W - 1 do
		local lx, ly = x - XP_X0, y - XP_Y0
		local d = ring(lx, ly, XP_W, XP_H)
		if d then
			local lit = topLeft(lx, ly, XP_W, XP_H)
			local c
			if d == 0 or d == 2 then c = ST.K
			elseif d == 1 then c = lit and ST.Y or ST.d
			else c = (ly == 3) and ST.J or ST.I end
			-- notches every tenth, plus a heavier mark at the centre tower
			local f = (lx - 3) / (XP_W - 6) * 10
			if d <= 1 and math.abs(f - math.floor(f + 0.5)) * (XP_W - 6) / 10 < 0.5 and f > 0.5 and f < 9.5 then c = ST.K end
			put(x, y, c, 0)
		end
	end
end
-- iron end caps
for _, ex in ipairs({ XP_X0, XP_X0 + XP_W - 5 }) do
	for y = XP_Y0 - 2, XP_Y0 + XP_H + 1 do
		for x = ex, ex + 4 do
			local e = (x == ex or x == ex + 4 or y == XP_Y0 - 2 or y == XP_Y0 + XP_H + 1)
			put(x, y, e and ST.K or ((x == ex + 1 or y == XP_Y0 - 1) and ST.f or ST.F))
		end
	end
	put(ex + 2, XP_Y0 + 5, ST.A)
end
-- slots cast shadows on the wall too
for i = 1, NSLOT do
	for y = 0, SH - 1 do
		for x = 0, SW - 1 do
			if inside(x, y, 0) then raised[(SLOT_Y + y) * BAR_W + slotsX[i] + x] = raised[(SLOT_Y + y) * BAR_W + slotsX[i] + x] or "slot" end
		end
	end
end
-- ambient occlusion: light from top-left, shadows fall down-right onto the wall
for k, c in pairs(g) do
	if not raised[k] or raised[k] == "slot" then
		local x, y = k % BAR_W, k // BAR_W
		for s = 1, 4 do
			local r = raised[(y - s) * BAR_W + (x - s)]
			if r and not (raised[k] == "slot" and r == "slot") then
				adj[k] = (adj[k] or 0) - (5 - s) * 0.55
				if SIDX[c] == nil and c ~= ST.K and s <= 2 and y > 0 then g[k] = ST.d end
				break
			end
		end
	end
end
bake("HotbarBar", BAR_W, BAR_H, g, true, adj, 3)

-- XpFill: stretch horizontally over the in-facade track (see "xp.fill" in the layout)
save("XpFill", 4, 5, function(x, y)
	return ({ hex("e2bcff"), hex("b273f2"), hex("9a55e0"), hex("7438bc"), hex("4a2186") })[y + 1]
end)

-- layout for the UI code (all positions relative to the HUD root)
local f = io.open(OUT .. "HotbarLayout.json", "w")
local xs = {}
for i = 1, NSLOT do xs[i] = tostring(slotsX[i]) end
f:write(string.format(
	'{"size":[%d,%d],"slot":[%d,%d],"slotY":%d,"slotX":[%s],"icon":[%d,%d],"iconSize":33,"xp":{"fill":[%d,%d,%d,5]}}\n',
	BAR_W, BAR_H, SW, SH, SLOT_Y, table.concat(xs, ","), ICON_X, ICON_Y, XP_X0 + 8, XP_Y0 + 3, XP_W - 16))
f:close()

-- small 9-slice stone button / pill, SliceCenter = Rect(4, 4, 12, 12)
save("Button", 16, 16, function(x, y)
	local d = ring(x, y, 16, 16)
	if not d then return nil end
	local tl = topLeft(x, y, 16, 16)
	if d == 0 then return ST.K end
	if d == 1 then return tl and ST.Y or ST.d end
	if d == 2 then return tl and ST.L or ST.D end
	return ST.W
end)

-- 33x33 icons (maps generated from shape scripts, palette keys above)
fromMap("IconBuild", {
	".................................",
	".................................",
	".................................",
	"............KKKKKK...............",
	"............KsSYYKK..............",
	"............KKsSYYKK.............",
	".........KKKKKKsSYYKK............",
	".........KSYKKKKsSYYKK...........",
	".........KKSYKKKSsSYYKK..........",
	"..........KsSYSSSSsSYYKK.........",
	"..........KssSSSSSSsSYYKKKK......",
	"..........KKssSSSSSSsSYsYYKK.....",
	"...........KKssSSSSSSssYSYYKK....",
	"............KKssSSSSSsYSSSYYK....",
	".............KKssSSSsYSSSSSKK....",
	".............KKUssSsYSSSSSssK....",
	"............KKUHHssYSSSSSssKK....",
	"...........KKUHHhhYSSSSSssKK.....",
	"..........KKUHHhhYsSSSSssKK......",
	".........KKUHHhhKKssSSssKK.......",
	"........KKUHHhhKKKKssssKK........",
	".......KKUHHhhKK..KKKKKK.........",
	"......KKUHHhhKK..................",
	".....KKhBHhhKK...................",
	"....KKBBhbhKK....................",
	"...KKhBBbhKK.....................",
	"..KKBBhbbKK......................",
	".KKhBBbhKK.......................",
	".KBBhbbKK........................",
	".KKBbhKK.........................",
	"..KKbKK..........................",
	"...KKK...........................",
	".................................",
})

fromMap("IconInventory", {
	".................................",
	".................................",
	".................................",
	"......KKKKKKKKKKKKKKKKKKKKK......",
	"......KUUKUUKUBKBKBBKbbKbbK......",
	"......KKUUUUUUBBBBBBbbbbbKK......",
	".......KKKUUUUBBBBBBbbbKKK.......",
	".........KKUUUBBBBBBbbKK.........",
	"..........KKUUBBBBBBbKK..........",
	"...........KKbbbbbbbKK...........",
	"............KGGGGGggK............",
	"............KGGGGGggKK...........",
	"........KKKKKBBBBBBGgKKKK........",
	".......KKUUUUUUUUBBBGBBBKK.......",
	".....KKKUUUUUUUUBBBBGgBBBKKK.....",
	"....KKUUUUUUUUBBBBBBBGBBBBBKK....",
	"....KUUUUUUUUBBBBBBBBBgBBBBBK....",
	"...KKUUUUUUUBBBBBBBBBBBBBBBBKK...",
	"...KUUUUUUBBBBBBBBBBBBBBBBBBBK...",
	"...KUUUUUBBBBBBBBBBBBBBBBBBBbK...",
	"..KKUUUUBBBBBBBBBBBBBBBBBBbbbKK..",
	"..KUUUBBBBBBBBBBBBBBBBBBBbbbbbK..",
	"..KKUBBBBBBBBBBBBBBBBBBbbbbbbKK..",
	"...KBBBBBBBBBBBBBBBBBBbbbbbbbK...",
	"...KBBBBBBBBBBBBBBBBBbbbbbbbbK...",
	"...KKBBBBBBBBBBBBBBbbbbbbbbbKK...",
	"....KBBBBhBBhBBhBBhbbhbbhbbbK....",
	"....KKBBBBBBBBBBBbbbbbbbbbbKK....",
	".....KKKBBBBBBBbbbbbbbbbbKKK.....",
	".......KKBBBBBbbbbbbbbbbKK.......",
	"........KKKKBbbbbbbbbKKKK........",
	"...........KKKKKKKKKKK...........",
	".................................",
})

fromMap("IconProfessions", {
	".................................",
	".................................",
	"...KKKKKKKKKKKKKKKKKKKKKKKKKKK...",
	"...KpPPPPPPPPPPPPPPPPPPPPPPPpK...",
	"...KpPPPPPPPPPPPPPPPPPPPPPPPpK...",
	"...KhppppppppppppppppppppppphK...",
	"...KpppppppppppppppppppppppppK...",
	"...KphhhhhhhhhhhhhhhhhhhhhhhpK...",
	"...KKKKPPPPPPPPPPPPPPPPPppKKKK...",
	"......KPPPPPPPPPPPPPPPPPppK......",
	"......KPPPPPPPPPPPPPPPPPppK......",
	"......KPPPttttttttttttttttK......",
	"......KPPPPPPPPPPPPPPPPPppK......",
	"......KPPPPPPPPPPPPPPPPPppK......",
	"......KPPPttttttttttttttppK......",
	"......KPPPPPPPPPPPPPPPPPppK......",
	"......KPPPPPPPPPPPPPPPPPppK......",
	"......KPPPtttttttttttttttpK......",
	"......KPPPPPPPPPPPPPPPPPppK......",
	"......KPPPPPPPPPPPPPPPPPppK......",
	"......KPPPtttttttttPrrrPppK......",
	"......KPPPPPPPPPPPPrRYRrppK......",
	"......KPPPPPPPPPPPrRYRRRrpK......",
	"......KPPPPPPPPPPPrYRRRRrpK......",
	"...KKKKPPPPPPPPPPPrRRRRRrpKKKK...",
	"...KpPPPPPPPPPPPPPPrRRRrPPPPpK...",
	"...KpPPPPPPPPPPPPPPPrrrPPPPPpK...",
	"...KhppppppppppppppRpppRpppphK...",
	"...KppppppppppppppRRpppRRppppK...",
	"...KphhhhhhhhhhhhhhhhhhhhhhhpK...",
	"...KKKKKKKKKKKKKKKKKKKKKKKKKKK...",
	".................................",
	".................................",
})

fromMap("IconHome", {
	".................................",
	".................................",
	"..............KKKKK..............",
	"............KKKRrrKKKKKKKKK......",
	"...........KKRRRrrrrKKHHHhK......",
	"..........KKrrrrKKKKKKHHHhK......",
	".........KKRRRRRrrrrrrDDDhK......",
	".......KKKRRRRRRrrrrrrrHHhK......",
	"......KKrrrrrrrrKKKKKKKKKhK......",
	".....KKRRRRRRRRRrrrrrrrrrrKK.....",
	"....KKRRRRRRRRRRrrrrrrrrrrrKK....",
	"..KKKrrrrrrrrrrrKKKKKKKKKKKKKKK..",
	".KKRRRRRRRRRRRRRrrrrrrrrrrrrrrKK.",
	"KKRRRRRRRRRRRRRRrrrrrrrrrrrrrrrKK",
	"KrrrrrrrrrrrrrrrKKKKKKKKKKKKKKKKK",
	"hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh",
	"KKKKKhhhhhhhhhhhhhhhhhhhhhhhKKKKK",
	"....KhPPPPPPPPPPhPPPPPPPppphK....",
	"....KhPPhhhhhhPPhPPPPPPPppphK....",
	"....KhPPhYhhYhPPhPPPPPPPppphK....",
	"....KhPPhYhhYhPPhPDDDDDDppphK....",
	"....KhPPhhhhhhPPPPDhHhHDppphK....",
	"....KhPPhYhhYhPPPPDhHhHDppphK....",
	"....KhPPhYhhYhPPPPDhHhHDppphK....",
	"....KhPPhYhhYhPPPPDhHhHDppphK....",
	"....KhPPhhhhhhPPPPDhHhYDppphK....",
	"....KhPPPPPPPPPPPPDhHhHDppphK....",
	"....KhPPPPPPPPPPPPDhHhHDppphK....",
	"....KhPPPPPPPPPPPPDhHhHDppphK....",
	"....KhhhhhhhhhhhhhDhHhHDhhhhK....",
	"....KKKKKKKKKKKKKKKKKKKKKKKKK....",
	".................................",
	".................................",
})

fromMap("IconSettings", {
	"...............KKK...............",
	".............KKKYKKK.............",
	".............KYYYYYK.............",
	"......KKK....KSSSSSK....KKK......",
	".....KKYKK..KKSSSSSKK..KKYKK.....",
	"....KKYYYKKKKYYYYYYYKKKKYYYKK....",
	"...KKYYSSKKYYYYSSSYYYYKKSSSSKK...",
	"...KYYSSSYYYYSSSSSSSYYYYSssSSK...",
	"...KKYSSYYSSSSSSSSSSSSSYsssSKK...",
	"....KKKYYSSSSSSSSSSSSSSsssKKK....",
	".....KKYSSSSSSSSsSSSSSssssKK.....",
	".....KYYSSSSSsssssssSssssssK.....",
	"....KKYYSSSSsssKKKssSssssssKK....",
	".KKKKYYSSSSsssKK.KKSSSssssssKKKK.",
	".KYSSYYSSSSssKK...KKSSssssssssSK.",
	"KKYSSYSSSSSsKK.....KKSssssssssSKK",
	"KYYSSYSSSSssK.......KSSsssssssSSK",
	"KKYSSYSSSSSsKK.....KKSssssssssSKK",
	".KYSSYYSSSSssKK...KKSSssssssssSK.",
	".KKKKYYSSSSssSKK.KKSSSssssssKKKK.",
	"....KKYYSSSSSSSKKKSSSssssssKK....",
	".....KYYSSSssSSSSSSSsssssssK.....",
	".....KKYSSssssssSsssssssssKK.....",
	"....KKKYYsssssssssssssssssKKK....",
	"...KKYSSsssssssssssssssssssSKK...",
	"...KYYSssssssssssssssssssssSSK...",
	"...KKYSssKKsssssssssssKKssSSKK...",
	"....KKSSSKKKKsssssssKKKKSSSKK....",
	".....KKSKK..KKsssssKK..KKSKK.....",
	"......KKK....KsssssK....KKK......",
	".............KSSSSSK.............",
	".............KKKSKKK.............",
	"...............KKK...............",
})


-- Side ornaments (HotbarSideLeft/Right) are drawn by Scripts/gargoyle.py
