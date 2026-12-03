--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const BuildingData = require(Shared.Buildings.BuildingData)
const BuildingPlacement = require(Shared.Buildings.BuildingPlacement)
const BuildingUnlocks = require(Shared.Buildings.BuildingUnlocks)
const FarmData = require(Shared.Farm.FarmData)
const ColonyStore = require(script.Parent.ColonyStore)
const FieldTerrain = require(script.Parent.FieldTerrain)
const CropArt = require(script.Parent.FieldCropArt)

-- What one wedge shows, and the model drawing it
type DrawnWedge = {
	Key: string,
	Model: Model?,
}

type DrawnField = {
	Pivot: CFrame,
	Level: number,
	Holder: Model,
	Wedges: { [number]: DrawnWedge },
}

-- Seconds between growth checks (models are only rebuilt when a wedge's stage changes)
const UPDATE_INTERVAL = 1

-- Draws the crops growing on every crop field (Farmer's Hut) of the local player's colony:
-- workspace.MyColony.Fields.<BuildingId>.Wedge<N>. Growth comes from each plot's PlantedAt and
-- the server clock (FarmData.GetStage), so nothing is sent while crops grow.
const FieldView = {}

local started = false

const drawn: { [string]: DrawnField } = {}
local holderFolder: Folder? = nil

-- One crop piece: a sprite plane (transparent, image on both faces) or a coloured prism
local function newPiece(piece: CropArt.Piece, cframe: CFrame): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Size = piece.Size
	const rotation = piece.Rotation
	part.CFrame = cframe
		* CFrame.new(piece.Position)
		* CFrame.fromEulerAngles(
			math.rad(rotation.X),
			math.rad(rotation.Y),
			math.rad(rotation.Z),
			Enum.RotationOrder.ZYX
		)
	const image = piece.Image
	if image then
		-- Planes pivot on their base; shift up to the centre
		part.CFrame *= CFrame.new(0, piece.Size.Y / 2, 0)
		part.Transparency = 1
		for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
			local decal = Instance.new("Decal")
			decal.Texture = image
			decal.Face = face
			decal.ResampleMode = Enum.ResamplerMode.Pixelated
			decal.Parent = part
		end
	else
		part.Color = piece.Color or Color3.new(1, 1, 1)
	end
	return part
end

local function buildWedge(pivot: CFrame, wedge: number, crop: string, stage: number): Model
	local model = Instance.new("Model")
	model.Name = `Wedge{wedge}`
	model:SetAttribute("Crop", crop)
	model:SetAttribute("Stage", stage)
	local pieces = CropArt[`{crop}{stage}`]
	for row = 1, FarmData.ROWS_PER_WEDGE do
		-- One seed fills the whole row: a plant (Blockbench planes + prisms) at every spot
		local strip = Instance.new("Model")
		strip.Name = `Row{row}`
		for index, spot in FarmData.GetRowSpots(wedge, row) do
			local random = Random.new(wedge * 10000 + row * 100 + index)
			-- Face outward from the hut, with a little random twist
			local centre = Vector3.new(spot.X, FarmData.ROW_HEIGHT, spot.Z)
			local base = pivot
				* CFrame.lookAt(centre, centre + Vector3.new(spot.X, 0, spot.Z))
				* CFrame.Angles(0, random:NextNumber(-0.3, 0.3), 0)
			for _, piece in pieces do
				newPiece(piece, base).Parent = strip
			end
		end
		strip.Parent = model
	end
	return model
end

local function clearField(field: DrawnField)
	field.Holder:Destroy()
	table.clear(field.Wedges)
end

-- Redraws wedges whose crop or stage changed; everything when a hut moved or changed level
local function refresh()
	local folder = holderFolder
	if not folder then
		return
	end
	local now = workspace:GetServerTimeNow()
	local fields = ColonyStore.Fields()
	local seen: { [string]: boolean } = {}

	for _, saved in ColonyStore.Buildings() do
		local placement = saved.Placement
		local field = fields[saved.Id]
		if
			not placement
			or not field
			or not BuildingData[saved.Id].Components.Field
			or not BuildingUnlocks.IsBuilt(saved.Id, saved.Level)
		then
			continue
		end
		seen[saved.Id] = true

		local pivot = BuildingPlacement.ToCFrame(placement)
		local old = drawn[saved.Id]
		if old and (old.Pivot ~= pivot or old.Level ~= saved.Level) then
			clearField(old)
			drawn[saved.Id] = nil
		end
		local current: DrawnField = drawn[saved.Id]
			or {
				Pivot = pivot,
				Level = saved.Level,
				Holder = Instance.new("Model"),
				Wedges = {},
			}
		if not current.Holder.Parent then
			current.Holder.Name = saved.Id
			FieldTerrain(current.Holder, pivot, saved.Level)
			current.Holder.Parent = folder
		end
		drawn[saved.Id] = current

		for wedge = 1, FarmData.WEDGE_COUNT do
			local plot = field[wedge] or {}
			local info = FarmData.GetCrop(plot.Crop)
			local crop = if info then info.Id else nil
			local stage = if FarmData.IsUnlocked(wedge, saved.Level)
				then FarmData.GetStage(plot, now)
				else 0
			local key = if crop and stage > 0 then `{crop}:{stage}` else ""
			local entry = current.Wedges[wedge]
			if entry and entry.Key == key then
				continue
			end
			if entry and entry.Model then
				entry.Model:Destroy()
			end
			local model = if crop and stage > 0 then buildWedge(pivot, wedge, crop, stage) else nil
			if model then
				model.Parent = current.Holder
			end
			current.Wedges[wedge] = { Key = key, Model = model }
		end
	end

	for id, field in drawn do
		if not seen[id] then
			clearField(field)
			drawn[id] = nil
		end
	end
end

function FieldView.Start()
	if started then
		return
	end
	started = true

	local colonyFolder = workspace:FindFirstChild("MyColony") or workspace
	local folder = Instance.new("Folder")
	folder.Name = "Fields"
	folder.Parent = colonyFolder
	holderFolder = folder

	vide.root(function()
		vide.effect(function()
			ColonyStore.Buildings()
			ColonyStore.Fields()
			vide.untrack(refresh)
		end)
	end)

	local elapsed = 0
	RunService.Heartbeat:Connect(function(deltaTime)
		elapsed += deltaTime
		if elapsed < UPDATE_INTERVAL then
			return
		end
		elapsed = 0
		refresh()
	end)
end

return FieldView
