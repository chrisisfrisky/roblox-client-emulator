local function try(n, f)
	local r = table.pack(pcall(f))
	print(r[1] and "ok" or "ERR", n, table.unpack(r, 2, r.n))
end

local Players = game:GetService("Players")
local p = Players.LocalPlayer
local RepS = game:GetService("ReplicatedStorage")

try("remote", function()
	local e = Instance.new("RemoteEvent")
	e.Parent = RepS
	e:FireServer("a", { b = 1 }, Vector3.one)
	local u = Instance.new("UnreliableRemoteEvent", RepS)
	u:FireServer(1)

	return e.Name
end)

try("invoke", function()
	local f = Instance.new("RemoteFunction", RepS)
	local done = "yielding"

	task.spawn(function()
		done = select("#", f:InvokeServer("x"))
	end)

	task.wait(1)
	return done
end)

try("http", function()
	return game:GetService("HttpService"):RequestAsync({ Url = "http://x" })
end)

try("getasync", function()
	return game:GetService("HttpService"):GetAsync("http://x")
end)

try("require id", function()
	return require(1)
end)

try("require str", function()
	return require("x")
end)

try("loadstring", function()
	return loadstring
end)

try("identity", function()
	return printidentity()
end)

try("globals", function()
	return _G,
		shared,
		getfenv,
		setfenv,
		newproxy,
		typeof(newproxy(true)),
		ypcall,
		Spawn,
		Delay,
		Wait,
		stats,
		Stats,
		Version,
		Game,
		Workspace,
		DebuggerManager
end)

try("exploit globals", function()
	return identifyexecutor,
		getgenv,
		hookfunction,
		checkcaller,
		Drawing,
		syn,
		request,
		http,
		getrawmetatable,
		islclosure
end)

try("children", function()
	local f = Instance.new("Folder")
	local log = {}

	f.ChildAdded:Connect(function(c)
		table.insert(log, "+" .. c.Name)
	end)

	f.DescendantAdded:Connect(function(c)
		table.insert(log, "d" .. c.Name)
	end)

	f.ChildRemoved:Connect(function(c)
		table.insert(log, "-" .. c.Name)
	end)

	f.Parent = workspace
	local a = Instance.new("Folder", f)
	local b = Instance.new("Folder", a)
	b.Name = "B"
	a:Destroy()

	return table.concat(log, " ")
end)

try("ancestry", function()
	local f = Instance.new("Folder")
	local n = 0

	f.AncestryChanged:Connect(function()
		n += 1
	end)

	f.Destroying:Connect(function()
		n += 10
	end)

	f.Parent = workspace
	f:Destroy()

	return n, f.Parent
end)

try("prop", function()
	local part = Instance.new("Part")
	local log = {}

	part:GetPropertyChangedSignal("Position"):Connect(function()
		table.insert(log, "pos")
	end)

	part:GetPropertyChangedSignal("CFrame"):Connect(function()
		table.insert(log, "cf")
	end)

	part.Changed:Connect(function(k)
		table.insert(log, k)
	end)

	part.Position = Vector3.new(0, 5, 0)
	part.Size = Vector3.new(1, 1, 1)
	part.BrickColor = BrickColor.new("Bright red")

	return table.concat(log, " ")
end)

try("attrs", function()
	local f = Instance.new("Folder")
	local n

	f.AttributeChanged:Connect(function(k)
		n = k
	end)

	f:SetAttribute("a", 1)
	return n, f:GetAttributes().a
end)

try("tags", function()
	local C = game:GetService("CollectionService")
	local f = Instance.new("Folder", workspace)
	local n = 0

	C:GetInstanceAddedSignal("t"):Connect(function()
		n += 1
	end)

	C:AddTag(f, "t")
	return n, #C:GetTagged("t"), f:HasTag("t")
end)

try("tween", function()
	local T = game:GetService("TweenService")
	local part = Instance.new("Part", workspace)
	part.Anchored = true
	local t = T:Create(part, TweenInfo.new(0.2), { Position = Vector3.new(0, 10, 0), Transparency = 1 })
	local state

	t.Completed:Connect(function(s)
		state = s
	end)

	t:Play()
	task.wait(0.4)

	return state, part.Position, part.Transparency
end)

try("bind", function()
	local R = game:GetService("RunService")
	local n = 0

	R:BindToRenderStep("x", Enum.RenderPriority.Camera.Value, function()
		n += 1
	end)

	task.wait(0.1)
	R:UnbindFromRenderStep("x")

	return n
end)

try("cas", function()
	local C = game:GetService("ContextActionService")
	C:BindAction("a", function() end, true, Enum.KeyCode.E)
	C:SetTitle("a", "x")
	C:SetPosition("a", UDim2.new())

	return C:GetButton("a"), C:GetAllBoundActionInfo().a.title
end)

try("model", function()
	local m = Instance.new("Model", workspace)
	local part = Instance.new("Part", m)
	part.Anchored = true
	m.PrimaryPart = part
	m:SetPrimaryPartCFrame(CFrame.new(0, 20, 0))
	local cf, size = m:GetBoundingBox()

	return cf.Position, size, m:GetExtentsSize(), m:GetPivot().Position
end)

try("weld", function()
	local a, b = Instance.new("Part", workspace), Instance.new("Part", workspace)
	a.Anchored = true
	local w = Instance.new("WeldConstraint", a)
	w.Part0 = a
	w.Part1 = b
	a.CFrame = CFrame.new(5, 5, 5)

	return w.Enabled, #a:GetConnectedParts()
end)

try("scripts", function()
	local s = Instance.new("LocalScript")
	s.Disabled = true
	s.Parent = p.PlayerGui

	return s.Enabled, s.Disabled
end)

try("module", function()
	local m = Instance.new("ModuleScript")
	return require(m)
end)

try("new refused", function()
	return Instance.new("Player")
end)

try("debugid", function()
	return workspace:GetDebugId()
end)

try("getobjects", function()
	return game:GetObjects("rbxassetid://1")
end)

try("error table", function()
	local ok, e = pcall(error, { code = 1 })
	return ok, e.code
end)

try("logs", function()
	local L = game:GetService("LogService")
	local got = {}

	L.MessageOut:Connect(function(m, t)
		table.insert(got, t.Name .. ":" .. m)
	end)

	game:GetService("ScriptContext").Error:Connect(function(m)
		table.insert(got, "E:" .. m)
	end)

	warn("w1")
	task.spawn(error, "boom")
	task.wait(0.1)

	return table.concat(got, " | ")
end)

try("traceback", function()
	local function f()
		return debug.traceback("msg", 1)
	end

	return f()
end)

try("info", function()
	return debug.info(print, "snaf")
end)

try("random", function()
	local r = Random.new(1)
	return r:NextInteger(1, 100), r:NextNumber(), math.random(1, 1)
end)

try("datetime", function()
	return DateTime.fromUnixTimestamp(0):ToIsoDate(),
		DateTime.now().UnixTimestamp > 0,
		os.date("!*t", 0).year,
		os.date("%H:%M", 3600) ~= nil
end)

try("enum", function()
	return #Enum.Material:GetEnumItems(), Enum.KeyCode.E.Value, Enum.KeyCode:FromName("E"), Enum.KeyCode:FromValue(101)
end)

try("cframe", function()
	local c = CFrame.Angles(0, math.pi / 2, 0) * CFrame.new(0, 0, -5)
	return c.Position, c.LookVector, c:ToEulerAnglesYXZ(), CFrame.lookAlong(Vector3.zero, Vector3.xAxis).RightVector
end)

try("physics", function()
	local part = Instance.new("Part", workspace)
	part.Position = Vector3.new(30, 50, 30)
	task.wait(0.5)

	return part.Position.Y < 50, part.AssemblyLinearVelocity.Y < 0, part:GetMass()
end)

try("seat", function()
	local h = p.Character.Humanoid
	h:MoveTo(Vector3.new(5, 3, 0))
	local reached = h.MoveToFinished:Wait()

	return reached, p.Character.HumanoidRootPart.Position
end)

try("jump", function()
	local h = p.Character.Humanoid
	local states = {}

	h.StateChanged:Connect(function(_, n)
		table.insert(states, n.Name)
	end)

	h.Jump = true
	task.wait(1.5)

	return table.concat(states, " ")
end)

try("damage", function()
	local h = p.Character.Humanoid
	local seen

	h.HealthChanged:Connect(function(v)
		seen = v
	end)

	h:TakeDamage(10)
	return h.Health, seen, h.MaxHealth
end)

try("respawn", function()
	local h = p.Character.Humanoid
	local died = false

	h.Died:Connect(function()
		died = true
	end)

	h.Health = 0
	local c = p.CharacterAdded:Wait()

	return died, c.Name, c:WaitForChild("HumanoidRootPart").ClassName, c.Parent
end)

try("gc", function()
	local weak = setmetatable({}, { __mode = "v" })
	weak[1] = {}

	return weak[1] ~= nil, gcinfo() > 100
end)

try("teleport", function()
	game:GetService("TeleportService"):Teleport(1, p)
	return "sent"
end)

try("purchase", function()
	game:GetService("MarketplaceService"):PromptProductPurchase(p, 1)
	return "sent"
end)

try("kick", function()
	local got = ""
	p:Kick("bye")

	return got
end)