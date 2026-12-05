--!strict
-- Three-legged gait solver.
--
-- A tripod has no static support polygon: it can never lift a foot without paying
-- for it. The rule this module enforces is that at most ONE foot is ever in the
-- air, so two are always planted and the machine is always standing on a line.
--
-- Pure: no engine calls. The only vector constructor it touches is the one handed
-- to Gait.new, which is Vector3.new inside Roblox and a polyfill under the CLI.
local Gait = {}

export type Params = {
	Femur: number,
	Tibia: number,
	HipRadius: number,
	HipHeight: number,
	RestAnglesDeg: { number },
	StepTrigger: number,
	StepDuration: number,
	StepLift: number,
	LeadTime: number,
}

export type Foot = {
	pos: Vector3,
	planted: boolean,
	swingT: number,
	from: Vector3,
	to: Vector3,
	rest: Vector3,
}

export type Ctx = {
	origin: Vector3,
	forward: Vector3,
	velocity: Vector3,
	groundAt: (x: number, z: number) -> number,
}

export type State = {
	params: Params,
	vec: (number, number, number) -> Vector3,
	feet: { Foot },
	bodyHeight: number,
}

-- How hard the hip chases its target height. High enough to stay glued to the
-- terrain, low enough that a single step does not read as a jolt.
local HEIGHT_SMOOTH = 10
local MAX_DT = 0.1

local function flatUnit(v: Vector3, vec: (number, number, number) -> Vector3): Vector3
	local flat = vec(v.X, 0, v.Z)
	if flat.Magnitude < 1e-4 then
		return flat
	end
	return flat.Unit
end

-- Sits each foot on its rest offset, planted, on whatever the ground says.
local function seedFeet(state: State, ctx: Ctx, fwd: Vector3, right: Vector3)
	local p = state.params
	local vec = state.vec
	state.feet = {}
	for i, angle in ipairs(p.RestAnglesDeg) do
		local rad = math.rad(angle)
		local offset = fwd * (math.cos(rad) * p.HipRadius) + right * (math.sin(rad) * p.HipRadius)
		local x = ctx.origin.X + offset.X
		local z = ctx.origin.Z + offset.Z
		local y = ctx.groundAt(x, z)
		local pos = vec(x, y, z)
		state.feet[i] = { pos = pos, planted = true, swingT = 0, from = pos, to = pos, rest = offset }
	end
	state.bodyHeight = ctx.origin.Y
end

function Gait.new(params: Params, vec: (number, number, number) -> Vector3): State
	assert(#params.RestAnglesDeg == 3, "a tripod has three legs")
	return {
		params = params,
		vec = vec,
		feet = {},
		bodyHeight = 0,
	}
end

-- One frame: project each foot's ideal plant point forward along the velocity,
-- start a swing when a planted foot has been left too far behind, carry swings up
-- and over, then settle the hip on the LOWEST planted foot (never the average --
-- averaging hyperextends the uphill leg on a crater rim).
function Gait.step(state: State, dt: number, ctx: Ctx): State
	dt = math.clamp(dt, 0, MAX_DT)
	local p = state.params
	local vec = state.vec

	local fwd = flatUnit(ctx.forward, vec)
	if fwd.Magnitude < 1e-4 then
		fwd = vec(0, 0, -1)
	end
	-- fwd (0,0,-1) -> right (1,0,0)
	local right = vec(-fwd.Z, 0, fwd.X)

	if #state.feet == 0 then
		seedFeet(state, ctx, fwd, right)
	end

	local swinging = 0
	for _, f in ipairs(state.feet) do
		if not f.planted then
			swinging += 1
		end
	end

	local vel = ctx.velocity
	for i, f in ipairs(state.feet) do
		local rad = math.rad(p.RestAnglesDeg[i])
		local rest = fwd * (math.cos(rad) * p.HipRadius) + right * (math.sin(rad) * p.HipRadius)
		f.rest = rest

		local idealX = ctx.origin.X + rest.X + vel.X * p.LeadTime
		local idealZ = ctx.origin.Z + rest.Z + vel.Z * p.LeadTime

		if f.planted then
			local dx = idealX - f.pos.X
			local dz = idealZ - f.pos.Z
			local planar = math.sqrt(dx * dx + dz * dz)
			if planar > p.StepTrigger and swinging == 0 then
				f.from = f.pos
				f.to = vec(idealX, ctx.groundAt(idealX, idealZ), idealZ)
				f.swingT = 0
				f.planted = false
				swinging += 1
			end
		else
			f.swingT += dt / p.StepDuration
			local t = math.min(f.swingT, 1)
			local base = f.from:Lerp(f.to, t)
			f.pos = vec(base.X, base.Y + math.sin(math.pi * t) * p.StepLift, base.Z)
			if t >= 1 then
				f.planted = true
				f.pos = f.to
			end
		end
	end

	local lowest = math.huge
	for _, f in ipairs(state.feet) do
		if f.planted and f.pos.Y < lowest then
			lowest = f.pos.Y
		end
	end
	if lowest == math.huge then
		lowest = state.bodyHeight - p.HipHeight
	end

	local target = lowest + p.HipHeight
	state.bodyHeight += (target - state.bodyHeight) * math.min(1, dt * HEIGHT_SMOOTH)
	return state
end

return Gait
