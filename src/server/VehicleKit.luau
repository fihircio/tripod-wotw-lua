--!strict
-- VehicleKit: everything tanks and helicopters share — bodies, health, death, and
-- the shells they fire. Two vehicle modules use it, so the rules of "what a
-- vehicle is" live in one place instead of twice.
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Tripod = require(script.Parent.Tripod)

local VehicleKit = {}

local HIT_RADIUS = 9
local FLIGHT_LIFETIME = 5
local MAX_FLIGHTS = 24

export type FireDeps = {
	origin: Vector3,
	target: Vector3,
	speed: number,
	damage: number,
	player: Player,
	colour: Color3?,
}

type Flight = { part: BasePart, damage: number, player: Player, bornAt: number, speed: number }

local live: { [Model]: boolean } = {}
local flights: { Flight } = {}

function VehicleKit.part(name: string, size: Vector3, colour: Color3, material: Enum.Material, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Material = material
	part.Color = colour
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- Model with a PrimaryPart, counted in the registry so the beam can find it.
function VehicleKit.register(model: Model, health: number)
	model:SetAttribute("VehicleHealth", health)
	model:SetAttribute("VehicleMaxHealth", health)
	live[model] = true
end

-- A reseed destroys models directly (no fireballs over fresh ground), which would
-- otherwise leave dead keys behind forever. prune() runs before anything iterates.
local function prune()
	for model in pairs(live) do
		if model.Parent == nil then
			live[model] = nil
		end
	end
end

function VehicleKit.unregister(model: Model)
	live[model] = nil
end

function VehicleKit.list(): { Model }
	prune()
	local out: { Model } = {}
	for model in pairs(live) do
		if model.Parent ~= nil then
			table.insert(out, model)
		end
	end
	return out
end

function VehicleKit.health(model: Model): number
	local value = model:GetAttribute("VehicleHealth")
	return if type(value) == "number" then value else 0
end

-- Returns true when this hit kills it.
function VehicleKit.damage(model: Model, amount: number): boolean
	if live[model] ~= true or model.Parent == nil then
		return false
	end
	local health = VehicleKit.health(model) - amount
	model:SetAttribute("VehicleHealth", math.max(0, health))
	if health <= 0 then
		VehicleKit.destroy(model)
		return true
	end
	return false
end

-- Every registered vehicle within radius of a point. Used by the beam.
-- Returns how many were destroyed, so the caller can score it.
function VehicleKit.damageNear(point: Vector3, radius: number, amount: number): number
	prune()
	local kills = 0
	for model in pairs(live) do
		local root = model.PrimaryPart
		if root ~= nil and model.Parent ~= nil and (root.Position - point).Magnitude <= radius then
			if VehicleKit.damage(model, amount) then
				kills += 1
			end
		end
	end
	return kills
end

-- Death is a moment, not a delete: parts come loose, a fireball blooms, and the
-- wreck is cleared so the chunk does not fill with hulls.
function VehicleKit.destroy(model: Model)
	if live[model] ~= true then
		return
	end
	live[model] = nil

	local centre = if model.PrimaryPart then model.PrimaryPart.Position else Vector3.zero
	for _, child in ipairs(model:GetDescendants()) do
		if child:IsA("BasePart") then
			child.Anchored = false
			child.CanCollide = false
			local away = (child.Position - centre)
			if away.Magnitude < 1e-3 then
				away = Vector3.new(0, 1, 0)
			end
			child.AssemblyLinearVelocity = away.Unit * 30 + Vector3.new(0, 28, 0)
			child.AssemblyAngularVelocity = Vector3.new(
				(math.random() - 0.5) * 8,
				(math.random() - 0.5) * 8,
				(math.random() - 0.5) * 8
			)
		end
	end

	local fireball = VehicleKit.part("Fireball", Vector3.new(6, 6, 6), Color3.fromRGB(255, 150, 60), Enum.Material.Neon, workspace)
	fireball.CFrame = CFrame.new(centre)
	fireball.Shape = Enum.PartType.Ball
	fireball.Transparency = 0.15
	TweenService:Create(fireball, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(26, 26, 26),
		Transparency = 1,
	}):Play()
	Debris:AddItem(fireball, 0.7)

	Debris:AddItem(model, 3)
end

-- A shell that homes gently on the machine. Homing is the honest choice: a
-- ballistic arc at this range would miss a walker that strafes, and the player
-- would learn that vehicles cannot hit them.
function VehicleKit.launch(deps: FireDeps)
	if #flights >= MAX_FLIGHTS then
		return
	end
	local shell = VehicleKit.part(
		"Shell",
		Vector3.new(1.4, 1.4, 3.2),
		deps.colour or Color3.fromRGB(255, 170, 90),
		Enum.Material.Neon,
		workspace
	)
	shell.CFrame = CFrame.lookAt(deps.origin, deps.target)
	table.insert(flights, {
		part = shell,
		damage = deps.damage,
		player = deps.player,
		bornAt = os.clock(),
		speed = math.max(deps.speed, 1),
	})
end

local function stepFlights(dt: number)
	local now = os.clock()
	for i = #flights, 1, -1 do
		local flight = flights[i]
		local shell = flight.part
		local pod = Tripod.positionOf(flight.player)
		local expired = now - flight.bornAt > FLIGHT_LIFETIME
		local gone = shell.Parent == nil

		if gone or expired then
			if not gone then
				shell:Destroy()
			end
			table.remove(flights, i)
		elseif pod ~= nil then
			local aim = pod + Vector3.new(0, 2, 0)
			local delta = aim - shell.Position
			local distance = delta.Magnitude
			if distance <= HIT_RADIUS then
				Tripod.applyDamage(flight.player, flight.damage, shell.Position)
				shell:Destroy()
				table.remove(flights, i)
			else
				local flap = math.min(distance, flight.speed * dt)
				shell.CFrame = CFrame.lookAt(shell.Position + delta.Unit * flap, aim)
			end
		end
	end
end

RunService.Heartbeat:Connect(stepFlights)

return VehicleKit
