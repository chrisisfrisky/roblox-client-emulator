local out = {}

local function n(v)
	return string.format("%.9g", v)
end

local function show(v)
	local t = typeof(v)

	if t == "number" then
		return n(v)
	elseif t == "Vector3" then
		return n(v.X) .. "," .. n(v.Y) .. "," .. n(v.Z)
	elseif t == "Vector2" then
		return n(v.X) .. "," .. n(v.Y)
	elseif t == "CFrame" then
		local c = { v:GetComponents() }

		for i, x in ipairs(c) do
			c[i] = n(x)
		end

		return table.concat(c, ",")
	elseif t == "UDim2" then
		return n(v.X.Scale) .. "," .. v.X.Offset .. "," .. n(v.Y.Scale) .. "," .. v.Y.Offset
	elseif t == "UDim" then
		return n(v.Scale) .. "," .. v.Offset
	elseif t == "Color3" then
		return n(v.R) .. "," .. n(v.G) .. "," .. n(v.B)
	end

	return (tostring(v):gsub("0x%x+", ""))
end

local function emit(label, ...)
	local r = table.pack(...)

	for i = 1, r.n do
		r[i] = show(r[i])
	end

	out[#out + 1] = label .. " = " .. table.concat(r, " ; ", 1, r.n)
end

local seed = 12345

local function rnd()
	seed = (seed * 16807) % 2147483647
	return seed / 2147483647
end

local function s()
	return rnd() * 2 - 1
end

local function v3()
	return Vector3.new(s() * 10, s() * 10, s() * 10)
end

local function v2()
	return Vector2.new(s() * 10, s() * 10)
end

for i = 1, 6 do
	local a, b, c = v3(), v3(), v3()
	local x, y, z, t = s() * 3, s() * 3, s() * 3, rnd()
	emit(i .. " v3.mag", a.Magnitude, a.Unit)
	emit(i .. " v3.ops", a + b, a - b, a * b, a / b, a * t, -a)

	emit(
		i .. " v3.m",
		a:Dot(b),
		a:Cross(b),
		a:Angle(b),
		a:Lerp(b, t),
		a:Max(b),
		a:Min(b),
		a:Abs(),
		a:Floor(),
		a:Ceil(),
		a:Sign()
	)

	emit(i .. " v3.sa", a:Angle(b, c), a:FuzzyEq(b), a == a)
	local p, q = v2(), v2()

	emit(
		i .. " v2.m",
		p.Magnitude,
		p.Unit,
		p:Dot(q),
		p:Cross(q),
		p:Angle(q),
		p:Angle(q, true),
		p:Lerp(q, t),
		p + q,
		p * q,
		p / q
	)

	emit(i .. " cf.angles", CFrame.Angles(x, y, z))
	emit(i .. " cf.yxz", CFrame.fromEulerAnglesYXZ(x, y, z), CFrame.fromOrientation(x, y, z))

	for _, order in ipairs({ "XYZ", "XZY", "YZX", "YXZ", "ZXY", "ZYX" }) do
		local f = CFrame.fromEulerAngles(x, y, z, Enum.RotationOrder[order])
		emit(i .. " cf.euler." .. order, f)
		emit(i .. " cf.toeuler." .. order, CFrame.Angles(x, y, z):ToEulerAngles(Enum.RotationOrder[order]))
	end

	emit(i .. " cf.axis", CFrame.fromAxisAngle(a.Unit, x), CFrame.fromAxisAngle(b, y))
	emit(i .. " cf.new2", CFrame.new(a, b))
	emit(i .. " cf.lookAt", CFrame.lookAt(a, b), CFrame.lookAlong(a, c))
	emit(i .. " cf.lookUp", CFrame.lookAt(a, b, c.Unit))
	emit(i .. " cf.between", CFrame.fromRotationBetweenVectors(a, b))
	emit(i .. " cf.quat", CFrame.new(1, 2, 3, s(), s(), s(), s()))
	emit(i .. " cf.matrix", CFrame.fromMatrix(a, b.Unit, c.Unit))
	local f = CFrame.new(a) * CFrame.Angles(x, y, z)
	local g = CFrame.new(b) * CFrame.Angles(z, x, y)
	emit(i .. " cf.mul", f * g, f * c, f + c, f - c)
	emit(i .. " cf.inv", f:Inverse(), f:ToObjectSpace(g), f:ToWorldSpace(g))

	emit(
		i .. " cf.pts",
		f:PointToWorldSpace(c),
		f:PointToObjectSpace(c),
		f:VectorToWorldSpace(c),
		f:VectorToObjectSpace(c)
	)

	emit(i .. " cf.lerp", f:Lerp(g, t))
	emit(i .. " cf.ortho", f:Orthonormalize(), f.LookVector, f.RightVector, f.UpVector, f.Rotation)
	emit(i .. " cf.euler", f:ToEulerAnglesXYZ())
	emit(i .. " cf.orient", f:ToOrientation())
	emit(i .. " cf.axisangle", f:ToAxisAngle())
	emit(i .. " cf.angle", f:AngleBetween(g), f:FuzzyEq(g))
	local u = UDim2.new(s(), math.floor(s() * 100), s(), math.floor(s() * 100))
	local w = UDim2.new(s(), math.floor(s() * 100), s(), math.floor(s() * 100))
	emit(i .. " udim2", u:Lerp(w, t), u + w, u - w, UDim2.fromScale(t, x), UDim2.fromOffset(x * 100, y * 100))
	local m, k = Color3.new(rnd(), rnd(), rnd()), Color3.new(rnd(), rnd(), rnd())
	emit(i .. " color", m:Lerp(k, t), m:ToHSV())

	emit(
		i .. " color2",
		m:ToHex(),
		Color3.fromHSV(rnd(), rnd(), rnd()),
		Color3.fromRGB(math.floor(rnd() * 255), 3, 200),
		Color3.toHSV(k)
	)
end

emit(
	"enum",
	Enum.NormalId:FromName("Left"),
	Enum.NormalId:FromValue(3),
	#Enum.NormalId:GetEnumItems(),
	Enum.KeyCode.A.Value
)

local gui = Instance.new("ScreenGui")
local frame = Instance.new("Frame")
local path = Instance.new("Path2D")
frame.Parent = gui
path.Parent = frame

local function tangent()
	if rnd() < 0.4 then
		return UDim2.new(0, 0, 0, 0)
	end

	return UDim2.new(
		(math.floor(rnd() * 5) - 2) / 16,
		math.floor(s() * 8),
		(math.floor(rnd() * 5) - 2) / 16,
		math.floor(s() * 8)
	)
end

for i = 1, 25 do
	frame.Size = UDim2.new(0, math.floor(rnd() * 500) + 50, 0, math.floor(rnd() * 500) + 50)
	local points = {}

	for j = 1, 2 + math.floor(rnd() * 3) do
		points[j] = Path2DControlPoint.new(
			UDim2.new(rnd(), math.floor(s() * 20), rnd(), math.floor(s() * 20)),
			tangent(),
			tangent()
		)
	end

	path:SetControlPoints(points)
	emit(i .. " path.len", path:GetLength())
	local r = path:GetBoundingRect()
	emit(i .. " path.rect", r.Min, r.Max)
	local t = rnd()
	emit(i .. " path.pos", path:GetPositionOnCurve(t))
	emit(i .. " path.arc", path:GetPositionOnCurveArcLength(t))
	emit(i .. " path.tan", path:GetTangentOnCurve(t))
	emit(i .. " path.tanarc", path:GetTangentOnCurveArcLength(t))
end

emit(
	"r.seeded",
	Random.new(42):NextInteger(1, 1000000),
	Random.new(42):NextNumber(),
	Random.new(7):NextNumber(5, 10),
	Random.new(7):NextUnitVector()
)

local g = Random.new(123)
emit("r.seq", g:NextInteger(1, 100), g:NextInteger(1, 100), g:NextInteger(-5, 5), g:NextNumber(), g:NextNumber())

for i, line in ipairs(out) do
	print("@@T " .. line)

	if i % 200 == 0 then
		task.wait()
	end
end