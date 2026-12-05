--!strict
-- Terrain and town for the slice: one voxel chunk, a river, four basalt craters
-- and the town boxes the legs can stand on.
--
-- heightAt() is analytic, never a raycast. It replays exactly the quantisation
-- the voxel fill used -- cell centre, two-octave noise, crater bowls, river
-- trough, then the 4-stud terrain voxel grid -- so the tripod's per-leg raycast
-- and the controller's heightAt clamp land on the same surface instead of
-- disagreeing by the voxel snap.
--
-- Every tunable comes from Config.Chunk. The constants below are either derived
-- from it or engine facts (Roblox terrain voxels are 4 studs).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config: any = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config") :: any)

local Terrain = {}

export type Info = {
	heightAt: (x: number, z: number) -> number,
	bounds: { minX: number, maxX: number, minZ: number, maxZ: number },
	spawnPoint: Vector3,
	craterCentres: { Vector3 },
}

-- Engine fact, not a tunable: terrain is stored in 4-stud voxels, so a block only
-- lands on a clean level top face when its bounds sit on that grid -- and
-- heightAt only matches the voxels if it reports that same snapped Y.
local VOXEL: number = 4

local SIZE: number = Config.Chunk.Size
local CELL: number = Config.Chunk.Cell
local AMPLITUDE: number = Config.Chunk.Amplitude
local HALF: number = SIZE / 2
local CELLS: number = SIZE / CELL -- cells per side

-- Two octaves: one long swell across the chunk (so neighbouring cells never step
-- more than a couple of studs, which keeps the walker walkable) plus a detail
-- octave at half the wavelength and half the weight. Peak height is +-AMPLITUDE.
local WAVE_LONG: number = SIZE
local WAVE_SHORT: number = SIZE / 2
local SHORT_WEIGHT: number = 0.5
local NOISE_NORM: number = 1 + SHORT_WEIGHT

-- Solid base: below the lowest ground minus the deepest crater bowl.
local FLOOR_Y: number = -AMPLITUDE * 2

-- "Dirt two studs below" bottoms out at the terrain grid: one 4-stud grass shell.
local GRASS_LAYER: number = VOXEL

-- River: a north-south band that meanders, cut into the ground with water held in
-- the top voxel of the trough.
local RIVER_HALF: number = Config.Chunk.RiverWidth / 2
local RIVER_DEPTH: number = CELL / 2 -- trough floor this far under the bank
local RIVER_WATER: number = CELL / 4 -- water surface this far under the bank
local RIVER_MEANDER: number = CELL * 1.5
local RIVER_WAVE: number = SIZE / 2

-- Craters: basalt bowl, rim lifted one voxel off the surrounding ground.
local CRATER_RADIUS: number = CELL * 1.5
local CRATER_DEPTH: number = AMPLITUDE / 2
local CRATER_RIM: number = CELL / 4
local CRATER_RIM_SPAN: number = CELL / 2
local CRATER_EDGE: number = CRATER_RADIUS + CRATER_RIM_SPAN

-- Buildings: the design's 14-24 x 12-28 x 14-24 stud range, written as multiples
-- of the cell size so the cell size stays the only number.
local BUILD_W_MIN: number = CELL * 7 / 8
local BUILD_W_MAX: number = CELL * 3 / 2
local BUILD_H_MIN: number = CELL * 3 / 4
local BUILD_H_MAX: number = CELL * 7 / 4
local BUILD_GAP: number = CELL / 2
local FLAT_LIMIT: number = AMPLITUDE / 3 -- biggest neighbour step a buildable cell may have

type Crater = { x: number, z: number }

type Sample = {
	top: number, -- voxel-aligned surface a foot lands on
	basalt: boolean, -- crater cell: top layer is basalt, not grass
	waterTop: number?, -- river cell: water fills top..waterTop
}

type Footprint = { x: number, z: number, hx: number, hz: number }

-- Snap a raw height onto the terrain voxel grid. Monotone, so two raw heights a
-- voxel apart always end up two voxels apart -- the river trough cannot collapse.
local function snap(y: number): number
	return math.floor(y / VOXEL + 0.5) * VOXEL
end

-- Centre line of the meandering river at a given z.
local function riverCentre(z: number, phase: number): number
	return RIVER_MEANDER * math.sin(z / RIVER_WAVE * math.pi * 2 + phase)
end

-- Builds the height function for one world. Pure numbers; called once per cell at
-- generation time and memoised into the grid, never raycast.
local function makeSampler(seedOffset: number, craters: { Crater }, riverPhase: number): (x: number, z: number) -> Sample
	local function noise(x: number, z: number): number
		local long = math.noise(x / WAVE_LONG, seedOffset, z / WAVE_LONG)
		local short = math.noise(x / WAVE_SHORT, seedOffset, z / WAVE_SHORT)
		return AMPLITUDE * (long + short * SHORT_WEIGHT) / NOISE_NORM
	end

	return function(x: number, z: number): Sample
		local h = noise(x, z)
		local basalt = false

		-- Alien impact scars: a quadratic bowl inside the radius, a one-voxel rim
		-- just outside it. Same shaping heightAt reuses, so feet agree with voxels.
		for _, crater in craters do
			local dx, dz = x - crater.x, z - crater.z
			local distance = math.sqrt(dx * dx + dz * dz)
			if distance <= CRATER_RADIUS then
				local k = distance / CRATER_RADIUS
				h -= CRATER_DEPTH * (1 - k * k)
				basalt = true
			elseif distance <= CRATER_EDGE then
				local k = (distance - CRATER_RADIUS) / CRATER_RIM_SPAN
				h += CRATER_RIM * (1 - k)
				basalt = true
			end
		end

		local waterTop: number? = nil
		if not basalt and math.abs(x - riverCentre(z, riverPhase)) <= RIVER_HALF then
			-- Water level comes from the uncut ground, the bed from the cut one.
			waterTop = snap(h - RIVER_WATER)
			h -= RIVER_DEPTH
		end

		local top = math.max(snap(h), FLOOR_Y + GRASS_LAYER)
		if waterTop ~= nil and waterTop <= top then
			waterTop = nil
		end

		return { top = top, basalt = basalt, waterTop = waterTop }
	end
end

-- True when a cell and its four neighbours are flat enough to build on. Neighbour
-- lookups clamp at the chunk edge, so border cells are judged against themselves.
local function isFlat(grid: { { Sample } }, i: number, j: number): boolean
	local top = grid[i][j].top
	local function near(di: number, dj: number): boolean
		local neighbour = grid[math.clamp(i + di, 1, CELLS)][math.clamp(j + dj, 1, CELLS)]
		if neighbour.waterTop ~= nil then
			return false
		end
		return math.abs(neighbour.top - top) <= FLAT_LIMIT
	end
	return near(1, 0) and near(-1, 0) and near(0, 1) and near(0, -1)
end

-- Seeded crater positions, rejection-sampled clear of the river and of each other.
local function placeCraters(rng: Random, riverPhase: number): { Crater }
	local craters: { Crater } = {}
	local wanted: number = Config.Chunk.Craters
	local margin = CRATER_EDGE + CELL
	local attempts = 0
	while #craters < wanted and attempts < wanted * 64 do
		attempts += 1
		local x = rng:NextNumber(-HALF + margin, HALF - margin)
		local z = rng:NextNumber(-HALF + margin, HALF - margin)
		local clear = math.abs(x - riverCentre(z, riverPhase)) > RIVER_HALF + CRATER_EDGE + CELL
		if clear then
			for _, other in craters do
				local dx, dz = x - other.x, z - other.z
				if math.sqrt(dx * dx + dz * dz) < CRATER_EDGE * 2 + CELL then
					clear = false
					break
				end
			end
		end
		if clear then
			table.insert(craters, { x = x, z = z })
		end
	end
	return craters
end

local function overlaps(footprints: { Footprint }, x: number, z: number, hx: number, hz: number): boolean
	for _, other in footprints do
		if math.abs(x - other.x) < hx + other.hx and math.abs(z - other.z) < hz + other.hz then
			return true
		end
	end
	return false
end

-- Scatters the town boxes. One anchored Slate part per building; its floor sits
-- exactly on heightAt at the centre so a leg's downward ray hits the roof.
local function placeBuildings(rng: Random, grid: { { Sample } }, town: Folder): { Footprint }
	local footprints: { Footprint } = {}
	local wanted: number = Config.Chunk.Buildings

	local candidates: { { i: number, j: number } } = {}
	for i = 1, CELLS do
		for j = 1, CELLS do
			local sample = grid[i][j]
			if sample.waterTop == nil and not sample.basalt and isFlat(grid, i, j) then
				table.insert(candidates, { i = i, j = j })
			end
		end
	end

	-- Deterministic shuffle: spread the town over the chunk instead of packing it
	-- into whichever corner happens to be flattest.
	for k = #candidates, 2, -1 do
		local r = rng:NextInteger(1, k)
		candidates[k], candidates[r] = candidates[r], candidates[k]
	end

	for _, cell in candidates do
		if #footprints >= wanted then
			break
		end
		local x = -HALF + (cell.i - 0.5) * CELL
		local z = -HALF + (cell.j - 0.5) * CELL
		local width = rng:NextNumber(BUILD_W_MIN, BUILD_W_MAX)
		local depth = rng:NextNumber(BUILD_W_MIN, BUILD_W_MAX)
		local height = rng:NextNumber(BUILD_H_MIN, BUILD_H_MAX)
		local hx, hz = width / 2, depth / 2
		local inside = math.abs(x) + hx <= HALF - CELL and math.abs(z) + hz <= HALF - CELL
		if inside and not overlaps(footprints, x, z, hx + BUILD_GAP, hz + BUILD_GAP) then
			local floorY = grid[cell.i][cell.j].top
			local wall = Instance.new("Part")
			wall.Name = "Building"
			wall.Anchored = true
			wall.CanCollide = true
			wall.CanTouch = false
			wall.Material = Enum.Material.Slate
			wall.Size = Vector3.new(width, height, depth)
			wall.CFrame = CFrame.new(x, floorY + height / 2, z)
			wall.Parent = town
			table.insert(footprints, { x = x, z = z, hx = hx + BUILD_GAP, hz = hz + BUILD_GAP })
		end
	end

	return footprints
end

-- Flattest dry cell nearest the middle, clear of every building footprint.
local function chooseSpawn(grid: { { Sample } }, footprints: { Footprint }): Vector3
	local home = math.floor(CELLS / 2) + 1
	local bestI, bestJ = home, home
	local bestDistance = math.huge

	for i = 1, CELLS do
		for j = 1, CELLS do
			local sample = grid[i][j]
			if sample.waterTop == nil and not sample.basalt and isFlat(grid, i, j) then
				local x = -HALF + (i - 0.5) * CELL
				local z = -HALF + (j - 0.5) * CELL
				local blocked = false
				for _, footprint in footprints do
					if math.abs(x - footprint.x) <= footprint.hx + CELL and math.abs(z - footprint.z) <= footprint.hz + CELL then
						blocked = true
						break
					end
				end
				local distance = x * x + z * z
				if not blocked and distance < bestDistance then
					bestDistance, bestI, bestJ = distance, i, j
				end
			end
		end
	end

	local x = -HALF + (bestI - 0.5) * CELL
	local z = -HALF + (bestJ - 0.5) * CELL
	return Vector3.new(x, grid[bestI][bestJ].top, z)
end

-- One material-correct block over one cell column. Bounds are already on the
-- 4-stud grid, so the top face of the block is the surface heightAt reports.
local function fillColumn(cx: number, cz: number, bottom: number, top: number, material: Enum.Material)
	local height = top - bottom
	if height <= 0 then
		return
	end
	workspace.Terrain:FillBlock(CFrame.new(cx, bottom + height / 2, cz), Vector3.new(CELL, height, CELL), material)
end

-- Regenerates the whole chunk and the town. Idempotent: clears the voxels and
-- rebuilds workspace.Town, so calling it twice leaves one world, not two.
function Terrain.generate(seed: number): Info
	workspace.Terrain:Clear()

	local previousTown = workspace:FindFirstChild("Town")
	if previousTown ~= nil then
		previousTown:Destroy()
	end
	local town = Instance.new("Folder")
	town.Name = "Town"

	local rng = Random.new(seed)
	local seedOffset = seed + 0.5 -- never an integer: Perlin is flat on integer lattice points
	local riverPhase = rng:NextNumber(0, math.pi * 2)
	local craters = placeCraters(rng, riverPhase)
	local sample = makeSampler(seedOffset, craters, riverPhase)

	-- One sample per cell, kept. The voxel fill, the building placement and
	-- heightAt all read these same numbers, so none of them can drift apart.
	local grid: { { Sample } } = {}
	for i = 1, CELLS do
		local row: { Sample } = {}
		local x = -HALF + (i - 0.5) * CELL
		for j = 1, CELLS do
			row[j] = sample(x, -HALF + (j - 0.5) * CELL)
		end
		grid[i] = row
	end

	-- Voxels: dirt column up to the grass shell, then the shell itself in grass
	-- (or basalt in a crater). River cells skip the shell: bare dirt bed plus the
	-- water voxel that occupies the top of the trough.
	for i = 1, CELLS do
		local cx = -HALF + (i - 0.5) * CELL
		for j = 1, CELLS do
			local cz = -HALF + (j - 0.5) * CELL
			local cell = grid[i][j]
			if cell.waterTop ~= nil then
				fillColumn(cx, cz, FLOOR_Y, cell.top, Enum.Material.Ground)
				fillColumn(cx, cz, cell.top, cell.waterTop, Enum.Material.Water)
			else
				fillColumn(cx, cz, FLOOR_Y, cell.top - GRASS_LAYER, Enum.Material.Ground)
				fillColumn(cx, cz, cell.top - GRASS_LAYER, cell.top, if cell.basalt then Enum.Material.Basalt else Enum.Material.Grass)
			end
		end
	end

	local footprints = placeBuildings(rng, grid, town)
	town.Parent = workspace

	-- Terrain surface Y at a world x,z: the memoised cell sample, clamped to the
	-- chunk so the walker can never read past the edge of the world.
	local function heightAt(x: number, z: number): number
		local i = math.clamp(math.floor((x + HALF) / CELL + 1), 1, CELLS)
		local j = math.clamp(math.floor((z + HALF) / CELL + 1), 1, CELLS)
		return grid[i][j].top
	end

	local craterCentres: { Vector3 } = {}
	for _, crater in craters do
		table.insert(craterCentres, Vector3.new(crater.x, heightAt(crater.x, crater.z), crater.z))
	end

	return {
		heightAt = heightAt,
		bounds = { minX = -HALF, maxX = HALF, minZ = -HALF, maxZ = HALF },
		spawnPoint = chooseSpawn(grid, footprints),
		craterCentres = craterCentres,
	}
end

return Terrain
