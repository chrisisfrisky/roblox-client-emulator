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

	function U.graphemes(s, i, j)
		local clusters, previous = {}, nil

		for position, cp in utf8.codes(s) do
			if position >= (i or 1) and position <= (j or #s) then
				local finish = position + #utf8.char(cp) - 1

				if previous and extends(cp, previous) then
					clusters[#clusters].last = finish
				else
					clusters[#clusters + 1] = { first = position, last = finish }
				end

				previous = cp
			end
		end

		local at = 0

		return function()
			at += 1
			local c = clusters[at]

			if c then
				return c.first, c.last
			end

			return nil
		end
	end

	return U
end