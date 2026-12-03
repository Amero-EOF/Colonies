--!strict
-- Profession clothing (Assets/Models/OutfitsScripts): ReplicatedStorage.Assets.Outfits.<Job> is a
-- Model of MeshParts, each with a BodyPart (R15 part name) and Offset (CFrame from that part)
-- attribute, authored on ColonistRig's rest pose. Jobs without a model wear plain colours.

const ReplicatedStorage = game:GetService("ReplicatedStorage")

-- How hair shows under the job's headwear: Under = only blocks that fit inside a hat
-- (tall styles would poke through the crown), Hood = only the fringe
export type HairRule = "Under" | "Hood"

const HAIR: { [string]: HairRule } = {
	Builder = "Under",
	Courier = "Under",
	Farmer = "Under",
	Fisher = "Under",
	Forester = "Hood",
	Miner = "Under",
}
-- Highest hair block top (head space) that stays inside the hats
const HAT_CLEARANCE = 0.85
const OUTFIT_ATTRIBUTE = "ColonistOutfit"

const ColonistOutfits = {}

function ColonistOutfits.GetModel(job: string?): Model?
	if not job then
		return nil
	end
	const assets = ReplicatedStorage:FindFirstChild("Assets")
	const folder = assets and assets:FindFirstChild("Outfits")
	const model = folder and folder:FindFirstChild(job)
	return if model and model:IsA("Model") then model else nil
end

-- Whether a hair block (head-space centre + size) shows with the job's outfit on
function ColonistOutfits.ShowsHair(job: string?, offset: Vector3, size: Vector3): boolean
	const rule = if job and ColonistOutfits.GetModel(job) then HAIR[job] else nil
	if rule == "Under" then
		return offset.Y + size.Y / 2 <= HAT_CLEARANCE
	elseif rule == "Hood" then
		return offset.Z < -0.5 and offset.Y > 0.3
	end
	return true
end

-- Welds the job's outfit onto an R15 rig (call before ScaleTo), replacing a previous one
function ColonistOutfits.Dress(rig: Model, job: string?)
	for _, child in rig:GetChildren() do
		if child:GetAttribute(OUTFIT_ATTRIBUTE) then
			child:Destroy()
		end
	end
	const template = ColonistOutfits.GetModel(job)
	if not template then
		return
	end
	const clone = template:Clone()
	for _, part in clone:GetDescendants() do
		if not part:IsA("BasePart") then
			continue
		end
		const bodyName = part:GetAttribute("BodyPart")
		const offset = part:GetAttribute("Offset")
		const body = if typeof(bodyName) == "string" then rig:FindFirstChild(bodyName) else nil
		if not (body and body:IsA("BasePart") and typeof(offset) == "CFrame") then
			part:Destroy()
			continue
		end
		part.Anchored = false
		part.Massless = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.CFrame = body.CFrame * offset
		const weld = Instance.new("WeldConstraint")
		weld.Part0 = body
		weld.Part1 = part
		weld.Parent = part
	end
	clone.Name = "Outfit"
	clone:SetAttribute(OUTFIT_ATTRIBUTE, true)
	clone.Parent = rig
end

return table.freeze(ColonistOutfits)
