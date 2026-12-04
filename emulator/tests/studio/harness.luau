local OUT, PENDING = {}, 0

local function show(v, depth)
	local t = typeof(v)

	if t == "number" then
		return string.format("%.6g", v)
	elseif t == "string" then
		return string.format("%q", v)
	elseif t == "Vector3" or t == "Vector2" or t == "CFrame" or t == "Color3" or t == "UDim2" or t == "Rect" then
		local parts = string.split(tostring(v), ",")

		for i, p in parts do
			local n = tonumber((p:gsub("[{}%s]", "")))
			parts[i] = n and string.format("%.4g", math.abs(n) < 1e-5 and 0 or n) or p
		end

		return t .. "(" .. table.concat(parts, ",") .. ")"
	elseif t == "table" then
		local keys = {}

		for k in v do
			table.insert(keys, k)
		end

		table.sort(keys, function(a, b)
			return tostring(a) < tostring(b)
		end)

		local out = {}

		for _, k in keys do
			table.insert(out, tostring(k) .. "=" .. ((depth or 0) < 2 and show(v[k], (depth or 0) + 1) or "..."))
		end

		return "{" .. table.concat(out, ", ") .. "}"
	elseif t == "Instance" then
		return "Instance(" .. v.ClassName .. " " .. v.Name .. ")"
	elseif t == "function" or t == "thread" then
		return t
	end

	return t .. "(" .. tostring(v) .. ")"
end

local function record(label, ok, ...)
	local out = {}

	for i = 1, select("#", ...) do
		local v = select(i, ...)

		if ok then
			out[i] = show(v)
		else
			out[i] = tostring(v):gsub("^[%w_%.]+:%d+: ", "")
		end
	end

	local line = label .. " => " .. (ok and "" or "E ") .. table.concat(out, " | ")
	table.insert(OUT, (line:gsub("[\r\n]+", " ")))
end

local function P(label, f)
	local done = false

	local co = task.spawn(function()
		record(label, pcall(f))
		done = true
	end)

	local deadline = os.clock() + 6

	while not done and os.clock() < deadline do
		task.wait()
	end

	if not done then
		table.insert(OUT, label .. " => yields forever")
		task.cancel(co)
	end
end

local function finish()
	local event = game:GetService("ReplicatedStorage"):FindFirstChild("EmuResult")

	for _, line in OUT do
		print(line)
	end

	if event then
		event:FireServer(table.concat(OUT, "\n"))
	end

	local value = Instance.new("StringValue")
	value.Name = "EmuOut"
	value.Value = table.concat(OUT, "\n")
	value.Parent = script
end