local emu = game:GetService("ServerStorage").emu

local function read(name)
	local parts = emu[name]:GetChildren()

	table.sort(parts, function(a, b)
		return a.Name < b.Name
	end)

	local out = {}

	for i, v in ipairs(parts) do
		out[i] = v.Value
	end

	return table.concat(out)
end

local globals = getfenv()
local lines, events = {}, {}

local function collect(...)
	local parts = {}

	for i = 1, select("#", ...) do
		parts[i] = tostring((select(i, ...)))
	end

	local line = table.concat(parts, " ")

	if line:sub(1, 5) == "call " or line:sub(1, 8) == "nilcall " then
		lines[#lines + 1] = (line:gsub("[^\1-\127]", "?"))
	else
		events[#events + 1] = line
	end
end

local loaderEnv = setmetatable({ print = collect }, { __index = globals })
local chunk = assert(loadstring(read("code"), "=Players.LocalName.PlayerScripts." .. read("name")))
setfenv(chunk, loaderEnv)

local log, seen = {}, {}

local function note(s)
	if not seen[s] and #log < 100 then
		seen[s] = true
		log[#log + 1] = s
	end
end

local function stub(path)
	local p = newproxy(true)
	local m = getmetatable(p)

	m.__index = function(_, k)
		note("read " .. path .. "." .. tostring(k))
		return stub(path .. "." .. tostring(k))
	end

	m.__newindex = function(_, k)
		note("write " .. path .. "." .. tostring(k))
	end

	m.__call = function()
		note("call " .. path)
		return stub(path .. "()")
	end

	m.__metatable = "The metatable is locked"

	m.__tostring = function()
		return path
	end

	return p
end

local g = {}

for _, n in ipairs({
	"type",
	"typeof",
	"assert",
	"error",
	"getmetatable",
	"setmetatable",
	"ipairs",
	"pairs",
	"next",
	"pcall",
	"xpcall",
	"rawequal",
	"rawget",
	"rawset",
	"rawlen",
	"select",
	"tonumber",
	"tostring",
	"unpack",
	"newproxy",
	"math",
	"table",
	"string",
	"bit32",
	"buffer",
	"coroutine",
	"debug",
	"utf8",
	"vector",
	"os",
	"task",
	"gcinfo",
	"setfenv",
	"getfenv",
	"loadstring",
	"require",
	"print",
	"warn",
	"tick",
	"time",
	"wait",
	"spawn",
	"delay",
	"elapsedTime",
	"Vector2",
	"Vector3",
	"CFrame",
	"Instance",
	"Enum",
	"Color3",
	"UDim",
	"UDim2",
	"Rect",
	"TweenInfo",
	"RaycastParams",
	"OverlapParams",
	"NumberRange",
	"NumberSequence",
	"ColorSequence",
	"NumberSequenceKeypoint",
	"ColorSequenceKeypoint",
	"Region3",
	"Ray",
	"PhysicalProperties",
	"BrickColor",
	"DateTime",
	"Random",
	"Font",
	"SharedTable",
	"Path2DControlPoint",
	"PathWaypoint",
	"Axes",
	"Faces",
	"CatalogSearchParams",
	"DockWidgetPluginGuiInfo",
	"FloatCurveKey",
	"RotationCurveKey",
	"ValueCurveKey",
	"Region3int16",
	"Vector2int16",
	"Vector3int16",
	"Content",
	"Secret",
}) do
	g[n] = globals[n]
end

g._VERSION = "Luau"
g._G = {}
g.shared = {}

for _, n in ipairs({ "game", "workspace", "script", "UserSettings", "settings" }) do
	g[n] = stub(n)
end

g.Game, g.Workspace = g.game, g.workspace
local env = setmetatable({}, { __index = g, __metatable = "The metatable is locked" })

local shims = {
	[globals.getfenv] = function()
		return env
	end,
	[globals.loadstring] = function()
		note("loadstring called")
		return nil, "loadstring() is not available"
	end,
	[globals.require] = function(m)
		note("require " .. tostring(m))
		return stub("module")
	end,
	[globals.print] = function(...)
		note("script print " .. tostring((...)))
	end,
	[globals.warn] = function(...)
		note("script warn " .. tostring((...)))
	end,
}

local main = chunk()(env, { __shims = shims, __names = {} })

local ok, err = pcall(function()
	main()
end)

for k, line in ipairs(lines) do
	print("@@T " .. line:sub(1, 600))

	if k % 100 == 0 then
		task.wait()
	end
end

local out = { "ok=" .. tostring(ok) .. " err=" .. tostring(err):sub(1, 300), "calls=" .. #lines }

for k = 1, math.min(#events, 6) do
	out[#out + 1] = events[k]:sub(1, 160)
end

for k = 1, math.min(#log, 20) do
	out[#out + 1] = log[k]
end

print("@@END")
return table.concat(out, "\n")