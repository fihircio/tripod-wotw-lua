--!strict
-- Survivors: the humans who shoot back.
--
-- Phase 3's counter-pressure. Every body is built in code like a Civilian (same
-- silhouette, darker clothes) but carries a rocket launcher on the shoulder. On one
-- Heartbeat they either run from the walker, or -- when it is in range and actually
-- visible -- aim, show a 0.6 s warning, and launch a rocket that leads the hood.
--
-- The rules that matter:
--   * A shot needs line of sight at fire time: the shoulder-to-hood ray must be
--     clear, so a building is real cover, not decoration.
--   * The warning is real: the charge is re-checked every frame, so stepping out of
--     sight cancels the rocket and still costs the shooter its cooldown.
--   * Rockets lead the moving hood through AimRules.lead, die on the hood, on a wall
--     or at the end of their lifetime, and never exceed MAX_FLIGHTS.
--   * Nothing fires while the pilot is Downed.
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local AimRules = require(ReplicatedStorage.Shared.AimRules)

local Tripod = require(script.Parent.Tripod)

export type Bounds = { minX: number, maxX: number, minZ: number, maxZ: number }

export type Deps = {
	getPod: () -> Vector3?,
	getPlayer: () -> Player?,
	heightAt: (number, number) -> number,
	bounds: Bounds,
}

export type Api = { list: () -> { Model } }

type Survivor = {
	model: Model,
	launcher: BasePart,
	warning: BasePart,
	tracer: BasePart,
	x: number,
	z: number,
	groundY: number,
	dirX: number,
	dirZ: number,
	jitterCos: number,
	jitterSin: number,
	lastShotAt: number,
	charging: boolean,
	chargeAt: number,
}

type Flight = { part: BasePart, bornAt: number }

-- ---------------------------------------------------------------------------
-- Shape. Same stack as Civilians (legs, torso, head), so nothing here is a new
-- Config number: 1.8 + 2 + 1.8 = 5.6 studs, root 2.8 above the feet.
-- ---------------------------------------------------------------------------
local BODY = {
	LegHeight = 1.8,
	LegWidth = 0.9,
	LegX = 0.5,
	TorsoWidth = 2,
	TorsoHeight = 2,
	TorsoDepth = 1,
	HeadWidth = 1.6,
	HeadHeight = 1.8,
}

local HALF_HEIGHT = (BODY.LegHeight + BODY.TorsoHeight + BODY.HeadHeight) * 0.5
local HEAD_Y = BODY.TorsoHeight * 0.5 + BODY.HeadHeight * 0.5
local LEG_Y = -(BODY.TorsoHeight * 0.5 + BODY.LegHeight * 0.5)

-- Launcher: a dark tube on the right shoulder, long enough to read at dusk.
local LAUNCHER_SIZE = Vector3.new(0.5, 0.5, 2.6)
local LAUNCHER_HALF = LAUNCHER_SIZE.Z * 0.5
local LAUNCHER_X = 1.15
local LAUNCHER_Y = 0.7
local LAUNCHER_Z = -0.6
local LAUNCHER_OFFSET = CFrame.new(LAUNCHER_X, LAUNCHER_Y, LAUNCHER_Z)

-- ---------------------------------------------------------------------------
-- Behaviour numbers Config does not carry. TELEGRAPH and HIT_RADIUS come from the
-- task spec; the rest are this module's own caps and are reported in the handoff.
-- ---------------------------------------------------------------------------
local TELEGRAPH = 0.6 -- seconds of warning before the rocket
local HIT_RADIUS = 6 -- studs from the hood that count as a hit
local MAX_FLIGHTS = 6 -- live rockets at once
local ROCKET_LIFETIME = 4 -- seconds; Range / ProjectileSpeed is under 2
local MAX_STEP = 0.1 -- a frame longer than this is clamped, as Tripod does
local SPAWN_SPACING = 7 -- studs between spawn points
local MARGIN = 8 -- keep spawns and movement off the chunk edge
local FLEE_JITTER = math.rad(28) -- fan a running crowd instead of one line

local SKIN = Color3.fromRGB(176, 148, 120)
-- Darker clothing than the civilians: these are the ones standing their ground.
local TROUSERS = Color3.fromRGB(36, 38, 44)
local PALETTE = {
	Color3.fromRGB(48, 50, 58),
	Color3.fromRGB(56, 48, 42),
	Color3.fromRGB(42, 52, 46),
	Color3.fromRGB(60, 60, 66),
	Color3.fromRGB(38, 42, 50),
}
local LAUNCHER_COLOUR = Color3.fromRGB(44, 46, 44)
local WARN_COLOUR = Color3.fromRGB(255, 96, 24)
local ROCKET_COLOUR = Color3.fromRGB(255, 176, 64)

-- ---------------------------------------------------------------------------
-- Module state. One chunk, one set. start() binds the world; a second start()
-- re-binds the getters but keeps the bodies, like Civilians.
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
local EDGE: Bounds = { minX = 0, maxX = 0, minZ = 0, maxZ = 0 }

local SURVIVORS: { Survivor } = {}
local FLIGHTS: { Flight } = {}
local FOLDER: Folder? = nil
local FX: Folder? = nil
local RNG = Random.new(Config.Chunk.Seed + 1)
local STARTED = false
local LAST_POD: Vector3? = nil
local POD_VEL = Vector3.new(0, 0, 0)
local EXCLUDE: { Instance } = {}

local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude
local rocketParams = RaycastParams.new()
rocketParams.FilterType = Enum.RaycastFilterType.Exclude

local Survivors = {}

local function survivorsFolder(): Folder
	local existing = FOLDER
	if existing ~= nil and existing.Parent ~= nil then
		return existing
	end
	local found = workspace:FindFirstChild("Survivors")
	if found ~= nil and found:IsA("Folder") then
		FOLDER = found
	else
		local folder = Instance.new("Folder")
		folder.Name = "Survivors"
		folder.Parent = workspace
		FOLDER = folder
	end
	return FOLDER :: Folder
end

local function fxFolder(): Folder
	local existing = FX
	if existing ~= nil and existing.Parent ~= nil then
		return existing
	end
	local found = survivorsFolder():FindFirstChild("FX")
	if found ~= nil and found:IsA("Folder") then
		FX = found
	else
		local folder = Instance.new("Folder")
		folder.Name = "FX"
		folder.Parent = survivorsFolder()
		FX = folder
	end
	return FX :: Folder
end

-- Things a sight ray or a rocket must ignore: the survivors themselves, the
-- civilians (people are not cover), the walker, and the pilot's character if one
-- ever exists. Everything else -- terrain, buildings, rubble -- blocks.
local function refreshExclusions()
	local out: { Instance } = {}
	local folder = FOLDER
	if folder ~= nil and folder.Parent ~= nil then
		out[#out + 1] = folder
	end
	local civilians = workspace:FindFirstChild("Civilians")
	if civilians ~= nil then
		out[#out + 1] = civilians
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

local function refreshEdge()
	local minX = BOUNDS.minX + MARGIN
	local maxX = BOUNDS.maxX - MARGIN
	local minZ = BOUNDS.minZ + MARGIN
	local maxZ = BOUNDS.maxZ - MARGIN
	if maxX < minX then
		minX, maxX = BOUNDS.minX, BOUNDS.maxX
	end
	if maxZ < minZ then
		minZ, maxZ = BOUNDS.minZ, BOUNDS.maxZ
	end
	EDGE = { minX = minX, maxX = maxX, minZ = minZ, maxZ = maxZ }
end

-- Bodies never answer a raycast. Tripod.surfaceAt casts straight down looking for
-- ground and filters only its own model, so a queryable head would let the walker
-- stand on a person. FX parts are queryable for nobody too.
local function bodyPart(name: string, size: Vector3, colour: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = colour
	part.Material = Enum.Material.SmoothPlastic
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

local function fxPart(name: string, size: Vector3, colour: Color3, shape: Enum.PartType?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = shape or Enum.PartType.Block
	part.Size = size
	part.Color = colour
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Transparency = 1
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

-- lookAt is degenerate when the direction is (nearly) straight up or down, and a
-- hood directly overhead is possible in play. Pick a different up vector there.
local function aimCframe(from: Vector3, to: Vector3): CFrame
	local delta = to - from
	local len = delta.Magnitude
	if len < 1e-3 then
		return CFrame.new(from)
	end
	local up = if math.abs(delta.Y) > len * 0.999 then Vector3.new(0, 0, 1) else Vector3.new(0, 1, 0)
	return CFrame.lookAt(from, to, up)
end

local function farEnough(x: number, z: number): boolean
	local limit = SPAWN_SPACING * SPAWN_SPACING
	for i = 1, #SURVIVORS do
		local dx = SURVIVORS[i].x - x
		local dz = SURVIVORS[i].z - z
		if dx * dx + dz * dz < limit then
			return false
		end
	end
	return true
end

-- Scattered spawn inside bounds, on the ground. If 48 draws all land too close to
-- a neighbour, the last draw is used anyway: under-spawning is worse.
local function spawnSpot(): (number, number, number)
	local x = (EDGE.minX + EDGE.maxX) * 0.5
	local z = (EDGE.minZ + EDGE.maxZ) * 0.5
	for _ = 1, 48 do
		x = RNG:NextNumber(EDGE.minX, EDGE.maxX)
		z = RNG:NextNumber(EDGE.minZ, EDGE.maxZ)
		if farEnough(x, z) then
			break
		end
	end
	return x, z, HEIGHT_AT(x, z)
end

local function build(x: number, z: number, groundY: number, jitter: number): Survivor
	local colour = PALETTE[RNG:NextInteger(1, #PALETTE)]
	local model = Instance.new("Model")
	model.Name = "Survivor"

	local base = CFrame.new(x, groundY + HALF_HEIGHT, z)
	local root = bodyPart("HumanoidRootPart", Vector3.new(BODY.TorsoWidth, BODY.TorsoHeight, BODY.TorsoDepth), colour)
	local head = bodyPart("Head", Vector3.new(BODY.HeadWidth, BODY.HeadHeight, BODY.HeadWidth), SKIN)
	local legL = bodyPart("LeftLeg", Vector3.new(BODY.LegWidth, BODY.LegHeight, BODY.LegWidth), TROUSERS)
	local legR = bodyPart("RightLeg", Vector3.new(BODY.LegWidth, BODY.LegHeight, BODY.LegWidth), TROUSERS)
	local launcher = bodyPart("Launcher", LAUNCHER_SIZE, LAUNCHER_COLOUR)

	root.CFrame = base
	head.CFrame = base * CFrame.new(0, HEAD_Y, 0)
	legL.CFrame = base * CFrame.new(-BODY.LegX, LEG_Y, 0)
	legR.CFrame = base * CFrame.new(BODY.LegX, LEG_Y, 0)
	launcher.CFrame = base * LAUNCHER_OFFSET

	model.PrimaryPart = root
	for _, part in { root, head, legL, legR, launcher } do
		part.Parent = model
	end
	model.Parent = survivorsFolder()
	model:SetAttribute("Survivor", true)
	model:SetAttribute("Speed", Config.Survivors.Speed)

	-- The warning lives outside the model on purpose: model:PivotTo moves every
	-- descendant, so a child glow would be torn to the body every frame instead of
	-- sitting on the muzzle.
	local warning = fxPart("Warning", Vector3.new(0.7, 0.7, 0.7), WARN_COLOUR, Enum.PartType.Ball)
	warning.Parent = fxFolder()
	local tracer = fxPart("Tracer", Vector3.new(0.08, 0.08, 1), WARN_COLOUR)
	tracer.Parent = fxFolder()

	return {
		model = model,
		launcher = launcher,
		warning = warning,
		tracer = tracer,
		x = x,
		z = z,
		groundY = groundY,
		dirX = 1,
		dirZ = 0,
		jitterCos = math.cos(jitter),
		jitterSin = math.sin(jitter),
		lastShotAt = -math.huge,
		charging = false,
		chargeAt = 0,
	}
end

local function hasSight(from: Vector3, to: Vector3): boolean
	sightParams.FilterDescendantsInstances = EXCLUDE
	local hit = workspace:Raycast(from, to - from, sightParams)
	return hit == nil
end

local function launch(muzzle: Vector3, hood: Vector3)
	local flight = AimRules.lead(muzzle, hood, POD_VEL, Config.Survivors.ProjectileSpeed)

	local part = Instance.new("Part")
	part.Name = "Rocket"
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.new(0.7, 0.7, 0.7)
	part.Color = ROCKET_COLOUR
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CFrame = aimCframe(muzzle, flight)
	part.Parent = fxFolder()

	local light = Instance.new("PointLight")
	light.Color = ROCKET_COLOUR
	light.Range = 14
	light.Brightness = 2
	light.Parent = part

	FLIGHTS[#FLIGHTS + 1] = { part = part, bornAt = os.clock() }
end

local function hideWarning(s: Survivor)
	s.warning.Transparency = 1
	s.tracer.Transparency = 1
end

local function showWarning(s: Survivor, muzzle: Vector3, hood: Vector3, now: number)
	-- Pulse so it reads as a warning, not a lamp that was left on.
	local pulse = 0.15 + 0.35 * (0.5 + 0.5 * math.sin(now * 22))
	s.warning.CFrame = CFrame.new(muzzle)
	s.warning.Transparency = pulse
	s.tracer.Transparency = 0.45
	local delta = hood - muzzle
	if delta.Magnitude > 0.5 then
		s.tracer.Size = Vector3.new(0.08, 0.08, delta.Magnitude)
		s.tracer.CFrame = aimCframe(muzzle + delta * 0.5, hood)
	end
end

local function stepSurvivor(s: Survivor, dt: number, now: number, pod: Vector3?, hood: Vector3?, downed: boolean)
	if s.model.Parent == nil then
		s.charging = false
		s.warning.Transparency = 1
		s.tracer.Transparency = 1
		return
	end

	local sx, sz = s.x, s.z
	local dist = math.huge
	if pod ~= nil then
		local ox = sx - pod.X
		local oz = sz - pod.Z
		dist = math.sqrt(ox * ox + oz * oz)
	end

	-- 1. Reposition. Inside FleeRadius it backs away from the pod at Speed, fanned
	-- by its own angle so four bodies do not run down one line.
	local nx, nz = sx, sz
	local moved = false
	local moveX, moveZ = 0, 0
	if pod ~= nil and dist < Config.Survivors.FleeRadius then
		local ox = sx - pod.X
		local oz = sz - pod.Z
		local len = math.sqrt(ox * ox + oz * oz)
		if len < 1e-3 then
			ox, oz, len = s.dirX, s.dirZ, 1
		end
		local bx, bz = ox / len, oz / len
		moveX = bx * s.jitterCos - bz * s.jitterSin
		moveZ = bx * s.jitterSin + bz * s.jitterCos
		nx = math.clamp(sx + moveX * Config.Survivors.Speed * dt, EDGE.minX, EDGE.maxX)
		nz = math.clamp(sz + moveZ * Config.Survivors.Speed * dt, EDGE.minZ, EDGE.maxZ)
		moved = nx ~= sx or nz ~= sz
	end

	-- Height is the sampled ground, every frame: nobody floats, nobody sinks.
	local groundY = HEIGHT_AT(nx, nz)

	-- 2. Aim only if the pod is in range and the shoulder-to-hood ray is clear.
	-- The shoulder is placed on the pod-facing side, which is where the launcher
	-- ends up when the body turns; so the ray is the launcher's actual sight line.
	local faceX, faceZ = s.dirX, s.dirZ
	if pod ~= nil then
		local ax = pod.X - nx
		local az = pod.Z - nz
		local alen = math.sqrt(ax * ax + az * az)
		if alen > 1e-3 then
			faceX, faceZ = ax / alen, az / alen
		end
	end
	local aiming = false
	if pod ~= nil and hood ~= nil and not downed and dist <= Config.Survivors.Range then
		local rx = -faceZ
		local rz = faceX
		local shoulder = Vector3.new(
			nx + rx * LAUNCHER_X,
			groundY + HALF_HEIGHT + LAUNCHER_Y,
			nz + rz * LAUNCHER_X
		)
		aiming = hasSight(shoulder, hood)
	end

	-- 3. Pose. Facing the walker while shooting back reads correctly even while
	-- backing away; otherwise face the run.
	local lookX, lookZ = s.dirX, s.dirZ
	if aiming and pod ~= nil then
		local ax = pod.X - nx
		local az = pod.Z - nz
		local alen = math.sqrt(ax * ax + az * az)
		if alen > 1e-3 then
			lookX, lookZ = ax / alen, az / alen
		end
	elseif moved then
		local mlen = math.sqrt(moveX * moveX + moveZ * moveZ)
		if mlen > 1e-3 then
			lookX, lookZ = moveX / mlen, moveZ / mlen
		end
	end
	s.dirX, s.dirZ = lookX, lookZ

	local y = groundY + HALF_HEIGHT
	local base = CFrame.lookAt(Vector3.new(nx, y, nz), Vector3.new(nx + lookX, y, nz + lookZ))
	s.model:PivotTo(base)

	local shoulder = base * LAUNCHER_OFFSET
	if aiming and hood ~= nil then
		s.launcher.CFrame = aimCframe(shoulder.Position, hood)
	else
		s.launcher.CFrame = shoulder
	end

	s.x = nx
	s.z = nz
	s.groundY = groundY

	local muzzle = s.launcher.Position + s.launcher.CFrame.LookVector * LAUNCHER_HALF

	-- 4. Fire. A charge is re-checked every frame; losing sight cancels it and
	-- still spends the cooldown, which is what makes breaking sight worthwhile.
	if s.charging then
		if not aiming or hood == nil then
			s.charging = false
			s.lastShotAt = now
			hideWarning(s)
		elseif now - s.chargeAt >= TELEGRAPH then
			s.charging = false
			hideWarning(s)
			if #FLIGHTS < MAX_FLIGHTS then
				launch(muzzle, hood)
			end
			s.lastShotAt = now
		else
			showWarning(s, muzzle, hood, now)
		end
	elseif aiming
		and hood ~= nil
		and #FLIGHTS < MAX_FLIGHTS
		and AimRules.shouldFire(dist, now - s.lastShotAt, Config.Survivors.Cooldown, aiming, Config.Survivors.Range)
	then
		s.charging = true
		s.chargeAt = now
		showWarning(s, muzzle, hood, now)
	end
end

local function stepFlights(dt: number, now: number, hood: Vector3?)
	for i = #FLIGHTS, 1, -1 do
		local flight = FLIGHTS[i]
		local part = flight.part
		local remove = false

		if part.Parent == nil then
			remove = true
		elseif now - flight.bornAt > ROCKET_LIFETIME then
			remove = true
		elseif hood == nil then
			remove = true -- no walker left to chase
		else
			local from = part.Position
			local delta = hood - from
			local dist = delta.Magnitude
			if dist <= HIT_RADIUS then
				local player = GET_PLAYER()
				if player ~= nil then
					Tripod.applyDamage(player, Config.Survivors.Damage, from)
				end
				remove = true
			else
				local aim = AimRules.lead(from, hood, POD_VEL, Config.Survivors.ProjectileSpeed)
				local dir = aim - from
				if dir.Magnitude < 1e-3 then
					dir = delta
				end
				local unit = dir.Unit
				local travel = math.min(dist, Config.Survivors.ProjectileSpeed * dt)

				-- A rocket does not pass through the building the pilot ducked
				-- behind: if the step is blocked, it detonates on the wall.
				rocketParams.FilterDescendantsInstances = EXCLUDE
				if workspace:Raycast(from, unit * travel, rocketParams) ~= nil then
					remove = true
				else
					part.CFrame = aimCframe(from + unit * travel, aim)
				end
			end
		end

		if remove then
			part:Destroy()
			table.remove(FLIGHTS, i)
		end
	end
end

-- Estimated pod velocity, for AimRules.lead. getPod only gives a position, so the
-- server differences it and smooths the result; the rocket leads where the hood is
-- going, not where it is.
local function trackPod(dt: number): Vector3?
	local pod = GET_POD()
	if pod == nil then
		LAST_POD = nil
		POD_VEL = Vector3.new(0, 0, 0)
		return nil
	end
	local previous = LAST_POD
	if previous ~= nil and dt > 0 then
		local raw = (pod - previous) / dt
		POD_VEL = POD_VEL + (raw - POD_VEL) * math.min(1, dt * 8)
	end
	LAST_POD = pod
	return pod
end

local function step(dt: number)
	if not STARTED then
		return
	end
	dt = math.min(dt, MAX_STEP)
	local now = os.clock()

	local pod = trackPod(dt)

	local player = GET_PLAYER()
	if player ~= nil and player.Parent == nil then
		player = nil
	end
	local state = if player ~= nil then Tripod.get(player) else nil
	local hood = if state ~= nil then state.hood.Position else pod
	-- Untouchable while the machine is still coming down, and for a grace window
	-- after it lands: Tripod owns that answer, not each attacker.
	local downed = player == nil or not Tripod.engageable(player)

	refreshExclusions()

	for i = 1, #SURVIVORS do
		stepSurvivor(SURVIVORS[i], dt, now, pod, hood, downed)
	end
	stepFlights(dt, now, hood)
end

local API: Api = {
	list = function(): { Model }
		local out: { Model } = {}
		for i = 1, #SURVIVORS do
			out[i] = SURVIVORS[i].model
		end
		return out
	end,
}

function Survivors.start(deps: Deps): Api
	GET_POD = deps.getPod
	GET_PLAYER = deps.getPlayer
	HEIGHT_AT = deps.heightAt
	BOUNDS = deps.bounds
	refreshEdge()

	if STARTED then
		-- Already running: rebinding the getters is enough; the bodies stay put.
		return API
	end
	STARTED = true

	for _ = 1, Config.Survivors.Count do
		local x, z, groundY = spawnSpot()
		local jitter = RNG:NextNumber(-FLEE_JITTER, FLEE_JITTER)
		SURVIVORS[#SURVIVORS + 1] = build(x, z, groundY, jitter)
	end

	-- One loop for all of them, same shape as Civilians.
	RunService.Heartbeat:Connect(function(dt: number)
		step(dt)
	end)

	return API
end

-- A new run: the launchers go home and a fresh set takes post on the new ground.
function Survivors.reset()
	for i = #SURVIVORS, 1, -1 do
		local survivor = SURVIVORS[i]
		if survivor.model.Parent ~= nil then
			survivor.model:Destroy()
		end
	end
	SURVIVORS = {}
	refreshEdge()
	for _ = 1, Config.Survivors.Count do
		local x, z, groundY = spawnSpot()
		local jitter = RNG:NextNumber(-FLEE_JITTER, FLEE_JITTER)
		SURVIVORS[#SURVIVORS + 1] = build(x, z, groundY, jitter)
	end
end

return Survivors
