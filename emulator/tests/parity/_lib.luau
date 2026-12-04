local function clean(s)
	return (
		tostring(s)
			:gsub("0x%x+", "0x")
			:gsub("Players%.[^:]-%.PlayerScripts%.%w+:%d+:", "SCRIPT:")
			:gsub("[\r\n]+", "\\n")
	)
end

local function show(v, depth)
	local t = typeof(v)

	if t == "nil" or t == "boolean" then
		return tostring(v)
	end

	if t == "number" then
		return v ~= v and "nan" or string.format("%.6g", v)
	end

	if t == "string" then
		return '"' .. clean(v) .. '"'
	end

	if t == "Instance" then
		return v.ClassName .. ":" .. v.Name
	end

	if t == "table" then
		depth = depth or 0

		if depth > 2 then
			return "{..}"
		end

		local keys = {}

		for k in pairs(v) do
			keys[#keys + 1] = k
		end

		table.sort(keys, function(a, b)
			if type(a) == "number" and type(b) == "number" then
				return a < b
			end

			return tostring(a) < tostring(b)
		end)

		local out = {}

		for i, k in ipairs(keys) do
			if i > 30 then
				out[#out + 1] = ".."
				break
			end

			out[#out + 1] = tostring(clean(k)) .. "=" .. show(v[k], depth + 1)
		end

		return "{" .. table.concat(out, ",") .. "}"
	end

	if t == "function" or t == "thread" then
		return t
	end

	return t .. "(" .. clean(v) .. ")"
end

local function case(name, f)
	local log = {}

	local function put(...)
		local r = table.pack(...)

		for i = 1, r.n do
			r[i] = show(r[i])
		end

		log[#log + 1] = table.concat(r, " ", 1, r.n)
	end

	local function try(...)
		local r = table.pack(pcall(...))

		if r[1] then
			put("ok", table.unpack(r, 2, r.n))
		else
			put("err", clean(r[2]))
		end

		return table.unpack(r, 1, r.n)
	end

	local ok, err = pcall(f, put, try)

	if not ok then
		log[#log + 1] = "CASE FAILED " .. clean(err)
	end

	print("@@T " .. (name .. " | " .. table.concat(log, " ; ")):sub(1, 900))
end