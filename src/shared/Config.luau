--!strict
-- Every tunable for the slice lives here. Behaviour code reads Config; it never
-- hardcodes a stride, a speed, or a cone angle.
--
-- Numbers only, no Vector3: this module is loaded by the headless test runner as
-- well as by Roblox, so it must not touch engine globals.
local Config = {
	Pod = {
		HoodSize = { 12, 9, 16 },
		MaxSpeed = 24,
		Accel = 18,
		Decel = 24,
		TurnRateDeg = 45,
	},

	Legs = {
		Femur = 13,
		Tibia = 16,
		FootSize = 3,
		HipRadius = 7,
		HipHeight = 22,
		RestAnglesDeg = { 0, 120, 240 },
		StepTrigger = 9,
		StepDuration = 0.34,
		StepLift = 4.5,
		LeadTime = 0.2,
	},

	Chunk = {
		Size = 512,
		Cell = 16,
		Amplitude = 12,
		Seed = 4211,
		RiverWidth = 18,
		Craters = 4,
		Buildings = 18,
	},

	Civilians = {
		Count = 14,
		Speed = 17,
		FleeRadius = 90,
		IdleRadius = 12,
	},

	-- The lamp on the eye. Half-angle is half the SpotLight's Angle (62), so the
	-- server's idea of "in the light" matches what the player sees.
	Spot = {
		HalfAngleDeg = 31,
		Range = 150,
	},

	Beam = {
		HalfAngleDeg = 28,
		Range = 75,
		LiftTime = 0.55,
		MaxPerShot = 3,
		Cooldown = 0.35,
		FireHz = 5,
	},
}

return Config