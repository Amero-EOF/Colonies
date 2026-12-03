--!strict

-- A blocky R15 body built in code (no Studio asset, no Humanoid): the standard R15 parts joined
-- by Motor6Ds named as on a real character (Root, Waist, Neck, LeftShoulder, ...) between their
-- Rig attachments, so standard R15 KeyframeSequences and armor (EquipmentVisuals: BodyPart +
-- Offset) fit it. Only the HumanoidRootPart is anchored: move it and the limbs follow their
-- joints' Transform (RigAnimator).
const ColonistRig = {}

export type Joint = {
	-- The Motor6D, parented to Part1
	Name: string,
	Part0: string,
	Part1: string,
	-- Its Rig attachment positions in Part0 and Part1 (standard R15 at scale 1)
	C0: Vector3,
	C1: Vector3,
}

export type Colors = {
	Skin: Color3,
	Shirt: Color3,
	Pants: Color3,
}

type Wear = "Skin" | "Shirt" | "Pants"

-- The default blocky R15 body's part sizes, and what each wears
const PARTS: { [string]: { Size: Vector3, Wear: Wear } } = {
	HumanoidRootPart = { Size = Vector3.new(2, 2, 1), Wear = "Skin" },
	LowerTorso = { Size = Vector3.new(1.99, 0.4, 1), Wear = "Shirt" },
	UpperTorso = { Size = Vector3.new(1.94, 1.7, 1), Wear = "Shirt" },
	Head = { Size = Vector3.new(1.16, 1.18, 1.16), Wear = "Skin" },
}
for _, side in { "Left", "Right" } do
	PARTS[`{side}UpperArm`] = { Size = Vector3.new(1, 1.24, 1), Wear = "Shirt" }
	PARTS[`{side}LowerArm`] = { Size = Vector3.new(1, 1.12, 1), Wear = "Shirt" }
	PARTS[`{side}Hand`] = { Size = Vector3.new(0.98, 0.32, 1.03), Wear = "Shirt" }
	PARTS[`{side}UpperLeg`] = { Size = Vector3.new(0.99, 1.36, 0.97), Wear = "Pants" }
	PARTS[`{side}LowerLeg`] = { Size = Vector3.new(0.99, 1.3, 0.97), Wear = "Pants" }
	PARTS[`{side}Foot`] = { Size = Vector3.new(1.01, 0.31, 1), Wear = "Pants" }
end

local function joint(name: string, part0: string, part1: string, c0: Vector3, c1: Vector3): Joint
	return { Name = name, Part0 = part0, Part1 = part1, C0 = c0, C1 = c1 }
end

-- Parents before children
const JOINTS: { Joint } = {
	joint("Root", "HumanoidRootPart", "LowerTorso", Vector3.new(0, -1, 0), Vector3.new(0, -0.2, 0)),
	joint("Waist", "LowerTorso", "UpperTorso", Vector3.new(0, 0.2, 0), Vector3.new(0, -0.849, 0)),
	joint("Neck", "UpperTorso", "Head", Vector3.new(0, 0.849, 0), Vector3.new(0, -0.576, 0)),
}
for _, side in { "Left", "Right" } do
	-- The rig's left is -X
	local x = if side == "Left" then -1 else 1
	local upperArm, lowerArm = `{side}UpperArm`, `{side}LowerArm`
	local upperLeg, lowerLeg = `{side}UpperLeg`, `{side}LowerLeg`
	table.insert(
		JOINTS,
		joint(
			`{side}Shoulder`,
			"UpperTorso",
			upperArm,
			Vector3.new(0.972 * x, 0.598, 0),
			Vector3.new(-0.501 * x, 0.419, 0)
		)
	)
	table.insert(
		JOINTS,
		joint(
			`{side}Elbow`,
			upperArm,
			lowerArm,
			Vector3.new(0, -0.355, 0),
			Vector3.new(0, 0.275, 0)
		)
	)
	table.insert(
		JOINTS,
		joint(
			`{side}Wrist`,
			lowerArm,
			`{side}Hand`,
			Vector3.new(0, -0.532, 0),
			Vector3.new(0, 0.132, 0)
		)
	)
	table.insert(
		JOINTS,
		joint(
			`{side}Hip`,
			"LowerTorso",
			upperLeg,
			Vector3.new(0.498 * x, -0.2, 0),
			Vector3.new(0, 0.471, 0)
		)
	)
	table.insert(
		JOINTS,
		joint(`{side}Knee`, upperLeg, lowerLeg, Vector3.new(0, -0.449, 0), Vector3.new(0, 0.413, 0))
	)
	table.insert(
		JOINTS,
		joint(
			`{side}Ankle`,
			lowerLeg,
			`{side}Foot`,
			Vector3.new(0, -0.596, 0),
			Vector3.new(0, 0.106, 0)
		)
	)
end
table.freeze(JOINTS)

-- Where tools are held (EquipmentVisuals.HoldTool), as on a real R15 hand
const GRIP = CFrame.new(0, -0.158, 0) * CFrame.Angles(-math.pi / 2, 0, 0)

-- HumanoidRootPart centre above the soles at rest (scale 1)
local function rootHeight(): number
	local y = 0
	for _, entry in JOINTS do
		if
			entry.Name == "Root"
			or entry.Name == "LeftHip"
			or entry.Name == "LeftKnee"
			or entry.Name == "LeftAnkle"
		then
			y += entry.C0.Y - entry.C1.Y
		end
	end
	return -y + PARTS.LeftFoot.Size.Y / 2
end

ColonistRig.JOINTS = JOINTS
ColonistRig.ROOT_HEIGHT = rootHeight()

-- A rig at the origin, at scale 1 (Model:ScaleTo after dressing it). Not parented.
function ColonistRig.Build(name: string, colors: Colors): (Model, { [string]: BasePart })
	local model = Instance.new("Model")
	model.Name = name
	local parts: { [string]: BasePart } = {}
	for partName, info in PARTS do
		local part = Instance.new("Part")
		part.Name = partName
		part.Size = info.Size
		part.Color = if info.Wear == "Skin"
			then colors.Skin
			elseif info.Wear == "Shirt" then colors.Shirt
			else colors.Pants
		part.Anchored = partName == "HumanoidRootPart"
		part.Massless = true
		part.CanCollide = false
		part.CanTouch = false
		-- The torso is what prompts and clicks find
		part.CanQuery = partName == "UpperTorso"
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Parent = model
		parts[partName] = part
	end
	local root = parts.HumanoidRootPart
	root.Transparency = 1
	root.CastShadow = false
	root.CFrame = CFrame.identity
	model.PrimaryPart = root

	for _, entry in JOINTS do
		local part0, part1 = parts[entry.Part0], parts[entry.Part1]
		local attachmentName = `{entry.Name}RigAttachment`
		local a0 = Instance.new("Attachment")
		a0.Name = attachmentName
		a0.Position = entry.C0
		a0.Parent = part0
		local a1 = Instance.new("Attachment")
		a1.Name = attachmentName
		a1.Position = entry.C1
		a1.Parent = part1
		-- At rest; the joint keeps it there (and poses it) once in the world
		part1.CFrame = part0.CFrame * CFrame.new(entry.C0 - entry.C1)
		local motor = Instance.new("Motor6D")
		motor.Name = entry.Name
		motor.Part0 = part0
		motor.Part1 = part1
		motor.C0 = CFrame.new(entry.C0)
		motor.C1 = CFrame.new(entry.C1)
		motor.Parent = part1
	end
	for _, side in { "Left", "Right" } do
		local grip = Instance.new("Attachment")
		grip.Name = `{side}GripAttachment`
		grip.CFrame = GRIP
		grip.Parent = parts[`{side}Hand`]
	end
	return model, parts
end

return table.freeze(ColonistRig)
