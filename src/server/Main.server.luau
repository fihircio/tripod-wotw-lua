--!strict
-- Server entry point: build the world, then run the one player's walker.
--
-- Two things this file is careful about, both learned the hard way:
--   * Terrain generation takes seconds, so a PlayerAdded connection made after it
--     would miss the player who was already in the server. Attach existing players
--     after connecting, never only the event.
--   * A failure here must be visible on the pilot's screen, not only in Output,
--     because the client cannot see server errors at all. Anything that throws is
--     published to ReplicatedStorage.BootError, which the HUD draws.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local function publishError(message: string)
	warn("[TRIPOD] boot failed: " .. message)
	local existing = ReplicatedStorage:FindFirstChild("BootError")
	if existing then
		existing:Destroy()
	end
	local marker = Instance.new("StringValue")
	marker.Name = "BootError"
	marker.Value = message
	marker.Parent = ReplicatedStorage
end

local function boot()
	local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
	if not Shared then
		error("ReplicatedStorage.Shared never arrived — is the Rojo build stale?")
	end
	local Config = require(Shared:WaitForChild("Config"))
	local Remotes = require(Shared:WaitForChild("Remotes"))

	local Terrain = require(script.Parent.Terrain)
	local Tripod = require(script.Parent.Tripod)
	local Civilians = require(script.Parent.Civilians)
	local Harvest = require(script.Parent.Harvest)

	-- The pilot is the tripod; there is no humanoid avatar to spawn.
	Players.CharacterAutoLoads = false

	local started = os.clock()
	local world = Terrain.generate(Config.Chunk.Seed)
	print(string.format("[TRIPOD] chunk generated in %.2fs", os.clock() - started))

	local civilians = Civilians.start(world.heightAt, function(): Vector3?
		local players = Players:GetPlayers()
		if #players == 0 then
			return nil
		end
		return Tripod.positionOf(players[1])
	end, world.bounds, function()
		local players = Players:GetPlayers()
		if #players == 0 then
			return nil
		end
		return Tripod.lightOf(players[1])
	end)

	Harvest.start(civilians.list)

	local inputEvent = Remotes.get("TripodInput")

	local function attach(player: Player)
		if Tripod.get(player) then
			return
		end
		if player:GetAttribute("Captures") == nil then
			player:SetAttribute("Captures", 0)
		end
		Tripod.spawn(player, world.spawnPoint, world.heightAt, world.bounds)

		inputEvent.OnServerEvent:Connect(function(sender: Player, move: any, turn: any, aim: any)
			if sender ~= player then
				return
			end
			local look = if typeof(aim) == "Vector3" then aim else nil
			Tripod.setInput(player, tonumber(move) or 0, tonumber(turn) or 0, look)
		end)
	end

	Players.PlayerAdded:Connect(attach)
	-- The player who is already here: in Play Solo they join before this line runs.
	for _, player in ipairs(Players:GetPlayers()) do
		attach(player)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		Tripod.despawn(player)
	end)
end

local ok, err = pcall(boot)
if not ok then
	publishError(tostring(err))
end
