--!strict
-- Pilot HUD: crosshair, harvest counter, and a self-report tape.
--
-- The tape exists because a Roblox client cannot see server errors: without it a
-- failed boot looks exactly like "the world is empty and nothing happens".
local Players = game:GetService("Players")
local LogService = game:GetService("LogService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "TripodHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = playerGui

local reticle = Instance.new("Frame")
reticle.AnchorPoint = Vector2.new(0.5, 0.5)
reticle.Position = UDim2.fromScale(0.5, 0.5)
reticle.Size = UDim2.fromOffset(4, 4)
reticle.BackgroundColor3 = Color3.fromRGB(255, 150, 90)
reticle.BorderSizePixel = 0
reticle.Parent = gui

local ring = Instance.new("UIStroke")
ring.Thickness = 1.5
ring.Color = Color3.fromRGB(255, 130, 70)
ring.Transparency = 0.35
ring.Parent = reticle

local counter = Instance.new("TextLabel")
counter.Name = "Captures"
counter.Position = UDim2.fromOffset(28, 24)
counter.Size = UDim2.fromOffset(360, 54)
counter.BackgroundTransparency = 1
counter.Font = Enum.Font.GothamBold
counter.TextSize = 30
counter.TextXAlignment = Enum.TextXAlignment.Left
counter.TextColor3 = Color3.fromRGB(232, 210, 190)
counter.Text = "HARVESTED  0"
counter.Parent = gui

local subtitle = Instance.new("TextLabel")
subtitle.Position = UDim2.fromOffset(30, 78)
subtitle.Size = UDim2.fromOffset(460, 22)
subtitle.BackgroundTransparency = 1
subtitle.Font = Enum.Font.Gotham
subtitle.TextSize = 14
subtitle.TextXAlignment = Enum.TextXAlignment.Left
subtitle.TextColor3 = Color3.fromRGB(150, 130, 120)
subtitle.Text = "WASD to walk  ·  mouse to look  ·  hold M1 to harvest"
subtitle.Parent = gui

local tape = Instance.new("TextLabel")
tape.Name = "Tape"
tape.AnchorPoint = Vector2.new(0, 1)
tape.Position = UDim2.new(0, 24, 1, -64)
tape.Size = UDim2.fromOffset(900, 92)
tape.BackgroundTransparency = 1
tape.Font = Enum.Font.Code
tape.TextSize = 15
tape.TextXAlignment = Enum.TextXAlignment.Left
tape.TextYAlignment = Enum.TextYAlignment.Bottom
tape.TextWrapped = true
tape.TextColor3 = Color3.fromRGB(255, 120, 100)
tape.Text = ""
tape.Parent = gui

local status = Instance.new("TextLabel")
status.Name = "Status"
status.AnchorPoint = Vector2.new(0, 1)
status.Position = UDim2.new(0, 24, 1, -30)
status.Size = UDim2.fromOffset(900, 24)
status.BackgroundTransparency = 1
status.Font = Enum.Font.Code
status.TextSize = 15
status.TextXAlignment = Enum.TextXAlignment.Left
status.TextColor3 = Color3.fromRGB(140, 150, 160)
status.Text = ""
status.Parent = gui

local log = {}

local function push(line: string)
	table.insert(log, line)
	while #log > 4 do
		table.remove(log, 1)
	end
	tape.Text = table.concat(log, "\n")
end

LogService.MessageOut:Connect(function(message: string, kind: Enum.MessageType)
	if kind == Enum.MessageType.MessageError then
		push("! " .. message)
	elseif kind == Enum.MessageType.MessageWarning then
		push("~ " .. message)
	end
end)

local function watchBootError()
	local found = ReplicatedStorage:FindFirstChild("BootError")
	if found and found:IsA("StringValue") then
		push("SERVER BOOT FAILED: " .. found.Value)
	end
	ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
		if child.Name == "BootError" and child:IsA("StringValue") then
			push("SERVER BOOT FAILED: " .. child.Value)
		end
	end)
end
watchBootError()

local function refreshCounter()
	local caught = player:GetAttribute("Captures")
	if type(caught) ~= "number" then
		caught = 0
	end
	counter.Text = string.format("HARVESTED  %d", caught)
end
player:GetAttributeChangedSignal("Captures"):Connect(refreshCounter)
refreshCounter()

-- One line that answers "is there a world, a walker, and anyone to harvest?"
task.spawn(function()
	while true do
		local tripod = Workspace:FindFirstChild("Tripod")
		local civs = Workspace:FindFirstChild("Civilians")
		local town = Workspace:FindFirstChild("Town")
		local count = if civs then #civs:GetChildren() else 0

		local probe = Workspace:Raycast(Vector3.new(0, 400, 0), Vector3.new(0, -800, 0))
		local ground = if probe then string.format("ground y=%.1f", probe.Position.Y) else "NO GROUND"

		status.Text = string.format(
			"pod %s · civilians %d · town %s · %s",
			if tripod then "up" else "MISSING",
			count,
			if town then string.format("%d parts", #town:GetChildren()) else "MISSING",
			ground
		)
		task.wait(1)
	end
end)
