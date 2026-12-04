return function(D, I)
	local LIBRARIES =
		{ CFrame = true, Vector3 = true, Vector2 = true, UDim2 = true, UDim = true, Color3 = true, Rect = true }

	local RESULTS = {
		number = true,
		Vector3 = true,
		Vector2 = true,
		CFrame = true,
		UDim2 = true,
		UDim = true,
		Color3 = true,
		Rect = true,
	}

	local PATH = {
		GetLength = true,
		GetBoundingRect = true,
		GetPositionOnCurve = true,
		GetPositionOnCurveArcLength = true,
		GetTangentOnCurve = true,
		GetTangentOnCurveArcLength = true,
	}

	local data = D.data

	local function quote(s)
		return '"' .. s:gsub('[%c"\\]', function(ch)
			return string.format("\\u%04x", ch:byte())
		end) .. '"'
	end

	local function number(n)
		return quote(string.format("%.17g", n))
	end

	local function list(items)
		return "[" .. table.concat(items, ",") .. "]"
	end

	local function encode(v)
		local t = typeof(v)

		if t == "number" then
			return list({ '"n"', number(v) })
		elseif t == "string" then
			return list({ '"s"', quote(v) })
		elseif t == "boolean" then
			return list({ '"b"', tostring(v) })
		elseif t == "nil" then
			return list({ '"nil"' })
		elseif t == "Vector3" then
			return list({ '"v3"', number(v.X), number(v.Y), number(v.Z) })
		elseif t == "Vector2" then
			return list({ '"v2"', number(v.X), number(v.Y) })
		elseif t == "CFrame" then
			local d = data[v]
			local out = { '"cf"', number(d.p.x), number(d.p.y), number(d.p.z) }

			for _, n in ipairs(d.r) do
				out[#out + 1] = number(n)
			end

			return list(out)
		elseif t == "UDim2" then
			return list({ '"ud2"', number(v.X.Scale), number(v.X.Offset), number(v.Y.Scale), number(v.Y.Offset) })
		elseif t == "UDim" then
			return list({ '"ud"', number(v.Scale), number(v.Offset) })
		elseif t == "Color3" then
			return list({ '"c3"', number(v.R), number(v.G), number(v.B) })
		elseif t == "EnumItem" then
			return list({ '"enum"', quote(tostring(v)) })
		end

		return nil
	end

	local function decode(entry)
		local kind = entry[1]
		local n = {}

		for i = 2, #entry do
			n[i - 1] = tonumber(entry[i])
		end

		if kind == "n" then
			return n[1]
		elseif kind == "v3" then
			return D.v3(n[1], n[2], n[3])
		elseif kind == "v2" then
			return D.vec2(n[1], n[2])
		elseif kind == "cf" then
			return D.cframe(D.v3(n[1], n[2], n[3]), { table.unpack(n, 4, 12) })
		elseif kind == "ud2" then
			return D.udim2(n[1], n[2], n[3], n[4])
		elseif kind == "ud" then
			return D.udim(n[1], n[2])
		elseif kind == "c3" then
			return D.color(n[1], n[2], n[3])
		elseif kind == "rect" then
			return D.rect(D.vec2(n[1], n[2]), D.vec2(n[3], n[4]))
		end

		return nil
	end

	local function parse(text)
		local out = {}

		for body in text:gmatch("%[([^%[%]]*)%]") do
			local entry = {}

			for item in body:gmatch('"([^"]*)"') do
				entry[#entry + 1] = item
			end

			out[#out + 1] = entry
		end

		return out
	end

	local function arguments(args, first)
		local out = {}

		for i = first, args.n do
			local e = encode(args[i])

			if not e then
				return nil
			end

			out[#out + 1] = e
		end

		return list(out)
	end

	local function request(name, args, result)
		local first = args[1]
		local kind = typeof(first)

		if kind == "Instance" then
			local node = I.nodes[first]

			if not node or node.ClassName ~= "Path2D" or not PATH[name] then
				return nil
			end

			local points = {}

			for i, point in ipairs(node.points or {}) do
				local d = data[point]
				points[i] = list({ encode(d.Position), encode(d.LeftTangent), encode(d.RightTangent) })
			end

			local size = node.Parent and I.absoluteSize(node.Parent) or D.vec2(0, 0)
			local rest = arguments(args, 2)

			return rest
				and '{"kind":"path","name":'
					.. quote(name)
					.. ',"width":'
					.. number(size.X)
					.. ',"height":'
					.. number(size.Y)
					.. ',"thickness":'
					.. number(first.Thickness)
					.. ',"points":'
					.. list(points)
					.. ',"args":'
					.. rest
					.. "}"
		end

		if not RESULTS[typeof(result)] then
			return nil
		end

		local methods = kind == "Vector3" and D.vectorCache or D.methodTables[kind]

		if LIBRARIES[kind] and methods and methods[name] then
			local rest, self = arguments(args, 2), encode(first)

			return rest
				and self
				and '{"kind":"method","owner":'
					.. quote(kind)
					.. ',"name":'
					.. quote(name)
					.. ',"self":'
					.. self
					.. ',"args":'
					.. rest
					.. "}"
		end

		local owner = typeof(result)

		if owner == "number" or not LIBRARIES[owner] or not D[owner] or not D[owner][name] then
			return nil
		end

		local rest = arguments(args, 1)

		return rest
			and '{"kind":"library","owner":'
				.. quote(owner)
				.. ',"name":'
				.. quote(name)
				.. ',"args":'
				.. rest
				.. "}"
	end

	local O = {}

	function O.apply(name, args, results)
		if results.n < 2 then
			return
		end

		local text = request(name, args, results[2])

		if not text then
			return
		end

		local answer = host.query(text)

		if answer == "" then
			return
		end

		for i, entry in ipairs(parse(answer)) do
			local value = decode(entry)

			if value ~= nil then
				results[i + 1] = value
			end
		end
	end

	return O
end