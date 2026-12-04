case("part.defaults", function(put)
	local p = Instance.new("Part")
	put(p.Name, p.ClassName, p.Parent, p.Size, p.Position, p.Anchored, p.CanCollide, p.Transparency)

	put(
		p.Color,
		p.BrickColor,
		p.Material,
		p.Shape,
		p.CFrame,
		p.Orientation,
		p.Mass,
		p.Massless,
		p.CastShadow,
		p.CollisionGroup
	)

	put(tostring(p), typeof(p), type(p))
end)

case("part.sync", function(put)
	local p = Instance.new("Part")
	p.Position = Vector3.new(1, 2, 3)
	put(p.CFrame)
	p.Orientation = Vector3.new(0, 90, 0)
	put(p.CFrame, p.Rotation, p.Position)
	p.CFrame = CFrame.new(4, 5, 6)
	put(p.Position, p.Orientation)
	p.Color = Color3.new(1, 0, 0)
	put(p.BrickColor)
	p.BrickColor = BrickColor.new("Bright blue")
	put(p.Color)
	p.Size = Vector3.new(0, -1, 5000)
	put(p.Size, p.Mass)
end)

case("tree.names", function(put)
	local a = Instance.new("Folder")
	a.Name = "A"
	local b = Instance.new("Model", a)
	b.Name = "B"
	put(b:GetFullName(), b.Parent, a.Parent)
	a.Parent = workspace
	put(b:GetFullName(), a:GetFullName(), workspace:GetFullName(), game:GetFullName(), game.Name == "Game")
	a:Destroy()
end)

case("tree.find", function(put, try)
	local root = Instance.new("Folder")
	root.Name = "R"
	local m = Instance.new("Model", root)
	m.Name = "M"
	local p = Instance.new("Part", m)
	p.Name = "P"
	local q = Instance.new("Part", root)
	q.Name = "P"
	put(root:FindFirstChild("P") == q, root:FindFirstChild("P", true) == p, root:FindFirstChild("zz"))

	put(
		root:FindFirstChildOfClass("Part"),
		root:FindFirstChildOfClass("BasePart"),
		root:FindFirstChildWhichIsA("BasePart")
	)

	put(
		p:FindFirstAncestor("R"),
		p:FindFirstAncestorOfClass("Model"),
		p:FindFirstAncestorWhichIsA("PVInstance"),
		p:FindFirstAncestor("x")
	)

	try(function()
		return root:FindFirstDescendant("P") == p
	end)

	put(p:IsDescendantOf(root), root:IsAncestorOf(p), p:IsDescendantOf(p), p:IsDescendantOf(nil))
	put(root.M.P == p, root.M == m)
	put(root:GetChildren(), root:GetDescendants())
	put(p:IsA("BasePart"), p:IsA("Instance"), p:IsA("Model"), p:IsA("nothing"))
end)

case("tree.reorder", function(put)
	local f = Instance.new("Folder")
	local a, b, c = Instance.new("Folder", f), Instance.new("Folder", f), Instance.new("Folder", f)
	a.Name, b.Name, c.Name = "a", "b", "c"
	a.Parent = nil
	a.Parent = f
	put(f:GetChildren())
	b.Parent = f
	put(f:GetChildren())
end)

case("errors.member", function(put, try)
	local p = Instance.new("Part")

	try(function()
		return p.Nope
	end)

	try(function()
		p.Nope = 1
	end)

	try(function()
		p.Size = 5
	end)

	try(function()
		p.Name = 5
		return p.Name
	end)

	try(function()
		p.Anchored = nil
		return p.Anchored
	end)

	try(function()
		p.Anchored = 1
		return p.Anchored
	end)

	try(function()
		p.ClassName = "x"
	end)

	try(function()
		p.Mass = 1
	end)

	try(function()
		p.Transparency = "0.5"
		return p.Transparency
	end)

	try(function()
		p.Material = "Wood"
		return p.Material
	end)

	try(function()
		p.Material = 512
		return p.Material
	end)

	try(function()
		p.Material = "nope"
	end)

	try(function()
		p.Parent = p
	end)

	try(function()
		p.Parent = 5
	end)
end)

case("errors.calls", function(put, try)
	local p = Instance.new("Part")

	try(function()
		return p.IsA()
	end)

	try(function()
		return p:IsA()
	end)

	try(function()
		return p:FindFirstChild()
	end)

	try(function()
		return p:FindFirstChild(1)
	end)

	try(function()
		return p.nope()
	end)

	try(function()
		return p:Nope()
	end)

	try(function()
		return Instance.new("Nope")
	end)

	try(function()
		return Instance.new("BasePart")
	end)

	try(function()
		return Instance.new("Workspace")
	end)

	try(function()
		local a = Instance.new("Folder")
		local b = Instance.new("Folder", a)
		a.Parent = b
	end)

	try(function()
		return p:GetPropertyChangedSignal("zz")
	end)
end)

case("destroy", function(put, try)
	local a = Instance.new("Folder")
	a.Name = "A"
	local b = Instance.new("Folder", a)
	b.Name = "B"
	local holder = Instance.new("Folder")
	a.Parent = holder
	a:Destroy()
	put(a.Parent, b.Parent, a.Name, #a:GetChildren(), a:FindFirstChild("B"))

	try(function()
		a.Parent = holder
	end)

	try(function()
		b.Parent = holder
	end)

	try(function()
		a:Destroy()
	end)

	local c = Instance.new("Folder", holder)
	Instance.new("Folder", c)
	holder:ClearAllChildren()
	put(#holder:GetChildren(), c.Parent, #c:GetChildren())
end)

case("clone", function(put)
	local m = Instance.new("Model")
	m.Name = "M"
	local p = Instance.new("Part", m)
	p.Name = "P"
	p.Size = Vector3.new(1, 2, 3)
	m.PrimaryPart = p
	local o = Instance.new("ObjectValue", m)
	o.Value = p
	local n = Instance.new("Folder", m)
	n.Archivable = false
	m:SetAttribute("k", 5)
	m:AddTag("t")
	m.Parent = workspace
	local d = m:Clone()

	put(
		d,
		d.Parent,
		d.PrimaryPart == d.P,
		d.PrimaryPart == p,
		d.Value.Value == d.P,
		d.P.Size,
		#d:GetChildren(),
		d:GetAttribute("k"),
		d:HasTag("t")
	)

	m.Archivable = false
	put(m:Clone())
	m:Destroy()
end)

case("attributes", function(put, try)
	local f = Instance.new("Folder")
	put(f:GetAttribute("a"), f:GetAttributes())
	f:SetAttribute("a", 1)
	f:SetAttribute("b", "two")
	f:SetAttribute("c", Vector3.new(1, 2, 3))
	f:SetAttribute("d", false)
	f:SetAttribute("e", UDim2.new(1, 2, 3, 4))
	put(f:GetAttributes())
	f:SetAttribute("a", nil)
	put(f:GetAttribute("a"))

	try(function()
		f:SetAttribute("x", {})
	end)

	try(function()
		f:SetAttribute("x", f)
	end)

	try(function()
		f:SetAttribute("bad name", 1)
	end)

	try(function()
		f:SetAttribute("RBXx", 1)
	end)

	try(function()
		f:SetAttribute(5, 1)
	end)

	try(function()
		return f:GetAttribute("never set")
	end)
end)

case("tags", function(put)
	local cs = game:GetService("CollectionService")
	local f = Instance.new("Folder", workspace)
	cs:AddTag(f, "parityA")
	f:AddTag("parityB")
	f:AddTag("parityB")
	put(cs:HasTag(f, "parityA"), f:HasTag("parityB"), cs:GetTags(f), f:GetTags())
	put(cs:GetTagged("parityA"))
	cs:RemoveTag(f, "parityA")
	put(cs:GetTagged("parityA"), f:GetTags())
	local loose = Instance.new("Folder")
	loose:AddTag("parityC")
	put(cs:GetTagged("parityC"))
	f:Destroy()
	put(cs:GetTagged("parityB"))
end)

case("waitforchild", function(put)
	local f = Instance.new("Folder")
	local c = Instance.new("Folder", f)
	c.Name = "here"
	put(f:WaitForChild("here"))
	put(f:WaitForChild("gone", 0.1))

	task.delay(0.05, function()
		local late = Instance.new("IntValue")
		late.Name = "late"
		late.Parent = f
	end)

	put(f:WaitForChild("late", 2))
end)

case("values", function(put, try)
	local i = Instance.new("IntValue")
	i.Value = 2.7
	put(i.Value, i.Name, tostring(i))
	i.Value = -2.5
	put(i.Value)
	local n = Instance.new("NumberValue")
	n.Value = 0.1
	put(n.Value == 0.1)
	local s = Instance.new("StringValue")
	s.Value = 12
	put(s.Value)
	local o = Instance.new("ObjectValue")
	put(o.Value)

	try(function()
		o.Value = 5
	end)

	local b = Instance.new("BoolValue")
	put(b.Value)
	local v = Instance.new("Vector3Value")
	put(v.Value)
	local c = Instance.new("CFrameValue")
	put(c.Value)
end)

case("model.pivot", function(put)
	local m = Instance.new("Model")
	local a = Instance.new("Part", m)
	a.Size = Vector3.new(2, 2, 2)
	a.Position = Vector3.new(0, 10, 0)
	local b = Instance.new("Part", m)
	b.Size = Vector3.new(2, 2, 2)
	b.Position = Vector3.new(10, 10, 0)
	local cf, size = m:GetBoundingBox()
	put(cf, size, m:GetExtentsSize(), m:GetPivot())
	m.PrimaryPart = a
	put(m:GetPivot())
	m:PivotTo(CFrame.new(5, 0, 0))
	put(a.Position, b.Position)
	m:MoveTo(Vector3.new(0, 100, 0))
	put(a.Position, b.Position)
	a:PivotTo(CFrame.new(1, 1, 1))
	put(a.Position, a:GetPivot())
end)

case("gui.layout", function(put)
	local gui = Instance.new("ScreenGui")
	local f = Instance.new("Frame", gui)
	f.Size = UDim2.fromOffset(200, 100)
	f.Position = UDim2.fromOffset(10, 20)
	local g = Instance.new("Frame", f)
	g.Size = UDim2.fromScale(0.5, 0.5)
	g.Position = UDim2.new(0.5, 3, 0, 4)
	put(f.AbsoluteSize, f.AbsolutePosition, g.AbsoluteSize, g.AbsolutePosition)
	g.AnchorPoint = Vector2.new(0.5, 0.5)
	put(g.AbsolutePosition)
	put(f.BackgroundColor3, f.BorderSizePixel, f.Visible, f.ZIndex, f.BackgroundTransparency)
	local t = Instance.new("TextLabel")
	put(t.Text, t.TextSize, t.Font, t.TextColor3, t.RichText, t.TextWrapped, t.ContentText)
	t.Text = "<b>x</b>"
	put(t.ContentText)
	t.RichText = true
	put(t.ContentText)
end)

case("humanoid", function(put)
	local h = Instance.new("Humanoid")
	put(h.Health, h.MaxHealth, h.WalkSpeed, h.JumpPower, h.JumpHeight, h.HipHeight, h.RigType, h:GetState())
	h.Health = 500
	put(h.Health)
	h.MaxHealth = 50
	put(h.Health)
	h:TakeDamage(10)
	put(h.Health)
	h.Health = -5
	put(h.Health)
end)