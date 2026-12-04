local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local lp = Players.LocalPlayer

local function pc(f, ...)
	local r = table.pack(pcall(f, ...))
	local out = {}

	for i = 2, r.n do
		out[#out + 1] = typeof(r[i]) .. ":" .. tostring(r[i]):gsub("^[%w_%.]+:%d+: ", ""):gsub("0x%x+", "ADDR")
	end

	return (r[1] and "ok " or "err ") .. table.concat(out, " ; ")
end

local E = Enum.Material.Grass

P("isa none", function()
	return pc(E.IsA)
end)

P("isa number", function()
	return pc(E.IsA, 1)
end)

P("isa string", function()
	return pc(E.IsA, "Material")
end)

P("isa table", function()
	return pc(E.IsA, {})
end)

P("isa self only", function()
	return pc(E.IsA, E)
end)

P("isa other", function()
	return pc(E.IsA, Enum.Material, "Material")
end)

P("fromname none", function()
	return pc(Enum.Material.FromName)
end)

P("fromname self", function()
	return pc(Enum.Material.FromName, Enum.Material)
end)

P("fromvalue none", function()
	return pc(Enum.Material.FromValue)
end)

P("getenumitems none", function()
	return pc(Enum.Material.GetEnumItems)
end)

P("getenums arg", function()
	return pc(Enum.GetEnums, 1)
end)

P("no self", function()
	local out = {}

	for _, f in
		{
			RunService.IsStudio,
			RunService.IsClient,
			RunService.IsServer,
			game.GetChildren,
			game.ClearAllChildren,
			game.WaitForChild,
			Instance.new("Folder").ChildRemoved.Connect,
		}
	do
		table.insert(out, pc(f))
	end

	return table.concat(out, " / ")
end)

P("udim self", function()
	return pc(game.ClearAllChildren, UDim2.new(), 142692192)
end)

P("disconnect", function()
	local c = game.ChildRemoved:Connect(function() end)
	return pc(c.Disconnect), pc(c.Disconnect, nil), pc(c.Disconnect, c), c.Connected, typeof(c), tostring(c)
end)

P("signal text", function()
	return tostring(game.ChildRemoved),
		tostring(workspace.DescendantAdded),
		tostring(Instance.new("Folder").ChildRemoved),
		tostring(game:GetService("HttpService").ChildRemoved),
		tostring(RunService.ChildRemoved),
		tostring(RunService),
		RunService.Name
end)

P("server from runservice", function()
	return RunService:IsServer(), RunService:IsStudio(), RunService:IsClient()
end)

for _, name in { "game", "workspace", "folder", "http", "run" } do
	P("wait coroutine " .. name, function()
		local target = name == "game" and game
			or name == "workspace" and workspace
			or name == "folder" and Instance.new("Folder")
			or game:GetService(name == "http" and "HttpService" or "RunService")

		local co = coroutine.create(function()
			return target.DescendantAdded:Wait()
		end)

		local r1 = table.pack(coroutine.resume(co))
		local s1 = coroutine.status(co)
		local r2 = table.pack(coroutine.resume(co, "x"))

		return r1.n, tostring(r1[1]), tostring(r1[2]), s1, r2.n, tostring(r2[1]), tostring(r2[2]), coroutine.status(co)
	end)
end

P("wait wrap", function()
	local f = Instance.new("Folder")

	local w = coroutine.wrap(function()
		return f.DescendantAdded:Wait()
	end)

	local a = pc(w)
	local b = pc(w, "y")
	local c = pc(w)
	Instance.new("Folder", f)

	return a, b, c
end)

P("resume then fire", function()
	local got = {}

	local c = game:GetService("LogService").MessageOut:Connect(function(m, t)
		table.insert(got, t.Name .. " " .. m)
	end)

	local f = Instance.new("Folder")

	local co = coroutine.create(function()
		f.ChildAdded:Wait()
	end)

	coroutine.resume(co)
	coroutine.resume(co)
	local status = coroutine.status(co)
	Instance.new("Folder", f)
	task.wait(0.2)
	c:Disconnect()

	return status, table.concat(got, " | ")
end)

P("close then fire", function()
	local got = {}

	local c = game:GetService("LogService").MessageOut:Connect(function(m, t)
		table.insert(got, t.Name .. " " .. m)
	end)

	local f = Instance.new("Folder")

	local co = coroutine.create(function()
		f.ChildAdded:Wait()
	end)

	coroutine.resume(co)
	local closed = pc(coroutine.close, co)
	Instance.new("Folder", f)
	task.wait(0.2)
	c:Disconnect()

	return closed, table.concat(got, " | ")
end)

P("setfenv builtins", function()
	local out = {}

	for _, f in { print, setfenv, game.GetChildren, E.IsA, Enum.Material.FromName, Random.new, math.floor, task.wait } do
		table.insert(out, pc(setfenv, f, {}))
	end

	return table.concat(out, " / ")
end)

P("debug names", function()
	local n = {}

	for k, v in debug do
		table.insert(n, k .. "=" .. type(v))
	end

	table.sort(n)
	return table.concat(n, ",")
end)

for _, name in
	{
		"dumpheap",
		"dumprefs",
		"loadmodule",
		"tracerefs",
		"dumpcodesize",
		"getmemorycategory",
		"resetmemorycategory",
		"profileend",
		"profilebegin",
		"setmemorycategory",
	}
do
	P("debug." .. name, function()
		local f = debug[name]
		local a, n, v = debug.info(f, "san")

		return pc(f),
			pc(f, "x"),
			pc(f, 1),
			tostring(a) .. " " .. tostring(n) .. " " .. tostring(v),
			(debug.info(f, "n")),
			pc(setfenv, f, {})
	end)
end

P("random table", function()
	return pc(Random.new, {})
end)

P("random draws", function()
	local r = Random.new(1246026272)
	local s = Random.new(1715508188)
	local c = s:Clone()

	return r:NextNumber(),
		r:NextInteger(230, 464),
		r:NextNumber(),
		s:NextNumber(),
		c:NextNumber(),
		c:NextInteger(487, 1018)
end)

P("descendant", function()
	local ps = lp:WaitForChild("PlayerScripts")

	return ps:IsDescendantOf(lp),
		ps.Parent == lp,
		ps.Name,
		ps.ClassName,
		pc(ps.GetFullName, ps),
		#Players:GetPlayers() > 0
end)

P("enum from", function()
	return tostring(Enum.HumanoidDisplayDistanceType.FromName(Enum.HumanoidDisplayDistanceType, "Subject")),
		pc(Enum.HumanoidDisplayDistanceType.FromValue, Enum.HumanoidDisplayDistanceType, 1)
end)