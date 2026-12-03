--!strict

export type ResourceId = "Wood" | "Stone" | "Ore" | "Food"
export type ToolType = "Axe" | "Pickaxe" | "Rod"
export type NodeId =
	"Tree"
	| "BigTree"
	| "Rock"
	| "Boulder"
	| "OreRock"
	| "RichOre"
	| "Bush"
	| "Cache"

-- One roll of a node's loot table (supply caches)
export type LootRoll = {
	Resource: ResourceId,
	Min: number,
	Max: number,
}

export type ToolInfo = {
	Id: string,
	Name: string,
	Type: ToolType,
	-- Gather speed multiplier; better tools are faster
	Speed: number,
	-- Material tier (1 Wooden, 2 Stone, 3 Copper); nodes can need a minimum
	Tier: number,
}

-- A gatherable object in the wilds (tree, rock...)
export type NodeInfo = {
	Id: NodeId,
	Name: string,
	Resource: ResourceId,
	Yield: number,
	-- Seconds to gather with a Speed 1 tool
	GatherTime: number,
	-- nil when no tool is needed (bare hands)
	Tool: ToolType?,
	-- Lowest tool tier that can gather it (1 Wooden, 2 Stone...); nil = any
	MinTier: number?,
	RespawnTime: number,
	-- Gathers before the node is used up (big trees and boulders take several)
	Hits: number,
	-- Caches drop a random mix instead of Yield x Resource
	Loot: { LootRoll }?,
}

const RESOURCES: { ResourceId } = { "Wood", "Stone", "Ore", "Food" }

const NODES: { [NodeId]: NodeInfo } = {
	Tree = {
		Id = "Tree",
		Name = "Tree",
		Resource = "Wood",
		Yield = 5,
		GatherTime = 3,
		Tool = nil,
		RespawnTime = 60,
		Hits = 1,
	},
	Rock = {
		Id = "Rock",
		Name = "Rock",
		Resource = "Stone",
		Yield = 4,
		GatherTime = 4,
		Tool = "Pickaxe",
		MinTier = 1,
		RespawnTime = 90,
		Hits = 1,
	},
	OreRock = {
		Id = "OreRock",
		Name = "Ore Rock",
		Resource = "Ore",
		Yield = 2,
		GatherTime = 6,
		Tool = "Pickaxe",
		MinTier = 2,
		RespawnTime = 180,
		Hits = 1,
	},
	Bush = {
		Id = "Bush",
		Name = "Berry Bush",
		Resource = "Food",
		Yield = 3,
		GatherTime = 2,
		Tool = nil,
		RespawnTime = 45,
		Hits = 1,
	},
	BigTree = {
		Id = "BigTree",
		Name = "Ancient Tree",
		Resource = "Wood",
		Yield = 4,
		GatherTime = 4,
		Tool = nil,
		RespawnTime = 240,
		Hits = 3,
	},
	Boulder = {
		Id = "Boulder",
		Name = "Boulder",
		Resource = "Stone",
		Yield = 4,
		GatherTime = 5,
		Tool = "Pickaxe",
		MinTier = 1,
		RespawnTime = 300,
		Hits = 3,
	},
	RichOre = {
		Id = "RichOre",
		Name = "Rich Ore Vein",
		Resource = "Ore",
		Yield = 2,
		GatherTime = 6,
		Tool = "Pickaxe",
		MinTier = 2,
		RespawnTime = 420,
		Hits = 3,
	},
	Cache = {
		Id = "Cache",
		Name = "Supply Cache",
		Resource = "Food",
		Yield = 0,
		GatherTime = 3,
		Tool = nil,
		RespawnTime = 900,
		Hits = 1,
		Loot = {
			{ Resource = "Wood", Min = 2, Max = 6 },
			{ Resource = "Stone", Min = 1, Max = 5 },
			{ Resource = "Ore", Min = 0, Max = 3 },
			{ Resource = "Food", Min = 2, Max = 5 },
		},
	},
}

const TOOLS: { [string]: ToolInfo } = {
	-- Crafted at the Crafting Bench and kept in the backpack (pickaxes/axes are EquipmentData tools)
	FishingRod = { Id = "FishingRod", Name = "Fishing Rod", Type = "Rod", Speed = 1, Tier = 1 },
}

-- Seconds to gather a node with the given tool, or nil when the right tool isn't equipped
local function getGatherTime(node: NodeInfo, tool: ToolInfo?): number?
	if not node.Tool then
		return node.GatherTime
	end

	if not tool or tool.Type ~= node.Tool or tool.Tier < (node.MinTier or 1) then
		return nil
	end

	return node.GatherTime / tool.Speed
end

return {
	RESOURCES = RESOURCES,
	NODES = NODES,
	TOOLS = TOOLS,
	-- Horizontal studs between the player and a node's base
	GATHER_RANGE = 14,
	-- Nodes deep in a wild area (Richness 1) yield this much more (+100%)
	RICHNESS_YIELD_BONUS = 1,
	-- Gathering again within this many seconds of the last gather grows a streak
	STREAK_WINDOW = 6,
	-- Extra yield per streak step, and the most steps that count
	STREAK_BONUS = 0.1,
	MAX_STREAK = 5,
	-- Fishing with a held Fishing Rod: cast reach (horizontal studs), seconds until a bite,
	-- and seconds the player has to click once the bobber dips
	FISH_RANGE = 40,
	BITE_TIME = { Min = 4, Max = 10 },
	BITE_WINDOW = 1.4,
	GetGatherTime = getGatherTime,
}
