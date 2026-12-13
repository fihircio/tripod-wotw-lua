--!strict
-- Pilot: keyboard into the server, chase camera, harvester beam on the mouse.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Arrival = require(Shared:WaitForChild("Arrival"))

local player = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local tripod = Workspace:WaitForChild("Tripod", 30)
if not tripod then
	error("no Tripod in workspace")
end
local hood = tripod:WaitForChild("Hood", 15) :: BasePart

local inputEvent = Remotes.get("TripodInput")
local harvestEvent = Remotes.get("Harvest")

local SfxPlayer = require(script.Parent.SfxPlayer)
local SoundService = game:GetService("SoundService")

local beamHum = SfxPlayer.make("beam")
if beamHum ~= nil then
	beamHum.Looped = true
	beamHum.Parent = SoundService
end
local horn = SfxPlayer.make("horn")
if horn ~= nil then
	horn.Parent = SoundService
end

-- Awakening and dying: the two moments the machine is not itself. Both are one-shots
-- and both have a bundled fallback, so they are audible before anything is uploaded.
local lastArriving = player:GetAttribute("Arriving") == true
if lastArriving then
	-- The attribute was set before this script started; the first awakening still
	-- has to be heard.
	task.delay(0.25, function()
		SfxPlayer.play("awaken", SoundService)
	end)
end
player:GetAttributeChangedSignal("Arriving"):Connect(function()
	local now = player:GetAttribute("Arriving") == true
	if now and not lastArriving then
		SfxPlayer.play("awaken", SoundService)
	end
	lastArriving = now
end)

local lastDowned = false
player:GetAttributeChangedSignal("Downed"):Connect(function()
	local now = player:GetAttribute("Downed") == true
	if now and not lastDowned then
		SfxPlayer.play("crash", SoundService)
	end
	lastDowned = now
end)

local lastWave = 0
player:GetAttributeChangedSignal("Wave"):Connect(function()
	local wave = player:GetAttribute("Wave")
	if type(wave) == "number" and wave > lastWave then
		lastWave = wave
		if horn then
			horn:Play()
		end
	end
end)

camera.CameraType = Enum.CameraType.Scriptable
UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter

local yawOffset = 0
local pitch = 0.30
local firing = false
local arrivalT = 0
local shake = 0

-- The landing is felt, not just seen: the server tells every client when the
-- machine hits, and the camera pays for it.
Remotes.get("Impact").OnClientEvent:Connect(function(_at: Vector3)
	shake = 1
	SfxPlayer.play("impact", SoundService)
end)

UserInputService.InputChanged:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseMovement then
		yawOffset -= input.Delta.X * 0.004
		pitch = math.clamp(pitch + input.Delta.Y * 0.003, 0.05, 1.05)
	end
end)

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		firing = true
	elseif input.KeyCode == Enum.KeyCode.L then
		-- Look at the sky, not the fog: cycles clear / dawn / overcast / dusk.
		Remotes.get("Weather"):FireServer()
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		firing = false
	end
end)

local function podYaw(): number
	local look = hood.CFrame.LookVector
	return math.atan2(-look.X, -look.Z)
end

local function aimPoint(): Vector3
	local origin = camera.CFrame.Position
	local direction = camera.CFrame.LookVector
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { Workspace:FindFirstChild("TripodRig") }
	local result = Workspace:Raycast(origin, direction * 400, params)
	if result then
		return result.Position
	end
	return origin + direction * Config.Beam.Range
end

local function updateCamera(dt: number)
	local pos = hood.Position
	local target = pos + Vector3.new(0, 6, 0)
	local yaw = podYaw() + yawOffset
	local back = Vector3.new(math.sin(yaw), 0, math.cos(yaw))
	local distance = 62
	local camPos = target + back * (distance * math.cos(pitch)) + Vector3.new(0, distance * math.sin(pitch), 0)

	-- Arrival: the camera stands back and looks up at the thing coming down, then
	-- hands over to the chase rig as the legs unfold.
	local arriving = player:GetAttribute("Arriving") == true
	arrivalT = if arriving then arrivalT + dt else 0
	if arriving then
		local frame = Arrival.frame(arrivalT, Config.Arrival)
		local blend = if frame.phase == "fall" then 0 else frame.reach
		local cinematic = pos + back * 96 + Vector3.new(0, 6, 0)
		camPos = cinematic:Lerp(camPos, blend)
		shake = math.max(shake, frame.shake)
	end

	shake = math.max(0, shake - dt * 1.7)
	if shake > 0 then
		local magnitude = shake * 0.9
		camPos += Vector3.new(
			(math.random() - 0.5) * magnitude,
			(math.random() - 0.5) * magnitude,
			(math.random() - 0.5) * magnitude
		)
	end

	camera.CFrame = camera.CFrame:Lerp(CFrame.lookAt(camPos, target + Vector3.new(0, 3, 0)), math.clamp(dt * 8, 0, 1))
end

-- Input to the server at 20 Hz; the walker integrates on its own clock.
task.spawn(function()
	while true do
		local move = 0
		local turn = 0
		if UserInputService:IsKeyDown(Enum.KeyCode.W) then
			move += 1
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.S) then
			move -= 1
		end
		-- Sign convention, learned the hard way: CFrame.Angles(0, +yaw, 0) swings the
		-- forward vector (-Z) toward -X, which is LEFT. So turn = +1 is a left turn.
		if UserInputService:IsKeyDown(Enum.KeyCode.A) then
			turn += 1
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.D) then
			turn -= 1
		end
		inputEvent:FireServer(move, turn, camera.CFrame.LookVector)
		task.wait(1 / 20)
	end
end)

-- Beam: a live cone while the button is down, a harvest request at FireHz.
local beamFolder = Instance.new("Folder")
beamFolder.Name = "TripodBeam"
beamFolder.Parent = Workspace

local beam = Instance.new("Part")
beam.Name = "Beam"
beam.Anchored = true
beam.CanCollide = false
beam.CanQuery = false
beam.CanTouch = false
beam.Material = Enum.Material.Neon
beam.Color = Color3.fromRGB(255, 96, 48)
beam.Transparency = 0.62
beam.Size = Vector3.new(1.6, 1.6, 4)
beam.Parent = beamFolder

local beamLight = Instance.new("PointLight")
beamLight.Brightness = 4
beamLight.Range = 48
beamLight.Color = Color3.fromRGB(255, 110, 60)
beamLight.Enabled = false
beamLight.Parent = beam

task.spawn(function()
	local interval = 1 / Config.Beam.FireHz
	while true do
		if firing then
			local point = aimPoint()
			harvestEvent:FireServer(point)

			local from = hood.Position + Vector3.new(0, -6, 0)
			local delta = point - from
			local length = delta.Magnitude
			if length > 1 then
				beam.Size = Vector3.new(2.2, 2.2, length)
				beam.CFrame = CFrame.lookAt(from + delta * 0.5, point)
				beam.Transparency = 0.58
			end
			beamLight.Enabled = true
			if beamHum and not beamHum.IsPlaying then
				beamHum:Play()
			end
		else
			beam.Transparency = 1
			beamLight.Enabled = false
			if beamHum and beamHum.IsPlaying then
				beamHum:Stop()
			end
		end
		task.wait(interval)
	end
end)

RunService.RenderStepped:Connect(updateCamera)
