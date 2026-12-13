--!strict
-- The shield, made visible.
--
-- A hull bar that empties without anything appearing is a spreadsheet, not a
-- machine. This draws the field: a dome that sits over the walker while the shield
-- holds, flashes where damage lands, and blooms out when it collapses. During the
-- spawn grace it is what makes "nothing can reach you yet" literal.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local player = Players.LocalPlayer
local visual = Config.Shield.Visual

local tripod = Workspace:WaitForChild("Tripod", 30)
if not tripod then
	error("no Tripod in workspace")
end
local hood = tripod:WaitForChild("Hood", 15) :: BasePart

local dome = Instance.new("Part")
dome.Name = "ShieldDome"
dome.Shape = Enum.PartType.Ball
dome.Size = Vector3.new(visual.Radius * 2, visual.Radius * 2, visual.Radius * 2)
dome.Anchored = true
dome.CanCollide = false
dome.CanQuery = false
dome.CanTouch = false
dome.Material = Enum.Material.ForceField
dome.Color = Color3.fromRGB(120, 210, 255)
dome.Transparency = visual.Opacity
dome.CastShadow = false
dome.Parent = Workspace

local flash = 0
local lastShield = Config.Shield.Max
local collapse = 0

player:GetAttributeChangedSignal("Shield"):Connect(function()
	local now = player:GetAttribute("Shield")
	if type(now) == "number" then
		if now < lastShield - 0.5 then
			-- Damage landed: light up the whole shell, not the point of impact. A
			-- per-impact ripple needs a hit position, and the client is never given
			-- one; a full-shell flash is honest about what it knows.
			flash = 1
		end
		if now <= 0.5 and lastShield > 0.5 then
			collapse = 1
		end
		lastShield = now
	end
end)

RunService.RenderStepped:Connect(function(dt: number)
	local pos = hood.Position
	local shield = player:GetAttribute("Shield")
	if type(shield) ~= "number" then
		shield = 0
	end
	local protected = player:GetAttribute("Protected") == true
	local downed = player:GetAttribute("Downed") == true
	local arriving = player:GetAttribute("Arriving") == true

	flash = math.max(0, flash - dt * 3)
	collapse = math.max(0, collapse - dt * 1.6)

	local fraction = math.clamp(shield / Config.Shield.Max, 0, 1)
	local visible = (fraction > 0 or protected) and not downed
	if arriving then
		-- While it is falling there is no field yet: the machine is not awake.
		visible = false
	end

	dome.Transparency = if visible
		then math.clamp(visual.Opacity - flash * visual.Flash - collapse * 0.5, 0.05, 1)
		else 1
	dome.CFrame = CFrame.new(pos) * CFrame.Angles(0, os.clock() * 0.25, 0)

	-- Protected spawn keeps the shell fully bright and slightly larger, so it reads
	-- as different from a shield that is merely holding.
	local radius = visual.Radius * (if protected then 1.06 else 0.86 + 0.14 * fraction)
	local pulse = 1 + math.sin(os.clock() * visual.PulseHz * math.pi * 2) * (if protected then 0.02 else 0.01)
	local size = radius * 2 * pulse * (1 + collapse * 0.35)
	dome.Size = Vector3.new(size, size, size)
	dome.Color = if protected
		then Color3.fromRGB(140, 255, 210)
		else Color3.fromRGB(120, 210, 255)
end)
