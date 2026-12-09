--!strict
-- Server entry point: build a world, run the walker, and run it again when the
-- machine falls.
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
	local wavesModule: any = nil
	local waves: any = nil
	optional("waves", function()
		wavesModule = require(script.Parent.Waves)
		waves = wavesModule.start({
			civilians = civilians,
			heightAt = world.heightAt,
			bounds = world.bounds,
			getPod = getPod,
		})
	end)

	-- Phase 3.2: humans with launchers, who do not like being harvested.
	local survivorsModule: any = nil
	optional("survivors", function()
		survivorsModule = require(script.Parent.Survivors)
		survivorsModule.start({
			getPod = getPod,
			getPlayer = getPlayer,
			heightAt = world.heightAt,
			bounds = world.bounds,
		})
	end)

	-- A new run: new chunk, new crowd, same machine but undamaged. The score is the
	-- one thing that crosses over, which is the whole point of dying.
	local function newRun()
		local player = getPlayer()
		if not player then
			return
		end

		local runCaptures = player:GetAttribute("Captures")
		if type(runCaptures) ~= "number" then
			runCaptures = 0
		end
		local total = player:GetAttribute("Total")
		if type(total) ~= "number" then
			total = 0
		end
		local runIndex = player:GetAttribute("Run")
		if type(runIndex) ~= "number" then
			runIndex = 0
		end

		player:SetAttribute("Total", total + runCaptures)
		player:SetAttribute("Captures", 0)
		player:SetAttribute("Run", runIndex + 1)
		player:SetAttribute("Remaining", 0)

		-- Reseed. terrain.generate clears the voxels and the town itself.
		world = Terrain.generate(math.random(1, 2147483647))

		-- Population first rebinds to the new ground, then rebuilds on it.
		civilians = Civilians.start(world.heightAt, getPod, world.bounds, getLight)
		civilians.reset()

		local wavesOk, wavesErr = pcall(function()
			if wavesModule ~= nil then
				waves = wavesModule.start({
					civilians = civilians,
					heightAt = world.heightAt,
					bounds = world.bounds,
					getPod = getPod,
				})
				wavesModule.reset()
			end
		end)
		if not wavesOk then
			publish("SubsystemError", "waves reset: " .. tostring(wavesErr))
		end

		local tanksOk, tanksErr = pcall(function()
			if tanksModule ~= nil then
				tanksModule.start({
					getPod = getPod,
					getPlayer = getPlayer,
					heightAt = world.heightAt,
					bounds = world.bounds,
				})
				tanksModule.reset()
			end
		end)
		if not tanksOk then
			publish("SubsystemError", "tanks reset: " .. tostring(tanksErr))
		end

		local helicoptersOk, helicoptersErr = pcall(function()
			if helicoptersModule ~= nil then
				helicoptersModule.start({
					getPod = getPod,
					getPlayer = getPlayer,
					heightAt = world.heightAt,
					bounds = world.bounds,
				})
				helicoptersModule.reset()
			end
		end)
		if not helicoptersOk then
			publish("SubsystemError", "helicopters reset: " .. tostring(helicoptersErr))
		end

		local weatherOk, weatherErr = pcall(function()
			if weatherModule ~= nil then
				local preset = if Config.Weather.Preset == "auto" then weatherModule.next() else Config.Weather.Preset
				weatherModule.apply(preset)
			end
		end)
		if not weatherOk then
			publish("SubsystemError", "weather: " .. tostring(weatherErr))
		end

		local survivorsOk, survivorsErr = pcall(function()
			if survivorsModule ~= nil then
				survivorsModule.start({
					getPod = getPod,
					getPlayer = getPlayer,
					heightAt = world.heightAt,
					bounds = world.bounds,
				})
				survivorsModule.reset()
			end
		end)
		if not survivorsOk then
			publish("SubsystemError", "survivors reset: " .. tostring(survivorsErr))
		end

		Tripod.reset(player, world.spawnPoint, world.heightAt, world.bounds)
	end

	-- Phase 4: armour and air. Both are optional and both report their own failure.
	local tanksModule: any = nil
	optional("tanks", function()
		tanksModule = require(script.Parent.Tanks)
		tanksModule.start({
			getPod = getPod,
			getPlayer = getPlayer,
			heightAt = world.heightAt,
			bounds = world.bounds,
		})
	end)

	local helicoptersModule: any = nil
	optional("helicopters", function()
		helicoptersModule = require(script.Parent.Helicopters)
		helicoptersModule.start({
			getPod = getPod,
			getPlayer = getPlayer,
			heightAt = world.heightAt,
			bounds = world.bounds,
		})
	end)

	-- The sky is a preset, not a constant. "auto" walks the cycle every run.
	local weatherModule: any = nil
	optional("weather", function()
		weatherModule = require(script.Parent.Weather)
		weatherModule.apply(Config.Weather.Preset)
	end)

	-- The pilot can walk the presets without leaving Play: L cycles the sky.
	optional("weather-key", function()
		local weatherEvent = Remotes.get("Weather")
		weatherEvent.OnServerEvent:Connect(function(player: Player)
			if weatherModule == nil then
				return
			end
			local preset = weatherModule.next()
			weatherModule.apply(preset)
			player:SetAttribute("Weather", preset)
		end)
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
		if player:GetAttribute("Total") == nil then
			player:SetAttribute("Total", 0)
		end
		if player:GetAttribute("Run") == nil then
			player:SetAttribute("Run", 1)
		end
		if weatherModule ~= nil then
			player:SetAttribute("Weather", weatherModule.current())
		end
		Tripod.spawn(player, world.spawnPoint, world.heightAt, world.bounds)

		inputEvent.OnServerEvent:Connect(function(sender: Player, move: any, turn: any, aim: any)
			if sender ~= player then
				return
			end
			local look = if typeof(aim) == "Vector3" then aim else nil
			Tripod.setInput(player, tonumber(move) or 0, tonumber(turn) or 0, look)
		end)

		-- The machine falls: wait the death beat, then put down new ground.
		player:GetAttributeChangedSignal("Downed"):Connect(function()
			if player:GetAttribute("Downed") ~= true then
				return
			end
			task.delay(Config.Run.OverDelay, function()
				if player.Parent == nil or player:GetAttribute("Downed") ~= true then
					return
				end
				local ok, err = pcall(newRun)
				if not ok then
					publish("SubsystemError", "new run: " .. tostring(err))
					-- Never leave the pilot stuck down if the reseed failed.
					player:SetAttribute("Downed", false)
					player:SetAttribute("Health", Config.Health.Max * 0.5)
				end
			end)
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
