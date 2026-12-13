--!strict
-- SfxPlayer: turn a resolved sound description into a playing Sound.
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Sfx = require(Shared:WaitForChild("Sfx"))

local SfxPlayer = {}

-- nil when the event has no asset: caller just does nothing.
function SfxPlayer.make(kind: string): Sound?
	local source = Sfx.resolve(kind, Config.Audio)
	if source == nil then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.SoundId = source.id
	sound.Volume = source.volume
	sound.PlaybackSpeed = source.speed
	sound.Looped = source.looped
	return sound
end

function SfxPlayer.play(kind: string, parent: Instance?, at: BasePart?)
	local sound = SfxPlayer.make(kind)
	if sound == nil then
		return
	end
	if at ~= nil then
		sound.Parent = at
	else
		sound.Parent = parent or SoundService
	end
	sound:Play()
	Debris:AddItem(sound, 9)
end

return SfxPlayer
