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
}

local EDGE_MARGIN = 14
local active: { [Player]: State } = {}
local started = false

-- Terrain answers in 16-stud cells, so a raw lookup makes the hood ride a
-- staircase: a visible jolt every cell boundary on a slope. Blend the four
-- surrounding cell heights instead. The legs still raycast the real voxels, so
-- this only smooths the body, never the feet.
local CELL = Config.Chunk.Cell
local HALF_CHUNK = Config.Chunk.Size * 0.5

local function smoothHeight(heightAt: HeightFn, x: number, z: number): number
	local gx = (x + HALF_CHUNK) / CELL - 0.5
	local gz = (z + HALF_CHUNK) / CELL - 0.5
	local i0 = math.floor(gx)
	local j0 = math.floor(gz)
	local fx = gx - i0
	local fz = gz - j0

	local function at(i: number, j: number): number
		return heightAt(-HALF_CHUNK + (i + 0.5) * CELL, -HALF_CHUNK + (j + 0.5) * CELL)
	end

	local h00 = at(i0, j0)
	local h10 = at(i0 + 1, j0)
	local h01 = at(i0, j0 + 1)
	local h11 = at(i0 + 1, j0 + 1)
	local near = h00 + (h10 - h00) * fx
	local far = h01 + (h11 - h01) * fx
	return near + (far - near) * fz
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

function Tripod.setInput(player: Player, move: number, turn: number)
	local state = active[player]
	if not state then
		return
	end
	state.move = math.clamp(move, -1, 1)
	state.turn = math.clamp(turn, -1, 1)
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
		local nextX = state.hood.Position.X + fwd.X * state.speed * dt
		local nextZ = state.hood.Position.Z + fwd.Z * state.speed * dt
		local x, z = clampToBounds(state, nextX, nextZ)
		if x ~= nextX or z ~= nextZ then
			state.speed *= 0.5
		end

		local y = smoothHeight(state.heightAt, x, z) + Config.Legs.HipHeight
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
