--!strict
-- Server entry point: build the world, then run the one player's walker.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local Terrain = require(script.Parent.Terrain)
local Tripod = require(script.Parent.Tripod)
local Civilians = require(script.Parent.Civilians)
local Harvest = require(script.Parent.Harvest)

-- The pilot is the tripod; there is no humanoid avatar to spawn.
Players.CharacterAutoLoads = false

local world = Terrain.generate(Config.Chunk.Seed)

local civilians = Civilians.start(world.heightAt, function(): Vector3?
	local players = Players:GetPlayers()
	if #players == 0 then
		return nil
	end
	return Tripod.positionOf(players[1])
end, world.bounds)

Harvest.start(civilians.list)

local inputEvent = Remotes.get("TripodInput")

Players.PlayerAdded:Connect(function(player: Player)
	player:SetAttribute("Captures", 0)
	Tripod.spawn(player, world.spawnPoint, world.heightAt, world.bounds)

	inputEvent.OnServerEvent:Connect(function(sender: Player, move: any, turn: any)
		if sender ~= player then
			return
		end
		Tripod.setInput(player, tonumber(move) or 0, tonumber(turn) or 0)
	end)
end)

Players.PlayerRemoving:Connect(function(player: Player)
	Tripod.despawn(player)
end)
