--!strict
-- Pilot HUD: crosshair, harvest counter, hull and shield, and a self-report tape.
--
-- The tape exists because a Roblox client cannot see server errors: without it a
-- failed boot looks exactly like "the world is empty and nothing happens".
local Players = game:GetService("Players")
local LogService = game:GetService("LogService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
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
counter.Size = UDim2.fromOffset(420, 54)
counter.BackgroundTransparency = 1
counter.Font = Enum.Font.GothamBold
counter.TextSize = 30
counter.TextXAlignment = Enum.TextXAlignment.Left
counter.TextColor3 = Color3.fromRGB(232, 210, 190)
counter.Text = "HARVESTED  0"
counter.Parent = gui

local remainingLabel = Instance.new("TextLabel")
remainingLabel.Name = "Remaining"
remainingLabel.Position = UDim2.fromOffset(30, 78)
remainingLabel.Size = UDim2.fromOffset(420, 20)
remainingLabel.BackgroundTransparency = 1
remainingLabel.Font = Enum.Font.Gotham
remainingLabel.TextSize = 15
remainingLabel.TextXAlignment = Enum.TextXAlignment.Left
remainingLabel.TextColor3 = Color3.fromRGB(190, 160, 130)
remainingLabel.Text = ""
remainingLabel.Parent = gui

local subtitle = Instance.new("TextLabel")
subtitle.Position = UDim2.fromOffset(30, 100)
subtitle.Size = UDim2.fromOffset(520, 20)
subtitle.BackgroundTransparency = 1
subtitle.Font = Enum.Font.Gotham
subtitle.TextSize = 13
subtitle.TextXAlignment = Enum.TextXAlignment.Left
subtitle.TextColor3 = Color3.fromRGB(150, 130, 120)
subtitle.Text = "WASD to walk  ·  mouse to look  ·  hold M1 to harvest"
subtitle.Parent = gui

-- ---- hull and shield -------------------------------------------------------
local panel = Instance.new("Frame")
panel.Name = "Vitals"
panel.AnchorPoint = Vector2.new(0.5, 1)
panel.Position = UDim2.new(0.5, 0, 1, -86)
panel.Size = UDim2.fromOffset(280, 34)
panel.BackgroundTransparency = 1
panel.Parent = gui

local function bar(name: string, y: number, height: number, colour: Color3): (Frame, Frame)
	local back = Instance.new("Frame")
	back.Name = name .. "Back"
	back.Position = UDim2.fromOffset(0, y)
	back.Size = UDim2.fromOffset(280, height)
	back.BackgroundColor3 = Color3.fromRGB(18, 16, 16)
	back.BackgroundTransparency = 0.25
	back.BorderSizePixel = 0
	back.Parent = panel

	local fill = Instance.new("Frame")
	fill.Name = name .. "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = colour
	fill.BorderSizePixel = 0
	fill.Parent = back

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(0, 0, 0)
	stroke.Transparency = 0.6
	stroke.Parent = back

	return back, fill
end

local _, shieldFill = bar("Shield", 0, 7, Color3.fromRGB(94, 190, 255))
local _, hullFill = bar("Hull", 11, 11, Color3.fromRGB(214, 74, 58))

-- The end of a run: the machine kneels, the chunk is about to be replaced, and
-- the score is the only thing that survives.
local fallen = Instance.new("Frame")
fallen.Name = "Fallen"
fallen.Size = UDim2.fromScale(1, 1)
fallen.BackgroundColor3 = Color3.fromRGB(6, 4, 4)
fallen.BackgroundTransparency = 0.42
fallen.Visible = false
fallen.ZIndex = 3
fallen.Parent = gui

local downedLabel = Instance.new("TextLabel")
downedLabel.Name = "Downed"
downedLabel.AnchorPoint = Vector2.new(0.5, 0.5)
downedLabel.Position = UDim2.fromScale(0.5, 0.38)
downedLabel.Size = UDim2.fromOffset(760, 60)
downedLabel.BackgroundTransparency = 1
downedLabel.Font = Enum.Font.GothamBlack
downedLabel.TextSize = 44
downedLabel.TextColor3 = Color3.fromRGB(230, 60, 50)
downedLabel.Text = "THE MACHINE HAS FALLEN"
downedLabel.ZIndex = 4
downedLabel.Parent = fallen

local fallenStats = Instance.new("TextLabel")
fallenStats.Name = "FallenStats"
fallenStats.AnchorPoint = Vector2.new(0.5, 0.5)
fallenStats.Position = UDim2.fromScale(0.5, 0.46)
fallenStats.Size = UDim2.fromOffset(760, 56)
fallenStats.BackgroundTransparency = 1
fallenStats.Font = Enum.Font.Gotham
fallenStats.TextSize = 18
fallenStats.TextColor3 = Color3.fromRGB(200, 175, 160)
fallenStats.Text = ""
fallenStats.ZIndex = 4
fallenStats.Parent = fallen

-- ---- self-report tape ------------------------------------------------------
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

local function watchServerMarkers()
	local boot = ReplicatedStorage:FindFirstChild("BootError")
	if boot and boot:IsA("StringValue") then
		push("SERVER BOOT FAILED: " .. boot.Value)
	end
	local subsystem = ReplicatedStorage:FindFirstChild("SubsystemError")
	if subsystem and subsystem:IsA("StringValue") then
		push("SUBSYSTEM: " .. subsystem.Value)
	end
	ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
		if not child:IsA("StringValue") then
			return
		end
		if child.Name == "BootError" then
			push("SERVER BOOT FAILED: " .. child.Value)
		elseif child.Name == "SubsystemError" then
			push("SUBSYSTEM: " .. child.Value)
		end
		child:GetPropertyChangedSignal("Value"):Connect(function()
			push("SUBSYSTEM: " .. child.Value)
		end)
	end)
end
watchServerMarkers()

-- A red flash when the hull takes a hit, so damage is felt without reading a bar.
local hurt = Instance.new("Frame")
hurt.Name = "Hurt"
hurt.Size = UDim2.fromScale(1, 1)
hurt.BackgroundColor3 = Color3.fromRGB(160, 20, 16)
hurt.BackgroundTransparency = 1
hurt.BorderSizePixel = 0
hurt.ZIndex = 2
hurt.Parent = gui

local lastHealth = 100
local function flashDamage(amount: number)
	if amount <= 0 then
		return
	end
	hurt.BackgroundTransparency = 0.72
	TweenService:Create(hurt, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 1,
	}):Play()
end

-- ---- readers ---------------------------------------------------------------
local function numberAttribute(name: string, fallback: number): number
	local value = player:GetAttribute(name)
	return if type(value) == "number" then value else fallback
end

local function setBar(fill: Frame, fraction: number)
	fill.Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1)
end

local function refresh()
	counter.Text = string.format("HARVESTED  %d   ·   WRECKED  %d", numberAttribute("Captures", 0), numberAttribute("Kills", 0))

	local left = player:GetAttribute("Remaining")
	local protected = player:GetAttribute("Protected") == true
	if protected and player:GetAttribute("Arriving") ~= true then
		remainingLabel.Text = "hull sealed — nothing can reach you yet"
	elseif type(left) == "number" then
		remainingLabel.Text = string.format("%d still alive in this block", left)
	else
		remainingLabel.Text = ""
	end

	-- Hull and shield scale to their own maxima, published by the server.
	local hull = numberAttribute("Health", 100)
	local shield = numberAttribute("Shield", 0)
	setBar(hullFill, hull / 100)
	setBar(shieldFill, shield / 120)
	hullFill.BackgroundColor3 = if hull < 30 then Color3.fromRGB(240, 60, 45) else Color3.fromRGB(214, 74, 58)

	local health = numberAttribute("Health", 100)
	flashDamage(lastHealth - health)
	lastHealth = health

	local arriving = player:GetAttribute("Arriving") == true
	reticle.Visible = not arriving
	local sky = player:GetAttribute("Weather")
	subtitle.Text = if arriving
		then "the machine is coming down"
		else string.format(
			"WASD walk  ·  mouse look  ·  M1 harvest  ·  L sky (%s)",
			if type(sky) == "string" then sky else "clear"
		)

	local protected = player:GetAttribute("Protected") == true and player:GetAttribute("Arriving") ~= true
	remainingLabel.TextColor3 = if protected then Color3.fromRGB(122, 220, 180) else Color3.fromRGB(190, 160, 130)

	local downed = player:GetAttribute("Downed") == true
	fallen.Visible = downed
	if downed then
		fallenStats.Text = string.format(
			"harvested %d this run  ·  %d all told  ·  run %d  ·  new ground breaking",
			numberAttribute("Captures", 0),
			numberAttribute("Total", 0),
			numberAttribute("Run", 1)
		)
	end
end

for _, attribute in ipairs({ "Captures", "Kills", "Health", "Shield", "Downed", "Arriving", "Protected", "Remaining", "Total", "Run", "Weather" }) do
	player:GetAttributeChangedSignal(attribute):Connect(refresh)
end
refresh()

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
