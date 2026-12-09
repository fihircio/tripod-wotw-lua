--!strict
-- Harvest: consumes a request from the pilot and decides who goes up. The server
-- is the only place that can mark a civilian caught, and it re-checks range,
-- cone and cooldown itself, so a doctored client gets nothing.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Cone = require(Shared:WaitForChild("Cone"))
local HarvestRules = require(Shared:WaitForChild("HarvestRules"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local Tripod = require(script.Parent.Tripod)
local Destruction = require(script.Parent.Destruction)
local VehicleKit = require(script.Parent.VehicleKit)

local Harvest = {}

local LIFT_STEPS = 5

local function liftIntoHood(model: Model, hoodAt: Vector3)
	local root = model.PrimaryPart
	if not root then
		return
	end
	local from = root.Position
	local offset = hoodAt + Vector3.new(0, -4, 0) - from
	local info = TweenInfo.new(Config.Beam.LiftTime, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			local target = CFrame.new(descendant.Position + offset) * CFrame.Angles(0, 0, math.rad(25))
			TweenService:Create(descendant, info, { CFrame = target }):Play()
		end
	end
	task.delay(Config.Beam.LiftTime + 0.05, function()
		model:Destroy()
	end)
end

function Harvest.start(getCivilians: () -> { Model })
	local event = Remotes.get("Harvest")
	local lastFire: { [Player]: number } = {}

	event.OnServerEvent:Connect(function(player: Player, aimPoint: any)
		if typeof(aimPoint) ~= "Vector3" then
			return
		end

		local podAt = Tripod.positionOf(player)
		if not podAt then
			return
		end

		local now = os.clock()
		local last = lastFire[player]
		if not last then
			last = -math.huge
		end
		if not HarvestRules.canFire(podAt, aimPoint, last, now, Config.Beam) then
			return
		end

		local axis = aimPoint - podAt
		if axis.Magnitude < 1e-3 then
			return
		end

		local taken = 0
		for _, model in ipairs(getCivilians()) do
			if taken >= Config.Beam.MaxPerShot then
				break
			end
			if model.Parent and model:GetAttribute("Caught") ~= true then
				local root = model.PrimaryPart
				if root and Cone.contains(podAt, axis, Config.Beam.HalfAngleDeg, Config.Beam.Range, root.Position) then
					model:SetAttribute("Caught", true)
					liftIntoHood(model, podAt)
					taken += 1
				end
			end
		end

		if taken > 0 then
			lastFire[player] = now
			local previous = player:GetAttribute("Captures")
			player:SetAttribute("Captures", (if type(previous) == "number" then previous else 0) + taken)
		end

		-- Armour under the beam burns. This is what makes a tank a target rather
		-- than a tax: the harvester and the heat ray are the same device.
		local kills = VehicleKit.damageNear(aimPoint, Config.Beam.VehicleRadius, Config.Beam.VehicleDamage)
		if kills > 0 then
			local previous = player:GetAttribute("Kills")
			player:SetAttribute("Kills", (if type(previous) == "number" then previous else 0) + kills)
		end

		-- The same accepted shot also scars the world it lands on: grass turns to
		-- basalt, and a building part held in the beam comes apart. Harvest still
		-- owns who is taken; destruction only reacts to where the beam landed. It
		-- runs last so a world-side failure cannot swallow a capture.
		Destruction.impact(aimPoint, axis.Unit)
	end)
end

return Harvest
