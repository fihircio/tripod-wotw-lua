--!strict
-- Local visual rig for the walker: chassis, three legs, emitter. Runs the gait
-- solver and two-bone IK every frame against the replicated anchor, so the walk
-- lives at frame rate while the server keeps the position honest.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Gait = require(Shared:WaitForChild("Gait"))
local IK = require(Shared:WaitForChild("IK"))

local legCfg = Config.Legs

local tripod = Workspace:WaitForChild("Tripod", 30)
if not tripod then
	error("no Tripod in workspace: is the server running?")
end
local hood = tripod:WaitForChild("Hood", 15) :: BasePart
if not hood then
	error("Tripod has no Hood")
end

local rig = Instance.new("Folder")
rig.Name = "TripodRig"
rig.Parent = Workspace

local dust = Instance.new("Folder")
dust.Name = "Dust"
dust.Parent = Workspace

local function makePart(name: string, size: Vector3, colour: Color3, material: Enum.Material, parent: Instance): Part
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

local hoodSize = Vector3.new(Config.Pod.HoodSize[1], Config.Pod.HoodSize[2], Config.Pod.HoodSize[3])
local chassis = makePart("Chassis", hoodSize, Color3.fromRGB(52, 46, 43), Enum.Material.Metal, rig)
local dome = makePart("Dome", Vector3.new(hoodSize.X * 0.62, 2.4, hoodSize.Z * 0.5), Color3.fromRGB(66, 58, 54), Enum.Material.DiamondPlate, rig)
local emitter = makePart("Emitter", Vector3.new(3.2, 3.2, 3.2), Color3.fromRGB(120, 40, 28), Enum.Material.Neon, rig)
emitter.Shape = Enum.PartType.Cylinder
emitter.CFrame = CFrame.new(0, 0, 0)

type LegParts = { femur: Part, tibia: Part, foot: Part, wasDown: boolean }
local legParts: { LegParts } = {}
for i = 1, 3 do
	legParts[i] = {
		femur = makePart("Femur" .. i, Vector3.new(1, 1, legCfg.Femur), Color3.fromRGB(48, 44, 42), Enum.Material.Metal, rig),
		tibia = makePart("Tibia" .. i, Vector3.new(0.7, 0.7, legCfg.Tibia), Color3.fromRGB(40, 37, 36), Enum.Material.Metal, rig),
		foot = makePart("Foot" .. i, Vector3.new(legCfg.FootSize, 1.1, legCfg.FootSize * 1.3), Color3.fromRGB(30, 28, 27), Enum.Material.Slate, rig),
		wasDown = true,
	}
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.FilterDescendantsInstances = { rig, hood }

local function groundAt(x: number, z: number, fromY: number): number
	local origin = Vector3.new(x, fromY + 40, z)
	local result = Workspace:Raycast(origin, Vector3.new(0, -400, 0), rayParams)
	if result then
		return result.Position.Y
	end
	return fromY - legCfg.HipHeight
end

local function surfaceNormal(at: Vector3): Vector3
	local result = Workspace:Raycast(at + Vector3.new(0, 20, 0), Vector3.new(0, -80, 0), rayParams)
	if result then
		return result.Normal
	end
	return Vector3.new(0, 1, 0)
end

local function placeSegment(part: Part, from: Vector3, to: Vector3, thickness: number)
	local delta = to - from
	local length = delta.Magnitude
	if length < 1e-3 then
		return
	end
	part.Size = Vector3.new(thickness, thickness, length)
	part.CFrame = CFrame.lookAt(from + delta * 0.5, to)
end

local function footfallDust(at: Vector3)
	local puff = makePart("Puff", Vector3.new(3, 0.4, 3), Color3.fromRGB(120, 105, 92), Enum.Material.Sand, dust)
	puff.CFrame = CFrame.new(at + Vector3.new(0, 0.4, 0))
	puff.Transparency = 0.55
	local goal = { Size = Vector3.new(9, 0.2, 9), Transparency = 1 }
	local tween = TweenService:Create(puff, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
	tween:Play()
	Debris:AddItem(puff, 0.7)
end

local gait = Gait.new(legCfg, Vector3.new)
local lastPos = hood.Position
local upSmooth = Vector3.new(0, 1, 0)

RunService.RenderStepped:Connect(function(dt: number)
	local pos = hood.Position
	local velocity = (pos - lastPos) / math.max(dt, 1e-3)
	lastPos = pos

	local fwd = hood.CFrame.LookVector
	gait = Gait.step(gait, dt, {
		origin = pos,
		forward = fwd,
		velocity = velocity,
		groundAt = function(x: number, z: number): number
			return groundAt(x, z, pos.Y)
		end,
	})

	-- Lean the hood into the slope it is standing on, but lag it: a heavy machine
	-- does not snap its head around.
	local normal = surfaceNormal(pos)
	upSmooth = upSmooth:Lerp(normal, math.clamp(dt * 4, 0, 1))
	local chassisCF = CFrame.lookAt(pos, pos + fwd, upSmooth)
	chassis.CFrame = chassisCF
	dome.CFrame = chassisCF * CFrame.new(0, hoodSize.Y * 0.5 + 0.9, -hoodSize.Z * 0.12)
	emitter.CFrame = chassisCF * CFrame.new(0, -hoodSize.Y * 0.5 - 1.2, -hoodSize.Z * 0.3) * CFrame.Angles(0, 0, math.rad(90))

	for i, parts in ipairs(legParts) do
		local foot = gait.feet[i]
		if foot then
			local rest = foot.rest
			local hip = pos + rest
			local pole = rest.Unit
			local knee, reachable = IK.solve(hip, foot.pos, pole, legCfg.Femur, legCfg.Tibia)

			placeSegment(parts.femur, hip, knee, 1.05)
			placeSegment(parts.tibia, knee, foot.pos, 0.85)
			parts.foot.CFrame = CFrame.new(foot.pos + Vector3.new(0, 0.55, 0))
			parts.foot.Transparency = if reachable then 0 else 0.35

			if foot.planted and not parts.wasDown then
				footfallDust(foot.pos)
			end
			parts.wasDown = foot.planted
		end
	end
end)