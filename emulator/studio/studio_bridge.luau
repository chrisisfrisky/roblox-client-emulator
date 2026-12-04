local URL = "http://127.0.0.1:8765"
local Http = game:GetService("HttpService")
Http.HttpEnabled = true

local LIBRARIES =
	{ CFrame = CFrame, Vector3 = Vector3, Vector2 = Vector2, UDim2 = UDim2, UDim = UDim, Color3 = Color3, Rect = Rect }

local PATH = {
	GetLength = true,
	GetBoundingRect = true,
	GetPositionOnCurve = true,
	GetPositionOnCurveArcLength = true,
	GetTangentOnCurve = true,
	GetTangentOnCurveArcLength = true,
}

local function decode(v)
	local kind = v[1]

	if kind == "n" then
		return tonumber(v[2])
	elseif kind == "s" then
		return v[2]
	elseif kind == "b" then
		return v[2]
	elseif kind == "nil" then
		return nil
	elseif kind == "v3" then
		return Vector3.new(tonumber(v[2]), tonumber(v[3]), tonumber(v[4]))
	elseif kind == "v2" then
		return Vector2.new(tonumber(v[2]), tonumber(v[3]))
	elseif kind == "cf" then
		local c = {}

		for i = 2, 13 do
			c[#c + 1] = tonumber(v[i])
		end

		return CFrame.new(table.unpack(c))
	elseif kind == "ud" then
		return UDim.new(tonumber(v[2]), tonumber(v[3]))
	elseif kind == "ud2" then
		return UDim2.new(tonumber(v[2]), tonumber(v[3]), tonumber(v[4]), tonumber(v[5]))
	elseif kind == "c3" then
		return Color3.new(tonumber(v[2]), tonumber(v[3]), tonumber(v[4]))
	elseif kind == "enum" then
		local enum, item = v[2]:match("^Enum%.([%w_]+)%.(.+)$")
		return Enum[enum][item]
	end

	error("unsupported argument " .. tostring(kind))
end

local function number(n)
	return string.format("%.17g", n)
end

local function encode(v)
	local t = typeof(v)

	if t == "number" then
		return { "n", number(v) }
	elseif t == "Vector3" then
		return { "v3", number(v.X), number(v.Y), number(v.Z) }
	elseif t == "Vector2" then
		return { "v2", number(v.X), number(v.Y) }
	elseif t == "CFrame" then
		local out = { "cf" }

		for _, c in ipairs({ v:GetComponents() }) do
			out[#out + 1] = number(c)
		end

		return out
	elseif t == "UDim2" then
		return { "ud2", number(v.X.Scale), number(v.X.Offset), number(v.Y.Scale), number(v.Y.Offset) }
	elseif t == "UDim" then
		return { "ud", number(v.Scale), number(v.Offset) }
	elseif t == "Color3" then
		return { "c3", number(v.R), number(v.G), number(v.B) }
	elseif t == "Rect" then
		return { "rect", number(v.Min.X), number(v.Min.Y), number(v.Max.X), number(v.Max.Y) }
	end

	return { "skip" }
end

local function arguments(list)
	local out = {}

	for i, v in ipairs(list) do
		out[i] = decode(v)
	end

	return out, #list
end

local function answer(job)
	local args, n = arguments(job.args)

	if job.kind == "library" then
		local library = LIBRARIES[job.owner]
		local f = library and library[job.name]
		assert(type(f) == "function", "not allowed")

		return table.pack(f(table.unpack(args, 1, n)))
	elseif job.kind == "method" then
		assert(LIBRARIES[job.owner], "not allowed")
		local self = decode(job.self)

		return table.pack(self[job.name](self, table.unpack(args, 1, n)))
	elseif job.kind == "path" then
		assert(PATH[job.name], "not allowed")
		local gui = Instance.new("ScreenGui")
		local frame = Instance.new("Frame")
		frame.Size = UDim2.fromOffset(tonumber(job.width), tonumber(job.height))
		frame.Parent = gui
		local path = Instance.new("Path2D")
		path.Thickness = tonumber(job.thickness)
		path.Parent = frame
		local points = {}

		for i, p in ipairs(job.points) do
			points[i] = Path2DControlPoint.new(decode(p[1]), decode(p[2]), decode(p[3]))
		end

		path:SetControlPoints(points)
		local result = table.pack(path[job.name](path, table.unpack(args, 1, n)))
		gui:Destroy()

		return result
	end

	error("unknown job")
end

_G.emuBridge = (_G.emuBridge or 0) + 1
local generation = _G.emuBridge

task.spawn(function()
	local failures = 0

	while _G.emuBridge == generation and failures < 3600 do
		local ok, body = pcall(Http.GetAsync, Http, URL .. "/job", true)

		if not ok then
			failures += 1
			task.wait(1)

			continue
		end

		failures = 0

		if body == "stop" then
			break
		end

		if body == "" then
			task.wait()
			continue
		end

		local job = Http:JSONDecode(body)
		local done, results = pcall(answer, job)
		local reply = { id = job.id }

		if done then
			reply.results = {}

			for i = 1, results.n do
				reply.results[i] = encode(results[i])
			end
		else
			reply.error = tostring(results)
		end

		pcall(Http.PostAsync, Http, URL .. "/result", Http:JSONEncode(reply))
	end
end)

return "bridge running"