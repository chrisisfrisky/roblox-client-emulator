local function f(n)
	local p = Instance.new("Part")
	p.Name = n
	p.Anchored = false
	p.CanCollide = false

	return p
end

P("lerp identity", function()
	local v = Vector3.new()
	return v.Lerp == v.Lerp, rawequal(v.Dot, v.Dot)
end)

P("bindable copies", function()
	local e = Instance.new("BindableEvent")
	local got = {}

	e.Event:Connect(function(t)
		table.insert(got, t)
	end)

	e.Event:Connect(function(t)
		table.insert(got, t)
	end)

	e:Fire({ 1 })
	task.wait()

	return got[1] == got[2]
end)

P("value order", function()
	local out = {}

	for _, c in { "IntValue", "BoolValue" } do
		local v = Instance.new(c)
		local seen = {}

		v.Changed:Connect(function()
			table.insert(seen, "C")
		end)

		v:GetPropertyChangedSignal("Value"):Connect(function()
			table.insert(seen, "P")
		end)

		v.Value = c == "BoolValue" and true or 5
		task.wait()
		table.insert(out, c .. ":" .. table.concat(seen))
	end

	return table.concat(out, " ")
end)

P("nav write", function()
	local g = game:GetService("GuiService")
	g.CoreGuiNavigationEnabled = false

	return g.CoreGuiNavigationEnabled
end)

P("wait nan", function()
	local t = os.clock()
	task.wait(0 / 0)

	return os.clock() - t < 1
end)

P("wait in sort", function()
	local m

	table.sort({ 2, 1 }, function(a, b)
		m = m or select(2, pcall(task.wait, "x"))
		return a < b
	end)

	return m
end)

P("parent mouse", function()
	local m = game.Players.LocalPlayer:GetMouse()
	m.Parent = workspace
end)

P("parent playergui", function()
	local g = game.Players.LocalPlayer.PlayerGui
	g.Parent = g.Parent
end)

P("self camera", function()
	workspace.CurrentCamera.Parent = workspace.CurrentCamera
end)

P("terrain", function()
	local t = workspace.Terrain
	return t.IsSmooth, t.GrassLength, t.ExtentsSize, t.MaxExtents
end)

P("players counts", function()
	return game.Players.NumPlayers, game.Players.PreferredPlayers
end)

P("textbounds loose", function()
	local l = Instance.new("TextLabel")
	return l.TextBounds, l.LocalizedText
end)

P("server region", function()
	return game.ServerRegion
end)

P("animator parent", function()
	Instance.new("Animator").Parent = workspace
end)

P("bone parent", function()
	Instance.new("Bone", Instance.new("Folder"))
end)

P("tween spring", function()
	local g = Instance.new("ScreenGui")
	g.Parent = game.Players.LocalPlayer.PlayerGui
	local fr = Instance.new("Frame")
	fr.Parent = g
	local ok, e = pcall(fr.TweenPosition, fr, UDim2.new(), "Out", "Spring")
	g:Destroy()

	return ok, e
end)

P("camera writes", function()
	local c = Instance.new("Camera")
	c.ProjectionType = Enum.ProjectionType.Orthographic

	return c.ProjectionType
end)

P("emitter clamp", function()
	local e = Instance.new("ParticleEmitter")
	e.TimeScale = 7

	return e.TimeScale
end)

P("collision create", function()
	game:GetService("PhysicsService"):CreateCollisionGroup("Default")
end)

P("json hex", function()
	return game:GetService("HttpService"):JSONEncode("\1\31")
end)

P("json lead zero", function()
	return game:GetService("HttpService"):JSONDecode("01")
end)

P("json thread dict", function()
	return game:GetService("HttpService"):JSONEncode({ a = coroutine.create(print) })
end)

P("range tostring", function()
	return tostring(NumberRange.new(1 / 3)), tostring(UDim.new(0, 3e9))
end)

P("caps contains", function()
	return SecurityCapabilities.new(Enum.SecurityCapability.Network):Contains(Enum.SecurityCapability.Network)
end)

P("caps current", function()
	return tostring(SecurityCapabilities.fromCurrent())
end)

P("curvekey", function()
	local k = ValueCurveKey.new(1, 2)
	k.Time = 3

	return k.Time, k.Interpolation, tostring(k)
end)

P("decal views", function()
	local d = Instance.new("Decal")
	local s = {}

	d.Changed:Connect(function(n)
		table.insert(s, n)
	end)

	d.Texture = "rbxassetid://1"
	task.wait()

	return d.ColorMap, table.concat(s, ",")
end)

P("item changed", function()
	local seen = 0
	local x = Instance.new("Folder")
	x.Parent = workspace

	local c = game.ItemChanged:Connect(function(i, n)
		if i == x then
			seen += 1
		end
	end)

	x.Name = "q"
	task.wait()
	c:Disconnect()
	x:Destroy()

	return seen
end)

P("error trace", function()
	local got

	local c = game:GetService("ScriptContext").Error:Connect(function(m, tr, s)
		got = got or { (tr:gsub("[%w_%.]+, line %d+", "S, line N")), typeof(s) }
	end)

	task.spawn(function()
		local function inner()
			error("zz")
		end

		inner()
	end)

	task.wait()
	task.wait()
	c:Disconnect()

	return got and got[1], got and got[2]
end)

P("joint order", function()
	local m = Instance.new("Model")
	local a, b, c, d = f("a"), f("b"), f("c"), f("d")
	a.Size = Vector3.new(4, 4, 4)

	for _, p in { a, b, c, d } do
		p.Parent = m
	end

	local function w(x, y)
		local j = Instance.new("Weld")
		j.Name = x.Name .. y.Name
		j.Part0 = x
		j.Part1 = y
		j.Parent = x

		return j
	end

	m.Parent = workspace
	local ab = w(a, b)
	w(a, c)
	w(a, d)

	local function names(l)
		local o = {}

		for _, i in l do
			table.insert(o, i.Name)
		end

		return table.concat(o, ",")
	end

	local first = names(a:GetJoints())
	ab.Enabled = false
	local off = names(a:GetJoints())
	ab.Enabled = true
	local on = names(a:GetJoints())
	local walk = names(a:GetConnectedParts(true))
	m:Destroy()

	return first, off, on, walk
end)

P("joint active ring", function()
	local m = Instance.new("Model")
	local h, a, b = f("H"), f("A"), f("B")
	h.Size = Vector3.new(4, 4, 4)

	for _, p in { h, a, b } do
		p.Parent = m
	end

	m.Parent = workspace
	local out = {}
	local js = {}

	for _, e in { { h, a }, { a, b }, { b, h } } do
		local j = Instance.new("WeldConstraint")
		j.Part0 = e[1]
		j.Part1 = e[2]
		j.Parent = e[1]
		table.insert(js, j)
	end

	for _, j in js do
		table.insert(out, tostring(j.Active))
	end

	m:Destroy()
	return table.concat(out, ",")
end)

P("wedge mass", function()
	local w = Instance.new("WedgePart")
	w.Size = Vector3.new(2, 2, 2)
	w.Parent = workspace
	local r = { w.Mass, w.AssemblyCenterOfMass - w.Position }
	w:Destroy()

	return r[1], r[2]
end)

P("assembly velocity", function()
	local m = Instance.new("Model")
	local a, b = f("a"), f("b")
	a.Size = Vector3.new(2, 2, 2)
	a.CFrame = CFrame.new(800, 60, 40)
	b.CFrame = CFrame.new(802, 60, 40)
	a.Parent = m
	b.Parent = m
	local j = Instance.new("WeldConstraint")
	j.Part0 = a
	j.Part1 = b
	j.Parent = a
	m.Parent = workspace
	a.AssemblyLinearVelocity = Vector3.new(0, 0, 2)
	a.AssemblyAngularVelocity = Vector3.new(0, 1, 0)
	local l, v = a.AssemblyLinearVelocity, b.Velocity
	m:Destroy()

	return string.format("%.9g %.9g %.9g %.9g", l.Z, v.X, v.Y, v.Z)
end)