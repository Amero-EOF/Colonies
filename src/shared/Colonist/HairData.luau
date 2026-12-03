--!strict

const ColonistTypes = require(script.Parent.ColonistTypes)

type Gender = ColonistTypes.Gender

-- One block of a haircut, in studs relative to the centre of a 1.2-stud adult head
-- (front faces -Z, back of the head is +Z). Scaled with the rig for children.
export type HairBlock = {
	Offset: Vector3,
	Size: Vector3,
}

export type HairStyle = {
	Id: string,
	Name: string,
	Gender: Gender,
	-- Natural cuts are rolled at spawn; the rest are only available at the Barbershop
	Natural: boolean,
	Blocks: { HairBlock },
}

export type HairColor = {
	Id: string,
	Name: string,
	Color: Color3,
	-- Spawn weight for natural colours; dyes are only applied at the Barbershop
	Weight: number?,
}

local function b(x: number, y: number, z: number, sx: number, sy: number, sz: number): HairBlock
	return { Offset = Vector3.new(x, y, z), Size = Vector3.new(sx, sy, sz) }
end

-- Shared pieces
const CAP = b(0, 0.67, 0, 1.3, 0.24, 1.3)
const BACK = b(0, 0.3, 0.66, 1.3, 0.7, 0.14)
const FRINGE = b(0, 0.52, -0.64, 1.3, 0.2, 0.1)

-- In display order: per gender, natural cuts first
const STYLES: { HairStyle } = {
	-- Male, natural
	{
		Id = "Short",
		Name = "Short",
		Gender = "Male",
		Natural = true,
		Blocks = { b(0, 0.66, 0.03, 1.3, 0.22, 1.28), BACK },
	},
	{
		Id = "SidePart",
		Name = "Side Part",
		Gender = "Male",
		Natural = true,
		Blocks = {
			CAP,
			BACK,
			b(-0.25, 0.5, -0.64, 0.8, 0.22, 0.1),
			b(-0.66, 0.35, 0.15, 0.12, 0.5, 0.9),
			b(0.66, 0.35, 0.15, 0.12, 0.5, 0.9),
		},
	},
	-- Male, Barbershop
	{
		Id = "Buzz",
		Name = "Buzz Cut",
		Gender = "Male",
		Natural = false,
		Blocks = { b(0, 0.63, 0.02, 1.24, 0.08, 1.24), b(0, 0.35, 0.62, 1.24, 0.5, 0.06) },
	},
	{
		Id = "Mohawk",
		Name = "Mohawk",
		Gender = "Male",
		Natural = false,
		Blocks = { b(0, 0.85, 0.05, 0.3, 0.5, 1.2), b(0, 0.35, 0.66, 0.3, 0.6, 0.14) },
	},
	{
		Id = "Quiff",
		Name = "Quiff",
		Gender = "Male",
		Natural = false,
		Blocks = { b(0, 0.66, 0.05, 1.3, 0.22, 1.25), b(0, 0.86, -0.42, 1.1, 0.4, 0.5), BACK },
	},
	{
		Id = "Spiky",
		Name = "Spiky",
		Gender = "Male",
		Natural = false,
		Blocks = {
			b(0, 0.66, 0.03, 1.3, 0.22, 1.28),
			BACK,
			b(-0.4, 0.9, -0.35, 0.25, 0.35, 0.25),
			b(0.4, 0.9, -0.35, 0.25, 0.35, 0.25),
			b(0, 0.95, 0, 0.25, 0.45, 0.25),
			b(-0.4, 0.9, 0.35, 0.25, 0.35, 0.25),
			b(0.4, 0.9, 0.35, 0.25, 0.35, 0.25),
		},
	},
	-- Female, natural
	{
		Id = "Long",
		Name = "Long",
		Gender = "Female",
		Natural = true,
		Blocks = {
			CAP,
			FRINGE,
			b(0, -0.15, 0.68, 1.34, 1.6, 0.16),
			b(-0.67, 0, 0.15, 0.14, 1.2, 0.9),
			b(0.67, 0, 0.15, 0.14, 1.2, 0.9),
		},
	},
	{
		Id = "Bob",
		Name = "Bob",
		Gender = "Female",
		Natural = true,
		Blocks = {
			CAP,
			FRINGE,
			b(0, 0.1, 0.68, 1.34, 0.9, 0.16),
			b(-0.67, 0.1, 0.05, 0.14, 0.9, 1.1),
			b(0.67, 0.1, 0.05, 0.14, 0.9, 1.1),
		},
	},
	-- Female, Barbershop
	{
		Id = "Ponytail",
		Name = "Ponytail",
		Gender = "Female",
		Natural = false,
		Blocks = {
			CAP,
			FRINGE,
			BACK,
			b(0, 0.4, 0.78, 0.3, 0.3, 0.2),
			b(0, -0.25, 0.86, 0.35, 1.0, 0.25),
		},
	},
	{
		Id = "Pigtails",
		Name = "Pigtails",
		Gender = "Female",
		Natural = false,
		Blocks = {
			CAP,
			FRINGE,
			BACK,
			b(-0.76, -0.1, 0.2, 0.3, 1.0, 0.3),
			b(0.76, -0.1, 0.2, 0.3, 1.0, 0.3),
		},
	},
	{
		Id = "Bun",
		Name = "Bun",
		Gender = "Female",
		Natural = false,
		Blocks = { CAP, FRINGE, BACK, b(0, 0.88, 0.42, 0.55, 0.45, 0.55) },
	},
	{
		Id = "Pixie",
		Name = "Pixie",
		Gender = "Female",
		Natural = false,
		Blocks = { CAP, b(0.2, 0.55, -0.64, 0.9, 0.25, 0.1), b(0, 0.35, 0.66, 1.3, 0.6, 0.14) },
	},
}

-- Natural colours first (with spawn weights), then dyes light/dark
const COLORS: { HairColor } = {
	{ Id = "Black", Name = "Black", Color = Color3.fromRGB(30, 26, 24), Weight = 40 },
	{ Id = "Brown", Name = "Brown", Color = Color3.fromRGB(96, 60, 32), Weight = 35 },
	{ Id = "Blonde", Name = "Blonde", Color = Color3.fromRGB(226, 196, 120), Weight = 23 },
	{ Id = "Orange", Name = "Orange", Color = Color3.fromRGB(204, 98, 34), Weight = 2 },
	{ Id = "LightRed", Name = "Light Red", Color = Color3.fromRGB(235, 90, 90) },
	{ Id = "DarkRed", Name = "Dark Red", Color = Color3.fromRGB(130, 20, 25) },
	{ Id = "LightGreen", Name = "Light Green", Color = Color3.fromRGB(120, 215, 110) },
	{ Id = "DarkGreen", Name = "Dark Green", Color = Color3.fromRGB(30, 100, 40) },
	{ Id = "LightBlue", Name = "Light Blue", Color = Color3.fromRGB(110, 170, 240) },
	{ Id = "DarkBlue", Name = "Dark Blue", Color = Color3.fromRGB(25, 45, 130) },
	{ Id = "LightPink", Name = "Light Pink", Color = Color3.fromRGB(250, 170, 210) },
	{ Id = "DarkPink", Name = "Dark Pink", Color = Color3.fromRGB(200, 50, 120) },
	{ Id = "LightPurple", Name = "Light Purple", Color = Color3.fromRGB(190, 150, 235) },
	{ Id = "DarkPurple", Name = "Dark Purple", Color = Color3.fromRGB(80, 30, 120) },
}

const stylesById: { [string]: HairStyle } = {}
for _, style in STYLES do
	stylesById[style.Id] = style
end
const colorsById: { [string]: HairColor } = {}
for _, color in COLORS do
	colorsById[color.Id] = color
end

const HairData = {}

HairData.STYLES = STYLES
HairData.COLORS = COLORS

function HairData.GetStyle(id: string?): HairStyle?
	return if id then stylesById[id] else nil
end

function HairData.GetColor(id: string?): HairColor?
	return if id then colorsById[id] else nil
end

-- Every cut a colonist of `gender` can wear (natural ones first)
function HairData.GetStylesFor(gender: Gender): { HairStyle }
	local list = {}
	for _, style in STYLES do
		if style.Gender == gender then
			table.insert(list, style)
		end
	end
	return list
end

function HairData.IsStyleFor(id: string, gender: Gender): boolean
	local style = stylesById[id]
	return style ~= nil and style.Gender == gender
end

-- Natural colour: 40% black, 35% brown, 23% blonde, 2% orange
function HairData.RollColor(random: Random): string
	local roll = random:NextNumber() * 100
	for _, color in COLORS do
		local weight = color.Weight
		if weight then
			if roll < weight then
				return color.Id
			end
			roll -= weight
		end
	end
	return COLORS[1].Id
end

-- One of the gender's two natural cuts
function HairData.RollStyle(gender: Gender, random: Random): string
	local natural = {}
	for _, style in STYLES do
		if style.Gender == gender and style.Natural then
			table.insert(natural, style.Id)
		end
	end
	return natural[random:NextInteger(1, #natural)]
end

return HairData
