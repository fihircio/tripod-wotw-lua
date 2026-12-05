--!strict
-- Server-side tripod: the authoritative anchor. The pilot's client sends move/turn,
-- this integrates them on a fixed step and moves one invisible part. Legs, hood mesh
-- and tilt are drawn on the pilot's client (see client/LegRig), so a client cannot
-- teleport the walker and the harvest service has a position it can trust.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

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
	}

	model.Parent = workspace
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

function Tripod.update(dt: number)
	dt = math.min(dt, 0.1)
	for _, state in pairs(active) do
		local pod = Config.Pod

		state.yaw += state.turn * math.rad(pod.TurnRateDeg) * dt

		local target = state.move * pod.MaxSpeed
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

		local target = surfaceAt(state, x, z)
		if target - state.groundY > MAX_CLIMB then
			-- A wall, a building, a crater face: it does not climb, it leans on it.
			x, z = state.hood.Position.X, state.hood.Position.Z
			state.speed *= 0.2
			target = state.groundY
		end

		state.groundY += (target - state.groundY) * math.min(1, dt * 8)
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

function Tripod.positionOf(player: Player): Vector3?
	local state = active[player]
	if not state then
		return nil
	end
	return state.hood.Position
end

return Tripod