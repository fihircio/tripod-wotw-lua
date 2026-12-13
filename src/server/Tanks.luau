--!strict
-- Tanks: the ground half of the vehicle pressure. Two hulls roll at the walker,
-- stop in a band, and shell it.
--
-- Everything that touches the world lives here. Every decision that could be a
-- rule is in VehicleRules (approach / inRange) or AimRules (shouldFire), both of
-- which are already covered by headless specs; this module adds no new rule.
--
-- What makes a tank honest:
--   * It only shoots at what it can see: the muzzle-to-hood ray is re-checked every
--     frame, so a building is real cover, not decoration.
--   * The telegraph is real: losing sight while the charge runs cancels the shell
--     and still spends the reload, which is what makes breaking sight worthwhile.
--   * A downed pilot is never shot at.
--   * A destroyed tank stops thinking. VehicleKit.damageNear kills it from the beam;
--     the wreck lingers for a few seconds, so Parent alone is not a death test and
--     the health attribute is checked too.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AimRules = require(ReplicatedStorage.Shared.AimRules)
local Config = require(ReplicatedStorage.Shared.Config)
local VehicleRules = require(ReplicatedStorage.Shared.VehicleRules)

local Tripod = require(script.Parent.Tripod)
local VehicleKit = require(script.Parent.VehicleKit)

export type Bounds = { minX: number, maxX: number, minZ: number, maxZ: number }

export type Deps = {
	getPod: () -> Vector3?,
	getPlayer: () -> Player?,
	heightAt: (number, number) -> number,
	bounds: Bounds,
}

export type Api = { reset: () -> (), list: () -> { Model } }

type Tank = {
	model: Model,
	barrel: BasePart,
	glow: BasePart,
	light: PointLight,
	tracer: BasePart,
	x: number,
	z: number,
	lastShotAt: number,
	charging: boolean,
	chargeAt: number,
}

-- ---------------------------------------------------------------------------
-- Shape. Numbers of this module's own, since Config.Tank carries behaviour only:
-- a hull box, a turret box, a barrel and two treads. HULL_RISE is the hull centre
-- above the ground, so every offset below is measured from the hull, which is also
-- the model pivot PivotTo moves.
-- ---------------------------------------------------------------------------
local HULL_SIZE = Vector3.new(9, 3.2, 12)
local HULL_RISE = 3.2
local TREAD_SIZE = Vector3.new(2.2, 2.6, 12.6)
local TREAD_X = HULL_SIZE.X * 0.5 + TREAD_SIZE.X * 0.5 - 0.5
local TREAD_Y = -HULL_RISE + TREAD_SIZE.Y * 0.5
local TURRET_SIZE = Vector3.new(5.6, 1.8, 6.2)
local TURRET_Y = HULL_SIZE.Y * 0.5 + TURRET_SIZE.Y * 0.5
local TURRET_Z = -0.9
local TURRET_OFFSET = CFrame.new(0, TURRET_Y, TURRET_Z)

-- The barrel's rear sits at the turret's front face, but BARREL_INSET runs it back
-- into the turret so a raised barrel does not show a gap at the joint.
local TURRET_FRONT = Vector3.new(0, TURRET_Y, TURRET_Z - TURRET_SIZE.Z * 0.5)
local BARREL_LENGTH = 7
local BARREL_THICKNESS = 1.2
local BARREL_INSET = 0.6
-- A cylinder's long axis is its local X, and lookAt points local -Z down the sight
-- line: a quarter turn about Y lays the cylinder along that line.
local BARREL_ROTATION = CFrame.Angles(0, math.pi * 0.5, 0)

local HULL_COLOUR = Color3.fromRGB(62, 66, 44)
local TURRET_COLOUR = Color3.fromRGB(72, 76, 50)
local BARREL_COLOUR = Color3.fromRGB(50, 53, 38)
local TREAD_COLOUR = Color3.fromRGB(34, 36, 30)
local GLOW_COLOUR = Color3.fromRGB(255, 186, 72)
local SHELL_COLOUR = Color3.fromRGB(255, 196, 96)

-- ---------------------------------------------------------------------------
-- Behaviour numbers Config does not carry. The spec's spawn floor is 180 studs.
-- ---------------------------------------------------------------------------
local SPAWN_MIN = 180 -- studs from the pod at spawn
local SPAWN_SPACING = 40 -- studs between hulls
local SPAWN_TRIES = 96
local MARGIN = 10 -- keep movement off the chunk edge
local MAX_STEP = 0.1 -- a frame longer than this is clamped, as Tripod does

-- ---------------------------------------------------------------------------
-- Module state. One chunk, one pair; start() binds the world, reset() rebuilds on
-- the next one. Same shape as Survivors on purpose: Main drives both the same way.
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

local TANKS: { Tank } = {}
local FOLDER: Folder? = nil
local FX: Folder? = nil
local RNG = Random.new(Config.Chunk.Seed + 5)
local STARTED = false
local EXCLUDE: { Instance } = {}

local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude

local Tanks = {}

local function tanksFolder(): Folder
	local existing = FOLDER
	if existing ~= nil and existing.Parent ~= nil then
		return existing
	end
	local found = workspace:FindFirstChild("Tanks")
	if found ~= nil and found:IsA("Folder") then
		FOLDER = found
	else
		local folder = Instance.new("Folder")
		folder.Name = "Tanks"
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
	local found = tanksFolder():FindFirstChild("FX")
	if found ~= nil and found:IsA("Folder") then
		FX = found
	else
		local folder = Instance.new("Folder")
		folder.Name = "FX"
		folder.Parent = tanksFolder()
		FX = folder
	end
	return FX :: Folder
end

-- Things a sight ray must ignore: the tanks themselves (their parts are already
-- CanQuery=false, this is belt and braces), the walker and the pilot's character.
-- Terrain, buildings and rubble all block, which is the point.
local function refreshExclusions()
	local out: { Instance } = {}
	local folder = FOLDER
	if folder ~= nil and folder.Parent ~= nil then
		out[#out + 1] = folder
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

-- lookAt is degenerate when the direction is (nearly) straight up or down. A hood
-- directly overhead is possible, so pick a different up vector there.
local function aimCframe(from: Vector3, to: Vector3): CFrame
	local delta = to - from
	local len = delta.Magnitude
	if len < 1e-3 then
		return CFrame.new(from)
	end
	local up = if math.abs(delta.Y) > len * 0.999 then Vector3.new(0, 0, 1) else Vector3.new(0, 1, 0)
	return CFrame.lookAt(from, to, up)
end

-- Unit ground direction from a point to the pod; +X when there is nobody to face.
local function podDirection(x: number, z: number): (number, number)
	local pod = GET_POD()
	if pod == nil then
		return 1, 0
	end
	local ax = pod.X - x
	local az = pod.Z - z
	local len = math.sqrt(ax * ax + az * az)
	if len < 1e-3 then
		return 1, 0
	end
	return ax / len, az / len
end

-- Barrel pose from the turret front down a sight line, plus the muzzle point. The
-- cylinder is centred half its length past the rear, so the muzzle is one full
-- length from the rear cap -- not from the part's centre.
local function barrelPose(front: Vector3, aimTo: Vector3, fallbackX: number, fallbackZ: number): (CFrame, Vector3)
	local delta = aimTo - front
	local dir = if delta.Magnitude > 1e-3 then delta.Unit else Vector3.new(fallbackX, 0, fallbackZ)
	local rear = front - dir * BARREL_INSET
	local centre = rear + dir * (BARREL_LENGTH * 0.5)
	local cframe = aimCframe(centre, rear + dir * BARREL_LENGTH) * BARREL_ROTATION
	return cframe, rear + dir * BARREL_LENGTH
end

local function hasSight(from: Vector3, to: Vector3): boolean
	sightParams.FilterDescendantsInstances = EXCLUDE
	local hit = workspace:Raycast(from, to - from, sightParams)
	return hit == nil
end

local function isDead(tank: Tank): boolean
	if tank.model.Parent == nil then
		return true
	end
	local health = tank.model:GetAttribute("VehicleHealth")
	return type(health) == "number" and health <= 0
end

-- Glow off, tracer off, light off. Cheap enough to call every frame a tank is idle.
local function hideWarning(tank: Tank)
	tank.glow.Transparency = 1
	tank.light.Enabled = false
	tank.tracer.Transparency = 1
end

-- The telegraph: a pulsing glow at the muzzle and a hairline tracer to the pod, so
-- the shot can be read and walked out of. The tracer is a box whose Z is the gap,
-- aimed at the midpoint, which is how Survivors draws its own warning.
local function showWarning(tank: Tank, muzzle: Vector3, hood: Vector3, now: number)
	local pulse = 0.1 + 0.35 * (0.5 + 0.5 * math.sin(now * 22))
	tank.glow.CFrame = CFrame.new(muzzle)
	tank.glow.Transparency = pulse
	tank.light.Enabled = true
	tank.tracer.Transparency = 0.45
	local delta = hood - muzzle
	if delta.Magnitude > 0.5 then
		tank.tracer.Size = Vector3.new(0.14, 0.14, delta.Magnitude)
		tank.tracer.CFrame = aimCframe(muzzle + delta * 0.5, hood)
	end
end

-- Draw at random until both spawn rules hold. When no draw satisfies them the best
-- compromise is used: under-spawning a tank is worse than a slightly crowded one,
-- the same call Survivors makes. With no pod yet (start runs before the pilot
-- arrives) the chunk centre stands in, which is where the walker lands.
local function spawnSpot(): (number, number, number)
	local centreX = (EDGE.minX + EDGE.maxX) * 0.5
	local centreZ = (EDGE.minZ + EDGE.maxZ) * 0.5
	local pod = GET_POD()
	local refX = if pod ~= nil then pod.X else centreX
	local refZ = if pod ~= nil then pod.Z else centreZ

	local bestX, bestZ = centreX, centreZ
	local bestScore = -math.huge

	for _ = 1, SPAWN_TRIES do
		local x = RNG:NextNumber(EDGE.minX, EDGE.maxX)
		local z = RNG:NextNumber(EDGE.minZ, EDGE.maxZ)
		local dx, dz = x - refX, z - refZ
		local podDistance = math.sqrt(dx * dx + dz * dz)

		local nearest = math.huge
		for i = 1, #TANKS do
			local ox = TANKS[i].x - x
			local oz = TANKS[i].z - z
			local gap = math.sqrt(ox * ox + oz * oz)
			if gap < nearest then
				nearest = gap
			end
		end

		if podDistance >= SPAWN_MIN and nearest >= SPAWN_SPACING then
			return x, z, HEIGHT_AT(x, z)
		end

		local score = math.min(podDistance, SPAWN_MIN) + math.min(nearest, SPAWN_SPACING)
		if score > bestScore then
			bestX, bestZ, bestScore = x, z, score
		end
	end

	return bestX, bestZ, HEIGHT_AT(bestX, bestZ)
end

local function buildTank(x: number, z: number, groundY: number): Tank
	local dirX, dirZ = podDirection(x, z)
	local y = groundY + HULL_RISE
	local base = CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(x + dirX, y, z + dirZ))

	local model = Instance.new("Model")
	model.Name = "Tank"

	local hull = VehicleKit.part("Hull", HULL_SIZE, HULL_COLOUR, Enum.Material.Metal, model)
	hull.CFrame = base

	local turret = VehicleKit.part("Turret", TURRET_SIZE, TURRET_COLOUR, Enum.Material.Metal, model)
	turret.CFrame = base * TURRET_OFFSET

	local barrel = VehicleKit.part(
		"Barrel",
		Vector3.new(BARREL_LENGTH, BARREL_THICKNESS, BARREL_THICKNESS),
		BARREL_COLOUR,
		Enum.Material.Metal,
		model
	)
	barrel.Shape = Enum.PartType.Cylinder

	local leftTread = VehicleKit.part("LeftTread", TREAD_SIZE, TREAD_COLOUR, Enum.Material.Metal, model)
	leftTread.CFrame = base * CFrame.new(-TREAD_X, TREAD_Y, 0)
	local rightTread = VehicleKit.part("RightTread", TREAD_SIZE, TREAD_COLOUR, Enum.Material.Metal, model)
	rightTread.CFrame = base * CFrame.new(TREAD_X, TREAD_Y, 0)

	model.PrimaryPart = hull
	model:SetAttribute("Tank", true)
	model:SetAttribute("Speed", Config.Tank.Speed)

	-- FX live outside the model on purpose: PivotTo moves every descendant, so a
	-- glow parented to the barrel would be dragged around instead of sitting still
	-- on the muzzle.
	local glow = VehicleKit.part("MuzzleGlow", Vector3.new(2.6, 2.6, 2.6), GLOW_COLOUR, Enum.Material.Neon, fxFolder())
	glow.Shape = Enum.PartType.Ball
	glow.Transparency = 1

	local light = Instance.new("PointLight")
	light.Color = GLOW_COLOUR
	light.Range = 22
	light.Brightness = 3
	light.Enabled = false
	light.Parent = glow

	local tracer = VehicleKit.part("Tracer", Vector3.new(0.14, 0.14, 1), GLOW_COLOUR, Enum.Material.Neon, fxFolder())
	tracer.Transparency = 1

	-- Pose the barrel for frame zero as well, so the first Heartbeat never snaps it.
	local front = base * TURRET_FRONT
	local cframe = barrelPose(front, front + Vector3.new(dirX, 0, dirZ) * 60, dirX, dirZ)
	barrel.CFrame = cframe

	model.Parent = tanksFolder()
	VehicleKit.register(model, Config.Tank.Health)

	return {
		model = model,
		barrel = barrel,
		glow = glow,
		light = light,
		tracer = tracer,
		x = x,
		z = z,
		lastShotAt = -math.huge,
		charging = false,
		chargeAt = 0,
	}
end

local function stepTank(
	tank: Tank,
	dt: number,
	now: number,
	pod: Vector3?,
	hood: Vector3?,
	player: Player?,
	downed: boolean
)
	-- A killed tank is a wreck: no driving, no aiming, no warning left hanging.
	if isDead(tank) then
		tank.charging = false
		hideWarning(tank)
		return
	end

	-- 1. Where the walker is, on the ground plane. Driving is a ground decision.
	local dirX, dirZ = 1, 0
	local distance = math.huge
	if pod ~= nil then
		local ax = pod.X - tank.x
		local az = pod.Z - tank.z
		distance = math.sqrt(ax * ax + az * az)
		if distance > 1e-3 then
			dirX, dirZ = ax / distance, az / distance
		end
	end

	-- 2. Drive. The band rule is VehicleRules.approach: too far, close in; too close,
	-- back off; inside, hold and shoot. Clamped to the chunk and snapped to ground.
	local mode: VehicleRules.Approach = if pod ~= nil
		then VehicleRules.approach(distance, Config.Tank.HoldMin, Config.Tank.HoldMax)
		else "hold"
	local step = Config.Tank.Speed * dt
	local nx, nz = tank.x, tank.z
	if mode == "advance" then
		nx += dirX * step
		nz += dirZ * step
	elseif mode == "retreat" then
		nx -= dirX * step
		nz -= dirZ * step
	end
	nx = math.clamp(nx, EDGE.minX, EDGE.maxX)
	nz = math.clamp(nz, EDGE.minZ, EDGE.maxZ)

	local y = HEIGHT_AT(nx, nz) + HULL_RISE
	local base = CFrame.lookAt(Vector3.new(nx, y, nz), Vector3.new(nx + dirX, y, nz + dirZ))
	tank.model:PivotTo(base)

	-- 3. Hull yawed at the pod, barrel pitched at it. The barrel is set after
	-- PivotTo, because PivotTo would otherwise drag it back to its modelled pose.
	local front = base * TURRET_FRONT
	local aimTo = if hood ~= nil then hood else front + Vector3.new(dirX, 0, dirZ) * 60
	local cframe, muzzle = barrelPose(front, aimTo, dirX, dirZ)
	tank.barrel.CFrame = cframe
	tank.x, tank.z = nx, nz

	-- 4. Fire. A shot needs a live pilot who is not downed, range on the barrel-to-
	-- hood line, a clear ray at fire time, and a reloaded gun. The charge is a state
	-- machine on top: enter it, hold it while every one of those still holds, then
	-- launch. Breaking any of them cancels the shell and spends the reload anyway.
	local wasCharging = tank.charging
	if hood ~= nil and player ~= nil and not downed then
		local shotDistance = (hood - muzzle).Magnitude
		-- Both halves of "in range" are stated: the plain comparison is the readable
		-- intent, inRange is the tested rule (and carries its own epsilon).
		local inRange = shotDistance <= Config.Tank.Range
			and VehicleRules.inRange(shotDistance, Config.Tank.Range)
		-- No ray below range: a hull a chunk away should not pay for a sight check.
		local sight = inRange and hasSight(muzzle, hood)
		local legal = sight and inRange

		if tank.charging then
			if not legal then
				tank.charging = false
				tank.lastShotAt = now
				hideWarning(tank)
			elseif now - tank.chargeAt >= Config.Tank.Telegraph then
				tank.charging = false
				hideWarning(tank)
				VehicleKit.launch({
					origin = muzzle,
					target = hood,
					speed = Config.Tank.ShellSpeed,
					damage = Config.Tank.Damage,
					player = player,
					colour = SHELL_COLOUR,
				})
				tank.lastShotAt = now
			else
				showWarning(tank, muzzle, hood, now)
			end
		elseif legal
			and AimRules.shouldFire(shotDistance, now - tank.lastShotAt, Config.Tank.Cooldown, sight, Config.Tank.Range)
		then
			tank.charging = true
			tank.chargeAt = now
			showWarning(tank, muzzle, hood, now)
		end
	elseif wasCharging then
		-- No pod, no pilot, or a downed one: the shot is off, the reload is spent.
		tank.charging = false
		tank.lastShotAt = now
		hideWarning(tank)
	end
end

local function step(dt: number)
	if not STARTED then
		return
	end
	dt = math.min(dt, MAX_STEP)
	local now = os.clock()

	local player = GET_PLAYER()
	if player ~= nil and player.Parent == nil then
		player = nil
	end
	local state = if player ~= nil then Tripod.get(player) else nil
	local pod = GET_POD()
	local hood: Vector3? = if state ~= nil then state.hood.Position else pod
	-- Untouchable while the machine is still coming down, and for a grace window
	-- after it lands: Tripod owns that answer, not each attacker.
	local downed = player == nil or not Tripod.engageable(player)

	refreshExclusions()

	for i = 1, #TANKS do
		stepTank(TANKS[i], dt, now, pod, hood, player, downed)
	end
end

local function spawnTank()
	local x, z, groundY = spawnSpot()
	TANKS[#TANKS + 1] = buildTank(x, z, groundY)
end

-- Only hulls that are still fighting. A beam kill unregisters the model at once, but
-- its wreck is debris for a few seconds, so the health attribute decides.
function Tanks.list(): { Model }
	local out: { Model } = {}
	for i = 1, #TANKS do
		local tank = TANKS[i]
		if not isDead(tank) then
			out[#out + 1] = tank.model
		end
	end
	return out
end

-- A new run, new ground: the old pair goes, a fresh pair takes post on the new
-- terrain. VehicleKit.destroy is the only path that unregisters a hull, so a reset
-- breaks the old ones up rather than deleting them out of the registry's sight.
function Tanks.reset()
	for i = #TANKS, 1, -1 do
		local tank = TANKS[i]
		if tank.model.Parent ~= nil then
			VehicleKit.destroy(tank.model)
		end
	end
	TANKS = {}

	local fx = FX
	if fx ~= nil and fx.Parent ~= nil then
		fx:Destroy()
	end
	FX = nil

	refreshEdge()
	if not STARTED then
		return
	end
	for _ = 1, Config.Tank.Count do
		spawnTank()
	end
end

local API: Api = {
	reset = function()
		Tanks.reset()
	end,
	list = function(): { Model }
		return Tanks.list()
	end,
}

function Tanks.start(deps: Deps): Api
	GET_POD = deps.getPod
	GET_PLAYER = deps.getPlayer
	HEIGHT_AT = deps.heightAt
	BOUNDS = deps.bounds
	refreshEdge()

	if STARTED then
		-- Already running: rebinding the getters is enough; the hulls stay put.
		-- Main calls reset() after a reseed to put them on the new ground.
		return API
	end
	STARTED = true

	for _ = 1, Config.Tank.Count do
		spawnTank()
	end

	-- One loop for both hulls, same shape as Survivors and Civilians.
	RunService.Heartbeat:Connect(function(dt: number)
		step(dt)
	end)

	return API
end

return Tanks
