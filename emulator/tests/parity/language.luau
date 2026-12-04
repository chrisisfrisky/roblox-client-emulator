case("tostring", function(put)
	for _, v in ipairs({ 0, -0, 1, 1.5, 1 / 3, 1e15, 1e16, 1e21, 123456789.125, -1e-7, math.huge, -math.huge, math.pi }) do
		put(tostring(v))
	end

	put(string.format("%d %5.2f %-4s| %q %x %X %o %e %g %%", 5, 3.14159, "ab", 'a\n"', 255, 255, 8, 12345.678, 1e-9))
	put(string.format("%* %* %*", 1.5, true, "s"), `x {1 + 1} y`)
end)

case("libs", function(put, try)
	put(string.split("a,b,,c", ","), string.pack("i4", 5):byte(1, -1))

	put(
		table.find({ 5, 6 }, 6),
		table.create(3, "x"),
		table.freeze({}) ~= nil,
		table.isfrozen(string),
		table.isfrozen(Vector3),
		table.isfrozen(Enum),
		table.isfrozen(_G),
		table.isfrozen(shared)
	)

	put(
		math.clamp(5, 1, 3),
		math.sign(-2),
		math.round(-2.5),
		math.map and math.map(1, 0, 2, 0, 10),
		math.lerp and math.lerp(0, 10, 0.5),
		bit32.countlz(1),
		bit32.byteswap(1)
	)

	try(function()
		return math.clamp(1, 3, 2)
	end)

	put(utf8.len("héllo"), utf8.char(233, 128512))
	local b = buffer.fromstring("abcd")
	put(buffer.len(b), buffer.readu32(b, 0), buffer.tostring(b))
	put(type(gcinfo()), type(collectgarbage("count")), _VERSION, type(_G), _G == shared, typeof(newproxy()))
	put(vector and vector.create(1, 2, 3), vector and vector.magnitude(vector.create(3, 4, 0)))
end)

case("env", function(put, try)
	put(
		getfenv().script == script,
		rawget(getfenv(), "game"),
		rawget(getfenv(), "print"),
		getfenv(print) ~= nil,
		debug.info(print, "s"),
		debug.info(print, "n"),
		debug.info(print, "a")
	)

	put(
		debug.info(1, "s") ~= nil,
		debug.info(1, "l") > 0,
		(debug.traceback():gsub("Players%.[^:]-%.PlayerScripts%.%w+", "S"):gsub(":%d+", ":N"))
	)

	_G.parity = 1
	shared.parity = 2
	put(_G.parity, shared.parity, getfenv()._G == _G)

	try(function()
		error("plain")
	end)

	try(function()
		error("lvl2", 2)
	end)

	try(function()
		error("none", 0)
	end)

	try(function()
		error({ code = 1 })
	end)

	try(function()
		error()
	end)

	try(function()
		assert(false)
	end)

	try(function()
		assert(false, "msg")
	end)

	try(function()
		local x
		return x.y
	end)

	try(function()
		local x = {}
		return x.y.z
	end)

	try(function()
		return 1 + "a"
	end)

	try(function()
		return {} < {}
	end)

	try(function()
		local f = 5
		f()
	end)

	try(function()
		return #5
	end)

	try(function()
		return "a" .. {}
	end)
end)