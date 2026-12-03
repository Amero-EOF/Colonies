--!strict

-- Uploaded weather textures. Sources: Assets/Textures/Weather/WeatherTextures.lua (Aseprite batch script).
-- An empty string means "not uploaded": WeatherView falls back to untextured/default visuals.
return table.freeze({
	-- 256x256 hairline streak, head at the bottom (ParticleEmitter, VelocityParallel)
	Rain = "rbxassetid://133050895729326",
	-- 1024x1024 2x2 flipbook of a tumbling flake (ParticleEmitter, Grid2x2 Loop)
	Snow = "rbxassetid://76665980328428",
	-- 256x512 bolt segment, length along V / glow across U (Beam, Stretch)
	Lightning = "rbxassetid://114639584358246",
	-- 256x512 curtain tileable along V; across U violet top -> green hem (Beam, Wrap, width vertical)
	Aurora = "rbxassetid://110354414706528",
})
