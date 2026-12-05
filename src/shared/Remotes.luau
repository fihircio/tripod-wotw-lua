--!strict
-- Single place where the client/server RemoteEvents come from. The server creates
-- them on demand; the client waits for them.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

local folder: Folder? = nil

local function ensure(): Folder
	if folder then
		return folder
	end
	local found = ReplicatedStorage:FindFirstChild("Remotes")
	if found and found:IsA("Folder") then
		folder = found
		return found
	end
	if not RunService:IsServer() then
		local waited = ReplicatedStorage:WaitForChild("Remotes", 10)
		if not waited then
			error("Remotes folder never arrived from the server")
		end
		folder = waited :: Folder
		return folder :: Folder
	end
	local created = Instance.new("Folder")
	created.Name = "Remotes"
	created.Parent = ReplicatedStorage
	folder = created
	return created
end

function Remotes.get(name: string): RemoteEvent
	local f = ensure()
	local found = f:FindFirstChild(name)
	if found and found:IsA("RemoteEvent") then
		return found
	end
	if not RunService:IsServer() then
		return f:WaitForChild(name, 10) :: RemoteEvent
	end
	local created = Instance.new("RemoteEvent")
	created.Name = name
	created.Parent = f
	return created
end

return Remotes
