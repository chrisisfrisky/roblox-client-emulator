local function p(label, ...)
	local r = table.pack(...)

	for i = 1, r.n do
		local ok, s = pcall(tostring, r[i])
		r[i] = ok and s or "<tostring error>"
	end

	print(label .. "=" .. table.concat(r, "|", 1, r.n))
end

local function t(label, f)
	p(label, pcall(f))
end

local function keys(name, lib)
	local k = {}

	pcall(function()
		for key in pairs(lib) do
			k[#k + 1] = tostring(key)
		end
	end)

	table.sort(k)
	p("keys." .. name, table.concat(k, ","))
end

keys("math", math)
keys("string", string)
keys("table", table)
keys("buffer", buffer)
keys("bit32", bit32)
keys("coroutine", coroutine)
keys("debug", debug)
keys("os", os)
keys("utf8", utf8)
keys("vector", vector)
keys("task", task)
keys("Vector3", Vector3)
keys("Vector2", Vector2)
keys("Instance", Instance)
keys("UDim2", UDim2)
keys("UDim", UDim)
keys("Rect", Rect)
keys("Color3", Color3)
keys("CFrame", CFrame)
keys("Path2DControlPoint", Path2DControlPoint)

local values = {
	v2 = function()
		return Vector2.new(0.5, 0.25, 0.75)
	end,
	v3 = function()
		return Vector3.new(0.5, 0.25, 0.75)
	end,
	udim = function()
		return UDim.new(0.5, 3)
	end,
	udim2 = function()
		return UDim2.new(0.5, 3, 0.25, 4)
	end,
	rect = function()
		return Rect.new(1, 2, 3, 4)
	end,
	color = function()
		return Color3.new(0.5, 0.25, 0.75)
	end,
	cp = function()
		return Path2DControlPoint.new(UDim2.new(0.5, 3, 0.25, 4))
	end,
	cf = function()
		return CFrame.new(1, 2, 3)
	end,
	folder = function()
		return Instance.new("Folder")
	end,
	path = function()
		return Instance.new("Path2D")
	end,
	enum = function()
		return Enum.KeyCode.A
	end,
	game = function()
		return game
	end,
}

local order = {}

for k in pairs(values) do
	order[#order + 1] = k
end

table.sort(order)

for _, k in ipairs(order) do
	local ok, v = pcall(values[k])

	if not ok then
		p(k, "ERR", v)
	else
		p(k, type(v), typeof(v), tostring(v), getmetatable(v))

		t(k .. ".bad", function()
			return v.NotARealMember
		end)

		t(k .. ".set", function()
			v.NotARealMember = 1
			return "set"
		end)

		t(k .. ".len", function()
			return #v
		end)

		t(k .. ".call", function()
			return v()
		end)

		t(k .. ".add", function()
			return v + 1
		end)

		t(k .. ".X", function()
			return v.X
		end)
	end
end

t("v3.upper", function()
	local v = Vector3.new(1, 2, 3)
	return v.x, v.y, v.z, v.Magnitude, v == Vector3.new(1, 2, 3)
end)

t("v3.vec", function()
	return type(vector.create(1, 2, 3)), typeof(vector.create(1, 2, 3))
end)

t("v2.extra", function()
	local v = Vector2.new(0.9162459569791509, 0.812312840548258, 0.738394916575045)
	return v.X, v.Y, v.Magnitude
end)

t("v2.badarg", function()
	return Vector2.new("a")
end)

t("v3.badarg", function()
	return Vector3.new("a")
end)

t("inst.badclass", function()
	return Instance.new("NotAClass")
end)

t("inst.noarg", function()
	return Instance.new()
end)

t("path.methods", function()
	local gui = Instance.new("ScreenGui")
	local frame = Instance.new("Frame")
	local path = Instance.new("Path2D")
	frame.Parent = gui
	path.Parent = frame

	p(
		"path.count",
		pcall(function()
			return #path:GetControlPoints()
		end)
	)

	p(
		"path.length",
		pcall(function()
			return path:GetLength()
		end)
	)

	p(
		"path.pos0",
		pcall(function()
			return path:GetPositionOnCurve(0.5)
		end)
	)

	p(
		"path.rect",
		pcall(function()
			return path:GetBoundingRect()
		end)
	)

	path:SetControlPoints({
		Path2DControlPoint.new(UDim2.fromOffset(0, 0)),
		Path2DControlPoint.new(UDim2.fromOffset(30, 40)),
	})

	p(
		"path.length2",
		pcall(function()
			return path:GetLength()
		end)
	)

	p(
		"path.pos2",
		pcall(function()
			return path:GetPositionOnCurve(0.5)
		end)
	)

	p(
		"path.rect2",
		pcall(function()
			return path:GetBoundingRect()
		end)
	)

	p(
		"path.size",
		pcall(function()
			return frame.AbsoluteSize, gui.AbsoluteSize, path.ClassName, path.Name, path.Parent
		end)
	)

	return "done"
end)

local function info(label, f)
	t("info." .. label, function()
		return debug.info(f, "slnaf")
	end)

	t("senv." .. label, function()
		return setfenv(f, {})
	end)
end

info("task.spawn", task.spawn)
info("task.wait", task.wait)
info("v3new", Vector3.new)
info("v2new", Vector2.new)
info("instnew", Instance.new)
info("typeof", typeof)
info("type", type)
info("warn", warn)
info("tick", tick)
info("wait", wait)
info("require", require)

t("method.info", function()
	return debug.info(game.GetService, "slna")
end)

t("overflow", function()
	local depth = 0

	local function rec()
		depth += 1
		coroutine.wrap(rec)()
	end

	local ok, err = pcall(rec)
	return ok, depth, err
end)

t("deep", function()
	local depth = 0

	local function rec()
		depth += 1
		rec()
	end

	local ok, err = pcall(rec)
	return ok, depth, err
end)

t("errline", function()
	error("x")
end)

t("errobj", function()
	local a = nil
	return a.b
end)

t("traceback", function()
	return (debug.traceback():gsub("\n", "\\n"))
end)

t("chunk", function()
	return debug.info(1, "sln")
end)

t("level2", function()
	return debug.info(2, "sln")
end)

t("level3", function()
	return debug.info(3, "sln")
end)

p("globals", getfenv, _VERSION, version and "version" or "-", _G, shared, script and script.ClassName or "-")

t("fenv", function()
	local n = 0

	for _ in pairs(getfenv()) do
		n += 1
	end

	return n
end)

t("gcinfo", function()
	return type(gcinfo())
end)