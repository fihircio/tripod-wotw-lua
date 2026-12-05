--!strict
-- Pilot HUD: crosshair, harvest counter, and a line naming the machine.
local Players = game:GetService("Players")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "TripodHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = playerGui

local crosshair = Instance.new("Frame")
crosshair.Name = "Crosshair"
crosshair.AnchorPoint = Vector2.new(0.5, 0.5)
crosshair.Position = UDim2.fromScale(0.5, 0.5)
crosshair.Size = UDim2.fromOffset(26, 26)
crosshair.BackgroundTransparency = 1
crosshair.Parent = gui

local reticle = Instance.new("Frame")
reticle.AnchorPoint = Vector2.new(0.5, 0.5)
reticle.Position = UDim2.fromScale(0.5, 0.5)
reticle.Size = UDim2.fromOffset(4, 4)
reticle.BackgroundColor3 = Color3.fromRGB(255, 150, 90)
reticle.BorderSizePixel = 0
reticle.Parent = crosshair

local ring = Instance.new("UIStroke")
ring.Thickness = 1.5
ring.Color = Color3.fromRGB(255, 130, 70)
ring.Transparency = 0.35
ring.Parent = reticle

local counter = Instance.new("TextLabel")
counter.Name = "Captures"
counter.AnchorPoint = Vector2.new(0, 0)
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
subtitle.Size = UDim2.fromOffset(420, 22)
subtitle.BackgroundTransparency = 1
subtitle.Font = Enum.Font.Gotham
subtitle.TextSize = 14
subtitle.TextXAlignment = Enum.TextXAlignment.Left
subtitle.TextColor3 = Color3.fromRGB(150, 130, 120)
subtitle.Text = "WASD to walk  ·  mouse to look  ·  hold M1 to harvest"
subtitle.Parent = gui

local function refresh()
	local caught = player:GetAttribute("Captures")
	if type(caught) ~= "number" then
		caught = 0
	end
	counter.Text = string.format("HARVESTED  %d", caught)
end

player:GetAttributeChangedSignal("Captures"):Connect(refresh)
refresh()
