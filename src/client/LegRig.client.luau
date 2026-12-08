--!strict
-- Local visual rig for the walker: carapace, eye, tentacles, three jointed legs.
-- Runs the gait solver and two-bone IK every frame against the replicated anchor,
-- so the walk lives at frame rate while the server keeps the position honest.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Gait = require(Shared:WaitForChild("Gait"))
local IK = require(Shared:WaitForChild("IK"))
local Arrival = require(Shared:WaitForChild("Arrival"))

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

local hull = Color3.fromRGB(44, 42, 40)
local plating = Color3.fromRGB(58, 52, 46)
local flesh = Color3.fromRGB(34, 30, 28)

local hoodSize = Vector3.new(Config.Pod.HoodSize[1], Config.Pod.HoodSize[2], Config.Pod.HoodSize[3])
local halfY = hoodSize.Y * 0.5

local chassis = makePart("Chassis", hoodSize, hull, Enum.Material.Metal, rig)
local carapace = makePart("Carapace", Vector3.new(hoodSize.X * 0.92, 2.2, hoodSize.Z * 0.9), plating, Enum.Material.DiamondPlate, rig)
local dome = makePart("Dome", Vector3.new(hoodSize.X * 0.55, 3, hoodSize.Z * 0.42), plating, Enum.Material.Metal, rig)
-- The eye: the one bright thing on the machine, so the player can read which way
-- it is looking and where the beam comes from.
local eye = makePart("Eye", Vector3.new(3.4, 3.4, 1.2), Color3.fromRGB(255, 96, 52), Enum.Material.Neon, rig)
local emitter = makePart("Emitter", Vector3.new(5, 5, 5), Color3.fromRGB(120, 34, 24), Enum.Material.Neon, rig)
emitter.Shape = Enum.PartType.Cylinder

-- Searchlight: the machine's lamp, aimed by the pilot's camera. At night this is
-- how the town is read and how a player finds anyone to harvest.
local lamp = makePart("Searchlight", Vector3.new(1, 1, 1), Color3.fromRGB(255, 240, 210), Enum.Material.SmoothPlastic, rig)
lamp.Transparency = 1
local spot = Instance.new("SpotLight")
spot.Angle = 62
spot.Range = 150
spot.Brightness = 4
spot.Color = Color3.fromRGB(255, 234, 200)
spot.Shadows = true
spot.Face = Enum.NormalId.Front
spot.Parent = lamp

local tentacles: { Part } = {}
for i = 1, 3 do
	tentacles[i] = makePart("Tentacle" .. i, Vector3.new(1.2, 11, 1.2), flesh, Enum.Material.Slate, rig)
end

type LegParts = { femur: Part, tibia: Part, foot: Part, knee: Part, wasDown: boolean }
local legParts: { LegParts } = {}
for i = 1, 3 do
	legParts[i] = {
		femur = makePart("Femur" .. i, Vector3.new(1.6, 1.6, legCfg.Femur), hull, Enum.Material.Metal, rig),
		tibia = makePart("Tibia" .. i, Vector3.new(1.25, 1.25, legCfg.Tibia), Color3.fromRGB(38, 35, 34), Enum.Material.Metal, rig),
		foot = makePart("Foot" .. i, Vector3.new(legCfg.FootSize, 1.4, legCfg.FootSize * 1.35), Color3.fromRGB(28, 26, 25), Enum.Material.Slate, rig),
		knee = makePart("Knee" .. i, Vector3.new(2.4, 2.4, 2.4), plating, Enum.Material.Metal, rig),
		wasDown = true,
	}
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.FilterDescendantsInstances = { rig, hood }

local function groundAt(x: number, z: number, fromY: number): number
	local result = Workspace:Raycast(Vector3.new(x, fromY + 40, z), Vector3.new(0, -400, 0), rayParams)
	if result then
		return result.Position.Y
	end
	return fromY - legCfg.HipHeight
end

local function surfaceNormal(at: Vector3): Vector3
	local result = Workspace:Raycast(at + Vector3.new(0, 24, 0), Vector3.new(0, -90, 0), rayParams)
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
	local puff = makePart("Puff", Vector3.new(4, 0.5, 4), Color3.fromRGB(120, 105, 92), Enum.Material.Sand, dust)
	puff.CFrame = CFrame.new(at + Vector3.new(0, 0.5, 0))
	puff.Transparency = 0.5
	local goal = { Size = Vector3.new(13, 0.2, 13), Transparency = 1 }
	TweenService:Create(puff, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal):Play()
	Debris:AddItem(puff, 0.85)
end

-- Sound is wired but silent until someone uploads the WAVs in assets/audio and
-- fills in Config.Audio. A Roblox Sound cannot play anything that is not an
-- uploaded asset, so the flag is the switch, not a guess.
local footfallSound: Sound? = nil
do
	local audio = Config.Audio
	if audio.Enabled and audio.Footfall ~= 0 then
		local holder = Instance.new("Part")
		holder.Name = "FootfallSpeaker"
		holder.Anchored = true
		holder.CanCollide = false
		holder.CanQuery = false
		holder.Transparency = 1
		holder.Size = Vector3.new(1, 1, 1)
		holder.Parent = rig

		local sound = Instance.new("Sound")
		sound.SoundId = "rbxassetid://" .. tostring(audio.Footfall)
		sound.Volume = audio.FootfallVolume
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.RollOffMaxDistance = 260
		sound.Parent = holder
		footfallSound = sound
	end
end

local function playFootfall(at: Vector3)
	if footfallSound == nil then
		return
	end
	local holder = footfallSound.Parent
	if holder and holder:IsA("BasePart") then
		holder.CFrame = CFrame.new(at + Vector3.new(0, 2, 0))
	end
	footfallSound.TimePosition = 0
	footfallSound:Play()
end

local gait = Gait.new(legCfg, Vector3.new)
local lastPos = hood.Position
local upSmooth = Vector3.new(0, 1, 0)
local bobPhase = 0
local arrivalT = 0
local deathT = 0
local player = Players.LocalPlayer

-- The folded pose both cinematics interpolate through: legs drawn up against the
-- body. Reach 1 is a planted leg; reach 0 is this.
local function foldedFoot(i: number, centre: Vector3, fwd: Vector3, right: Vector3): Vector3
	local rad = math.rad(legCfg.RestAnglesDeg[i])
	local rest = fwd * (math.cos(rad) * legCfg.HipRadius) + right * (math.sin(rad) * legCfg.HipRadius)
	return centre + rest * 0.25 + Vector3.new(0, -2.4, 0)
end

RunService.RenderStepped:Connect(function(dt: number)
	local pos = hood.Position

	-- New ground: feet from the old chunk would stretch a leg across the map, and
	-- both cinematics restart with the world.
	if (pos - lastPos).Magnitude > 60 then
		gait = Gait.new(legCfg, Vector3.new)
		lastPos = pos
		arrivalT = 0
		deathT = 0
	end

	local velocity = (pos - lastPos) / math.max(dt, 1e-3)
	lastPos = pos

	local fwd = hood.CFrame.LookVector
	local right = Vector3.new(-fwd.Z, 0, fwd.X)

	local arriving = player:GetAttribute("Arriving") == true
	local downed = player:GetAttribute("Downed") == true
	arrivalT = if arriving then arrivalT + dt else 0
	deathT = if downed then deathT + dt else 0

	local arrival: any = if arriving then Arrival.frame(arrivalT, Config.Arrival) else nil
	local falling = arrival ~= nil and arrival.phase == "fall"
	local collapse: any = if downed then Arrival.collapse(deathT, Config.Death) else nil

	-- The gait only runs when the machine is on its feet: during the fall it would
	-- seed feet 190 studs up in the air, and a dead machine must not keep walking.
	if not falling and not downed then
		gait = Gait.step(gait, dt, {
			origin = pos,
			forward = fwd,
			velocity = velocity,
			groundAt = function(x: number, z: number): number
				return groundAt(x, z, pos.Y)
			end,
		})
	end

	-- Lean into the slope, but lag it: a heavy machine does not snap its head.
	local normal = surfaceNormal(pos)
	upSmooth = upSmooth:Lerp(normal, math.clamp(dt * 4, 0, 1))

	bobPhase += dt * (2.2 + math.abs(velocity.Magnitude) * 0.18)
	local bob = if downed or falling then 0 else math.sin(bobPhase) * 0.45

	local lift = 0
	if arrival then
		lift = arrival.bodyLift
	elseif collapse then
		lift = collapse.sink
	end

	local bodyPos = pos + Vector3.new(0, bob + lift, 0)
	local chassisCF = CFrame.lookAt(bodyPos, bodyPos + fwd, upSmooth)

	-- Impact shudder through the whole frame.
	if arrival and arrival.shake > 0 then
		local s = arrival.shake * 0.4
		chassisCF = chassisCF * CFrame.Angles((math.random() - 0.5) * s, 0, (math.random() - 0.5) * s)
	end
	if collapse then
		chassisCF = chassisCF * CFrame.Angles(collapse.tilt, 0, collapse.tilt * 0.45)
	end

	chassis.CFrame = chassisCF
	carapace.CFrame = chassisCF * CFrame.new(0, halfY + 0.6, -hoodSize.Z * 0.04) * CFrame.Angles(math.rad(-6), 0, 0)
	dome.CFrame = chassisCF * CFrame.new(0, halfY + 2.6, -hoodSize.Z * 0.1)
	eye.CFrame = chassisCF * CFrame.new(0, 1.2, -hoodSize.Z * 0.5 - 0.2)

	-- The eye is the last thing to go.
	if collapse then
		eye.Transparency = (1 - collapse.light) * 0.85
		emitter.Transparency = (1 - collapse.light) * 0.85
		spot.Enabled = collapse.light > 0.05 and not falling
	else
		eye.Transparency = 0
		emitter.Transparency = 0
		spot.Enabled = not falling
	end

	-- Aim the lamp along the camera's look, but cast from the eye.
	local camera = Workspace.CurrentCamera
	local look = if camera then camera.CFrame.LookVector else fwd
	local eyePos = eye.Position
	lamp.CFrame = CFrame.lookAt(eyePos, eyePos + look)
	emitter.CFrame = chassisCF * CFrame.new(0, -halfY - 1.6, -hoodSize.Z * 0.28) * CFrame.Angles(0, 0, math.rad(90))
	for i, tentacle in ipairs(tentacles) do
		local side = (i - 2) * 3.2
		tentacle.CFrame = chassisCF
			* CFrame.new(side, -halfY - 4.6, -hoodSize.Z * 0.34)
			* CFrame.Angles(math.rad(14), 0, math.rad(side * 1.5))
	end

	for i, parts in ipairs(legParts) do
		local rad = math.rad(legCfg.RestAnglesDeg[i])
		local rest = fwd * (math.cos(rad) * legCfg.HipRadius) + right * (math.sin(rad) * legCfg.HipRadius)
		local hip = bodyPos + rest

		local gaitFoot = gait.feet[i]
		local planted = gaitFoot ~= nil and gaitFoot.planted
		local target = if gaitFoot then gaitFoot.pos else foldedFoot(i, bodyPos, fwd, right)

		if falling then
			target = foldedFoot(i, bodyPos, fwd, right)
			planted = false
		elseif arrival and arrival.reach < 1 then
			target = foldedFoot(i, bodyPos, fwd, right):Lerp(target, arrival.reach)
			planted = arrival.reach > 0.97
		elseif collapse then
			target = target:Lerp(foldedFoot(i, bodyPos, fwd, right), 1 - collapse.reach)
			planted = false
		end

		local pole = rest.Unit
		local knee, reachable = IK.solve(hip, target, pole, legCfg.Femur, legCfg.Tibia)

		placeSegment(parts.femur, hip, knee, 1.6)
		placeSegment(parts.tibia, knee, target, 1.25)
		parts.knee.CFrame = CFrame.new(knee, target)
		parts.foot.CFrame = CFrame.new(target + Vector3.new(0, 0.7, 0))
		parts.foot.Transparency = if reachable then 0 else 0.35

		if planted and not parts.wasDown and arrival == nil then
			footfallDust(target)
			playFootfall(target)
		end
		parts.wasDown = planted
	end
end)
