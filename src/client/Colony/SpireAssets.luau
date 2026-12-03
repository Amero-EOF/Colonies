--!strict

-- Uploaded Spire travel textures. Sources: Assets/Textures/Spire/SpireTextures.lua (Aseprite batch script).
return table.freeze({
	-- 256x512 frames tileable along V (beam length), glow across U (Beam, Wrap); cycled in order
	BeamFrames = table.freeze({
		"rbxassetid://102316390611480",
		"rbxassetid://108762722201459",
		"rbxassetid://129698573117610",
		"rbxassetid://71193429175427",
	}),
	-- 1024x1024 4x4 flipbook of a twinkling star (ParticleEmitter, Grid4x4 OneShot)
	Spark = "rbxassetid://81453140343741",
	-- 1024x1024 4x4 flipbook of a landing shockwave ring (ParticleEmitter, Grid4x4 OneShot, flat)
	Ring = "rbxassetid://99663163684636",
	-- 1024x1024 4x4 flipbook of a near-white dust puff, tinted by the emitter Color
	Dust = "rbxassetid://120069560094674",
})
