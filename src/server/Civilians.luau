--!strict
-- Civilians: the humans that scatter when the tripod walks in.
--
-- Every body is built in code (no assets), anchored, and moved by one Heartbeat
-- loop. Harvest reads list(), checks the "Caught" attribute and sets it when it
-- grabs somebody; removal after that is the harvest service's business, so
-- nothing here ever deletes a model.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Cone = require(ReplicatedStorage.Shared.Cone)
local Nerve = require(ReplicatedStorage.Shared.Nerve)

export type Bounds = { minX: number, maxX: number, minZ: number, maxZ: number }

export type Api = {
	list: () -> { Model }, -- live, uncaught-or-caught, callers filter on the attribute
	spawnOne: (at: Vector3?) -> Model,
}

export type HeightAt = (x: number, z: number) -> number
export type GetPod = () -> Vector3?

type Spot = { x: number, z: number, y: number }

type Civilian = {
	model: Model,
	root: BasePart,
	spawnX: number,
	spawnZ: number,
	x: number,
	z: number,
	groundY: number,
	placedY: number,
	dirX: number,
	dirZ: number,
	jitterCos: number,
	jitterSin: number,
	targetX: number,
	targetZ: number,
	nextWander: number,
}

local Civilians = {}

-- ---------------------------------------------------------------------------
-- Geometry. Config carries movement numbers only, so the body's proportions are
-- shape, not a tunable, and stay here. The stack is symmetric (legs, torso,
-- head) so the root is exactly half the body height above the feet:
-- 1.8 + 2 + 1.8 = 5.6 studs tall, root 2.8 above the ground.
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

-- ---------------------------------------------------------------------------
-- Behaviour constants Config does not carry (no Config field was added; these
-- are reported in the task handoff).
-- ---------------------------------------------------------------------------
local IDLE_SPEED = 0.35 -- fraction of Config.Civilians.Speed while wandering
local WANDER_MIN = 2.5 -- seconds between idle re-targets
local WANDER_MAX = 5
local ARRIVE = 1.5 -- studs; close enough to an idle target
local PROBE_AHEAD = 2 -- studs ahead sampled for a wall (spec)
local STEP_UP = 3 -- a rise this large ahead counts as a wall (spec)
local SLIDE_DEG = 60 -- wall slide angle (spec)
local JITTER_MAX = math.rad(22) -- how far a flee line may be twisted per civilian
local JITTER_STEP = math.rad(3) -- quantisation step used to de-duplicate it
local PIT_DROP = Config.Chunk.Amplitude * 0.5 -- river/crater rejection depth
local RING = Config.Chunk.Cell * 0.5 -- neighbour radius for the pit test
local MARGIN = Config.Chunk.Cell * 0.5 -- keep bodies off the chunk edge

local SLIDE_COS = math.cos(math.rad(SLIDE_DEG))
local SLIDE_SIN = math.sin(math.rad(SLIDE_DEG))

local SKIN = Color3.fromRGB(196, 170, 142)
local TROUSERS = Color3.fromRGB(62, 64, 72)
-- Muted clothing: drained suburbia, nothing that competes with the beam.
local PALETTE = {
	Color3.fromRGB(92, 96, 104),
	Color3.fromRGB(104, 96, 82),
	Color3.fromRGB(84, 96, 86),
	Color3.fromRGB(70, 74, 82),
	Color3.fromRGB(110, 100, 96),
}

-- ---------------------------------------------------------------------------
-- Module state. One chunk, one set of civilians: start() binds the world, keeps
-- the bodies it already spawned, and only re-binds on a second call.
-- ---------------------------------------------------------------------------
local HEIGHT_AT: HeightAt = function(_x: number, _z: number): number
	return 0
end
local GET_POD: GetPod = function(): Vector3?
	return nil
end
local GET_LIGHT: () -> { apex: Vector3, dir: Vector3 }? = function()
	return nil
end

local BOUNDS: Bounds = { minX = 0, maxX = 0, minZ = 0, maxZ = 0 }
local CIVS: { Civilian } = {}
local MODELS: { Model } = {}
local FOLDER: Folder? = nil
local RNG = Random.new(Config.Chunk.Seed)

-- Where people actually are: three seeded clusters, not a uniform sprinkle.
local CLUSTERS: { { x: number, z: number } } = {}
local CLUSTER_COUNT = 3
local CLUSTER_RADIUS = 45
local CLUSTER_BIAS = 0.78
local STARTED = false
local ELAPSED = 0
local USED_JITTER: { [number]: boolean } = {}

local function container(): Folder
	local existing = FOLDER
	if existing ~= nil and existing.Parent ~= nil then
		return existing
	end
	local found = workspace:FindFirstChild("Civilians")
	if found ~= nil and found:IsA("Folder") then
		FOLDER = found
	else
		local folder = Instance.new("Folder")
		folder.Name = "Civilians"
		folder.Parent = workspace
		FOLDER = folder
	end
	return FOLDER :: Folder
end

-- Per-civilian flee offset. Two civilians drawing the same angle would run as
-- one line, so a draw that collides with one already handed out is thrown away
-- and redrawn; if the random draws keep colliding, the scan below walks the free
-- quantised slots (15 of them for 14 civilians, so spawning always terminates).
local function nextJitter(): number
	for _ = 1, 32 do
		local angle = RNG:NextNumber(-JITTER_MAX, JITTER_MAX)
		local key = math.round(angle / JITTER_STEP)
		if USED_JITTER[key] ~= true then
			USED_JITTER[key] = true
			return key * JITTER_STEP
		end
	end
	local slots = math.round(JITTER_MAX / JITTER_STEP)
	for key = -slots, slots do
		if USED_JITTER[key] ~= true then
			USED_JITTER[key] = true
			return key * JITTER_STEP
		end
	end
	-- More bodies than slots (only possible through extra spawnOne calls): reuse
	-- the last draw rather than stacking everybody on the same angle.
	return RNG:NextNumber(-JITTER_MAX, JITTER_MAX)
end

-- A river bed or a crater floor sits well below the ring around it. Sampling
-- four neighbours is the only signal heightAt gives us for "water / crater", so
-- that is what the spawn filter uses: no water surface level, no crater list.
local function isPit(x: number, z: number, y: number): boolean
	local ring = HEIGHT_AT(x + RING, z)
		+ HEIGHT_AT(x - RING, z)
		+ HEIGHT_AT(x, z + RING)
		+ HEIGHT_AT(x, z - RING)
	return y < ring * 0.25 - PIT_DROP
end

local function farFromOthers(x: number, z: number, spacing: number): boolean
	if spacing <= 0 then
		return true
	end
	local limit = spacing * spacing
	for i = 1, #CIVS do
		local other = CIVS[i]
		local dx = other.x - x
		local dz = other.z - z
		if dx * dx + dz * dz < limit then
			return false
		end
	end
	return true
end

-- Scattered spawn point inside the bounds. Always returns: if 48 draws all land
-- on water/craters (or too close to a neighbour) the last draw is used anyway,
-- because under-spawning is worse than a body on a crater rim and the per-frame
-- ground clamp keeps it on the surface.
local function randomSpot(spacing: number): Spot
	local minX = BOUNDS.minX + MARGIN
	local maxX = BOUNDS.maxX - MARGIN
	local minZ = BOUNDS.minZ + MARGIN
	local maxZ = BOUNDS.maxZ - MARGIN
	if maxX <= minX then
		minX, maxX = BOUNDS.minX, BOUNDS.maxX
	end
	if maxZ <= minZ then
		minZ, maxZ = BOUNDS.minZ, BOUNDS.maxZ
	end

	local x = (minX + maxX) * 0.5
	local z = (minZ + maxZ) * 0.5
	for _ = 1, 48 do
		-- Mostly near a cluster: a crowd you can find and sweep in one pass reads
		-- far better than fourteen people scattered over half a kilometre.
		if #CLUSTERS > 0 and RNG:NextNumber() < CLUSTER_BIAS then
			local cluster = CLUSTERS[RNG:NextInteger(1, #CLUSTERS)]
			x = math.clamp(cluster.x + RNG:NextNumber(-CLUSTER_RADIUS, CLUSTER_RADIUS), minX, maxX)
			z = math.clamp(cluster.z + RNG:NextNumber(-CLUSTER_RADIUS, CLUSTER_RADIUS), minZ, maxZ)
		else
			x = RNG:NextNumber(minX, maxX)
			z = RNG:NextNumber(minZ, maxZ)
		end
		local y = HEIGHT_AT(x, z)
		if not isPit(x, z, y) and farFromOthers(x, z, spacing) then
			return { x = x, z = z, y = y }
		end
	end
	return { x = x, z = z, y = HEIGHT_AT(x, z) }
end

local function newPart(name: string, size: Vector3, colour: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = colour
	part.Material = Enum.Material.SmoothPlastic
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

local function build(x: number, z: number, groundY: number, jitter: number): Civilian
	local colour = PALETTE[RNG:NextInteger(1, #PALETTE)]
	local model = Instance.new("Model")
	model.Name = "Civilian"

	local root = newPart("HumanoidRootPart", Vector3.new(BODY.TorsoWidth, BODY.TorsoHeight, BODY.TorsoDepth), colour)
	local head = newPart("Head", Vector3.new(BODY.HeadWidth, BODY.HeadHeight, BODY.HeadWidth), SKIN)
	local legL = newPart("LeftLeg", Vector3.new(BODY.LegWidth, BODY.LegHeight, BODY.LegWidth), TROUSERS)
	local legR = newPart("RightLeg", Vector3.new(BODY.LegWidth, BODY.LegHeight, BODY.LegWidth), TROUSERS)

	local y = groundY + HALF_HEIGHT
	root.CFrame = CFrame.new(x, y, z)
	head.CFrame = root.CFrame * CFrame.new(0, HEAD_Y, 0)
	legL.CFrame = root.CFrame * CFrame.new(-BODY.LegX, LEG_Y, 0)
	legR.CFrame = root.CFrame * CFrame.new(BODY.LegX, LEG_Y, 0)

	model.PrimaryPart = root
	root.Parent = model
	head.Parent = model
	legL.Parent = model
	legR.Parent = model
	model.Parent = container()

	model:SetAttribute("Caught", false)
	model:SetAttribute("Speed", Config.Civilians.Speed)

	return {
		model = model,
		root = root,
		spawnX = x,
		spawnZ = z,
		x = x,
		z = z,
		groundY = groundY,
		placedY = y,
		dirX = 1,
		dirZ = 0,
		jitterCos = math.cos(jitter),
		jitterSin = math.sin(jitter),
		targetX = x,
		targetZ = z,
		nextWander = ELAPSED + RNG:NextNumber(WANDER_MIN, WANDER_MAX),
	}
end

local function add(spot: Spot): Model
	local civ = build(spot.x, spot.z, spot.y, nextJitter())
	CIVS[#CIVS + 1] = civ
	MODELS[#MODELS + 1] = civ.model
	return civ.model
end

-- One frame for every body that is still free. Nothing in here allocates an
-- Instance or a table: the state table is mutated in place and Vector3/CFrame are
-- value types.
local function step(dt: number)
	if not STARTED then
		return
	end

	local pod = GET_POD()
	local chasing = pod ~= nil
	local podX, podZ = 0, 0
	if pod ~= nil then
		podX, podZ = pod.X, pod.Z
	end

	ELAPSED += dt

	local fleeSpeed = Config.Civilians.Speed
	local idleSpeed = fleeSpeed * IDLE_SPEED
	-- The lamp: where it is and where it points, refreshed once per frame.
	local light = GET_LIGHT()
	local idleR = Config.Civilians.IdleRadius
	local minX = BOUNDS.minX + MARGIN
	local maxX = BOUNDS.maxX - MARGIN
	local minZ = BOUNDS.minZ + MARGIN
	local maxZ = BOUNDS.maxZ - MARGIN
	local height = HEIGHT_AT

	for i = 1, #CIVS do
		local c = CIVS[i]
		if c.model.Parent ~= nil and c.model:GetAttribute("Caught") ~= true then
			local dx: number
			local dz: number
			local speed: number
			local mode: string = "wander"

			if chasing then
				local ox = c.x - podX
				local oz = c.z - podZ
				local dist = math.sqrt(ox * ox + oz * oz)
				local lit = false
				if light ~= nil and dist <= Config.Spot.Range then
					lit = Cone.contains(
						light.apex,
						light.dir,
						Config.Spot.HalfAngleDeg,
						Config.Spot.Range,
						Vector3.new(c.x, c.groundY + HALF_HEIGHT, c.z)
					)
				end
				mode = Nerve.mode(lit, dist, Config.Civilians.FleeRadius)
			end

			if mode ~= "wander" then
				-- Run straight away from the pod, twisted by this body's own
				-- angle so a crowd fans out instead of forming one line.
				local ox = c.x - podX
				local oz = c.z - podZ
				local len = math.sqrt(ox * ox + oz * oz)
				if len < 1e-3 then
					ox, oz, len = c.dirX, c.dirZ, 1 -- directly under the hood
				end
				local bx = ox / len
				local bz = oz / len
				dx = bx * c.jitterCos - bz * c.jitterSin
				dz = bx * c.jitterSin + bz * c.jitterCos
				speed = Nerve.speed(mode, fleeSpeed)
			else
				-- Idle: stroll to a target inside IdleRadius of home, re-targeting
				-- on arrival or on a timer (never every frame).
				local tx = c.targetX - c.x
				local tz = c.targetZ - c.z
				local td2 = tx * tx + tz * tz
				if td2 < ARRIVE * ARRIVE or ELAPSED >= c.nextWander then
					local angle = RNG:NextNumber(0, math.pi * 2)
					local radius = RNG:NextNumber(0, idleR)
					c.targetX = math.clamp(c.spawnX + math.cos(angle) * radius, minX, maxX)
					c.targetZ = math.clamp(c.spawnZ + math.sin(angle) * radius, minZ, maxZ)
					c.nextWander = ELAPSED + RNG:NextNumber(WANDER_MIN, WANDER_MAX)
					tx = c.targetX - c.x
					tz = c.targetZ - c.z
					td2 = tx * tx + tz * tz
				end
				if td2 < 1e-4 then
					dx = c.dirX
					dz = c.dirZ
				else
					local len = math.sqrt(td2)
					dx = tx / len
					dz = tz / len
				end
				speed = idleSpeed
			end

			-- Wall ahead? A rise of more than 3 studs two studs out is a building
			-- or a crater wall; rotate the desired heading by +-60 degrees and
			-- slide along whichever side has the lower ground, instead of
			-- grinding into the face. A flat face samples the same height on both
			-- sides, so the tie falls through to a tangent slip (+-90) on the side
			-- it leaned toward: without that the body keeps shouldering the wall,
			-- gains a stud per second and the clamp eventually pops it on the roof.
			local ahead = height(c.x + dx * PROBE_AHEAD, c.z + dz * PROBE_AHEAD)
			if ahead - c.groundY > STEP_UP then
				local fdx, fdz = dx, dz
				local lx = fdx * SLIDE_COS - fdz * SLIDE_SIN
				local lz = fdx * SLIDE_SIN + fdz * SLIDE_COS
				local rx = fdx * SLIDE_COS + fdz * SLIDE_SIN
				local rz = -fdx * SLIDE_SIN + fdz * SLIDE_COS
				local leftY = height(c.x + lx * PROBE_AHEAD, c.z + lz * PROBE_AHEAD)
				local rightY = height(c.x + rx * PROBE_AHEAD, c.z + rz * PROBE_AHEAD)
				if leftY <= rightY then
					dx, dz = lx, lz
					if leftY - c.groundY > STEP_UP then
						-- Both +-60 sides are wall (a flat face samples equal heights):
						-- slip along the face at +-90 when that side is actually clear.
						if height(c.x - fdz * PROBE_AHEAD, c.z + fdx * PROBE_AHEAD) - c.groundY <= STEP_UP then
							dx, dz = -fdz, fdx
						end
					end
				else
					dx, dz = rx, rz
					if rightY - c.groundY > STEP_UP then
						if height(c.x + fdz * PROBE_AHEAD, c.z - fdx * PROBE_AHEAD) - c.groundY <= STEP_UP then
							dx, dz = fdz, -fdx
						end
					end
				end
			end

			local nx = math.clamp(c.x + dx * speed * dt, minX, maxX)
			local nz = math.clamp(c.z + dz * speed * dt, minZ, maxZ)

			if mode == "wander" then
				-- Hard leash: idle wander never escapes IdleRadius of the spawn
				-- point, however the wall slide above bent the path.
				local hx = nx - c.spawnX
				local hz = nz - c.spawnZ
				local hd2 = hx * hx + hz * hz
				if hd2 > idleR * idleR then
					local k = idleR / math.sqrt(hd2)
					nx = c.spawnX + hx * k
					nz = c.spawnZ + hz * k
				end
			end

			-- Ground clamp every frame: nobody sinks, nobody falls -- and nobody
			-- mounts a wall either. If the ground at the target is a step up, the
			-- body would be climbing a face, so hold its XZ where it was.
			local groundY = height(nx, nz)
			if groundY - c.groundY > STEP_UP then
				nx = c.x
				nz = c.z
				groundY = c.groundY
			end
			local ny = groundY + HALF_HEIGHT

			local moveX = nx - c.x
			local moveZ = nz - c.z
			local moved = moveX * moveX + moveZ * moveZ > 1e-8
			if moved then
				local len = math.sqrt(moveX * moveX + moveZ * moveZ)
				c.dirX = moveX / len
				c.dirZ = moveZ / len
			end

			c.x = nx
			c.z = nz
			c.groundY = groundY

			if moved or ny ~= c.placedY then
				-- Yaw only: both points share ny, so lookAt cannot pitch or roll.
				c.model:PivotTo(CFrame.lookAt(Vector3.new(nx, ny, nz), Vector3.new(nx + c.dirX, ny, nz + c.dirZ)))
				c.placedY = ny
			end
		end
	end
end

function Civilians.spawnOne(at: Vector3?): Model
	local spot: Spot
	if at ~= nil then
		-- at is a place, not a height: X/Z are taken and the ground comes from
		-- heightAt, so a pod position or a raycast hit both work as input.
		spot = { x = at.X, z = at.Z, y = HEIGHT_AT(at.X, at.Z) }
	else
		spot = randomSpot(Config.Civilians.IdleRadius)
	end
	return add(spot)
end

-- The module's public faces. Built once, after spawnOne exists, so neither side
-- has to forward-declare the other.
local API: Api = {
	list = function(): { Model }
		local out: { Model } = {}
		for i = 1, #MODELS do
			out[i] = MODELS[i]
		end
		return out
	end,
	spawnOne = Civilians.spawnOne,
}

function Civilians.start(
	heightAt: HeightAt,
	getPod: GetPod,
	bounds: Bounds,
	getLight: (() -> { apex: Vector3, dir: Vector3 }?)?
): Api
	HEIGHT_AT = heightAt
	GET_POD = getPod
	BOUNDS = bounds
	if getLight ~= nil then
		GET_LIGHT = getLight
	end

	if STARTED then
		-- Already running: rebinding is enough, the bodies in the world stay put.
		return API
	end
	STARTED = true
	ELAPSED = 0

	-- Lay the clusters out like a few inhabited blocks: staggered around the middle
	-- of the chunk, so no run is confined to one corner.
	CLUSTERS = {}
	local midX = (BOUNDS.minX + BOUNDS.maxX) * 0.5
	local midZ = (BOUNDS.minZ + BOUNDS.maxZ) * 0.5
	local span = math.min(BOUNDS.maxX - BOUNDS.minX, BOUNDS.maxZ - BOUNDS.minZ) * 0.5
	for i = 1, CLUSTER_COUNT do
		local angle = (i / CLUSTER_COUNT) * math.pi * 2 + RNG:NextNumber(0, 0.6)
		local radius = span * RNG:NextNumber(0.35, 0.7)
		CLUSTERS[i] = { x = midX + math.cos(angle) * radius, z = midZ + math.sin(angle) * radius }
	end

	for _ = 1, Config.Civilians.Count do
		Civilians.spawnOne(nil)
	end

	-- One loop for all of them. The connection lives as long as the signal does;
	-- models that harvest removes simply fail the Parent check in step().
	RunService.Heartbeat:Connect(function(dt: number)
		step(dt)
	end)

	return API
end

-- A new run: wipe the crowd and stand a fresh one up on the current ground. The
-- deps are already rebound by the time Main calls this (start() rebinds first).
function Civilians.reset()
	for i = #CIVS, 1, -1 do
		local c = CIVS[i]
		if c.model.Parent ~= nil then
			c.model:Destroy()
		end
	end
	CIVS = {}
	MODELS = {}
	ELAPSED = 0
	USED_JITTER = {}
	RNG = Random.new(Config.Chunk.Seed + math.floor(os.clock() * 1000) % 997)

	CLUSTERS = {}
	local midX = (BOUNDS.minX + BOUNDS.maxX) * 0.5
	local midZ = (BOUNDS.minZ + BOUNDS.maxZ) * 0.5
	local span = math.min(BOUNDS.maxX - BOUNDS.minX, BOUNDS.maxZ - BOUNDS.minZ) * 0.5
	for i = 1, CLUSTER_COUNT do
		local angle = (i / CLUSTER_COUNT) * math.pi * 2 + RNG:NextNumber(0, 0.6)
		local radius = span * RNG:NextNumber(0.35, 0.7)
		CLUSTERS[i] = { x = midX + math.cos(angle) * radius, z = midZ + math.sin(angle) * radius }
	end

	for _ = 1, Config.Civilians.Count do
		Civilians.spawnOne(nil)
	end
end

return Civilians
