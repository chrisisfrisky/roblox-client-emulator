case("brickcolor", function(put)
	for _, n in ipairs({ "Bright red", "Medium stone grey", "nope" }) do
		local b = BrickColor.new(n)
		put(b, b.Number, b.Color, b.r)
	end

	put(
		BrickColor.new(23),
		BrickColor.new(Color3.new(0.2, 0.8, 0.3)),
		BrickColor.new(1, 0, 0),
		BrickColor.Red(),
		BrickColor.palette(5),
		BrickColor.new(5000)
	)
end)

case("sequences", function(put, try)
	local n = NumberSequence.new(1, 2)
	put(n, n.Keypoints[1], #n.Keypoints)
	put(ColorSequence.new(Color3.new(1, 0, 0)), NumberRange.new(2), NumberRange.new(1, 5).Max)
	put(NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0, 0.5) }))

	try(function()
		return NumberSequence.new({ NumberSequenceKeypoint.new(0.5, 1) })
	end)

	try(function()
		return NumberRange.new(5, 1)
	end)
end)

case("tweeninfo", function(put)
	local t = TweenInfo.new()
	put(t, t.Time, t.EasingStyle, t.EasingDirection, t.RepeatCount, t.Reverses, t.DelayTime)
	put(TweenInfo.new(2, Enum.EasingStyle.Back, Enum.EasingDirection.In, 3, true, 0.5))
end)

case("params", function(put)
	local r = RaycastParams.new()
	put(r, r.FilterType, r.FilterDescendantsInstances, r.IgnoreWater, r.CollisionGroup, r.RespectCanCollide)
	local o = OverlapParams.new()
	put(o, o.MaxParts, o.FilterType)
	local f = Instance.new("Folder")
	r.FilterDescendantsInstances = { f }
	r:AddToFilter(f)
	put(#r.FilterDescendantsInstances)
end)

case("physprops", function(put)
	put(
		PhysicalProperties.new(Enum.Material.Plastic),
		PhysicalProperties.new(1, 0.3, 0.5),
		PhysicalProperties.new(2, 0.1, 0.2, 3, 4)
	)
end)

case("font", function(put)
	local f = Font.new("rbxasset://fonts/families/Arial.json")
	put(f, f.Family, f.Weight, f.Style, f.Bold)
	put(Font.fromEnum(Enum.Font.Gotham), Font.fromName("Roboto", Enum.FontWeight.Bold), Font.fromId(12187365364))
end)

case("datetime", function(put)
	local d = DateTime.fromUnixTimestamp(1700000000)
	put(d, d.UnixTimestamp, d.UnixTimestampMillis, d:ToIsoDate(), d:ToUniversalTime())

	put(
		d:FormatUniversalTime("LL LTS", "en-us"),
		DateTime.fromIsoDate("2020-01-02T03:04:05Z").UnixTimestamp,
		DateTime.fromUniversalTime(2021, 5, 6, 7, 8, 9)
	)

	put(
		os.date("!%Y-%m-%d %H:%M:%S %j %a %b", 1700000000),
		os.time({ year = 2020, month = 1, day = 2, hour = 3 }),
		os.date("!*t", 0)
	)
end)

case("region", function(put)
	local r = Region3.new(Vector3.new(0, 0, 0), Vector3.new(4, 6, 8))
	put(r, r.Size, r.CFrame, r:ExpandToGrid(4).Size)

	put(
		Region3int16.new(Vector3int16.new(1, 2, 3), Vector3int16.new(4, 5, 6)),
		Vector3int16.new(40000, 1.7, -1),
		Vector2int16.new(1, 2)
	)
end)

case("flags", function(put)
	put(
		Axes.new(Enum.Axis.X, Enum.NormalId.Top),
		Faces.new(Enum.NormalId.Front, Enum.NormalId.Left),
		PathWaypoint.new(Vector3.new(1, 2, 3), Enum.PathWaypointAction.Jump)
	)

	put(
		Ray.new(Vector3.new(1, 0, 0), Vector3.new(0, 5, 0)).Unit,
		Ray.new(Vector3.zero, Vector3.xAxis):ClosestPoint(Vector3.new(3, 3, 3)),
		Ray.new(Vector3.zero, Vector3.xAxis):Distance(Vector3.new(3, 3, 3))
	)

	put(Rect.new(1, 2, 3, 4), Rect.new(1, 2, 3, 4).Width, typeof(FloatCurveKey), typeof(Content), typeof(SharedTable))
end)

case("random", function(put)
	local r = Random.new(42)
	put(r:NextNumber(), r:NextNumber(5, 10), r:NextInteger(1, 100), r:NextInteger(100, 1), r:NextUnitVector())
	local c = r:Clone()
	put(r:NextNumber() == c:NextNumber())
	local t = { 1, 2, 3, 4, 5, 6, 7 }
	r:Shuffle(t)
	put(t)
	math.randomseed(7)
	put(math.random(), math.random(10), math.random(-5, 5))
end)

case("enums", function(put, try)
	put(
		Enum.Material.Plastic,
		Enum.Material.Plastic.Value,
		Enum.Material.Plastic.Name,
		Enum.Material.Plastic.EnumType,
		#Enum.NormalId:GetEnumItems()
	)

	put(
		Enum.NormalId:FromName("Top"),
		Enum.NormalId:FromValue(1),
		Enum.NormalId:FromName("zz"),
		Enum.Material.Plastic:IsA("Material")
	)

	try(function()
		return Enum.Material.Nope
	end)

	try(function()
		return Enum.Nope
	end)
end)

case("noise", function(put)
	put(math.noise(0.5), math.noise(1.2, 3.4), math.noise(0.1, 0.2, 0.3), math.noise(100.5, -7.25, 0.75))
end)