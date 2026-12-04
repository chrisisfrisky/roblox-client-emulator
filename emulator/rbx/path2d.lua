return function(D)
	local f32, data = D.f32, D.data
	local TOLERANCE, DEPTH, ARC_STEPS = f32(1e-5), 18, 32

	local function add(a, b)
		return f32(a + b)
	end

	local function sub(a, b)
		return f32(a - b)
	end

	local function mul(a, b)
		return f32(a * b)
	end

	local function div(a, b)
		return f32(a / b)
	end

	local function resolve(u, size)
		local x, y = data[data[u].X], data[data[u].Y]
		return { add(mul(x.Scale, size.X), x.Offset), add(mul(y.Scale, size.Y), y.Offset) }
	end

	local closed = false

	local function segments(points, size)
		local out = {}
		local n = #points
		local count = n < 2 and 0 or n == 2 and 1 or closed and n or n - 1

		for i = 1, count do
			local a, b = data[points[i]], data[points[i % n + 1]]
			local start, finish = resolve(a.Position, size), resolve(b.Position, size)
			local right, left = resolve(a.RightTangent, size), resolve(b.LeftTangent, size)
			local first = { add(start[1], right[1]), add(start[2], right[2]) }
			local second = { add(finish[1], left[1]), add(finish[2], left[2]) }
			local hasRight, hasLeft = right[1] ~= 0 or right[2] ~= 0, left[1] ~= 0 or left[2] ~= 0

			if hasRight and hasLeft then
				out[i] = { kind = 3, start, first, second, finish }
			elseif hasRight then
				out[i] = { kind = 2, start, first, finish }
			elseif hasLeft then
				out[i] = { kind = 2, start, second, finish }
			else
				out[i] = { kind = 1, start, finish }
			end
		end

		return out
	end

	local function coefficients(s, axis)
		if s.kind == 1 then
			return 0, 0, sub(s[2][axis], s[1][axis])
		elseif s.kind == 2 then
			local p0, p1, p2 = s[1][axis], s[2][axis], s[3][axis]
			return 0, add(sub(p0, mul(2, p1)), p2), mul(2, sub(p1, p0))
		end

		local p0, p1, p2, p3 = s[1][axis], s[2][axis], s[3][axis], s[4][axis]

		return add(sub(p3, p0), mul(3, sub(p1, p2))),
			add(sub(mul(3, p0), mul(6, p1)), mul(3, p2)),
			sub(mul(3, p1), mul(3, p0))
	end

	local function reach(s, t)
		local out = {}

		for axis = 1, 2 do
			local a, b, c = coefficients(s, axis)
			out[axis] = mul(add(mul(add(mul(a, t), b), t), c), t)
		end

		return out
	end

	local function position(s, t)
		local out = reach(s, t)
		return { add(out[1], s[1][1]), add(out[2], s[1][2]) }
	end

	local function tangentAt(s, t)
		local out = {}

		for axis = 1, 2 do
			local a, b, c = coefficients(s, axis)

			if s.kind == 3 then
				out[axis] = add(mul(add(mul(mul(3, t), a), mul(2, b)), t), c)
			else
				out[axis] = add(mul(mul(2, b), t), c)
			end
		end

		return out
	end

	local function speed(s, t)
		local out = {}

		for axis = 1, 2 do
			local a, b, c = coefficients(s, axis)

			if s.kind == 3 then
				out[axis] = add(mul(add(mul(mul(3, a), t), mul(2, b)), t), c)
			else
				out[axis] = add(mul(mul(2, b), t), c)
			end
		end

		return f32(math.sqrt(add(mul(out[1], out[1]), mul(out[2], out[2]))))
	end

	local function distance(a, b)
		local x, y = sub(b[1], a[1]), sub(b[2], a[2])
		return f32(math.sqrt(add(mul(x, x), mul(y, y))))
	end

	local function span(s, from, to, start, finish, depth)
		local middleAt = mul(add(from, to), 0.5)
		local middle = reach(s, middleAt)
		local halves = add(distance(start, middle), distance(middle, finish))
		local excess = sub(halves, distance(start, finish))

		if excess <= TOLERANCE or excess ~= excess or math.abs(excess) == math.huge or depth >= DEPTH then
			return halves
		end

		return add(span(s, from, middleAt, start, middle, depth + 1), span(s, middleAt, to, middle, finish, depth + 1))
	end

	local function lengthOf(s)
		if s.kind == 1 then
			return distance(s[1], position(s, 1))
		end

		return span(s, 0, 1, reach(s, 0), reach(s, 1), 0)
	end

	local function lengthsOf(list)
		local lengths, total = {}, 0

		for i, s in ipairs(list) do
			lengths[i] = lengthOf(s)
			total = add(total, lengths[i])
		end

		return lengths, total
	end

	local function parameterAt(s, length, whole)
		if s.kind == 1 then
			return whole > 0 and div(length, whole) or 0
		end

		local step = div(length, ARC_STEPS)

		local function rate(at)
			return div(step, speed(s, at))
		end

		local sixth = f32(1 / 6)
		local at = 0

		for _ = 1, ARC_STEPS do
			local first = rate(at)
			local second = rate(add(at, mul(first, 0.5)))
			local third = rate(add(at, mul(second, 0.5)))
			local fourth = rate(add(at, third))
			at = add(at, mul(add(add(first, mul(2, add(second, third))), fourth), sixth))
		end

		return at
	end

	local function locate(list, t)
		local count = #list
		t = t ~= t and 0 or math.clamp(t, 0, 1)
		local along = mul(t, count)
		local index = math.min(math.floor(along), count - 1)

		return list[index + 1], sub(along, index)
	end

	local function locateByLength(list, t)
		local lengths, total = lengthsOf(list)
		local left = mul(math.clamp(t, 0, 1), total)

		if left ~= left then
			return list[1], left
		end

		for index, length in ipairs(lengths) do
			if left <= length then
				return list[index], parameterAt(list[index], left, length)
			end

			left = sub(left, length)
		end

		return list[1], 0
	end

	local function bounds(s, least, most)
		local function hold(axis, value)
			least[axis] = math.min(least[axis], value)
			most[axis] = math.max(most[axis], value)
		end

		for axis = 1, 2 do
			hold(axis, s[1][axis])
			hold(axis, s[#s][axis])

			if s.kind == 2 then
				local p0, p1, p2 = s[1][axis], s[2][axis], s[3][axis]
				local t = div(sub(p0, p1), add(sub(p0, mul(2, p1)), p2))

				if t > 0 and t < 1 then
					local u = sub(1, t)
					hold(axis, add(mul(u, add(mul(u, p0), mul(mul(2, t), p1))), mul(mul(t, t), p2)))
				end
			elseif s.kind == 3 then
				local p0, p1, p2, p3 = s[1][axis], s[2][axis], s[3][axis], s[4][axis]
				local a = add(sub(p3, p0), mul(3, sub(p1, p2)))
				local b = add(sub(p0, mul(2, p1)), p2)
				local c = sub(p1, p0)
				local root = sub(mul(b, b), mul(a, c))

				if a ~= 0 and root > 0 then
					root = f32(math.sqrt(root))

					for _, t in ipairs({ div(sub(-b, root), a), div(add(-b, root), a) }) do
						if t > 0 and t < 1 then
							local u = sub(1, t)
							local inner = add(mul(u, mul(3, p2)), mul(t, p3))
							local middle = add(mul(mul(u, u), mul(3, p1)), mul(t, inner))
							hold(axis, add(mul(mul(mul(u, u), u), p0), mul(t, middle)))
						end
					end
				end
			end
		end
	end

	local P = {}

	function P.length(points, size)
		local _, total = lengthsOf(segments(points, size))
		return total
	end

	function P.bounds(points, size, thickness)
		local list = segments(points, size)

		if #list == 0 then
			local huge = 3.4028234663852886e38
			return D.rect(D.vec2(-huge, -huge), D.vec2(huge, huge))
		end

		local least, most = { list[1][1][1], list[1][1][2] }, { list[1][1][1], list[1][1][2] }

		for _, s in ipairs(list) do
			bounds(s, least, most)
		end

		local margin = thickness > 0 and div(add(thickness, 1), 2) or 0

		return D.rect(
			D.vec2(sub(least[1], margin), sub(least[2], margin)),
			D.vec2(add(most[1], margin), add(most[2], margin))
		)
	end

	local function query(name, points, size, t)
		local list = segments(points, size)

		if #list == 0 then
			error("Path2D:" .. name .. "() attempting to query with zero segments", 0)
		end

		t = f32(tonumber(t) or 0)

		if name:find("ArcLength") then
			return locateByLength(list, t)
		end

		return locate(list, t)
	end

	local function whole(n)
		if n ~= n then
			return 0
		end

		return n >= 0 and math.floor(n) or math.ceil(n)
	end

	function P.position(name, points, size, t)
		local s, at = query(name, points, size, t)
		local p = position(s, at)

		if size.X == 0 or size.Y == 0 then
			return D.udim2(0, whole(p[1]), 0, whole(p[2]))
		end

		return D.udim2(div(p[1], size.X), 0, div(p[2], size.Y), 0)
	end

	function P.tangent(name, points, size, t)
		local s, at = query(name, points, size, t)
		local d = tangentAt(s, at)

		return D.vec2(d[1], d[2])
	end

	function P.setClosed(value)
		closed = value
	end

	return P
end