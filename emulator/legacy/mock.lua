local Mock = {}
local realType, realTypeof = type, typeof
local clock = 1000
local frame = 0
local events, counts, order = {}, {}, {}
local kinds = setmetatable({}, { __mode = "k" })

local function emit(line)
	if counts[line] then
		counts[line] += 1
		return
	end

	counts[line] = 1
	order[#order + 1] = { t = clock - 1000, line = line }

	if Mock.live then
		(Mock.sink or print)("+ " .. line)
	end
end

local function now(line)
	events[#events + 1] = string.format("%8.2f %s", clock - 1000, line)

	if Mock.live then
		(Mock.sink or print)("> " .. events[#events])
	end
end

local function show(v, depth)
	depth = depth or 0
	local k = kinds[v]

	if k == "Instance" then
		return "<" .. v:GetFullName() .. ">"
	end

	if k then
		return tostring(v)
	end

	local t = realType(v)

	if t == "string" then
		if v:find("[%z\1-\8\14-\31\127-\255]") then
			return "bin["
				.. #v
				.. "]"
				.. v:sub(1, 64):gsub(".", function(c)
					return string.format("%02x", c:byte())
				end)
		end

		return string.format("%q", v:sub(1, 120))
	end

	if t == "buffer" then
		return "buffer["
			.. buffer.len(v)
			.. "]"
			.. buffer.tostring(v):sub(1, 64):gsub(".", function(c)
				return string.format("%02x", c:byte())
			end)
	end

	if t == "table" then
		if depth > 2 then
			return "{..}"
		end

		local out, n = {}, 0

		for key, value in pairs(v) do
			n += 1

			if n > 24 then
				out[#out + 1] = ".."
				break
			end

			out[#out + 1] = (realType(key) == "string" and key or "[" .. show(key, depth + 1) .. "]")
				.. "="
				.. show(value, depth + 1)
		end

		return "{" .. table.concat(out, ", ") .. "}"
	end

	return tostring(v)
end

local sleeping = {}
local deferred = {}

local function run(co, ...)
	local ok, err = coroutine.resume(co, ...)

	if not ok then
		emit("THREAD ERROR " .. tostring(err))
	end
end

local task = {}

function task.spawn(f, ...)
	local co = realType(f) == "thread" and f or coroutine.create(f)
	run(co, ...)

	return co
end

function task.defer(f, ...)
	local co = realType(f) == "thread" and f or coroutine.create(f)
	deferred[#deferred + 1] = { co, table.pack(...) }

	return co
end

function task.delay(seconds, f, ...)
	local co = realType(f) == "thread" and f or coroutine.create(f)
	emit("task.delay " .. tostring(seconds))
	sleeping[#sleeping + 1] = { co = co, at = clock + (seconds or 0), args = table.pack(...) }

	return co
end

function task.wait(seconds)
	seconds = seconds or 0
	emit("task.wait " .. string.format("%.3g", seconds))

	if not coroutine.isyieldable() then
		clock += seconds
		return seconds
	end

	sleeping[#sleeping + 1] =
		{ co = coroutine.running(), at = clock + math.max(seconds, 1 / 60), args = table.pack(seconds) }

	return coroutine.yield()
end

function task.cancel(co)
	for i = #sleeping, 1, -1 do
		if sleeping[i].co == co then
			table.remove(sleeping, i)
		end
	end
end

function task.desynchronize() end
function task.synchronize() end

local signals = {}

local function newSignal(name)
	local connections = {}
	local signal = newproxy(true)
	local meta = getmetatable(signal)

	local function connect(_, fn)
		emit("connect " .. name)
		local entry = { fn = fn }
		connections[#connections + 1] = entry
		local conn = { Connected = true }

		function conn.Disconnect()
			entry.fn = nil
			conn.Connected = false
		end

		return conn
	end

	local methods = { Connect = connect, Once = connect, ConnectParallel = connect }

	function methods.Wait()
		emit("signal wait " .. name)
		connections[#connections + 1] = { co = coroutine.running() }

		return coroutine.yield()
	end

	meta.__index = methods

	meta.__tostring = function()
		return "Signal " .. name
	end

	meta.__type = "RBXScriptSignal"
	meta.__metatable = LOCKED
	kinds[signal] = "RBXScriptSignal"

	signals[signal] = function(...)
		for _, entry in ipairs(table.clone(connections)) do
			if entry.fn then
				run(coroutine.create(entry.fn), ...)
			elseif entry.co then
				local co = entry.co
				entry.co = nil
				run(co, ...)
			end
		end
	end

	return signal
end

local function fire(signal, ...)
	signals[signal](...)
end

local LOCKED = "The metatable is locked"
local fbuf = buffer.create(4)

local function f32(n)
	buffer.writef32(fbuf, 0, n or 0)
	return buffer.readf32(fbuf, 0)
end

local function datatype(kind, fields, text)
	local v = newproxy(true)
	local meta = getmetatable(v)

	meta.__index = function(_, k)
		if fields[k] ~= nil then
			return fields[k]
		end

		emit(kind .. " missing " .. tostring(k))
		error(tostring(k) .. " is not a valid member of " .. kind, 2)
	end

	meta.__newindex = function(_, k)
		error(tostring(k) .. " is not a valid member of " .. kind, 2)
	end

	meta.__tostring = function()
		return text
	end

	meta.__type = kind
	meta.__metatable = LOCKED
	kinds[v] = kind

	return v
end

local function vec2(x, y)
	x, y = f32(x), f32(y)

	return datatype(
		"Vector2",
		{ X = x, Y = y, x = x, y = y, Magnitude = math.sqrt(x * x + y * y) },
		string.format("%.9g, %.9g", x, y)
	)
end

local function udim(scale, offset)
	scale, offset = f32(scale), offset or 0
	return datatype("UDim", { Scale = scale, Offset = offset }, string.format("%.9g, %d", scale, offset))
end

local function udim2(a, b, c, d)
	local x, y

	if realType(a) == "userdata" then
		x, y = a, b
	else
		x, y = udim(a, b), udim(c, d)
	end

	return datatype(
		"UDim2",
		{ X = x, Y = y, Width = x, Height = y },
		"{" .. tostring(x) .. "}, {" .. tostring(y) .. "}"
	)
end

local function rect(a, b, c, d)
	local min, max

	if realType(a) == "userdata" then
		min, max = a, b
	else
		min, max = vec2(a, b), vec2(c, d)
	end

	return datatype(
		"Rect",
		{ Min = min, Max = max, Width = max.X - min.X, Height = max.Y - min.Y },
		tostring(min) .. ", " .. tostring(max)
	)
end

local function color3(r, g, b)
	r, g, b = f32(r), f32(g), f32(b)
	return datatype("Color3", { R = r, G = g, B = b, r = r, g = g, b = b }, string.format("%.9g, %.9g, %.9g", r, g, b))
end

local function controlPoint(position, left, right)
	position, left, right = position or udim2(), left or udim2(), right or udim2()

	return datatype(
		"Path2DControlPoint",
		{ Position = position, LeftTangent = left, RightTangent = right },
		"Path2DControlPoint { Position = " .. tostring(position) .. " }"
	)
end

local function vec3(x, y, z)
	return vector.create(x or 0, y or 0, z or 0)
end

local function anything(path)
	local proxy = newproxy(true)
	local meta = getmetatable(proxy)
	local cache = {}

	meta.__index = function(_, k)
		if cache[k] == nil then
			emit("read " .. path .. "." .. tostring(k))
			cache[k] = anything(path .. "." .. tostring(k))
		end

		return cache[k]
	end

	meta.__newindex = function(_, k, v)
		emit("write " .. path .. "." .. tostring(k) .. " = " .. show(v))
		cache[k] = v
	end

	meta.__call = function(_, ...)
		local args = {}

		for i = 1, select("#", ...) do
			args[i] = show((select(i, ...)))
		end

		emit("call " .. path .. "(" .. table.concat(args, ", ") .. ")")
		return anything(path .. "()")
	end

	meta.__tostring = function()
		return path
	end

	meta.__mul = function()
		emit("arith " .. path)
		return anything(path)
	end

	meta.__add = meta.__mul
	meta.__sub = meta.__mul
	meta.__div = meta.__mul

	meta.__len = function()
		return 0
	end

	meta.__lt = function()
		emit("lt " .. path)
		return false
	end

	meta.__le = function()
		return false
	end

	kinds[proxy] = "userdata"
	return proxy
end

local function cframe(pos)
	local c = newproxy(true)
	local meta = getmetatable(c)

	local fields = {
		Position = pos or vec3(),
		p = pos or vec3(),
		LookVector = vec3(0, 0, -1),
		RightVector = vec3(1, 0, 0),
		UpVector = vec3(0, 1, 0),
	}

	fields.X, fields.Y, fields.Z = fields.Position.X, fields.Position.Y, fields.Position.Z

	meta.__index = function(_, k)
		if fields[k] ~= nil then
			return fields[k]
		end

		if k == "Inverse" or k == "Lerp" or k == "ToWorldSpace" or k == "ToObjectSpace" then
			return function(self)
				return self
			end
		elseif
			k == "VectorToWorldSpace"
			or k == "PointToObjectSpace"
			or k == "PointToWorldSpace"
			or k == "VectorToObjectSpace"
		then
			return function(_, v)
				return v
			end
		elseif k == "ToOrientation" or k == "ToEulerAnglesYXZ" or k == "ToEulerAnglesXYZ" then
			return function()
				return 0, 0, 0
			end
		elseif k == "GetComponents" then
			return function()
				return fields.X, fields.Y, fields.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1
			end
		end

		emit("CFrame missing " .. tostring(k))
		return nil
	end

	meta.__mul = function(a, b)
		if realType(b) == "vector" then
			return b
		end

		return a
	end

	meta.__add = function(a)
		return a
	end

	meta.__sub = meta.__add

	meta.__tostring = function()
		return "CFrame " .. tostring(fields.Position)
	end

	kinds[c] = "CFrame"
	return c
end

local isa = {
	Part = { "BasePart", "PVInstance" },
	MeshPart = { "BasePart", "PVInstance" },
	LocalScript = { "BaseScript", "LuaSourceContainer" },
	ModuleScript = { "LuaSourceContainer" },
	Humanoid = {},
	Model = { "PVInstance" },
	Tool = { "Model", "PVInstance" },
}

local signalNames = {}

for _, name in ipairs({
	"Heartbeat",
	"RenderStepped",
	"Stepped",
	"PreRender",
	"PreAnimation",
	"PreSimulation",
	"PostSimulation",
	"ChildAdded",
	"ChildRemoved",
	"DescendantAdded",
	"DescendantRemoving",
	"CharacterAdded",
	"CharacterRemoving",
	"CharacterAppearanceLoaded",
	"OnClientEvent",
	"Changed",
	"Touched",
	"Idled",
	"InputBegan",
	"InputChanged",
	"InputEnded",
	"JumpRequest",
	"MessageOut",
	"Error",
	"Died",
	"StateChanged",
	"HealthChanged",
	"AncestryChanged",
	"PlayerAdded",
	"PlayerRemoving",
	"AnimationPlayed",
	"FocusLost",
	"Focused",
	"WindowFocused",
	"WindowFocusReleased",
	"TextBoxFocused",
	"TextBoxFocusReleased",
	"Activated",
	"Equipped",
	"Unequipped",
	"Seated",
	"Jumping",
	"Running",
	"FreeFalling",
	"Destroying",
	"Triggered",
	"PromptShown",
	"MenuOpened",
	"MenuClosed",
	"LastInputTypeChanged",
	"GamepadConnected",
	"Event",
	"OnTeleport",
	"Completed",
	"Stopped",
	"Ended",
	"KeyframeReached",
	"Loaded",
}) do
	signalNames[name] = true
end

local instances = setmetatable({}, { __mode = "k" })
local createInstance

local methods = {}

local engine = {}

function createInstance(class, name, parent)
	local self = newproxy(true)
	local data = { ClassName = class, Name = name or class, children = {}, attributes = {}, props = {}, signals = {} }
	instances[self] = data
	kinds[self] = "Instance"
	local meta = getmetatable(self)

	meta.__tostring = function()
		return data.Name
	end

	meta.__index = function(_, k)
		if Mock.verbose then
			emit("index " .. data.ClassName .. " " .. data.Name .. "." .. tostring(k))
		end

		if k == "ClassName" or k == "Name" then
			return data[k]
		end

		if k == "Parent" then
			return data.parent
		end

		if data.props[k] ~= nil then
			return data.props[k]
		end

		if k == "OnClientInvoke" then
			return nil
		end

		if methods[k] then
			return engine[k] or methods[k]
		end

		if signalNames[k] then
			data.signals[k] = data.signals[k] or newSignal(data.Name .. "." .. k)
			return data.signals[k]
		end

		for _, child in ipairs(data.children) do
			if instances[child].Name == k then
				return child
			end
		end

		emit("read " .. methods.GetFullName(self) .. "." .. tostring(k) .. " (unset)")
		return nil
	end

	meta.__newindex = function(_, k, v)
		if k == "Parent" then
			if Mock.verbose then
				emit("parent " .. data.ClassName .. " -> " .. tostring(v and instances[v] and instances[v].ClassName))
			end

			if data.parent then
				local list = instances[data.parent].children
				local i = table.find(list, self)

				if i then
					table.remove(list, i)
				end
			end

			data.parent = v

			if v and instances[v] then
				table.insert(instances[v].children, self)
			end

			return
		end

		if k == "Name" then
			data.Name = v
			return
		end

		emit("write " .. methods.GetFullName(self) .. "." .. tostring(k) .. " = " .. show(v))
		data.props[k] = v
	end

	meta.__metatable = LOCKED

	if parent then
		self.Parent = parent
	end

	return self
end

function methods.GetFullName(self)
	local names = {}
	local node = self

	while node and instances[node] and instances[node].ClassName ~= "DataModel" do
		table.insert(names, 1, instances[node].Name)
		node = instances[node].parent
	end

	return #names > 0 and table.concat(names, ".") or "game"
end

function methods.IsA(self, class)
	local data = instances[self]
	return data.ClassName == class or class == "Instance" or table.find(isa[data.ClassName] or {}, class) ~= nil
end

function methods.GetChildren(self)
	emit("GetChildren " .. methods.GetFullName(self))
	return table.clone(instances[self].children)
end

function methods.GetDescendants(self)
	emit("GetDescendants " .. methods.GetFullName(self))
	local out = {}

	local function walk(node)
		for _, child in ipairs(instances[node].children) do
			out[#out + 1] = child
			walk(child)
		end
	end

	walk(self)
	return out
end

function methods.FindFirstChild(self, name, recursive)
	for _, child in ipairs(instances[self].children) do
		if instances[child].Name == name then
			return child
		end
	end

	emit("FindFirstChild miss " .. methods.GetFullName(self) .. " / " .. show(name))
	return nil
end

function methods.WaitForChild(self, name, timeout)
	for _, child in ipairs(instances[self].children) do
		if instances[child].Name == name then
			return child
		end
	end

	emit("WaitForChild created " .. methods.GetFullName(self) .. " / " .. show(name))
	return createInstance("Folder", name, self)
end

function methods.FindFirstChildOfClass(self, class)
	for _, child in ipairs(instances[self].children) do
		if instances[child].ClassName == class then
			return child
		end
	end

	emit("FindFirstChildOfClass miss " .. methods.GetFullName(self) .. " / " .. class)
	return nil
end

function methods.FindFirstChildWhichIsA(self, class)
	for _, child in ipairs(instances[self].children) do
		if methods.IsA(child, class) then
			return child
		end
	end

	return nil
end

function methods.FindFirstAncestor(self, name)
	local node = instances[self].parent

	while node do
		if instances[node].Name == name then
			return node
		end

		node = instances[node].parent
	end

	return nil
end

function methods.IsDescendantOf(self, other)
	local node = instances[self].parent

	while node do
		if node == other then
			return true
		end

		node = instances[node].parent
	end

	return false
end

function methods.IsAncestorOf(self, other)
	return methods.IsDescendantOf(other, self)
end

function methods.GetAttribute(self, name)
	local value = instances[self].attributes[name]
	emit("GetAttribute " .. methods.GetFullName(self) .. " " .. show(name) .. " -> " .. show(value))

	return value
end

function methods.GetAttributes(self)
	return table.clone(instances[self].attributes)
end

function methods.SetAttribute(self, name, value)
	emit("SetAttribute " .. methods.GetFullName(self) .. " " .. show(name) .. " = " .. show(value))
	instances[self].attributes[name] = value
end

function methods.GetAttributeChangedSignal(self, name)
	local data = instances[self]
	local key = "attr:" .. tostring(name)
	data.signals[key] = data.signals[key] or newSignal(data.Name .. " attribute " .. tostring(name))

	return data.signals[key]
end

function methods.GetPropertyChangedSignal(self, name)
	local data = instances[self]
	local key = "prop:" .. tostring(name)
	data.signals[key] = data.signals[key] or newSignal(data.Name .. " property " .. tostring(name))

	return data.signals[key]
end

function methods.Destroy(self)
	emit("Destroy " .. methods.GetFullName(self))
	self.Parent = nil
end

methods.Remove = methods.Destroy

function methods.Clone(self)
	return createInstance(instances[self].ClassName, instances[self].Name)
end

local function sent(kind, self, ...)
	local args = {}

	for i = 1, select("#", ...) do
		args[i] = show((select(i, ...)))
	end

	now(kind .. " " .. methods.GetFullName(self) .. " (" .. table.concat(args, ", ") .. ")")
end

function methods.FireServer(self, ...)
	sent("FireServer", self, ...)
end

function methods.InvokeServer(self, ...)
	sent("InvokeServer", self, ...)
	return nil
end

function methods.Fire(self, ...)
	sent("Fire", self, ...)
end

function methods.Invoke(self, ...)
	sent("Invoke", self, ...)
end

local game = createInstance("DataModel", "game")
local services = {}

local function service(name)
	if not services[name] then
		services[name] = createInstance(name, name, game)
	end

	return services[name]
end

function methods.GetService(_, name)
	emit("GetService " .. tostring(name))
	return service(name)
end

methods.FindService = methods.GetService

function methods.IsLoaded()
	return true
end

function methods.IsClient()
	return true
end

function methods.IsServer()
	return false
end

function methods.IsStudio()
	return false
end

function methods.IsRunning()
	return true
end

function methods.GetServerTimeNow()
	return 1795000000 + clock
end

function methods.GetPlayers()
	return { service("Players").LocalPlayer }
end

function methods.GetPlayerFromCharacter()
	return service("Players").LocalPlayer
end

function methods.GetState()
	return nil
end

function methods.GetPivot()
	return cframe()
end

function methods.GetMouseLocation()
	return { X = 0, Y = 0 }
end

function methods.IsKeyDown()
	return false
end

function methods.IsMouseButtonPressed()
	return false
end

function methods.GetKeysPressed()
	return {}
end

function methods.GetFocusedTextBox()
	return nil
end

function methods.GetTagged(_, tag)
	emit("GetTagged " .. show(tag))
	return {}
end

function methods.HasTag()
	return false
end

function methods.GetInstanceAddedSignal(_, tag)
	return newSignal("tag added " .. tostring(tag))
end

function methods.GetInstanceRemovedSignal(_, tag)
	return newSignal("tag removed " .. tostring(tag))
end

function methods.BindToRenderStep(_, name, priority, fn)
	emit("BindToRenderStep " .. show(name) .. " " .. tostring(priority))
	Mock.bound[#Mock.bound + 1] = fn
end

function methods.UnbindFromRenderStep() end

function methods.BindAction(_, name)
	emit("BindAction " .. show(name))
end

function methods.BindActionAtPriority(_, name)
	emit("BindAction " .. show(name))
end

function methods.UnbindAction() end

function methods.Raycast(_, origin, direction)
	emit("Raycast")
	return nil
end

function methods.GetPartBoundsInBox()
	return {}
end

function methods.GetPartsInPart()
	return {}
end

function methods.GetPartBoundsInRadius()
	return {}
end

Mock.bound = {}

local replicatedStorage = service("ReplicatedStorage")
local players = service("Players")
local workspace = service("Workspace")

for _, name in ipairs({
	"ReplicatedFirst",
	"RunService",
	"UserInputService",
	"ContextActionService",
	"CollectionService",
	"TweenService",
	"HttpService",
	"StarterGui",
	"GuiService",
	"Lighting",
	"SoundService",
	"Stats",
	"LogService",
	"ScriptContext",
	"ContentProvider",
	"CoreGui",
	"TextChatService",
}) do
	service(name)
end

local player = createInstance("Player", "LocalName", players)
players.LocalPlayer = player
instances[player].props.UserId = 111111111
instances[player].props.DisplayName = "LocalName"
instances[player].props.AccountAge = 400
local playerScripts = createInstance("PlayerScripts", "PlayerScripts", player)
createInstance("PlayerGui", "PlayerGui", player)
createInstance("Backpack", "Backpack", player)

local character = createInstance("Model", "LocalName", workspace)
instances[player].props.Character = character
local humanoid = createInstance("Humanoid", "Humanoid", character)

for k, v in pairs({
	WalkSpeed = 16,
	JumpPower = 50,
	JumpHeight = 7.2,
	Health = 100,
	MaxHealth = 100,
	HipHeight = 2,
	MoveDirection = vec3(),
	UseJumpPower = true,
	Sit = false,
	PlatformStand = false,
	AutoRotate = true,
	FloorMaterial = "Grass",
}) do
	instances[humanoid].props[k] = v
end

for _, name in ipairs({
	"HumanoidRootPart",
	"Head",
	"UpperTorso",
	"LowerTorso",
	"LeftFoot",
	"RightFoot",
	"LeftHand",
	"RightHand",
}) do
	local part = createInstance("Part", name, character)

	for k, v in pairs({
		Position = vec3(0, 5, 0),
		CFrame = cframe(vec3(0, 5, 0)),
		Size = vec3(2, 2, 1),
		AssemblyLinearVelocity = vec3(),
		Velocity = vec3(),
		AssemblyAngularVelocity = vec3(),
		Anchored = false,
		CanCollide = true,
		Transparency = 0,
	}) do
		instances[part].props[k] = v
	end
end

instances[character].props.PrimaryPart = character.HumanoidRootPart

local camera = createInstance("Camera", "Camera", workspace)
instances[workspace].props.CurrentCamera = camera
instances[workspace].props.Gravity = 196.2
instances[camera].props.CFrame = cframe(vec3(0, 8, 10))
instances[camera].props.FieldOfView = 70
instances[camera].props.ViewportSize = { X = 1920, Y = 1080 }
instances[camera].props.CameraType = "Custom"

local enumCache = {}

local function enumNode(path)
	if not enumCache[path] then
		local node = newproxy(true)
		local meta = getmetatable(node)

		meta.__index = function(_, k)
			if k == "Name" then
				return path:match("[^.]+$")
			elseif k == "Value" then
				return 0
			elseif k == "EnumType" then
				return enumNode(path:match("(.*)%.") or path)
			elseif k == "GetEnumItems" then
				return function()
					return {}
				end
			end

			return enumNode(path .. "." .. k)
		end

		meta.__tostring = function()
			return path
		end

		kinds[node] = "EnumItem"
		enumCache[path] = node
	end

	return enumCache[path]
end

function Mock.add(class, path)
	local node = game
	local parts = path:split(".")

	for i, part in ipairs(parts) do
		if i == 1 then
			node = service(part)
		else
			local found

			for _, child in ipairs(instances[node].children) do
				if instances[child].Name == part then
					found = child
				end
			end

			node = found or createInstance(i == #parts and class or "Folder", part, node)
		end
	end

	return node
end

local function chunkless(v)
	if realType(v) == "string" then
		return (v:gsub("%./(Players%.[%w_%.]-)%.luau:", "%1:"))
	end

	return v
end

function Mock.env(scriptName)
	local env = {}
	local script = createInstance("LocalScript", scriptName, playerScripts)

	local function fakeTypeof(v)
		local k = kinds[v]

		if k then
			return k
		end

		if realType(v) == "vector" then
			return "Vector3"
		end

		return realTypeof(v)
	end

	local shims = {}
	local names = {}

	local function native(f, name)
		local stand = coroutine.wrap(function(...)
			local args = table.pack(...)

			while true do
				args = table.pack(coroutine.yield(f(table.unpack(args, 1, args.n))))
			end
		end)

		shims[stand] = f
		names[stand] = name or ""

		if Mock.setname then
			Mock.setname(stand, name or "")
		end

		return stand
	end

	local function shadow(real, fake)
		if Mock.setname then
			return native(fake, (debug.info(real, "n")))
		end

		shims[real] = fake
		return real
	end

	local fakeOs = {
		clock = function()
			clock += 1e-5
			return clock
		end,
		time = function()
			return math.floor(1795000000 + clock)
		end,
		date = os.date,
		difftime = os.difftime,
	}

	local base = {
		game = game,
		Game = game,
		workspace = workspace,
		Workspace = workspace,
		script = script,
		task = task,
		os = fakeOs,
		tick = function()
			return 1795000000 + clock
		end,
		time = function()
			return clock - 1000
		end,
		elapsedTime = function()
			return clock
		end,
		wait = task.wait,
		spawn = task.spawn,
		delay = task.delay,
		print = function(...)
			now("print " .. show({ ... }))
		end,
		warn = function(...)
			now("warn " .. show({ ... }))
		end,
		Vector3 = {
			new = vec3,
			zero = vec3(),
			one = vec3(1, 1, 1),
			xAxis = vec3(1, 0, 0),
			yAxis = vec3(0, 1, 0),
			zAxis = vec3(0, 0, 1),
		},
		CFrame = {
			new = function(a, b, c)
				if realType(a) == "number" then
					return cframe(vec3(a, b, c))
				end

				return cframe(a)
			end,
			identity = cframe(),
			Angles = function()
				return cframe()
			end,
			fromEulerAnglesYXZ = function()
				return cframe()
			end,
			fromOrientation = function()
				return cframe()
			end,
			fromAxisAngle = function()
				return cframe()
			end,
			lookAt = function(a)
				return cframe(a)
			end,
			lookAlong = function(a)
				return cframe(a)
			end,
			fromMatrix = function(a)
				return cframe(a)
			end,
		},
		Instance = {
			new = function(class, parent)
				emit("Instance.new " .. tostring(class))
				return createInstance(class, class, parent)
			end,
		},
		Enum = enumNode("Enum"),
		require = function(m)
			emit("require " .. show(m))
			return anything("module:" .. (instances[m] and instances[m].Name or tostring(m)))
		end,
	}

	local members = {
		Vector2 = { "new" },
		Color3 = { "new", "fromRGB", "fromHSV", "fromHex", "toHSV" },
		UDim = { "new" },
		UDim2 = { "new", "fromScale", "fromOffset" },
		TweenInfo = { "new" },
		RaycastParams = { "new" },
		OverlapParams = { "new" },
		NumberRange = { "new" },
		NumberSequence = { "new" },
		ColorSequence = { "new" },
		NumberSequenceKeypoint = { "new" },
		ColorSequenceKeypoint = { "new" },
		Rect = { "new" },
		Region3 = { "new" },
		Ray = { "new" },
		PhysicalProperties = { "new" },
		BrickColor = { "new", "random", "palette" },
		DateTime = { "now", "fromUnixTimestamp", "fromUnixTimestampMillis", "fromIsoDate" },
		Random = { "new" },
		Font = { "new", "fromEnum", "fromName", "fromId" },
		SharedTable = { "new", "clone", "size", "update" },
		Path2DControlPoint = { "new" },
		PathWaypoint = { "new" },
		Axes = { "new" },
		Faces = { "new" },
		CatalogSearchParams = { "new" },
		DockWidgetPluginGuiInfo = { "new" },
		FloatCurveKey = { "new" },
		RotationCurveKey = { "new" },
		ValueCurveKey = { "new" },
		Region3int16 = { "new" },
		Vector2int16 = { "new" },
		Vector3int16 = { "new" },
		Content = { "fromUri", "fromObject", "fromAssetId" },
		Secret = { "new" },
	}

	for name, list in pairs(members) do
		local library = {}

		for _, member in ipairs(list) do
			library[member] = function(...)
				return anything(name .. "." .. member)(...)
			end
		end

		base[name] = table.freeze(library)
	end

	local real = {
		Vector2 = {
			new = vec2,
			max = function(a)
				return a
			end,
			min = function(a)
				return a
			end,
			zero = vec2(0, 0),
			one = vec2(1, 1),
			xAxis = vec2(1, 0),
			yAxis = vec2(0, 1),
		},
		UDim = { new = udim },
		UDim2 = {
			new = udim2,
			fromScale = function(x, y)
				return udim2(x, 0, y, 0)
			end,
			fromOffset = function(x, y)
				return udim2(0, x, 0, y)
			end,
		},
		Rect = { new = rect },
		Color3 = {
			new = color3,
			fromRGB = function(r, g, b)
				return color3((r or 0) / 255, (g or 0) / 255, (b or 0) / 255)
			end,
		},
		Path2DControlPoint = { new = controlPoint },
	}

	for name, list in pairs(real) do
		local library = table.clone(base[name])

		for key, value in pairs(list) do
			library[key] = value
		end

		base[name] = table.freeze(library)
	end

	base.UserSettings = anything("UserSettings")
	base.settings = anything("settings")

	for name, list in pairs({
		Vector3 = { "FromAxis", "FromNormalId", "fromAxis", "fromNormalId", "max", "min" },
		Instance = { "fromExisting" },
		CFrame = { "fromEulerAngles", "fromEulerAnglesXYZ", "fromRotationBetweenVectors" },
	}) do
		for _, member in ipairs(list) do
			base[name][member] = function(a)
				return a
			end
		end
	end

	for _, name in ipairs({ "Vector3", "CFrame", "Instance", "task" }) do
		local copy = table.clone(base[name])

		for key, value in pairs(copy) do
			if realType(value) == "function" then
				copy[key] = native(value, key)
			end
		end

		base[name] = table.freeze(copy)
	end

	for name in pairs(members) do
		local copy = table.clone(base[name])

		for key, value in pairs(copy) do
			if realType(value) == "function" then
				copy[key] = native(value, key)
			end
		end

		base[name] = table.freeze(copy)
	end

	local realOs = table.clone(getfenv().os)

	for key, value in pairs(fakeOs) do
		if realOs[key] and realOs[key] ~= value then
			realOs[key] = shadow(realOs[key], value)
		else
			realOs[key] = realOs[key] or value
		end
	end

	base.os = table.freeze(realOs)

	for _, name in ipairs({ "tick", "time", "elapsedTime", "wait", "spawn", "delay", "warn" }) do
		base[name] = native(base[name], name)
	end

	local realInfo = getfenv().debug.info

	shims[realInfo] = function(...)
		local target, options = ...
		local thread = realType(target) == "thread"

		if thread then
			return realInfo(...)
		end

		if names[target] then
			local out, n = {}, 0

			for letter in tostring(options):gmatch(".") do
				if letter == "s" then
					n += 1
					out[n] = "[C]"
				elseif letter == "l" then
					n += 1
					out[n] = -1
				elseif letter == "n" then
					n += 1
					out[n] = names[target]
				elseif letter == "a" then
					n += 1
					out[n] = 0
					n += 1
					out[n] = true
				elseif letter == "f" then
					n += 1
					out[n] = target
				end
			end

			return table.unpack(out, 1, n)
		end

		if realType(target) == "number" then
			return realInfo(target + 1, options)
		end

		return realInfo(...)
	end

	base.typeof = shadow(getfenv().typeof, fakeTypeof)
	base.print = shadow(getfenv().print, base.print)
	base.require = shadow(getfenv().require, base.require)

	for _, name in ipairs({
		"type",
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
		"gcinfo",
		"collectgarbage",
		"loadstring",
	}) do
		base[name] = getfenv()[name]
	end

	local realPcall, realTraceback = pcall, debug.traceback

	shims[realPcall] = function(f, ...)
		local r = table.pack(realPcall(f, ...))

		if not r[1] then
			r[2] = chunkless(r[2])
		end

		return table.unpack(r, 1, r.n)
	end

	shims[realTraceback] = function(...)
		return chunkless(realTraceback(...))
	end

	for name, f in pairs(methods) do
		engine[name] = engine[name] or native(f, name)
	end

	local realBuffer = table.clone(getfenv().buffer)
	realBuffer.readinteger, realBuffer.writeinteger = nil, nil
	base.buffer = table.freeze(realBuffer)
	local realUtf8 = table.clone(getfenv().utf8)

	for _, member in ipairs({ "graphemes", "nfcnormalize", "nfdnormalize" }) do
		realUtf8[member] = native(function(s)
			return s
		end, member)
	end

	base.utf8 = table.freeze(realUtf8)

	base.loadstring = shadow(getfenv().loadstring, function()
		return nil, "loadstring() is not available"
	end)

	local seenGlobals = {}
	base._G = {}
	base.shared = {}
	base._VERSION = "Luau"

	base.getfenv = Mock.setname and getfenv().getfenv
		or shadow(getfenv().getfenv, function(target)
			emit("getfenv " .. show(target))
			return env
		end)

	base.setfenv = getfenv().setfenv
	Mock.internal = { __shims = shims, __names = names }

	for real, fake in pairs(Mock.shims or {}) do
		shims[real] = fake
	end

	local realMeta = getmetatable

	base.getmetatable = shadow(realMeta, function(v)
		if v == env or realType(v) == "string" then
			return "The metatable is locked"
		end

		return realMeta(v)
	end)

	if Mock.hook then
		Mock.hook(base, native)
	end

	setmetatable(env, {
		__metatable = "The metatable is locked",
		__index = Mock.logGlobals and function(_, k)
			if not seenGlobals[k] then
				seenGlobals[k] = true
				emit("global " .. tostring(k) .. (base[k] == nil and " (nil)" or ""))
			end

			return base[k]
		end or base,
	})

	return env
end

function Mock.run(seconds)
	local step = 1 / 60
	local target = clock + seconds
	local runService = service("RunService")

	while clock < target do
		clock += step
		frame += 1
		local queued = deferred
		deferred = {}

		for _, item in ipairs(queued) do
			run(item[1], table.unpack(item[2], 1, item[2].n))
		end

		for i = #sleeping, 1, -1 do
			local item = sleeping[i]

			if item and item.at <= clock then
				table.remove(sleeping, i)

				if coroutine.status(item.co) == "suspended" then
					run(item.co, table.unpack(item.args, 1, item.args.n))
				end
			end
		end

		for _, name in ipairs({
			"PreRender",
			"RenderStepped",
			"PreAnimation",
			"PreSimulation",
			"Stepped",
			"PostSimulation",
			"Heartbeat",
		}) do
			local signal = instances[runService].signals[name]

			if signal then
				if name == "Stepped" then
					fire(signal, clock - 1000, step)
				else
					fire(signal, step)
				end
			end
		end

		for _, fn in ipairs(Mock.bound) do
			run(coroutine.create(fn), step)
		end
	end
end

function Mock.report()
	print("=== SENT (" .. #events .. ")")

	for i = 1, math.min(#events, 300) do
		print(events[i])
	end

	print("=== TOUCHED (" .. #order .. " distinct)")

	for i = 1, math.min(#order, 1500) do
		local item = order[i]

		print(
			string.format("%8.2f %s%s", item.t, item.line, counts[item.line] > 1 and "  x" .. counts[item.line] or "")
		)
	end
end

Mock.show = show
Mock.emit = emit

return Mock