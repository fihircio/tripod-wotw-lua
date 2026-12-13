--!strict
-- Helicopters: the air threat. Two gunmetal gunships circle the walker, and they
-- are the only thing in the slice that shoots down at it.
--
-- The frame, in order:
--   * Orbit. The angle advances through VehicleRules.orbit, and the body EASES
--     toward the point on that circle instead of being teleported onto it: a
--     strafing walker drags the whole circle with it, and the lag is what reads as
--     a machine flying rather than a model being pinned.
--   * Height. max(ground under the helicopter, ground under the pod) + Altitude,
--     floored at ground + 20. Terrain is sampled every frame, so walking into a
--     valley lifts the rotor out of the hill it would otherwise be inside.
--   * Fire. In range (VehicleRules.inRange), cooldown ready, pod not Downed, and a
--     clear ray from the fuselage to the hood. AimRules.shouldFire is the gate, so
--     the air obeys the same tested rule as the launchers on the ground.
--   * Telegraph. Config.Helicopter.Telegraph seconds of a flashing red lamp under
--     the fuselage plus a tracer to the hood, re-checked every frame: break line of
--     sight (or go Down) and the shot is cancelled -- and still costs the cooldown,
--     which is what makes ducking behind a wall worth doing.
--   * Rockets go through VehicleKit.launch, so lifetime, hit radius and the shared
--     flight pool are the same as every other vehicle shell.
--
-- The model: slim fuselage (PrimaryPart), cockpit block, tail boom with a small
-- tail fin, two stub wings with rocket pods, and a rotor disc with two blades above
-- the fuselage that actually spins. Everything moves with Model:PivotTo.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local AimRules = require(ReplicatedStorage.Shared.AimRules)
local VehicleRules = require(ReplicatedStorage.Shared.VehicleRules)

local VehicleKit = require(script.Parent.VehicleKit)
local Tripod = require(script.Parent.Tripod)

export type Bounds = { minX: number, maxX: number, minZ: number, maxZ: number }

export type Deps = {
	getPod: () -> Vector3?,
	getPlayer: () -> Player?,
	heightAt: (number, number) -> number,
	bounds: Bounds,
}

export type Api = { reset: () -> (), list: () -> { Model } }

-- One helicopter: its body, the parts of it that move on their own, and its gun.
type Heli = {
	model: Model,
	fuselage: BasePart,
	rotor: BasePart,
	blades: { BasePart },
	pods: { BasePart }, -- [1] = right wing, [2] = left wing; the rocket leaves one of these
	lamp: BasePart,
	light: PointLight,
	tracer: BasePart,
	angle: number, -- radians around the pod
	pos: Vector3,
	spin: number, -- rotor phase, radians
	bank: number, -- current roll, radians
	side: number, -- which pod fires next: +1 right, -1 left
	lastShotAt: number,
	charging: boolean,
	chargeAt: number,
}

-- ---------------------------------------------------------------------------
-- Behaviour numbers Config does not carry. Reported in the handoff; nothing here
-- is a balance decision, they are all "how the airframe behaves".
-- ---------------------------------------------------------------------------
local MIN_SPAWN_DIST = 200 -- studs from the pod at spawn
local SPAWN_SPREAD = 110 -- how much further out than that a spawn may land
local SPAWN_SPACING = 70 -- studs between two helicopters
local SPAWN_MARGIN = 16 -- keep spawns and the orbit off the chunk edge
local EASE_RATE = 3.2 -- 1/s; a first-order ease, so the lag is speed / EASE_RATE
local BANK_MAX = math.rad(12) -- "slightly": 12 degrees into the turn
local BANK_RATE = 3 -- 1/s smoothing on the roll, so it does not snap
local MIN_CLEARANCE = 20 -- never fly lower than terrain + this
local ROTOR_RATE = 26 -- rad/s of rotor spin
local MAX_STEP = 0.1 -- a frame longer than this is clamped, as Tripod does
local STAGGER = 0.9 -- seconds between helicopters becoming ready after a respawn
local MUZZLE_AHEAD = 1.9 -- studs in front of the pod centre that the rocket leaves

-- ---------------------------------------------------------------------------
-- The airframe. Local space: -Z is the nose (CFrame.lookAt's forward), +Y is up.
-- ---------------------------------------------------------------------------
local ROTOR_Y = 2.5
local BLADE_Y = 2.66

local GUNMETAL = Color3.fromRGB(58, 62, 68)
local GUNMETAL_DARK = Color3.fromRGB(36, 39, 44)
local CANOPY = Color3.fromRGB(22, 32, 44)
local ROTOR_COLOUR = Color3.fromRGB(26, 27, 30)
local LAMP_COLOUR = Color3.fromRGB(255, 40, 30)
local TRACER_COLOUR = Color3.fromRGB(255, 76, 52)
local ROCKET_COLOUR = Color3.fromRGB(255, 128, 64)

-- ---------------------------------------------------------------------------
-- Module state. One chunk, one flight. start() binds the world; a second start()
-- re-binds the getters and keeps the airframes, like Survivors.
-- ---------------------------------------------------------------------------
local GET_POD: () -> Vector3? = function(): Vector3?
	return nil
end
local GET_PLAYER: () -> Player? = function(): Player?
	return nil
end
local HEIGHT_AT: (number, number) -> number = function(_x: number, _z: number): number
	return 0
end
local BOUNDS: Bounds = { minX = 0, maxX = 0, minZ = 0, maxZ = 0 }
local EDGE: Bounds = BOUNDS

local HELIS: { Heli } = {}
local FOLDER: Folder? = nil
local FX: Folder? = nil
local RNG = Random.new(Config.Chunk.Seed + 2)
local STARTED = false
local EXCLUDE: { Instance } = {}

local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude

local Helicopters = {}

local function helicoptersFolder(): Folder
	local existing = FOLDER
	if existing ~= nil and existing.Parent ~= nil then
		return existing
	end
	local found = workspace:FindFirstChild("Helicopters")
	if found ~= nil and found:IsA("Folder") then
		FOLDER = found
	else
		local folder = Instance.new("Folder")
		folder.Name = "Helicopters"
		folder.Parent = workspace
		FOLDER = folder
	end
	return FOLDER :: Folder
end

-- Tracers live outside the model: model:PivotTo moves every descendant, so a child
-- beam would be dragged to the fuselage every frame instead of following the hood.
local function fxFolder(): Folder
	local existing = FX
	if existing ~= nil and existing.Parent ~= nil then
		return existing
	end
	local found = helicoptersFolder():FindFirstChild("FX")
	if found ~= nil and found:IsA("Folder") then
		FX = found
	else
		local folder = Instance.new("Folder")
		folder.Name = "FX"
		folder.Parent = helicoptersFolder()
		FX = folder
	end
	return FX :: Folder
end

local function refreshEdge()
	local minX = BOUNDS.minX + SPAWN_MARGIN
	local maxX = BOUNDS.maxX - SPAWN_MARGIN
	local minZ = BOUNDS.minZ + SPAWN_MARGIN
	local maxZ = BOUNDS.maxZ - SPAWN_MARGIN
	if maxX < minX then
		minX, maxX = BOUNDS.minX, BOUNDS.maxX
	end
	if maxZ < minZ then
		minZ, maxZ = BOUNDS.minZ, BOUNDS.maxZ
	end
	EDGE = { minX = minX, maxX = maxX, minZ = minZ, maxZ = maxZ }
end

-- lookAt is degenerate when the direction is (nearly) straight up or down, and the
-- hood can be directly under a helicopter. Pick another up vector there.
local function aimCframe(from: Vector3, to: Vector3): CFrame
	local delta = to - from
	local len = delta.Magnitude
	if len < 1e-3 then
		return CFrame.new(from)
	end
	local up = if math.abs(delta.Y) > len * 0.999 then Vector3.new(0, 0, 1) else Vector3.new(0, 1, 0)
	return CFrame.lookAt(from, to, up)
end

-- ---------------------------------------------------------------------------
-- The airframe.
-- ---------------------------------------------------------------------------
local function buildRig(parent: Folder, fx: Folder, at: CFrame): Heli
	local model = Instance.new("Model")
	model.Name = "Helicopter"

	local fuselage = VehicleKit.part("Fuselage", Vector3.new(2.2, 2.2, 9), GUNMETAL, Enum.Material.Metal, model)
	fuselage.CFrame = CFrame.new(0, 0, 0)

	local cockpit = VehicleKit.part("Cockpit", Vector3.new(2.6, 2, 3.2), CANOPY, Enum.Material.Metal, model)
	cockpit.CFrame = CFrame.new(0, 0.25, -3.3)

	local boom = VehicleKit.part("TailBoom", Vector3.new(1, 0.9, 8), GUNMETAL, Enum.Material.Metal, model)
	boom.CFrame = CFrame.new(0, 0.35, 8.2)

	local fin = VehicleKit.part("TailFin", Vector3.new(0.4, 2.4, 1.6), GUNMETAL_DARK, Enum.Material.Metal, model)
	fin.CFrame = CFrame.new(0, 1.6, 11.7)

	local mast = VehicleKit.part("RotorMast", Vector3.new(0.4, 1.4, 0.4), GUNMETAL_DARK, Enum.Material.Metal, model)
	mast.CFrame = CFrame.new(0, 1.8, 0)

	-- The disc is a cylinder on its side (a cylinder's axis is its X), turned so the
	-- axis points up. It is semi-transparent so the two blades read through it.
	local rotor = VehicleKit.part("Rotor", Vector3.new(0.3, 18, 18), ROTOR_COLOUR, Enum.Material.SmoothPlastic, model)
	rotor.Shape = Enum.PartType.Cylinder
	rotor.Transparency = 0.35
	rotor.CFrame = CFrame.new(0, ROTOR_Y, 0) * CFrame.Angles(0, 0, math.rad(90))

	local blades: { BasePart } = {}
	for i = 1, 2 do
		local blade = VehicleKit.part("Blade", Vector3.new(0.4, 0.12, 17.5), GUNMETAL_DARK, Enum.Material.Metal, model)
		blade.CFrame = CFrame.new(0, BLADE_Y, 0) * CFrame.Angles(0, (i - 1) * math.pi * 0.5, 0)
		blades[#blades + 1] = blade
	end

	-- Two stub wings, each carrying one rocket pod. Pods are cylinders lying along Z
	-- so the rockets leave the nose of the tube, not its side.
	local pods: { BasePart } = {}
	for _, sx in { 1, -1 } do
		local wing = VehicleKit.part("Wing", Vector3.new(2.8, 0.5, 1.8), GUNMETAL, Enum.Material.Metal, model)
		wing.CFrame = CFrame.new(sx * 1.9, -0.15, 0.3)

		local pod = VehicleKit.part("RocketPod", Vector3.new(3, 0.95, 0.95), GUNMETAL_DARK, Enum.Material.Metal, model)
		pod.Shape = Enum.PartType.Cylinder
		pod.CFrame = CFrame.new(sx * 3.2, -0.85, 0.5) * CFrame.Angles(0, math.rad(90), 0)
		pods[#pods + 1] = pod
	end

	-- The warning: a red lamp on the belly that flashes through the telegraph and a
	-- point light so it reads on the ground, not just in the model.
	local lamp = VehicleKit.part("WarningLamp", Vector3.new(1.1, 0.5, 1.1), LAMP_COLOUR, Enum.Material.Neon, model)
	lamp.Shape = Enum.PartType.Ball
	lamp.CFrame = CFrame.new(0, -1.5, 1.2)
	lamp.Transparency = 1

	local light = Instance.new("PointLight")
	light.Color = LAMP_COLOUR
	light.Range = 26
	light.Brightness = 0
	light.Shadows = false
	light.Parent = lamp

	local tracer = VehicleKit.part("Tracer", Vector3.new(0.12, 0.12, 1), TRACER_COLOUR, Enum.Material.Neon, fx)
	tracer.Transparency = 1

	model.PrimaryPart = fuselage
	model:PivotTo(at)
	model.Parent = parent
	model:SetAttribute("Helicopter", true)
	VehicleKit.register(model, Config.Helicopter.Health)

	return {
		model = model,
		fuselage = fuselage,
		rotor = rotor,
		blades = blades,
		pods = pods,
		lamp = lamp,
		light = light,
		tracer = tracer,
		angle = 0,
		pos = at.Position,
		spin = 0,
		bank = 0,
		side = 1,
		lastShotAt = 0,
		charging = false,
		chargeAt = 0,
	}
end

-- ---------------------------------------------------------------------------
-- Spawning. Inside the chunk, at least MIN_SPAWN_DIST from the pod, clear of the
-- other helicopters. 96 draws on the ring; if all of them are too close the farthest
-- spaced draw is used anyway, because under-spawning is worse than a close one.
-- ---------------------------------------------------------------------------
local function spawnSpot(pod: Vector3?): (number, number)
	local centreX = (EDGE.minX + EDGE.maxX) * 0.5
	local centreZ = (EDGE.minZ + EDGE.maxZ) * 0.5
	local podX = if pod ~= nil then math.clamp(pod.X, EDGE.minX, EDGE.maxX) else centreX
	local podZ = if pod ~= nil then math.clamp(pod.Z, EDGE.minZ, EDGE.maxZ) else centreZ

	local bestX = math.clamp(podX + MIN_SPAWN_DIST, EDGE.minX, EDGE.maxX)
	local bestZ = podZ
	local bestScore = -math.huge

	for _ = 1, 96 do
		local angle = RNG:NextNumber(0, math.pi * 2)
		local radius = RNG:NextNumber(MIN_SPAWN_DIST, MIN_SPAWN_DIST + SPAWN_SPREAD)
		local x = math.clamp(podX + math.cos(angle) * radius, EDGE.minX, EDGE.maxX)
		local z = math.clamp(podZ + math.sin(angle) * radius, EDGE.minZ, EDGE.maxZ)
		local fromPod = (x - podX) * (x - podX) + (z - podZ) * (z - podZ)

		local spaced = true
		for i = 1, #HELIS do
			local other = HELIS[i].pos
			if (x - other.X) * (x - other.X) + (z - other.Z) * (z - other.Z) < SPAWN_SPACING * SPAWN_SPACING then
				spaced = false
				break
			end
		end
		if spaced then
			if fromPod >= MIN_SPAWN_DIST * MIN_SPAWN_DIST then
				return x, z
			end
			if fromPod > bestScore then
				bestScore, bestX, bestZ = fromPod, x, z
			end
		end
	end

	return bestX, bestZ
end

local function spawnOne(index: number, now: number)
	local pod = GET_POD()
	local x, z = spawnSpot(pod)
	local ground = HEIGHT_AT(x, z)
	local podGround = if pod ~= nil then HEIGHT_AT(pod.X, pod.Z) else ground
	local y = math.max(ground, podGround) + Config.Helicopter.Altitude
	y = math.max(y, ground + MIN_CLEARANCE)

	-- Start on the circle, facing along it, so the first frame is a flight path and
	-- not a snap from wherever the model happened to be built.
	local angle = RNG:NextNumber(0, math.pi * 2)
	local pos = Vector3.new(x, y, z)
	local heading = Vector3.new(-math.sin(angle), 0, math.cos(angle))
	local heli = buildRig(helicoptersFolder(), fxFolder(), CFrame.lookAt(pos, pos + heading))
	heli.angle = angle
	heli.pos = pos
	heli.side = if index % 2 == 0 then 1 else -1
	-- Stagger the first shot of each airframe, or a reseed opens with both ready at
	-- the same instant.
	heli.lastShotAt = now - Config.Helicopter.Cooldown + STAGGER * index
	HELIS[#HELIS + 1] = heli
end

local function spawnAll()
	refreshEdge()
	local now = os.clock()
	for i = 1, Config.Helicopter.Count do
		spawnOne(i, now)
	end
end

local function clearAll()
	for i = #HELIS, 1, -1 do
		local heli = HELIS[i]
		heli.charging = false
		if heli.model.Parent ~= nil then
			heli.model:Destroy()
		end
		if heli.tracer.Parent ~= nil then
			heli.tracer:Destroy()
		end
	end
	HELIS = {}
end

-- ---------------------------------------------------------------------------
-- Sight. Things that must not count as cover: the airframes themselves, every
-- other registered vehicle, the crowd (people are not cover), and the walker.
-- ---------------------------------------------------------------------------
local function refreshExclusions()
	local out: { Instance } = {}
	local folder = FOLDER
	if folder ~= nil and folder.Parent ~= nil then
		out[#out + 1] = folder
	end
	for _, model in ipairs(VehicleKit.list()) do
		out[#out + 1] = model
	end
	local civilians = workspace:FindFirstChild("Civilians")
	if civilians ~= nil then
		out[#out + 1] = civilians
	end
	local survivors = workspace:FindFirstChild("Survivors")
	if survivors ~= nil then
		out[#out + 1] = survivors
	end
	local player = GET_PLAYER()
	if player ~= nil then
		local state = Tripod.get(player)
		if state ~= nil then
			out[#out + 1] = state.model
		end
		local character = player.Character
		if character ~= nil then
			out[#out + 1] = character
		end
	end
	EXCLUDE = out
end

local function hasSight(from: Vector3, to: Vector3): boolean
	local delta = to - from
	if delta.Magnitude < 1e-3 then
		return true
	end
	sightParams.FilterDescendantsInstances = EXCLUDE
	return workspace:Raycast(from, delta, sightParams) == nil
end

-- ---------------------------------------------------------------------------
-- Telegraph.
-- ---------------------------------------------------------------------------
local function hideWarning(h: Heli)
	h.lamp.Transparency = 1
	h.light.Brightness = 0
	h.tracer.Transparency = 1
end

local function showWarning(h: Heli, muzzle: Vector3, hood: Vector3, now: number)
	-- Pulse, so it reads as a warning and not as a lamp that was left on.
	local pulse = 0.5 + 0.5 * math.sin(now * 26)
	h.lamp.Transparency = 0.55 - 0.45 * pulse
	h.light.Brightness = 1.5 + 3.5 * pulse
	h.tracer.Transparency = 0.55 - 0.35 * pulse

	local delta = hood - muzzle
	if delta.Magnitude > 0.5 then
		h.tracer.Size = Vector3.new(0.12, 0.12, delta.Magnitude)
		h.tracer.CFrame = aimCframe(muzzle + delta * 0.5, hood)
	end
end

-- ---------------------------------------------------------------------------
-- One frame of one helicopter.
-- ---------------------------------------------------------------------------
local function stepHeli(h: Heli, dt: number, now: number, pod: Vector3?, hood: Vector3?, downed: boolean, player: Player?)
	if h.model.Parent == nil then
		return
	end

	local alive = true
	local health = h.model:GetAttribute("VehicleHealth")
	if type(health) == "number" and health <= 0 then
		alive = false
	end
	if not alive then
		-- Shot down: VehicleKit already threw the wreck. It is not a gun platform on
		-- the way to the ground, so the charge is dropped and nothing else runs.
		if h.charging then
			h.charging = false
			h.lastShotAt = now
		end
		hideWarning(h)
		return
	end

	local orbit = Config.Helicopter.Orbit

	-- 1. Orbit. The angle advances whether or not there is a pod; only the point on
	-- the circle needs one.
	if pod ~= nil then
		h.angle = VehicleRules.orbit(h.angle, Config.Helicopter.OrbitSpeed, dt, 1)
	end

	local targetX, targetZ = h.pos.X, h.pos.Z
	if pod ~= nil then
		local cosA, sinA = math.cos(h.angle), math.sin(h.angle)
		-- How much of the circle fits inside the chunk in this direction. A pod in a
		-- corner would otherwise put the target outside the world -- or, clamped, on
		-- top of the walker. Shrink the circle instead, but never below 40% of it.
		local fitX = if cosA > 1e-3 then (EDGE.maxX - pod.X) / cosA elseif cosA < -1e-3 then (EDGE.minX - pod.X) / cosA else math.huge
		local fitZ = if sinA > 1e-3 then (EDGE.maxZ - pod.Z) / sinA elseif sinA < -1e-3 then (EDGE.minZ - pod.Z) / sinA else math.huge
		local radius = math.clamp(math.min(fitX, fitZ), orbit * 0.4, orbit)
		targetX = pod.X + cosA * radius
		targetZ = pod.Z + sinA * radius
	end

	-- 2. Height. Above whichever ground is higher, the pod's or its own, so a pod in
	-- a dip does not drag the flight path into the ridge beside it.
	local groundHere = HEIGHT_AT(h.pos.X, h.pos.Z)
	local groundPod = if pod ~= nil then HEIGHT_AT(pod.X, pod.Z) else groundHere
	local targetY = math.max(groundHere, groundPod) + Config.Helicopter.Altitude

	-- 3. Ease, never teleport. A first-order step whose lag is speed / EASE_RATE.
	local k = 1 - math.exp(-EASE_RATE * dt)
	local nx = h.pos.X + (targetX - h.pos.X) * k
	local nz = h.pos.Z + (targetZ - h.pos.Z) * k
	local ny = h.pos.Y + (targetY - h.pos.Y) * k

	-- The floor is applied after the ease: the ground under the new point can be
	-- higher than the ground the target was computed against.
	local groundNow = HEIGHT_AT(nx, nz)
	ny = math.max(ny, groundNow + MIN_CLEARANCE)

	-- 4. Pose. Face the way it is actually travelling; if it is hovering on the spot,
	-- face along the circle.
	local dx, dz = nx - h.pos.X, nz - h.pos.Z
	local forwardX, forwardZ
	local stepLen = math.sqrt(dx * dx + dz * dz)
	if stepLen > 1e-4 then
		forwardX, forwardZ = dx / stepLen, dz / stepLen
	else
		forwardX, forwardZ = -math.sin(h.angle), math.cos(h.angle)
	end

	-- Bank into the turn: the pod is on the inside, so roll toward whichever side of
	-- the nose it is on. Positive roll leans left, hence the sign.
	local bankTarget = 0
	if pod ~= nil then
		local rightX, rightZ = -forwardZ, forwardX
		local toPodX, toPodZ = pod.X - nx, pod.Z - nz
		local podLen = math.sqrt(toPodX * toPodX + toPodZ * toPodZ)
		if podLen > 1e-3 then
			local side = (toPodX * rightX + toPodZ * rightZ) / podLen
			bankTarget = -BANK_MAX * math.clamp(side, -1, 1)
		end
	end
	h.bank += (bankTarget - h.bank) * math.min(1, dt * BANK_RATE)

	local base = CFrame.lookAt(
		Vector3.new(nx, ny, nz),
		Vector3.new(nx + forwardX, ny, nz + forwardZ),
		Vector3.new(0, 1, 0)
	) * CFrame.Angles(0, 0, h.bank)
	h.model:PivotTo(base)
	h.pos = Vector3.new(nx, ny, nz)

	-- 5. Rotor. The disc spins about its own axis (whose normal is vertical) and the
	-- blades carry the visible rotation.
	h.spin = (h.spin + ROTOR_RATE * dt) % (math.pi * 2)
	local rotorBase = base * CFrame.new(0, ROTOR_Y, 0)
	h.rotor.CFrame = rotorBase * CFrame.Angles(0, 0, math.rad(90)) * CFrame.Angles(h.spin, 0, 0)
	for i, blade in ipairs(h.blades) do
		blade.CFrame = base * CFrame.new(0, BLADE_Y, 0) * CFrame.Angles(0, h.spin + (i - 1) * math.pi * 0.5, 0)
	end

	-- 6. The gun. Everything below is one decision, so it is written as one.
	local dxp = if pod ~= nil then pod.X - nx else math.huge
	local dzp = if pod ~= nil then pod.Z - nz else math.huge
	local dist = math.sqrt(dxp * dxp + dzp * dzp)

	local muzzle = (h.pods[if h.side > 0 then 1 else 2]).Position + base.LookVector * MUZZLE_AHEAD

	local engaged = pod ~= nil
		and hood ~= nil
		and player ~= nil
		and not downed
		and VehicleRules.inRange(dist, Config.Helicopter.Range)
	local sight = if engaged then hasSight(h.fuselage.Position, hood :: Vector3) else false

	if h.charging then
		if not sight then
			-- Cancelled. The cooldown is still spent: breaking line of sight has to
			-- buy the pilot something.
			h.charging = false
			h.lastShotAt = now
			hideWarning(h)
		elseif now - h.chargeAt >= Config.Helicopter.Telegraph then
			h.charging = false
			hideWarning(h)
			h.lastShotAt = now
			VehicleKit.launch({
				origin = muzzle,
				target = hood :: Vector3,
				speed = Config.Helicopter.RocketSpeed,
				damage = Config.Helicopter.Damage,
				player = player :: Player,
				colour = ROCKET_COLOUR,
			})
			h.side = -h.side
		else
			showWarning(h, muzzle, hood :: Vector3, now)
		end
	elseif AimRules.shouldFire(dist, now - h.lastShotAt, Config.Helicopter.Cooldown, sight, Config.Helicopter.Range) then
		h.charging = true
		h.chargeAt = now
		showWarning(h, muzzle, hood :: Vector3, now)
	end
end

local function step(dt: number)
	if not STARTED then
		return
	end
	dt = math.min(dt, MAX_STEP)
	local now = os.clock()

	local pod = GET_POD()
	local player = GET_PLAYER()
	if player ~= nil and player.Parent == nil then
		player = nil
	end
	local state = if player ~= nil then Tripod.get(player) else nil
	local hood: Vector3? = if state ~= nil then state.hood.Position else pod
	-- Untouchable while the machine is still coming down, and for a grace window
	-- after it lands: Tripod owns that answer, not each attacker.
	local downed = player == nil or not Tripod.engageable(player)

	refreshExclusions()

	for i = #HELIS, 1, -1 do
		local heli = HELIS[i]
		if heli.model.Parent == nil then
			-- Debris has cleared the wreck: it is not part of the flight any more.
			if heli.tracer.Parent ~= nil then
				heli.tracer:Destroy()
			end
			table.remove(HELIS, i)
		else
			stepHeli(heli, dt, now, pod, hood, downed, player)
		end
	end
end

local API: Api = {
	reset = function()
		if not STARTED then
			return
		end
		clearAll()
		spawnAll()
	end,
	list = function(): { Model }
		local out: { Model } = {}
		for i = 1, #HELIS do
			local model = HELIS[i].model
			if model.Parent ~= nil then
				out[#out + 1] = model
			end
		end
		return out
	end,
}

function Helicopters.start(deps: Deps): Api
	GET_POD = deps.getPod
	GET_PLAYER = deps.getPlayer
	HEIGHT_AT = deps.heightAt
	BOUNDS = deps.bounds
	refreshEdge()

	if STARTED then
		-- Already flying: rebinding the getters is enough; the airframes stay up.
		return API
	end
	STARTED = true

	spawnAll()

	RunService.Heartbeat:Connect(function(dt: number)
		step(dt)
	end)

	return API
end

-- A new run: new ground, new airframes. Main calls this after a reseed, because the
-- orbit is tied to the pod's new position and the altitude to the new terrain.
function Helicopters.reset()
	API.reset()
end

return Helicopters
