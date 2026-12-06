--!strict
-- Destruction: what the heat ray does to the world. Harvest validates the shot;
-- this module turns the landing point into consequence:
--   * town parts under the beam heat for Config.Destruction.Dwell seconds, then
--     come unanchored and are thrown away from the beam -- once each, stamped
--     with the "Scorched" attribute;
--   * terrain grass under the beam is replaced with basalt;
--   * a refilling budget (Config.Destruction.MaxPartsPerSecond) caps how many
--     parts may enter physics, so a building cannot shatter in one frame.
--
-- The dwell and budget arithmetic lives in the pure Shared.DestructionRules
-- module; everything below is the engine side.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local DestructionRules = require(Shared:WaitForChild("DestructionRules"))
local Debris = game:GetService("Debris")

local Destruction = {}

-- Stamped on a part the beam has already given way, so it is never processed twice.
local SCORCHED = "Scorched"

-- The shove itself, not world tuning: Config owns reach and timing, but has no
-- blast knob (Config is read-only for this task). If it gains one, these three
-- move there unchanged.
local BLAST_SPEED = Config.Destruction.BlastSpeed
local BLAST_LIFT = Config.Destruction.BlastLift
local BLAST_SPIN = Config.Destruction.BlastSpin

-- Terrain is stored in 4-stud voxels (same engine fact Terrain.luau relies on).
local TERRAIN_RESOLUTION = 4

-- A pause longer than one beam slot is not dwell: it counts as one slot of heat,
-- so stopping the beam and coming back later cannot insta-melt a building.
local HEAT_GAP: number = Config.Beam.Cooldown + 1 / Config.Beam.FireHz

-- The budget refills from elapsed seconds; one second is the most it can owe.
local BUDGET_GAP = 1

-- ReplaceMaterial only needs to run at the rate the beam can land. A doctored
-- client spamming the remote is throttled here instead of rewriting voxels.
local SCORCH_INTERVAL = 1 / Config.Beam.FireHz
local SCORCH_EPSILON = 1e-3

type HeatRecord = { dwell: number, lastHitAt: number }

local heat: { [BasePart]: HeatRecord } = {}
local lastImpactAt: number? = nil
local lastScorchAt = -math.huge
local spent = 0

-- Distance from a point to a part's box, not its centre: a 24-stud building hit
-- on the wall is under the beam even though its centre is out of reach.
local function distanceTo(point: Vector3, part: BasePart): number
	local localPoint = part.CFrame:PointToObjectSpace(point)
	local half = part.Size / 2
	local clamped = Vector3.new(
		math.clamp(localPoint.X, -half.X, half.X),
		math.clamp(localPoint.Y, -half.Y, half.Y),
		math.clamp(localPoint.Z, -half.Z, half.Z)
	)
	return (localPoint - clamped).Magnitude
end

-- Tear the part into chunks and throw them away from the beam. A single unanchored
-- box reads as a wall sliding; eight pieces with their own spin reads as a wall
-- coming apart, which is what the beam is supposed to do.
local function fracture(part: BasePart, point: Vector3, dir: Vector3, radius: number): number
	part:SetAttribute(SCORCHED, true)

	local cfg = Config.Destruction
	local divisions = math.max(1, math.floor(cfg.ChunksPerBuilding ^ (1 / 3) + 0.5))
	local originalCF = part.CFrame
	local originalSize = part.Size
	local pieceSize = originalSize / divisions
	local parent = part.Parent
	local created = 0

	local function falloffAt(at: Vector3): number
		return math.clamp(1 - (at - point).Magnitude / radius, 0.2, 1)
	end

	for ix = 1, divisions do
		for iy = 1, divisions do
			for iz = 1, divisions do
				local offset = Vector3.new(
					(ix - (divisions + 1) / 2) * pieceSize.X,
					(iy - (divisions + 1) / 2) * pieceSize.Y,
					(iz - (divisions + 1) / 2) * pieceSize.Z
				)

				local piece = Instance.new("Part")
				piece.Name = "Debris"
				piece.Size = pieceSize
				piece.CFrame = originalCF * CFrame.new(offset)
				piece.Anchored = false
				piece.CanCollide = true
				piece.CanQuery = false
				piece.Material = part.Material
				piece.Color = part.Color
				piece.TopSurface = Enum.SurfaceType.Smooth
				piece.BottomSurface = Enum.SurfaceType.Smooth
				piece:SetAttribute(SCORCHED, true)

				local at = piece.Position
				local away = at - point
				local push = dir.Unit * 0.55
				if away.Magnitude > 1e-3 then
					push += away.Unit * 0.45
				end
				if push.Magnitude < 1e-3 then
					push = Vector3.new(0, 0, -1)
				end
				local falloff = falloffAt(at)
				piece.AssemblyLinearVelocity = push.Unit * (cfg.BlastSpeed * falloff)
					+ Vector3.new(0, cfg.BlastLift * falloff, 0)
				piece.AssemblyAngularVelocity = Vector3.new(
					(math.random() - 0.5) * 2 * cfg.BlastSpin,
					(math.random() - 0.5) * 2 * cfg.BlastSpin,
					(math.random() - 0.5) * 2 * cfg.BlastSpin
				)

				piece.Parent = parent
				-- Debris must not become geography: it is scenery, not permanence.
				Debris:AddItem(piece, cfg.DebrisLifetime)
				created += 1
			end
		end
	end

	part:Destroy()
	return created
end

-- Grass -> basalt in a slab around the landing point. The vertical half-extent is
-- half the radius: enough to follow the surface over a 14-stud patch, short
-- enough that a beam on a roof does not burn the ground through the building.
local function scorchTerrain(point: Vector3, now: number)
	if now - lastScorchAt < SCORCH_INTERVAL - SCORCH_EPSILON then
		return
	end
	lastScorchAt = now

	local radius = Config.Destruction.ScorchRadius
	local vertical = radius * 0.5
	local region = Region3.new(
		point - Vector3.new(radius, vertical, radius),
		point + Vector3.new(radius, vertical, radius)
	)
	workspace.Terrain:ReplaceMaterial(region, TERRAIN_RESOLUTION, Enum.Material.Grass, Enum.Material.Basalt)
end

-- One accepted beam shot: point is where it landed, dir is its unit axis.
function Destruction.impact(point: Vector3, dir: Vector3)
	if dir.Magnitude < 1e-3 then
		return
	end

	local now = os.clock()
	local gap = BUDGET_GAP
	if lastImpactAt then
		gap = math.clamp(now - lastImpactAt, 0, BUDGET_GAP)
	end
	lastImpactAt = now

	local cfg = Config.Destruction
	local town = workspace:FindFirstChild("Town")
	if town then
		-- Refill the meter once for this shot; the spend loop below runs at dt = 0.
		spent = DestructionRules.budget(spent, 0, cfg.MaxPartsPerSecond, gap)

		local ready: { BasePart } = {}
		for _, child in ipairs(town:GetChildren()) do
			if child:IsA("BasePart") and child:GetAttribute(SCORCHED) ~= true then
				if distanceTo(point, child) <= cfg.ScorchRadius then
					local record = heat[child]
					if not record then
						record = { dwell = 0, lastHitAt = now }
						heat[child] = record
					end
					local since = math.clamp(now - record.lastHitAt, 0, HEAT_GAP)
					record.lastHitAt = now
					local elapsed, crossed = DestructionRules.dwell(record.dwell, since, cfg.Dwell)
					if crossed then
						-- Hold at the threshold until the budget allows the spend: a
						-- denied part stays hot and fires on a later shot.
						record.dwell = cfg.Dwell
						table.insert(ready, child)
					else
						record.dwell = elapsed
					end
				end
			end
		end

		for _, part in ipairs(ready) do
			-- A fracture makes ChunksPerBuilding bodies, so it pays for all of them.
			local cost = cfg.ChunksPerBuilding
			local after, allowed = DestructionRules.budget(spent, cost, cfg.MaxPartsPerSecond, 0)
			if not allowed then
				break
			end
			spent = after
			heat[part] = nil
			fracture(part, point, dir, cfg.ScorchRadius)
		end
	end

	scorchTerrain(point, now)
end

return Destruction