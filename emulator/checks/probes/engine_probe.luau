local out = {}

local function log(name, ...)
	local t = table.pack(...)

	for i = 1, t.n do
		t[i] = typeof(t[i]) == "function" and "<function>" or tostring(t[i])
	end

	out[#out + 1] = name .. " = " .. table.concat(t, ", ")
end

local function try(name, f, ...)
	log(name, pcall(f, ...))
end

local natives = {
	string.char,
	string.byte,
	table.concat,
	buffer.readu8,
	rawget,
	tostring,
	select,
	math.sign,
	string.rep,
	buffer.fromstring,
	print,
	pcall,
}

for i, f in natives do
	for _, w in { "n", "l", "s", "a", "fn", "sl", "nl" } do
		log("debug.info#" .. i .. w, debug.info(f, w))
	end
end

local function lua()
	return 1
end

log("debug.info lua n", debug.info(lua, "n"))
log("debug.info lua sl", debug.info(lua, "sl"))
log("debug.info lua a", debug.info(lua, "a"))
log("debug.info(1,sl)", debug.info(1, "sl"))
log("debug.info(1,n)", debug.info(1, "n"))
log("debug.info(1,f)", debug.info(1, "f") == nil)

for _, v in { buffer.create(4), {}, table.freeze({}), string, table, math, buffer, coroutine, utf8, os, debug } do
	try("isfrozen", table.isfrozen, v)
end

try("lune stdio", require, "@lune/stdio")
try("lune roblox", require, "@lune/roblox")

log(
	"nfd",
	utf8.nfdnormalize and #utf8.nfdnormalize("·"),
	math.sign(-3),
	string.rep("ab", 3),
	gcinfo and "gcinfo",
	typeof(newproxy)
)

log("json enc", game:GetService("HttpService"):JSONEncode({ {}, nil, nil, 0 / 0, 1, 2, 3 }))

log(
	"json enc2",
	game:GetService("HttpService"):JSONEncode({ 1, nil, 3 }),
	game:GetService("HttpService"):JSONEncode({ nil, nil, 3 })
)

for _, c in
	{
		{ 228, 173, 200, 229, 173, 200 },
		{ 193, 190, 66, 199, 210, 60 },
		{ 170, 0, 170, 123, 0, 123 },
		{ 0, 0, 0, 255, 255, 255 },
		{ 255, 0, 0, 0, 0, 255 },
		{ 13, 105, 172, 16, 42, 220 },
		{ 255, 255, 0, 0, 255, 0 },
	}
do
	local a, b = Color3.fromRGB(c[1], c[2], c[3]), Color3.fromRGB(c[4], c[5], c[6])
	log("brick", BrickColor.new(a:Lerp(b, 0.5)).Number, BrickColor.new(a:Lerp(b, 0.5)).Name, BrickColor.new(a).Number)
end

for _, w in { Enum.FontWeight.Regular, Enum.FontWeight.SemiBold, Enum.FontWeight.Medium, Enum.FontWeight.Bold } do
	for _, s in { Enum.FontStyle.Normal, Enum.FontStyle.Italic } do
		local f = Font.fromName("SourceSans", w, s)
		log("font", w.Name, s.Name, f.Weight.Value, f.Style.Value, f.Bold, f.Family)
	end
end

log("material", Enum.Material.Plastic.Value)

for _, c in
	{
		"Part",
		"BoolValue",
		"Hint",
		"BindableEvent",
		"WedgePart",
		"IntValue",
		"BindableFunction",
		"ObjectValue",
		"Model",
	}
do
	local ok, i = pcall(Instance.new, c)
	log("new " .. c, ok, ok and i.Name or i)
end

for _, y in { 3043, 3714, 6675, 0 / 0, math.huge } do
	local p = Instance.new("Part")
	p:PivotTo(CFrame.new(0, y, 0))
	log("pivot", y, p.Position.Y)
end

for _, k in { 1, 3, 7, 100, 1000, 33000, 172175 } do
	local v = Vector2int16.new(0, 485) * k
	log("v2i16", k, v.X, v.Y)
	local w = Vector2int16.new(40000, -40000)
	log("v2i16 new", w.X, w.Y)
end

local function layout(dir, wraps, sizes, ext)
	local root = Instance.new("Frame")
	root.Size = UDim2.fromOffset(300, 300)
	local l = Instance.new("UIListLayout")
	l.FillDirection = dir
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Padding = UDim.new(0, ext or 5)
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

log("layout v", layout(Enum.FillDirection.Vertical, false, { { -50, 40 }, { 120, -20 }, { 0, 30 }, { 400, 150 } }))
log("layout v2", layout(Enum.FillDirection.Vertical, false, { { 0, 0 }, { -10, -10 } }, 0))

log(
	"layout h wrap",
	layout(Enum.FillDirection.Horizontal, true, { { 60, 20 }, { 200, 300 }, { 45, 25 }, { 150, 300 } })
)

log("layout h", layout(Enum.FillDirection.Horizontal, false, { { -5, 20 }, { 0, 0 }, { 45, 25 } }))

for _, r in { 2, 2.3333332538604736, 0.5, 1 } do
	local f = Instance.new("Frame")
	f.Size = UDim2.fromOffset(300, 150)
	local a = Instance.new("UIAspectRatioConstraint")
	a.AspectRatio = r
	a.Parent = f
	local c = Instance.new("UISizeConstraint")
	c.MinSize = Vector2.new(50, 50)
	c.MaxSize = Vector2.new(200, 120)
	c.Parent = f
	log("aspect", r, tostring(f.AbsoluteSize))
end

return table.concat(out, "\n")