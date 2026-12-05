--!strict
-- Minimal Vector3 for headless tests. Mirrors the Roblox API subset the pure
-- modules use, so IK/Gait/Cone can run under the stock Luau CLI.
local Vector3 = {}

export type Vector3 = typeof(setmetatable({} :: { X: number, Y: number, Z: number }, {} :: any))

local methods = {}

function Vector3.new(x: number, y: number, z: number): any
	return setmetatable({ X = x, Y = y, Z = z }, {
		__index = function(self: any, key: string): any
			if key == "Magnitude" then
				return math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
			elseif key == "Unit" then
				local m = math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
				if m < 1e-9 then
					return Vector3.new(0, 0, 0)
				end
				return Vector3.new(self.X / m, self.Y / m, self.Z / m)
			end
			return methods[key]
		end,
		__add = function(a: any, b: any): any
			return Vector3.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
		end,
		__sub = function(a: any, b: any): any
			return Vector3.new(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
		end,
		__mul = function(a: any, b: any): any
			if type(b) == "number" then
				return Vector3.new(a.X * b, a.Y * b, a.Z * b)
			end
			return Vector3.new(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
		end,
		__div = function(a: any, b: any): any
			if type(b) == "number" then
				return Vector3.new(a.X / b, a.Y / b, a.Z / b)
			end
			return Vector3.new(a.X / b.X, a.Y / b.Y, a.Z / b.Z)
		end,
		__unm = function(a: any): any
			return Vector3.new(-a.X, -a.Y, -a.Z)
		end,
		__eq = function(a: any, b: any): boolean
			return a.X == b.X and a.Y == b.Y and a.Z == b.Z
		end,
		__tostring = function(a: any): string
			return string.format("(%.3f, %.3f, %.3f)", a.X, a.Y, a.Z)
		end,
	})
end

function methods:Dot(other: any): number
	return self.X * other.X + self.Y * other.Y + self.Z * other.Z
end

function methods:Cross(other: any): any
	return Vector3.new(
		self.Y * other.Z - self.Z * other.Y,
		self.Z * other.X - self.X * other.Z,
		self.X * other.Y - self.Y * other.X
	)
end

function methods:Lerp(other: any, t: number): any
	return Vector3.new(
		self.X + (other.X - self.X) * t,
		self.Y + (other.Y - self.Y) * t,
		self.Z + (other.Z - self.Z) * t
	)
end

return Vector3
