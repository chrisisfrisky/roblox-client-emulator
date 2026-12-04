local RS = game:GetService("ReflectionService")
local classes = {}

for _, info in RS:GetClasses() do
	table.insert(classes, info.Name)
end

table.sort(classes)
table.insert(classes, "DataModel")
table.insert(classes, "Mouse")
local slice = classes
classes = {}

for index = FUZZ_FROM or 1, math.min(FUZZ_TO or #slice, #slice) do
	table.insert(classes, slice[index])
end

print("classes", #slice, "running", #classes)

local function made(class)
	if class == "DataModel" then
		return game
	end

	if class == "Player" then
		return game:GetService("Players").LocalPlayer
	end

	if class == "Mouse" then
		return game:GetService("Players").LocalPlayer:GetMouse()
	end

	if class == "Workspace" then
		return workspace
	end

	if class == "Camera" then
		return workspace.CurrentCamera
	end

	if class == "Terrain" then
		return workspace.Terrain
	end

	local ok, service = pcall(game.GetService, game, class)

	if ok and service then
		return service
	end

	local fine, new = pcall(Instance.new, class)

	if fine then
		if FUZZ_DEAD then
			new:Destroy()
		else
			pcall(function()
				new.Parent = workspace
			end)
		end

		return new
	end

	return nil
end

local part = Instance.new("Part")
local values = { nil, "x", 1, true, {}, part, Vector3.new(1, 2, 3) }
local seen = {}
local calls = 0

local function report(label, message)
	message = tostring(message)

	if
		string.find(message, "attempt to ", 1, true)
		or string.find(message, "invalid key to", 1, true)
		or string.find(message, "table index is", 1, true)
		or string.find(message, "stack overflow", 1, true)
	then
		local key = label:match("^[^%(=]+") .. message

		if not seen[key] then
			seen[key] = true
			print("BAD", label, message)
		end
	end
end

for _, class in classes do
	local object = made(class)

	if object == nil then
		continue
	end

	local listed = {}

	for _, method in RS:GetMethodsOfClass(class) or {} do
		table.insert(listed, method.Name)
	end

	for _, name in listed do
		if
			name == "Destroy"
			or name == "Remove"
			or name == "ClearAllChildren"
			or name == "Kick"
			or name:find("^Wait")
			or name:find("Wait$")
			or name == "BreakJoints"
			or name == "LoadCharacter"
		then
			continue
		end

		local ok, method = pcall(function()
			return object[name]
		end)

		if not ok or type(method) ~= "function" then
			continue
		end

		for index = 0, #values do
			local a = values[index]

			for _, args in { table.pack(a), table.pack(a, a), table.pack(a, 1, "x") } do
				if index == 0 then
					args = { n = 0 }
				end

				local label = class .. ":" .. name .. "(" .. typeof(a) .. " x" .. args.n .. ")"
				calls += 1

				local thread = task.spawn(function()
					local fine, message = pcall(method, object, table.unpack(args, 1, args.n))

					if not fine then
						report(label, message)
					end
				end)

				pcall(task.cancel, thread)
			end
		end
	end

	for _, property in RS:GetPropertiesOfClass(class) or {} do
		local name = property.Name

		if name == "Parent" or name == "Name" then
			continue
		end

		for index = 1, #values do
			local fine, message = pcall(function()
				object[name] = values[index]
			end)

			if not fine then
				report(class .. "." .. name .. "=" .. typeof(values[index]), message)
			end

			local read, problem = pcall(function()
				return object[name]
			end)

			if not read then
				report(class .. "." .. name .. " (after " .. typeof(values[index]) .. ")", problem)
			end
		end
	end
end

print("fuzzed", calls)