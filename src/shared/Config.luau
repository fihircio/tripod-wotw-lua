--!strict
-- Every tunable for the slice lives here. Behaviour code reads Config; it never
-- hardcodes a stride, a speed, or a cone angle.
--
-- Numbers only, no Vector3: this module is loaded by the headless test runner as
-- well as by Roblox, so it must not touch engine globals.
local Config = {
	Pod = {
		HoodSize = { 9, 7, 12 },
		MaxSpeed = 22,
		Accel = 20,
		Decel = 26,
		TurnRateDeg = 55,
	},

	Legs = {
		Femur = 9.5,
		Tibia = 11.5,
		FootSize = 2.2,
		HipRadius = 5.5,
		HipHeight = 16,
		RestAnglesDeg = { 0, 120, 240 },
		StepTrigger = 7.0,
		StepDuration = 0.30,
		StepLift = 3.4,
		LeadTime = 0.18,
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
