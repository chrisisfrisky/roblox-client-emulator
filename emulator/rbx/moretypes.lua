return function(D, tables)
	local data, c, kind, text, v3, f32 = D.data, D.c, D.kind, D.text, D.v3, D.f32

	local function field(name)
		return function(d)
			return d[name]
		end
	end

	local function equal(a, b)
		for k, v in pairs(a) do
			if b[k] ~= v then
				return false
			end
		end

		return true
	end

	local function plain(message)
		error(message, 0)
	end

	local function item(enum, name)
		return D.enum(enum, name)
	end

	local function nine(v)
		return string.format("%.9g", v)
	end

	local bricks, byName, order = {}, {}, {}

	for _, row in ipairs(tables.brick) do
		local number = tonumber(row[1])

		local entry =
			{ number = number, name = row[2], r = tonumber(row[3]), g = tonumber(row[4]), b = tonumber(row[5]) }

		for _, channel in ipairs({ "r", "g", "b" }) do
			entry[channel] = D.f32(math.floor(entry[channel] * 255 + 0.5) * D.f32(1 / 255))
		end

		bricks[number] = entry
		byName[entry.name] = byName[entry.name] or number
		order[#order + 1] = number
	end

	local makeBrick

	local brickProps = {
		Number = field("number"),
		Name = field("name"),
		r = field("r"),
		g = field("g"),
		b = field("b"),
		Color = function(d)
			return D.color(d.r, d.g, d.b)
		end,
	}

	brickProps.name = brickProps.Name
	brickProps.number = brickProps.Number

	for old, channel in pairs({ r = "R", g = "G", b = "B" }) do
		brickProps[old] = function(d)
			return D.color(d.r, d.g, d.b)[channel]
		end
	end

	makeBrick = kind("BrickColor", {
		props = brickProps,
		string = function(d)
			return d.name
		end,
		eq = function(a, b)
			return a.number == b.number
		end,
	})

	local function brick(number)
		number = bricks[number] and number or 194
		return makeBrick(bricks[number])
	end

	local numbers = {}

	for number in pairs(bricks) do
		numbers[#numbers + 1] = number
	end

	table.sort(numbers)
	local f32 = D.f32

	local function nearest(r, g, b)
		r, g, b = f32(r), f32(g), f32(b)
		local best, distance = 194, math.huge

		for _, number in ipairs(numbers) do
			local e = bricks[number]
			local d = f32(f32(f32(math.abs(f32(r - e.r))) + f32(math.abs(f32(g - e.g)))) + f32(math.abs(f32(b - e.b))))

			if d < distance then
				best, distance = number, d
			end
		end

		return brick(best)
	end

	local function byte(v)
		return math.floor(f32(v * 255))
	end

	function D.shownBrick(r, g, b)
		r, g, b = byte(r), byte(g), byte(b)
		local best, distance = 194, math.huge

		for _, number in ipairs(numbers) do
			local e = bricks[number]
			local d = math.abs(r - byte(e.r)) + math.abs(g - byte(e.g)) + math.abs(b - byte(e.b))

			if d < distance then
				best, distance = number, d
			end
		end

		return brick(best)
	end

	D.nearestBrick = nearest
	D.brick = brick

	local function brickNew(name)
		return function(...)
			local count = select("#", ...)
			local a, g, b = ...

			if count == 0 then
				return nearest(0, 0, 0)
			elseif count == 1 then
				if type(a) == "number" then
					return brick(a == a and a or 194)
				elseif type(a) == "string" then
					return brick(byName[a] or 194)
				elseif typeof(a) == "Color3" then
					return nearest(a.R, a.G, a.B)
				end

				error("invalid argument #1 to '" .. name .. "' (Color3 expected, got " .. typeof(a) .. ")", 0)
			end

			local function channel(v)
				return type(v) == "number" and v == v and math.clamp(v, 0, 1) or 0
			end

			return nearest(channel(a), channel(g), channel(b))
		end
	end

	local brickLibrary = {
		new = c(brickNew("new"), "new"),
		New = c(brickNew("New"), "New"),
		palette = c(function(i)
			local index = tonumber(i) or -1

			if index ~= index or math.abs(index) >= 2 ^ 31 then
				index = -2147483648
			end

			index = index >= 0 and math.floor(index) or math.ceil(index)
			local number = tables.palette[index + 1]

			if not number then
				plain("palette index out of bounds (" .. string.format("%d", index) .. ")")
			end

			return brick(number)
		end, "palette"),
	}

	local rng

	local function random()
		rng = rng or D.Random.new(5)
		return brick(order[rng:NextInteger(1, #order)])
	end

	brickLibrary.random = c(random, "random")
	brickLibrary.Random = c(random, "Random")

	for name, colour in pairs({
		White = "White",
		Gray = "Medium stone grey",
		DarkGray = "Dark stone grey",
		Black = "Black",
		Red = "Bright red",
		Yellow = "Bright yellow",
		Green = "Dark green",
		Blue = "Bright blue",
	}) do
		brickLibrary[name] = c(function()
			return brick(byName[colour])
		end, name)
	end

	D.BrickColor = brickLibrary

	local materials = {}

	for _, row in ipairs(tables.material) do
		materials[row[1]] = {
			tonumber(row[2]),
			tonumber(row[3]),
			tonumber(row[4]),
			tonumber(row[5]),
			tonumber(row[6]),
			tonumber(row[7]),
		}
	end

	local physical = { "Density", "Friction", "Elasticity", "FrictionWeight", "ElasticityWeight", "AcousticAbsorption" }
	local physicalProps = {}

	for _, name in ipairs(physical) do
		physicalProps[name] = field(name)
	end

	local makePhysical = kind("PhysicalProperties", {
		props = physicalProps,
		string = function(d)
			if d.unnamed then
				return "default"
			end

			local out = {}

			for i, name in ipairs(physical) do
				out[i] = nine(d[name])
			end

			return table.concat(out, ", ")
		end,
		eq = equal,
	})

	local function properties(values)
		local d = {}

		for i, name in ipairs(physical) do
			d[name] = f32(values[i])
		end

		return makePhysical(d)
	end

	function D.unnamedProperties()
		local values = materials.Plastic
		local d = { unnamed = true }

		for i, name in ipairs(physical) do
			d[name] = f32(values[i])
		end

		return makePhysical(d)
	end

	function D.materialProperties(name)
		return properties(materials[name] or materials.Plastic)
	end

	D.PhysicalProperties = {
		new = c(function(a, friction, elasticity, frictionWeight, elasticityWeight, acoustic)
			if typeof(a) == "EnumItem" then
				return D.materialProperties(a.Name)
			end

			if friction == nil then
				plain("PhysicalProperties.new requires a Material or density, friction and elasticity")
			end

			return properties({ a, friction, elasticity, frictionWeight or 1, elasticityWeight or 1, acoustic or 1 })
		end, "new"),
	}

	local function int16(v)
		v = tonumber(v) or 0
		v = v >= 0 and math.floor(v) or math.ceil(v)

		return (v + 32768) % 65536 - 32768
	end

	local makeShort3 = kind("Vector3int16", {
		props = { X = field("X"), Y = field("Y"), Z = field("Z"), x = field("X"), y = field("Y"), z = field("Z") },
		string = function(d)
			return d.X .. ", " .. d.Y .. ", " .. d.Z
		end,
		eq = equal,
		meta = {
			__add = function(a, b)
				return D.shortMath("Vector3int16", a, b, function(x, y)
					return x + y
				end)
			end,
			__sub = function(a, b)
				return D.shortMath("Vector3int16", a, b, function(x, y)
					return x - y
				end)
			end,
			__mul = function(a, b)
				return D.shortScale("Vector3int16", a, b, false)
			end,
			__div = function(a, b)
				return D.shortScale("Vector3int16", a, b, true)
			end,
			__unm = function(a)
				return D.Vector3int16.new(-a.X, -a.Y, -a.Z)
			end,
		},
	})

	local makeShort2 = kind("Vector2int16", {
		props = { X = field("X"), Y = field("Y"), x = field("X"), y = field("Y") },
		string = function(d)
			return d.X .. ", " .. d.Y
		end,
		eq = equal,
		meta = {
			__add = function(a, b)
				return D.shortMath("Vector2int16", a, b, function(x, y)
					return x + y
				end)
			end,
			__sub = function(a, b)
				return D.shortMath("Vector2int16", a, b, function(x, y)
					return x - y
				end)
			end,
			__mul = function(a, b)
				return D.shortScale("Vector2int16", a, b, false)
			end,
			__div = function(a, b)
				return D.shortScale("Vector2int16", a, b, true)
			end,
			__unm = function(a)
				return D.Vector2int16.new(-a.X, -a.Y)
			end,
		},
	})

	local shortMathPlain

	function D.shortMath(name, a, b, operation)
		local out = shortMathPlain(name, a, b, operation)

		if D.logOps then
			host.write("OP " .. name .. " " .. tostring(a) .. " op " .. tostring(b) .. " = " .. tostring(out))
		end

		return out
	end

	function shortMathPlain(name, a, b, operation)
		local flat = name == "Vector2int16"

		local function read(v, index)
			if typeof(v) ~= name then
				plain("\1invalid argument #" .. index .. " (" .. name .. " expected, got " .. typeof(v) .. ")")
			end

			return v.X, v.Y, not flat and v.Z or 0
		end

		local bx, by, bz = read(b, 2)
		local ax, ay, az = read(a, 1)

		if flat then
			return D.Vector2int16.new(operation(ax, bx), operation(ay, by))
		end

		return D.Vector3int16.new(operation(ax, bx), operation(ay, by), operation(az, bz))
	end

	local shortScalePlain

	function D.shortScale(name, a, b, divide)
		local out = shortScalePlain(name, a, b, divide)

		if D.logOps then
			host.write(
				"OP "
					.. name
					.. (divide and " / " or " * ")
					.. tostring(a)
					.. " , "
					.. tostring(b)
					.. " = "
					.. tostring(out)
			)
		end

		return out
	end

	function shortScalePlain(name, a, b, divide)
		local flat = name == "Vector2int16"

		local function read(v, isDivisor)
			if typeof(v) == name then
				return v.X, v.Y, not flat and v.Z or 0
			end

			local n = (type(v) == "number" or type(v) == "string") and tonumber(v) or 0

			if n ~= n or math.abs(n) >= 2 ^ 31 then
				n = 0
			end

			if not (flat or isDivisor) then
				n = n >= 0 and math.floor(n) or math.ceil(n)
			end

			return n, n, n
		end

		local ax, ay, az = read(a, false)
		local bx, by, bz = read(b, divide)
		local strict = typeof(b) == name or (flat and typeof(a) == name)

		local function apply(x, y)
			if not divide then
				return D.f32(x * y)
			end

			if y == 0 then
				if strict then
					plain("Divide by zero exception")
				end

				return 0
			end

			return x / y
		end

		if flat then
			return D.Vector2int16.new(apply(ax, bx), apply(ay, by))
		end

		return D.Vector3int16.new(apply(ax, bx), apply(ay, by), apply(az, bz))
	end

	D.Vector3int16 =
		{ new = c(function(x, y, z)
			return makeShort3({ X = int16(x), Y = int16(y), Z = int16(z) })
		end, "new") }

	D.Vector2int16 = { new = c(function(x, y)
		return makeShort2({ X = int16(x), Y = int16(y) })
	end, "new") }

	local makeRegionShort = kind("Region3int16", {
		props = { Min = field("Min"), Max = field("Max") },
		string = function(d)
			return tostring(d.Min) .. "; " .. tostring(d.Max)
		end,
		eq = function(a, b)
			return a.Min == b.Min and a.Max == b.Max
		end,
	})

	D.Region3int16 = { new = c(function(a, b)
		return makeRegionShort({ Min = a, Max = b })
	end, "new") }

	local makeRegion

	local function region(low, high)
		local size = high - low
		local center = (low + high) * 0.5

		return makeRegion({ low = low, high = high, Size = size, CFrame = D.CFrame.new(center.x, center.y, center.z) })
	end

	makeRegion = kind("Region3", {
		props = { Size = field("Size"), CFrame = field("CFrame") },
		methods = {
			ExpandToGrid = function(self, resolution)
				local d = data[self]

				local function down(v)
					return math.floor(v / resolution) * resolution
				end

				local function up(v)
					return math.ceil(v / resolution) * resolution
				end

				return region(
					v3(down(d.low.x), down(d.low.y), down(d.low.z)),
					v3(up(d.high.x), up(d.high.y), up(d.high.z))
				)
			end,
		},
		string = function(d)
			return tostring(d.CFrame) .. string.format("; %.9g, %.9g, %.9g", d.Size.X, d.Size.Y, d.Size.Z)
		end,
	})

	D.Region3 = { new = c(function(a, b)
		return region(a or v3(0, 0, 0), b or v3(0, 0, 0))
	end, "new") }

	local function flags(typeName, names, shown, resolve)
		local props = {}

		for _, name in ipairs(names) do
			props[name] = field(name)
		end

		local make = kind(typeName, {
			props = props,
			string = function(d)
				local out = {}

				for _, name in ipairs(shown) do
					if d[name] then
						out[#out + 1] = name
					end
				end

				return table.concat(out, ", ")
			end,
			eq = equal,
		})

		return {
			new = c(function(...)
				local d = {}

				for _, name in ipairs(names) do
					d[name] = false
				end

				for i = 1, select("#", ...) do
					for _, name in ipairs(resolve((select(i, ...)))) do
						d[name] = true
					end
				end

				return make(d)
			end, "new"),
		}
	end

	local faceAxis = { Right = "X", Left = "X", Top = "Y", Bottom = "Y", Back = "Z", Front = "Z" }

	D.Axes = flags(
		"Axes",
		{ "X", "Y", "Z", "Top", "Bottom", "Left", "Right", "Back", "Front" },
		{ "X", "Y", "Z" },
		function(v)
			if typeof(v) ~= "EnumItem" then
				return {}
			end

			local axis = faceAxis[v.Name] or v.Name
			local pairsOf = { X = { "X", "Right", "Left" }, Y = { "Y", "Top", "Bottom" }, Z = { "Z", "Back", "Front" } }

			return pairsOf[axis] or {}
		end
	)

	D.Faces = flags(
		"Faces",
		{ "Right", "Top", "Back", "Left", "Bottom", "Front" },
		{ "Right", "Top", "Back", "Left", "Bottom", "Front" },
		function(v)
			return typeof(v) == "EnumItem" and faceAxis[v.Name] and { v.Name } or {}
		end
	)

	local makeWaypoint = kind("PathWaypoint", {
		props = { Position = field("Position"), Action = field("Action"), Label = field("Label") },
		string = function(d)
			return string.format("{%.9g, %.9g, %.9g}, ", d.Position.X, d.Position.Y, d.Position.Z)
				.. d.Action.Name
				.. ", "
				.. d.Label
		end,
		eq = equal,
	})

	D.PathWaypoint = {
		new = c(function(position, action, label)
			return makeWaypoint({
				Position = position or v3(0, 0, 0),
				Action = action or item("PathWaypointAction", "Walk"),
				Label = label or "",
			})
		end, "new"),
	}

	local fonts = {}

	for _, row in ipairs(tables.font) do
		fonts[row[1]] = { row[2], row[3], row[4] }
	end

	local makeFont = kind("Font", {
		props = {
			Family = field("Family"),
			Weight = field("Weight"),
			Style = field("Style"),
			Bold = function(d)
				return d.Weight.Value >= 600
			end,
		},
		string = function(d)
			return "Font { Family = "
				.. d.Family
				.. ", Weight = "
				.. d.Weight.Name
				.. ", Style = "
				.. d.Style.Name
				.. " }"
		end,
		eq = equal,
		writable = {
			Family = function(d, v)
				d.Family = tostring(v)
			end,
			Weight = function(d, v)
				if typeof(v) == "EnumItem" then
					d.Weight = v
				end
			end,
			Style = function(d, v)
				if typeof(v) == "EnumItem" then
					d.Style = v
				end
			end,
			Bold = function(d, v)
				d.Weight = item("FontWeight", v and "Bold" or "Regular")
			end,
		},
	})

	local function font(family, weight, style)
		if weight ~= nil and typeof(weight) ~= "EnumItem" then
			plain("Unable to cast " .. typeof(weight) .. " to FontWeight")
		end

		if style ~= nil and typeof(style) ~= "EnumItem" then
			plain("Unable to cast " .. typeof(style) .. " to FontStyle")
		end

		return makeFont({
			Family = family,
			Weight = weight or item("FontWeight", "Regular"),
			Style = style or item("FontStyle", "Normal"),
		})
	end

	D.font = font

	local function fontArgs(key, kind, n, first, weight, style)
		if n == 0 then
			error("missing argument #1 to '" .. key .. "' (" .. kind .. " expected)", 0)
		end

		local ok = kind == "number"
				and (type(first) == "number" or (type(first) == "string" and tonumber(first) ~= nil))
			or (kind == "string" and (type(first) == "string" or type(first) == "number"))

		if not ok then
			error("invalid argument #1 to '" .. key .. "' (" .. kind .. " expected, got " .. typeof(first) .. ")", 0)
		end

		if n >= 2 and not (typeof(weight) == "EnumItem" and weight.EnumType == D.Enum.FontWeight) and weight ~= nil then
			plain("Invalid value for enum 'FontWeight'")
		end

		if n >= 3 and not (typeof(style) == "EnumItem" and style.EnumType == D.Enum.FontStyle) and style ~= nil then
			plain("Invalid value for enum 'FontStyle'")
		end
	end

	D.Font = {
		new = c(function(...)
			local family, weight, style = ...
			fontArgs("new", "string", select("#", ...), family, weight, style)

			return font(tostring(family), weight, style)
		end, "new"),
		fromEnum = c(function(value)
			local row = typeof(value) == "EnumItem" and fonts[value.Name]

			if typeof(value) == "EnumItem" and tostring(value.EnumType) ~= "Font" then
				plain("Invalid type '" .. tostring(value.EnumType) .. "' for enum 'Font'")
			end

			if typeof(value) == "EnumItem" and value.Name == "Unknown" then
				error("Enum.Font.Unknown can't be passed to Font.fromEnum", 0)
			end

			if not row then
				plain("Invalid value for enum 'Font'")
			end

			return font(row[1], item("FontWeight", row[2]), item("FontStyle", row[3]))
		end, "fromEnum"),
		fromName = c(function(...)
			local name, weight, style = ...
			fontArgs("fromName", "string", select("#", ...), name, weight, style)

			return font("rbxasset://fonts/families/" .. tostring(name) .. ".json", weight, style)
		end, "fromName"),
		fromId = c(function(...)
			local id, weight, style = ...
			fontArgs("fromId", "number", select("#", ...), id, weight, style)

			if not (tonumber(id) > 0) then
				plain("ID passed to Font.fromId must be greater than zero.")
			end

			return font("rbxassetid://" .. tostring(math.floor(tonumber(id))), weight, style)
		end, "fromId"),
	}

	local function days(year, month, day)
		year = month <= 2 and year - 1 or year
		local era = math.floor(year / 400)
		local yoe = year - era * 400
		local mp = (month + 9) % 12
		local doy = math.floor((153 * mp + 2) / 5) + day - 1
		local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy

		return era * 146097 + doe - 719468
	end

	local function civil(z)
		z += 719468
		local era = math.floor(z / 146097)
		local doe = z - era * 146097

		local yoe =
			math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)

		local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
		local mp = math.floor((5 * doy + 2) / 153)
		local day = doy - math.floor((153 * mp + 2) / 5) + 1
		local month = mp < 10 and mp + 3 or mp - 9

		return month <= 2 and yoe + era * 400 + 1 or yoe + era * 400, month, day
	end

	local function lengthOf(year, month)
		local nextYear, nextMonth = year, month + 1

		if nextMonth > 12 then
			nextYear, nextMonth = year + 1, 1
		end

		return days(nextYear, nextMonth, 1) - days(year, month, 1)
	end

	local function fields(millis)
		local seconds = math.floor(millis / 1000)
		local day = math.floor(seconds / 86400)
		local year, month, monthDay = civil(day)
		local rest = seconds - day * 86400

		return {
			Year = year,
			Month = month,
			Day = monthDay,
			Hour = math.floor(rest / 3600),
			Minute = math.floor(rest / 60) % 60,
			Second = rest % 60,
			Millisecond = millis % 1000,
		},
			day
	end

	local LOW, HIGH = -17987443200, 253402300799
	local makeDate

	local function truncate(v)
		return (v >= 0 and math.floor(v) or math.ceil(v)) + 0
	end

	local function date(millis)
		local seconds = truncate(millis / 1000)

		if millis ~= millis or seconds < LOW or seconds > HIGH then
			plain(
				"Error interpreting timestamp as a precise point in time. Fields out of range. UnixTimestamp should be between -17987443200 and 253402300799."
			)
		end

		return makeDate({ millis = millis })
	end

	local function int32(v)
		if v ~= v or v >= 2 ^ 31 or v < -2 ^ 31 then
			return -2 ^ 31
		end

		return truncate(v)
	end

	local function fromFields(year, month, day, hour, minute, second, milli)
		year, month, day = truncate(year or 1970), truncate(month or 1), truncate(day or 1)

		for _, v in ipairs({ year, month, day }) do
			if v ~= v or math.abs(v) >= 2 ^ 31 then
				plain(
					"Error interpreting year, month, day, hour, minute, second as a precise point in time. Fields out of range."
				)
			end
		end

		if year >= 10000 then
			plain("Over the max DateTime supported: 9999-12-31T23:59:59Z")
		end

		if year < 1400 or month < 1 or month > 12 or day < 1 or day > lengthOf(year, month) then
			plain(
				"Error interpreting year, month, day, hour, minute, second as a precise point in time. Fields out of range."
			)
		end

		local function whole(v)
			v = v or 0
			v = v >= 0 and math.floor(v) or math.ceil(v)

			if v ~= v or v <= -2 ^ 31 or v >= 2 ^ 31 then
				return 2 ^ 31
			end

			return v
		end

		local ms = milli or 0
		ms = ms >= 0 and math.floor(ms) or math.ceil(ms)

		if ms ~= ms or math.abs(ms) > 2147483 then
			ms = -2147484
		end

		local seconds = days(year, month, day) * 86400 + whole(hour) * 3600 + whole(minute) * 60 + whole(second)
		local total = seconds * 1000 + ms

		if total < LOW * 1000 then
			plain("Below the min DateTime supported: 1400-01-01T00:00:00Z")
		elseif total >= (HIGH + 1) * 1000 then
			plain("Over the max DateTime supported: 9999-12-31T23:59:59Z")
		end

		return total
	end

	local british = {
		LT = "HH:mm",
		LTS = "HH:mm:ss",
		L = "DD/MM/YYYY",
		LL = "D MMMM YYYY",
		LLL = "D MMMM YYYY HH:mm",
		LLLL = "dddd, D MMMM YYYY HH:mm",
	}

	local function localized(pattern, locale)
		return tostring(locale):lower() == "en-gb" and british[pattern] or pattern
	end

	local months = {
		"January",
		"February",
		"March",
		"April",
		"May",
		"June",
		"July",
		"August",
		"September",
		"October",
		"November",
		"December",
	}

	local weekdays = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }

	local function ordinal(n)
		return n .. "o"
	end

	local function format(millis, pattern)
		local f, day = fields(millis)
		local weekday = (day + 4) % 7 + 1
		local yearDay = day - days(f.Year, 1, 1) + 1
		local half = (f.Hour - 1) % 12 + 1

		local function pad(n, width)
			return string.format("%0" .. width .. "d", n)
		end

		local time = half .. ":" .. pad(f.Minute, 2)
		local upper = f.Hour < 12 and "AM" or "PM"
		local short = months[f.Month]:sub(1, 3)

		local values = {
			YYYY = pad(f.Year, 4),
			YY = pad(f.Year % 100, 2),
			M = f.Month,
			Mo = ordinal(f.Month),
			MM = pad(f.Month, 2),
			MMM = short,
			MMMM = months[f.Month],
			D = f.Day,
			Do = ordinal(f.Day),
			DD = pad(f.Day, 2),
			DDD = yearDay,
			DDDo = ordinal(yearDay),
			DDDD = pad(yearDay, 3),
			d = weekday - 1,
			["do"] = ordinal(weekday - 1),
			dd = weekdays[weekday]:sub(1, 2),
			ddd = weekdays[weekday]:sub(1, 3),
			dddd = weekdays[weekday],
			H = f.Hour,
			HH = pad(f.Hour, 2),
			h = half,
			hh = pad(half, 2),
			m = f.Minute,
			mm = pad(f.Minute, 2),
			s = f.Second,
			ss = pad(f.Second, 2),
			S = math.floor(f.Millisecond / 100),
			SS = pad(math.floor(f.Millisecond / 10), 2),
			SSS = pad(f.Millisecond, 3),
			SSSS = pad(f.Millisecond, 3) .. "1",
			A = upper,
			a = upper:lower(),
			LT = time .. " " .. upper,
			LTS = time .. ":" .. pad(f.Second, 2) .. " " .. upper,
			L = pad(f.Month, 2) .. "/" .. pad(f.Day, 2) .. "/" .. f.Year,
			l = f.Month .. "/" .. f.Day .. "/" .. f.Year,
			LL = months[f.Month] .. " " .. f.Day .. ", " .. f.Year,
			ll = short .. " " .. f.Day .. ", " .. f.Year,
		}

		values.LLL = values.LL .. " " .. values.LT
		values.lll = values.ll .. " " .. values.LT
		values.LLLL = weekdays[weekday] .. ", " .. values.LLL
		values.llll = weekdays[weekday]:sub(1, 3) .. ", " .. values.ll .. " " .. values.LT
		local out, i = {}, 1

		while i <= #pattern do
			local literal = pattern:match("^%[(.-)%]", i)

			if literal then
				out[#out + 1] = literal
				i += #literal + 2
			else
				local ch = pattern:sub(i, i)
				local run = ch:match("%a") and pattern:match("^" .. ch .. "+", i) or ch
				local taken

				for size = 4, 1, -1 do
					local token = pattern:sub(i, i + size - 1)

					if values[token] ~= nil then
						taken = token
						break
					end
				end

				if taken then
					out[#out + 1] = tostring(values[taken])
					i += #taken
				else
					out[#out + 1] = ch
					i += 1
				end
			end
		end

		return table.concat(out)
	end

	local function needText(v, index, method)
		if type(v) ~= "string" then
			plain("invalid argument #" .. index .. " to '" .. method .. "' (string expected, got " .. typeof(v) .. ")")
		end
	end

	local function offset()
		return os.time(os.date("*t")) - os.time()
	end

	makeDate = kind("DateTime", {
		props = {
			UnixTimestamp = function(d)
				return truncate(d.millis / 1000)
			end,
			UnixTimestampMillis = field("millis"),
		},
		methods = {
			ToUniversalTime = function(self)
				return (fields(data[self].millis))
			end,
			ToLocalTime = function(self)
				return (fields(data[self].millis + offset() * 1000))
			end,
			ToIsoDate = function(self)
				local f = fields(data[self].millis)

				return string.format(
					"%04d-%02d-%02dT%02d:%02d:%02dZ",
					f.Year,
					f.Month,
					f.Day,
					f.Hour,
					f.Minute,
					f.Second
				)
			end,
			FormatUniversalTime = function(self, pattern, locale)
				needText(pattern, 2, "FormatUniversalTime")
				needText(locale, 3, "FormatUniversalTime")

				return format(data[self].millis, localized(pattern, locale))
			end,
			FormatLocalTime = function(self, pattern, locale)
				needText(pattern, 2, "FormatLocalTime")
				needText(locale, 3, "FormatLocalTime")

				return format(data[self].millis + offset() * 1000, localized(pattern, locale))
			end,
		},
		string = function(d)
			return string.format("%.0f", d.millis)
		end,
		eq = equal,
	})

	local function parseIso(source)
		local s = source:gsub("^%s+", "")
		local year, month, day, rest = s:match("^(%d%d%d%d)[%-/]( ?%d%d?)[%-/](%d%d)(.*)$")

		if not year then
			year, month = s:match("^(%d%d%d%d)[%-/]?$"), 1

			if not year then
				year, month = s:match("^(%d%d%d%d)[%-/](%d%d)[%-/]?$")
			end

			if not year then
				return nil
			end

			day, rest = 1, ""
		end

		local clock = { 0, 0, 0 }
		local read = 0
		local separator

		while read < 3 and #rest > 1 do
			separator = rest:sub(1, 1)
			local digits = rest:match("^.(%d%d)")

			if not digits then
				return nil
			end

			read += 1
			clock[read] = tonumber(digits)
			rest = rest:sub(4)
		end

		local milli, shift = 0, 0

		if read < 3 then
			rest = ""
		elseif rest ~= "" then
			local fraction, left = rest:match("^%.(%d*)(.*)$")

			if fraction then
				milli, rest = tonumber((fraction .. "000"):sub(1, 3)), left
			end

			local first = rest:sub(1, 1)

			if rest:match("^[Zz]%s") then
				rest = ""
			end

			rest = rest:gsub("^ ,", ",")

			if rest:match("^,%s") or rest:match("^%-[^%d%s]") then
				return nil
			end

			rest = rest:gsub("^,[^%d%s](%d)", ",%1")

			if rest:match("^:%d%d:%d%d$") then
				rest = ""
			end

			if
				separator == ":"
					and (first == ";" or rest:match("^[: ]%d%d%d") or rest:match("^ %d") or rest:match("^:%d%d?%D"))
				or rest == ","
				or rest == "+"
			then
				return nil
			end

			local offset = rest:match("^,(%d.*)$")

			offset = offset and "+" .. offset
				or rest:match("^:(%d%d?.*)$") and "+" .. rest:sub(2)
				or rest:match("[+-].*$")

			if offset then
				local sign, hours, tail = offset:match("^([+-])(%d%d?)(.*)$")

				if not sign then
					if offset:match("^%+") then
						return nil
					end

					sign, hours, tail = "+", "0", ""
				end

				local minutes, after = tail:match("^[:%-]?(%d?%d?)(.*)$")

				local seconds, beyond = after:match("^[:%-](%d%d?)(.*)$")

				if seconds then
					after = beyond
				end

				if after ~= "" and not after:match("^[%s:]") or tail:match("^%d") then
					return nil
				end

				local total = tonumber(hours) * 60 + (tonumber(minutes) or 0)
				total = sign == "+" and total or -total
				local extra = (tonumber(seconds) or 0) * (sign == "+" and 1 or -1)

				if total > 840 or total < -720 then
					return nil
				end

				shift = total * 60 + extra
			end
		end

		year, month, day = tonumber(year), tonumber(month), tonumber(day)

		if month < 1 or month > 12 or day < 1 or day > lengthOf(year, month) then
			return nil
		end

		local total = (days(year, month, day) * 86400 + clock[1] * 3600 + clock[2] * 60 + clock[3] - shift) * 1000
			+ milli

		if total < LOW * 1000 or total >= (HIGH + 1) * 1000 then
			return nil
		end

		return total
	end

	local function number(v, name)
		if type(v) ~= "number" then
			plain("invalid argument #1 to '" .. name .. "' (number expected, got " .. typeof(v) .. ")")
		end

		return v
	end

	D.DateTime = {
		now = c(function()
			return date(D.wall and math.floor((D.epoch + D.wall()) * 1000) or os.time() * 1000)
		end, "now"),
		fromUnixTimestamp = c(function(v)
			v = number(v, "fromUnixTimestamp")

			if v ~= v or math.abs(v) == math.huge then
				return date(v)
			end

			return date(truncate(v) * 1000)
		end, "fromUnixTimestamp"),
		fromUnixTimestampMillis = c(function(...)
			local v = ...

			if select("#", ...) == 0 then
				return date(0)
			end

			if type(v) ~= "number" then
				error("\1invalid argument #1 to 'fromUnixTimestampMillis' (number expected, got " .. typeof(v) .. ")", 0)
			end

			if v ~= v or v < LOW * 1000 or v >= (HIGH + 1) * 1000 then
				plain(
					"Error interpreting timestampMillis as a precise point in time. Fields out of range. UnixTimestampMillis should be between -17987443200000 and 253402300799999."
				)
			end

			return date(truncate(v))
		end, "fromUnixTimestampMillis"),
		fromUniversalTime = c(function(...)
			return date(select("#", ...) == 0 and 0 or fromFields(...))
		end, "fromUniversalTime"),
		fromLocalTime = c(function(...)
			return date((select("#", ...) == 0 and 0 or fromFields(...)) - offset() * 1000)
		end, "fromLocalTime"),
		fromIsoDate = c(function(source)
			needText(source, 1, "fromIsoDate")
			local millis = parseIso(source)

			return millis and date(millis) or nil
		end, "fromIsoDate"),
	}

	local makeContent = kind("Content", {
		props = { SourceType = field("SourceType"), Uri = field("Uri"), Object = field("Object") },
		string = function(d)
			local source = d.SourceType.Name

			if source == "Uri" then
				return "Content{SourceType=Uri, Uri=" .. d.Uri .. "}"
			end

			return "Content{SourceType=" .. source .. "}"
		end,
		eq = equal,
	})

	local function content(source, uri, object)
		return makeContent({ SourceType = item("ContentSourceType", source), Uri = uri, Object = object })
	end

	function D.opaqueContent(payload)
		return makeContent({ SourceType = item("ContentSourceType", "Opaque"), Payload = payload })
	end

	function D.contentPayload(value)
		local held = typeof(value) == "Content" and D.data[value]
		return held and held.Payload or nil
	end

	local none

	D.Content = setmetatable({
		fromUri = c(function(uri)
			return content(uri == "" and "None" or "Uri", uri ~= "" and uri or nil)
		end, "fromUri"),
		fromObject = c(function(...)
			if select("#", ...) == 0 then
				error("Invalid number of arguments.", 0)
			end

			local object = ...

			if object ~= nil and typeof(object) ~= "Object" then
				error("\1invalid argument #1 to 'fromObject' (Object expected, got " .. typeof(object) .. ")", 0)
			end

			if object == nil then
				error("Expected Object, got nil.", 0)
			end

			return content("Object", nil, object)
		end, "fromObject"),
		fromAssetId = c(function(...)
			if select("#", ...) == 0 then
				error("Invalid number of arguments.", 0)
			end

			local given = ...
			local id = (type(given) == "number" or type(given) == "string") and tonumber(given)

			if not id then
				error("\1invalid argument #1 to 'fromAssetId' (number expected, got " .. typeof(given) .. ")", 0)
			end

			if id ~= id or math.abs(id) == math.huge then
				error("Invalid id. Expected a finite value.", 0)
			end

			local whole = id < 0 and math.ceil(id - 0.5) or math.floor(id + 0.5)

			if math.abs(id) < 0.5 or id ~= id or math.abs(id) > 2 ^ 63 then
				whole = 0
			elseif math.abs(id) >= 2 ^ 63 then
				whole = -2 ^ 63
			elseif math.abs(id) >= 2 ^ 52 then
				whole = id
			end

			return content("Uri", "rbxassetid://" .. string.format("%.0f", whole + 0))
		end, "fromAssetId"),
	}, nil)

	none = content("None")
	D.Content.none = none

	local function curveKey(typeName)
		local make = kind(typeName, {
			props = {
				Time = field("Time"),
				Value = field("Value"),
				Interpolation = field("Interpolation"),
				LeftTangent = field("LeftTangent"),
				RightTangent = field("RightTangent"),
			},
			string = function(d)
				if typeName ~= "FloatCurveKey" then
					return string.format(
						"{%s, %s, %s, %s, %s}",
						d.Interpolation.Name,
						tostring(d.Time),
						tostring(d.Value),
						tostring(d.LeftTangent or 0),
						tostring(d.RightTangent or 0)
					)
				end

				return string.format(
					"{%s, %s, %s, %s, %s}",
					d.Interpolation.Name,
					tostring(d.Time),
					tostring(d.Value),
					tostring(d.LeftTangent),
					tostring(d.RightTangent)
				)
			end,
		})

		return {
			new = c(function(...)
				local time, value, interpolation = ...

				if type(value) == "table" and D.copyTable then
					value = D.copyTable(value, select("#", ...) - 1)
				end

				return make({ Time = f32(time), Value = value, Interpolation = interpolation })
			end, "new"),
		}
	end

	D.FloatCurveKey = curveKey("FloatCurveKey")

	D.RotationCurveKey = curveKey("RotationCurveKey")
	do
		local function copy(value, depth)
			if type(value) == "table" and D.copyTable then
				return D.copyTable(value, depth)
			end

			return value
		end

		local function number(value)
			if type(value) == "number" or type(value) == "string" then
				local n = tonumber(value)
				return n and f32(n)
			end

			return nil
		end

		local function interpolation(value)
			if typeof(value) ~= "EnumItem" then
				error("Invalid value for enum 'KeyInterpolationMode'", 0)
			end

			if tostring(value.EnumType) ~= "KeyInterpolationMode" then
				error("Invalid type '" .. tostring(value.EnumType) .. "' for enum 'KeyInterpolationMode'", 0)
			end

			return value
		end

		local function tangent(value)
			return number(value) or 0 / 0
		end

		local cubic = function(d)
			return d.Interpolation.Name == "Cubic"
		end

		local function same(a, b)
			local kind = type(a)
			return kind ~= "table" and kind ~= "function" and a == b
		end

		local make = kind("ValueCurveKey", {
			props = {
				Time = field("Time"),
				Value = function(d)
					return copy(d.Value, 1)
				end,
				Interpolation = field("Interpolation"),
				LeftTangent = field("LeftTangent"),
				RightTangent = field("RightTangent"),
			},
			writable = {
				Time = function(d, v)
					d.Time = number(v)
				end,
				Value = function(d, v)
					if v == nil then
						error("Failed to get input value for setValue of ValueCurveKey", 0)
					end

					d.Value = copy(v, 2)
				end,
				Interpolation = function(d, v)
					d.Interpolation = interpolation(v)

					if not cubic(d) then
						d.RightTangent = nil
					end
				end,
				LeftTangent = function(d, v)
					if v ~= nil then
						d.LeftTangent = tangent(v)
					end
				end,
				RightTangent = function(d, v)
					if v ~= nil then
						if not cubic(d) then
							error(
								"Attempting to set a right tangent value on a curve key for which the interpolation mode is not Cubic",
								0
							)
						end

						d.RightTangent = tangent(v)
					end
				end,
			},
			string = function()
				return ""
			end,
			eq = function(a, b)
				return a == b
					or a.Time ~= nil
						and a.Time == b.Time
						and same(a.Value, b.Value)
						and a.Interpolation == b.Interpolation
						and a.LeftTangent == b.LeftTangent
						and a.RightTangent == b.RightTangent
			end,
		})

		function D.blankValueKey()
			return make({ Time = 0, Interpolation = D.enum("KeyInterpolationMode", "Constant") })
		end

		D.ValueCurveKey = {
			new = c(function(...)
				local n = select("#", ...)

				if n < 2 or n > 3 then
					error("ValueCurveKey.new expects 2 or 3 input arguments", 0)
				end

				local time, value, mode = ...

				if value == nil then
					error("Failed to get value for second argument in ValueCurveKey", 0)
				end

				if n == 3 then
					mode = interpolation(mode)
				else
					mode = D.enum("KeyInterpolationMode", "Constant")
				end

				return make({ Time = number(time) or 0, Value = copy(value, n - 1), Interpolation = mode })
			end, "new"),
		}
	end

	local function list()
		return {}
	end

	local searchParams = D.bag("CatalogSearchParams", {
		SearchKeyword = "",
		MinPrice = 0,
		MaxPrice = 2147483647,
		IncludeOffSale = false,
		Limit = 30,
		CreatorName = "",
		CreatorId = 0,
		AssetTypes = list,
		BundleTypes = list,
		CategoryFilter = function()
			return item("CatalogCategoryFilter", "None")
		end,
		SalesTypeFilter = function()
			return item("SalesTypeFilter", "All")
		end,
		SortType = function()
			return item("CatalogSortType", "Relevance")
		end,
		SortAggregation = function()
			return item("CatalogSortAggregation", "AllTime")
		end,
		CreatorType = function()
			return item("CreatorTypeFilter", "All")
		end,
	})

	D.CatalogSearchParams = { new = c(function()
		return searchParams()
	end, "new") }
	do
		local STATES = { [0] = "Top", "Bottom", "Left", "Right", "Float" }

		local FIELDS = {
			"InitialDockState",
			"InitialEnabled",
			"InitialEnabledShouldOverrideRestore",
			"FloatingXSize",
			"FloatingYSize",
			"MinWidth",
			"MinHeight",
		}

		local WORDS = { "first", "second", "third", "fourth", "fifth", "sixth", "seventh" }

		local dockInfo = kind("DockWidgetPluginGuiInfo", {
			props = {},
			quoted = true,
			string = function(d)
				local out = {}

				for i, field_ in FIELDS do
					local v = d[i]

					out[i] = field_
						.. ":"
						.. (i == 1 and v or type(v) == "boolean" and (v and "1" or "0") or string.format("%d", v))
				end

				return table.concat(out, " ")
			end,
			eq = function(a, b)
				for i = 1, 7 do
					if a[i] ~= b[i] then
						return false
					end
				end

				return true
			end,
		})

		D.DockWidgetPluginGuiInfo = {
			new = c(function(...)
				local d = { "Right", false, false, 0, 0, 0, 0 }

				for i = 1, math.min(7, select("#", ...)) do
					local v = (select(i, ...))

					if i == 1 then
						local name

						if type(v) == "number" and v == v and v > -1 and v < 5 then
							name = STATES[math.floor(math.max(v, 0))]
						elseif typeof(v) == "EnumItem" and tostring(v.EnumType) == "InitialDockState" then
							name = v.Name
						end

						if not name then
							error("DockWidgetPluginGuiInfo.new first argument expects InitialDockState input", 0)
						end

						d[1] = name
					elseif i <= 3 then
						if type(v) ~= "boolean" then
							error(
								"DockWidgetPluginGuiInfo.new "
									.. WORDS[i]
									.. " arg should be a boolean for "
									.. FIELDS[i]
									.. ".",
								0
							)
						end

						d[i] = v
					else
						if type(v) ~= "number" then
							error(
								"DockWidgetPluginGuiInfo.new "
									.. WORDS[i]
									.. " argument expects an int for "
									.. FIELDS[i]
									.. ".",
								0
							)
						end

						local n = v < 0 and math.ceil(v) or math.floor(v)
						d[i] = (n == n and n >= -2147483648 and n <= 2147483647) and n + 0 or -2147483648

						if d[i] == 0 then
							d[i] = 0
						end
					end
				end

				return dockInfo(d)
			end, "new"),
		}
	end
	do
		local ORDER = {
			"Plugin",
			"LocalUser",
			"WritePlayer",
			"RobloxScript",
			"RobloxEngine",
			"RunClientScript",
			"RunServerScript",
			"AccessOutsideWrite",
			"Unassigned",
			"LoadUnownedAsset",
			"LoadString",
			"ScriptGlobals",
			"CreateInstances",
			"Basic",
			"Audio",
			"DataStore",
			"Network",
			"Physics",
			"UI",
			"CSG",
			"Chat",
			"Animation",
			"AvatarAppearance",
			"Input",
			"Environment",
			"RemoteEvent",
			"LegacySound",
			"Players",
			"CapabilityControl",
			"AssetRead",
			"AssetManagement",
			"DynamicGeneration",
			"PlatformAvatarEditing",
			"AssetCreateUpdate",
			"Capture",
			"SensitiveInput",
			"Monetization",
			"LoadOwnedAsset",
			"Social",
			"ServerCommunication",
			"Logging",
			"PromptExternalPurchase",
			"Groups",
			"Teleport",
			"Consequences",
			"Material",
			"AvatarBehavior",
			"RemoteCommand",
			"InternalTest",
			"PluginOrOpenCloud",
			"Assistant",
		}

		local ALIAS = { AssetRequire = "LoadUnownedAsset", Avatar = "AvatarAppearance" }
		local make

		local function capsOf(names)
			local set, list = {}, {}

			for _, name in names do
				set[ALIAS[name] or name] = true
			end

			for _, name in ORDER do
				if set[name] then
					table.insert(list, name)
				end
			end

			return make({ names = list, set = set })
		end

		local function named(value)
			if typeof(value) ~= "EnumItem" then
				error("Invalid value for enum 'SecurityCapability'", 0)
			end

			if tostring(value.EnumType) ~= "SecurityCapability" then
				error("Invalid type '" .. tostring(value.EnumType) .. "' for enum 'SecurityCapability'", 0)
			end

			return ALIAS[value.Name] or value.Name
		end

		local function gather(...)
			local names = {}

			for i = 1, select("#", ...) do
				table.insert(names, named((select(i, ...))))
			end

			return names
		end

		local function checkSelf(key, self)
			if typeof(self) ~= "SecurityCapabilities" then
				error(
					"invalid argument #1 to '"
						.. key
						.. "' (SecurityCapabilities expected, got "
						.. typeof(self)
						.. ")",
					0
				)
			end

			return data[self]
		end

		local function changed(self, key, add, ...)
			local d = checkSelf(key, self)
			local set = table.clone(d.set)

			for _, name in gather(...) do
				set[name] = add or nil
			end

			local names = {}

			for name in set do
				table.insert(names, name)
			end

			return capsOf(names)
		end

		local methods = {
			Contains = c(function(self, ...)
				local d = checkSelf("Contains", self)

				for _, name in gather(...) do
					if not d.set[name] then
						return false
					end
				end

				return true
			end, "Contains"),
			Add = c(function(self, ...)
				return changed(self, "Add", true, ...)
			end, "Add"),
			Remove = c(function(self, ...)
				return changed(self, "Remove", false, ...)
			end, "Remove"),
		}

		make = kind("SecurityCapabilities", {
			props = {},
			string = function(d)
				return table.concat(d.names, " | ")
			end,
			eq = function(a, b)
				return table.concat(a.names, ",") == table.concat(b.names, ",")
			end,
		})

		for name, method in methods do
			D.methodTables.SecurityCapabilities[name] = method
		end

		D.capabilitiesOf = capsOf

		D.capabilitySet = function(value)
			local d = data[value]
			return d and d.set or nil
		end

		D.SecurityCapabilities = {
			new = c(function(...)
				return capsOf(gather(...))
			end, "new"),
			fromCurrent = c(function()
				return capsOf({ table.unpack(ORDER, 6, 47 - 0) })
			end, "fromCurrent"),
		}
	end

	local handleMethods = {}
	local handleMeta = { __type = "InstanceHandle", __metatable = "The metatable is locked" }

	local function handle(instance)
		local made = host.userdata(handleMeta)
		data[made] = { instance = instance }

		return made
	end

	handleMeta.__index = function(self, key)
		if key == "Get" then
			return host.cfunction(function(...)
				if select("#", ...) == 0 then
					error("\1missing argument #1 to 'Get' (InstanceHandle expected)", 0)
				end

				local other = ...

				if typeof(other) ~= "InstanceHandle" then
					error("\1invalid argument #1 to 'Get' (InstanceHandle expected, got " .. typeof(other) .. ")", 0)
				end

				return data[other].instance
			end, "Get")
		end

		if type(key) ~= "string" then
			error("\1invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
		end

		plain(key .. " is not a valid member of InstanceHandle")
	end

	handleMeta.__newindex = function(_, key)
		plain(tostring(key) .. " is not a valid member of InstanceHandle")
	end

	handleMeta.__tostring = function(self)
		local instance = data[self].instance
		return instance and instance.Name or "nil"
	end

	handleMeta.__eq = function(a, b)
		return data[a].instance == data[b].instance
	end

	D.seal(handleMeta)
	D.metas.InstanceHandle = handleMeta
	D.instanceHandle = handle

	function D.handleTarget(value)
		return data[value] and data[value].instance
	end

	D.InstanceHandle = {
		new = c(function(instance)
			if instance ~= nil and typeof(instance) ~= "Instance" then
				plain("InstanceHandle.new expects an Instance argument")
			end

			return handle(instance)
		end, "new"),
	}

	D.User = {
		fromId = c(function(kind, id)
			return "User:" .. tostring(id or kind)
		end, "fromId"),
		fromString = c(function(text)
			return text
		end, "fromString"),
	}

	local shared = setmetatable({}, { __mode = "k" })
	local states = setmetatable({}, { __mode = "k" })
	local hashes = {}

	local function fnv1a(text)
		local known = hashes[text]

		if known then
			return known
		end

		local lo, hi = 0x84222325, 0xcbf29ce4

		for i = 1, #text do
			lo = bit32.bxor(lo, string.byte(text, i))
			local product = lo * 0x1b3
			hi = (hi * 0x1b3 + math.floor(product / 4294967296) + lo * 256) % 4294967296
			lo = product % 4294967296
		end

		known = { lo, hi }
		hashes[text] = known

		return known
	end

	local function slot(hash, level)
		local from = level * 5

		if from + 5 <= 32 then
			return bit32.extract(hash[1], from, 5)
		elseif from >= 32 then
			return bit32.extract(hash[2], from - 32, math.min(5, 64 - from))
		end

		return bit32.extract(hash[1], from, 32 - from) + bit32.extract(hash[2], 0, from + 5 - 32) * 2 ^ (32 - from)
	end

	local function walk(keys, level, state, out)
		if level * 5 >= 64 then
			table.sort(keys, function(a, b)
				return (state.rank[a] or 0) > (state.rank[b] or 0)
			end)

			for _, key in ipairs(keys) do
				out[#out + 1] = key
			end

			return
		end

		local slots = {}

		for _, key in ipairs(keys) do
			local at = slot(fnv1a(key), level)
			slots[at] = slots[at] or {}
			table.insert(slots[at], key)
		end

		for at = 0, 31 do
			if slots[at] and #slots[at] == 1 then
				out[#out + 1] = slots[at][1]
			end
		end

		for at = 0, 31 do
			if slots[at] and #slots[at] > 1 then
				walk(slots[at], level + 1, state, out)
			end
		end
	end

	local function ordered(content)
		local numbers, strings = {}, {}

		for key in pairs(content) do
			if type(key) == "number" then
				numbers[#numbers + 1] = key
			else
				strings[#strings + 1] = key
			end
		end

		table.sort(numbers)

		if #strings > 0 then
			walk(strings, 0, states[content], numbers)
		end

		return numbers
	end

	local function put(content, key, value, front)
		local state = states[content]

		if value ~= nil and (content[key] == nil or state.marked or state.once or front) then
			state.count += 1
			state.rank[key] = state.count
		end

		state.once = nil
		content[key] = value
	end

	local function mark(value)
		local content = shared[value]

		if content then
			states[content].marked = true
		end
	end

	D.markShared = mark

	local tableCount = 0

	local function sharedTable(content, from)
		local meta = { __type = "SharedTable", __metatable = "The metatable is locked" }
		local made = host.userdata(meta)

		if not states[content] then
			local source = from and states[from]
			states[content] = { rank = source and table.clone(source.rank) or {}, count = source and source.count or 0 }
		end

		meta.__index = function(_, key)
			local value = content[key]

			if typeof(value) == "InstanceHandle" then
				return D.instanceHandle(D.handleTarget(value))
			end

			return value
		end

		meta.__newindex = function(_, key, value)
			if type(value) == "table" then
				local inner = sharedTable({})

				for k, v in pairs(value) do
					inner[k] = v
				end

				value = inner
			end

			if typeof(value) == "User" then
				error("Users can not be stored in a SharedTable", 0)
			end

			mark(value)
			put(content, key, value)
		end

		meta.__len = function()
			return #content
		end

		meta.__iter = function()
			local keys, copy, index = ordered(content), table.clone(content), 0

			return function()
				index += 1
				local key = keys[index]

				if key ~= nil then
					return key, copy[key]
				end

				return nil
			end
		end

		tableCount += 1
		local address = string.format("SharedTable: 0x%016x", 0x1f3a2c40 + tableCount * 64)

		meta.__tostring = function()
			return address
		end

		shared[made] = content
		return made
	end

	local function contentOf(value, index, name)
		local content = shared[value]

		if not content then
			error(
				"invalid argument #"
					.. index
					.. " to '"
					.. name
					.. "' (SharedTable expected, got "
					.. typeof(value)
					.. ")",
				0
			)
		end

		return content
	end

	local function copyOf(value, deep, name)
		local content = contentOf(value, 1, name)
		local copy = table.clone(content)

		if table.isfrozen(copy) then
			copy = {}

			for k, v in pairs(content) do
				copy[k] = v
			end
		end

		local made = sharedTable(copy, content)
		states[content].once = true
		states[copy].once = true

		if deep then
			mark(value)

			for key, held in pairs(copy) do
				if shared[held] then
					copy[key] = copyOf(held, true, name)
				end
			end
		end

		return made, copy
	end

	D.SharedTable = {
		new = c(function(initial)
			local content = {}
			local made = sharedTable(content)

			for key, value in pairs(initial or {}) do
				made[key] = value
			end

			return made
		end, "new"),
		clear = c(function(t)
			table.clear(contentOf(t, 1, "clear"))
		end, "clear"),
		size = c(function(t)
			local n = 0

			for _ in pairs(contentOf(t, 1, "size")) do
				n += 1
			end

			return n
		end, "size"),
		clone = c(function(t, deep)
			return (copyOf(t, deep == true, "clone"))
		end, "clone"),
		increment = c(function(t, key, delta)
			local content = contentOf(t, 1, "increment")
			local old = content[key]
			put(content, key, (old or 0) + delta)

			return old
		end, "increment"),
		update = c(function(t, key, change)
			local content = contentOf(t, 1, "update")
			states[content].marked = true
			put(content, key, change(content[key]), true)
		end, "update"),
		isFrozen = c(function(t)
			contentOf(t, 1, "isFrozen")
			return false
		end, "isFrozen"),
		cloneAndFreeze = c(function(t, deep)
			local made, copy = copyOf(t, deep == true, "cloneAndFreeze")
			table.freeze(copy)

			return made
		end, "cloneAndFreeze"),
	}
end