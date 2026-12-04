local function f(n, x, size)
	local p = Instance.new("Part")
	p.Name = n
	p.Anchored = false
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Size = size or Vector3.new(1, 1, 1)
	p.CFrame = CFrame.new(300 + x, 60, 40)

	return p
end

local function V(v)
	return string.format("%.9g %.9g %.9g", v.X, v.Y, v.Z)
end

local function line(...)
	local o = {}

	for _, p in { ... } do
		table.insert(o, V(p.AssemblyLinearVelocity) .. " / " .. V(p.AssemblyAngularVelocity) .. " / " .. V(p.Velocity))
	end

	return table.concat(o, " ; ")
end

local function pair(label, setup)
	P(label, function()
		workspace.Gravity = 0
		local m = Instance.new("Model")
		m.Parent = workspace
		local a, b, c = f("a", 0, Vector3.new(2, 2, 2)), f("b", 2), f("c", 4)

		for _, p in { a, b, c } do
			p.Parent = m
		end

		local w1 = Instance.new("Weld")
		w1.Part0 = a
		w1.Part1 = b
		w1.C0 = a.CFrame:ToObjectSpace(b.CFrame)
		w1.Parent = a
		local w2 = Instance.new("Weld")
		w2.Part0 = b
		w2.Part1 = c
		w2.C0 = b.CFrame:ToObjectSpace(c.CFrame)
		w2.Parent = b
		local r = setup(a, b, c, w1, w2)
		local out = line(a, b, c)
		m:Destroy()
		workspace.Gravity = 196.2

		return out, r
	end)
end

pair("linear then angular", function(a, b, c)
	a.AssemblyLinearVelocity = Vector3.new(0, 0, 2)
	a.AssemblyAngularVelocity = Vector3.new(0, 1, 0)
end)

pair("angular then linear", function(a, b, c)
	a.AssemblyAngularVelocity = Vector3.new(0, 1, 0)
	a.AssemblyLinearVelocity = Vector3.new(0, 0, 2)
end)

pair("velocity write on c", function(a, b, c)
	a.AssemblyAngularVelocity = Vector3.new(0, 1, 0)
	c.Velocity = Vector3.new(1, 2, 3)
end)

pair("rotvelocity write on b", function(a, b, c)
	a.AssemblyLinearVelocity = Vector3.new(1, 0, 0)
	b.RotVelocity = Vector3.new(0, 0, 1)
end)

pair("split after read", function(a, b, c, w1, w2)
	a.AssemblyLinearVelocity = Vector3.new(1, 0, 0)
	a.AssemblyAngularVelocity = Vector3.new(0, 1, 0)
	local _ = c.Velocity
	w2.Enabled = false

	return V(c.AssemblyLinearVelocity)
end)

pair("split without read", function(a, b, c, w1, w2)
	a.AssemblyLinearVelocity = Vector3.new(1, 0, 0)
	a.AssemblyAngularVelocity = Vector3.new(0, 1, 0)
	w2.Enabled = false

	return V(c.AssemblyLinearVelocity)
end)