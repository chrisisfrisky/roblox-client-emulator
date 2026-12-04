local out = {}

local function log(...)
	local t = table.pack(...)

	for i = 1, t.n do
		t[i] = tostring(t[i])
	end

	out[#out + 1] = table.concat(t, " ")
end

for _, c in { 2, 1.5, -1, 0.5 } do
	local p = Instance.new("Part")
	p.Color = Color3.new(c, 0, 0)
	log("color", c, tostring(p.Color), p.Color.R, p.BrickColor.Name, p.BrickColor.Number)
end

local sizes =
	{ { 300, 300 }, { 300, 150 }, { 220, 220 }, { 250, 400 }, { 150, 300 }, { 400, 150 }, { 0, 0 }, { 200, 300 } }

local ratios = { 2, 2.3333332538604736, 1.7777777910232544, 1.5, 1.25, 0.5, 1 }

for _, s in sizes do
	for _, r in ratios do
		for _, axis in { Enum.DominantAxis.Width, Enum.DominantAxis.Height } do
			for _, kind in { Enum.AspectType.FitWithinMaxSize, Enum.AspectType.ScaleWithParentSize } do
				for _, con in { false, true } do
					local f = Instance.new("Frame")
					f.Size = UDim2.fromOffset(s[1], s[2])
					local a = Instance.new("UIAspectRatioConstraint")
					a.AspectRatio = r
					a.DominantAxis = axis
					a.AspectType = kind
					a.Parent = f

					if con then
						local c = Instance.new("UISizeConstraint")
						c.MinSize = Vector2.new(50, 50)
						c.MaxSize = Vector2.new(200, 120)
						c.Parent = f
					end

					log("aspect", s[1], s[2], r, axis.Name, kind.Name, con, tostring(f.AbsoluteSize))
				end
			end
		end
	end
end

local function layout(dir, wraps, sizes, pad, extra)
	local root = Instance.new("Frame")
	root.Size = UDim2.fromOffset(300, 300)
	local l = Instance.new("UIListLayout")
	l.FillDirection = dir
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Padding = UDim.new(0, pad)
	l.Wraps = wraps
	l.Parent = root

	if extra then
		extra(l, root)
	end

	for i, s in sizes do
		local f = Instance.new("Frame")
		f.Size = UDim2.fromOffset(s[1], s[2])
		f.LayoutOrder = i
		f.Parent = root
	end

	return tostring(l.AbsoluteContentSize)
end

local V, H = Enum.FillDirection.Vertical, Enum.FillDirection.Horizontal

local lists = {
	{ { -50, 40 }, { 120, -20 }, { 0, 30 }, { 400, 150 } },
	{ { 0, 0 }, { -10, -10 } },
	{ { 60, 20 }, { 200, 300 }, { 45, 25 }, { 150, 300 } },
	{ { 120, 30 }, { 80, 40 }, { 100, 20 } },
	{ { 60, 25 }, { 150, 35 }, { 90, 45 } },
	{ { 60, 20 }, { 60, 20 }, { 60, 20 }, { 60, 20 }, { 60, 20 } },
	{ { -5, 20 }, { 0, 0 }, { 45, 25 } },
	{ { 200, 300 }, { 45, 25 } },
	{ { 150, 300 }, { 60, 20 } },
	{},
}

for i, l in lists do
	for _, pad in { 0, 5, 6, 8 } do
		for _, wraps in { false, true } do
			log("list", i, pad, wraps, layout(V, wraps, l, pad), layout(H, wraps, l, pad))
		end
	end
end

return table.concat(out, "\n")