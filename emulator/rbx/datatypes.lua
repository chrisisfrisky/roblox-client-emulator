local D = {}

local LOCKED = "The metatable is locked"
local data = setmetatable({}, { __mode = "k" })
D.data = data
D.metas = {}

local fbuf = buffer.create(4)

local function sincos(angle)
	return host.sincos(angle)
end

local function f32(n)
	buffer.writef32(fbuf, 0, n)
	return buffer.readf32(fbuf, 0)
end

D.f32 = f32

D.raws = setmetatable({}, { __mode = "k" })
D.methodTables = {}

local function c(f, name)
	local made = host.cfunction(function(...)
		local tracer = D.tracer

		if tracer then
			return tracer(name, f, ...)
		end

		return f(...)
	end, name)

	D.raws[made] = { f = f, name = name }
	return made
end

D.c = c

function D.cclosure(f)
	local made = host.cclosure(f)

	D.raws[made] = { f = f, name = "" }
	return made
end

local function perRead_(m)
	local made = host.copy(m)
	D.raws[made] = D.raws[m]

	return made
end

D.freshMethod = perRead_

local function text(n)
	if n ~= n then
		return "nan"
	elseif n == math.huge then
		return "inf"
	elseif n == -math.huge then
		return "-inf"
	end

	return string.format("%.9g", n)
end

D.text = text

local function num(v)
	return tonumber(v) or 0
end

local function expect(v, kind, index)
	if typeof(v) ~= kind then
		error(string.format("invalid argument #%d (%s expected, got %s)", index, kind, typeof(v)), 0)
	end

	return v
end

D.expect = expect

local function seal(meta, need)
	for key, f in pairs(meta) do
		if type(f) == "function" then
			meta[key] = host.cfunction(f, key, need)
		end
	end

	return meta
end

D.seal = seal

local QUOTED = {
	UDim = true,
	Vector3int16 = true,
	Vector2int16 = true,
	Rect = true,
	NumberRange = true,
	BrickColor = true,
	Region3int16 = true,
	TweenInfo = true,
	NumberSequence = true,
	ColorSequence = true,
	NumberSequenceKeypoint = true,
	ColorSequenceKeypoint = true,
	PhysicalProperties = true,
	Axes = true,
	Faces = true,
	Font = true,
}

for _, name in ipairs({
	"PathWaypoint",
	"DockWidgetPluginGuiInfo",
	"ValueCurveKey",
	"FloatCurveKey",
	"RotationCurveKey",
	"CatalogSearchParams",
	"Path2DControlPoint",
	"RaycastResult",
}) do
	QUOTED[name] = true
end

D.QUOTED = QUOTED

function D.missingRead(name, key)
	local quoted = QUOTED[name] and "'" or ""

	if type(key) == "number" and quoted ~= "" then
		key = tostring(key)
	elseif type(key) ~= "string" then
		error("invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
	end

	error(quoted .. key .. quoted .. " is not a valid member of " .. name, 0)
end

function D.missingWrite(name, key)
	if type(key) ~= "string" and type(key) ~= "number" then
		error("invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
	end

	error(tostring(key) .. " is not a valid member of " .. name, 0)
end

local BY_VALUE = {
	Region3 = true,
	Region3int16 = true,
	Ray = true,
	TweenInfo = true,
	DateTime = true,
	NumberSequence = true,
	ColorSequence = true,
	NumberSequenceKeypoint = true,
	ColorSequenceKeypoint = true,
	PhysicalProperties = true,
	Axes = true,
	Faces = true,
	Font = true,
	Random = true,
	Content = true,
	NumberRange = true,
	Rect = true,
}

local function kind(name, spec)
	local methods = {}

	for key, f in pairs(spec.methods or {}) do
		methods[key] = c(function(self, ...)
			if self == nil then
				error("missing argument #1 to '" .. key .. "' (" .. name .. " expected)", 0)
			end

			if typeof(self) ~= name then
				error(
					"invalid argument #1 to '" .. key .. "' (" .. name .. " expected, got " .. typeof(self) .. ")",
					0
				)
			end

			return f(self, ...)
		end, key)
	end

	D.methodTables[name] = methods
	local props = spec.props or {}
	local meta = { __type = name, __metatable = LOCKED, __namecall = host.namecall }

	if name == "CFrame" or name == "Vector2" then
		meta.__notmethod = function(_, key)
			error(key .. " is not a valid member of " .. name, 0)
		end
	end

	local quoted = (spec.quoted or QUOTED[name]) and "'" or ""

	meta.__index = function(self, key)
		local p = props[key]

		if p then
			local value = p(data[self], self)
			local stored = data[value]

			if stored and type(value) == "userdata" and D.metas[typeof(value)] then
				local fresh = host.userdata(D.metas[typeof(value)])
				data[fresh] = stored
				return fresh
			end

			return value
		end

		if type(key) == "number" and quoted ~= "" then
			key = tostring(key)
		elseif type(key) ~= "string" then
			error("\1invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
		end

		local m = methods[key]

		if m then
			if type(m) == "function" then
				return perRead_(m)
			end

			return m
		end

		error(quoted .. tostring(key) .. quoted .. " is not a valid member of " .. name, 0)
	end

	meta.__newindex = function(self, key, value)
		local write = spec.writable and spec.writable[key]

		if write then
			write(data[self], value)
			return
		end

		if props[key] then
			error(tostring(key) .. " member of " .. name .. " is read-only and cannot be assigned to", 0)
		end

		D.missingWrite(name, key)
	end

	meta.__tostring = function(self)
		return spec.string(data[self])
	end

	if spec.eq then
		meta.__eq = function(a, b)
			return spec.eq(data[a], data[b])
		end
	elseif BY_VALUE[name] then
		local function deep(x, y)
			if x == y then
				return true
			end

			if type(x) ~= "table" or type(y) ~= "table" then
				return false
			end

			for k, v in pairs(x) do
				if not deep(v, y[k]) then
					return false
				end
			end

			for k in pairs(y) do
				if x[k] == nil then
					return false
				end
			end

			return true
		end

		meta.__eq = function(a, b)
			return deep(data[a], data[b])
		end
	end

	for key, f in pairs(spec.meta or {}) do
		meta[key] = f
	end

	seal(meta)
	D.metas[name] = meta

	local function make(d)
		local ud = host.userdata(meta)
		data[ud] = d

		return ud
	end

	return make, methods
end

D.kind = kind

local perRead = {
	InstanceHandle = true,
	CFrame = true,
	Color3 = true,
	BrickColor = true,
	PhysicalProperties = true,
	UDim2 = true,
	Vector2 = true,
	UDim = true,
	Rect = true,
	Font = true,
	NumberSequence = true,
	ColorSequence = true,
	NumberRange = true,
	Ray = true,
}

function D.fresh(value)
	if type(value) ~= "userdata" then
		return value
	end

	local name = typeof(value)
	local meta = perRead[name] and D.metas[name]

	if not meta then
		return value
	end

	local copy = host.userdata(meta)
	data[copy] = data[value]

	return copy
end

local function same(...)
	local keys = { ... }

	return function(a, b)
		for _, k in ipairs(keys) do
			if a[k] ~= b[k] then
				return false
			end
		end

		return true
	end
end

local function field(k)
	return function(d)
		return d[k]
	end
end

local v3 = vector.create
D.v3 = v3

local function vdot(a, b)
	return f32(f32(f32(a.x * b.x) + f32(a.y * b.y)) + f32(a.z * b.z))
end

local function vcross(a, b)
	return v3(
		f32(f32(a.y * b.z) - f32(a.z * b.y)),
		f32(f32(a.z * b.x) - f32(a.x * b.z)),
		f32(f32(a.x * b.y) - f32(a.y * b.x))
	)
end

local function lerp(a, b, t)
	return f32(a + f32(f32(b - a) * f32(t)))
end

local function vmag(a)
	return f32(math.sqrt(vdot(a, a)))
end

local function vunit(a)
	local m = vmag(a)

	if m == 0 then
		return v3(0, 0, 0)
	end

	local inv = f32(1 / m)
	return v3(a.x * inv, a.y * inv, a.z * inv)
end

D.vdot, D.vcross, D.vmag, D.vunit = vdot, vcross, vmag, vunit

local function expectVector(v, index)
	return expect(v, "Vector3", index or 2)
end

local vectorMethods = {
	Abs = function(a)
		return vector.abs(a)
	end,
	Ceil = function(a)
		return vector.ceil(a)
	end,
	Floor = function(a)
		return vector.floor(a)
	end,
	Sign = function(a)
		return vector.sign(a)
	end,
	Dot = function(a, b)
		return vdot(a, expectVector(b))
	end,
	Cross = function(a, b)
		return vcross(a, expectVector(b))
	end,
	Angle = function(a, b, axis)
		local cross = vcross(a, expectVector(b))
		local angle = host.atan2f(vmag(cross), vdot(a, b))

		if axis and vdot(cross, axis) < 0 then
			return -angle
		end

		return angle
	end,
	FuzzyEq = function(a, b, eps)
		eps = type(eps) == "number" and eps or 1e-5
		local d = a - expectVector(b)

		return vdot(d, d) <= eps * eps * math.max(vdot(a, a), 1)
	end,
	Lerp = function(a, b, t)
		expectVector(b)
		return v3(lerp(a.x, b.x, t), lerp(a.y, b.y, t), lerp(a.z, b.z, t))
	end,
	Max = function(a, ...)
		for _, b in ipairs({ ... }) do
			a = vector.max(a, b)
		end

		return a
	end,
	Min = function(a, ...)
		for _, b in ipairs({ ... }) do
			a = vector.min(a, b)
		end

		return a
	end,
}

local vectorCache = {}
D.vectorCache = vectorCache

for key, f in pairs(vectorMethods) do
	vectorCache[key] = c(f, key)
end

host.vectormeta(seal({
	__type = "Vector3",
	__metatable = LOCKED,
	__namecall = host.namecall,
	__notmethod = function(_, name)
		error(name .. " is not a valid member of Vector3", 0)
	end,
	__index = function(v, key)
		if type(key) ~= "string" then
			error("\1invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
		end

		local m = vectorCache[key]

		if m then
			return perRead_(m)
		elseif key == "X" or key == "x" then
			return v.x
		elseif key == "Y" or key == "y" then
			return v.y
		elseif key == "Z" or key == "z" then
			return v.z
		elseif key == "Magnitude" or key == "magnitude" then
			return vmag(v)
		elseif key == "Unit" or key == "unit" then
			if vmag(v) == 0 then
				return v3(v.x / 0, v.y / 0, v.z / 0)
			end

			return vunit(v)
		end

		error(tostring(key) .. " is not a valid member of Vector3", 0)
	end,
	__newindex = function(_, key)
		if type(key) ~= "string" and type(key) ~= "number" then
			error("\1invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
		end

		error(tostring(key) .. " cannot be assigned to", 0)
	end,
}))

local normals = {
	[0] = v3(1, 0, 0),
	[1] = v3(0, 1, 0),
	[2] = v3(0, 0, 1),
	[3] = v3(-1, 0, 0),
	[4] = v3(0, -1, 0),
	[5] = v3(0, 0, -1),
}

local axes = { X = v3(1, 0, 0), Y = v3(0, 1, 0), Z = v3(0, 0, 1) }

local function fold(op)
	return function(a, ...)
		for _, b in ipairs({ ... }) do
			a = op(a, b)
		end

		return a
	end
end

local Vector3 = {
	new = c(function(x, y, z)
		return v3(num(x), num(y), num(z))
	end, "new"),
	zero = v3(0, 0, 0),
	one = v3(1, 1, 1),
	xAxis = v3(1, 0, 0),
	yAxis = v3(0, 1, 0),
	zAxis = v3(0, 0, 1),
	FromAxis = c(function(a)
		return axes[a.Name]
	end, "FromAxis"),
	FromNormalId = c(function(n)
		return normals[n.Value]
	end, "FromNormalId"),
	max = c(fold(vector.max), "max"),
	min = c(fold(vector.min), "min"),
}

Vector3.fromAxis, Vector3.fromNormalId =
	c(function(a)
		return axes[a.Name]
	end, "fromAxis"), c(function(n)
		return normals[n.Value]
	end, "fromNormalId")

D.Vector3 = Vector3

local vec2

local function v2d(v)
	return data[v]
end

local function v2arg(v, index)
	return v2d(expect(v, "Vector2", index or 2))
end

local function v2mag(d)
	return f32(math.sqrt(f32(f32(d.X * d.X) + f32(d.Y * d.Y))))
end

local function operand(v, kind, index)
	if typeof(v) ~= kind then
		error("\1invalid argument #" .. index .. " (" .. kind .. " expected, got " .. typeof(v) .. ")", 0)
	end

	return data[v]
end

local verbs = { mul = "multiply", div = "divide", idiv = "floor divide" }

local function v2op(op)
	local scaling = verbs[op]

	return function(a, b)
		if not scaling then
			local d, e = operand(a, "Vector2", 1), operand(b, "Vector2", 2)

			if op == "add" then
				return vec2(d.X + e.X, d.Y + e.Y)
			end

			return vec2(d.X - e.X, d.Y - e.Y)
		end

		local function parts(v)
			if typeof(v) == "Vector2" then
				local d = data[v]
				return d.X, d.Y
			end

			local n = tonumber(v)

			if not n then
				error("attempt to " .. scaling .. " a Vector2 with an incompatible value type or nil", 0)
			end

			n = f32(n)
			return n, n
		end

		local ax, ay = parts(a)
		local bx, by = parts(b)

		if op == "mul" then
			return vec2(ax * bx, ay * by)
		end

		local qx, qy

		if typeof(b) == "Vector2" then
			qx, qy = f32(ax / bx), f32(ay / by)
		else
			local inverse = f32(1 / bx)
			qx, qy = f32(ax * inverse), f32(ay * inverse)
		end

		if op == "div" then
			return vec2(qx, qy)
		end

		return vec2(math.floor(qx), math.floor(qy))
	end
end

local makeVec2

makeVec2 = kind("Vector2", {
	props = {
		X = field("X"),
		Y = field("Y"),
		x = field("X"),
		y = field("Y"),
		Magnitude = function(d)
			return v2mag(d)
		end,
		magnitude = function(d)
			return v2mag(d)
		end,
		Unit = function(d)
			local m = v2mag(d)
			local inv = f32(1 / m)

			return vec2(d.X * inv, d.Y * inv)
		end,
		unit = function(d)
			local inv = f32(1 / v2mag(d))
			return vec2(d.X * inv, d.Y * inv)
		end,
	},
	methods = {
		Abs = function(a)
			local d = v2d(a)
			return vec2(math.abs(d.X), math.abs(d.Y))
		end,
		Ceil = function(a)
			local d = v2d(a)
			return vec2(math.ceil(d.X), math.ceil(d.Y))
		end,
		Floor = function(a)
			local d = v2d(a)
			return vec2(math.floor(d.X), math.floor(d.Y))
		end,
		Sign = function(a)
			local d = v2d(a)
			return vec2(math.sign(d.X), math.sign(d.Y))
		end,
		Dot = function(a, b)
			local d, e = v2d(a), v2arg(b)
			return f32(f32(d.X * e.X) + f32(d.Y * e.Y))
		end,
		Cross = function(a, b)
			local d, e = v2d(a), v2arg(b)
			return f32(f32(d.X * e.Y) - f32(d.Y * e.X))
		end,
		Angle = function(a, b, signed)
			local d, e = v2d(a), v2arg(b)
			local cross = f32(f32(d.X * e.Y) - f32(d.Y * e.X))
			local angle = host.atan2f(cross, f32(f32(d.X * e.X) + f32(d.Y * e.Y)))

			return signed and angle or math.abs(angle)
		end,
		FuzzyEq = function(a, b, eps)
			eps = eps or 1e-5
			local d, e = v2d(a), v2arg(b)
			local dx, dy = d.X - e.X, d.Y - e.Y

			return dx * dx + dy * dy <= eps * eps * math.max(d.X * d.X + d.Y * d.Y, 1)
		end,
		Lerp = function(a, b, t)
			local d, e = v2d(a), v2arg(b)
			return vec2(lerp(d.X, e.X, t), lerp(d.Y, e.Y, t))
		end,
		Max = function(a, ...)
			local d = v2d(a)
			local x, y = d.X, d.Y

			for i, b in ipairs({ ... }) do
				local e = v2arg(b, i + 1)
				x, y = math.max(x, e.X), math.max(y, e.Y)
			end

			return vec2(x, y)
		end,
		Min = function(a, ...)
			local d = v2d(a)
			local x, y = d.X, d.Y

			for i, b in ipairs({ ... }) do
				local e = v2arg(b, i + 1)
				x, y = math.min(x, e.X), math.min(y, e.Y)
			end

			return vec2(x, y)
		end,
	},
	string = function(d)
		return text(d.X) .. ", " .. text(d.Y)
	end,
	eq = same("X", "Y"),
	meta = {
		__add = v2op("add"),
		__sub = v2op("sub"),
		__mul = v2op("mul"),
		__div = v2op("div"),
		__idiv = v2op("idiv"),
		__unm = function(a)
			local d = v2d(a)
			return vec2(-d.X, -d.Y)
		end,
	},
})

vec2 = function(x, y)
	return makeVec2({ X = f32(x), Y = f32(y) })
end

D.vec2 = vec2

D.Vector2 = {
	new = c(function(x, y)
		return vec2(num(x), num(y))
	end, "new"),
	zero = vec2(0, 0),
	one = vec2(1, 1),
	xAxis = vec2(1, 0),
	yAxis = vec2(0, 1),
	max = c(function(a, ...)
		for _, b in ipairs({ ... }) do
			a = a:Max(b)
		end

		return a
	end, "max"),
	min = c(function(a, ...)
		for _, b in ipairs({ ... }) do
			a = a:Min(b)
		end

		return a
	end, "min"),
}

local function round(n)
	if n >= 0 then
		return math.floor(n + 0.5)
	end

	return -math.floor(-n + 0.5)
end

local udim

local makeUDim = kind("UDim", {
	quoted = true,
	props = { Scale = field("Scale"), Offset = field("Offset") },
	string = function(d)
		return text(d.Scale) .. ", " .. string.format("%d", d.Offset)
	end,
	eq = same("Scale", "Offset"),
	meta = {
		__add = function(a, b)
			local d, e = operand(a, "UDim", 1), operand(b, "UDim", 2)
			return udim(d.Scale + e.Scale, d.Offset + e.Offset)
		end,
		__sub = function(a, b)
			local d, e = operand(a, "UDim", 1), operand(b, "UDim", 2)
			return udim(d.Scale - e.Scale, d.Offset - e.Offset)
		end,
		__unm = function(a)
			local d = data[a]
			return udim(-d.Scale, -d.Offset)
		end,
	},
})

udim = function(scale, offset)
	local whole = offset >= 0 and math.floor(offset) or math.ceil(offset)

	if not (whole >= -2147483648 and whole <= 2147483647) then
		whole = -2147483648
	end

	return makeUDim({ Scale = f32(scale), Offset = whole })
end

D.udim = udim

D.UDim = { new = c(function(s, o)
	return udim(num(s), num(o))
end, "new") }

local udim2

local function u2(d, op, e)
	local ax, ay, bx, by = data[d.X], data[d.Y], data[e.X], data[e.Y]

	return udim2(
		ax.Scale + op * bx.Scale,
		ax.Offset + op * bx.Offset,
		ay.Scale + op * by.Scale,
		ay.Offset + op * by.Offset
	)
end

local makeUDim2 = kind("UDim2", {
	props = { X = field("X"), Y = field("Y"), Width = field("X"), Height = field("Y") },
	methods = {
		Lerp = function(a, b, t)
			local d, e = data[a], data[expect(b, "UDim2", 2)]
			local ax, ay, bx, by = data[d.X], data[d.Y], data[e.X], data[e.Y]

			local function mix(p, q)
				return lerp(p, q, t)
			end

			return udim2(
				mix(ax.Scale, bx.Scale),
				round(mix(ax.Offset, bx.Offset)),
				mix(ay.Scale, by.Scale),
				round(mix(ay.Offset, by.Offset))
			)
		end,
	},
	string = function(d)
		return "{" .. tostring(d.X) .. "}, {" .. tostring(d.Y) .. "}"
	end,
	eq = function(a, b)
		return a.X == b.X and a.Y == b.Y
	end,
	meta = {
		__add = function(a, b)
			return u2(operand(a, "UDim2", 1), 1, operand(b, "UDim2", 2))
		end,
		__sub = function(a, b)
			return u2(operand(a, "UDim2", 1), -1, operand(b, "UDim2", 2))
		end,
		__unm = function(a)
			local d = data[a]
			local x, y = data[d.X], data[d.Y]

			return udim2(-x.Scale, -x.Offset, -y.Scale, -y.Offset)
		end,
	},
})

udim2 = function(a, b, c_, d)
	return makeUDim2({ X = udim(a, b), Y = udim(c_, d) })
end

D.udim2 = udim2

D.UDim2 = {
	new = c(function(a, b, c_, d)
		if typeof(a) == "UDim" then
			return makeUDim2({ X = a, Y = b })
		end

		return udim2(num(a), num(b), num(c_), num(d))
	end, "new"),
	fromScale = c(function(x, y)
		return udim2(num(x), 0, num(y), 0)
	end, "fromScale"),
	fromOffset = c(function(x, y)
		return udim2(0, num(x), 0, num(y))
	end, "fromOffset"),
}

local rect

local makeRect = kind("Rect", {
	quoted = true,
	props = {
		Min = field("Min"),
		Max = field("Max"),
		Width = function(d)
			return f32(data[d.Max].X - data[d.Min].X)
		end,
		Height = function(d)
			return f32(data[d.Max].Y - data[d.Min].Y)
		end,
	},
	string = function(d)
		return tostring(d.Min) .. ", " .. tostring(d.Max)
	end,
	eq = function(a, b)
		return a.Min == b.Min and a.Max == b.Max
	end,
})

rect = function(min, max)
	return makeRect({ Min = min, Max = max })
end

D.rect = rect

D.Rect = {
	new = c(function(a, b, c_, d)
		if typeof(a) == "Vector2" then
			return rect(a, b)
		end

		return rect(vec2(num(a), num(b)), vec2(num(c_), num(d)))
	end, "new"),
}

local color

local makeColor = kind("Color3", {
	props = { R = field("R"), G = field("G"), B = field("B"), r = field("R"), g = field("G"), b = field("B") },
	methods = {
		Lerp = function(a, b, t)
			local d, e = data[a], data[expect(b, "Color3", 2)]
			return color(lerp(d.R, e.R, t), lerp(d.G, e.G, t), lerp(d.B, e.B, t))
		end,
		ToHSV = function(a)
			local d = data[a]
			local r, g, b = d.R, d.G, d.B
			local high = math.max(r, g, b)

			if high == 0 then
				return 0, 0, high
			end

			local low = math.min(r, g, b)
			local s = f32(f32(high - low) / high)

			if s == 0 then
				return 0, s, high
			end

			local span = f32(high - low)
			local rn, gn, bn = f32(f32(high - r) / span), f32(f32(high - g) / span), f32(f32(high - b) / span)
			local h

			if r == high then
				h = g == low and f32(5 + bn) or f32(1 - gn)
			elseif g == high then
				h = b == low and f32(1 + rn) or f32(3 - bn)
			elseif r == low then
				h = f32(3 + gn)
			else
				h = f32(5 - rn)
			end

			return f32(h / 6), s, high
		end,
		ToHex = function(a)
			local d = data[a]

			local function byte(v)
				return math.clamp(round(v * 255), 0, 255)
			end

			return string.format("%02x%02x%02x", byte(d.R), byte(d.G), byte(d.B))
		end,
	},
	string = function(d)
		return string.format("%.6g, %.6g, %.6g", d.R, d.G, d.B)
	end,
	eq = same("R", "G", "B"),
})

color = function(r, g, b)
	return makeColor({ R = f32(r), G = f32(g), B = f32(b) })
end

D.color = color

local function fromHSV(h, s, v)
	h, s, v = math.clamp(f32(h), 0, 1), f32(s), f32(v)

	if s == 0 then
		return color(v, v, v)
	end

	local scaled = f32(f32(h - math.floor(h)) * 6)
	local i = math.floor(scaled)
	local f = f32(scaled - i)
	local p, q, t = f32(v * f32(1 - s)), f32(v * f32(1 - f32(s * f))), f32(v * f32(1 - f32(s * f32(1 - f))))
	local pick = { { v, t, p }, { q, v, p }, { p, v, t }, { p, q, v }, { t, p, v }, { v, p, q } }
	local out = pick[i % 6 + 1] or pick[1]

	return color(out[1], out[2], out[3])
end

D.Color3 = {
	new = c(function(r, g, b)
		return color(num(r), num(g), num(b))
	end, "new"),
	fromRGB = c(function(r, g, b)
		return color(num(r) / 255, num(g) / 255, num(b) / 255)
	end, "fromRGB"),
	fromHSV = c(fromHSV, "fromHSV"),
	fromHex = c(function(hex)
		hex = hex:gsub("#", "")

		if #hex == 3 then
			hex = hex:gsub(".", "%0%0")
		end

		return color(
			tonumber(hex:sub(1, 2), 16) / 255,
			tonumber(hex:sub(3, 4), 16) / 255,
			tonumber(hex:sub(5, 6), 16) / 255
		)
	end, "fromHex"),
	toHSV = c(function(v)
		return v:ToHSV()
	end, "toHSV"),
}

local cframe
local IDENTITY = { 1, 0, 0, 0, 1, 0, 0, 0, 1 }

local function d3(a, b, c_, x, y, z)
	return f32(f32(f32(a * x) + f32(b * y)) + f32(c_ * z))
end

local function matmul(a, b)
	local r = {}

	for i = 0, 2 do
		for j = 0, 2 do
			r[i * 3 + j + 1] = d3(a[i * 3 + 1], a[i * 3 + 2], a[i * 3 + 3], b[j + 1], b[j + 4], b[j + 7])
		end
	end

	return r
end

local function rotate(r, v)
	return v3(
		d3(r[1], r[2], r[3], v.x, v.y, v.z),
		d3(r[4], r[5], r[6], v.x, v.y, v.z),
		d3(r[7], r[8], r[9], v.x, v.y, v.z)
	)
end

local function transpose(r)
	return { r[1], r[4], r[7], r[2], r[5], r[8], r[3], r[6], r[9] }
end

local function columns(x, y, z)
	return { x.x, y.x, z.x, x.y, y.y, z.y, x.z, y.z, z.z }
end

local function rot(axis, angle)
	local si, co = sincos(f32(angle))

	if axis == "X" then
		return { 1, 0, 0, 0, co, -si, 0, si, co }
	elseif axis == "Y" then
		return { co, 0, si, 0, 1, 0, -si, 0, co }
	end

	return { co, -si, 0, si, co, 0, 0, 0, 1 }
end

local function quatToMatrix(x, y, z, w)
	x, y, z, w = f32(x), f32(y), f32(z), f32(w)
	local n = f32(f32(f32(x * x) + f32(y * y)) + f32(f32(z * z) + f32(w * w)))

	if x == 0 and y == 0 and z == 0 and w == 0 then
		return table.clone(IDENTITY)
	end

	if n < 1.1754943508222875e-38 then
		n = 0
	end

	local inv = f32(1 / f32(math.sqrt(n)))
	x, y, z, w = f32(x * inv), f32(y * inv), f32(z * inv), f32(w * inv)
	local xx, yy, zz = f32(x * x), f32(y * y), f32(z * z)
	local xy, xz, yz = f32(x * y), f32(x * z), f32(y * z)
	local wx, wy, wz = f32(w * x), f32(w * y), f32(w * z)

	return {
		f32(1 - f32(2 * f32(yy + zz))),
		f32(2 * f32(xy - wz)),
		f32(2 * f32(xz + wy)),
		f32(2 * f32(xy + wz)),
		f32(1 - f32(2 * f32(xx + zz))),
		f32(2 * f32(yz - wx)),
		f32(2 * f32(xz - wy)),
		f32(2 * f32(yz + wx)),
		f32(1 - f32(2 * f32(xx + yy))),
	}
end

local function matrixToQuat(r)
	local trace = f32(f32(r[1] + r[5]) + r[9])

	if trace > 0 then
		local s = f32(math.sqrt(f32(trace + 1)))
		local k = f32(0.5 / s)

		return f32(f32(r[8] - r[6]) * k), f32(f32(r[3] - r[7]) * k), f32(f32(r[4] - r[2]) * k), f32(s * 0.5)
	end

	local function at(i, j)
		return r[i * 3 + j + 1]
	end

	local i = at(1, 1) > at(0, 0) and 1 or 0

	if at(2, 2) > at(i, i) then
		i = 2
	end

	local j, k3 = (i + 1) % 3, (i + 2) % 3
	local first, second = math.min(j, k3), math.max(j, k3)
	local s = f32(math.sqrt(f32(f32(f32(1 + at(i, i)) - at(first, first)) - at(second, second))))
	local q = { 0, 0, 0, 0 }
	q[i + 1] = f32(s * 0.5)
	local k = f32(0.5 / s)
	q[4] = f32(f32(at(k3, j) - at(j, k3)) * k)
	q[j + 1] = f32(f32(at(j, i) + at(i, j)) * k)
	q[k3 + 1] = f32(f32(at(k3, i) + at(i, k3)) * k)

	return q[1], q[2], q[3], q[4]
end

local PARALLEL = f32(2.5e-13)

local function unit3(v)
	local inverse = f32(1 / f32(math.sqrt(vdot(v, v))))
	return v3(v.x * inverse, v.y * inverse, v.z * inverse)
end

local function look(from, direction, up)
	local f = unit3(direction)
	up = up or v3(0, 1, 0)
	local crossed = vcross(f, unit3(up))

	if f32(vdot(up, up)) < 1.17549435e-38 then
		crossed = v3(0 / 0, 0 / 0, 0 / 0)
	elseif vdot(crossed, crossed) < PARALLEL then
		crossed = vcross(f, v3(1, 0, 0))

		if vdot(crossed, crossed) < PARALLEL then
			crossed = vcross(f, v3(0, 1, 0))
		end
	end

	local right = unit3(crossed)
	local top = vcross(right, f)

	return cframe(from, columns(right, top, -f))
end

local function lookTarget(from, direction)
	local f = unit3(direction)
	local up = v3(0, 1, 0)
	local d = vdot(f, up)

	if math.abs(d) > f32(0.99) then
		up = v3(1, 0, 0)
		d = vdot(f, up)
	end

	local u = unit3(v3(f32(up.x - f32(f.x * d)), f32(up.y - f32(f.y * d)), f32(up.z - f32(f.z * d))))
	local z = -f
	local crossed = vcross(z, u)
	local x = unit3(-crossed)

	return cframe(from, columns(x, vcross(z, x), z))
end

local function sparse(a, b)
	local out = {}

	for i = 0, 2 do
		for j = 0, 2 do
			local total

			for k = 0, 2 do
				local p, q = a[i * 3 + k + 1], b[k * 3 + j + 1]

				if p and q then
					local term = p == true and q or q == true and p or f32(p * q)

					if total == nil then
						total = term
					else
						total = f32((total == true and 1 or total) + (term == true and 1 or term))
					end
				end
			end

			out[i * 3 + j + 1] = total == nil and false or total
		end
	end

	return out
end

local function elementary(axis, angle)
	local s, co = sincos(f32(angle))

	if axis == "X" then
		return { true, false, false, false, co, -s, false, s, co }
	elseif axis == "Y" then
		return { co, false, s, false, true, false, -s, false, co }
	end

	return { co, -s, false, s, co, false, false, false, true }
end

local function order(r, name)
	local out = sparse(
		sparse(elementary(name:sub(1, 1), r[name:sub(1, 1)]), elementary(name:sub(2, 2), r[name:sub(2, 2)])),
		elementary(name:sub(3, 3), r[name:sub(3, 3)])
	)

	for i = 1, 9 do
		local v = out[i]
		out[i] = v == true and 1 or v == false and 0 or v
	end

	return out
end

local HALF = f32(math.pi / 2)
local LOCK = f32(0.9999996)

local function atan(y, x)
	return host.atan2f(y, x)
end

local function asin(x)
	return (host.arc(x))
end

local function euler(r, name)
	local function at(i, j)
		return r[i * 3 + j + 1]
	end

	local middle = { XYZ = { 0, 2 }, YXZ = { 1, 2 }, ZXY = { 2, 1 }, XZY = { 0, 1 }, YZX = { 1, 0 }, ZYX = { 2, 0 } }
	local m = at(table.unpack(middle[name]))
	local open, low = m < LOCK, m > -LOCK

	if name == "XYZ" then
		if open and low then
			return atan(-at(1, 2), at(2, 2)), asin(m), atan(-at(0, 1), at(0, 0))
		elseif open then
			return -atan(at(1, 0), at(1, 1)), -HALF, 0
		end

		return atan(at(1, 0), at(1, 1)), HALF, 0
	elseif name == "YXZ" then
		if open and low then
			return asin(-m), atan(at(0, 2), at(2, 2)), atan(at(1, 0), at(1, 1))
		elseif open then
			return HALF, atan(at(0, 1), at(0, 0)), 0
		end

		return -HALF, atan(-at(0, 1), at(0, 0)), 0
	elseif name == "ZXY" then
		if open and low then
			return asin(m), atan(-at(2, 0), at(2, 2)), atan(-at(0, 1), at(1, 1))
		elseif open then
			return -HALF, 0, -atan(at(0, 2), at(0, 0))
		end

		return HALF, 0, atan(at(0, 2), at(0, 0))
	elseif name == "XZY" then
		if open and low then
			return atan(at(2, 1), at(1, 1)), atan(at(0, 2), at(0, 0)), asin(-m)
		elseif open then
			return atan(at(2, 0), at(2, 2)), 0, HALF
		end

		return atan(-at(2, 0), at(2, 2)), 0, -HALF
	elseif name == "YZX" then
		if open and low then
			return atan(-at(1, 2), at(1, 1)), atan(-at(2, 0), at(0, 0)), asin(m)
		elseif open then
			return 0, -atan(at(2, 1), at(2, 2)), -HALF
		end

		return 0, atan(at(2, 1), at(2, 2)), HALF
	end

	if open and low then
		return atan(at(2, 1), at(2, 2)), asin(-m), atan(at(1, 0), at(0, 0))
	elseif open then
		return 0, HALF, -atan(at(0, 1), at(0, 2))
	end

	return 0, -HALF, atan(-at(0, 1), -at(0, 2))
end

local function eulerXYZ(r)
	return euler(r, "XYZ")
end

local function eulerYXZ(r)
	return euler(r, "YXZ")
end

local function quatDot(a, b)
	return f32(f32(f32(a[1] * b[1]) + f32(a[2] * b[2])) + f32(f32(a[3] * b[3]) + f32(a[4] * b[4])))
end

local function cfd(v, index)
	return data[expect(v, "CFrame", index or 2)]
end

local function mul(a, b)
	return cframe(a.p + rotate(a.r, b.p), matmul(a.r, b.r))
end

local function inverse(d)
	local t = transpose(d.r)
	return cframe(v3(0, 0, 0) - rotate(t, d.p), t)
end

local function components(d)
	local r = d.r
	return d.p.x, d.p.y, d.p.z, r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9]
end

local function each(self, n, f, ...)
	if select("#", ...) == 0 then
		return f(data[self], n == 1 and v3(0, 0, 0) or cframe(v3(0, 0, 0)), 2)
	end

	local out = {}

	for i = 1, select("#", ...) do
		out[i] = f(data[self], (select(i, ...)), i + 1)
	end

	return table.unpack(out)
end

local makeCFrame = kind("CFrame", {
	props = {
		Position = field("p"),
		p = field("p"),
		X = function(d)
			return d.p.x
		end,
		Y = function(d)
			return d.p.y
		end,
		Z = function(d)
			return d.p.z
		end,
		x = function(d)
			return d.p.x
		end,
		y = function(d)
			return d.p.y
		end,
		z = function(d)
			return d.p.z
		end,
		RightVector = function(d)
			return v3(d.r[1], d.r[4], d.r[7])
		end,
		XVector = function(d)
			return v3(d.r[1], d.r[4], d.r[7])
		end,
		UpVector = function(d)
			return v3(d.r[2], d.r[5], d.r[8])
		end,
		YVector = function(d)
			return v3(d.r[2], d.r[5], d.r[8])
		end,
		ZVector = function(d)
			return v3(d.r[3], d.r[6], d.r[9])
		end,
		LookVector = function(d)
			return v3(-d.r[3], -d.r[6], -d.r[9])
		end,
		lookVector = function(d)
			return v3(-d.r[3], -d.r[6], -d.r[9])
		end,
		rightVector = function(d)
			return v3(d.r[1], d.r[4], d.r[7])
		end,
		upVector = function(d)
			return v3(d.r[2], d.r[5], d.r[8])
		end,
		Rotation = function(d)
			return cframe(v3(0, 0, 0), table.clone(d.r))
		end,
	},
	methods = {
		Inverse = function(a)
			return inverse(data[a])
		end,
		inverse = function(a)
			return inverse(data[a])
		end,
		GetComponents = function(a)
			return components(data[a])
		end,
		components = function(a)
			return components(data[a])
		end,
		Orthonormalize = function(a)
			local d = data[a]
			local c0, c1, c2 = v3(d.r[1], d.r[4], d.r[7]), v3(d.r[2], d.r[5], d.r[8]), v3(d.r[3], d.r[6], d.r[9])

			local function take(v, k, q)
				return v3(f32(v.x - f32(k * q.x)), f32(v.y - f32(k * q.y)), f32(v.z - f32(k * q.z)))
			end

			local q0 = unit3(c0)
			local q1 = unit3(take(c1, vdot(q0, c1), q0))
			local d0, d1 = vdot(q0, c2), vdot(q1, c2)

			local q2 = unit3(
				v3(
					f32(c2.x - f32(f32(d0 * q0.x) + f32(d1 * q1.x))),
					f32(c2.y - f32(f32(d0 * q0.y) + f32(d1 * q1.y))),
					f32(c2.z - f32(f32(d0 * q0.z) + f32(d1 * q1.z)))
				)
			)

			return cframe(d.p, columns(q0, q1, q2))
		end,
		Lerp = function(a, b, t)
			local d, e = data[a], cfd(b)
			t = f32(t)
			local p = v3(lerp(d.p.x, e.p.x, t), lerp(d.p.y, e.p.y, t), lerp(d.p.z, e.p.z, t))

			if t == 0 then
				return cframe(p, table.clone(d.r))
			elseif t == 1 then
				return cframe(p, table.clone(e.r))
			end

			local q0 = { matrixToQuat(d.r) }
			local q1 = { matrixToQuat(e.r) }
			local cosine = quatDot(q0, q1)

			if cosine < 0 then
				for i = 1, 4 do
					q1[i] = -q1[i]
				end

				cosine = -cosine
			end

			local out = {}

			if cosine > f32(0.99981) then
				local s = f32(1 - t)

				for i = 1, 4 do
					out[i] = f32(f32(q0[i] * s) + f32(q1[i] * t))
				end

				local k = f32(1 / f32(math.sqrt(quatDot(out, out))))

				for i = 1, 4 do
					out[i] = f32(out[i] * k)
				end
			else
				local sine = f32(math.sqrt(f32(1 - f32(cosine * cosine))))
				local _, omega = host.arc(cosine)
				local k = f32(1 / sine)
				local w0 = f32((host.sincos(f32(f32(1 - t) * omega))) * k)
				local w1 = f32((host.sincos(f32(t * omega))) * k)

				for i = 1, 4 do
					out[i] = f32(f32(q0[i] * w0) + f32(q1[i] * w1))
				end
			end

			return cframe(p, quatToMatrix(out[1], out[2], out[3], out[4]))
		end,
		ToWorldSpace = function(a, ...)
			return each(a, 0, function(d, v, i)
				return mul(d, cfd(v, i))
			end, ...)
		end,
		toWorldSpace = function(a, ...)
			return each(a, 0, function(d, v, i)
				return mul(d, cfd(v, i))
			end, ...)
		end,
		ToObjectSpace = function(a, ...)
			return each(a, 0, function(d, v, i)
				return mul(data[inverse(d)], cfd(v, i))
			end, ...)
		end,
		toObjectSpace = function(a, ...)
			return each(a, 0, function(d, v, i)
				return mul(data[inverse(d)], cfd(v, i))
			end, ...)
		end,
		PointToWorldSpace = function(a, ...)
			return each(a, 1, function(d, v, i)
				return d.p + rotate(d.r, expect(v, "Vector3", i))
			end, ...)
		end,
		pointToWorldSpace = function(a, ...)
			return each(a, 1, function(d, v, i)
				return d.p + rotate(d.r, expect(v, "Vector3", i))
			end, ...)
		end,
		PointToObjectSpace = function(a, ...)
			return each(a, 1, function(d, v, i)
				return rotate(transpose(d.r), expect(v, "Vector3", i) - d.p)
			end, ...)
		end,
		pointToObjectSpace = function(a, ...)
			return each(a, 1, function(d, v, i)
				return rotate(transpose(d.r), expect(v, "Vector3", i) - d.p)
			end, ...)
		end,
		VectorToWorldSpace = function(a, ...)
			return each(a, 1, function(d, v, i)
				return rotate(d.r, expect(v, "Vector3", i))
			end, ...)
		end,
		vectorToWorldSpace = function(a, ...)
			return each(a, 1, function(d, v, i)
				return rotate(d.r, expect(v, "Vector3", i))
			end, ...)
		end,
		VectorToObjectSpace = function(a, ...)
			return each(a, 1, function(d, v, i)
				return rotate(transpose(d.r), expect(v, "Vector3", i))
			end, ...)
		end,
		vectorToObjectSpace = function(a, ...)
			return each(a, 1, function(d, v, i)
				return rotate(transpose(d.r), expect(v, "Vector3", i))
			end, ...)
		end,
		ToEulerAnglesXYZ = function(a)
			return eulerXYZ(data[a].r)
		end,
		toEulerAnglesXYZ = function(a)
			return eulerXYZ(data[a].r)
		end,
		ToEulerAnglesYXZ = function(a)
			return eulerYXZ(data[a].r)
		end,
		ToOrientation = function(a)
			return eulerYXZ(data[a].r)
		end,
		ToEulerAngles = function(a, o)
			return euler(data[a].r, o and o.Name or "XYZ")
		end,
		ToAxisAngle = function(a)
			local r = data[a].r
			local cosine = math.clamp(f32(0.5 * f32(f32(f32(r[1] + r[5]) + r[9]) - 1)), -1, 1)
			local _, angle = host.arc(cosine)

			if angle == 0 then
				return v3(1, 0, 0), 0
			end

			if angle < f32(math.pi) then
				local skew = v3(f32(r[8] - r[6]), f32(r[3] - r[7]), f32(r[4] - r[2]))

				if skew == v3(0, 0, 0) then
					return skew, angle
				end

				return unit3(skew), angle
			end

			local d0, d1, d2 = r[1], r[5], r[9]

			local function root(a1, b1, c1)
				return f32(0.5 * f32(math.sqrt(f32(f32(f32(a1 - b1) - c1) + 1))))
			end

			if d0 >= d1 and d0 >= d2 then
				local x = root(d0, d1, d2)
				local half = f32(0.5 / x)

				return v3(x, f32(half * r[2]), f32(half * r[3])), angle
			elseif d1 > d0 and d1 >= d2 then
				local y = root(d1, d0, d2)
				local half = f32(0.5 / y)

				return v3(f32(half * r[2]), y, f32(half * r[6])), angle
			end

			local z = root(d2, d0, d1)
			local half = f32(0.5 / z)

			return v3(f32(half * r[3]), f32(half * r[6]), z), angle
		end,
		FuzzyEq = function(a, b, eps)
			eps = f32(math.abs(eps or 1e-5))
			local d, e = data[a], cfd(b)

			for _, axis in ipairs({ "x", "y", "z" }) do
				local own, other = d.p[axis], e.p[axis]
				local tolerance = f32(eps * f32(math.abs(own) + 1))

				local apart = f32(math.abs(f32(own - other)))

				if own ~= other and not (apart <= tolerance and apart < math.huge) then
					return false
				end
			end

			local sum = 0

			for i = 1, 9 do
				local delta = f32(d.r[i] - e.r[i])
				sum = f32(sum + f32(delta * delta))
			end

			return sum <= f32(2 * f32(eps * eps))
		end,
		AngleBetween = function(a, b)
			local m, n = data[a].r, cfd(b).r

			local function column(c)
				return (m[c] * n[c] + m[3 + c] * n[3 + c]) + m[6 + c] * n[6 + c]
			end

			local x = math.clamp((((column(1) + column(2)) + column(3)) - 1) / 2, -1, 1)
			return math.atan2(math.sqrt(1 - x * x), x)
		end,
	},
	string = function(d)
		local out = { components(d) }

		for i, v in ipairs(out) do
			out[i] = v ~= v and "NAN" or text(v)
		end

		return table.concat(out, ", ")
	end,
	eq = function(a, b)
		local x, y = { components(a) }, { components(b) }

		for i = 1, 12 do
			if x[i] ~= y[i] then
				return false
			end
		end

		return true
	end,
	meta = {
		__mul = function(a, b)
			local d = operand(a, "CFrame", 1)
			local kind = typeof(b)

			if kind == "Vector3" then
				return d.p + rotate(d.r, b)
			end

			if kind ~= "CFrame" then
				error("\1invalid argument #2 (Vector3 expected, got " .. kind .. ")", 0)
			end

			return mul(d, data[b])
		end,
		__add = function(a, b)
			local d = operand(a, "CFrame", 1)

			if typeof(b) ~= "Vector3" then
				error("\1invalid argument #2 (Vector3 expected, got " .. typeof(b) .. ")", 0)
			end

			return cframe(d.p + b, d.r)
		end,
		__sub = function(a, b)
			local d = operand(a, "CFrame", 1)

			if typeof(b) ~= "Vector3" then
				error("\1invalid argument #2 (Vector3 expected, got " .. typeof(b) .. ")", 0)
			end

			return cframe(d.p - b, d.r)
		end,
	},
})

cframe = function(p, r)
	return makeCFrame({ p = p, r = r or table.clone(IDENTITY) })
end

D.cframe = cframe

function D.storedCFrame(value, tolerance)
	local d = data[value]
	local r = d.r
	local c0, c1, c2 = v3(r[1], r[4], r[7]), v3(r[2], r[5], r[8]), v3(r[3], r[6], r[9])

	local function off(a, b, want)
		return math.abs(f32(vdot(a, b) - want)) > tolerance
	end

	if
		not (off(c0, c0, 1) or off(c1, c1, 1) or off(c2, c2, 1) or off(c0, c1, 0) or off(c0, c2, 0) or off(c1, c2, 0))
	then
		return value
	end

	local made = value:Orthonormalize()

	for _, x in ipairs(data[made].r) do
		if x ~= x or math.abs(x) == math.huge then
			return cframe(d.p)
		end
	end

	return made
end

function D.attachmentCFrame(value)
	local d = data[value]
	local r = d.r
	local c0, c1 = v3(r[1], r[4], r[7]), v3(r[2], r[5], r[8])
	local x = unit3(c0)
	local along = vdot(x, c1)
	local y = unit3(v3(f32(c1.x - f32(along * x.x)), f32(c1.y - f32(along * x.y)), f32(c1.z - f32(along * x.z))))
	local z = vcross(x, y)

	return cframe(d.p, columns(x, y, z))
end

local function angles(x, y, z, name)
	return cframe(v3(0, 0, 0), order({ X = x, Y = y, Z = z }, name))
end

D.CFrame = {
	new = c(function(...)
		local n = select("#", ...)
		local a, b = ...

		if n == 0 then
			return cframe(v3(0, 0, 0))
		elseif typeof(a) == "Vector3" then
			if typeof(b) == "Vector3" then
				if vmag(b - a) == 0 then
					return cframe(a)
				end

				return lookTarget(a, b - a)
			end

			return cframe(a)
		end

		local t = { ... }

		for i = 1, n do
			t[i] = num(t[i])
		end

		if n == 7 then
			return cframe(v3(t[1], t[2], t[3]), quatToMatrix(t[4], t[5], t[6], t[7]))
		elseif n == 12 then
			return cframe(
				v3(t[1], t[2], t[3]),
				{ f32(t[4]), f32(t[5]), f32(t[6]), f32(t[7]), f32(t[8]), f32(t[9]), f32(t[10]), f32(t[11]), f32(t[12]) }
			)
		end

		return cframe(v3(t[1] or 0, t[2] or 0, t[3] or 0))
	end, "new"),
	identity = cframe(v3(0, 0, 0)),
	Angles = c(function(x, y, z)
		return angles(num(x), num(y), num(z), "XYZ")
	end, "Angles"),
	fromEulerAnglesXYZ = c(function(x, y, z)
		return angles(num(x), num(y), num(z), "XYZ")
	end, "fromEulerAnglesXYZ"),
	fromEulerAnglesYXZ = c(function(x, y, z)
		return angles(num(x), num(y), num(z), "YXZ")
	end, "fromEulerAnglesYXZ"),
	fromOrientation = c(function(x, y, z)
		return angles(num(x), num(y), num(z), "YXZ")
	end, "fromOrientation"),
	fromEulerAngles = c(function(x, y, z, o)
		return angles(num(x), num(y), num(z), o and o.Name or "XYZ")
	end, "fromEulerAngles"),
	fromAxisAngle = c(function(axis, angle)
		local u = vunit(axis)
		local si, co = sincos(f32(angle))
		local t = f32(1 - co)
		local x, y, z = u.x, u.y, u.z

		local function m(a, b)
			return f32(f32(a * b) * t)
		end

		return cframe(v3(0, 0, 0), {
			f32(m(x, x) + co),
			f32(m(x, y) - f32(z * si)),
			f32(m(x, z) + f32(y * si)),
			f32(m(x, y) + f32(z * si)),
			f32(m(y, y) + co),
			f32(m(y, z) - f32(x * si)),
			f32(m(x, z) - f32(y * si)),
			f32(m(y, z) + f32(x * si)),
			f32(m(z, z) + co),
		})
	end, "fromAxisAngle"),
	lookAt = c(function(at, target, up)
		return look(at, target - at, up)
	end, "lookAt"),
	lookAlong = c(function(at, direction, up)
		return look(at, direction, up)
	end, "lookAlong"),
	fromMatrix = c(function(pos, x, y, z)
		if not z then
			z = vcross(x, y)
			local length = math.sqrt(vdot(z, z))

			if length > 1e-6 and length < math.huge then
				z = vunit(z)
			end
		end

		return cframe(pos, columns(x, y, z))
	end, "fromMatrix"),
	fromRotationBetweenVectors = c(function(from, to)
		local length = f32(math.sqrt(f32(vdot(from, from) * vdot(to, to))))
		local w = f32(length + vdot(from, to))
		local q

		if w < f32(f32(1e-5) * length) then
			local axis = math.abs(from.x) <= math.abs(from.y) and v3(0, -from.z, from.y) or v3(-from.z, 0, from.x)
			q = { axis.x, axis.y, axis.z, 0 }
		else
			local crossed = vcross(from, to)
			q = { crossed.x, crossed.y, crossed.z, w }
		end

		local k = f32(1 / f32(math.sqrt(quatDot(q, q))))
		return cframe(v3(0, 0, 0), quatToMatrix(f32(q[1] * k), f32(q[2] * k), f32(q[3] * k), f32(q[4] * k)))
	end, "fromRotationBetweenVectors"),
}

local controlPoint

local makePoint = kind("Path2DControlPoint", {
	quoted = true,
	props = { Position = field("Position"), LeftTangent = field("LeftTangent"), RightTangent = field("RightTangent") },
	string = function(d)
		return "Path2DControlPoint { Position = "
			.. tostring(d.Position)
			.. ", LeftTangent = "
			.. tostring(d.LeftTangent)
			.. ", RightTangent = "
			.. tostring(d.RightTangent)
			.. " }"
	end,
	eq = function(a, b)
		return a.Position == b.Position and a.LeftTangent == b.LeftTangent and a.RightTangent == b.RightTangent
	end,
	meta = {
		__newindex = function(self, key, value)
			if type(key) ~= "string" and type(key) ~= "number" then
				error("invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
			end

			if key ~= "Position" and key ~= "LeftTangent" and key ~= "RightTangent" then
				error(tostring(key) .. " is not a valid member of Path2DControlPoint", 0)
			end

			if typeof(value) ~= "UDim2" then
				error("\1invalid argument #3 (UDim2 expected, got " .. typeof(value) .. ")", 0)
			end

			data[self][key] = value
		end,
	},
})

controlPoint = function(position, left, right)
	return makePoint({
		Position = position or udim2(0, 0, 0, 0),
		LeftTangent = left or udim2(0, 0, 0, 0),
		RightTangent = right or udim2(0, 0, 0, 0),
	})
end

D.copyPoint = function(d)
	return controlPoint(d.Position, d.LeftTangent, d.RightTangent)
end

D.Path2DControlPoint = {
	new = c(function(...)
		local n = select("#", ...)

		if n == 2 or n > 3 then
			error("Trying to create a Path2DControlPoint with wrong number of arguments", 0)
		end

		for i = 1, n do
			local v = select(i, ...)

			if typeof(v) ~= "UDim2" then
				error("\1invalid argument #" .. i .. " to 'new' (UDim2 expected, got " .. typeof(v) .. ")", 0)
			end
		end

		return controlPoint(...)
	end, "new"),
}

local makeRandom
local draw = host.rngdraw

local function newRandom(seed)
	return makeRandom({ state = host.rng(seed) })
end

local function unit(d)
	local low = draw(d.state)
	local high = draw(d.state)

	return (high * 4294967296 + low) * 2 ^ -64
end

local function between(d, min, max)
	local span = max - min + 1
	local r = draw(d.state)
	local low, high = r % 65536, r // 65536

	return min + (high * span + (low * span) // 65536) // 65536
end

local function toInt64(x)
	if x ~= x or x >= 2 ^ 63 or x < -2 ^ 63 then
		return -2 ^ 63
	end

	return x >= 0 and math.floor(x) or -math.floor(-x)
end

local function mul32(a, b)
	local a1, a0 = a // 65536, a % 65536
	local b1, b0 = b // 65536, b % 65536
	local low = a0 * b0
	local mid = a1 * b0 + a0 * b1
	local high = a1 * b1
	local midLow = mid % 65536
	local carry = (low + midLow * 65536) // 4294967296
	local lo = (low + midLow * 65536) % 4294967296
	local hi = high + mid // 65536 + carry

	return hi, lo
end

local function words(n)
	local hi = math.floor(n / 4294967296)
	local lo = n - hi * 4294967296

	return hi % 4294967296, lo
end

local function wide(d, min, max)
	local r1, r2 = draw(d.state), draw(d.state)
	local maxHi, maxLo = words(max)
	local minHi, minLo = words(min)
	local nlo = maxLo - minLo + 1
	local nhi = maxHi - minHi

	if nlo < 0 then
		nlo += 4294967296
		nhi -= 1
	elseif nlo >= 4294967296 then
		nlo -= 4294967296
		nhi += 1
	end

	nhi %= 4294967296

	if nhi == 0 and nlo == 0 then
		nhi = 4294967296
	end

	local hi, lo = mul32(r2, nhi)
	local _, extra1 = 0, (select(1, mul32(r2, nlo)))
	local extra2 = (select(1, mul32(r1, nhi)))
	lo = lo + extra1 + extra2
	hi = hi + lo // 4294967296
	lo = lo % 4294967296
	lo = lo + minLo
	hi = (hi + minHi + lo // 4294967296) % 4294967296
	lo = lo % 4294967296

	if hi >= 2147483648 then
		hi -= 4294967296
	end

	return hi * 4294967296 + lo
end

makeRandom = kind("Random", {
	methods = {
		NextInteger = function(self, min, max)
			min, max = toInt64(min), toInt64(max)

			if max < min then
				min, max = max, min
			end

			if max - min + 1 <= 4294967294 then
				return between(data[self], min, max)
			end

			return wide(data[self], min, max)
		end,
		NextNumber = function(self, min, max)
			local u = unit(data[self])

			if min == nil then
				return u
			end

			if max < min then
				min, max = max, min
			end

			return min * (1 - u) + max * u
		end,
		NextUnitVector = function(self)
			local d = data[self]
			local phi = f32(f32(draw(d.state) / 4294967296) * f32(2 * math.pi))
			local z = f32(f32(f32(draw(d.state) / 4294967296) * 2) - 1)
			local r = f32(math.sqrt(f32(1 - f32(z * z))))

			return v3(f32(r * f32(math.cos(phi))), f32(r * f32(math.sin(phi))), z)
		end,
		Shuffle = function(self, list)
			local d = data[self]

			if table.isfrozen(list) then
				error("attempt to modify a readonly table", 0)
			end

			local n = #list

			for key in pairs(list) do
				if type(key) == "number" and key > n then
					error(
						"Attempted to shuffle table containing nil values. This is not allowed because the table length may change.",
						0
					)
				end
			end

			for i = 1, n do
				if list[i] == nil then
					error(
						"Attempted to shuffle table containing nil values. This is not allowed because the table length may change.",
						0
					)
				end
			end

			for i = #list, 2, -1 do
				local j = between(d, 1, i)
				list[i], list[j] = list[j], list[i]
			end
		end,
		Clone = function(self)
			return makeRandom({ state = host.rngclone(data[self].state) })
		end,
	},
	eq = function(a, b)
		local x, y = host.rngclone(a.state), host.rngclone(b.state)

		for _ = 1, 4 do
			if
				makeRandom({ state = x }):NextInteger(0, 2147483646)
				~= makeRandom({ state = y }):NextInteger(0, 2147483646)
			then
				return false
			end
		end

		return true
	end,
	string = function()
		return "Random"
	end,
})

local entropy = math.floor(os.time() * 1000) % 2 ^ 48

D.Random = {
	new = c(function(...)
		local seed = ...

		if seed == nil then
			entropy = (entropy * 31 + 12345) % 2 ^ 48
			seed = entropy
		elseif type(seed) == "string" and tonumber(seed) then
			seed = tonumber(seed)
		elseif type(seed) ~= "number" then
			error("\1invalid argument #1 to 'new' (number expected, got " .. typeof(seed) .. ")", 0)
		end

		if seed ~= seed then
			return newRandom(seed)
		elseif math.abs(seed) >= 2 ^ 53 then
			seed = 0
		end

		return newRandom(seed >= 0 and math.floor(seed) or -math.floor(-seed))
	end, "new"),
}

local makeRange = kind("NumberRange", {
	props = { Min = field("Min"), Max = field("Max") },
	string = function(d)
		return string.format("%.6g %.6g ", d.Min, d.Max)
	end,
	eq = same("Min", "Max"),
})

D.NumberRange = {
	new = c(function(a, b)
		if type(a) == "number" and type(b) == "number" and f32(b) < f32(a) then
			error("NumberRange: invalid range", 0)
		end

		return makeRange({ Min = f32(a), Max = f32(b or a) })
	end, "new"),
}

local makeNumberKey = kind("NumberSequenceKeypoint", {
	props = { Time = field("Time"), Value = field("Value"), Envelope = field("Envelope") },
	string = function(d)
		return string.format("%.6g %.6g %.6g ", d.Time, d.Value, d.Envelope)
	end,
	eq = same("Time", "Value", "Envelope"),
})

D.NumberSequenceKeypoint = {
	new = c(function(t, v, e)
		return makeNumberKey({ Time = f32(t), Value = f32(v), Envelope = f32(e or 0) })
	end, "new"),
}

local makeNumberSequence = kind("NumberSequence", {
	props = {
		Keypoints = function(d)
			return table.clone(d.Keypoints)
		end,
	},
	string = function(d)
		local out = {}

		for _, k in ipairs(d.Keypoints) do
			out[#out + 1] = tostring(k)
		end

		return table.concat(out)
	end,
})

local function keypoints(name, list, one)
	if #list > 20 then
		error(name .. ".new(): table is too long.", 0)
	end

	for i, key in ipairs(list) do
		if typeof(key) ~= name .. "Keypoint" then
			error(name .. ".new(): expected '" .. name .. "Keypoint' at index " .. i .. one, 0)
		end
	end

	if #list < 2 then
		error(name .. ": requires at least 2 keypoints", 0)
	end

	for i = 2, #list do
		if list[i].Time < list[i - 1].Time then
			error(name .. ": all keypoints must be ordered by time", 0)
		end
	end

	if math.abs(list[1].Time) > f32(1e-4) then
		error(name .. " must start at time=0.0", 0)
	end

	if math.abs(list[#list].Time - 1) >= f32(1e-4) then
		error(name .. " must end at time=1.0", 0)
	end

	local kept = table.clone(list)

	for index, time in pairs({ [1] = 0, [#kept] = 1 }) do
		local key = kept[index]

		if key.Time ~= time then
			if name == "NumberSequence" then
				kept[index] = D.NumberSequenceKeypoint.new(time, key.Value, key.Envelope)
			else
				kept[index] = D.ColorSequenceKeypoint.new(time, key.Value)
			end
		end
	end

	return kept
end

D.NumberSequence = {
	new = c(function(a, b)
		if type(a) == "table" then
			return makeNumberSequence({ Keypoints = keypoints("NumberSequence", a, "") })
		end

		return makeNumberSequence({
			Keypoints = { D.NumberSequenceKeypoint.new(0, a), D.NumberSequenceKeypoint.new(1, b or a) },
		})
	end, "new"),
}

local makeColorKey = kind("ColorSequenceKeypoint", {
	props = { Time = field("Time"), Value = field("Value") },
	string = function(d)
		return string.format("%.6g %.6g %.6g %.6g 0 ", d.Time, d.Value.R, d.Value.G, d.Value.B)
	end,
})

D.ColorSequenceKeypoint = { new = c(function(t, v)
	return makeColorKey({ Time = f32(t), Value = v })
end, "new") }

local makeColorSequence = kind("ColorSequence", {
	props = {
		Keypoints = function(d)
			return table.clone(d.Keypoints)
		end,
	},
	string = function(d)
		local out = {}

		for _, k in ipairs(d.Keypoints) do
			out[#out + 1] = tostring(k)
		end

		return table.concat(out)
	end,
})

D.ColorSequence = {
	new = c(function(a, b)
		if type(a) == "table" then
			return makeColorSequence({ Keypoints = keypoints("ColorSequence", a, ".") })
		end

		return makeColorSequence({
			Keypoints = { D.ColorSequenceKeypoint.new(0, a), D.ColorSequenceKeypoint.new(1, b or a) },
		})
	end, "new"),
}

local function ctext(n)
	if n ~= n then
		return string.byte(string.pack(">d", n), 1) >= 128 and "-nan(ind)" or "nan"
	elseif n == math.huge or n == -math.huge then
		return text(n)
	end

	return string.format("%g", n)
end

D.ctext = ctext

local function easing(name)
	return function(d)
		if d[name] == false then
			error("Invalid value for enum " .. name, 0)
		end

		return d[name]
	end
end

local makeTween = kind("TweenInfo", {
	props = {
		Time = field("Time"),
		EasingStyle = easing("EasingStyle"),
		EasingDirection = easing("EasingDirection"),
		RepeatCount = field("RepeatCount"),
		Reverses = field("Reverses"),
		DelayTime = field("DelayTime"),
	},
	string = function(d)
		return "Time:"
			.. ctext(d.Time)
			.. " DelayTime:"
			.. ctext(d.DelayTime)
			.. " RepeatCount:"
			.. tostring(d.RepeatCount)
			.. " Reverses:"
			.. (d.Reverses and "True" or "False")
			.. " EasingDirection:"
			.. (d.EasingDirection and d.EasingDirection.Name or "")
			.. " EasingStyle:"
			.. (d.EasingStyle and d.EasingStyle.Name or "")
	end,
})

D.makeTweenInfo = makeTween

D.TweenInfo = {
	new = c(function(...)
		local time, style, direction, count, reverses, delay = ...
		local given = select("#", ...)

		if given >= 1 and type(time) ~= "number" then
			error("TweenInfo.new first argument expects a number for time.", 0)
		end

		local function member(value, enum, which)
			local found

			if typeof(value) == "EnumItem" and tostring(value.EnumType) == enum then
				found = value
			elseif type(value) == "number" and value >= 0 then
				for _, item in ipairs(D.Enum[enum]:GetEnumItems()) do
					if item.Value == math.floor(value) then
						found = item
					end
				end
			end

			if not found then
				error("TweenInfo.new " .. which .. " argument expects Enum." .. enum .. " input", 0)
			end

			return found
		end

		if given >= 2 then
			style = member(style, "EasingStyle", "second")

			if style.Name == "Spring" or style.Name == "Bezier" then
				error("TweenInfo.new does not support Enum.EasingStyle.Spring or Enum.EasingStyle.Bezier", 0)
			end
		end

		if given >= 3 then
			direction = member(direction, "EasingDirection", "third")
		end

		if given >= 4 and type(count) ~= "number" then
			error("TweenInfo.new fourth arg should be a number for RepeatCount.", 0)
		end

		if given >= 5 and type(reverses) ~= "boolean" then
			error("TweenInfo.new fifth arg should be a boolean for Reverses.", 0)
		end

		if given >= 6 and type(delay) ~= "number" then
			error("TweenInfo.new sixth arg should be a number for DelayTime.", 0)
		end

		local repeats = tonumber(count) or 0

		if repeats ~= repeats or repeats >= 2 ^ 31 or repeats < -2 ^ 31 then
			repeats = -2147483648
		else
			repeats = repeats >= 0 and math.floor(repeats) or -math.floor(-repeats)
		end

		return makeTween({
			Time = f32(time or 1),
			EasingStyle = style or D.enum("EasingStyle", "Quad"),
			EasingDirection = direction or D.enum("EasingDirection", "Out"),
			RepeatCount = repeats,
			Reverses = reverses or false,
			DelayTime = f32(delay or 0),
		})
	end, "new"),
}

local function flatten(list, value, limit)
	local open = {}

	local function add(entry, level)
		if typeof(entry) == "Instance" then
			list[#list + 1] = entry
			return nil
		elseif type(entry) ~= "table" then
			return "Invalid value type; table must only contain Instances and other tables"
		elseif open[entry] then
			return "Tables cannot be cyclic"
		elseif level > limit then
			return "Tables are too deeply nested"
		end

		open[entry] = true

		for i = 1, #entry do
			local inner = entry[i]

			if inner ~= nil then
				local problem = add(inner, level + 1)

				if problem then
					return problem
				end
			end
		end

		open[entry] = nil
		return nil
	end

	return add(value, 1)
end

local function bag(name, defaults, methods, shown)
	local meta = { __type = name, __metatable = LOCKED }
	local cached = {}

	for key, f in pairs(methods or {}) do
		cached[key] = c(function(...)
			local self = ...

			if select("#", ...) == 0 then
				error("\1missing argument #1 to '" .. key .. "' (" .. name .. " expected)", 0)
			end

			if typeof(self) ~= name then
				error(
					"\1invalid argument #1 to '" .. key .. "' (" .. name .. " expected, got " .. typeof(self) .. ")",
					0
				)
			end

			return f(self, ...)
		end, key)
	end

	meta.__index = function(self, key)
		local d = data[self]

		if cached[key] then
			return cached[key]
		end

		if defaults[key] == nil then
			D.missingRead(name, key)
		end

		local v = d[key]

		if v == nil and (key == "ExcludeInstances" or key == "IncludeInstances") then
			return nil
		end

		if v == nil then
			local fallback = defaults[key]

			if type(fallback) == "function" then
				v = fallback()
				d[key] = v

				if type(v) == "table" and name ~= "CatalogSearchParams" then
					return table.clone(v)
				end

				return v
			end

			return fallback
		end

		if
			type(v) == "table"
			and (key == "FilterDescendantsInstances" or key == "ExcludeInstances" or key == "IncludeInstances")
		then
			return table.clone(v)
		end

		return v
	end

	meta.__newindex = function(self, key, value)
		if defaults[key] == nil then
			D.missingWrite(name, key)
		end

		if key == "FilterDescendantsInstances" or key == "ExcludeInstances" or key == "IncludeInstances" then
			if value == nil and key ~= "FilterDescendantsInstances" then
				data[self][key] = nil
				return
			end

			local list = {}

			local problem = type(value) ~= "table" and "Invalid value type; expected a table"
				or flatten(list, value, 297)

			data[self][key] = list

			if problem then
				error(problem, 0)
			end

			return
		end

		local default = defaults[key]

		if type(default) == "boolean" then
			value = not not value
		elseif key == "CollisionGroup" then
			if type(value) ~= "string" and type(value) ~= "number" then
				error("invalid argument #3 (string expected, got " .. typeof(value) .. ")", 0)
			end

			value = tostring(value)
		elseif key == "FilterType" then
			if typeof(value) ~= "EnumItem" then
				error("Invalid value for enum 'RaycastFilterType'", 0)
			elseif tostring(value.EnumType) ~= "RaycastFilterType" then
				error("Invalid type '" .. tostring(value.EnumType) .. "' for enum 'RaycastFilterType'", 0)
			end
		elseif key == "MaxParts" then
			local n = (type(value) == "number" or type(value) == "string") and tonumber(value) or 0

			if n ~= n or n >= 2 ^ 31 or n < -2 ^ 31 then
				value = -2147483648
			else
				value = n < 0 and math.ceil(n) or math.floor(n)
			end
		elseif name == "CatalogSearchParams" and type(default) == "number" then
			local n = (type(value) == "number" or type(value) == "string") and tonumber(value)

			if not n then
				error("invalid argument #3 (number expected, got " .. typeof(value) .. ")", 0)
			end

			value = n

			if key == "CreatorId" then
				value = n ~= n and -9223372036854775808 or n >= 0 and math.floor(n) or math.ceil(n)
			else
				value = (value ~= value or value >= 2 ^ 31 or value < -2 ^ 31) and -2147483648
					or value >= 0 and math.floor(value)
					or math.ceil(value)
			end
		elseif type(default) == "number" then
			local n = (type(value) == "number" or type(value) == "string") and tonumber(value)

			if not n then
				error("invalid argument #3 (number expected, got " .. typeof(value) .. ")", 0)
			end

			n = f32(n)

			local function shown(x)
				if x ~= x then
					return "-nan(ind)"
				elseif x == math.huge then
					return "inf"
				elseif x == -math.huge then
					return "-inf"
				end

				return string.format("%f", x)
			end

			local finite = n == n and math.abs(n) ~= math.huge

			if key == "Margin" and not (finite and n >= 0) then
				error("Margin must be finite and greater than or equal to 0, got " .. shown(n), 0)
			elseif key == "SizeGradient" and not (finite and n >= -1) then
				error("SizeGradient must be finite and greater than or equal to -1, got " .. shown(n), 0)
			elseif key == "Tolerance" and not (n >= 0 and n <= 0.05 + 1e-6) then
				error("Tolerance outside bounds: Expected 0 - 0.050000, got " .. shown(n), 0)
			end

			value = n
		end

		data[self][key] = value
	end

	meta.__tostring = function(self)
		if name == "CatalogSearchParams" then
			local function read(key)
				local value = data[self][key]

				if value == nil then
					value = defaults[key]

					if type(value) == "function" then
						value = value()
					end
				end

				return value
			end

			local out = {}

			for _, key in ipairs({
				"SearchKeyword",
				"MinPrice",
				"MaxPrice",
				"CategoryFilter",
				"SortType",
				"SortAggregation",
				"SalesTypeFilter",
				"CreatorName",
				"Limit",
				"CreatorId",
				"CreatorType",
				"BundleTypes",
				"AssetTypes",
				"IncludeOffSale",
			}) do
				local value = read(key)

				if
					not ((key == "MinPrice" or key == "CreatorId") and value == 0)
					and not (key == "MaxPrice" and value == 2147483647)
				then
					if type(value) == "table" then
						local items = {}

						for _, entry in ipairs(value) do
							items[#items + 1] = tostring(typeof(entry) == "EnumItem" and entry.Value or entry)
						end

						value = table.concat(items, ",")
					elseif typeof(value) == "EnumItem" then
						value = value.Name
					end

					out[#out + 1] = key .. "=" .. tostring(value)
				end
			end

			return name .. "{" .. table.concat(out, ", ") .. "}"
		end

		if not shown then
			return name
		end

		local out = {}

		for _, key in ipairs(shown) do
			local value = data[self][key]

			if value == nil then
				value = defaults[key]
			end

			if key == "FilterDescendantsInstances" then
				local names = {}

				for _, instance in ipairs(type(value) == "table" and value or {}) do
					names[#names + 1] = tostring(instance)
				end

				value = #names > 1 and "{" .. #names .. " instances...}" or "{" .. table.concat(names, ", ") .. "}"
			end

			out[#out + 1] = key .. "=" .. (type(value) == "number" and text(value) or tostring(value))
		end

		return name .. "{" .. table.concat(out, ", ") .. "}"
	end

	meta.__eq = function(a, b)
		if typeof(b) ~= name then
			return false
		end

		local function effective(self, key)
			local value = data[self][key]

			if value == nil then
				value = defaults[key]

				if type(value) == "function" then
					value = value()
					data[self][key] = value
				end
			end

			return value
		end

		local keys = {}

		for key in pairs(defaults) do
			keys[key] = true
		end

		for key in pairs(data[a]) do
			keys[key] = true
		end

		for key in pairs(data[b]) do
			keys[key] = true
		end

		for key in keys do
			local x, y = effective(a, key), effective(b, key)

			if key == "FilterDescendantsInstances" or key == "ExcludeInstances" or key == "IncludeInstances" then
				local x, y = type(x) == "table" and x or {}, type(y) == "table" and y or {}

				if #x ~= #y then
					return false
				end

				for index = 1, #x do
					if x[index] ~= y[index] then
						return false
					end
				end
			elseif x ~= y then
				return false
			end
		end

		return true
	end

	seal(meta)

	return function(initial)
		local ud = host.userdata(meta)
		data[ud] = initial or {}

		return ud
	end
end

D.bag = bag

local function addToFilter(self, added)
	local list = table.clone(self.FilterDescendantsInstances)

	if type(added) ~= "table" and typeof(added) ~= "Instance" then
		error("Expected a table or Instance", 0)
	end

	local problem = flatten(list, added, 298)
	data[self].FilterDescendantsInstances = list

	if problem then
		error(problem, 0)
	end
end

local raycast = bag("RaycastParams", {
	FilterDescendantsInstances = function()
		return {}
	end,
	FilterType = function()
		return D.enum("RaycastFilterType", "Exclude")
	end,
	IgnoreWater = false,
	CollisionGroup = "Default",
	RespectCanCollide = false,
	BruteForceAllSlow = false,
	Margin = 0,
	SizeGradient = 0,
	ExcludeInstances = function()
		return {}
	end,
	IncludeInstances = function()
		return {}
	end,
}, { AddToFilter = addToFilter }, {
	"IgnoreWater",
	"Margin",
	"SizeGradient",
	"BruteForceAllSlow",
	"RespectCanCollide",
	"CollisionGroup",
	"FilterDescendantsInstances",
})

D.RaycastParams = { new = c(function()
	return raycast()
end, "new") }

local overlap = bag("OverlapParams", {
	FilterDescendantsInstances = function()
		return {}
	end,
	FilterType = function()
		return D.enum("RaycastFilterType", "Exclude")
	end,
	MaxParts = 0,
	CollisionGroup = "Default",
	RespectCanCollide = false,
	BruteForceAllSlow = false,
	Tolerance = 0,
	ExcludeInstances = function()
		return {}
	end,
	IncludeInstances = function()
		return {}
	end,
}, { AddToFilter = addToFilter }, {
	"MaxParts",
	"Tolerance",
	"BruteForceAllSlow",
	"RespectCanCollide",
	"CollisionGroup",
	"FilterDescendantsInstances",
})

D.OverlapParams = { new = c(function()
	return overlap()
end, "new") }

local makeRay

local function rayClosest(d, p)
	local length = vdot(d.Direction, d.Direction)

	if length == 0 then
		return d.Origin
	end

	local t = f32(vdot(p - d.Origin, d.Direction) / length)
	return d.Origin + d.Direction * math.max(t, 0)
end

local rayBag = kind("Ray", {
	props = {
		Origin = field("Origin"),
		Direction = field("Direction"),
		Unit = function(d)
			return makeRay(d.Origin, vunit(d.Direction))
		end,
		unit = function(d)
			return makeRay(d.Origin, vunit(d.Direction))
		end,
	},
	methods = {
		ClosestPoint = function(self, p)
			return rayClosest(data[self], p)
		end,
		Distance = function(self, p)
			return vmag(p - rayClosest(data[self], p))
		end,
	},
	string = function(d)
		local o, r = d.Origin, d.Direction
		return string.format("{%.9g, %.9g, %.9g}, {%.9g, %.9g, %.9g}", o.X, o.Y, o.Z, r.X, r.Y, r.Z)
	end,
})

makeRay = function(o, dir)
	return rayBag({ Origin = o, Direction = dir })
end

D.Ray = { new = c(function(o, dir)
	return makeRay(o or v3(0, 0, 0), dir or v3(0, 0, 0))
end, "new") }

local function castName(v)
	local t = typeof(v)

	if t == "number" then
		return "double"
	elseif t == "boolean" then
		return "bool"
	elseif t == "table" then
		return (#v > 0 or next(v) == nil) and "Array" or "Dictionary"
	elseif t == "function" then
		return "Function"
	elseif t == "CFrame" then
		return "CoordinateFrame"
	elseif t == "EnumItem" then
		return tostring(v.EnumType)
	elseif t == "Enum" or t == "Enums" or t == "thread" or t == "userdata" then
		return "null"
	end

	return t
end

local reflected = { CFrame = "CoordinateFrame" }

local function luaAccepts(kind, v)
	if kind == "number" then
		return type(v) == "number" or (type(v) == "string" and tonumber(v) ~= nil)
	elseif kind == "string" then
		return type(v) == "string" or type(v) == "number"
	elseif kind == "boolean" then
		return type(v) == "boolean"
	end

	return typeof(v) == kind
end

local function reflectAccepts(kind, v)
	if kind == "DateTime" and type(v) == "string" then
		return true
	end

	if kind == "float" or kind == "double" or kind == "int" then
		return type(v) == "number" or type(v) == "boolean" or (type(v) == "string" and tonumber(v) ~= nil)
	end

	return typeof(v) == kind
end

local function luaCheck(name, key, sig, n, args, colon)
	local to = colon and "" or " to '" .. key .. "'"

	if sig.pre then
		sig.pre(n, args)
	end

	if sig.arity and (n < sig.arity[1] or n > sig.arity[2]) then
		error(string.format(sig.arity[3], n), 0)
	end

	if n == 0 then
		error("\1missing argument #1" .. to .. " (" .. name .. " expected)", 0)
	end

	if typeof(args[1]) ~= name then
		error("\1invalid argument #1" .. to .. " (" .. name .. " expected, got " .. typeof(args[1]) .. ")", 0)
	end

	for i = 2, #sig + 0 do
		local spec = sig[i]
		local variadic = spec:sub(1, 3) == "..."
		local kind = spec:gsub("^%.%.%.", ""):gsub("[%?~]$", "")
		local last = spec:sub(-1)

		local function bad(index)
			local v = args[index]

			if index > n then
				error("\1missing argument #" .. index .. "" .. to .. " (" .. kind .. " expected)", 0)
			end

			error(
				"\1invalid argument #" .. index .. "" .. to .. " (" .. kind .. " expected, got " .. typeof(v) .. ")",
				0
			)
		end

		if variadic then
			for index = i, n do
				if not luaAccepts(kind, args[index]) then
					bad(index)
				end
			end
		elseif i > n then
			if last ~= "?" and last ~= "~" then
				bad(i)
			end
		elseif args[i] == nil and last == "?" then
		elseif not luaAccepts(kind, args[i]) then
			bad(i)
		end

		if kind == "number" and type(args[i]) == "string" then
			args[i] = tonumber(args[i])
		end
	end
end

local function reflectCheck(name, key, sig, n, args)
	local function check(index, kind)
		local v = args[index]

		if v == nil then
			error("Argument " .. index .. " missing or nil", 0)
		end

		if not reflectAccepts(kind, v) then
			error("Unable to cast " .. castName(v) .. " to " .. (reflected[kind] or kind), 0)
		end

		if (kind == "float" or kind == "double" or kind == "int") and type(v) ~= "number" then
			args[index] = type(v) == "boolean" and (v and 1 or 0) or tonumber(v)
		end
	end

	if sig.order == "self" then
		check(1, name)
	end

	for i = #sig, 2, -1 do
		check(i, sig[i])
	end

	if sig.order ~= "self" then
		check(1, name)
	end
end

local function epsilon(n, args)
	local eps = args[3]

	if n >= 3 and type(eps) == "number" and math.abs(f32(eps)) > f32(0.1) then
		error("The eps value provided to FuzzyEq should be a small positive value <= 0.1", 0)
	end
end

local signatures = {
	Vector2 = {
		Abs = { "lua" },
		Ceil = { "lua" },
		Floor = { "lua" },
		Sign = { "lua" },
		Angle = {
			"lua",
			"Vector2",
			"boolean~",
			arity = { 2, math.huge, "Invalid number of arguments: %d, Vector2.Angle expects 2 or 3." },
		},
		FuzzyEq = {
			"lua",
			"Vector2",
			"number~",
			arity = { 2, math.huge, "Invalid number of arguments: %d, Vector2.FuzzyEq expects 2 or 3." },
			check = epsilon,
		},
		Max = { "lua", "...Vector2" },
		Min = { "lua", "...Vector2" },
		Cross = { "reflect", "Vector2" },
		Dot = { "reflect", "Vector2", order = "self" },
		Lerp = { "reflect", "Vector2", "float", order = "self" },
	},
	Vector3 = {
		Abs = { "lua" },
		Ceil = { "lua" },
		Floor = { "lua" },
		Sign = { "lua" },
		Angle = {
			"lua",
			"Vector3",
			"Vector3~",
			arity = { 2, math.huge, "Invalid number of arguments: %d, Vector3.Angle expect 2 or 3" },
		},
		Cross = { "lua", "Vector3" },
		Dot = { "lua", "Vector3" },
		FuzzyEq = { "lua", "Vector3" },
		Lerp = { "lua", "Vector3", "number" },
		Max = { "lua", "...Vector3" },
		Min = { "lua", "...Vector3" },
	},
	CFrame = {
		Inverse = { "reflect", order = "self" },
		Lerp = { "reflect", "CFrame", "float", order = "self" },
		Orthonormalize = { "lua" },
		GetComponents = { "lua" },
		ToEulerAnglesXYZ = { "lua" },
		ToEulerAnglesYXZ = { "lua" },
		ToOrientation = { "lua" },
		ToAxisAngle = { "lua" },
		ToWorldSpace = { "lua", "...CFrame" },
		ToObjectSpace = { "lua", "...CFrame" },
		PointToWorldSpace = { "lua", "...Vector3" },
		PointToObjectSpace = { "lua", "...Vector3" },
		VectorToWorldSpace = { "lua", "...Vector3" },
		VectorToObjectSpace = { "lua", "...Vector3" },
		FuzzyEq = {
			"lua",
			"CFrame",
			"number~",
			arity = { 2, math.huge, "Invalid number of arguments: %d, CFrame.FuzzyEq expects 2 or 3." },
			check = epsilon,
		},
		AngleBetween = {
			"lua",
			"CFrame",
			arity = { 2, 2, "Invalid number of arguments. CFrame:AngleBetween expected 2, got %d." },
		},
		ToEulerAngles = {
			"lua",
			check = function(n, args)
				if n >= 2 and typeof(args[2]) == "EnumItem" and args[2].EnumType ~= D.Enum.RotationOrder then
					error("Invalid type '" .. tostring(args[2].EnumType) .. "' for enum 'RotationOrder'", 0)
				end

				if n >= 2 and not (typeof(args[2]) == "EnumItem" and args[2].EnumType == D.Enum.RotationOrder) then
					error("Invalid value for enum 'RotationOrder'", 0)
				end
			end,
		},
	},
	UDim2 = { Lerp = { "reflect", "UDim2", "float", order = "self" } },
	Color3 = { Lerp = { "reflect", "Color3", "float", order = "self" }, ToHSV = { "lua" }, ToHex = { "lua" } },
	Region3 = { ExpandToGrid = { "reflect", "float" } },
	Ray = { ClosestPoint = { "lua", "Vector3" }, Distance = { "lua", "Vector3" } },
	Random = {
		NextInteger = { "lua", "number", "number" },
		NextNumber = {
			"lua",
			"number~",
			"number~",
			pre = function(n)
				if n == 2 then
					error("Random:NextNumber requires 0 or 2 arguments", 0)
				end
			end,
		},
		Shuffle = { "lua", "table" },
	},
	DateTime = {
		FormatUniversalTime = { "lua", "string", "string" },
		FormatLocalTime = { "lua", "string", "string" },
		ToUniversalTime = { "reflect", order = "self" },
		ToLocalTime = { "reflect", order = "self" },
		ToIsoDate = { "reflect", order = "self" },
	},
}

local statics = {
	CFrame = {
		fromMatrix = { "lua", "Vector3", "Vector3", "Vector3", "Vector3~" },
		lookAt = { "lua", "Vector3", "Vector3", "Vector3~" },
		lookAlong = { "lua", "Vector3", "Vector3", "Vector3~" },
		fromEulerAngles = {
			"lua",
			"number",
			"number",
			"number",
			backwards = true,
			check = function(n, args)
				if n >= 4 and not (typeof(args[4]) == "EnumItem" and args[4].EnumType == D.Enum.RotationOrder) then
					error("Invalid value for enum 'RotationOrder'", 0)
				end
			end,
		},
		fromAxisAngle = { "reflect", "Vector3", "float" },
		Angles = { "reflect", "float", "float", "float" },
		fromEulerAnglesXYZ = { "reflect", "float", "float", "float" },
		fromEulerAnglesYXZ = { "reflect", "float", "float", "float" },
		fromOrientation = { "reflect", "float", "float", "float" },
	},
}

local function staticCheck(key, sig, n, args)
	if sig[1] == "lua" then
		for step = 2, #sig do
			local i = sig.backwards and #sig + 2 - step or step
			local spec = sig[i]
			local index = i - 1
			local kind = spec:gsub("[%?~]$", "")
			local last = spec:sub(-1)

			if index > n then
				if last ~= "~" and last ~= "?" then
					error("missing argument #" .. index .. " to '" .. key .. "' (" .. kind .. " expected)", 0)
				end
			elseif not (args[index] == nil and last == "?") and not luaAccepts(kind, args[index]) then
				error(
					"invalid argument #"
						.. index
						.. " to '"
						.. key
						.. "' ("
						.. kind
						.. " expected, got "
						.. typeof(args[index])
						.. ")",
					0
				)
			end

			if kind == "number" and type(args[index]) == "string" then
				args[index] = tonumber(args[index])
			end
		end
	else
		for i = #sig, 2, -1 do
			local index, kind = i - 1, sig[i]
			local v = args[index]

			if v == nil then
				error("Argument " .. index .. " missing or nil", 0)
			end

			if not reflectAccepts(kind, v) then
				error("Unable to cast " .. castName(v) .. " to " .. (reflected[kind] or kind), 0)
			end

			if kind == "float" and type(v) ~= "number" then
				args[index] = type(v) == "boolean" and (v and 1 or 0) or tonumber(v)
			end
		end
	end

	if sig.check then
		sig.check(n, args)
	end
end

local function constructorRules()
	local function bad(index, name, wanted, got)
		error(
			"\1invalid argument #"
				.. index
				.. " to '"
				.. name
				.. "' ("
				.. wanted
				.. " expected, got "
				.. typeof(got)
				.. ")",
			0
		)
	end

	local function number(v)
		return tonumber(v) or 0
	end

	local function numbers(n, args)
		for i = 1, n do
			args[i] = number(args[i])
		end

		return table.unpack(args, 1, n)
	end

	local function counted(n)
		error("Invalid number of arguments: " .. n, 0)
	end

	local function rule(library, key, fn)
		local lib = D[library]
		local inner = lib[key]
		inner = D.raws[inner] and D.raws[inner].f or inner

		lib[key] = c(function(...)
			return fn(inner, select("#", ...), { ... })
		end, key)
	end

	local function pair(library, wanted, zero)
		rule(library, "new", function(new, n, args)
			for i = 1, math.min(n, 2) do
				if typeof(args[i]) ~= wanted then
					bad(i, "new", wanted, args[i])
				end
			end

			return new(args[1] or zero(), args[2] or zero())
		end)
	end

	pair("Region3", "Vector3", function()
		return D.Vector3.zero
	end)

	pair("Ray", "Vector3", function()
		return D.Vector3.zero
	end)

	pair("Region3int16", "Vector3int16", function()
		return D.Vector3int16.new()
	end)

	rule("CFrame", "new", function(new, n, args)
		if n == 0 then
			return new()
		elseif n <= 2 then
			for i = 1, n do
				if typeof(args[i]) ~= "Vector3" then
					bad(i, "new", "Vector3", args[i])
				end
			end

			return new(table.unpack(args, 1, n))
		elseif n == 3 then
			return new(numbers(3, args))
		elseif n ~= 7 and n ~= 12 then
			counted(n)
		end

		numbers(n, args)

		if n == 7 and args[4] == 0 and args[5] == 0 and args[6] == 0 and args[7] == 0 then
			local nan = 0 / 0
			return new(args[1], args[2], args[3], nan, nan, nan, nan, nan, nan, nan, nan, nan)
		end

		return new(table.unpack(args, 1, n))
	end)

	rule("Rect", "new", function(new, n, args)
		if n == 0 then
			return new(0, 0, 0, 0)
		elseif n == 2 then
			for i = 1, 2 do
				if typeof(args[i]) ~= "Vector2" then
					bad(i, "new", "Vector2", args[i])
				end
			end

			local a, b = args[1], args[2]
			return new(math.min(a.X, b.X), math.min(a.Y, b.Y), math.max(a.X, b.X), math.max(a.Y, b.Y))
		elseif n ~= 4 then
			counted(n)
		end

		numbers(4, args)

		return new(
			math.min(args[1], args[3]),
			math.min(args[2], args[4]),
			math.max(args[1], args[3]),
			math.max(args[2], args[4])
		)
	end)

	rule("Color3", "fromHSV", function(fromHSV, n, args)
		if n < 3 then
			error("Color3.fromHSV requires three arguments", 0)
		end

		return fromHSV(numbers(3, args))
	end)

	rule("Color3", "fromHex", function(fromHex, n, args)
		if type(args[1]) == "number" then
			args[1] = tostring(args[1])
		end

		return fromHex(table.unpack(args, 1, math.max(n, 1)))
	end)

	rule("NumberRange", "new", function(new, n, args)
		if n == 0 then
			error("\1missing argument #1 to 'new' (number expected)", 0)
		end

		if not tonumber(args[1]) then
			bad(1, "new", "number", args[1])
		end

		return new(tonumber(args[1]), tonumber(args[2]) or tonumber(args[1]))
	end)

	rule("NumberSequence", "new", function(new, n, args)
		if type(args[1]) == "number" and n >= 2 and not tonumber(args[2]) then
			error("NumberSequence.new() arg #2: Number expected.", 0)
		end

		return new(table.unpack(args, 1, n))
	end)

	rule("NumberSequenceKeypoint", "new", function(new, n, args)
		for i = 1, 2 do
			if i > n then
				error("\1missing argument #" .. i .. " to 'new' (number expected)", 0)
			end

			if not tonumber(args[i]) then
				bad(i, "new", "number", args[i])
			end
		end

		return new(tonumber(args[1]), tonumber(args[2]), number(args[3]))
	end)

	rule("BrickColor", "new", function(new, n, args)
		if n == 0 then
			return new("Really black")
		elseif n == 1 then
			local t = typeof(args[1])

			if t ~= "string" and t ~= "number" and t ~= "Color3" and t ~= "nil" then
				bad(1, "new", "Color3", args[1])
			end

			return new(args[1])
		end

		return new(numbers(3, args))
	end)

	rule("BrickColor", "palette", function(palette, _, args)
		local v = args[1]

		if v == nil then
			error("Argument 1 missing or nil", 0)
		end

		local i

		if type(v) == "boolean" then
			i = v and 1 or 0
		else
			i = tonumber(v)
		end

		if not i then
			error("Unable to cast " .. castName(v) .. " to int", 0)
		end

		if i < 0 or i > 127 then
			if i ~= i or math.abs(i) >= 2 ^ 31 then
				i = -2147483648
			end

			error(
				"palette index out of bounds (" .. string.format("%d", i >= 0 and math.floor(i) or math.ceil(i)) .. ")",
				0
			)
		end

		return palette(i)
	end)

	local WAYS = [[. Four ways to call PhysicalProperties.new:
					1. new(material: Material)  -- returns default properties for the given material
					2. new(density: number, friction: number, elasticity: number)
					3. new(density: number, friction: number, elasticity: number, frictionWeight: number, elasticityWeight: number)
					4. new(density: number, friction: number, elasticity: number, frictionWeight: number, elasticityWeight: number, acousticAbsorption: number)
]]

	rule("PhysicalProperties", "new", function(new, n, args)
		if n == 1 then
			if typeof(args[1]) ~= "EnumItem" then
				return D.unnamedProperties()
			end

			return new(args[1])
		elseif n ~= 3 and n ~= 5 and n ~= 6 then
			error("Invalid number of arguments: " .. n .. (WAYS:gsub("\r", "")), 0)
		end

		numbers(n, args)
		args[1] = math.clamp(args[1], 0.0001, 100)

		return new(table.unpack(args, 1, n))
	end)
	do
		local made = D.PhysicalProperties.new
		local renamed = c(D.raws[made].f, "newPhysicalPropertiesWithClampedMsgClosure")
		D.PhysicalProperties.new = renamed
	end

	local function stamp(key, count)
		rule("DateTime", key, function(make, n, args)
			for i = math.min(n, count), 1, -1 do
				if key == "fromUnixTimestamp" and type(args[i]) == "string" then
					args[i] = tonumber(args[i]) or args[i]
				end

				if type(args[i]) ~= "number" then
					bad(i, key, "number", args[i])
				end
			end

			if n == 0 and key == "fromUnixTimestamp" then
				return make(0)
			end

			return make(table.unpack(args, 1, n))
		end)
	end

	stamp("fromUnixTimestamp", 1)
	stamp("fromUniversalTime", 7)
	stamp("fromLocalTime", 7)

	rule("DateTime", "fromIsoDate", function(make, n, args)
		if n == 0 or type(args[1]) == "number" then
			return nil
		end

		if type(args[1]) ~= "string" then
			bad(1, "fromIsoDate", "string", args[1])
		end

		return make(args[1])
	end)
end

function D.applySignatures()
	constructorRules()

	for name, list in pairs(statics) do
		local library = D[name]

		for key, sig in pairs(list) do
			local inner = library[key]
			inner = inner and D.raws[inner] and D.raws[inner].f or inner

			if inner then
				library[key] = c(function(...)
					local n = select("#", ...)
					local args = { ... }
					staticCheck(key, sig, n, args)

					return inner(table.unpack(args, 1, n))
				end, key)
			end
		end
	end

	for name, list in pairs(signatures) do
		local table_ = name == "Vector3" and vectorCache or D.methodTables[name]

		if table_ and list.Lerp and table_.Lerp then
			list.lerp = list.Lerp
			table_.lerp = table_.Lerp
		end

		if table_ then
			for key, sig in pairs(list) do
				local inner = table_[key]
				inner = inner and D.raws[inner] and D.raws[inner].f or inner

				if inner then
					local checker = sig[1] == "lua" and luaCheck or reflectCheck
					local wrapped

					wrapped = c(function(...)
						local colon = host.namecalled(wrapped)
						local n = select("#", ...)
						local args = { ... }

						if name == "DateTime" and key:match("^Format") then
							for i = 2, math.min(n, 3) do
								if type(args[i]) == "number" then
									args[i] = tostring(args[i])
								end
							end
						end

						checker(name, key, sig, n, args, colon)

						if name == "DateTime" and type(args[1]) == "string" then
							args[1] = D.DateTime.fromUnixTimestampMillis(tonumber(args[1]:match("^%d+")) or 0)
						end

						if sig.check then
							sig.check(n, args)
						end

						return inner(table.unpack(args, 1, n))
					end, key)

					table_[key] = wrapped
				end
			end
		end
	end

	local older = {
		CFrame = {
			"Inverse",
			"ToWorldSpace",
			"ToObjectSpace",
			"PointToWorldSpace",
			"PointToObjectSpace",
			"VectorToWorldSpace",
			"VectorToObjectSpace",
			"ToOrientation",
			"ToEulerAnglesXYZ",
			"ToEulerAnglesYXZ",
		},
	}

	for name, list in pairs(older) do
		local table_ = D.methodTables[name]

		for _, key in ipairs(list) do
			table_[key:sub(1, 1):lower() .. key:sub(2)] = table_[key]
		end
	end
end

return D