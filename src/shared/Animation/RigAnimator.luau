--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const crunchyroll = require(Packages.crunchyroll)
const ColonistRig = require(Shared.Colonist.ColonistRig)

-- Plays animations on R15 rigs (colonists and player characters) without uploading them:
-- Crunchyroll samples a clip's keyframes (a KeyframeSequence from ReplicatedStorage.Assets.
-- Animations, or one defined in code) and the result is written to the rig's Motor6D.Transform.
--
-- An animator has two layers: Base (idle, walk, ToolIdle) and Action (tool swings, eating...).
-- The action poses the joints its clip animates and the base the rest. Joints neither poses go
-- to rest, or with Release (player characters) back to whatever else drives them (the Animate
-- script). Changing either layer crossfades from the last pose.
const RigAnimator = {}

-- A limb's Transform, keyed by the R15 body part it moves (Motor6D.Part1 name)
export type PoseDef = { [string]: CFrame }

export type KeyDef = {
	Time: number,
	Poses: PoseDef,
	-- Towards the next key (default Linear / In)
	Style: Enum.PoseEasingStyle?,
	Direction: Enum.PoseEasingDirection?,
}

export type Clip = {
	Name: string,
	Length: number,
	Looped: boolean,
	-- Joints (crunchyroll limb index) the clip poses
	Mask: { [number]: true },
	-- Crunchyroll's input for this clip alone (alpha set before each solve)
	Tracks: { [crunchyroll.AnimationAsset]: crunchyroll.AnimationTrack },
	Track: crunchyroll.AnimationTrack,
}

type Layer = {
	Clip: Clip?,
	Started: number,
	Speed: number,
}

export type Animator = {
	-- By crunchyroll limb index (nil where the rig lacks that joint)
	Motors: { [number]: Motor6D },
	-- Unposed joints are left to other drivers instead of going to rest
	Release: boolean,
	-- Seconds added to looped clips' time, so rigs don't move in step
	Phase: number,
	Base: Layer,
	Action: Layer,
	-- This frame's target, the last written Transform, and the pose being faded from
	Target: { [number]: CFrame },
	Pose: { [number]: CFrame },
	From: { [number]: CFrame },
	FadeStart: number,
	FadeTime: number,
	-- Still writing Transforms (false once nothing is posed or fading)
	Active: boolean,
}

const DEFAULT_FADE = 0.2
const REST = CFrame.identity

-- One Crunchyroll rig samples every clip for every animator: only its per-limb transforms are
-- read, and those depend on the clip alone
local function buildRig(): crunchyroll.Rig
	local nodes: { [string]: crunchyroll.LimbInfo } = {}
	local root: crunchyroll.LimbInfo? = nil
	for _, joint in ColonistRig.JOINTS do
		local node: crunchyroll.LimbInfo = {
			name = joint.Part1,
			c0 = CFrame.new(joint.C0),
			c1 = CFrame.new(joint.C1),
			children = {},
		}
		nodes[joint.Part1] = node
		local parent = nodes[joint.Part0]
		local children = parent and parent.children
		if children then
			table.insert(children, node)
		else
			assert(not root, `{joint.Part1} has no parent joint`)
			root = node
		end
	end
	assert(root, "R15 joints have a root")
	return crunchyroll.create_rig(root)
end

const RIG = buildRig()
const LIMB_COUNT = #RIG.limbs
const NAME_TO_INDEX = RIG.limb_name_to_index

const clips: { [string]: Clip } = {}

local function newClip(name: string, sequence: KeyframeSequence, mask: { [number]: true }): Clip
	local asset = crunchyroll.load_keyframe_sequence(sequence, RIG)
	-- A start fade before 0 and a stop fade past the end keep Crunchyroll's fade at 1: the
	-- animator crossfades itself
	local track: crunchyroll.AnimationTrack = {
		alpha = 0,
		start_fade_time = -1,
		stop_fade_time = 2,
		weight = 1,
		priority = 0,
	}
	local clip: Clip = {
		Name = name,
		Length = asset.length,
		Looped = sequence.Loop,
		Mask = mask,
		Tracks = { [asset] = track },
		Track = track,
	}
	clips[name] = clip
	return clip
end

local function addMask(mask: { [number]: true }, pose: Pose)
	local index = NAME_TO_INDEX[pose.Name]
	if index and pose.Weight > 0 then
		mask[index] = true
	end
	for _, sub in pose:GetSubPoses() do
		if sub:IsA("Pose") then
			addMask(mask, sub)
		end
	end
end

-- A clip defined in code (built as a KeyframeSequence for Crunchyroll). A limb a key leaves out
-- holds its previous key's pose (rest before its first).
function RigAnimator.Define(name: string, looped: boolean, keys: { KeyDef }): Clip
	local sequence = Instance.new("KeyframeSequence")
	sequence.Loop = looped
	local mask: { [number]: true } = {}
	local held: PoseDef = {}
	for _, key in keys do
		for limb in key.Poses do
			held[limb] = REST
		end
	end
	-- Poses nest parent > child as on a real KeyframeSequence
	for _, key in keys do
		local keyframe = Instance.new("Keyframe")
		keyframe.Time = key.Time
		local made: { [string]: Pose } = {}
		local rootPose = Instance.new("Pose")
		rootPose.Name = "HumanoidRootPart"
		rootPose.Weight = 0
		keyframe:AddPose(rootPose)
		made.HumanoidRootPart = rootPose
		for _, joint in ColonistRig.JOINTS do
			local limb = joint.Part1
			local pose = Instance.new("Pose")
			pose.Name = limb
			local cframe = key.Poses[limb] or held[limb]
			if cframe then
				held[limb] = cframe
				pose.CFrame = cframe
				pose.Weight = 1
				pose.EasingStyle = key.Style or Enum.PoseEasingStyle.Linear
				pose.EasingDirection = key.Direction or Enum.PoseEasingDirection.In
				local index = NAME_TO_INDEX[limb]
				if index then
					mask[index] = true
				end
			else
				pose.Weight = 0
			end
			made[joint.Part0]:AddSubPose(pose)
			made[limb] = pose
		end
		sequence:AddKeyframe(keyframe)
	end
	local clip = newClip(name, sequence, mask)
	sequence:Destroy()
	return clip
end

-- A defined clip, else the KeyframeSequence ReplicatedStorage.Assets.Animations.<name> (loaded
-- once); nil when there is neither
function RigAnimator.GetClip(name: string): Clip?
	local clip = clips[name]
	if clip then
		return clip
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Animations")
	local sequence = folder and folder:FindFirstChild(name)
	if not (sequence and sequence:IsA("KeyframeSequence")) then
		return nil
	end
	local mask: { [number]: true } = {}
	for _, keyframe in sequence:GetKeyframes() do
		if keyframe:IsA("Keyframe") then
			for _, pose in keyframe:GetPoses() do
				if pose:IsA("Pose") then
					addMask(mask, pose)
				end
			end
		end
	end
	return newClip(name, sequence, mask)
end

-- An animator for an R15 model's joints, or nil when it isn't R15 (no LowerTorso Root joint)
function RigAnimator.Bind(model: Model, release: boolean, phase: number?): Animator?
	local motors: { [number]: Motor6D } = {}
	for index, limb in RIG.limbs do
		local part = model:FindFirstChild(limb.name)
		if not part then
			continue
		end
		for _, child in part:GetChildren() do
			if child:IsA("Motor6D") and child.Part1 == part then
				motors[index] = child
				break
			end
		end
	end
	if not motors[NAME_TO_INDEX.LowerTorso] then
		return nil
	end
	return {
		Motors = motors,
		Release = release,
		Phase = phase or 0,
		Base = { Clip = nil, Started = 0, Speed = 1 },
		Action = { Clip = nil, Started = 0, Speed = 1 },
		Target = {},
		Pose = {},
		From = {},
		FadeStart = 0,
		FadeTime = 0,
		Active = false,
	}
end

-- Puts a clip (or nothing) on a layer. The same clip keeps playing unless restart; speed just
-- changes its rate.
function RigAnimator.Play(
	animator: Animator,
	layerName: "Base" | "Action",
	clip: Clip?,
	now: number,
	speed: number?,
	restart: boolean?,
	fadeTime: number?
)
	local layer = if layerName == "Base" then animator.Base else animator.Action
	if layer.Clip == clip and not restart then
		if speed and speed ~= layer.Speed then
			-- Keep the phase while the rate changes
			layer.Started = now - (now - layer.Started) * layer.Speed / speed
			layer.Speed = speed
		end
		return
	end
	layer.Clip = clip
	layer.Started = now
	layer.Speed = speed or 1
	-- Crossfade from the current pose (a released joint's is its other driver's)
	local motors, pose, from = animator.Motors, animator.Pose, animator.From
	for index = 1, LIMB_COUNT do
		local motor = motors[index]
		local current = pose[index]
		if current then
			from[index] = current
		elseif motor then
			from[index] = motor.Transform
		else
			from[index] = nil
		end
	end
	animator.FadeStart = now
	animator.FadeTime = fadeTime or DEFAULT_FADE
	animator.Active = true
end

-- Whether the layer's clip is still running (looped clips always are)
function RigAnimator.IsPlaying(
	animator: Animator,
	layerName: "Base" | "Action",
	now: number
): boolean
	local layer = if layerName == "Base" then animator.Base else animator.Action
	local clip = layer.Clip
	if not clip then
		return false
	end
	return clip.Looped or (now - layer.Started) * layer.Speed < clip.Length
end

local function sample(animator: Animator, layer: Layer, now: number): Clip?
	local clip = layer.Clip
	if not clip then
		return nil
	end
	local time = (now - layer.Started) * layer.Speed
	local length = clip.Length
	local alpha = 0
	if length > 0 then
		alpha = if clip.Looped
			then ((time + animator.Phase) % length) / length
			else math.clamp(time / length, 0, 1)
	end
	clip.Track.alpha = alpha
	crunchyroll.solve_animation(RIG, clip.Tracks, REST)
	return clip
end

local function limbTransform(index: number): CFrame
	local node = RIG.limb_transforms[index]
	local position, quat = node.position, node.quat_vector
	return CFrame.new(position.x, position.y, position.z, quat.x, quat.y, quat.z, node.quat_scalar)
end

-- Poses the rig for this moment (each frame; for player characters after the Animator's step,
-- e.g. in PreSimulation)
function RigAnimator.Step(animator: Animator, now: number)
	-- A finished one-shot gives its joints back
	if animator.Action.Clip and not RigAnimator.IsPlaying(animator, "Action", now) then
		RigAnimator.Play(animator, "Action", nil, now)
	end
	if not animator.Active then
		return
	end
	local fade = if animator.FadeTime > 0
		then math.clamp((now - animator.FadeStart) / animator.FadeTime, 0, 1)
		else 1
	local motors, target, pose, from =
		animator.Motors, animator.Target, animator.Pose, animator.From
	local actionClip = animator.Action.Clip
	local posed = false

	-- The base, then the action over the joints it poses
	local baseClip = sample(animator, animator.Base, now)
	for index = 1, LIMB_COUNT do
		if motors[index] and baseClip and baseClip.Mask[index] then
			target[index] = limbTransform(index)
			posed = true
		else
			target[index] = nil
		end
	end
	if actionClip then
		sample(animator, animator.Action, now)
		for index in actionClip.Mask do
			if motors[index] then
				target[index] = limbTransform(index)
				posed = true
			end
		end
	end

	for index = 1, LIMB_COUNT do
		local motor = motors[index]
		if not motor then
			continue
		end
		local goal = target[index]
		if not goal then
			if not animator.Release then
				goal = REST
			elseif fade >= 1 then
				pose[index] = nil
				continue
			else
				goal = motor.Transform
			end
		end
		local start = from[index]
		local result = if start and fade < 1 then start:Lerp(goal, fade) else goal
		motor.Transform = result
		pose[index] = result
	end
	-- Nothing posed and nothing left to fade: stop writing until the next Play
	if not posed and fade >= 1 then
		animator.Active = false
	end
end

return table.freeze(RigAnimator)
