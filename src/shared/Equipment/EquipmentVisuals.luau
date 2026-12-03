--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const EquipmentData = require(script.Parent.EquipmentData)

-- Looks of tools and armor from ReplicatedStorage.Assets.Equipment.<ItemType> (a Model).
-- Missing assets give nothing (tools fall back to ToolController's placeholder).
--   Tools: a part (or attachment) named "Handle" is the grip.
--   Armor: every part is placed relative to the body part it belongs to, keeping its offset
--   from the Model's pivot (so author each piece around its body part's origin). The part's
--   "BodyPart" string attribute names that R15 body part; otherwise the slot's default.
const EquipmentVisuals = {}

export type ArmorPart = {
	Part: BasePart,
	-- R15 body part name
	BodyPart: string,
	-- From the body part's CFrame
	Offset: CFrame,
}

const DEFAULT_BODY_PARTS: { [string]: string } = {
	Helmet = "Head",
	Chestplate = "UpperTorso",
	Leggings = "LowerTorso",
	Boots = "Foot",
}
-- Attribute on welded armor models in a character (so a resync can find and replace them)
const ARMOR_ATTRIBUTE = "EquipmentArmor"

function EquipmentVisuals.GetModel(itemType: string): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Equipment")
	local model = folder and folder:FindFirstChild(itemType)
	return if model and model:IsA("Model") then model else nil
end

local function prepare(part: BasePart)
	part.Anchored = false
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
end

-- A Tool from the item's model, or nil when there is no model
function EquipmentVisuals.BuildTool(itemType: string, name: string): Tool?
	local model = EquipmentVisuals.GetModel(itemType)
	if not model then
		return nil
	end
	local clone = model:Clone()
	local tool = Instance.new("Tool")
	tool.Name = name

	local handle = clone:FindFirstChild("Handle", true)
	local handlePart: BasePart
	if handle and handle:IsA("BasePart") then
		handlePart = handle
	else
		-- An attachment (or nothing): an invisible grip part there
		handlePart = Instance.new("Part")
		handlePart.Size = Vector3.new(0.2, 0.2, 0.2)
		handlePart.Transparency = 1
		handlePart.CFrame = if handle and handle:IsA("Attachment")
			then handle.WorldCFrame
			else clone:GetPivot()
	end
	handlePart.Name = "Handle"
	for _, descendant in clone:GetDescendants() do
		if descendant:IsA("BasePart") then
			prepare(descendant)
			if descendant ~= handlePart then
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = handlePart
				weld.Part1 = descendant
				weld.Parent = handlePart
			end
		end
	end
	handlePart.Massless = false
	handlePart.Parent = tool
	for _, child in clone:GetChildren() do
		child.Parent = tool
	end
	clone:Destroy()
	return tool
end

-- The armor model's parts with the R15 body part each follows; nil without a model or for
-- items that aren't armor
function EquipmentVisuals.GetArmorParts(itemType: string): (Model?, { ArmorPart })
	local armor = EquipmentData.GetArmor(itemType)
	local model = armor and EquipmentVisuals.GetModel(itemType)
	local list: { ArmorPart } = {}
	if not armor or not model then
		return nil, list
	end
	local clone = model:Clone()
	local pivot = clone:GetPivot()
	for _, part in clone:GetDescendants() do
		if not part:IsA("BasePart") then
			continue
		end
		prepare(part)
		local attrOffset = part:GetAttribute("Offset")
		local offset = if typeof(attrOffset) == "CFrame"
			then attrOffset
			else pivot:ToObjectSpace(part.CFrame)
		local bodyPart = part:GetAttribute("BodyPart")
		local name = if typeof(bodyPart) == "string"
			then bodyPart
			else DEFAULT_BODY_PARTS[armor.Slot]
		if name == "Foot" then
			-- Boots without attributes: left or right by side (the rig's left is -X)
			name = if offset.Position.X < 0 then "LeftFoot" else "RightFoot"
		end
		table.insert(list, { Part = part, BodyPart = name, Offset = offset })
	end
	return clone, list
end

-- Welds the item's model into an R15 rig's right hand, its Handle's RightGripAttachment on the
-- hand's (as a held Tool sits). Returns the model, or nil when there is no model or hand.
function EquipmentVisuals.HoldTool(character: Model, itemType: string): Model?
	local hand = character:FindFirstChild("RightHand")
	local handGrip = hand and hand:FindFirstChild("RightGripAttachment")
	local model = EquipmentVisuals.GetModel(itemType)
	if
		not (hand and hand:IsA("BasePart") and handGrip and handGrip:IsA("Attachment") and model)
	then
		return nil
	end
	local clone = model:Clone()
	local handle = clone:FindFirstChild("Handle", true)
	local grip = handle and handle:FindFirstChild("RightGripAttachment")
	local from = if grip and grip:IsA("Attachment")
		then grip.WorldCFrame
		elseif handle and handle:IsA("BasePart") then handle.CFrame
		elseif handle and handle:IsA("Attachment") then handle.WorldCFrame
		else clone:GetPivot()
	clone:PivotTo(handGrip.WorldCFrame * from:Inverse() * clone:GetPivot())
	for _, descendant in clone:GetDescendants() do
		if descendant:IsA("BasePart") then
			prepare(descendant)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = hand
			weld.Part1 = descendant
			weld.Parent = descendant
		end
	end
	clone.Name = itemType
	clone.Parent = character
	return clone
end

-- Welds the armor in `bag` onto an R15 character, replacing what was welded before
function EquipmentVisuals.DressCharacter(character: Model, itemTypes: { string })
	for _, child in character:GetChildren() do
		if child:GetAttribute(ARMOR_ATTRIBUTE) then
			child:Destroy()
		end
	end
	for _, itemType in itemTypes do
		local clone, parts = EquipmentVisuals.GetArmorParts(itemType)
		if not clone then
			continue
		end
		local any = false
		for _, entry in parts do
			local body = character:FindFirstChild(entry.BodyPart)
			if body and body:IsA("BasePart") then
				entry.Part.CFrame = body.CFrame * entry.Offset
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = body
				weld.Part1 = entry.Part
				weld.Parent = entry.Part
				any = true
			else
				entry.Part:Destroy()
			end
		end
		if any then
			clone.Name = itemType
			clone:SetAttribute(ARMOR_ATTRIBUTE, true)
			clone.Parent = character
		else
			clone:Destroy()
		end
	end
end

return table.freeze(EquipmentVisuals)
