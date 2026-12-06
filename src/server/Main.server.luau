--!strict
-- Server entry point: build the world, then run the one player's walker.
--
-- Three things this file is careful about, all learned the hard way:
--   * Terrain generation takes seconds, so a PlayerAdded connection made after it
--     would miss the player who was already in the server. Attach existing players
--     after connecting, never only the event.
--   * A failure here must be visible on the pilot's screen, not only in Output,
--     because the client cannot see server errors at all.
--   * Every optional subsystem is isolated: one broken module must not take the
--     world down with it, and its failure must name itself on the tape.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local function publish(name: string, message: string)
	warn("[TRIPOD] " .. name .. ": " .. message)
	local marker = ReplicatedStorage:FindFirstChild(name)
	if marker and marker:IsA("StringValue") then
		marker.Value = marker.Value .. "\n" .. message
		return
	end
	local created = Instance.new("StringValue")
	created.Name = name
	created.Value = message
	created.Parent = ReplicatedStorage
end

-- Runs a subsystem and reports its failure without stopping the rest.
local function optional(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		publish("SubsystemError", name .. ": " .. tostring(err))
	end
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

	local function getPlayer(): Player?
		local players = Players:GetPlayers()
		if #players == 0 then
			return nil
		end
		return players[1]
	end

	local function getPod(): Vector3?
		local player = getPlayer()
		if not player then
			return nil
		end
		return Tripod.positionOf(player)
	end

	local function getLight(): { apex: Vector3, dir: Vector3 }?
		local player = getPlayer()
		if not player then
			return nil
		end
		return Tripod.lightOf(player)
	end

	local civilians = Civilians.start(world.heightAt, getPod, world.bounds, getLight)
	Harvest.start(civilians.list)

	-- Phase 2.3: a cleared block is followed by a bigger crowd elsewhere.
	local waves: { remaining: () -> number, wave: () -> number }? = nil
	optional("waves", function()
		local Waves = require(script.Parent.Waves)
		waves = Waves.start({
			civilians = civilians,
			heightAt = world.heightAt,
			bounds = world.bounds,
			getPod = getPod,
		})
	end)

	-- Phase 3.2: humans with launchers, who do not like being harvested.
	optional("survivors", function()
		local Survivors = require(script.Parent.Survivors)
		Survivors.start({
			getPod = getPod,
			getPlayer = getPlayer,
			heightAt = world.heightAt,
			bounds = world.bounds,
		})
	end)

	-- Publish what the HUD needs: how many are left in this block.
	task.spawn(function()
		while true do
			local player = getPlayer()
			if player then
				local left = 0
				if waves ~= nil then
					left = waves.remaining()
				else
					for _, model in ipairs(civilians.list()) do
						if model.Parent and model:GetAttribute("Caught") ~= true then
							left += 1
						end
					end
				end
				player:SetAttribute("Remaining", left)
				if waves ~= nil then
					player:SetAttribute("Wave", waves.wave())
				end
			end
			task.wait(1)
		end
	end)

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
	publish("BootError", tostring(err))
end
