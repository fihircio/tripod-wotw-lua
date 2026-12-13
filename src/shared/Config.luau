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
		-- The same beam is the anti-vehicle weapon. At FireHz 5, 16 is ~80 dps:
		-- a tank (220) dies in under three seconds of dwell, a helicopter (140) in
		-- under two. Anything less and armour feels invincible.
		VehicleRadius = 14,
		VehicleDamage = 16,
		Cooldown = 0.35,
		FireHz = 5,
	},

	Waves = {
		-- The opening crowd is Civilians.Count (14). Arrivals must be at least that,
		-- or "a bigger crowd, further out" is a lie the first wave tells.
		PerWave = 14,
		MaxWaves = 6,
		Delay = 8,
		Radius = 45,
	},

	Audio = {
		Enabled = true,
		-- Sounds bundled with every Roblox client, used wherever the synthesised
		-- WAVs have not been uploaded yet. The beam has no convincing built-in
		-- substitute, so firing stays silent until assets/audio/beam.wav is uploaded.
		UseBuiltInFallback = true,
		Footfall = 0,
		Beam = 0,
		Horn = 0,
		Awaken = 0,
		Crash = 0,
		FootfallVolume = 0.55,
		BeamVolume = 0.4,
		HornVolume = 0.7,
		AwakenVolume = 0.85,
		CrashVolume = 0.95,
	},

	Destruction = {
		Dwell = 1.1,
		-- Bodies created per second across all buildings. A fracture costs
		-- ChunksPerBuilding, so this is really "one building every
		-- ChunksPerBuilding / MaxPartsPerSecond seconds".
		MaxPartsPerSecond = 24,
		ScorchRadius = 14,
		ChunksPerBuilding = 8,
		DebrisLifetime = 25,
		-- How hard a part is thrown when it finally gives way.
		BlastSpeed = 42,
		BlastLift = 18,
		BlastSpin = 2.5,
	},

	-- Sky presets live in server/Weather.luau. "auto" walks the Cycle each run.
	Weather = {
		Preset = "clear",
		Cycle = { "clear", "dawn", "overcast", "clear" },
	},

	-- The two cinematics. Arrival: it falls, it hits, it unfolds. Death: it folds.
	Arrival = {
		DropHeight = 190,
		FallDuration = 2.2,
		ImpactHold = 0.45,
		EmergeDuration = 3.4,
		CraterRadius = 20,
		CraterDepth = 9,
		-- Seconds of untouchability after the legs plant. The arrival locks input
		-- for six seconds; without a grace window the pilot lands into a volley
		-- with no way to answer it.
		GraceSeconds = 4,
	},

	Death = {
		Duration = 4.2,
	},

	-- The run itself. Hull at zero ends it: the chunk reseeds and the score carries.
	Run = {
		OverDelay = 6,
	},

	Health = {
		Max = 100,
		Regen = 1.5,
		RegenDelay = 6,
		DownTime = 6,
	},

	Shield = {
		Visual = {
			Radius = 17,
			Opacity = 0.84, -- transparency when idle; lower is more opaque
			Flash = 0.45, -- how much a hit brightens it
			PulseHz = 0.55,
		},
		Max = 120,
		Regen = 8,
		RebootDelay = 4,
		Absorb = 0.8,
	},

	Tank = {
		Count = 2,
		Range = 260,
		HoldMin = 130,
		HoldMax = 220,
		Speed = 18,
		Cooldown = 7,
		Damage = 34,
		ShellSpeed = 190,
		Health = 220,
		Telegraph = 1.0,
	},

	Helicopter = {
		Count = 2,
		Range = 240,
		Orbit = 120,
		Altitude = 55,
		OrbitSpeed = 0.35,
		Cooldown = 5,
		Damage = 22,
		RocketSpeed = 150,
		Health = 140,
		Telegraph = 0.7,
	},

	Survivors = {
		-- Balance note: incoming DPS has to beat the shield's recovery or the
		-- machine is unkillable and the run-over state never happens. Five
		-- launchers at 26 per 3.6 s is ~36 dps: the shield collapses in about four
		-- seconds of exposure and the hull follows in about fifteen.
		Count = 5,
		Range = 220,
		Cooldown = 3.6,
		Damage = 26,
		Speed = 12,
		FleeRadius = 120,
		ProjectileSpeed = 140,
	},
}

return Config