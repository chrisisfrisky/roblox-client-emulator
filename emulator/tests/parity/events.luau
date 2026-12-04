local function settle()
	task.wait(0.05)
end

case("signal.timing", function(put)
	local b = Instance.new("BindableEvent")
	local log = {}

	b.Event:Connect(function()
		log[#log + 1] = "handler"
	end)

	log[#log + 1] = "before"
	b:Fire()
	log[#log + 1] = "after"
	settle()
	put(log)
end)

case("signal.order", function(put)
	local b = Instance.new("BindableEvent")
	local log = {}

	for i = 1, 4 do
		b.Event:Connect(function()
			log[#log + 1] = i
		end)
	end

	b:Fire()
	settle()
	put(log)
end)

case("signal.disconnect", function(put)
	local b = Instance.new("BindableEvent")
	local n = 0

	local c = b.Event:Connect(function()
		n += 1
	end)

	put(typeof(c), c.Connected, typeof(b.Event), tostring(b.Event), tostring(c))
	b:Fire()
	settle()
	c:Disconnect()
	put(c.Connected, n)
	b:Fire()
	settle()
	put(n)
	local m = 0

	local d = b.Event:Connect(function()
		m += 1
	end)

	b:Fire()
	d:Disconnect()
	settle()
	put(m)
end)

case("signal.once.wait", function(put)
	local b = Instance.new("BindableEvent")
	local n = 0

	local c = b.Event:Once(function()
		n += 1
	end)

	b:Fire()
	b:Fire()
	settle()
	put(n, c.Connected)

	task.delay(0.05, function()
		b:Fire(1, "two", nil, 4)
	end)

	put(b.Event:Wait())
end)

case("bindable.copy", function(put, try)
	local b = Instance.new("BindableFunction")
	local seen

	b.OnInvoke = function(t, ...)
		seen = t
		return t, select("#", ...), ...
	end

	local orig = setmetatable({ 1, 2, 3, x = { y = 1 } }, {
		__index = function()
			return 9
		end,
	})

	local back = b:Invoke(orig, nil, nil)
	put(seen == orig, back == orig, getmetatable(seen), seen, select("#", b:Invoke({}, nil, nil)))

	try(function()
		return b:Invoke({ 1, nil, 3 })
	end)

	try(function()
		return b:Invoke({ [1] = 1, a = 2 })
	end)

	try(function()
		return b:Invoke({ f = print })
	end)

	try(function()
		return b:Invoke({ [Vector3.zero] = 1 })
	end)

	try(function()
		b.OnInvoke = function()
			error("boom")
		end

		return b:Invoke()
	end)
end)

case("tree.events", function(put)
	local root = Instance.new("Folder")
	root.Name = "root"
	root.Parent = workspace
	local log = {}

	local function note(s)
		return function(...)
			local parts = { s }

			for _, v in ipairs({ ... }) do
				parts[#parts + 1] = tostring(v)
			end

			log[#log + 1] = table.concat(parts, " ")
		end
	end

	root.ChildAdded:Connect(note("childadded"))
	root.ChildRemoved:Connect(note("childremoved"))
	root.DescendantAdded:Connect(note("descadded"))
	root.DescendantRemoving:Connect(note("descremoving"))
	local m = Instance.new("Folder")
	m.Name = "m"
	local k = Instance.new("Folder", m)
	k.Name = "k"
	k.AncestryChanged:Connect(note("ancestry"))
	m.Parent = root
	settle()
	put(log)
	table.clear(log)
	m.Parent = nil
	settle()
	put(log)
	table.clear(log)
	m.Parent = root
	settle()
	table.clear(log)
	m:Destroy()
	settle()
	put(log)
	root:Destroy()
end)

case("prop.events", function(put)
	local p = Instance.new("Part")
	local log = {}

	p.Changed:Connect(function(prop)
		log[#log + 1] = "changed " .. prop
	end)

	p:GetPropertyChangedSignal("Name"):Connect(function()
		log[#log + 1] = "name " .. p.Name
	end)

	p.Name = "a"
	p.Name = "a"
	settle()
	put(log)
	table.clear(log)
	p.Transparency = 0.5
	settle()
	put(log)
	local v = Instance.new("IntValue")
	local seen = {}

	v.Changed:Connect(function(x)
		seen[#seen + 1] = x
	end)

	v.Value = 3
	v.Value = 3
	v.Value = 4
	v.Name = "q"
	settle()
	put(seen)
end)

case("attr.events", function(put)
	local f = Instance.new("Folder")
	local log = {}

	f.AttributeChanged:Connect(function(n)
		log[#log + 1] = "any " .. n
	end)

	f:GetAttributeChangedSignal("a"):Connect(function()
		log[#log + 1] = "a " .. tostring(f:GetAttribute("a"))
	end)

	f:SetAttribute("a", 1)
	f:SetAttribute("a", 1)
	f:SetAttribute("b", 1)
	f:SetAttribute("a", nil)
	settle()
	put(log)
end)

case("destroying", function(put)
	local f = Instance.new("Folder", workspace)
	local c = Instance.new("Folder", f)
	local log = {}

	f.Destroying:Connect(function()
		log[#log + 1] = "parent"
	end)

	local k = c.Destroying:Connect(function()
		log[#log + 1] = "child"
	end)

	f:Destroy()
	settle()
	put(log, k.Connected)
end)

case("tag.events", function(put)
	local cs = game:GetService("CollectionService")
	local log = {}

	cs:GetInstanceAddedSignal("parityE"):Connect(function(i)
		log[#log + 1] = "added " .. i.Name
	end)

	cs:GetInstanceRemovedSignal("parityE"):Connect(function(i)
		log[#log + 1] = "removed " .. i.Name
	end)

	local f = Instance.new("Folder")
	f:AddTag("parityE")
	settle()
	put(log)
	f.Parent = workspace
	settle()
	put(log)
	f:Destroy()
	settle()
	put(log)
end)

case("handler.errors", function(put)
	local b = Instance.new("BindableEvent")
	local n = 0

	b.Event:Connect(function()
		n += 1
		error("parity expected error")
	end)

	b.Event:Connect(function()
		n += 10
	end)

	b:Fire()
	b:Fire()
	settle()
	put(n)
end)

case("handler.yield", function(put)
	local b = Instance.new("BindableEvent")
	local log = {}

	b.Event:Connect(function(x)
		task.wait(0.02)
		log[#log + 1] = x
	end)

	b:Fire(1)
	b:Fire(2)
	log[#log + 1] = 0
	task.wait(0.1)
	put(log)
end)

case("connect.errors", function(put, try)
	local b = Instance.new("BindableEvent")

	try(function()
		b.Event:Connect()
	end)

	try(function()
		b.Event:Connect(5)
	end)

	try(function()
		b.Event.Connect(function() end)
	end)

	try(function()
		return b.Event.Nope
	end)

	try(function()
		b.Event = 1
	end)

	try(function()
		return b.Event == b.Event
	end)

	try(function()
		return rawequal(b.Event, b.Event)
	end)
end)