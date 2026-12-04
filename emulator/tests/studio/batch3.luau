local function S(n)
	return game:GetService(n)
end

local plr = S("Players").LocalPlayer
local char = plr.Character or plr.CharacterAdded:Wait()
local hum = char:WaitForChild("Humanoid")
local V = Vector3.new

local function names(list)
	local out = {}

	for _, x in list do
		table.insert(out, x.Name)
	end

	return table.concat(out, ",")
end

P("string forms", function()
	local p = Instance.new("Part")

	return tostring(p),
		tostring(Enum.KeyCode),
		tostring(Enum),
		tostring(RaycastParams.new()),
		tostring(OverlapParams.new()),
		tostring(TweenInfo.new()),
		tostring(Random.new(1)):match("^%a+")
end)

P("typeof", function()
	return typeof(Enum.KeyCode),
		typeof(RaycastParams.new()),
		typeof(Random.new()),
		typeof(DateTime.now()),
		typeof(game.Changed),
		typeof(Vector3int16.new()),
		type(newproxy()),
		typeof(coroutine.running()),
		typeof(buffer.create(1)),
		typeof(vector.zero)
end)

P("tostring cf", function()
	return tostring(CFrame.new(1.5, -2, 3) * CFrame.Angles(0, math.pi / 2, 0)),
		tostring(V(1 / 3, 1e10, -1e-10)),
		tostring(UDim2.new(0.5, 1, 1 / 3, -2)),
		tostring(Color3.new(1 / 3, 0, 1))
end)

P("numbers", function()
	return tostring(0.1 + 0.2),
		tostring(1e21),
		tostring(-0),
		tostring(1 / 0),
		tostring(0 / 0),
		string.format("%d", 2 ^ 31),
		string.format("%i", -3.7),
		tostring(100000000000000)
end)

P("json", function()
	local H = S("HttpService")

	return H:JSONEncode({ 1.5, 0.1, -0, 1e100, "é\n\0", true, {}, { a = {} } }),
		H:JSONEncode({}),
		H:JSONEncode("a/b"),
		H:JSONEncode({ [1] = 1, [3] = 3 }),
		H:JSONEncode(0 / 0),
		H:JSONEncode(math.huge)
end)

P("json bad", function()
	local H = S("HttpService")
	local out = {}

	for _, f in
		{
			function()
				return H:JSONDecode("")
			end,
			function()
				return H:JSONDecode("{")
			end,
			function()
				return H:JSONDecode("[1,]")
			end,
			function()
				return H:JSONEncode(print)
			end,
			function()
				local t = {}
				t.t = t

				return H:JSONEncode(t)
			end,
		}
	do
		local ok, e = pcall(f)
		table.insert(out, tostring(ok) .. " " .. (tostring(e):gsub("^[%w_%.]+:%d+: ", "")))
	end

	return table.concat(out, " ; ")
end)

P("guid", function()
	local g = S("HttpService"):GenerateGUID()
	return #g, g:sub(1, 1), g == g:upper(), #S("HttpService"):GenerateGUID(false)
end)

P("urlencode", function()
	return S("HttpService"):UrlEncode("a b&c=d/é~_-.!*'()")
end)

P("attributes changed", function()
	local f = Instance.new("Folder")
	local o = {}

	f.AttributeChanged:Connect(function(n)
		table.insert(o, n)
	end)

	f.Changed:Connect(function(n)
		table.insert(o, "changed " .. n)
	end)

	f:SetAttribute("a", 1)
	f:SetAttribute("a", nil)
	f.Name = "x"
	task.wait()

	return table.concat(o, ",")
end)

P("ancestry", function()
	local o = {}
	local f = Instance.new("Folder")

	f.AncestryChanged:Connect(function(c, p)
		table.insert(o, c.Name .. ">" .. tostring(p and p.Name))
	end)

	local g = Instance.new("Model")
	f.Parent = g
	g.Parent = workspace
	g.Parent = nil
	f.Parent = nil
	task.wait()

	return table.concat(o, ",")
end)

P("destroying", function()
	local o = {}
	local f = Instance.new("Folder")
	local c = Instance.new("Folder", f)
	c.Name = "kid"

	f.Destroying:Connect(function()
		table.insert(o, "parent " .. #f:GetChildren())
	end)

	c.Destroying:Connect(function()
		table.insert(o, "kid " .. tostring(c.Parent))
	end)

	c.AncestryChanged:Connect(function()
		table.insert(o, "ancestry")
	end)

	f:Destroy()
	task.wait()

	return table.concat(o, ",")
end)

P("child signals", function()
	local o = {}
	local m = Instance.new("Folder")

	m.ChildAdded:Connect(function(c)
		table.insert(o, "add " .. c.Name)
	end)

	m.DescendantAdded:Connect(function(c)
		table.insert(o, "desc " .. c.Name)
	end)

	m.ChildRemoved:Connect(function(c)
		table.insert(o, "rem " .. c.Name)
	end)

	m.DescendantRemoving:Connect(function(c)
		table.insert(o, "removing " .. c.Name)
	end)

	local a = Instance.new("Folder")
	a.Name = "a"
	local b = Instance.new("Folder", a)
	b.Name = "b"
	a.Parent = m
	a.Parent = nil
	task.wait()

	return table.concat(o, ",")
end)

P("find", function()
	local m = Instance.new("Model")
	local a = Instance.new("Part", m)
	a.Name = "x"
	local b = Instance.new("Folder", a)
	b.Name = "y"

	return m:FindFirstChild("y"),
		m:FindFirstChild("y", true),
		m:FindFirstChildOfClass("Folder"),
		m:FindFirstChildWhichIsA("BasePart"),
		b:FindFirstAncestor("x"),
		b:FindFirstAncestorOfClass("Model"),
		#m:QueryDescendants("Folder")
end)

P("clone", function()
	local m = Instance.new("Model")
	local p = Instance.new("Part", m)
	local w = Instance.new("ObjectValue", m)
	w.Value = p
	local c = m:Clone()
	local x = Instance.new("Folder")
	x.Archivable = false

	return c.Value.Value == c.Part, x:Clone(), c.Parent
end)

P("destroy lock", function()
	local f = Instance.new("Folder")
	f:Destroy()

	local ok, e = pcall(function()
		f.Parent = workspace
	end)

	return ok, e, f.Name
end)

P("collection", function()
	local C = S("CollectionService")
	local f = Instance.new("Folder")
	local o = {}

	C:GetInstanceAddedSignal("zz"):Connect(function()
		table.insert(o, "add")
	end)

	C:GetInstanceRemovedSignal("zz"):Connect(function()
		table.insert(o, "rem")
	end)

	C:AddTag(f, "zz")
	table.insert(o, tostring(#C:GetTagged("zz")))
	f.Parent = workspace
	task.wait()
	table.insert(o, tostring(#C:GetTagged("zz")))
	f.Parent = nil
	task.wait()

	return table.concat(o, ",")
end)

P("values", function()
	local i = Instance.new("IntValue")
	local o = {}

	i.Changed:Connect(function(v)
		table.insert(o, tostring(v))
	end)

	i.Value = 5.7
	i.Value = 6
	i.Value = -2.5
	local n = Instance.new("NumberValue")
	n.Value = "7"
	local s = Instance.new("StringValue")
	s.Value = 5
	local b = Instance.new("BoolValue")
	b.Value = 1
	task.wait()

	return table.concat(o, ","), i.Value, n.Value, s.Value, b.Value
end)

P("raycast self", function()
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = V(4, 4, 4)
	p.Position = V(0, 500, 0)
	p.Parent = workspace
	local r = workspace:Raycast(V(0, 510, 0), V(0, -20, 0))

	return r.Instance == p, r.Position, r.Normal, r.Distance, r.Material, workspace:Raycast(V(0, 500, 0), V(0, -20, 0))
end)

P("bounds", function()
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = V(4, 4, 4)
	p.Position = V(0, 600, 0)
	p.Parent = workspace

	return #workspace:GetPartBoundsInBox(CFrame.new(0, 600, 0), V(1, 1, 1)),
		#workspace:GetPartBoundsInRadius(V(0, 604, 0), 3),
		#workspace:GetPartsInPart(p),
		#p:GetTouchingParts()
end)

P("humanoid state events", function()
	local o = {}

	local c = hum.StateChanged:Connect(function(a, b)
		table.insert(o, a.Name .. ">" .. b.Name)
	end)

	local j = hum.Jumping:Connect(function(x)
		table.insert(o, "jumping " .. tostring(x))
	end)

	local f = hum.FreeFalling:Connect(function(x)
		table.insert(o, "falling " .. tostring(x))
	end)

	hum.Jump = true
	task.wait(1.5)
	c:Disconnect()
	j:Disconnect()
	f:Disconnect()

	return table.concat(o, ",")
end)

P("health", function()
	local h = Instance.new("Humanoid")
	local o = {}

	h.HealthChanged:Connect(function(v)
		table.insert(o, tostring(v))
	end)

	h.Health = 50
	h:TakeDamage(10)
	h.Health = 500
	h.MaxHealth = 20
	task.wait()

	return table.concat(o, ","), h.Health
end)

P("tool events", function()
	local t = Instance.new("Tool")
	t.RequiresHandle = false
	t.Parent = plr.Backpack
	local o = {}

	t.Equipped:Connect(function(m)
		table.insert(o, "equipped " .. typeof(m))
	end)

	t.Unequipped:Connect(function()
		table.insert(o, "unequipped")
	end)

	t.Activated:Connect(function()
		table.insert(o, "activated")
	end)

	t:Activate()
	hum:EquipTool(t)
	task.wait(0.2)
	t:Activate()
	task.wait()
	local where = t.Parent == char
	hum:UnequipTools()
	task.wait(0.2)
	local back = t.Parent.Name
	t:Destroy()

	return table.concat(o, ","), where, back
end)

P("sound", function()
	local s = Instance.new("Sound")
	local o = {}

	s.Played:Connect(function()
		table.insert(o, "played")
	end)

	s.Stopped:Connect(function()
		table.insert(o, "stopped")
	end)

	s.Paused:Connect(function()
		table.insert(o, "paused")
	end)

	s.Resumed:Connect(function()
		table.insert(o, "resumed")
	end)

	s.Parent = workspace
	s:Play()
	s:Pause()
	s:Resume()
	s:Stop()
	task.wait(0.2)

	return table.concat(o, ","), s.IsPlaying, s.Playing, s.IsLoaded, s.TimeLength
end)

P("tween props", function()
	local f = Instance.new("Frame")
	local t = S("TweenService"):Create(f, TweenInfo.new(1), { Size = UDim2.new(1, 0, 1, 0) })
	local a = t.PlaybackState
	t:Play()
	local b = t.PlaybackState
	t:Pause()
	local c = t.PlaybackState
	t:Cancel()

	return a, b, c, t.PlaybackState, t.Instance == f, t.TweenInfo.Time
end)

P("tween bad", function()
	local out = {}

	for _, f in
		{
			function()
				return S("TweenService"):Create(Instance.new("Part"), TweenInfo.new(1), { Nope = 1 })
			end,
			function()
				return S("TweenService"):Create(Instance.new("Part"), TweenInfo.new(1), { Name = "x" })
			end,
			function()
				return S("TweenService"):Create(Instance.new("Part"), TweenInfo.new(1), { Transparency = "x" })
			end,
			function()
				return S("TweenService"):Create(nil, TweenInfo.new(1), {})
			end,
		}
	do
		local ok, e = pcall(f)
		table.insert(out, tostring(ok) .. " " .. (tostring(e):gsub("^[%w_%.]+:%d+: ", "")))
	end

	return table.concat(out, " ; ")
end)

P("cas", function()
	local C = S("ContextActionService")
	C:BindAction("zz", function() end, false, Enum.KeyCode.F)
	local i = C:GetAllBoundActionInfo().zz
	local keys = {}

	for k in i do
		table.insert(keys, k)
	end

	table.sort(keys)
	C:UnbindAction("zz")

	return table.concat(keys, ",")
end)

P("uis idle", function()
	local U = S("UserInputService")

	return U:GetMouseButtonsPressed(),
		U:GetKeysPressed(),
		U:IsKeyDown(Enum.KeyCode.W),
		U:GetFocusedTextBox(),
		U:GetLastInputType().Name == U:GetLastInputType().Name
end)

P("starter", function()
	return names(S("StarterGui"):GetChildren()),
		S("StarterPlayer"):FindFirstChild("StarterPlayerScripts") ~= nil,
		S("Players").RespawnTime,
		S("Players").CharacterAutoLoads,
		workspace.Gravity,
		workspace.FallenPartsDestroyHeight,
		workspace.StreamingEnabled
end)

P("services names", function()
	local out = {}

	for _, n in
		{
			"RunService",
			"UserInputService",
			"ContextActionService",
			"TeleportService",
			"ScriptContext",
			"Stats",
			"JointsService",
			"NetworkClient",
		}
	do
		table.insert(out, S(n).Name)
	end

	return table.concat(out, ",")
end)

P("script", function()
	return script.Name,
		script.Parent.Name,
		script:GetFullName():match("^Players%.") ~= nil,
		script.Enabled,
		script.RunContext,
		debug.info(1, "s"):match("^Players%.") ~= nil
end)

P("traceback", function()
	local t = debug.traceback("m")
	return (t:gsub("[%w_%.]+:", "S:"):sub(1, 40))
end)

P("error with table", function()
	local ok, e = pcall(error, { code = 1 })
	local ok2, e2 = pcall(error, "x", 0)
	local ok3, e3 = pcall(error)

	return e.code, e2, e3
end)

P("require bad", function()
	local out = {}

	for _, f in
		{
			function()
				return require(1)
			end,
			function()
				return require("nope")
			end,
			function()
				return require(workspace)
			end,
			function()
				return require(nil)
			end,
		}
	do
		local ok, e = pcall(f)
		table.insert(out, (tostring(e):gsub("^[%w_%.]+:%d+: ", "")))
	end

	return table.concat(out, " ; ")
end)

P("wait for child timeout", function()
	local a = os.clock()
	local r = workspace:WaitForChild("Nope", 0.3)

	return r, os.clock() - a >= 0.29
end)