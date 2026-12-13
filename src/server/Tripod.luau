--!strict
-- Server-side tripod: the authoritative anchor. The pilot's client sends move/turn,
-- this integrates them on a fixed step and moves one invisible part. Legs, hood mesh
-- and tilt are drawn on the pilot's client (see client/LegRig), so a client cannot
-- teleport the walker and the harvest service has a position it can trust.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Damage = require(ReplicatedStorage.Shared.Damage)
local Arrival = require(ReplicatedStorage.Shared.Arrival)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local Tripod = {}

type HeightFn = (number, number) -> number

export type Bounds = { minX: number, maxX: number, minZ: number, maxZ: number }

export type State = {
	player: Player,
	model: Model,
	hood: BasePart,
	yaw: number,
	speed: number,
	move: number,
	turn: number,
	heightAt: HeightFn,
	bounds: Bounds,
	groundY: number,
	aim: Vector3,
	health: number,
	shield: number,
	lastHitAt: number,
	rebootAt: number,
	downed: boolean,
	reviveAt: number,
	publishAt: number,
	arrivalElapsed: number?,
	impacted: boolean,
	graceUntil: number,
}

local EDGE_MARGIN = 14
local active: { [Player]: State } = {}
local started = false

-- The walker stands on whatever is under it: terrain, a roof, rubble. A raycast
-- answers that exactly (and agrees with what the legs plant on), with heightAt as
-- the fallback when nothing is hit. Buildings therefore block the machine instead
-- of letting it glide through a wall.
local surfaceParams = RaycastParams.new()
surfaceParams.FilterType = Enum.RaycastFilterType.Exclude

-- Bigger than this and the step is a wall, not a slope. Terrain steps are
-- 4-stud voxels, so 9 clears any hill while a 12+ stud building still blocks.
local MAX_CLIMB = 9

local function surfaceAt(state: State, x: number, z: number): number
	local fallback = state.heightAt(x, z)
	local tripodModel = state.model
	surfaceParams.FilterDescendantsInstances = { tripodModel }
	local result = workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -800, 0), surfaceParams)
	if result then
		return result.Position.Y
	end
	return fallback
end

local function forwardOf(yaw: number): Vector3
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

local function clampToBounds(state: State, x: number, z: number): (number, number)
	local b = state.bounds
	return math.clamp(x, b.minX + EDGE_MARGIN, b.maxX - EDGE_MARGIN), math.clamp(z, b.minZ + EDGE_MARGIN, b.maxZ - EDGE_MARGIN)
end

function Tripod.spawn(player: Player, at: Vector3, heightAt: HeightFn, bounds: Bounds): State
	local size = Config.Pod.HoodSize

	local hood = Instance.new("Part")
	hood.Name = "Hood"
	hood.Size = Vector3.new(size[1], size[2], size[3])
	hood.Anchored = true
	hood.CanCollide = false
	hood.CanQuery = false
	hood.CanTouch = false
	hood.Transparency = 1
	hood.Material = Enum.Material.Metal

	local model = Instance.new("Model")
	model.Name = "Tripod"
	model.PrimaryPart = hood
	hood.Parent = model

	local x, z = clampToBounds({ bounds = bounds } :: any, at.X, at.Z)
	local y = heightAt(x, z) + Config.Legs.HipHeight
	hood.CFrame = CFrame.new(x, y, z)

	local state: State = {
		player = player,
		model = model,
		hood = hood,
		yaw = 0,
		speed = 0,
		move = 0,
		turn = 0,
		heightAt = heightAt,
		bounds = bounds,
		groundY = y - Config.Legs.HipHeight,
		aim = Vector3.new(0, 0, -1),
		health = Config.Health.Max,
		shield = Config.Shield.Max,
		lastHitAt = 0,
		rebootAt = 0,
		downed = false,
		reviveAt = 0,
		publishAt = 0,
		arrivalElapsed = 0,
		impacted = false,
		graceUntil = 0,
	}

	model.Parent = workspace
	player:SetAttribute("Arriving", true)
	active[player] = state

	if not started then
		started = true
		RunService.Heartbeat:Connect(function(dt: number)
			Tripod.update(dt)
		end)
	end

	return state
end

function Tripod.get(player: Player): State?
	return active[player]
end

function Tripod.setInput(player: Player, move: number, turn: number, aim: Vector3?)
	local state = active[player]
	if not state then
		return
	end
	state.move = math.clamp(move, -1, 1)
	state.turn = math.clamp(turn, -1, 1)
	if aim and aim.Magnitude > 1e-3 then
		state.aim = aim.Unit
	end
end

-- Where the lamp is and what it is pointed at, for anything that cares whether a
-- body is standing in the light.
function Tripod.lightOf(player: Player): { apex: Vector3, dir: Vector3 }?
	local state = active[player]
	if not state then
		return nil
	end
	local size = Config.Pod.HoodSize
	local apex = (state.hood.CFrame * CFrame.new(0, 1.2, -size[3] * 0.5)).Position
	return { apex = apex, dir = state.aim }
end

-- A sphere that cuts a bowl of the given radius and depth into the surface. The
-- radius/depth pair is converted into a sphere (r, offset) by similar triangles, or
-- a naive FillBall would dig a shaft tens of studs deep.
local function carveCrater(at: Vector3)
	local cfg = Config.Arrival
	local radius = cfg.CraterRadius
	local depth = math.max(cfg.CraterDepth, 0.5)
	local sphere = (radius * radius + depth * depth) / (2 * depth)
	local offset = sphere - depth
	local centre = Vector3.new(at.X, at.Y - Config.Legs.HipHeight - offset, at.Z)
	workspace.Terrain:FillBall(centre, sphere, Enum.Material.Air)
end

-- Vitals run before movement: shield, then hull, then the fail state. A machine at
-- zero hull is not destroyed, it is down -- no input, legs still holding, back up
-- after DownTime. That is the whole fail loop for this slice.
local function vitals(state: State, now: number, dt: number)
	if state.downed then
		-- Run over. The machine does not stand back up on its own any more: Main
		-- reseeds the chunk and calls Tripod.reset, because death has to cost
		-- something or the waves and the launchers mean nothing.
		if state.reviveAt == 0 then
			state.reviveAt = now + Config.Run.OverDelay
		end
	else
		-- The rule lives in Damage.luau and is proved by tests/Damage.spec.luau.
		local pools = Damage.regen(
			{ health = state.health, shield = state.shield },
			Config,
			dt,
			now - state.lastHitAt,
			now >= state.rebootAt
		)
		state.health = pools.health
		state.shield = pools.shield
		if state.health <= 1e-3 then
			state.downed = true
			state.speed = 0
			state.move = 0
			state.turn = 0
			state.reviveAt = now + Config.Health.DownTime
		end
	end

	if now >= state.publishAt then
		state.publishAt = now + 0.2
		state.player:SetAttribute("Health", math.floor(state.health + 0.5))
		state.player:SetAttribute("Shield", math.floor(state.shield + 0.5))
		state.player:SetAttribute("Downed", state.downed)
		state.player:SetAttribute("Protected", state.arrivalElapsed ~= nil or now < state.graceUntil)
	end
end

function Tripod.update(dt: number)
	dt = math.min(dt, 0.1)
	for _, state in pairs(active) do
		local pod = Config.Pod
		local now = os.clock()

		vitals(state, now, dt)

		-- Arrival: it falls, it hits, it unfolds. No input until the legs are down.
		if state.arrivalElapsed ~= nil then
			state.arrivalElapsed += dt
			local frame = Arrival.frame(state.arrivalElapsed, Config.Arrival)
			local here = state.hood.Position
			local baseY = state.groundY + Config.Legs.HipHeight
			state.hood.CFrame = CFrame.new(here.X, baseY + frame.dropY, here.Z) * CFrame.Angles(0, state.yaw, 0)

			if frame.phase == "impact" and not state.impacted then
				state.impacted = true
				carveCrater(here)
				Remotes.get("Impact"):FireAllClients(here)
			end

			if frame.done then
				state.arrivalElapsed = nil
				state.graceUntil = os.clock() + Config.Arrival.GraceSeconds
				state.player:SetAttribute("Arriving", false)
			end
			continue
		end

		-- A downed machine takes no input at all, but its legs still hold it up.
		local drive = if state.downed then 0 else 1

		state.yaw += state.turn * drive * math.rad(pod.TurnRateDeg) * dt

		local target = state.move * drive * pod.MaxSpeed
		local rate = if math.abs(target) > math.abs(state.speed) then pod.Accel else pod.Decel
		local delta = target - state.speed
		local step = rate * dt
		if math.abs(delta) <= step then
			state.speed = target
		else
			state.speed += if delta > 0 then step else -step
		end

		local fwd = forwardOf(state.yaw)
		local wantX = state.hood.Position.X + fwd.X * state.speed * dt
		local wantZ = state.hood.Position.Z + fwd.Z * state.speed * dt
		local x, z = clampToBounds(state, wantX, wantZ)
		if x ~= wantX or z ~= wantZ then
			state.speed *= 0.5
		end

		local groundTarget = surfaceAt(state, x, z)
		if groundTarget - state.groundY > MAX_CLIMB then
			-- A wall, a building, a crater face: it does not climb, it leans on it.
			x, z = state.hood.Position.X, state.hood.Position.Z
			state.speed *= 0.2
			groundTarget = state.groundY
		end

		state.groundY += (groundTarget - state.groundY) * math.min(1, dt * 8)
		local y = state.groundY + Config.Legs.HipHeight
		state.hood.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, state.yaw, 0)
	end
end

function Tripod.despawn(player: Player)
	local state = active[player]
	if not state then
		return
	end
	active[player] = nil
	state.model:Destroy()
end

-- Can anything hurt, or target, this machine right now? During the arrival it is
-- untouchable, and for a few seconds after it lands it gets to orient. One answer
-- here means the three attackers cannot disagree with each other.
function Tripod.engageable(player: Player): boolean
	local state = active[player]
	if not state or state.downed then
		return false
	end
	if state.arrivalElapsed ~= nil then
		return false
	end
	return os.clock() >= state.graceUntil
end

function Tripod.positionOf(player: Player): Vector3?
	local state = active[player]
	if not state then
		return nil
	end
	return state.hood.Position
end

-- Take a hit: the shield eats Absorb of it until it collapses (then it reboots on a
-- timer), and the rest reaches the hull. Returns (hull damage, went down).
function Tripod.applyDamage(player: Player, amount: number, _from: Vector3?): (number, boolean)
	local state = active[player]
	if not state or amount <= 0 or not Tripod.engageable(player) then
		return 0, false
	end
	local now = os.clock()
	state.lastHitAt = now

	local pools, hull = Damage.apply({ health = state.health, shield = state.shield }, amount, Config)
	state.health = pools.health
	state.shield = pools.shield
	if Damage.collapsed(pools) then
		state.rebootAt = now + Config.Shield.RebootDelay
	end
	return hull, state.health <= 1e-3
end

-- A new run on new ground: same machine, no damage, no momentum, no memory.
function Tripod.reset(player: Player, at: Vector3, heightAt: HeightFn, bounds: Bounds)
	local state = active[player]
	if not state then
		return
	end
	state.heightAt = heightAt
	state.bounds = bounds

	local x, z = clampToBounds(state, at.X, at.Z)
	local y = heightAt(x, z) + Config.Legs.HipHeight
	state.hood.CFrame = CFrame.new(x, y, z)

	state.groundY = y - Config.Legs.HipHeight
	state.yaw = 0
	state.speed = 0
	state.move = 0
	state.turn = 0
	state.downed = false
	state.reviveAt = 0
	state.health = Config.Health.Max
	state.shield = Config.Shield.Max
	state.lastHitAt = 0
	state.rebootAt = 0
	state.publishAt = 0

	state.arrivalElapsed = 0
	state.impacted = false
	state.graceUntil = 0
	state.player:SetAttribute("Arriving", true)
	state.player:SetAttribute("Downed", false)
	state.player:SetAttribute("Health", Config.Health.Max)
	state.player:SetAttribute("Shield", Config.Shield.Max)
end

return Tripod
