--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared

const RigAnimator = require(Shared.Animation.RigAnimator)

-- The colonists' own clips, defined in code (no animation assets) for RigAnimator. Tool swings
-- come from the KeyframeSequences in ReplicatedStorage.Assets.Animations instead.
const ColonistAnimations = {}

type Clip = RigAnimator.Clip
type PoseDef = RigAnimator.PoseDef
type KeyDef = RigAnimator.KeyDef

const CUBIC = Enum.PoseEasingStyle.Cubic
-- Towards the next key: In speeds up into it (a falling body, a blow), Out slows into it
const IN = Enum.PoseEasingDirection.In
const OUT = Enum.PoseEasingDirection.Out
const IN_OUT = Enum.PoseEasingDirection.InOut

-- A limb's pitch in degrees: positive swings an arm or leg forward, folds an elbow, lifts the
-- toes and tips the head or torso back
local function pitch(degrees: number): CFrame
	return CFrame.Angles(math.rad(degrees), 0, 0)
end

-- Positive turns to the rig's left (and twists a raised forearm that way)
local function yaw(degrees: number): CFrame
	return CFrame.Angles(0, math.rad(degrees), 0)
end

-- Positive swings a hanging limb to the rig's right (so out for a right arm, in for a left
-- one) and tilts the head to its left
local function roll(degrees: number): CFrame
	return CFrame.Angles(0, 0, math.rad(degrees))
end

-- The whole body (LowerTorso) moved up by studs
local function lift(studs: number): CFrame
	return CFrame.new(0, studs, 0)
end

local function key(time: number, poses: PoseDef, direction: Enum.PoseEasingDirection?): KeyDef
	return { Time = time, Poses = poses, Style = CUBIC, Direction = direction or IN_OUT }
end

-- Looping between two poses (and back) every period seconds
local function swing(name: string, period: number, from: PoseDef, to: PoseDef): Clip
	return RigAnimator.Define(name, true, { key(0, from), key(period / 2, to), key(period, from) })
end

-- A loop sampled from smooth curves: pose(p) for p = 0..2pi over period seconds
local function sampled(
	name: string,
	period: number,
	samples: number,
	pose: (p: number) -> PoseDef
): Clip
	local keys: { KeyDef } = {}
	for i = 0, samples do
		local t = i / samples
		table.insert(keys, {
			Time = t * period,
			Poses = pose(t * 2 * math.pi),
			Style = Enum.PoseEasingStyle.Linear,
		})
	end
	return RigAnimator.Define(name, true, keys)
end

-- Both arms, or both legs, in the same pose
local function both(poses: PoseDef, limb: string, cframe: CFrame)
	poses[`Left{limb}`] = cframe
	poses[`Right{limb}`] = cframe
end

-- Knees bent with the soles flat on the ground: the hips drop to match
local function crouch(poses: PoseDef, degrees: number)
	-- Thigh and shin lengths between their joints (ColonistRig)
	local drop = (0.92 + 1.009) * (1 - math.cos(math.rad(degrees)))
	poses.LowerTorso = lift(-drop)
	both(poses, "UpperLeg", pitch(degrees))
	both(poses, "LowerLeg", pitch(-2 * degrees))
	both(poses, "Foot", pitch(degrees))
end

-------- Moving --------

type Gait = {
	LegSwing: number,
	KneeLift: number,
	ArmSwing: number,
	-- Elbow bend at rest and extra while the arm is forward
	Elbow: number,
	ElbowSwing: number,
	HipTwist: number,
	Bob: number,
	Lean: number,
}

const WALK_PERIOD = 2 * math.pi / 8
const GAIT_SAMPLES = 16
const WALK: Gait = {
	LegSwing = 28,
	KneeLift = 40,
	ArmSwing = 30,
	Elbow = 12,
	ElbowSwing = 14,
	HipTwist = 5,
	Bob = 0.12,
	Lean = 4,
}
const RUN: Gait = {
	LegSwing = 42,
	KneeLift = 75,
	ArmSwing = 48,
	Elbow = 75,
	ElbowSwing = 15,
	HipTwist = 8,
	Bob = 0.2,
	Lean = 14,
}

-- One stride cycle (p = 0..2pi): legs and arms swing opposite, the knee folds while its leg
-- swings forward and the toe lifts at heel strike, the body bobs down on each heel strike, hips
-- and shoulders twist against each other, the head stays level
local function gaitPose(gait: Gait, p: number): PoseDef
	local poses: PoseDef = {}
	for _, side in { "Left", "Right" } do
		local legPhase = if side == "Left" then p else p + math.pi
		local armPhase = legPhase + math.pi
		local knee = 6 + gait.KneeLift * math.max(0, math.cos(legPhase - 0.35))
		local armSwing = math.sin(armPhase)
		poses[`{side}UpperLeg`] = pitch(gait.LegSwing * math.sin(legPhase))
		poses[`{side}LowerLeg`] = pitch(-knee)
		poses[`{side}Foot`] = pitch(12 * math.sin(legPhase + 0.3) + knee * 0.3)
		poses[`{side}UpperArm`] = pitch(gait.ArmSwing * armSwing)
		poses[`{side}LowerArm`] = pitch(gait.Elbow + gait.ElbowSwing * math.max(0, armSwing))
	end
	local twist = gait.HipTwist * math.sin(p)
	poses.LowerTorso = lift(gait.Bob * math.cos(2 * p)) * yaw(-twist)
	poses.UpperTorso = pitch(-gait.Lean) * yaw(2 * twist)
	poses.Head = yaw(-twist) * pitch(gait.Lean / 2 + 2 * math.cos(2 * p))
	return poses
end

-- A full-body walk cycle, one stride per leg at the walk speed
ColonistAnimations.Walk = sampled("ColonistWalk", WALK_PERIOD, GAIT_SAMPLES, function(p: number)
	return gaitPose(WALK, p)
end)

-- Running (Guards, Couriers): leaning in, knees high, elbows bent. One cycle covers RUN_STRIDE
-- times the ground of a walk cycle.
ColonistAnimations.RUN_STRIDE = 1.4
ColonistAnimations.Run = sampled("ColonistRun", WALK_PERIOD, GAIT_SAMPLES, function(p: number)
	return gaitPose(RUN, p)
end)

-- A hop on the spot: crouch, spring up with the arms thrown high, land on bent knees, breathe.
-- A one-shot, repeated while a child plays.
ColonistAnimations.Jump = (function(): Clip
	local stand: PoseDef = { UpperTorso = pitch(0), Head = pitch(0) }
	crouch(stand, 0)
	both(stand, "UpperArm", pitch(0))
	both(stand, "LowerArm", pitch(8))

	local squat: PoseDef = { UpperTorso = pitch(-14), Head = pitch(6) }
	crouch(squat, 35)
	both(squat, "UpperArm", pitch(-35))
	both(squat, "LowerArm", pitch(15))

	local air: PoseDef = {
		LowerTorso = lift(1.3),
		UpperTorso = pitch(5),
		Head = pitch(10),
		LeftUpperArm = pitch(155) * roll(-12),
		RightUpperArm = pitch(155) * roll(12),
	}
	both(air, "UpperLeg", pitch(18))
	both(air, "LowerLeg", pitch(-42))
	both(air, "Foot", pitch(-25))
	both(air, "LowerArm", pitch(10))

	local land: PoseDef = { UpperTorso = pitch(-9), Head = pitch(2) }
	crouch(land, 27)
	both(land, "UpperArm", pitch(25))
	both(land, "LowerArm", pitch(25))

	return RigAnimator.Define("ColonistJump", false, {
		key(0, stand),
		key(0.2, squat, OUT),
		key(0.44, air, IN),
		key(0.66, land, OUT),
		key(0.92, stand),
		key(1.3, stand),
	})
end)()

-------- Standing --------

-- Standing at ease: breathing, the weight shifting from foot to foot, a slow look around
ColonistAnimations.Idle = sampled("ColonistIdle", 8, 24, function(p: number)
	local breath = math.sin(2 * p)
	local shift = math.sin(p)
	-- Hips 0.07 studs to the side; the legs lean back so the feet stay planted
	local legs = roll(-2.1 * shift)
	local feet = roll(2.1 * shift)
	return {
		LowerTorso = CFrame.new(0.07 * shift, 0, 0),
		UpperTorso = pitch(1.2 * breath) * roll(1.5 * shift),
		Head = yaw(9 * math.sin(p + 1)) * pitch(-1.2 * breath),
		LeftUpperArm = pitch(2 * shift) * roll(-4 - 1.5 * breath),
		RightUpperArm = pitch(-2 * shift) * roll(4 + 1.5 * breath),
		LeftLowerArm = pitch(9 + 2 * breath),
		RightLowerArm = pitch(9 + 2 * breath),
		LeftUpperLeg = legs,
		RightUpperLeg = legs,
		LeftFoot = feet,
		RightFoot = feet,
	}
end)

-- Asleep on its back (ColonistView lays the rig down): slow breaths, head rolled to one side,
-- arms loose, one knee drawn up
ColonistAnimations.Sleep = sampled("ColonistSleep", 5, 10, function(p: number)
	local breath = math.sin(p)
	return {
		UpperTorso = pitch(1.5 * breath),
		Head = yaw(20) * pitch(-4 + breath),
		LeftUpperArm = pitch(2 * breath) * roll(-11),
		LeftLowerArm = pitch(10),
		RightUpperArm = pitch(2 * breath) * roll(15),
		RightLowerArm = pitch(14),
		LeftUpperLeg = pitch(28),
		LeftLowerLeg = pitch(-50),
		LeftFoot = pitch(15),
		RightUpperLeg = roll(4),
	}
end)

-- Talking with the player: explaining with the right hand, then both, nodding along
ColonistAnimations.Talk = (function(): Clip
	local start: PoseDef = {
		UpperTorso = pitch(0),
		Head = pitch(0),
		LeftUpperArm = pitch(5) * roll(-4),
		LeftLowerArm = pitch(15),
		RightUpperArm = pitch(35) * roll(8),
		RightLowerArm = pitch(70),
	}
	return RigAnimator.Define("ColonistTalk", true, {
		key(0, start),
		key(0.45, {
			RightUpperArm = pitch(50) * roll(15),
			RightLowerArm = pitch(45),
			Head = pitch(-7),
		}),
		key(0.9, {
			RightUpperArm = pitch(35) * roll(8),
			RightLowerArm = pitch(80),
			Head = pitch(3),
		}),
		key(1.4, {
			RightUpperArm = pitch(45) * roll(20),
			RightLowerArm = pitch(55),
			Head = yaw(6) * pitch(-4),
		}),
		key(1.9, {
			LeftUpperArm = pitch(40) * roll(-12),
			LeftLowerArm = pitch(60),
			RightUpperArm = pitch(40) * roll(12),
			RightLowerArm = pitch(60),
			UpperTorso = pitch(-3),
			Head = pitch(2),
		}),
		-- Hands apart: "what can you do"
		key(2.4, {
			LeftUpperArm = pitch(30) * roll(-24),
			LeftLowerArm = pitch(40),
			RightUpperArm = pitch(30) * roll(24),
			RightLowerArm = pitch(40),
			Head = roll(6),
		}),
		key(3, {
			LeftUpperArm = pitch(5) * roll(-4),
			LeftLowerArm = pitch(15),
			RightUpperArm = pitch(35) * roll(8),
			RightLowerArm = pitch(75),
			UpperTorso = pitch(0),
			Head = pitch(-6),
		}),
		key(3.6, start),
	})
end)()

-- Waiting for materials or for something to do: looks left and right for it, shrugs, sighs
-- and taps a foot
ColonistAnimations.Wait = (function(): Clip
	local start: PoseDef = {
		UpperTorso = pitch(0),
		Head = pitch(0),
		LeftUpperArm = pitch(4) * roll(-6),
		LeftLowerArm = pitch(12),
		RightUpperArm = pitch(4) * roll(6),
		RightLowerArm = pitch(12),
		RightFoot = pitch(0),
	}
	local keys: { KeyDef } = {
		key(0, start),
		key(0.8, { Head = yaw(35), UpperTorso = yaw(8) }),
		key(1.6, { Head = yaw(32) * pitch(3) }),
		key(2.4, { Head = yaw(-35), UpperTorso = yaw(-8) }),
		key(3.1, { Head = yaw(-30) }),
		key(3.7, {
			Head = roll(6),
			UpperTorso = pitch(0),
			LeftUpperArm = pitch(25) * roll(-22),
			LeftLowerArm = pitch(65),
			RightUpperArm = pitch(25) * roll(22),
			RightLowerArm = pitch(65),
		}),
		key(4.3, {
			Head = pitch(-9),
			LeftUpperArm = pitch(4) * roll(-6),
			LeftLowerArm = pitch(12),
			RightUpperArm = pitch(4) * roll(6),
			RightLowerArm = pitch(12),
		}),
	}
	for tap = 0, 2 do
		table.insert(keys, key(4.55 + tap * 0.4, { RightFoot = pitch(20) }, IN))
		table.insert(keys, key(4.75 + tap * 0.4, { RightFoot = pitch(0) }))
	end
	table.insert(keys, key(6.2, start))
	return RigAnimator.Define("ColonistWait", true, keys)
end)()

-- Eating: hand to the mouth (the upper arm twisted in to reach it), a bite, chewing with the
-- hand lowered
ColonistAnimations.Eat = (function(): Clip
	local chew: PoseDef = {
		RightUpperArm = pitch(40) * yaw(25),
		RightLowerArm = pitch(65),
		Head = pitch(0),
	}
	return RigAnimator.Define("ColonistEat", true, {
		key(0, chew),
		key(0.45, {
			RightUpperArm = pitch(62) * yaw(45),
			RightLowerArm = pitch(112),
			Head = pitch(-8),
		}),
		key(0.75, { Head = pitch(-4) }),
		key(1.05, chew),
		key(1.3, { Head = pitch(-4) }),
		key(1.55, chew),
	})
end)()

-- Mourning: head bowed, hands held low in front, swaying a little
ColonistAnimations.Mourn = swing("ColonistMourn", 4, {
	UpperTorso = pitch(-6) * roll(-1.5),
	Head = pitch(-35),
	LeftUpperArm = pitch(22) * roll(10) * yaw(-60),
	RightUpperArm = pitch(22) * roll(-10) * yaw(60),
	LeftLowerArm = pitch(35),
	RightLowerArm = pitch(35),
}, {
	UpperTorso = pitch(-8) * roll(1.5),
	Head = pitch(-38),
})

-- Riding a mine cart (MineView): gripping the tub rim, swaying with the rattle of the rails
ColonistAnimations.Ride = swing(
	"ColonistRide",
	2 * math.pi / 10,
	{ LeftUpperArm = pitch(51), RightUpperArm = pitch(59), Head = pitch(-5) },
	{ LeftUpperArm = pitch(59), RightUpperArm = pitch(51) }
)

-------- Working --------

-- Building: holding the piece with the left hand, hammering it with the right
ColonistAnimations.Hammer = (function(): Clip
	local raised: PoseDef = {
		UpperTorso = pitch(-4),
		Head = pitch(-12),
		LeftUpperArm = pitch(35) * roll(6),
		LeftLowerArm = pitch(45),
		RightUpperArm = pitch(95),
		RightLowerArm = pitch(75),
	}
	return RigAnimator.Define("ColonistHammer", true, {
		key(0, raised, IN),
		key(0.2, { UpperTorso = pitch(-10), RightUpperArm = pitch(60), RightLowerArm = pitch(18) }),
		key(0.3, { RightLowerArm = pitch(30) }),
		key(0.7, raised),
	})
end)()

-- Bench work (Carpenter, Blacksmith and the other crafters): bent over it, sawing back and forth
ColonistAnimations.Craft = swing("ColonistCraft", 0.9, {
	UpperTorso = pitch(-12),
	Head = pitch(-14),
	LeftUpperArm = pitch(45) * roll(8),
	LeftLowerArm = pitch(40),
	RightUpperArm = pitch(25),
	RightLowerArm = pitch(72),
}, {
	UpperTorso = pitch(-12) * yaw(6),
	RightUpperArm = pitch(52),
	RightLowerArm = pitch(32),
})

-- Stirring a pot held steady with the left hand (Chef, Baker, Alchemist, Dyer...)
ColonistAnimations.Mix = sampled("ColonistMix", 1.1, 12, function(p: number)
	return {
		UpperTorso = pitch(-8) * yaw(3 * math.sin(p)),
		Head = pitch(-15),
		LeftUpperArm = pitch(35) * roll(8),
		LeftLowerArm = pitch(60),
		RightUpperArm = pitch(42 + 8 * math.cos(p)) * roll(-4 + 9 * math.sin(p)),
		RightLowerArm = pitch(60 + 6 * math.sin(p)),
	}
end)

-- Field and yard work without a tool: both hands swung from overhead into the ground
ColonistAnimations.Till = (function(): Clip
	local raised: PoseDef = { UpperTorso = pitch(-4), Head = pitch(4) }
	both(raised, "UpperArm", pitch(140))
	both(raised, "LowerArm", pitch(30))
	local struck: PoseDef = { UpperTorso = pitch(-36), Head = pitch(-8) }
	both(struck, "UpperArm", pitch(76))
	both(struck, "LowerArm", pitch(8))
	local pulled: PoseDef = { UpperTorso = pitch(-28) }
	both(pulled, "UpperArm", pitch(55))
	both(pulled, "LowerArm", pitch(38))
	return RigAnimator.Define("ColonistTill", true, {
		key(0, raised, IN),
		key(0.3, struck),
		key(0.65, pulled),
		key(1.3, raised),
	})
end)()

-- Looking after animals or hives: stooping to them with both hands, straightening up again
ColonistAnimations.Tend = (function(): Clip
	local up: PoseDef = { UpperTorso = pitch(-5), Head = pitch(-10) }
	crouch(up, 0)
	both(up, "UpperArm", pitch(20))
	both(up, "LowerArm", pitch(30))
	local down: PoseDef = { UpperTorso = pitch(-40), Head = pitch(-4) }
	crouch(down, 22)
	both(down, "UpperArm", pitch(62))
	both(down, "LowerArm", pitch(15))
	local reach: PoseDef = { RightUpperArm = pitch(62), RightLowerArm = pitch(15) }
	local pat: PoseDef = { RightUpperArm = pitch(50), RightLowerArm = pitch(30) }
	return RigAnimator.Define("ColonistTend", true, {
		key(0, up),
		key(0.7, down),
		key(1, pat),
		key(1.3, reach),
		key(1.6, pat),
		key(1.9, reach),
		key(2.7, up),
	})
end)()

-- Reading (Researcher, Teacher, Pupil...): a book held up in both hands, a page turned
ColonistAnimations.Study = (function(): Clip
	local reading: PoseDef = {
		UpperTorso = pitch(-3),
		Head = pitch(-22),
		LeftUpperArm = pitch(40) * roll(10) * yaw(-35),
		LeftLowerArm = pitch(75),
		RightUpperArm = pitch(40) * roll(-10) * yaw(35),
		RightLowerArm = pitch(75),
	}
	return RigAnimator.Define("ColonistStudy", true, {
		key(0, reading),
		key(1.4, { Head = yaw(-5) * pitch(-24) }),
		key(2.2, { Head = yaw(4) * pitch(-22) }),
		key(2.5, { RightUpperArm = pitch(48) * roll(-2) * yaw(35), RightLowerArm = pitch(92) }),
		key(2.8, { RightUpperArm = pitch(44) * roll(-18) * yaw(35), RightLowerArm = pitch(70) }),
		key(3.2, reading),
	})
end)()

-- Loading, unloading and storing: stoops for the load, lifts it to the chest, sets it down
-- ahead
ColonistAnimations.Carry = (function(): Clip
	local stoop: PoseDef = { UpperTorso = pitch(-45), Head = pitch(-8) }
	crouch(stoop, 27)
	both(stoop, "UpperArm", pitch(50))
	both(stoop, "LowerArm", pitch(15))
	local held: PoseDef = { UpperTorso = pitch(-4), Head = pitch(-4) }
	crouch(held, 0)
	both(held, "UpperArm", pitch(32))
	both(held, "LowerArm", pitch(82))
	local placed: PoseDef = { UpperTorso = pitch(-9), Head = pitch(4) }
	both(placed, "UpperArm", pitch(84))
	both(placed, "LowerArm", pitch(18))
	local released: PoseDef = { UpperTorso = pitch(-3) }
	both(released, "UpperArm", pitch(22))
	both(released, "LowerArm", pitch(20))
	return RigAnimator.Define("ColonistCarry", true, {
		key(0, stoop),
		key(0.6, held),
		key(1.05, placed),
		key(1.35, released),
		key(1.9, stoop),
	})
end)()

-- Fishing: the rod held out over the water in both hands, dipping, then a tug at a nibble
ColonistAnimations.Fish = (function(): Clip
	local hold: PoseDef = {
		UpperTorso = pitch(-4),
		Head = pitch(-6),
		LeftUpperArm = pitch(35) * roll(10),
		LeftLowerArm = pitch(65),
		RightUpperArm = pitch(50),
		RightLowerArm = pitch(50),
	}
	return RigAnimator.Define("ColonistFish", true, {
		key(0, hold),
		key(1.5, { RightUpperArm = pitch(46), RightLowerArm = pitch(55) }),
		key(3, hold, OUT),
		key(3.2, {
			UpperTorso = pitch(5),
			LeftLowerArm = pitch(85),
			RightUpperArm = pitch(60),
			RightLowerArm = pitch(82),
		}),
		key(3.6, hold),
		key(4.2, hold),
	})
end)()

-- Fighting without a weapon: winding up overhead and striking down, the body turning into it
ColonistAnimations.Strike = (function(): Clip
	local wound: PoseDef = {
		UpperTorso = pitch(4) * yaw(-12),
		LeftUpperArm = pitch(30) * roll(-8),
		LeftLowerArm = pitch(55),
		RightUpperArm = pitch(150),
		RightLowerArm = pitch(55),
	}
	return RigAnimator.Define("ColonistStrike", true, {
		key(0, wound, IN),
		key(0.2, {
			UpperTorso = pitch(-10) * yaw(12),
			RightUpperArm = pitch(45),
			RightLowerArm = pitch(12),
		}),
		key(0.63, wound),
	})
end)()

-- What a colonist plays for the "Work" action without a tool, by job (Craft for the rest)
const WORK_CLIPS: { [string]: Clip } = {}
local function assign(clip: Clip, jobs: { string })
	for _, job in jobs do
		WORK_CLIPS[job] = clip
	end
end
assign(ColonistAnimations.Hammer, { "Builder", "Mechanic", "Stonemason" })
assign(
	ColonistAnimations.Mix,
	{ "Alchemist", "Baker", "Chef", "Dyer", "Glassblower", "Healer", "Sifter" }
)
assign(
	ColonistAnimations.Till,
	{ "Composter", "Crusher", "Farmer", "Florist", "Forester", "Miner", "Planter", "Quarrier" }
)
assign(
	ColonistAnimations.Tend,
	{ "Beekeeper", "Cowhand", "Shepherd", "Stablemaster", "Swineherd", "Undertaker" }
)
assign(ColonistAnimations.Study, { "Enchanter", "Pupil", "Researcher", "Student", "Teacher" })
assign(ColonistAnimations.Carry, { "Courier", "Waiter" })
assign(ColonistAnimations.Fish, { "Fisher" })

function ColonistAnimations.GetWorkClip(job: string?): Clip
	return (if job then WORK_CLIPS[job] else nil) or ColonistAnimations.Craft
end

return table.freeze(ColonistAnimations)
