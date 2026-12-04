local libs = {
	string = string,
	table = table,
	math = math,
	buffer = buffer,
	bit32 = bit32,
	utf8 = utf8,
	os = os,
	coroutine = coroutine,
	debug = debug,
	vector = vector,
	Vector3 = Vector3,
	CFrame = CFrame,
	Color3 = Color3,
	Font = Font,
	BrickColor = BrickColor,
	UDim2 = UDim2,
	Random = Random,
	Instance = Instance,
	Vector2int16 = Vector2int16,
}

local skip = {
	["coroutine.yield"] = true,
	["os.exit"] = true,
	["debug.traceback"] = false,
	["table.foreach"] = true,
	["table.foreachi"] = true,
	["debug.dumpheap"] = true,
	["debug.dumprefs"] = true,
	["debug.tracerefs"] = true,
	["debug.loadmodule"] = true,
	["math.randomseed"] = true,
	["math.random"] = true,
	["os.clock"] = true,
	["os.time"] = true,
	["os.date"] = true,
	["os.difftime"] = true,
	["coroutine.finally"] = true,
	["debug.profilebegin"] = true,
	["debug.profileend"] = true,
	["debug.setmemorycategory"] = true,
	["debug.resetmemorycategory"] = true,
	["debug.getmemorycategory"] = true,
	["coroutine.close"] = true,
	["coroutine.wrap"] = true,
}

local argsets = {
	{},
	{ nil },
	{ 1 },
	{ "x" },
	{ true },
	{ {} },
	{ function() end },
	{ buffer.create(4) },
	{ 1, 2 },
	{ "x", 1 },
	{ {}, 1 },
	{ buffer.create(4), 1 },
	{ buffer.create(4), "x" },
	{ buffer.create(4), 100 },
	{ 1, "x" },
	{ "x", "y", "z" },
	{ {}, {}, {} },
	{ 0 / 0 },
	{ 2 ^ 53 },
	{ -1 },
	{ Vector3.new(1, 2, 3) },
}

local names = {}

for libName, lib in libs do
	for key, f in lib do
		if type(f) == "function" and not skip[libName .. "." .. key] then
			names[#names + 1] = libName .. "." .. key
		end
	end
end

table.sort(names)
local out = {}

local function h(s)
	local x = 0

	for i = 1, #s do
		x = (x * 31 + s:byte(i)) % 1000003
	end

	return x
end

for _, name in names do
	local lib, key = name:match("^(.-)%.(.*)$")
	local f = libs[lib][key]
	local lines = {}

	for i, args in argsets do
		local n = 0

		for k in args do
			n = math.max(n, k)
		end

		local ok, a, b = pcall(f, table.unpack(args, 1, #args == 0 and i == 2 and 1 or #args))
		local text = ok and ("ok:" .. typeof(a)) or tostring(a)
		text = text:gsub("0x%x+", "0xADDR"):gsub("^[^:]*:%d+: ", "")
		lines[#lines + 1] = i .. "=" .. text
	end

	out[#out + 1] = name .. "|" .. h(table.concat(lines, "\n")) .. "|" .. table.concat(lines, "\n")
end

return out