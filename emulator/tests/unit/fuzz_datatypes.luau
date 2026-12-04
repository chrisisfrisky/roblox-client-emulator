local part = Instance.new("Part")

local values = {
	"x",
	1,
	-1,
	0 / 0,
	1e30,
	true,
	{},
	{ 1 },
	Vector3.new(1, 2, 3),
	Vector2.new(1, 2),
	CFrame.new(),
	UDim2.new(),
	Color3.new(),
	part,
	Enum.KeyCode.E,
	function() end,
	buffer.create(4),
}

local seen, calls = {}, 0

local function try(label, f, ...)
	calls += 1
	local fine, message = pcall(f, ...)

	if fine then
		return
	end

	message = tostring(message)

	if
		string.find(message, "attempt to ", 1, true)
		or string.find(message, "invalid key to", 1, true)
		or string.find(message, "table index is", 1, true)
	then
		local key = label .. message

		if not seen[key] then
			seen[key] = true
			print("BAD", label, message)
		end
	end
end

local function hammer(label, f, self)
	local function go(...)
		if self ~= nil then
			try(label, f, self, ...)
		else
			try(label, f, ...)
		end
	end

	go()
	go(nil)

	for _, a in values do
		go(a)
		go(a, a)
		go(a, 1, "x")
		go(1, a)
		go(Vector3.new(1, 0, 0), a)
	end
end

local libraries = {
	"Vector3",
	"Vector2",
	"Vector3int16",
	"Vector2int16",
	"CFrame",
	"Color3",
	"UDim",
	"UDim2",
	"Rect",
	"Region3",
	"Region3int16",
	"Ray",
	"BrickColor",
	"NumberRange",
	"NumberSequence",
	"NumberSequenceKeypoint",
	"ColorSequence",
	"ColorSequenceKeypoint",
	"TweenInfo",
	"RaycastParams",
	"OverlapParams",
	"PhysicalProperties",
	"Faces",
	"Axes",
	"Font",
	"DateTime",
	"Random",
	"PathWaypoint",
	"Content",
	"Instance",
	"task",
	"utf8",
	"FloatCurveKey",
	"RotationCurveKey",
	"Path2DControlPoint",
	"CatalogSearchParams",
	"DockWidgetPluginGuiInfo",
	"SharedTable",
	"Secret",
	"SecurityCapabilities",
	"ValueCurveKey",
	"debug",
	"os",
}

local env = getfenv()

for _, name in libraries do
	local library = env[name]

	if type(library) == "table" then
		for key, f in library do
			if type(f) == "function" and key ~= "wait" and key ~= "synchronize" and key ~= "desynchronize" then
				hammer(name .. "." .. key, f)
			end
		end
	end
end

local made = {
	Vector3 = Vector3.new(1, 2, 3),
	Vector2 = Vector2.new(1, 2),
	CFrame = CFrame.new(1, 2, 3),
	Color3 = Color3.new(),
	UDim = UDim.new(),
	UDim2 = UDim2.new(),
	Rect = Rect.new(0, 0, 1, 1),
	Region3 = Region3.new(Vector3.zero, Vector3.one),
	Ray = Ray.new(Vector3.zero, Vector3.one),
	BrickColor = BrickColor.new(1),
	Random = Random.new(1),
	DateTime = DateTime.now(),
	Font = Font.new("rbxasset://fonts/families/Arial.json"),
	RaycastParams = RaycastParams.new(),
	OverlapParams = OverlapParams.new(),
	NumberSequence = NumberSequence.new(1),
	ColorSequence = ColorSequence.new(Color3.new()),
	NumberRange = NumberRange.new(1),
	TweenInfo = TweenInfo.new(),
}

local methods = {
	"Lerp",
	"Dot",
	"Cross",
	"Angle",
	"Abs",
	"Ceil",
	"Floor",
	"Sign",
	"Max",
	"Min",
	"FuzzyEq",
	"Inverse",
	"ToWorldSpace",
	"ToObjectSpace",
	"PointToWorldSpace",
	"PointToObjectSpace",
	"VectorToWorldSpace",
	"VectorToObjectSpace",
	"GetComponents",
	"ToEulerAnglesXYZ",
	"ToEulerAnglesYXZ",
	"ToEulerAngles",
	"ToOrientation",
	"ToAxisAngle",
	"Orthonormalize",
	"AngleBetween",
	"Rotation",
	"ToHSV",
	"ToHex",
	"ExpandToGrid",
	"ClosestPoint",
	"Distance",
	"NextInteger",
	"NextNumber",
	"NextUnitVector",
	"Shuffle",
	"Clone",
	"ToIsoDate",
	"ToLocalTime",
	"ToUniversalTime",
	"FormatLocalTime",
	"FormatUniversalTime",
	"AddToFilter",
	"components",
}

for name, value in made do
	for _, key in methods do
		local ok, f = pcall(function()
			return value[key]
		end)

		if ok and type(f) == "function" then
			hammer(name .. ":" .. key, f, value)
		end
	end

	for _, key in { 1, "nope", true } do
		try(name .. " index", function()
			return value[key]
		end)

		try(name .. " write", function()
			value[key] = 1
		end)
	end

	for _, other in values do
		try(name .. " ==", function()
			return value == other
		end)
	end
end

print("fuzzed", calls)