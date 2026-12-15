return function(D, I, base)
	local function plain(message)
		error(message, 0)
	end

	local function located(message)
		error("\1" .. message, 0)
	end

	local function want(name, index, kind, n, v)
		if n < index then
			located(string.format("missing argument #%d to '%s' (%s expected)", index, name, kind))
		end

		if kind == "number" and tonumber(v) then
			return
		end

		if kind == "string" and type(v) == "number" then
			return
		end

		if typeof(v) ~= kind then
			located(string.format("invalid argument #%d to '%s' (%s expected, got %s)", index, name, kind, typeof(v)))
		end
	end

	local function L(types, need)
		return function(name, n, ...)
			need = need or #types

			for i = 1, math.max(need, math.min(n, #types)) do
				want(name, i, types[i], n, (select(i, ...)))
			end
		end
	end

	local function castName(v)
		local t = typeof(v)

		if t == "number" then
			return "double"
		elseif t == "boolean" then
			return "bool"
		elseif t == "table" then
			return (next(v) == nil or v[1] ~= nil) and "Array" or "Dictionary"
		elseif t == "function" then
			return "Function"
		elseif t == "EnumItem" then
			return tostring(v.EnumType)
		end

		return t
	end

	local function required(index, n, v)
		if n < index or v == nil then
			plain("Argument " .. index .. " missing or nil")
		end
	end

	local function cast(v, kind)
		plain("Unable to cast " .. castName(v) .. " to " .. kind)
	end

	local function atLeast(count)
		return function(_, n)
			if n < count then
				plain("Argument " .. count .. " missing or nil")
			end
		end
	end

	local function selfThen(count)
		return function(_, n)
			if n == 0 then
				plain("Argument 1 missing or nil")
			elseif n < count then
				plain("Argument " .. count .. " missing or nil")
			end
		end
	end

	local function guard(name, f, check)
		return function(...)
			check(name, select("#", ...), ...)
			return f(...)
		end
	end

	local function apply(container, key, check, name)
		local current = container[key]
		local record = current and D.raws[current]

		if record then
			container[key] = D.c(guard(name or key, record.f, check), record.name)
		end
	end

	local function replace(container, key, f)
		local current = container[key]
		local record = current and D.raws[current]

		if record then
			container[key] = D.c(f(record.f), record.name)
		end
	end

	local task = table.clone(base.task)
	apply(task, "cancel", L({ "thread" }))

	apply(task, "delay", function(_, n, a, b)
		if a ~= nil and not tonumber(a) then
			located(string.format("invalid argument #1 to 'delay' (number expected, got %s)", typeof(a)))
		end

		if type(b) ~= "function" and type(b) ~= "thread" then
			located("invalid argument #2 to 'delay' (function or thread expected)")
		end
	end)

	for _, key in ipairs({ "desynchronize", "synchronize" }) do
		apply(task, key, function()
			plain("task." .. key .. "() may only be called from a script that is a descendant of an Actor")
		end)
	end

	apply(task, "wait", function(_, n, a)
		if coroutine.isyieldable() and a ~= nil and not tonumber(a) then
			located(string.format("invalid argument #1 to 'wait' (number expected, got %s)", typeof(a)))
		end
	end)

	base.task = table.freeze(task)

	local instance = table.clone(base.Instance)
	apply(instance, "fromExisting", L({ "Instance" }))

	replace(instance, "new", function(f)
		return function(...)
			local class, parent = ...

			if select("#", ...) == 0 then
				located("missing argument #1 to 'new' (string expected)")
			end

			if type(class) == "number" then
				class = tostring(class)
			end

			want("new", 1, "string", 1, class)
			return f(class, parent)
		end
	end)

	base.Instance = table.freeze(instance)

	local function library(name, edit)
		local copy = table.clone(base[name])
		edit(copy)
		base[name] = table.freeze(copy)
	end

	local function enumArgument(kind)
		return function(f)
			return function(v)
				if v == nil then
					plain("Argument 1 missing or nil")
				end

				if type(v) == "number" then
					local item = D.Enum[kind]:FromValue(math.floor(v))

					if not item then
						cast(v, kind)
					end

					v = item
				elseif type(v) == "string" then
					local ok, item = pcall(function()
						return D.Enum[kind][v]
					end)

					if not ok then
						cast(v, kind)
					end

					v = item
				elseif type(v) == "userdata" and typeof(v) == "userdata" then
					plain("Unable to cast null to " .. kind)
				elseif typeof(v) ~= "EnumItem" or tostring(v.EnumType) ~= kind then
					cast(v, kind)
				end

				return f(v)
			end
		end
	end

	library("SharedTable", function(t)
		for _, key in ipairs({ "clear", "clone", "cloneAndFreeze", "increment", "isFrozen", "size", "update" }) do
			apply(t, key, function(name, n)
				if n == 0 then
					located(string.format("missing argument #1 to '%s' (SharedTable expected)", name))
				end
			end)
		end

		apply(t, "new", function(name, n, a)
			if a ~= nil and typeof(a) ~= "table" and typeof(a) ~= "SharedTable" then
				located(string.format("invalid argument #1 to 'new' (table expected, got %s)", typeof(a)))
			end
		end)
	end)

	library("Vector3", function(t)
		for _, key in ipairs({ "FromAxis", "fromAxis" }) do
			replace(t, key, enumArgument("Axis"))
		end

		for _, key in ipairs({ "FromNormalId", "fromNormalId" }) do
			replace(t, key, enumArgument("NormalId"))
		end

		apply(t, "max", L({ "Vector3" }))
		apply(t, "min", L({ "Vector3" }))
	end)

	library("Vector2", function(t)
		apply(t, "max", L({ "Vector2" }))
		apply(t, "min", L({ "Vector2" }))
	end)

	library("CFrame", function(t)
		for _, key in ipairs({ "Angles", "fromEulerAnglesXYZ", "fromEulerAnglesYXZ", "fromOrientation" }) do
			apply(t, key, atLeast(3))
		end

		apply(t, "fromAxisAngle", atLeast(2))

		apply(t, "fromEulerAngles", function(name, n)
			if n < 3 then
				located("missing argument #3 to 'fromEulerAngles' (number expected)")
			end
		end)

		apply(t, "fromMatrix", L({ "Vector3", "Vector3", "Vector3" }))
		apply(t, "fromRotationBetweenVectors", L({ "Vector3", "Vector3" }))
		apply(t, "lookAlong", L({ "Vector3", "Vector3" }))
		apply(t, "lookAt", L({ "Vector3", "Vector3" }))

		apply(t, "new", function(name, n, a)
			if (n == 1 or n == 2) and typeof(a) ~= "Vector3" then
				located(string.format("invalid argument #1 to 'new' (Vector3 expected, got %s)", typeof(a)))
			end
		end)
	end)

	library("Rect", function(t)
		apply(t, "new", function(_, n)
			if n == 1 then
				plain("Invalid number of arguments: 1")
			end
		end)
	end)

	library("Color3", function(t)
		apply(t, "fromHSV", function(_, n)
			if n < 3 then
				plain("Color3.fromHSV requires three arguments")
			end
		end)

		apply(t, "fromHex", function(_, n, a)
			if n == 0 then
				plain("Color3.fromHex requires one argument")
			end

			local hex = (type(a) == "string" or type(a) == "number") and tostring(a):gsub("#", "")

			if not hex or (#hex ~= 3 and #hex ~= 6) or hex:find("%X") then
				plain("Unable to convert characters to hex value")
			end
		end)

		apply(t, "toHSV", function(_, n, a)
			if n == 0 then
				plain("Color3.toHSV requires a Color3 argument")
			end

			want("toHSV", 1, "Color3", n, a)
		end)
	end)

	library("NumberRange", function(t)
		apply(t, "new", L({ "number" }))
	end)

	for _, entry in ipairs({
		{ "NumberSequence", " table of NumberSequenceKeypoints expected." },
		{ "ColorSequence", " table expected." },
	}) do
		library(entry[1], function(t)
			apply(t, "new", function(_, n, a)
				local accepted = type(a) == "table"
					or (entry[1] == "NumberSequence" and type(a) == "number")
					or typeof(a) == "Color3"

				if not accepted then
					plain(entry[1] .. ".new():" .. entry[2])
				end

				if type(a) == "table" and #a < 2 then
					plain(entry[1] .. ": requires at least 2 keypoints")
				end
			end)
		end)
	end

	library("NumberSequenceKeypoint", function(t)
		apply(t, "new", L({ "number", "number" }))
	end)

	library("ColorSequenceKeypoint", function(t)
		apply(t, "new", function(name, n, a, b)
			want("new", 1, "number", n, a)

			if typeof(b) ~= "Color3" then
				plain("could not parse arg #2 to ColorSequenceKeypoint.new(), Color3 expected.")
			end
		end)
	end)

	library("Random", function(t)
		apply(t, "new", function(_, n, a)
			if a ~= nil then
				want("new", 1, "number", n, a)
			end
		end)
	end)

	library("Path2DControlPoint", function(t)
		apply(t, "new", function(_, n, a)
			if n >= 1 then
				want("new", 1, "UDim2", n, a)
			end
		end)
	end)

	library("Ray", function(t)
		apply(t, "new", function(_, n, a)
			if n >= 1 then
				want("new", 1, "Vector3", n, a)
			end
		end)
	end)

	apply(base, "spawn", function(_, n)
		if n == 0 then
			plain("Spawn function requires 1 argument")
		end
	end)

	apply(base, "delay", function(_, n)
		if n < 2 then
			plain("delay function requires 2 arguments")
		end
	end)

	replace(base, "collectgarbage", function(f)
		return function(...)
			local option = ...

			if type(option) == "number" then
				option = tostring(option)
			end

			want("collectgarbage", 1, "string", select("#", ...), option)
			return f(option)
		end
	end)

	library("os", function(t)
		apply(t, "time", function(_, n, a)
			if a ~= nil then
				want("time", 1, "table", n, a)
			end
		end)
	end)

	library("utf8", function(t)
		for _, key in ipairs({ "graphemes", "nfcnormalize", "nfdnormalize" }) do
			apply(t, key, L({ "string" }))
		end
	end)

	library("debug", function(t)
		apply(t, "profilebegin", function(_, n, a)
			if a == nil then
				plain(
					"debug.profilebegin(string) parameter must be string, got an unexpected type. Not opening profile block."
				)
			end

			want("profilebegin", 1, "string", n, a)
		end)
	end)

	local random = D.methodTables.Random
	apply(random, "NextUnitVector", L({ "Random" }))
	apply(random, "Clone", L({ "Random" }))

	local enum = D.methodTables.Enum
	apply(enum, "GetEnumItems", L({ "Enum" }))

	apply(enum, "FromName", function(name, n, a, b)
		want("FromName", 1, "Enum", n, a)

		if n < 2 or type(b) ~= "string" then
			if n < 2 then
				located("missing argument #2 to 'FromName' (string expected)")
			end

			located("invalid argument #2 to 'FromName' (string expected, got " .. typeof(b) .. ")")
		end
	end)

	apply(enum, "FromValue", L({ "Enum", "number" }))

	local methods = I.methods

	local function before(name, check)
		local f = methods[name]

		methods[name] = function(...)
			check(select("#", ...), ...)
			return f(...)
		end
	end

	for _, name in ipairs({ "FindFirstChild", "IsA", "GetAttribute", "SetAttribute" }) do
		before(name, function(n, _, a)
			required(1, n - 1, a)
		end)
	end

	before("GetPropertyChangedSignal", function(n, self, a)
		required(1, n - 1, a)
		local node = I.nodes[self]

		if
			not node.info.props[a]
			and a ~= "Name"
			and a ~= "Parent"
			and not node.lenient
			and not node.info.security[a]
			and a ~= "UniqueId"
			and a ~= "Tags"
			and a ~= "Attributes"
			and a ~= "HistoryId"
		then
			if a == "value" and tostring(node.info.defaultName) == "Value" then
				plain("value is not a scriptable property.")
			end

			plain(tostring(a) .. " is not a valid property name.")
		end
	end)

	for _, name in ipairs({ "GetService", "FindService" }) do
		before(name, function(n, _, a)
			required(1, n - 1, a)
		end)
	end

	before("SetControlPoints", function(n, _, a)
		required(1, n - 1, a)

		if type(a) ~= "table" then
			cast(a, "Array")
		end
	end)

	for _, name in ipairs({
		"GetPositionOnCurve",
		"GetTangentOnCurve",
		"GetPositionOnCurveArcLength",
		"GetTangentOnCurveArcLength",
	}) do
		before(name, function(n, _, a)
			required(1, n - 1, a)

			if not tonumber(a) then
				cast(a, "float")
			end
		end)
	end
end