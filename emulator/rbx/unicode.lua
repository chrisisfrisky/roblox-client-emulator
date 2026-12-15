return function(data)
	local U = {}

	local function decompose(cp, out)
		if cp >= 0xAC00 and cp <= 0xD7A3 then
			local s = cp - 0xAC00
			out[#out + 1] = 0x1100 + s // 588
			out[#out + 1] = 0x1161 + (s % 588) // 28

			if s % 28 > 0 then
				out[#out + 1] = 0x11A7 + s % 28
			end

			return
		end

		local parts = data.decomposed[cp]

		if parts then
			for _, p in ipairs(parts) do
				decompose(p, out)
			end

			return
		end

		out[#out + 1] = cp
	end

	local function singleton(cp)
		local parts = data.decomposed[cp]
		return parts ~= nil and #parts == 1
	end

	local function excluded(cp)
		local parts = data.decomposed[cp]
		return parts ~= nil and #parts == 2 and data.composed[parts[1] * 0x200000 + parts[2]] ~= cp
	end

	local function checked(s)
		local ok, at = utf8.len(s)

		if ok then
			return
		end

		local lead = string.byte(s, at)

		local size = lead >= 0xC2 and lead <= 0xDF and 2
			or lead >= 0xE0 and lead <= 0xEF and 3
			or lead >= 0xF0 and lead <= 0xF4 and 4
			or 0

		local rest = true

		for i = at + 1, #s do
			local byte = string.byte(s, i)
			rest = rest and byte >= 128 and byte <= 191
		end

		if size > #s - at + 1 and rest then
			error("End of string is invalid UTF-8", 0)
		end

		error("String contains invalid UTF-8", 0)
	end

	local function nfd(s, padded)
		local out = {}

		for _, cp in utf8.codes(s) do
			decompose(cp, out)

			if padded and singleton(cp) then
				out[#out + 1] = 0
			end
		end

		return out
	end

	local function join(a, b)
		if a >= 0x1100 and a <= 0x1112 and b >= 0x1161 and b <= 0x1175 then
			return 0xAC00 + (a - 0x1100) * 588 + (b - 0x1161) * 28
		end

		if a >= 0xAC00 and a <= 0xD7A3 and b >= 0x11A7 and b <= 0x11C2 then
			return a + b - 0x11A7
		end

		return data.composed[a * 0x200000 + b]
	end

	local function encode(list)
		local out = {}

		for i = 1, #list, 200 do
			out[#out + 1] = utf8.char(table.unpack(list, i, math.min(i + 199, #list)))
		end

		return table.concat(out)
	end

	function U.nfd(s)
		checked(s)
		return encode(nfd(s, true))
	end

	function U.nfc(s)
		checked(s)
		local list = {}

		for _, cp in utf8.codes(s) do
			if singleton(cp) or excluded(cp) then
				list[#list + 1] = cp
			else
				decompose(cp, list)
			end
		end

		local out, starter, last = {}, nil, 0

		for _, cp in ipairs(list) do
			local class = data.classes[cp] or 0
			local combined = starter and join(out[starter], cp)

			if combined and starter == #out then
				out[starter] = combined
			else
				out[#out + 1] = cp

				if class == 0 then
					starter = #out
				end

				last = class
			end
		end

		return encode(out)
	end

	local function extends(cp, previous)
		if
			data.classes[cp]
			or (cp >= 0x300 and cp <= 0x36F)
			or (cp >= 0xFE00 and cp <= 0xFE0F)
			or cp == 0x200D
			or (cp >= 0x1F3FB and cp <= 0x1F3FF)
		then
			return true
		end

		if previous == 0x200D then
			return true
		end

		if cp >= 0x1161 and cp <= 0x11A7 then
			return (previous >= 0x1100 and previous <= 0x115F)
				or (previous >= 0x1160 and previous <= 0x11A7)
				or (previous >= 0xAC00 and previous <= 0xD7A3 and (previous - 0xAC00) % 28 == 0)
		end

		if cp >= 0x11A8 and cp <= 0x11FF then
			return (previous >= 0x1160 and previous <= 0x11FF) or (previous >= 0xAC00 and previous <= 0xD7A3)
		end

		return previous == 13 and cp == 10
	end

	local function codepoint(s, at)
		local lead = string.byte(s, at)

		if lead < 0x80 then
			return lead, at
		end

		local size = lead >= 0xF0 and 4 or lead >= 0xE0 and 3 or lead >= 0xC0 and 2 or 1
		local ok, cp = pcall(utf8.codepoint, string.sub(s, at, at + size - 1))

		if size == 1 or not ok then
			return -1, at
		end

		return cp, at + size - 1
	end

	local function boundary(s, at)
		while at > 1 and bit32.band(string.byte(s, at), 0xC0) == 0x80 do
			at -= 1
		end

		return at
	end

	local function regional(cp)
		return cp >= 0x1F1E6 and cp <= 0x1F1FF
	end

	local function oddFlags(s, at)
		local count = 0

		while at > 1 do
			at = boundary(s, at - 1)

			if not regional((codepoint(s, at))) then
				break
			end

			count += 1
		end

		return count % 2 == 1
	end

	local function joins(s, at, cp, previous)
		return extends(cp, previous) or (regional(cp) and regional(previous) and oddFlags(s, at))
	end

	function U.graphemes(s, i, j)
		local n = #s

		local function resolve(v)
			v = math.floor(v)

			if v < 0 then
				v = n + v + 1

				if v <= 0 then
					return nil
				end
			end

			return math.max(v, 1)
		end

		local first, limit = resolve(i or 1), resolve(j or n)
		local clusters = {}

		if first and limit and first <= n and first <= math.min(limit, n) then
			limit = math.min(limit, n)

			local start = boundary(s, first)

			while start > 1 do
				local before = boundary(s, start - 1)
				local cp, previous = codepoint(s, start), codepoint(s, before)

				if (previous == 13 and cp == 10) or not joins(s, start, cp, previous) then
					break
				end

				start = before
			end

			local at, previous = start, nil

			while at <= n do
				local cp, finish = codepoint(s, at)

				if previous and joins(s, at, cp, previous) then
					clusters[#clusters].last = finish
				elseif at > limit then
					break
				else
					clusters[#clusters + 1] = { first = at, last = finish }
				end

				previous = cp
				at = finish + 1
			end
		end

		local index = 0

		return function()
			index += 1
			local c = clusters[index]

			if c then
				return c.first, c.last
			end

			return
		end
	end

	return U
end