--!strict
-- Waves: keeps the hunt fed.
--
-- One Heartbeat loop watches the crowd currently in the world. While anybody is
-- free it does nothing but reset the next block's timer. When the last one is
-- taken it starts the delay; when the delay expires it plants the next cluster --
-- clear of the pod and of the block that just died -- and asks Civilians to build
-- the bodies.
--
-- The module owns no civilians: list/spawnOne are injected by Civilians.start, so
-- body construction (and the "Caught" attribute) stays in one place. It owns no
-- clock either: the Heartbeat loop accumulates dt and hands it to WaveRules, so
-- the schedule itself stays pure and headless-testable.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local WaveRules = require(Shared:WaitForChild("WaveRules"))

export type Bounds = { minX: number, maxX: number, minZ: number, maxZ: number }

export type Deps = {
	civilians: {
		list: () -> { Model },
		spawnOne: (Vector3?) -> Model,
	},
	heightAt: (number, number) -> number,
	bounds: Bounds,
	getPod: () -> Vector3?,
}

export type Api = {
	remaining: () -> number,
	wave: () -> number,
}

-- ---------------------------------------------------------------------------
-- Placement constants. Config owns the pod clearance (Waves.Radius); the 120
-- between consecutive blocks is the task spacing and has no Config field, and
-- Waves has no cluster-spread field either, so the spread is derived from the
-- chunk cell instead of invented freely. Both gaps are reported in the handoff.
-- ---------------------------------------------------------------------------
local MIN_FROM_PREVIOUS = 120 -- studs, centre to centre

local SPAWN_ATTEMPTS = 64
local GRID_STEP = Config.Chunk.Cell -- fallback scan step
local MARGIN = Config.Chunk.Cell * 0.5 -- keep centres and bodies off the edge
local SPREAD = Config.Chunk.Cell * 2 -- cluster radius around the centre
-- Same "is this water / a crater floor" test Civilians uses when it scatters the
-- opening crowd: a centre half an amplitude below its ring is a hole.
local PIT_DROP = Config.Chunk.Amplitude * 0.5
local RING = Config.Chunk.Cell * 0.5

type State = {
	wave: number,
	emptyFor: number, -- seconds since the last free civilian vanished
	lastCentre: Vector3?, -- centre of the last cluster this module spawned
	crowdCentre: Vector3?, -- centroid of the crowd currently being hunted
	rng: Random,
	started: boolean,
}

local STATE: State = {
	wave = 1,
	emptyFor = 0,
	lastCentre = nil,
	crowdCentre = nil,
	rng = Random.new(Config.Chunk.Seed),
	started = false,
}

local DEPS: Deps? = nil

local Waves = {}

local function limits(bounds: Bounds): (number, number, number, number)
	local minX = bounds.minX + MARGIN
	local maxX = bounds.maxX - MARGIN
	local minZ = bounds.minZ + MARGIN
	local maxZ = bounds.maxZ - MARGIN
	-- Degenerate bounds (narrower than two margins): fall back to the raw box so a
	-- tiny test map still yields a spot.
	if maxX < minX then
		minX, maxX = bounds.minX, bounds.maxX
	end
	if maxZ < minZ then
		minZ, maxZ = bounds.minZ, bounds.maxZ
	end
	return minX, maxX, minZ, maxZ
end

-- Horizontal (XZ) clearance. The pod floats well above the ground, so including
-- Y would make every candidate trivially "far enough" and drop people under the
-- hood; the player's footprint is what has to be clear.
local function clearance(x: number, z: number, pod: Vector3, previous: Vector3?): (number, number)
	local dx = x - pod.X
	local dz = z - pod.Z
	local fromPod = dx * dx + dz * dz
	local fromPrevious = math.huge
	if previous ~= nil then
		local px = x - previous.X
		local pz = z - previous.Z
		fromPrevious = px * px + pz * pz
	end
	return fromPod, fromPrevious
end

local function acceptable(x: number, z: number, pod: Vector3, previous: Vector3?, bounds: Bounds): boolean
	local minX, maxX, minZ, maxZ = limits(bounds)
	if x < minX or x > maxX or z < minZ or z > maxZ then
		return false
	end
	local fromPod, fromPrevious = clearance(x, z, pod, previous)
	local radius = Config.Waves.Radius
	return fromPod >= radius * radius and fromPrevious >= MIN_FROM_PREVIOUS * MIN_FROM_PREVIOUS
end

local function isPit(x: number, z: number, y: number, heightAt: (number, number) -> number): boolean
	local ring = heightAt(x + RING, z)
		+ heightAt(x - RING, z)
		+ heightAt(x, z + RING)
		+ heightAt(x, z - RING)
	return y < ring * 0.25 - PIT_DROP
end

local function randomCentre(deps: Deps, pod: Vector3, previous: Vector3?, avoidPits: boolean): Vector3?
	local minX, maxX, minZ, maxZ = limits(deps.bounds)
	for _ = 1, SPAWN_ATTEMPTS do
		local x = STATE.rng:NextNumber(minX, maxX)
		local z = STATE.rng:NextNumber(minZ, maxZ)
		if acceptable(x, z, pod, previous, deps.bounds) then
			local y = deps.heightAt(x, z)
			if not avoidPits or not isPit(x, z, y, deps.heightAt) then
				return Vector3.new(x, y, z)
			end
		end
	end
	return nil
end

-- Deterministic last resort: walk the box and keep the point that is farthest
-- from the tighter of its two constraints. Dry ground wins when there is any, so
-- the fallback still avoids dropping a wave into the river.
local function gridCentre(deps: Deps, pod: Vector3, previous: Vector3?): Vector3?
	local minX, maxX, minZ, maxZ = limits(deps.bounds)
	local bestDry: Vector3? = nil
	local bestDryScore = -1
	local bestAny: Vector3? = nil
	local bestAnyScore = -1
	local x = minX
	while x <= maxX + 1e-6 do
		local z = minZ
		while z <= maxZ + 1e-6 do
			if acceptable(x, z, pod, previous, deps.bounds) then
				local fromPod, fromPrevious = clearance(x, z, pod, previous)
				local score = math.min(fromPod, fromPrevious)
				local y = deps.heightAt(x, z)
				if score > bestAnyScore then
					bestAny = Vector3.new(x, y, z)
					bestAnyScore = score
				end
				if score > bestDryScore and not isPit(x, z, y, deps.heightAt) then
					bestDry = Vector3.new(x, y, z)
					bestDryScore = score
				end
			end
			z += GRID_STEP
		end
		x += GRID_STEP
	end
	return if bestDry ~= nil then bestDry else bestAny
end

local function pickCentre(deps: Deps, pod: Vector3, previous: Vector3?): Vector3?
	return randomCentre(deps, pod, previous, true)
		or randomCentre(deps, pod, previous, false)
		or gridCentre(deps, pod, previous)
end

local function spawnAround(deps: Deps, centre: Vector3, count: number)
	local minX, maxX, minZ, maxZ = limits(deps.bounds)
	for _ = 1, count do
		local angle = STATE.rng:NextNumber(0, math.pi * 2)
		-- sqrt keeps the disc evenly covered instead of bunching at the centre.
		local radius = SPREAD * math.sqrt(STATE.rng:NextNumber())
		local x = math.clamp(centre.X + math.cos(angle) * radius, minX, maxX)
		local z = math.clamp(centre.Z + math.sin(angle) * radius, minZ, maxZ)
		-- spawnOne takes a place (X/Z) and samples its own Y; we pass the real
		-- ground height anyway, so any implementation that trusts Y still works.
		deps.civilians.spawnOne(Vector3.new(x, deps.heightAt(x, z), z))
	end
end

-- Live count of uncatchable-or-not bodies, plus their centroid while any exist.
-- Harvest hides a taken body by setting "Caught" before it tweens it away, so the
-- attribute check is what makes a body stop counting the instant it is grabbed.
local function survey(): (number, Vector3?)
	local deps = DEPS
	if deps == nil then
		return 0, nil
	end
	local list = deps.civilians.list()
	local count = 0
	local sumX, sumZ, positioned = 0, 0, 0
	for i = 1, #list do
		local model = list[i]
		if model.Parent ~= nil and model:GetAttribute("Caught") ~= true then
			count += 1
			local root = model.PrimaryPart
			if root ~= nil then
				sumX += root.Position.X
				sumZ += root.Position.Z
				positioned += 1
			end
		end
	end
	if positioned == 0 then
		return count, nil
	end
	return count, Vector3.new(sumX / positioned, 0, sumZ / positioned)
end

local function step(dt: number)
	local deps = DEPS
	if deps == nil or not STATE.started then
		return
	end

	local count, centroid = survey()
	if count > 0 then
		-- Remember where the living crowd is; if it is wiped out this becomes the
		-- "previous centre" the first arrival has to stay 120 studs away from.
		if centroid ~= nil then
			STATE.crowdCentre = centroid
		end
		STATE.emptyFor = 0
		return
	end

	STATE.emptyFor += dt
	-- count is 0, so this is only the delay / end-of-run decision.
	if WaveRules.evaluate(STATE.wave, count, STATE.emptyFor, Config.Waves) ~= "spawn" then
		return
	end

	-- Without a pilot there is no reference for "far enough from the pod". Hold
	-- the wave (the timer keeps running) rather than dropping people on spawn.
	local pod = deps.getPod()
	if pod == nil then
		return
	end

	local previous = STATE.lastCentre or STATE.crowdCentre
	local chosen = pickCentre(deps, pod, previous)
	if chosen == nil then
		return
	end

	STATE.wave += 1
	STATE.lastCentre = chosen
	STATE.crowdCentre = nil
	spawnAround(deps, chosen, WaveRules.spawnCount(STATE.wave, Config.Waves))
	-- The next survey sees the new bodies and resets this anyway; zeroing now
	-- makes the state unambiguous if the spawn is immediately harvested.
	STATE.emptyFor = 0
end

local API: Api = {
	remaining = function(): number
		local count = survey()
		return count
	end,
	wave = function(): number
		return STATE.wave
	end,
}

-- start() binds the body source and the pod, then starts the one loop. A second
-- call rebinds the dependencies (the world can be rebuilt) but keeps the run's
-- progress and does not add a second Heartbeat connection.
function Waves.start(deps: Deps): Api
	DEPS = deps
	if STATE.started then
		return API
	end
	STATE.started = true
	STATE.wave = 1
	STATE.emptyFor = 0
	STATE.lastCentre = nil
	STATE.crowdCentre = nil
	RunService.Heartbeat:Connect(function(dt: number)
		step(dt)
	end)
	return API
end

-- A new run starts at wave 1 on new ground: forget the old block and its crowd.
function Waves.reset()
	STATE.wave = 1
	STATE.emptyFor = 0
	STATE.lastCentre = nil
	STATE.crowdCentre = nil
end

return Waves
