local out = {}

local function clean(v)
	local s = typeof(v) == "string" and v or typeof(v)

	if typeof(v) == "number" or typeof(v) == "boolean" then
		s = tostring(v)
	end

	s = s:gsub("^[^\n]-:%d+: ", "@ "):gsub("[\r\n]", " "):gsub("0x%x+", "")
	return s:sub(1, 150)
end

local function run(label, f, ...)
	local args = table.pack(...)
	local r

	local co = coroutine.create(function()
		r = table.pack(pcall(f, table.unpack(args, 1, args.n)))
	end)

	coroutine.resume(co)

	if not r then
		out[#out + 1] = label .. " = yields"
		coroutine.close(co)
	elseif r[1] then
		out[#out + 1] = label .. " = ok " .. r.n - 1 .. " " .. (r.n > 1 and typeof(r[2]) or "")
	else
		out[#out + 1] = label .. " = " .. clean(r[2])
	end
end

local sets = {
	{ "()", table.pack() },
	{ "(nil)", table.pack(nil) },
	{ "(1)", table.pack(1) },
	{ "(x)", table.pack("x") },
	{ "({})", table.pack({}) },
	{ "(true)", table.pack(true) },
}

local yields = { ["task.wait"] = true, ["wait"] = true }

local function probe(name, f)
	if type(f) ~= "function" then
		return
	end

	for i, set in ipairs(sets) do
		if not (yields[name] and i <= 3) then
			run(name .. set[1], f, table.unpack(set[2], 1, set[2].n))
		end
	end
end

local libs = {
	"task",
	"Instance",
	"Vector3",
	"Vector2",
	"CFrame",
	"UDim",
	"UDim2",
	"Rect",
	"Color3",
	"NumberRange",
	"NumberSequence",
	"ColorSequence",
	"NumberSequenceKeypoint",
	"ColorSequenceKeypoint",
	"TweenInfo",
	"RaycastParams",
	"OverlapParams",
	"Random",
	"Path2DControlPoint",
	"Ray",
}

for _, lib in ipairs(libs) do
	local t = getfenv()[lib]
	local names = {}

	for k in pairs(t) do
		names[#names + 1] = k
	end

	table.sort(names)

	for _, k in ipairs(names) do
		probe(lib .. "." .. k, t[k])
	end
end

for _, name in ipairs({
	"tick",
	"time",
	"elapsedTime",
	"version",
	"wait",
	"spawn",
	"delay",
	"collectgarbage",
	"UserSettings",
	"settings",
	"require",
}) do
	if name ~= "require" then
		probe(name, getfenv()[name])
	end
end

probe("os.clock", os.clock)
probe("os.time", os.time)
probe("utf8.graphemes", utf8.graphemes)
probe("utf8.nfcnormalize", utf8.nfcnormalize)
probe("debug.profilebegin", debug.profilebegin)

local function members(label, obj, names)
	for _, m in ipairs(names) do
		local ok, f = pcall(function()
			return obj[m]
		end)

		if ok and type(f) == "function" then
			run(label .. ":" .. m .. " noself", f)
			run(label .. ":" .. m .. " self", f, obj)
			run(label .. ":" .. m .. " self,x", f, obj, "x")
			run(label .. ":" .. m .. " self,1", f, obj, 1)
		else
			out[#out + 1] = label .. ":" .. m .. " = " .. (ok and typeof(f) or clean(f))
		end
	end
end

members("v3", Vector3.new(1, 2, 3), { "Dot", "Cross", "Lerp", "Angle", "FuzzyEq", "Max", "Abs", "Nope" })
members("v2", Vector2.new(1, 2), { "Dot", "Cross", "Lerp", "Angle", "FuzzyEq", "Max", "Abs", "Nope" })

members("cf", CFrame.new(1, 2, 3), {
	"Inverse",
	"Lerp",
	"ToWorldSpace",
	"PointToObjectSpace",
	"GetComponents",
	"ToAxisAngle",
	"FuzzyEq",
	"AngleBetween",
	"Nope",
})

members("udim2", UDim2.new(), { "Lerp" })
members("color", Color3.new(), { "Lerp", "ToHSV", "ToHex" })
members("random", Random.new(1), { "NextInteger", "NextNumber", "NextUnitVector", "Shuffle", "Clone" })
members("enum", Enum.NormalId, { "GetEnumItems", "FromName", "FromValue" })

members("folder", Instance.new("Folder"), {
	"FindFirstChild",
	"IsA",
	"GetAttribute",
	"SetAttribute",
	"GetChildren",
	"Destroy",
	"Clone",
	"GetPropertyChangedSignal",
	"Nope",
})

members("game", game, { "GetService", "FindService" })

members("path", Instance.new("Path2D"), {
	"GetControlPoint",
	"SetControlPoints",
	"GetPositionOnCurve",
	"GetTangentOnCurve",
	"InsertControlPoint",
	"RemoveControlPoint",
	"UpdateControlPoint",
	"GetLength",
})

for _, line in ipairs(out) do
	print("@@T " .. line)
end