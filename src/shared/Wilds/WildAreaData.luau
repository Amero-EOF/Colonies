--!strict

const ResourceData = require(script.Parent.Parent.Resources.ResourceData)

type NodeId = ResourceData.NodeId

export type WildAreaId = "Forest"

-- A meandering river. Distances are studs from the area's centre.
export type RiverInfo = {
	-- World axis it flows along
	Axis: "X" | "Z",
	-- Centreline offset across the flow
	Offset: number,
	-- Meander size and length
	Amplitude: number,
	Wavelength: number,
	Width: number,
	-- Along-flow range it covers (defaults to the whole area)
	Start: number?,
	Stop: number?,
	-- Index of the river this one flows into; it ends on that river's centreline
	Joins: number?,
}

export type LakeInfo = {
	X: number,
	Z: number,
	Radius: number,
}

-- Heights are studs above the area's floor (the top of its Ground part)
export type TerrainInfo = {
	LandHeight: number,
	WaterLevel: number,
	-- Deepest point of a river or lake below WaterLevel
	MaxDepth: number,
	-- Rolling hills
	HillHeight: number,
	HillScale: number,
	-- Sharp rocky ridges with cliff sides
	RidgeHeight: number,
	RidgeScale: number,
	-- Hills rising along the border keep players in
	EdgeHeight: number,
	EdgeWidth: number,
	Rivers: { RiverInfo },
	Lakes: { LakeInfo },
}

-- Where (and how densely) a node type grows. Nodes grow in clusters: a noise field picks
-- groves/outcrops/veins and only candidate spots above Threshold may hold one.
export type NodeRule = {
	Id: NodeId,
	-- Studs across one cluster
	ClusterScale: number,
	-- 0..1; higher means fewer, smaller clusters
	Threshold: number,
	-- Chance a candidate spot in the densest part of a cluster holds one
	Density: number,
	-- Studs kept clear around it
	Spacing: number,
	-- Only this deep into the area (Richness 0 at the camp, 1 at the far edge)
	MinRichness: number?,
	-- Terrain steepness (rise per stud) it needs
	MinSlope: number?,
	MaxSlope: number?,
	-- Only within this many studs of water
	NearWater: number?,
	-- Only within this many studs of rocky ground (slate/rock cliffs and ridges)
	NearRock: number?,
}

-- A wild area lives in workspace.Wilds.<Id>; its terrain and nodes are generated over the
-- parts in its Ground folder
export type WildAreaInfo = {
	Id: WildAreaId,
	Name: string,
	Description: string,
	-- Spire level needed to teleport here
	UnlockLevel: number,
	-- Arrival clearing (offset from the area's centre); resources get richer away from it
	Camp: Vector2,
	CampRadius: number,
	Terrain: TerrainInfo,
	-- Checked in order; rarer nodes first so they get their spots
	Nodes: { NodeRule },
}

const AREAS: { WildAreaInfo } = {
	{
		Id = "Forest",
		Name = "Forest",
		Description = "Dense woods cut by rivers, with stony ridges and berries.",
		UnlockLevel = 1,
		Camp = Vector2.new(-60, -370),
		CampRadius = 40,
		Terrain = {
			LandHeight = 14,
			WaterLevel = 11,
			MaxDepth = 8,
			HillHeight = 20,
			HillScale = 260,
			RidgeHeight = 28,
			RidgeScale = 340,
			EdgeHeight = 40,
			EdgeWidth = 70,
			Rivers = {
				{ Axis = "Z", Offset = 110, Amplitude = 70, Wavelength = 420, Width = 26 },
				{
					Axis = "X",
					Offset = 160,
					Amplitude = 45,
					Wavelength = 300,
					Width = 16,
					Start = -560,
					Joins = 1,
				},
			},
			Lakes = {
				{ X = -270, Z = -60, Radius = 55 },
			},
		},
		Nodes = {
			{
				Id = "Cache",
				ClusterScale = 60,
				Threshold = 0.8,
				Density = 0.004,
				Spacing = 60,
				MinRichness = 0.25,
			},
			{
				Id = "RichOre",
				ClusterScale = 90,
				Threshold = 0.55,
				Density = 0.1,
				Spacing = 14,
				MinRichness = 0.55,
				MaxSlope = 1.2,
				NearRock = 12,
			},
			{
				Id = "OreRock",
				ClusterScale = 90,
				Threshold = 0.5,
				Density = 0.14,
				Spacing = 10,
				MinRichness = 0.2,
				MaxSlope = 1.2,
				NearRock = 18,
			},
			{
				Id = "Boulder",
				ClusterScale = 120,
				Threshold = 0.7,
				Density = 0.05,
				Spacing = 16,
				MinRichness = 0.35,
				MaxSlope = 0.6,
			},
			{
				Id = "Rock",
				ClusterScale = 110,
				Threshold = 0.4,
				Density = 0.16,
				Spacing = 10,
				MaxSlope = 1.2,
				NearRock = 24,
			},
			{
				Id = "BigTree",
				ClusterScale = 160,
				Threshold = 0.65,
				Density = 0.05,
				Spacing = 18,
				MinRichness = 0.3,
				MaxSlope = 0.5,
			},
			{
				Id = "Tree",
				ClusterScale = 160,
				Threshold = 0.5,
				Density = 0.12,
				Spacing = 11,
				MaxSlope = 0.6,
			},
			{
				Id = "Bush",
				ClusterScale = 70,
				Threshold = 0.55,
				Density = 0.15,
				Spacing = 8,
				MaxSlope = 0.5,
				NearWater = 40,
			},
		},
	},
}

local function get(id: unknown): WildAreaInfo?
	for _, area in AREAS do
		if area.Id == id then
			return area
		end
	end

	return nil
end

return {
	AREAS = AREAS,
	Get = get,
}
