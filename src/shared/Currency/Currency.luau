--!strict

-- Money is one whole number of copper, read right to left in tiers:
--   copper   0-99            (digits 1-2)
--   silver   100-9,900       (digits 3-4,  1 silver   = 100 copper)
--   gold     10,000-9,990,000 (digits 5-7, 1 gold     = 10,000 copper)
--   platinum the rest        (digits 8+,   1 platinum = 10,000,000 copper)
-- e.g. 12,034,567 = 1 platinum, 203 gold, 45 silver, 67 copper

const Currency = {}

export type Tier = "Platinum" | "Gold" | "Silver" | "Copper"

export type Parts = {
	Platinum: number,
	Gold: number,
	Silver: number,
	Copper: number,
}

Currency.SILVER = 100
Currency.GOLD = 10_000
Currency.PLATINUM = 10_000_000

-- Highest to lowest, for display
Currency.TIERS = table.freeze({ "Platinum", "Gold", "Silver", "Copper" } :: { Tier })

Currency.VALUE = table.freeze({
	Platinum = Currency.PLATINUM,
	Gold = Currency.GOLD,
	Silver = Currency.SILVER,
	Copper = 1,
} :: { [Tier]: number })

Currency.ABBREVIATION = table.freeze({
	Platinum = "p",
	Gold = "g",
	Silver = "s",
	Copper = "c",
} :: { [Tier]: string })

Currency.COLOR = table.freeze({
	Platinum = Color3.fromRGB(190, 225, 235),
	Gold = Color3.fromRGB(240, 195, 60),
	Silver = Color3.fromRGB(200, 200, 210),
	Copper = Color3.fromRGB(200, 120, 70),
} :: { [Tier]: Color3 })

-- 16x16 coin icons (Assets/Textures/Currency/CoinTextures.lua); use ResampleMode Pixelated
Currency.ICON = table.freeze({
	Platinum = "rbxassetid://140567302298640",
	Gold = "rbxassetid://115963593299540",
	Silver = "rbxassetid://76872107572409",
	Copper = "rbxassetid://127562193730180",
} :: { [Tier]: string })

-- Spinning coins (Assets/Textures/Currency/CoinTextures.lua): one 16x16 cell per frame, a row
-- per tier in SHEET_ROW order, ICON_FRAMES frames for a half turn (it loops)
Currency.ICON_SHEET = "rbxassetid://129203824879516"
Currency.ICON_SIZE = 16
Currency.ICON_FRAMES = 8
Currency.ICON_FRAME_SECONDS = 0.07
Currency.SHEET_ROW = table.freeze({
	Copper = 0,
	Silver = 1,
	Gold = 2,
	Platinum = 3,
} :: { [Tier]: number })

-- ImageRectOffset of a tier's coin at a spin frame (0 = face-on)
function Currency.IconOffset(tier: Tier, frame: number): Vector2
	return Vector2.new(frame % Currency.ICON_FRAMES, Currency.SHEET_ROW[tier]) * Currency.ICON_SIZE
end

-- Whole, non-negative copper (bad input becomes 0)
function Currency.Sanitize(total: number): number
	if total ~= total or total < 0 or total == math.huge then
		return 0
	end
	return math.floor(total)
end

function Currency.Split(total: number): Parts
	total = Currency.Sanitize(total)
	return {
		Platinum = math.floor(total / Currency.PLATINUM),
		Gold = math.floor(total % Currency.PLATINUM / Currency.GOLD),
		Silver = math.floor(total % Currency.GOLD / Currency.SILVER),
		Copper = total % Currency.SILVER,
	}
end

-- Any tier may overflow (150 copper = 1 silver 50 copper); missing tiers count as 0
function Currency.Join(parts: { [string]: number }): number
	local total = 0
	for _, tier: Tier in Currency.TIERS do
		total += (parts[tier] or 0) * Currency.VALUE[tier]
	end
	return Currency.Sanitize(total)
end

-- "1p 203g 45s 67c"; zero tiers are hidden, nothing at all is "0c"
function Currency.Format(total: number): string
	local parts = Currency.Split(total)
	local words = {}
	for _, tier: Tier in Currency.TIERS do
		if parts[tier] > 0 then
			table.insert(words, `{parts[tier]}{Currency.ABBREVIATION[tier]}`)
		end
	end
	return if #words > 0 then table.concat(words, " ") else "0c"
end

-- Same as Format, each tier coloured (for RichText labels)
function Currency.FormatRich(total: number): string
	local parts = Currency.Split(total)
	local words = {}
	for _, tier: Tier in Currency.TIERS do
		if parts[tier] > 0 or (tier == "Copper" and #words == 0) then
			local hex = Currency.COLOR[tier]:ToHex()
			table.insert(
				words,
				`<font color="#{hex}">{parts[tier]}{Currency.ABBREVIATION[tier]}</font>`
			)
		end
	end
	return table.concat(words, " ")
end

-- "1p 2g 3s 4c" / "2g" / "250" (plain copper) back to a total; nil if it doesn't parse
function Currency.Parse(text: string): number?
	text = string.lower((string.gsub(text, "[,_]", "")))
	local plain = tonumber(text)
	if plain then
		return if plain >= 0 then Currency.Sanitize(plain) else nil
	end
	local total = 0
	local found = false
	for amount, letter in string.gmatch(text, "(%d+)%s*([pgsc])") do
		for tier: Tier, abbreviation in Currency.ABBREVIATION do
			if abbreviation == letter then
				total += (tonumber(amount) :: number) * Currency.VALUE[tier]
				found = true
			end
		end
	end
	local leftover = string.gsub(text, "%d+%s*[pgsc]", "")
	if not found or string.match(leftover, "%S") then
		return nil
	end
	return total
end

return table.freeze(Currency)
