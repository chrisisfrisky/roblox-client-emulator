local out = {}

local function layout(parentW, parentH, dir, wraps, sizes, pad)
	local root = Instance.new("Frame")
	root.Size = UDim2.fromOffset(parentW, parentH)
	local l = Instance.new("UIListLayout")
	l.FillDirection = dir
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Padding = UDim.new(0, pad)
	l.Wraps = wraps
	l.Parent = root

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
	{ { 60, 20 }, { 60, 20 }, { 60, 20 } },
	{ { 100, 100 }, { 100, 100 }, { 100, 100 }, { 100, 100 } },
}

local parents = {
	{ 300, 300 },
	{ 150, 300 },
	{ 200, 300 },
	{ 250, 400 },
	{ 220, 220 },
	{ 400, 150 },
	{ 300, 150 },
	{ 0, 0 },
	{
		100,
		100,
	},
	{
		60,
		20,
	},
}

for pi, p in parents do
	for li, l in lists do
		for _, pad in { 0, 5, 6, 8 } do
			for _, wraps in { false, true } do
				out[#out + 1] = string.format(
					"%d %d %d %d %s %s %s",
					p[1],
					p[2],
					li,
					pad,
					tostring(wraps),
					layout(p[1], p[2], V, wraps, l, pad),
					layout(p[1], p[2], H, wraps, l, pad)
				)
			end
		end
	end
end

return out