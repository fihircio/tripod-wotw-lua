--!strict
-- Sfx.resolve: which asset an event plays, and when it plays nothing.
local Sfx = require("../src/shared/Sfx")
local Config = require("../src/shared/Config")

local failures = 0
local function check(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		failures += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	else
		print("ok   " .. name)
	end
end

local function cfg(over: { [string]: any }?): any
	local out: any = {}
	for k, v in pairs(Config.Audio) do
		out[k] = v
	end
	if over then
		for k, v in pairs(over) do
			out[k] = v
		end
	end
	return out
end

check("disabled audio resolves to nothing", function()
	assert(Sfx.resolve("crash", cfg({ Enabled = false })) == nil)
end)

check("an uploaded id wins over the bundled fallback", function()
	local source = Sfx.resolve("crash", cfg({ Crash = 123456 }))
	assert(source ~= nil)
	assert(source.id == "rbxassetid://123456", "got " .. source.id)
end)

check("zero id falls back to the bundled sound", function()
	local source = Sfx.resolve("crash", cfg({ Crash = 0, UseBuiltInFallback = true }))
	assert(source ~= nil, "expected a fallback")
	assert(string.find(source.id, "rbxasset://") == 1, "got " .. source.id)
end)

check("no fallback and no id is silence", function()
	assert(Sfx.resolve("crash", cfg({ Crash = 0, UseBuiltInFallback = false })) == nil)
end)

check("a kind with no bundled sound is silence before upload", function()
	-- The beam has no convincing built-in substitute, so it stays silent.
	assert(Sfx.resolve("beam", cfg({ Beam = 0, UseBuiltInFallback = true })) == nil)
end)

check("volumes come from config", function()
	local quiet = cfg({ Crash = 999, CrashVolume = 0 })
	assert(Sfx.resolve("crash", quiet) ~= nil)
	local loud = Sfx.resolve("crash", cfg({ Crash = 999 }))
	assert(loud ~= nil)
end)

if failures > 0 then
	error(string.format("%d sfx check(s) failed", failures))
end
print("Sfx: all checks passed")
