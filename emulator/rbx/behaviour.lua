return function(D, I, api, R)
	local c, v3, f32, data = D.c, D.v3, D.f32, D.data
	local nodes, methods, emit, send = I.nodes, I.methods, R.emit, R.send
	local raw, store, derive = I.raw, I.store, I.derive

	local function plain(message)
		error(message, 0)
	end

	local function item(enum, name)
		return D.enum(enum, name)
	end

	local function frameOf(self)
		return raw(self, "CFrame") or D.CFrame.new()
	end

	local function degrees(x, y, z)
		local function read(a)
			local d = math.deg(a) * 1000
			return f32((d >= 0 and math.floor(d + 0.5) or -math.floor(-d + 0.5)) / 1000) + 0
		end

		return v3(read(x), read(y), read(z))
	end

	local function setFrame(self, value, alone)
		value = D.storedCFrame(value, D.f32(1e-5))
		local position, right, up = value.Position, value.RightVector, value.UpVector

		for _, component in ipairs({ position.X, position.Y, position.Z, right.X, right.Y, right.Z, up.X, up.Y, up.Z }) do
			if component ~= component or component == math.huge or component == -math.huge then
				value = D.CFrame.new(0, -1000000, 0)
				break
			end
		end

		if frameOf(self) == value then
			return
		end

		local before = frameOf(self)
		nodes[self].props.CFrame = value
		I.changed(self, "CFrame", value)

		if alone and I.rewriteJoints then
			I.rewriteJoints(self)
		elseif I.carry then
			I.carry(self, before, value)
		end

		for _, other in ipairs({ "Position", "AssemblyCenterOfMass", "Orientation", "Rotation" }) do
			I.changed(self, other)
		end

		for _, hook in ipairs(I.onPartMoved) do
			hook(self)
		end
	end

	I.setFrame = setFrame

	derive("BaseScript", "Enabled", function(self)
		return not raw(self, "Disabled")
	end, function(self, _, value)
		I.store(self, "Disabled", not value)
		I.store(self, "Enabled", value)
	end)

	derive("BaseScript", "Disabled", nil, function(self, _, value)
		I.store(self, "Disabled", value)
		I.store(self, "Enabled", not value)
	end)

	derive("Terrain", "Locked", function()
		return true
	end)

	derive("Terrain", "ExtentsSize", function(self)
		return raw(self, "Size")
	end)

	derive("BasePart", "CFrame", frameOf, function(self, _, value)
		setFrame(self, value)
	end)

	derive("RayValue", "Value", function(self)
		return raw(self, "Value") or D.Ray.new(v3(0, 0, 0), v3(0, 0, 0))
	end)

	for _, name in ipairs({ "C0", "C1" }) do
		derive("JointInstance", name, nil, function(self, _, value)
			I.store(self, name, D.storedCFrame(value, D.f32(5e-7)))
		end)
	end

	derive("BasePart", "Position", function(self)
		return frameOf(self).Position
	end, function(self, _, value)
		local cf = frameOf(self)
		setFrame(self, cf.Rotation + value, true)
	end)

	derive("BasePart", "Orientation", function(self)
		local x, y, z = frameOf(self):ToOrientation()
		return degrees(x, y, z)
	end, function(self, _, value)
		setFrame(
			self,
			D.CFrame.fromOrientation(math.rad(value.X), math.rad(value.Y), math.rad(value.Z)) + frameOf(self).Position,
			true
		)
	end)

	derive("BasePart", "Rotation", function(self)
		local x, y, z = frameOf(self):ToEulerAnglesXYZ()
		return degrees(x, y, z)
	end, function(self, _, value)
		setFrame(
			self,
			D.CFrame.fromEulerAnglesXYZ(math.rad(value.X), math.rad(value.Y), math.rad(value.Z))
				+ frameOf(self).Position
		)
	end)

	local function color(self)
		return raw(self, "Color") or D.color(163 / 255, 162 / 255, 165 / 255)
	end

	derive("BasePart", "BrickColor", function(self)
		local found = color(self)
		return D.shownBrick(found.R, found.G, found.B)
	end, function(self, _, value)
		if color(self) == value.Color then
			return
		end

		nodes[self].props.Color = value.Color
		I.changed(self, "BrickColor", value)
		I.changed(self, "Color", value.Color)
	end)

	derive("TrussPart", "Size", function(self)
		return raw(self, "Size") or v3(2, 2, 2)
	end, function(self, _, value)
		local axes = { value.X, value.Y, value.Z }
		local off, largest = 0, 1

		for i = 1, 3 do
			off += axes[i] ~= 2 and 1 or 0

			if axes[i] > axes[largest] then
				largest = i
			end
		end

		if off > 1 then
			for i = 1, 3 do
				axes[i] = i == largest and math.max(axes[i], 2) or 2
			end
		end

		for i = 1, 3 do
			axes[i] = f32(math.clamp(axes[i], 0.001, 512))
		end

		local size = v3(axes[1], axes[2], axes[3])

		if raw(self, "Size") ~= size then
			store(self, "Size", size)
			I.changed(self, "AssemblyMass")
			I.changed(self, "Mass")
		end
	end)

	table.insert(I.onCreate, function(instance)
		if nodes[instance].ClassName == "TrussPart" then
			nodes[instance].props.Size = v3(2, 2, 2)
		end
	end)

	derive("BasePart", "Size", function(self)
		return raw(self, "Size")
	end, function(self, _, value)
		local function clamp(n)
			return f32(math.clamp(n, 0.001, 2048))
		end

		local size = v3(clamp(value.X), clamp(value.Y), clamp(value.Z))

		if raw(self, "Size") == size then
			return
		end

		store(self, "Size", size)
		I.changed(self, "AssemblyMass")
		I.changed(self, "Mass")
	end)

	derive("Path2D", "Thickness", function(self)
		return raw(self, "Thickness")
	end, function(self, _, value)
		store(self, "Thickness", f32(math.clamp(value, 0, 100)))
	end)

	derive("Path2D", "ZIndex", function(self)
		return raw(self, "ZIndex")
	end, function(self, _, value)
		store(self, "ZIndex", value >= 0 and math.floor(value) or math.ceil(value))
	end)

	local function companions(name, before, after)
		derive("BasePart", name, function(self)
			return raw(self, name)
		end, function(self, _, value)
			if raw(self, name) == value then
				return
			end

			if I.physicsChanged and (name == "Anchored" or name == "Massless") then
				I.physicsChanged()
			end

			nodes[self].props[name] = value == nil and nodes[self] or value

			for _, other in ipairs(before) do
				I.changed(self, other)
			end

			I.changed(self, name, value)

			for _, other in ipairs(after) do
				I.changed(self, other)
			end
		end)
	end

	local function byte(x)
		local v = f32(x * 255)

		if not (v > -math.huge and v < math.huge) then
			return 0
		end

		return (v < 0 and math.ceil(v) or math.floor(v)) % 256 / 255
	end

	derive("BasePart", "Color", function(self)
		return color(self)
	end, function(self, _, value)
		value = D.color(byte(value.R), byte(value.G), byte(value.B))

		if color(self) == value then
			return
		end

		nodes[self].props.Color = value
		I.changed(self, "BrickColor")
		I.changed(self, "Color", value)
	end)

	companions("Material", {}, { "CurrentPhysicalProperties" })
	companions("CustomPhysicalProperties", { "CurrentPhysicalProperties" }, { "AssemblyMass", "AssemblyCenterOfMass" })
	companions("Massless", {}, { "AssemblyMass" })
	companions("Anchored", {}, { "AssemblyMass", "AssemblyCenterOfMass" })

	local function densityOf(self)
		local custom = nodes[self].props.CustomPhysicalProperties
		local material = raw(self, "Material")

		return typeof(custom) == "PhysicalProperties" and custom.Density
			or D.materialProperties(material and material.Name or "Plastic").Density
	end

	local function shapedBody(self)
		local class = nodes[self].ClassName
		local shape = raw(self, "Shape")

		local kind = class == "WedgePart" and "Wedge"
			or class == "CornerWedgePart" and "CornerWedge"
			or shape and shape.Name

		if kind ~= "Wedge" and kind ~= "CornerWedge" then
			return nil
		end

		local size = raw(self, "Size")
		local x, y, z = math.max(size.X, 0.05) / 2, math.max(size.Y, 0.05) / 2, math.max(size.Z, 0.05) / 2
		local vertices, faces, partVolume

		if kind == "Wedge" then
			vertices = { { -x, -y, -z }, { x, -y, -z }, { x, -y, z }, { -x, -y, z }, { -x, y, z }, { x, y, z } }
			faces = { { 2, 6, 3 }, { 1, 4, 5 }, { 1, 2, 3, 4 }, { 4, 3, 6, 5 }, { 1, 5, 6, 2 } }
			partVolume = 4 * x * y * z
		else
			vertices = { { -x, -y, -z }, { x, -y, -z }, { x, -y, z }, { -x, -y, z }, { x, y, -z } }
			faces = { { 2, 5, 3 }, { 1, 2, 3, 4 }, { 1, 5, 2 }, { 1, 4, 5 }, { 4, 3, 5 } }
			partVolume = 8 * x * y * z / 3
		end

		local volume, first, second = 0, { 0, 0, 0 }, { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }

		for _, face in ipairs(faces) do
			for k = 2, #face - 1 do
				local a, b, c = vertices[face[1]], vertices[face[k]], vertices[face[k + 1]]

				local v = (
					a[1] * (b[2] * c[3] - b[3] * c[2])
					+ a[2] * (b[3] * c[1] - b[1] * c[3])
					+ a[3] * (b[1] * c[2] - b[2] * c[1])
				) / 6

				volume += v
				local s = { a[1] + b[1] + c[1], a[2] + b[2] + c[2], a[3] + b[3] + c[3] }

				for i = 1, 3 do
					first[i] += s[i] * v / 4

					for j = 1, 3 do
						second[i][j] += v / 20 * (a[i] * a[j] + b[i] * b[j] + c[i] * c[j] + s[i] * s[j])
					end
				end
			end
		end

		local centre = { first[1] / volume, first[2] / volume, first[3] / volume }
		local central = second

		for i = 1, 3 do
			for j = 1, 3 do
				central[i][j] -= volume * centre[i] * centre[j]
			end
		end

		local trace = central[1][1] + central[2][2] + central[3][3]
		local inertia = { {}, {}, {} }

		for i = 1, 3 do
			for j = 1, 3 do
				inertia[i][j] = i == j and trace - central[i][j] or -central[i][j]
			end
		end

		local mass = f32(f32(partVolume) * f32(densityOf(self)))
		local scale = volume > 0 and mass / volume or 0

		for i = 1, 3 do
			for j = 1, 3 do
				inertia[i][j] = f32(inertia[i][j] * scale)
			end
		end

		return { mass = mass, centre = v3(centre[1], centre[2], centre[3]), inertia = inertia }
	end

	I.massProperties = shapedBody

	local function mass(self)
		local shaped = shapedBody(self)

		if shaped then
			return shaped.mass
		end

		local size = raw(self, "Size")
		local x, y, z = math.max(size.X, 0.05), math.max(size.Y, 0.05), math.max(size.Z, 0.05)
		local volume = x * y * z
		local shape = raw(self, "Shape")

		if shape and shape.Name == "Ball" then
			local r = math.min(x, y, z) / 2
			volume = 4 / 3 * math.pi * r ^ 3
		elseif shape and shape.Name == "Cylinder" then
			local r = math.min(y, z) / 2
			volume = math.pi * r * r * x
		end

		return f32(f32(volume) * f32(densityOf(self)))
	end

	derive("BasePart", "Mass", function(self)
		if raw(self, "Massless") then
			local root = self.AssemblyRootPart

			if root and root ~= self then
				return 0
			end
		end

		return mass(self)
	end)

	I.massOf = mass

	derive("BasePart", "CurrentPhysicalProperties", function(self)
		local custom = nodes[self].props.CustomPhysicalProperties

		if typeof(custom) == "PhysicalProperties" then
			return custom
		end

		local material = raw(self, "Material")
		return D.materialProperties(material and material.Name or "Plastic")
	end)

	local function held(parent)
		if parent and nodes[parent].info.isa.Model then
			for _, child in ipairs(nodes[parent].children) do
				if nodes[child].info.isa.Humanoid then
					return true
				end
			end
		end

		return false
	end

	function I.toolMoved(tool, old, parent)
		if nodes[tool].equipped and nodes[tool].equipped ~= parent then
			nodes[tool].equipped = nil
			I.raise(tool, "Unequipped")
		end

		if held(parent) then
			nodes[tool].equipped = parent
			I.raise(tool, "Equipped", methods.GetMouse(I.localPlayer))
		end
	end

	local function backpackOf(humanoid)
		local character = nodes[humanoid].Parent
		local players = I.service("Players")
		local player = players.LocalPlayer

		if player and player.Character == character then
			return player:FindFirstChildOfClass("Backpack")
		end

		return nil
	end

	function methods.UnequipTools(self)
		local character = nodes[self].Parent
		local backpack = backpackOf(self)

		if not character or not backpack then
			return
		end

		for _, child in ipairs(table.clone(nodes[character].children)) do
			if nodes[child].ClassName == "Tool" then
				emit("Unequip " .. I.fullName(child))
				child.Parent = backpack
			end
		end
	end

	function methods.EquipTool(self, tool)
		local character = nodes[self].Parent

		if not character or not nodes[tool] or nodes[tool].Parent == character then
			return
		end

		methods.UnequipTools(self)
		emit("EquipTool " .. I.fullName(tool))
		tool.Parent = character
	end

	function methods.GetInsetArea()
		return D.rect(D.vec2(0, 0), D.vec2(1920, 1080))
	end

	function methods.CountCells()
		return 0
	end

	derive("Part", "ResizeableFaces", function()
		return D.Faces.new(
			D.Enum.NormalId.Right,
			D.Enum.NormalId.Top,
			D.Enum.NormalId.Back,
			D.Enum.NormalId.Left,
			D.Enum.NormalId.Bottom,
			D.Enum.NormalId.Front
		)
	end)
	do
		local settings = {}

		local function copied(value, seen)
			if type(value) ~= "table" then
				if type(value) == "thread" then
					return nil
				end

				return value
			end

			if seen[value] then
				plain("tables cannot be cyclic")
			end

			seen[value] = true
			local out = {}

			if #value > 0 then
				for i = 1, #value do
					out[i] = copied(value[i], seen)
				end
			else
				for k, v in pairs(value) do
					out[k] = copied(v, seen)
				end
			end

			seen[value] = nil
			return out
		end

		local function named(name)
			return type(name) == "string" and name or I.arguments.asText(name)
		end

		function methods.SetTeleportSetting(_, ...)
			local name, value = ...
			local n = select("#", ...)

			if n < 2 or value == nil then
				plain("Argument 2 missing or nil")
			end

			if name == nil then
				plain("Argument 1 missing or nil")
			end

			settings[named(name)] = copied(value, {})
		end

		function methods.GetTeleportSetting(_, name)
			if name == nil then
				plain("Argument 1 missing or nil")
			end

			return copied(settings[named(name)], {})
		end
	end
	do
		function methods.Chat(_, subject, message, color)
			if subject == nil and message == nil then
				plain("Argument 2 missing or nil")
			end

			if message == nil then
				plain("Argument 2 missing or nil")
			end

			if subject == nil then
				plain("partOrCharacter must be non-nil")
			end

			local ancestor = subject

			while ancestor and ancestor ~= I.service("Workspace") do
				ancestor = nodes[ancestor].Parent
			end

			if not ancestor then
				plain("partOrCharacter must be in the Workspace")
			end

			if message == "" then
				plain("message must be non-empty")
			end

			emit("Chat " .. I.fullName(subject) .. " " .. tostring(message))
		end
	end

	function methods.PromptSubscriptionPurchase(_, player, subscription)
		if typeof(player) ~= "Instance" or nodes[player].ClassName ~= "Player" then
			plain("First argument to PromptSubscriptionPurchase must be a player")
		end

		if not tostring(subscription):match("^EXP%-%d+$") then
			plain("Invalid SubscriptionId")
		end

		emit("refused PromptSubscriptionPurchase " .. tostring(subscription))
	end

	methods.equipTool = methods.EquipTool
	api.classes.Humanoid.methods.equipTool = api.classes.Humanoid.methods.EquipTool
	api.signatures.Humanoid.equipTool = api.signatures.Humanoid.EquipTool

	local function wielded(self)
		local player = I.service("Players").LocalPlayer

		return nodes[self].ClassName == "Tool"
			and player
			and player.Character ~= nil
			and nodes[self].Parent == player.Character
	end

	function methods.Activate(self)
		if nodes[self].ClassName == "Tool" then
			emit("Activate " .. I.fullName(self))

			if wielded(self) and raw(self, "Enabled") ~= false then
				I.raise(self, "Activated")
			end
		end
	end

	function methods.Deactivate(self)
		if wielded(self) then
			I.raise(self, "Deactivated")
		end
	end

	local function waypoints(start, goal, spacing, out)
		local offset = goal - start
		local count = math.max(1, math.ceil(offset.Magnitude / spacing))

		for i = #out == 0 and 0 or 1, count do
			out[#out + 1] = D.PathWaypoint.new(start + offset * (i / count), item("PathWaypointAction", "Walk"))
		end

		return out
	end

	local function newPath(agent)
		local path = I.create("Path", "Instance")
		I.set(path, { Status = item("PathStatus", "NoPath") })
		nodes[path].agent = type(agent) == "table" and agent or {}

		return path
	end

	local function compute(path, start, goal)
		emit("ComputeAsync " .. R.show(start) .. " -> " .. R.show(goal))
		local agent = nodes[path].agent or {}
		local spacing = tonumber(agent.WaypointSpacing) or 4
		spacing = spacing > 0 and spacing or 4
		local corners

		if I.route then
			corners = I.route(
				start,
				goal,
				tonumber(agent.AgentRadius) or 2,
				tonumber(agent.AgentHeight) or 5,
				agent.AgentCanJump ~= false
			)
		end

		if corners == false then
			nodes[path].route = {}
			store(path, "Status", item("PathStatus", "NoPath"))

			return
		end

		local out = {}

		if corners then
			local from = start

			for i, corner in ipairs(corners) do
				local to = i == #corners and goal or v3(corner[1], start.Y, corner[2])
				waypoints(from, to, spacing, out)

				if corner[3] then
					out[#out] = D.PathWaypoint.new(to, item("PathWaypointAction", "Jump"))
				end

				from = to
			end
		else
			waypoints(start, goal, spacing, out)
		end

		nodes[path].route = out
		store(path, "Status", item("PathStatus", "Success"))
	end

	local function toFloat(value)
		if
			type(value) == "number"
			or type(value) == "boolean"
			or (
				type(value) == "string"
				and (
					string.match(value, "^%s*[%+%-]?%.?%d")
					or string.match(value:lower(), "^%s*[%+%-]?nan")
					or string.match(value:lower(), "^%s*[%+%-]?inf")
				)
			)
		then
			return
		end

		plain("Unable to cast " .. I.arguments.castName(value) .. " to float")
	end

	local function toBool(value)
		if
			type(value) == "boolean"
			or type(value) == "number"
			or (type(value) == "string" and (value:lower() == "true" or value:lower() == "false"))
		then
			return
		end

		plain("Unable to cast " .. I.arguments.castName(value) .. " to bool")
	end

	local function toDictionary(value)
		if type(value) ~= "table" or rawlen(value) ~= 0 then
			plain(
				"Unable to cast "
					.. (type(value) == "table" and "Array" or I.arguments.castName(value))
					.. " to Dictionary"
			)
		end

		return value
	end

	local function copyable(value, seen, depth)
		if type(value) ~= "table" then
			return
		end

		if seen[value] then
			plain("tables cannot be cyclic")
		end

		if depth > 150 then
			plain("Max lua stack size reached")
		end

		seen[value] = true

		for key, inner in pairs(value) do
			if type(key) == "boolean" or type(key) == "thread" then
				plain("Invalid table key type used")
			end

			copyable(inner, seen, depth + 1)
		end

		seen[value] = nil
	end

	function methods.CreatePath(_, agent)
		if agent ~= nil then
			toDictionary(agent)
			copyable(agent, {}, 0)

			for _, name in ipairs({ "AgentCanJump", "AgentCanClimb" }) do
				if rawget(agent, name) ~= nil then
					toBool(rawget(agent, name))
				end
			end

			local settings = rawget(agent, "PathSettings")

			if settings ~= nil then
				local partial = rawget(toDictionary(settings), "SupportPartialPath")

				if partial ~= nil then
					toBool(partial)
				end
			end

			for _, name in ipairs({ "AgentRadius", "AgentHeight" }) do
				if rawget(agent, name) ~= nil then
					toFloat(rawget(agent, name))
				end
			end

			local costs = rawget(agent, "Costs")

			if costs ~= nil then
				local wrong

				for key, price in pairs(toDictionary(costs)) do
					if
						type(price) ~= "number"
						and type(price) ~= "boolean"
						and (not wrong or tostring(key) < wrong)
					then
						local kind = typeof(key)

						if kind == "number" then
							wrong = string.format("%d", key)
						elseif kind == "Vector3" then
							wrong = "<Vector3> (" .. tostring(key) .. ")"
						elseif kind == "EnumItem" then
							wrong = "<token> (" .. tostring(key) .. ")"
						elseif kind == "Instance" then
							wrong = "<Instance> (" .. key:GetFullName() .. ")"
						else
							wrong = tostring(key)
						end
					end
				end

				if wrong then
					plain("The cost for " .. wrong .. " should be a number.")
				end
			end

			if rawget(agent, "WaypointSpacing") ~= nil then
				toFloat(rawget(agent, "WaypointSpacing"))
			end
		end

		return newPath(agent)
	end

	local function point(value, at)
		if value == nil then
			plain("Argument " .. at .. " missing or nil")
		end

		if typeof(value) == "Vector3" then
			return value
		end

		if type(value) == "string" then
			local parts = string.split((value:gsub(";", ",")), ",")

			if #parts >= 3 then
				local function leading(text)
					local trimmed = string.match(text, "^%s*(.-)%s*$")
					return tonumber(trimmed) or tonumber(string.match(trimmed, "^[%+%-]?%d*%.?%d*")) or 0
				end

				return v3(leading(parts[1]), leading(parts[2]), leading(parts[3]))
			end
		end

		plain("Unable to cast " .. I.arguments.castName(value) .. " to Vector3")
	end

	local function request(start, finish)
		finish = point(finish, 2)
		start = point(start, 1)
		local d = finish - start

		if d.X * d.X + d.Y * d.Y + d.Z * d.Z > 9000000 then
			plain("PathfindingService: path request is too long.")
		end

		if not coroutine.isyieldable() then
			plain("thread is not yieldable")
		end

		local thread = coroutine.running()
		local now = R.clock()
		local due = (math.floor(now / 0.1 + 1e-6) + 1) * 0.1

		R.after(due - now, function()
			R.resume(thread)
		end)

		coroutine.yield()
		return start, finish
	end

	local function answer(path, start, finish)
		if R.headless then
			emit("ComputeAsync " .. R.show(start) .. " -> " .. R.show(finish))
			nodes[path].route = {}
			store(path, "Status", item("PathStatus", "NoPath"))
		else
			compute(path, start, finish)
		end
	end

	function methods.ComputeAsync(self, start, finish)
		start, finish = request(start, finish)
		answer(self, start, finish)
	end

	function methods.FindPathAsync(_, start, finish)
		start, finish = request(start, finish)
		local path = newPath()
		answer(path, start, finish)

		return path
	end

	local function ranged(_, start, finish, distance)
		if distance == nil then
			plain("Argument 3 missing or nil")
		end

		toFloat(distance)
		return methods.FindPathAsync(nil, start, finish)
	end

	methods.ComputeRawPathAsync = ranged
	methods.ComputeSmoothPathAsync = ranged

	function methods.CheckOcclusionAsync(_, index)
		if index == nil then
			plain("Argument 1 missing or nil")
		end

		if
			type(index) == "string"
				and (not string.match(index, "^%s*%-?%d+%s*$") or math.abs(tonumber(index)) >= 2 ^ 31)
			or typeof(index) ~= "string" and type(index) ~= "number" and type(index) ~= "boolean"
		then
			plain("Unable to cast " .. I.arguments.castName(index) .. " to int")
		end

		return -1
	end

	function methods.GetWaypoints(self)
		return table.clone(nodes[self].route or {})
	end

	function methods.GetPointCoordinates(self)
		local out = {}

		for i, point in ipairs(nodes[self].route or {}) do
			out[i] = point.Position
		end

		return out
	end

	local function asked(name, answer)
		methods[name] = function(_, ...)
			local shown = {}

			for i = 1, select("#", ...) do
				shown[i] = R.show((select(i, ...)))
			end

			emit(name .. " " .. table.concat(shown, ", "))

			if name:sub(-5) == "Async" and not coroutine.isyieldable() then
				error("thread is not yieldable", 0)
			end

			return answer(...)
		end
	end

	local function no()
		return false
	end

	local function nothing() end
	asked("UserOwnsGamePassAsync", no)
	asked("PlayerOwnsAsset", no)
	asked("PlayerOwnsAssetAsync", no)
	asked("UserHasBadgeAsync", no)

	asked("GetProductInfo", function(id)
		return {
			Name = "",
			Description = "",
			PriceInRobux = 0,
			AssetId = id,
			TargetId = id,
			ProductId = 0,
			IsForSale = false,
			AssetTypeId = 0,
			ContentRatingTypeId = 0,
			Created = "",
			Updated = "",
			IconImageAssetId = 0,
			IsLimited = false,
			IsLimitedUnique = false,
			IsNew = false,
			IsPublicDomain = false,
			MinimumMembershipLevel = 0,
			ProductType = "User Product",
			Sales = 0,
			PriceDiscountDetails = {},
			Creator = { Id = 1, Name = "Roblox", CreatorType = "User", CreatorTargetId = 1 },
		}
	end)

	methods.GetProductInfoAsync = methods.GetProductInfo

	for _, name in ipairs({
		"PromptPurchase",
		"PromptProductPurchase",
		"PromptGamePassPurchase",
		"PromptPremiumPurchase",
		"PromptBundlePurchase",
	}) do
		asked(name, nothing)
	end

	asked("GetUserThumbnailAsync", function(id, _, size)
		local w, h = tostring(size):match("(%d+)x(%d+)$")

		if id == -2 ^ 63 then
			id = "-9223372036854775808"
		end

		return "rbxthumb://type=AvatarHeadShot&id=" .. tostring(id) .. "&w=" .. (w or "420") .. "&h=" .. (h or "420"),
			true,
			false
	end)

	asked("GetNameFromUserIdAsync", function(id)
		local player = I.service("Players").LocalPlayer
		return player and player.UserId == id and player.Name or id == 1 and "Roblox" or "User" .. tostring(id)
	end)

	asked("GetUserIdFromNameAsync", function(name)
		local player = I.service("Players").LocalPlayer
		return player and player.Name == name and player.UserId or 1
	end)

	asked("GetPolicyInfoForPlayerAsync", function()
		return {
			AreAdsAllowed = false,
			IsContentSharingAllowed = false,
			IsEligibleToPurchaseSubscription = false,
			IsEndlessContentAutoplayAllowed = true,
			IsEndlessContentLoadAllowed = true,
			IsPhotoToAvatarAllowed = false,
			IsThirdPartyAccountLinkingAllowed = false,
			ArePaidRandomItemsRestricted = false,
			AllowedExternalLinkReferences = {},
			IsEligibleToPurchaseCommerceProduct = false,
			IsPaidItemTradingAllowed = true,
			IsSubjectToChinaPolicies = false,
		}
	end)

	asked("GetGroupInfoAsync", function(id)
		return { Name = "", Id = id, Description = "", Owner = { Name = "Roblox", Id = 1 }, Roles = {} }
	end)

	asked("GetGroupsAsync", function()
		return {}
	end)

	asked("IsVibrationSupported", no)
	asked("IsMotorSupported", no)
	asked("CanSendGameInviteAsync", no)

	asked("CanPromptOptInAsync", function()
		return true
	end)

	for _, name in ipairs({
		"LogCustomEvent",
		"LogEconomyEvent",
		"LogProgressionEvent",
		"LogFunnelStepEvent",
		"LogOnboardingFunnelStepEvent",
	}) do
		asked(name, nothing)
	end
	do
		local function nameOf(id)
			local player = I.service("Players").LocalPlayer
			return player and player.UserId == id and player.Name or id == 1 and "Roblox" or "User" .. tostring(id)
		end

		local function emptyPages(class)
			return function()
				local pages = I.create(class)
				store(pages, "IsFinished", true)
				pages.Name = "Instance"

				return pages
			end
		end

		asked("GetFriendsAsync", emptyPages("FriendPages"))
		asked("GetDeveloperProductsAsync", emptyPages("StandardPages"))

		function methods.GetCurrentPage()
			return {}
		end

		function methods.AdvanceToNextPageAsync()
			plain("No pages to advance to")
		end

		asked("GetUserInfosByUserIdsAsync", function(ids)
			local out = {}

			for i, id in ipairs(ids) do
				out[i] = { Id = id, Username = nameOf(id), DisplayName = nameOf(id), HasVerifiedBadge = id == 1 }
			end

			return out
		end)

		for _, name in ipairs({
			"GetHumanoidDescriptionFromUserId",
			"GetHumanoidDescriptionFromUserIdAsync",
			"GetHumanoidDescriptionFromOutfitId",
			"GetHumanoidDescriptionFromOutfitIdAsync",
		}) do
			asked(name, function()
				return I.create("HumanoidDescription")
			end)
		end

		for _, name in ipairs({
			"CreateHumanoidModelFromDescription",
			"CreateHumanoidModelFromDescriptionAsync",
			"CreateHumanoidModelFromUserId",
			"CreateHumanoidModelFromUserIdAsync",
		}) do
			asked(name, function(first, second)
				local rig = name:match("UserId") and "R15" or (typeof(second) == "EnumItem" and second.Name or "R15")
				local model = I.buildCharacter(I.localPlayer, rig)
				model.Name = "Model"

				return model
			end)
		end

		asked("GetBadgeInfoAsync", function()
			return { Name = "", Description = "", IconImageId = 0, IsEnabled = true }
		end)

		for _, name in ipairs({
			"RemoveDefaultLoadingScreen",
			"SetGameplayPausedNotificationEnabled",
			"CloseInspectMenu",
			"InspectPlayerFromUserId",
			"InspectPlayerFromHumanoidDescription",
			"SetMotor",
			"EnableGamepadCursor",
			"DisableGamepadCursor",
			"SetTeleportGui",
			"CaptureScreenshot",
		}) do
			asked(name, nothing)
		end

		local emotesOpen = false

		function methods.SetEmotesMenuOpen(_, open)
			emit("SetEmotesMenuOpen " .. tostring(open))
			emotesOpen = open == true
		end

		function methods.GetEmotesMenuOpen()
			return emotesOpen
		end

		function methods.GetPanSpeed()
			return 0
		end

		function methods.GetTiltSpeed()
			return 0
		end

		function methods.SmoothDamp(_, current, target, velocity, smoothTime, maxSpeed, dt)
			smoothTime = math.max(smoothTime, 0.0001)
			dt = dt or 1 / 60
			local omega = 2 / smoothTime
			local x = omega * dt
			local decay = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x)

			if typeof(current) == "CFrame" then
				local position, speed = methods.SmoothDamp(
					nil,
					current.Position,
					target.Position,
					velocity.Position,
					smoothTime,
					maxSpeed,
					dt
				)

				return current:Lerp(target, 1 - decay * (1 + x)).Rotation + position, D.CFrame.new(speed)
			end

			local change = current - target

			if maxSpeed then
				local most = maxSpeed * smoothTime
				local length = type(change) == "number" and math.abs(change) or change.Magnitude

				if length > most then
					change = change * (most / length)
				end
			end

			local temp = (velocity + change * omega) * dt
			return current - change + (change + temp) * decay, (velocity - temp * omega) * decay
		end

		local function sun(self)
			local hour = (self.ClockTime - 12) * math.pi / 12
			local lean = math.rad(self.GeographicLatitude - 23.5)

			return v3(-math.cos(lean) * math.sin(hour), math.cos(lean) * math.cos(hour), math.sin(lean))
		end

		function methods.GetSunDirection(self)
			return sun(self)
		end

		function methods.GetMoonDirection(self)
			local s = sun(self)
			return v3(-s.X, -s.Y, s.Z)
		end

		function methods.WorldToCell(_, p)
			return v3(math.floor(p.X / 4), math.floor(p.Y / 4), math.floor(p.Z / 4))
		end

		methods.WorldToCellPreferSolid = methods.WorldToCell
		methods.WorldToCellPreferEmpty = methods.WorldToCell

		function methods.CellCornerToWorld(_, x, y, z)
			return v3(x * 4, y * 4, z * 4)
		end

		function methods.CellCenterToWorld(_, x, y, z)
			return v3(x * 4 + 2, y * 4 + 2, z * 4 + 2)
		end

		local colors = {
			Grass = { 111, 126, 62 },
			Sand = { 207, 203, 167 },
			Rock = { 99, 100, 102 },
			Slate = { 88, 89, 86 },
			Concrete = { 152, 152, 152 },
			Brick = { 138, 97, 73 },
			WoodPlanks = { 172, 148, 108 },
			Snow = { 235, 253, 255 },
			Mud = { 121, 112, 98 },
			Ground = { 140, 130, 104 },
			Sandstone = { 148, 124, 95 },
			Basalt = { 75, 74, 74 },
			CrackedLava = { 255, 24, 67 },
			Glacier = { 221, 228, 229 },
			Asphalt = { 80, 84, 84 },
			LeafyGrass = { 106, 134, 64 },
			Salt = { 255, 255, 254 },
			Limestone = { 255, 243, 192 },
			Pavement = { 143, 144, 135 },
			Ice = { 204, 210, 223 },
			Cobblestone = { 134, 134, 118 },
		}

		function methods.GetMaterialColor(_, material)
			local c = colors[material.Name]

			if not c then
				plain("Material " .. material.Name .. " does not have a color")
			end

			return D.color(c[1] / 255, c[2] / 255, c[3] / 255)
		end

		function methods.ReadVoxels(_, region, resolution)
			if region == nil then
				plain("Argument 1 missing or nil")
			elseif typeof(region) ~= "Region3" then
				plain("Unable to cast " .. I.arguments.castName(region) .. " to Region3")
			end

			if resolution ~= nil and not tonumber(resolution) then
				plain("Unable to cast " .. I.arguments.castName(resolution) .. " to float")
			end

			resolution = tonumber(resolution) or 4
			local size = region.Size

			local nx, ny, nz =
				math.max(1, math.floor(size.X / resolution + 0.5)),
				math.max(1, math.floor(size.Y / resolution + 0.5)),
				math.max(1, math.floor(size.Z / resolution + 0.5))

			if nx * ny * nz > 4194304 then
				plain("Region is too large")
			end

			local air = item("Material", "Air")

			local function grid(value)
				local out = {}

				for x = 1, nx do
					out[x] = {}

					for y = 1, ny do
						out[x][y] = table.create(nz, value)
					end
				end

				out.Size = v3(nx, ny, nz)
				return out
			end

			return grid(air), grid(0)
		end

		local limbs = {
			Head = "Head",
			Torso = "Torso",
			UpperTorso = "Torso",
			LowerTorso = "Torso",
			["Left Arm"] = "LeftArm",
			LeftUpperArm = "LeftArm",
			LeftLowerArm = "LeftArm",
			LeftHand = "LeftArm",
			["Right Arm"] = "RightArm",
			RightUpperArm = "RightArm",
			RightLowerArm = "RightArm",
			RightHand = "RightArm",
			["Left Leg"] = "LeftLeg",
			LeftUpperLeg = "LeftLeg",
			LeftLowerLeg = "LeftLeg",
			LeftFoot = "LeftLeg",
			["Right Leg"] = "RightLeg",
			RightUpperLeg = "RightLeg",
			RightLowerLeg = "RightLeg",
			RightFoot = "RightLeg",
		}

		local r15 = {
			Head = true,
			UpperTorso = true,
			LowerTorso = true,
			HumanoidRootPart = "RootPart",
			LeftFoot = true,
			LeftLowerLeg = true,
			LeftUpperLeg = true,
			RightFoot = true,
			RightLowerLeg = true,
			RightUpperLeg = true,
			LeftHand = true,
			LeftLowerArm = true,
			LeftUpperArm = true,
			RightHand = true,
			RightLowerArm = true,
			RightUpperArm = true,
		}

		local function partOf(self, part)
			return part and part.Parent == self.Parent and part.Name or nil
		end

		function methods.GetLimb(self, part)
			if part == nil then
				plain("GetLimb must be passed a non-nil part.")
			elseif part.Parent ~= self.Parent then
				plain("Part is not a child of Humanoid")
			end

			return item("Limb", limbs[part.Name] or "Unknown")
		end

		function methods.GetBodyPartR15(self, part)
			local name = partOf(self, part)
			local entry = name and r15[name]

			return item("BodyPartR15", entry == true and name or entry or "Unknown")
		end

		function methods.AddAccessory(self, accessory)
			emit("AddAccessory " .. R.show(accessory))

			if nodes[accessory] then
				accessory.Parent = self.Parent
			end
		end

		function methods.CanCollideWith(self, other)
			if not (nodes[other] and nodes[other].info.isa.BasePart) then
				plain("Argument 1 missing or nil")
			end

			return self ~= other and self.CanCollide and other.CanCollide
		end

		function methods.GetClosestPointOnSurface(self, point)
			local frame, half = frameOf(self), self.Size / 2
			local p = frame:PointToObjectSpace(point)

			if I.shapeOf(self) == "Ball" then
				local radius = math.min(half.X, half.Y, half.Z)
				return p.Magnitude <= radius and point or frame:PointToWorldSpace(p.Unit * radius)
			end

			local x, y, z =
				math.clamp(p.X, -half.X, half.X), math.clamp(p.Y, -half.Y, half.Y), math.clamp(p.Z, -half.Z, half.Z)

			if x == p.X and y == p.Y and z == p.Z then
				return point
			end

			return frame:PointToWorldSpace(v3(x, y, z))
		end
	end

	do
		local function pages(self)
			local out = {}
			local parent = nodes[self].Parent

			for i, child in ipairs(parent and parent:GetChildren() or {}) do
				if child:IsA("GuiObject") then
					out[#out + 1] = { child, i }
				end
			end

			local byName = self.SortOrder.Name == "Name"

			table.sort(out, function(a, b)
				local x, y = a[1], b[1]
				local left, right = byName and x.Name or x.LayoutOrder, byName and y.Name or y.LayoutOrder

				if left == right then
					return a[2] < b[2]
				end

				return left < right
			end)

			for i, entry in ipairs(out) do
				out[i] = entry[1]
			end

			return out
		end

		local function current(self, list)
			local page = nodes[self].props.CurrentPage
			return page and table.find(list, page) and page or list[1]
		end

		local function show(self, page)
			local before = current(self, pages(self))

			if not page or page == before then
				return
			end

			store(self, "CurrentPage", page)

			if not self.Animated then
				return
			end

			I.raise(self, "PageLeave", before)
			I.raise(self, "PageEnter", page)
			I.raise(self, "Stopped", page)
		end

		derive("UIPageLayout", "CurrentPage", function(self)
			if not self:FindFirstAncestorWhichIsA("PlayerGui") then
				return nodes[self].props.CurrentPage
			end

			return current(self, pages(self))
		end)

		function methods.JumpTo(self, page)
			emit("JumpTo " .. R.show(page))
			show(self, table.find(pages(self), page) and page or nil)
		end

		function methods.JumpToIndex(self, index)
			emit("JumpToIndex " .. tostring(index))
			local list = pages(self)
			show(self, list[self.Circular and #list > 0 and index % #list + 1 or index + 1])
		end

		local function step(self, by)
			local list = pages(self)
			local at = table.find(list, current(self, list)) or 0
			local to = at + by

			if self.Circular and #list > 0 then
				to = (to - 1) % #list + 1
			end

			show(self, list[to])
		end

		function methods.Next(self)
			emit("UIPageLayout Next")
			step(self, 1)
		end

		function methods.Previous(self)
			emit("UIPageLayout Previous")
			step(self, -1)
		end

		local styled = setmetatable({}, { __mode = "k" })

		local function rules(self)
			styled[self] = styled[self] or {}
			return styled[self]
		end

		function methods.SetProperty(self, name, value)
			rules(self)[name] = value
		end

		function methods.GetProperty(self, name)
			return rules(self)[name]
		end

		function methods.SetProperties(self, properties)
			styled[self] = table.clone(properties)
		end

		function methods.GetProperties(self)
			return table.clone(rules(self))
		end

		asked("GetGamePlacesAsync", function()
			local out = I.create("Pages")
			store(out, "IsFinished", true)

			return out
		end)

		asked("Select", nothing)

		function methods.GetConnectedWires()
			return {}
		end
	end

	do
		local sent = 0

		local function message(channel, text, metadata)
			sent += 1
			local made = I.create("TextChatMessage")
			local player = I.service("Players").LocalPlayer
			store(made, "Text", text)
			store(made, "Metadata", metadata or "")
			store(made, "PrefixText", "")
			store(made, "MessageId", "message-" .. sent)
			store(made, "TextChannel", channel)
			store(made, "Status", item("TextChatMessageStatus", "Success"))

			return made, player
		end

		local function incoming(channel, made)
			for _, owner in ipairs({ I.service("TextChatService"), channel }) do
				local callback = nodes[owner].props.OnIncomingMessage

				if type(callback) == "function" then
					R.resume(coroutine.create(callback), made)
				end
			end
		end

		local function deliver(channel, made)
			incoming(channel, made)
			I.raise(I.service("TextChatService"), "MessageReceived", made)
			I.raise(channel, "MessageReceived", made)
		end

		function methods.SendAsync(self, text, metadata)
			if nodes[self].ClassName ~= "TextChannel" then
				emit("unimplemented method " .. nodes[self].ClassName .. ":SendAsync")
				return nil
			end

			send("SendAsync", I.fullName(self), text)
			local made, player = message(self, text, metadata)
			local source = I.create("TextSource")
			store(source, "UserId", player.UserId)
			source.Name = player.Name
			store(made, "TextSource", source)
			store(made, "PrefixText", '<font color="#01a2ff">' .. player.DisplayName .. ":</font>")
			store(made, "Status", item("TextChatMessageStatus", "Sending"))
			incoming(self, made)
			I.raise(I.service("TextChatService"), "SendingMessage", made)

			R.after(0.1, function()
				store(made, "Status", item("TextChatMessageStatus", "Success"))
				deliver(self, made)
			end)

			return made
		end

		function methods.DisplaySystemMessage(self, text, metadata)
			emit("DisplaySystemMessage " .. I.fullName(self) .. " " .. R.show(text))
			local made = message(self, text, metadata)
			deliver(self, made)

			return made
		end
	end

	local function promptTell(self, event, serviceEvent)
		local player = I.service("Players").LocalPlayer
		I.raise(self, event, player)
		I.raise(I.service("ProximityPromptService"), serviceEvent or event, self, player)
	end

	local function promptTrigger(self)
		emit("ProximityPrompt triggered " .. I.fullName(self))
		promptTell(self, "Triggered", "PromptTriggered")
	end

	function methods.InputHoldBegin(self)
		local node = nodes[self]

		if node.holding or raw(self, "Enabled") == false or not self:IsDescendantOf(I.service("Workspace")) then
			return
		end

		local hold = {}
		node.holding = hold
		local duration = raw(self, "HoldDuration")

		if duration <= 0 then
			promptTrigger(self)
			return
		end

		promptTell(self, "PromptButtonHoldBegan")

		R.after(duration, function()
			if node.holding == hold then
				hold.done = true
				promptTrigger(self)
			end
		end)
	end

	function methods.InputHoldEnd(self)
		local node = nodes[self]
		local hold = node.holding

		if not hold then
			return
		end

		node.holding = nil

		if raw(self, "HoldDuration") > 0 then
			promptTell(self, "PromptButtonHoldEnded")
		end

		promptTell(self, "TriggerEnded", "PromptTriggerEnded")
	end

	local serverOnly = "Network Ownership API can only be called from the Server."

	for _, name in ipairs({ "GetNetworkOwner", "SetNetworkOwner", "GetNetworkOwnershipAuto", "SetNetworkOwnershipAuto" }) do
		methods[name] = function()
			plain(serverOnly)
		end
	end

	function methods.CanSetNetworkOwnership()
		return false, serverOnly
	end

	function methods.GetMass(self)
		return self.Mass
	end

	methods.getMass = methods.GetMass
	asked("Teleport", nothing)
	asked("TeleportAsync", nothing)
	asked("TeleportToPlaceInstance", nothing)

	function methods.PlayLocalSound(_, sound)
		if not nodes[sound] then
			return
		end

		emit("PlayLocalSound " .. I.fullName(sound))
	end

	function methods.GetAppliedDescription()
		return I.create("HumanoidDescription")
	end

	do
		local rigidFields = {
			Hat = "HatAccessory",
			Hair = "HairAccessory",
			Face = "FaceAccessory",
			Neck = "NeckAccessory",
			Shoulder = "ShouldersAccessory",
			Front = "FrontAccessory",
			Back = "BackAccessory",
			Waist = "WaistAccessory",
		}

		local layeredTypes = {
			Pants = true,
			Shirt = true,
			Jacket = true,
			Sweater = true,
			Shorts = true,
			LeftShoe = true,
			RightShoe = true,
			DressSkirt = true,
			TShirt = true,
		}

		local fieldTypes, worn, filling = {}, setmetatable({}, { __mode = "k" }), false

		for kind, field in pairs(rigidFields) do
			fieldTypes[field] = kind
		end

		table.insert(I.onChanged, function(instance, key)
			local kind = fieldTypes[key]

			if filling or not kind or nodes[instance].ClassName ~= "HumanoidDescription" then
				return
			end

			local wanted, order = {}, {}

			for piece in tostring(raw(instance, key) or ""):gmatch("[^,]+") do
				local id = tonumber(piece)

				if id and id ~= 0 then
					wanted[id] = true
					order[#order + 1] = id
				end
			end

			local list, kept = {}, {}

			for _, entry in ipairs(worn[instance] or {}) do
				if entry.layered or entry.kind ~= kind then
					list[#list + 1] = entry
				elseif wanted[entry.id] then
					list[#list + 1] = entry
					kept[entry.id] = true
				end
			end

			for _, id in ipairs(order) do
				if not kept[id] then
					list[#list + 1] = { kind = kind, id = id }
				end
			end

			worn[instance] = list
		end)

		function methods.SetAccessories(self, given, includeRigid)
			local list = {}

			if not includeRigid then
				for _, entry in ipairs(worn[self] or {}) do
					if not entry.layered then
						list[#list + 1] = entry
					end
				end
			end

			for _, item in ipairs(given) do
				if
					type(item) ~= "table"
					or type(item.AssetId) ~= "number"
					or typeof(item.AccessoryType) ~= "EnumItem"
				then
					continue
				end

				local kind = item.AccessoryType.Name
				local layered = item.Order ~= nil

				local fits = layered and (layeredTypes[kind] or rigidFields[kind])
					or not layered and rigidFields[kind] and item.IsLayered ~= true and includeRigid

				if fits then
					list[#list + 1] = {
						kind = kind,
						id = math.floor(item.AssetId + 0.5),
						layered = layered,
						order = item.Order,
						puffiness = item.Puffiness,
						position = item.Position,
						rotation = item.Rotation,
						scale = item.Scale,
					}
				end
			end

			worn[self] = list
			filling = true

			for kind, field in pairs(rigidFields) do
				local ids = {}

				for _, entry in ipairs(list) do
					if entry.kind == kind and not entry.layered then
						ids[#ids + 1] = tostring(entry.id)
					end
				end

				self[field] = table.concat(ids, ",")
			end

			filling = false
		end

		function methods.GetAccessories(self, includeRigid)
			local out = {}

			if nodes[self].ClassName == "HumanoidDescription" then
				for _, entry in ipairs(worn[self] or {}) do
					if entry.layered or includeRigid then
						out[#out + 1] = {
							AccessoryType = D.enum("AccessoryType", entry.kind),
							AssetId = entry.id,
							IsLayered = entry.layered == true,
							Order = entry.layered and entry.order or nil,
							Puffiness = entry.layered and (entry.puffiness or 1) or nil,
							Position = entry.position or v3(0, 0, 0),
							Rotation = entry.rotation or v3(0, 0, 0),
							Scale = entry.scale or v3(1, 1, 1),
						}
					end
				end

				return out
			end

			local character = nodes[self].Parent

			for _, child in ipairs(character and nodes[character].children or {}) do
				if nodes[child].info.isa.Accoutrement then
					out[#out + 1] = child
				end
			end

			return out
		end
	end

	do
		local function highbit(n)
			local b = -1

			while n > 0 do
				n = n // 2
				b += 1
			end

			return b
		end

		local function bitsAt(bytes, first, from, to)
			local value = 0

			for i = from, to - 1 do
				value += ((bytes[first + i // 8] // (2 ^ (i % 8))) % 2) * 2 ^ (i - from)
			end

			return value
		end

		local function backward(bytes, first, last)
			local lastByte = bytes[last]

			if not lastByte or lastByte == 0 or last < first then
				return nil
			end

			local reader = { pos = (last - first) * 8 + highbit(lastByte) }

			function reader.read(n)
				if n == 0 then
					return 0
				end

				local pos = reader.pos - n
				reader.pos = pos

				if pos >= 0 then
					return bitsAt(bytes, first, pos, pos + n)
				end

				return bitsAt(bytes, first, 0, pos + n) * 2 ^ -pos
			end

			function reader.peek(n)
				local pos = reader.pos - n

				if pos >= 0 then
					return bitsAt(bytes, first, pos, pos + n)
				end

				return bitsAt(bytes, first, 0, math.max(pos + n, 0)) * 2 ^ -pos
			end

			function reader.overflow()
				return reader.pos < 0
			end

			return reader
		end

		local function fseTable(counts, maxSymbol, accuracy)
			local size = 2 ^ accuracy
			local cells, nextOf = {}, {}
			local high = size - 1

			for symbol = 0, maxSymbol do
				local c = counts[symbol]

				if c == -1 then
					cells[high] = { symbol = symbol }
					high -= 1
					nextOf[symbol] = 1
				elseif c > 0 then
					nextOf[symbol] = c
				end
			end

			local step = size // 2 + size // 8 + 3
			local position = 0

			for symbol = 0, maxSymbol do
				for _ = 1, math.max(counts[symbol], 0) do
					cells[position] = { symbol = symbol }

					repeat
						position = (position + step) % size
					until position <= high
				end
			end

			for state = 0, size - 1 do
				local cell = cells[state]

				if counts[cell.symbol] == -1 then
					cell.bits, cell.base = accuracy, 0
				else
					local x = nextOf[cell.symbol]
					nextOf[cell.symbol] = x + 1
					local bits = accuracy - highbit(x)
					cell.bits, cell.base = bits, x * 2 ^ bits - size
				end
			end

			return { cells = cells, accuracy = accuracy }
		end

		local function readDistribution(bytes, at, maxSymbol)
			local used = 0

			local function bits(n)
				local value = bitsAt(bytes, at, used, used + n)
				used += n

				return value
			end

			local accuracy = bits(4) + 5

			if accuracy > 15 then
				return nil
			end

			local remaining = 2 ^ accuracy + 1
			local threshold = 2 ^ accuracy
			local nbBits = accuracy + 1
			local counts, symbol, zero = {}, 0, false

			while remaining > 1 and symbol <= maxSymbol do
				if zero then
					local run

					repeat
						run = bits(2)

						for _ = 1, run do
							counts[symbol] = 0
							symbol += 1
						end
					until run ~= 3

					zero = false

					if symbol > maxSymbol then
						break
					end
				end

				local max = 2 * threshold - 1 - remaining
				local low = bits(nbBits - 1)
				local count = low

				if low >= max then
					count = low + bits(1) * (2 ^ (nbBits - 1))

					if count >= threshold then
						count -= max
					end
				end

				count -= 1
				remaining -= count < 0 and -count or count
				counts[symbol] = count
				symbol += 1
				zero = count == 0

				while remaining < threshold do
					nbBits -= 1
					threshold = threshold // 2
				end
			end

			if remaining ~= 1 then
				return nil
			end

			return fseTable(counts, symbol - 1, accuracy), at + (used + 7) // 8
		end

		local function predefined(list, accuracy)
			local counts = {}

			for i, c in ipairs(list) do
				counts[i - 1] = c
			end

			return fseTable(counts, #list - 1, accuracy)
		end

		local LL_NORM = {
			4,
			3,
			2,
			2,
			2,
			2,
			2,
			2,
			2,
			2,
			2,
			2,
			2,
			1,
			1,
			1,
			2,
			2,
			2,
			2,
			2,
			2,
			2,
			2,
			2,
			3,
			2,
			1,
			1,
			1,
			1,
			1,
			-1,
			-1,
			-1,
			-1,
		}

		local ML_NORM = {
			1,
			4,
			3,
			2,
			2,
			2,
			2,
			2,
			2,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			1,
			-1,
			-1,
			-1,
			-1,
			-1,
			-1,
			-1,
		}

		local OF_NORM = { 1, 1, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1 }

		local LL_BASE = {
			[0] = 0,
			1,
			2,
			3,
			4,
			5,
			6,
			7,
			8,
			9,
			10,
			11,
			12,
			13,
			14,
			15,
			16,
			18,
			20,
			22,
			24,
			28,
			32,
			40,
			48,
			64,
			128,
			256,
			512,
			1024,
			2048,
			4096,
			8192,
			16384,
			32768,
			65536,
		}

		local LL_BITS = {
			[0] = 0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			1,
			1,
			1,
			1,
			2,
			2,
			3,
			3,
			4,
			6,
			7,
			8,
			9,
			10,
			11,
			12,
			13,
			14,
			15,
			16,
		}

		local ML_BASE = {
			[0] = 3,
			4,
			5,
			6,
			7,
			8,
			9,
			10,
			11,
			12,
			13,
			14,
			15,
			16,
			17,
			18,
			19,
			20,
			21,
			22,
			23,
			24,
			25,
			26,
			27,
			28,
			29,
			30,
			31,
			32,
			33,
			34,
			35,
			37,
			39,
			41,
			43,
			47,
			51,
			59,
			67,
			83,
			99,
			131,
			259,
			515,
			1027,
			2051,
			4099,
			8195,
			16387,
			32771,
			65539,
		}

		local ML_BITS = {
			[0] = 0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			0,
			1,
			1,
			1,
			1,
			2,
			2,
			3,
			3,
			4,
			4,
			5,
			7,
			8,
			9,
			10,
			11,
			12,
			13,
			14,
			15,
			16,
		}

		local function readHuffmanTree(bytes, at)
			local header = bytes[at]

			if not header then
				return nil
			end

			local weights, after = {}, nil

			if header >= 128 then
				local count = header - 127
				after = at + 1 + (count + 1) // 2

				for i = 0, count - 1 do
					local byte = bytes[at + 1 + i // 2]
					weights[i + 1] = i % 2 == 0 and byte // 16 or byte % 16
				end
			else
				after = at + 1 + header
				local dist, start = readDistribution(bytes, at + 1, 255)
				local reader = dist and backward(bytes, start, after - 1)

				if not reader then
					return nil
				end

				local cells = dist.cells
				local s1, s2 = reader.read(dist.accuracy), reader.read(dist.accuracy)

				while #weights < 256 do
					local c1 = cells[s1]
					weights[#weights + 1] = c1.symbol
					s1 = c1.base + reader.read(c1.bits)

					if reader.overflow() then
						weights[#weights + 1] = cells[s2].symbol
						break
					end

					local c2 = cells[s2]
					weights[#weights + 1] = c2.symbol
					s2 = c2.base + reader.read(c2.bits)

					if reader.overflow() then
						weights[#weights + 1] = cells[s1].symbol
						break
					end
				end
			end

			local total = 0

			for _, w in ipairs(weights) do
				if w > 0 then
					total += 2 ^ (w - 1)
				end
			end

			if total == 0 then
				return nil
			end

			local maxBits = highbit(total) + 1
			local rest = 2 ^ maxBits - total

			if maxBits > 11 or bit32.band(rest, rest - 1) ~= 0 then
				return nil
			end

			weights[#weights + 1] = highbit(rest) + 1
			local cells, position = {}, 0

			for w = 1, maxBits do
				for symbol, weight in ipairs(weights) do
					if weight == w then
						local entry = { symbol - 1, maxBits + 1 - w }

						for i = position, position + (2 ^ (w - 1)) - 1 do
							cells[i] = entry
						end

						position += 2 ^ (w - 1)
					end
				end
			end

			if position ~= 2 ^ maxBits then
				return nil
			end

			return { cells = cells, maxBits = maxBits }, after
		end

		local function huffmanStream(bytes, first, last, tree, count, out)
			local reader = backward(bytes, first, last)

			if not reader then
				return false
			end

			for _ = 1, count do
				local cell = tree.cells[reader.peek(tree.maxBits)]

				if not cell then
					return false
				end

				reader.pos -= cell[2]
				out[#out + 1] = cell[1]
			end

			return reader.pos == 0
		end

		local function sequences(bytes, at, finish, literals, out, state)
			local count = bytes[at]
			at += 1

			if count == 0 then
				table.move(literals, 1, #literals, #out + 1, out)
				return true
			elseif count == 255 then
				count = (bytes[at] or 0) + (bytes[at + 1] or 0) * 256 + 0x7F00
				at += 2
			elseif count >= 128 then
				count = (count - 128) * 256 + (bytes[at] or 0)
				at += 1
			end

			local modes = bytes[at]
			at += 1

			local function load(mode, key, default, maxSymbol)
				if mode == 0 then
					state[key] = default
				elseif mode == 1 then
					state[key] = { cells = { [0] = { symbol = bytes[at], bits = 0, base = 0 } }, accuracy = 0 }
					at += 1
				elseif mode == 2 then
					local dist, after = readDistribution(bytes, at, maxSymbol)

					if not dist then
						return false
					end

					state[key] = dist
					at = after
				end

				return state[key] ~= nil
			end

			if
				not (
					load(modes // 64, "ll", state.llDefault, 35)
					and load((modes // 16) % 4, "of", state.ofDefault, 31)
					and load((modes // 4) % 4, "ml", state.mlDefault, 52)
				)
			then
				return false
			end

			local reader = backward(bytes, at, finish)

			if not reader then
				return false
			end

			local ll, of, ml = state.ll, state.of, state.ml
			local sl = reader.read(ll.accuracy)
			local so = reader.read(of.accuracy)
			local sm = reader.read(ml.accuracy)
			local taken = 1
			local reps = state.reps

			for index = 1, count do
				local llCell, ofCell, mlCell = ll.cells[sl], of.cells[so], ml.cells[sm]
				local code = ofCell.symbol
				local offsetValue = 2 ^ code + reader.read(code)
				local matchLength = ML_BASE[mlCell.symbol] + reader.read(ML_BITS[mlCell.symbol])
				local literalLength = LL_BASE[llCell.symbol] + reader.read(LL_BITS[llCell.symbol])

				if reader.overflow() then
					return false
				end

				local offset

				if offsetValue > 3 then
					offset = offsetValue - 3
					reps[3], reps[2], reps[1] = reps[2], reps[1], offset
				else
					local choice = offsetValue + (literalLength == 0 and 1 or 0)

					if choice == 1 then
						offset = reps[1]
					elseif choice == 2 then
						offset = reps[2]
						reps[2], reps[1] = reps[1], offset
					elseif choice == 3 then
						offset = reps[3]
						reps[3], reps[2], reps[1] = reps[2], reps[1], offset
					else
						offset = reps[1] - 1
						reps[3], reps[2], reps[1] = reps[2], reps[1], offset
					end
				end

				if offset <= 0 or taken + literalLength - 1 > #literals then
					return false
				end

				if literalLength > 0 then
					table.move(literals, taken, taken + literalLength - 1, #out + 1, out)
					taken += literalLength
				end

				local from = #out - offset

				if from < 0 then
					return false
				end

				for i = 1, matchLength do
					out[#out + 1] = out[from + i]
				end

				if index < count then
					sl = llCell.base + reader.read(llCell.bits)
					sm = mlCell.base + reader.read(mlCell.bits)
					so = ofCell.base + reader.read(ofCell.bits)

					if reader.overflow() then
						return false
					end
				end
			end

			table.move(literals, taken, #literals, #out + 1, out)
			return true
		end

		function I.zstd(text)
			local bytes = {}

			for i = 1, #text, 4000 do
				table.move({ text:byte(i, math.min(i + 3999, #text)) }, 1, math.min(4000, #text - i + 1), i, bytes)
			end

			local function le(position, n)
				local value = 0

				for i = n - 1, 0, -1 do
					value = value * 256 + (bytes[position + i] or 0)
				end

				return value
			end

			local broken = "ZSTD_decompress returned error Corrupted block detected"

			if le(1, 4) ~= 0xFD2FB528 then
				return nil, "ZSTD_getFrameContentSize returned error Invalid content size"
			end

			local out, at = {}, 1

			local state = {
				llDefault = predefined(LL_NORM, 6),
				ofDefault = predefined(OF_NORM, 5),
				mlDefault = predefined(ML_NORM, 6),
			}

			while at <= #bytes do
				local magic = le(at, 4)

				if magic >= 0x184D2A50 and magic <= 0x184D2A5F then
					at += 8 + le(at + 4, 4)
					continue
				elseif magic ~= 0xFD2FB528 then
					return nil, "ZSTD_decompress returned error Unknown frame descriptor"
				end

				local descriptor = bytes[at + 4]
				at += 5
				local single = (descriptor // 32) % 2
				at += (single == 0 and 1 or 0) + ({ [0] = 0, 1, 2, 4 })[descriptor % 4] + ({ [0] = single, 2, 4, 8 })[descriptor // 64]
				state.reps = { 1, 4, 8 }
				state.huffman, state.ll, state.of, state.ml = nil, nil, nil, nil
				local last

				repeat
					local header = le(at, 3)
					at += 3
					last = header % 2
					local kind, size = (header // 2) % 4, header // 8

					if kind == 0 then
						table.move(bytes, at, at + size - 1, #out + 1, out)
						at += size
					elseif kind == 1 then
						for _ = 1, size do
							out[#out + 1] = bytes[at]
						end

						at += 1
					elseif kind == 2 then
						local finish = at + size - 1
						local first = bytes[at]
						local literalType, format = first % 4, (first // 4) % 4
						local literals, pointer = {}, nil

						if literalType <= 1 then
							local regenerated

							if format == 0 or format == 2 then
								regenerated, pointer = first // 8, at + 1
							elseif format == 1 then
								regenerated, pointer = first // 16 + bytes[at + 1] * 16, at + 2
							else
								regenerated, pointer = first // 16 + bytes[at + 1] * 16 + bytes[at + 2] * 4096, at + 3
							end

							if literalType == 0 then
								table.move(bytes, pointer, pointer + regenerated - 1, 1, literals)
								pointer += regenerated
							else
								for i = 1, regenerated do
									literals[i] = bytes[pointer]
								end

								pointer += 1
							end
						else
							local streams, regenerated, compressed

							if format <= 1 then
								local value = le(at, 3)

								regenerated, compressed, streams, pointer =
									(value // 16) % 1024, (value // 16384) % 1024, format == 0 and 1 or 4, at + 3
							elseif format == 2 then
								local value = le(at, 4)

								regenerated, compressed, streams, pointer =
									(value // 16) % 16384, (value // 262144) % 16384, 4, at + 4
							else
								local value = le(at, 5)

								regenerated, compressed, streams, pointer =
									(value // 16) % 262144, (value // 4194304) % 262144, 4, at + 5
							end

							local limit = pointer + compressed

							if literalType == 2 then
								local tree, after = readHuffmanTree(bytes, pointer)

								if not tree then
									return nil, broken
								end

								state.huffman, pointer = tree, after
							elseif not state.huffman then
								return nil, broken
							end

							local tree = state.huffman

							if streams == 1 then
								if not huffmanStream(bytes, pointer, limit - 1, tree, regenerated, literals) then
									return nil, broken
								end
							else
								local sizes = { le(pointer, 2), le(pointer + 2, 2), le(pointer + 4, 2) }
								sizes[4] = limit - (pointer + 6) - sizes[1] - sizes[2] - sizes[3]
								local each = (regenerated + 3) // 4
								local start = pointer + 6

								for s = 1, 4 do
									local want = s < 4 and each or regenerated - 3 * each

									if
										sizes[s] < 1
										or not huffmanStream(bytes, start, start + sizes[s] - 1, tree, want, literals)
									then
										return nil, broken
									end

									start += sizes[s]
								end
							end

							pointer = limit
						end

						if not sequences(bytes, pointer, finish, literals, out, state) then
							return nil, broken
						end

						at = finish + 1
					else
						return nil, broken
					end
				until last == 1

				if (descriptor // 4) % 2 == 1 then
					at += 4
				end
			end

			local pieces = {}

			for i = 1, #out, 4000 do
				pieces[#pieces + 1] = string.char(table.unpack(out, i, math.min(i + 3999, #out)))
			end

			return table.concat(pieces)
		end
	end

	do
		local algorithms = { [0] = "Blake2b", "Blake3", "Md5", "Sha1", "Sha256" }

		local function algorithm(value)
			if typeof(value) == "EnumItem" then
				return value.Name
			elseif type(value) == "number" then
				return algorithms[value >= 0 and math.floor(value) or math.ceil(value)]
			end

			return value
		end

		function methods.ComputeStringHash(_, text, kind)
			return host.hash(algorithm(kind), text)
		end

		function methods.ComputeBufferHash(_, data, kind)
			return buffer.fromstring(host.hash(algorithm(kind), buffer.tostring(data)))
		end

		local letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
		local values = {}

		for i = 1, 64 do
			values[letters:byte(i)] = i - 1
		end

		function methods.Base64Encode(_, data)
			local text, out = buffer.tostring(data), {}

			for i = 1, #text, 3 do
				local a, b, c = text:byte(i, i + 2)
				local n = a * 65536 + (b or 0) * 256 + (c or 0)
				local used = c and 4 or b and 3 or 2

				for j = 1, 4 do
					local index = bit32.extract(n, 24 - 6 * j, 6) + 1
					out[#out + 1] = j <= used and letters:sub(index, index) or "="
				end
			end

			return buffer.fromstring(table.concat(out))
		end

		function methods.Base64Decode(_, data)
			local text, out = buffer.tostring(data), {}
			local body, padding = text:match("^([A-Za-z0-9+/]*)(=?=?)$")

			if not body or #text % 4 ~= 0 then
				plain("Base64Decode: input is not a base64 string")
			end

			local n, bits = 0, 0

			for i = 1, #body do
				n = n * 64 + values[body:byte(i)]
				bits += 6

				if bits >= 8 then
					bits -= 8
					local top = n // 2 ^ bits
					out[#out + 1] = string.char(top)
					n -= top * 2 ^ bits
				end
			end

			return buffer.fromstring(table.concat(out))
		end

		local MAGIC = "\x28\xb5\x2f\xfd"

		local function little(value, bytes)
			local out = {}

			for i = 1, bytes do
				out[i] = string.char(value % 256)
				value //= 256
			end

			return table.concat(out)
		end

		function methods.CompressBuffer(_, data, _, level)
			if level and (level < -7 or level > 22) then
				plain("CompressBuffer: unsupported compression level for Zstd")
			end

			local text = buffer.tostring(data)
			local out = { MAGIC, "\xe0", little(#text, 8) }
			local at = 1

			repeat
				local piece = text:sub(at, at + 131071)
				at += #piece
				local last = at > #text and 1 or 0
				out[#out + 1] = little(last + #piece * 8, 3)
				out[#out + 1] = piece
			until last == 1

			return buffer.fromstring(table.concat(out))
		end

		local function frame(data, name)
			local text = buffer.tostring(data)

			local function fail()
				plain(name .. ": decompression failed - Unspecified error code")
			end

			if text:sub(1, 5) ~= MAGIC .. "\xe0" then
				fail()
			end

			local size = 0

			for i = 13, 6, -1 do
				size = size * 256 + (text:byte(i) or 0)
			end

			return text, size, fail
		end

		function methods.DecompressBuffer(_, data)
			local text, size, fail = frame(data, "DecompressBuffer")
			local out, at, last = {}, 14, 0

			repeat
				local a, b, c = text:byte(at, at + 2)

				if not c then
					fail()
				end

				local header = a + b * 256 + c * 65536
				last = header % 2
				local length = header // 8

				if header % 8 >= 2 or at + 2 + length > #text then
					fail()
				end

				out[#out + 1] = text:sub(at + 3, at + 2 + length)
				at += 3 + length
			until last == 1

			local joined = table.concat(out)

			if #joined ~= size then
				fail()
			end

			return buffer.fromstring(joined)
		end

		function methods.GetDecompressedBufferSize(_, data)
			local _, size = frame(data, "GetDecompressedBufferSize")
			return size
		end
	end

	do
		local fetchStatus = {}

		local CONTENT_ROOTS =
			{ textures = true, fonts = true, sounds = true, sky = true, particles = true, models = true }

		R.customContent = R.customContent or {}

		local function localContent(path)
			path = path:lower():gsub("\\", "/"):gsub("/+$", "")

			for known in pairs(R.customContent) do
				if known == path or known:sub(1, #path + 1) == path .. "/" then
					return true
				end
			end

			local root = path:match("^([^/]+)")
			return root ~= nil and CONTENT_ROOTS[root] == true and not path:match("%.rbxm$")
		end

		function methods.Preload(self, id)
			id = tostring(id or "")
			local path = id:match("^rbxasset://(.*)$")

			if not path then
				return
			end

			local status = localContent(path) and "Success" or "Failure"
			fetchStatus[id] = status
			local signal = I.signal(self, id .. "AssetFetchStatusChanged")
			I.fire(signal, item("AssetFetchStatus", "Loading"))
			I.fire(signal, item("AssetFetchStatus", status))
		end

		function methods.GetAssetFetchStatus(_, id)
			return item("AssetFetchStatus", fetchStatus[tostring(id)] or "None")
		end
	end

	function methods.GetAssetFetchStatusChangedSignal(self, id)
		id = id or ""
		local number = id:match("^rbxassetid://(%d+)$")

		if id:match("^https?://") then
			plain("ContentProvider:GetAssetFetchStatusChangedSignal: " .. id .. " is not a valid content id")
		end

		if id:match("^rbxthumb://") then
			id ..= "&filters="
		end

		return I.namedSignal(self, (number or id) .. "AssetFetchStatusChanged")
	end

	function methods.GetMoonPhase()
		return 0.75
	end

	function methods.GetListener(self)
		local node = nodes[self]
		local kind = node.listener or item("ListenerType", "Camera")

		return kind, node.listenerValue
	end

	function methods.SetListener(self, kind, value)
		if type(kind) == "string" then
			kind = item("ListenerType", kind)
		end

		local name = typeof(kind) == "EnumItem" and kind.Name or nil

		if name == "CFrame" and value ~= nil and typeof(value) ~= "CFrame" then
			plain("SoundService:SetListener value given is not a valid CFrame when given Enum.ListenerType.CFrame")
		end

		if (name == "CFrame" or name == "ObjectPosition" or name == "ObjectCFrame") and value == nil then
			plain("SoundService:SetListener called with an incorrect argument.")
		end

		nodes[self].listener, nodes[self].listenerValue = kind, value
	end

	local function teleportCopy(value, seen)
		if type(value) ~= "table" then
			return value
		end

		if seen[value] then
			error("tables cannot be cyclic", 0)
		end

		seen[value] = true
		local out = {}

		if #value > 0 then
			for i = 1, #value do
				out[i] = teleportCopy(value[i], seen)
			end
		else
			for k, v in pairs(value) do
				out[k] = teleportCopy(v, seen)
			end
		end

		seen[value] = nil
		return out
	end

	function methods.SetTeleportData(self, value)
		if value == nil then
			error("Argument 1 missing or nil", 0)
		end

		nodes[self].teleportData = teleportCopy(value, {})
	end

	function methods.GetTeleportData(self)
		return teleportCopy(nodes[self].teleportData, {})
	end

	function methods.SetMetadata(self, value)
		nodes[self].metadata = table.clone(value)
	end

	function methods.GetMetadata(self)
		return table.clone(nodes[self].metadata or {})
	end

	local typed = {
		Space = " ",
		One = "1",
		Two = "2",
		Three = "3",
		Four = "4",
		Five = "5",
		Six = "6",
		Seven = "7",
		Eight = "8",
		Nine = "9",
		Zero = "0",
		Minus = "-",
		Equals = "=",
		LeftBracket = "[",
		RightBracket = "]",
		BackSlash = "\\",
		Semicolon = ";",
		Quote = "'",
		Comma = ",",
		Period = ".",
		Slash = "/",
		Backquote = "`",
	}

	function methods.GetStringForKeyCode(_, key)
		local name = key.Name
		return typed[name] or (#name == 1 and name) or ""
	end

	function methods.GetImageForKeyCode()
		return ""
	end

	function methods.GetRealPhysicsFPS()
		return 60
	end

	function methods.GetMinutesAfterMidnight(self)
		return (raw(self, "ClockTime") or 14) * 60
	end

	methods.getMinutesAfterMidnight = methods.GetMinutesAfterMidnight

	function methods.SetMinutesAfterMidnight(self, minutes)
		self.ClockTime = (minutes / 60) % 24
	end

	function methods.MoveTo(self, position, part)
		local node = nodes[self]

		if not node.info.isa.Model or not I.inGame(self) then
			return
		end

		local current = methods.GetPivot(self)
		methods.PivotTo(self, current.Rotation + position)
	end

	function methods.Move(self, direction)
		store(self, "MoveDirection", direction.Magnitude > 0 and direction.Unit or direction)
	end

	for _, class in ipairs({ "IntConstrainedValue", "DoubleConstrainedValue" }) do
		local whole = class == "IntConstrainedValue"

		local function held(self)
			return raw(self, "Value")
		end

		local function assign(self, _, value)
			if whole then
				value = (value ~= value or math.abs(value) >= 2 ^ 63) and -(2 ^ 63)
					or (function(x)
						local below = math.floor(x)
						return (x - below >= 0.5 and below + 1 or below) + 0
					end)(value)
			end

			local low, high = raw(self, "MinValue"), raw(self, "MaxValue")

			if value < low then
				value = low
			end

			if value > high then
				value = high
			end

			local before = held(self)

			if value == before or (value ~= value and before ~= before) then
				return
			end

			nodes[self].props.Value = value
			I.changed(self, "Value", value)
		end

		derive(class, "Value", held, assign)
		derive(class, "ConstrainedValue", held, assign)
	end

	local function clampedInt(class, key, low, high)
		derive(class, key, function(self)
			return raw(self, key)
		end, function(self, _, value)
			store(self, key, math.clamp(I.int32(value), low, high))
		end)
	end

	clampedInt("GuiObject", "BorderSizePixel", 0, 100)

	for _, class in ipairs({ "TextLabel", "TextButton", "TextBox" }) do
		clampedInt(class, "TextSize", 1, 100)
	end

	local entities = { lt = "<", gt = ">", quot = '"', apos = "'", amp = "&" }

	for _, class in ipairs({ "TextLabel", "TextButton", "TextBox" }) do
		derive(class, "ContentText", function(self)
			local text = raw(self, "Text")

			if raw(self, "RichText") then
				text = text:gsub("<[^>]*>", ""):gsub("&(%a+);", entities)
			end

			return text
		end)
	end

	local function parts(self)
		local out = {}

		for _, other in ipairs(I.walk(self, {})) do
			if nodes[other].info.isa.BasePart then
				out[#out + 1] = other
			end
		end

		return out
	end

	local function bounds(list, rotation)
		local low, high = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
		local back = rotation:Inverse()

		for _, part in ipairs(list) do
			local rel, size = back * frameOf(part), raw(part, "Size")
			local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = rel:GetComponents()
			local hx, hy, hz = f32(size.X * 0.5), f32(size.Y * 0.5), f32(size.Z * 0.5)
			local center = { x, y, z }
			local rows = { { r00, r01, r02 }, { r10, r11, r12 }, { r20, r21, r22 } }

			for i = 1, 3 do
				local row = rows[i]

				local half =
					f32(f32(f32(math.abs(row[1]) * hx) + f32(math.abs(row[2]) * hy)) + f32(math.abs(row[3]) * hz))

				low[i] = math.min(low[i], f32(center[i] - half))
				high[i] = math.max(high[i], f32(center[i] + half))
			end
		end

		if #list == 0 then
			return D.CFrame.new(), v3(0, 0, 0)
		end

		local center =
			v3(f32(f32(low[1] + high[1]) * 0.5), f32(f32(low[2] + high[2]) * 0.5), f32(f32(low[3] + high[3]) * 0.5))

		return rotation + rotation:PointToWorldSpace(center),
			v3(f32(high[1] - low[1]), f32(high[2] - low[2]), f32(high[3] - low[3]))
	end

	local function primary(self)
		local part = nodes[self].props.PrimaryPart
		return part ~= nodes[self] and part or nil
	end

	local function groundTurn(list)
		local best, most = nil, -1

		for _, part in ipairs(list) do
			local size = raw(part, "Size")
			local _, _, _, r00, r01, r02, _, _, _, r20, r21, r22 = frameOf(part):GetComponents()

			local ground = (math.abs(r00) * size.X + math.abs(r01) * size.Y + math.abs(r02) * size.Z)
				* (math.abs(r20) * size.X + math.abs(r21) * size.Y + math.abs(r22) * size.Z)

			if ground > most then
				best, most = part, ground
			end
		end

		return best and frameOf(best).Rotation or D.CFrame.new()
	end

	local function pivot(self)
		local node = nodes[self]

		if node.info.isa.BasePart then
			return frameOf(self) * raw(self, "PivotOffset")
		end

		local part = primary(self)

		if part then
			return pivot(part)
		end

		if node.pivot then
			return node.pivot
		end

		local list = parts(self)
		return (bounds(list, groundTurn(list)))
	end

	derive("Model", "WorldPivot", function(self)
		return nodes[self].pivot or pivot(self)
	end, function(self, node, value)
		node.pivot = value
		I.changed(self, "WorldPivot", value)
	end)

	methods.GetPivot = function(self)
		return pivot(self)
	end

	function methods.PivotTo(self, target)
		local node = nodes[self]
		local before = pivot(self)
		local offset = target * before:Inverse()
		local list = parts(self)

		if node.info.isa.BasePart then
			table.insert(list, 1, self)
		end

		for _, other in ipairs(I.walk(self, {})) do
			local below = nodes[other]

			if other ~= self and below.pivot then
				below.pivot = offset * below.pivot
			end
		end

		I.moveTogether(list, offset, before, target)

		if not node.info.isa.BasePart then
			if not primary(self) then
				node.pivot = target
			elseif node.pivot then
				node.pivot = offset * node.pivot
			end
		end
	end

	function methods.PGSIsEnabled()
		return true
	end

	function methods.BulkMoveTo(_, list, frames)
		for _, part in ipairs(list) do
			if typeof(part) ~= "Instance" then
				plain("Unable to cast value to Object")
			end
		end

		if #list ~= #frames then
			plain("Length of part list (" .. #list .. ") and length of CFrame list (" .. #frames .. ") do not match.")
		end

		for i, part in ipairs(list) do
			if not nodes[part].info.isa.BasePart then
				plain(
					"Can only call BulkMoveTo on BaseParts, partList[" .. i .. "] is a " .. nodes[part].ClassName .. "."
				)
			end

			if typeof(frames[i]) ~= "CFrame" then
				plain(
					"CFrame list must only contain CFrames, cframeList["
						.. i
						.. "] is a "
						.. I.arguments.castName(frames[i])
						.. "."
				)
			end
		end

		for i, part in ipairs(list) do
			setFrame(part, frames[i])
		end
	end

	function methods.SetPrimaryPartCFrame(self, target)
		if not primary(self) then
			plain(
				"Model:SetPrimaryPartCFrame() failed because no PrimaryPart has been set, or the PrimaryPart no longer exists. Please set Model.PrimaryPart before using this."
			)
		end

		methods.PivotTo(self, target * frameOf(primary(self)):Inverse() * pivot(self))
	end

	function methods.GetPrimaryPartCFrame(self)
		if not primary(self) then
			plain(
				"Model:GetPrimaryPartCFrame() failed because no PrimaryPart has been set, or the PrimaryPart no longer exists. Please set Model.PrimaryPart before using this."
			)
		end

		return frameOf(primary(self))
	end

	function methods.GetBoundingBox(self)
		local part = primary(self)
		local list = parts(self)

		local rotation = part and frameOf(part).Rotation
			or nodes[self].pivot and nodes[self].pivot.Rotation
			or groundTurn(list)

		return bounds(list, rotation)
	end

	function methods.GetModelCFrame(self)
		return (methods.GetBoundingBox(self))
	end

	function methods.GetModelSize(self)
		local _, size = methods.GetBoundingBox(self)
		return size
	end

	function methods.GetExtentsSize(self)
		local _, size = methods.GetBoundingBox(self)
		return size
	end

	local function toVector(cf)
		return cf.Position
	end

	local function shapeOf(part)
		local class = nodes[part].ClassName

		if class == "WedgePart" then
			return "Wedge"
		elseif class == "CornerWedgePart" then
			return "CornerWedge"
		elseif class == "Part" then
			local shape = raw(part, "Shape")
			return shape and shape.Name or "Block"
		end

		return "Block"
	end

	I.shapeOf = shapeOf

	local function unit3(x, y, z)
		local m = math.sqrt(x * x + y * y + z * z)
		return x / m, y / m, z / m
	end

	local function clip(planes, ox, oy, oz, dx, dy, dz, grazing)
		local entry, exit, nx, ny, nz = -math.huge, math.huge, nil, nil, nil

		for _, plane in ipairs(planes) do
			local a, b, c, limit = plane[1], plane[2], plane[3], plane[4]
			local denom = a * dx + b * dy + c * dz
			local room = limit - (a * ox + b * oy + c * oz)

			if denom == 0 or (not grazing and math.abs(denom) < 1e-12) then
				if room < 0 or (room == 0 and not grazing and plane[5]) then
					return nil
				end
			else
				local t = room / denom

				if denom < 0 then
					if
						t > entry + (grazing and 0 or 1e-6 * math.max(math.abs(t), 1))
						or entry == -math.huge and t == t
					then
						entry, nx, ny, nz = t, a, b, c
					end
				elseif t < exit then
					exit = t
				end
			end
		end

		if not nx or entry > exit - (grazing and 0 or 1e-9 * math.max(math.abs(exit), 1)) then
			return nil
		end

		return entry, nx, ny, nz
	end

	local function boxPlanes(hx, hy, hz)
		return {
			{ 1, 0, 0, hx },
			{ -1, 0, 0, hx },
			{ 0, 1, 0, hy },
			{ 0, -1, 0, hy },
			{ 0, 0, 1, hz },
			{ 0, 0, -1, hz },
		}
	end

	local function hitTruss(ox, oy, oz, dx, dy, dz, hx, hy, hz)
		local origins, directions, extents = { ox, oy, oz }, { dx, dy, dz }, { hx, hy, hz }
		local enter, leave, tied = -math.huge, math.huge, false
		local nx, ny, nz = 0, 0, 0

		for axis = 1, 3 do
			local origin, direction, extent = origins[axis], directions[axis], extents[axis]

			if math.abs(direction) < 1e-12 then
				if math.abs(origin) > extent then
					return nil
				end
			else
				local near, far, sign = (-extent - origin) / direction, (extent - origin) / direction, -1

				if near > far then
					near, far, sign = far, near, 1
				end

				local tolerance = 1e-6 * math.max(math.abs(near), 1)

				if near > enter then
					tied = enter ~= -math.huge and near - enter <= tolerance
					enter, nx, ny, nz = near, 0, 0, 0

					if axis == 1 then
						nx = sign
					elseif axis == 2 then
						ny = sign
					else
						nz = sign
					end
				elseif enter - near <= tolerance then
					tied = true
				end

				leave = math.min(leave, far)
			end
		end

		if enter <= 0 or enter >= 1 or enter >= leave then
			return nil
		end

		if tied then
			nx, ny, nz = unit3(-dx, -dy, -dz)
		end

		return enter, nx, ny, nz
	end

	local function hitBox(part, origin, direction)
		local cf, size = frameOf(part), raw(part, "Size")
		local o = cf:PointToObjectSpace(origin)
		local d = cf:VectorToObjectSpace(direction)
		local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
		local ox, oy, oz, dx, dy, dz = o.X, o.Y, o.Z, d.X, d.Y, d.Z
		local shape = shapeOf(part)
		local t, nx, ny, nz

		if nodes[part].ClassName == "TrussPart" then
			t, nx, ny, nz = hitTruss(ox, oy, oz, dx, dy, dz, hx, hy, hz)
		elseif shape == "Ball" then
			local r = math.min(hx, hy, hz)
			local a = dx * dx + dy * dy + dz * dz
			local b = ox * dx + oy * dy + oz * dz
			local c = ox * ox + oy * oy + oz * oz - r * r
			local disc = b * b - a * c

			if a == 0 or disc < 0 or c < 0 then
				return nil
			end

			t = (-b - math.sqrt(disc)) / a
			nx, ny, nz = unit3(ox + dx * t, oy + dy * t, oz + dz * t)
		elseif shape == "Cylinder" then
			local r = math.min(hy, hz)
			local inside = oy * oy + oz * oz <= r * r and math.abs(ox) <= hx

			if inside then
				return nil
			end

			local best

			if dx ~= 0 then
				for _, side in ipairs({ -1, 1 }) do
					local tc = (side * hx - ox) / dx
					local y, z = oy + dy * tc, oz + dz * tc

					if tc >= 0 and y * y + z * z <= r * r and (side * dx < 0) and (not best or tc < best) then
						best, nx, ny, nz = tc, side, 0, 0
					end
				end
			end

			local a = dy * dy + dz * dz

			if a > 0 then
				local b = oy * dy + oz * dz
				local c = oy * oy + oz * oz - r * r
				local disc = b * b - a * c

				if disc >= 0 then
					local tc = (-b - math.sqrt(disc)) / a
					local x = ox + dx * tc

					if tc >= 0 and math.abs(x) <= hx and (not best or tc < best) then
						best = tc
						nx, ny, nz = 0, (oy + dy * tc) / r, (oz + dz * tc) / r
					end
				end
			end

			t = best
		else
			local planes = boxPlanes(hx, hy, hz)

			if shape == "Wedge" then
				local a, b, c = unit3(0, hz, -hy)

				planes = {
					{ 1, 0, 0, hx, true },
					{ -1, 0, 0, hx, true },
					{ 0, -1, 0, hy, true },
					{ 0, 0, 1, hz, true },
					{ a, b, c, 0 },
				}
			elseif shape == "CornerWedge" then
				local a, b, c = unit3(-hy, hx, 0)
				planes = { { 1, 0, 0, hx, true }, { 0, -1, 0, hy, true }, { 0, 0, -1, hz, true }, { a, b, c, 0 } }
				a, b, c = unit3(0, hz, hy)
				planes[#planes + 1] = { a, b, c, 0 }
			end

			t, nx, ny, nz = clip(planes, ox, oy, oz, dx, dy, dz, shape == "Block")
		end

		if not t or t <= 0 or t >= 1 then
			return nil
		end

		return t, cf:VectorToWorldSpace(v3(nx, ny, nz))
	end

	local resultMeta = { __type = "RaycastResult", __metatable = "The metatable is locked" }
	local resultMembers = { Instance = true, Position = true, Normal = true, Distance = true, Material = true }

	resultMeta.__index = function(self, key)
		local value = resultMembers[key] and data[self][key]

		if value == nil then
			D.missingRead("RaycastResult", key)
		end

		return value
	end

	resultMeta.__newindex = function(self, key)
		if resultMembers[key] then
			plain(key .. " member of RaycastResult is read-only and cannot be assigned to")
		end

		D.missingWrite("RaycastResult", key)
	end

	resultMeta.__eq = function(a, b)
		local x, y = data[a], data[b]

		return x.Instance == y.Instance
			and x.Position == y.Position
			and x.Normal == y.Normal
			and x.Material == y.Material
			and x.Distance == y.Distance
	end

	resultMeta.__tostring = function(self)
		local d = data[self]

		local function vec(v)
			return D.text(v.X) .. ", " .. D.text(v.Y) .. ", " .. D.text(v.Z)
		end

		return "RaycastResult{"
			.. (d.Instance and d.Instance.Name or "")
			.. " @ "
			.. vec(d.Position)
			.. "; normal = "
			.. vec(d.Normal)
			.. "; material = "
			.. (d.Material and d.Material.Name or "")
			.. "}"
	end

	D.seal(resultMeta)

	local function allowed(part, params)
		if not raw(part, "CanQuery") and not raw(part, "CanCollide") then
			return false
		end

		if params and params.RespectCanCollide and not raw(part, "CanCollide") then
			return false
		end

		if not params then
			return true
		end

		local function within(list)
			for _, entry in ipairs(list) do
				if part == entry or I.methods.IsDescendantOf(part, entry) then
					return true
				end
			end

			return false
		end

		local exclude, include = params.ExcludeInstances, params.IncludeInstances

		if exclude or include then
			local above, verdict = part, include == nil

			while above do
				if exclude and table.find(exclude, above) then
					verdict = false
					break
				elseif include and table.find(include, above) then
					verdict = true
					break
				end

				above = nodes[above].Parent
			end

			if not verdict then
				return false
			end
		end

		local listed = within(params.FilterDescendantsInstances)

		if params.FilterType.Name == "Include" then
			return listed
		end

		return not listed
	end

	local function ownRoot(part)
		local above = nodes[part].Parent

		while above and not nodes[above].info.isa.WorldRoot do
			above = nodes[above].Parent
		end

		return above
	end

	local function queryable(params, world)
		local out = {}

		if typeof(world) ~= "Instance" or not nodes[world].info.isa.WorldRoot then
			world = I.service("Workspace")
		end

		for _, part in ipairs(parts(world)) do
			if nodes[part].ClassName ~= "Terrain" and ownRoot(part) == world and allowed(part, params) then
				out[#out + 1] = part
			end
		end

		return out
	end

	function methods.Raycast(world, origin, direction, params)
		emit("Raycast")

		if direction.X ^ 2 + direction.Y ^ 2 + direction.Z ^ 2 > 3.4028235e38 then
			return nil
		end

		local best, distance, normal
		local length = direction.Magnitude
		local cut = length > 15000 and 15000 / length

		for _, part in ipairs(queryable(params, world)) do
			local t, face = hitBox(part, origin, direction)

			if t and (not cut or t < cut) and (not distance or t < distance) then
				best, distance, normal = part, t, face
			end
		end

		if not best then
			return nil
		end

		local result = host.userdata(resultMeta)

		data[result] = {
			Instance = best,
			Position = origin + direction * distance,
			Normal = normal,
			Distance = f32(direction.Magnitude * distance),
			Material = raw(best, "Material"),
		}

		return result
	end

	local hulls = setmetatable({}, { __mode = "k" })

	local function hullOf(part)
		local size = raw(part, "Size")
		local shape = shapeOf(part)
		local cached = hulls[part]

		if cached and cached.size == size and cached.shape == shape then
			return cached
		end

		local hx, hy, hz = math.abs(size.X) / 2, math.abs(size.Y) / 2, math.abs(size.Z) / 2
		local planes = boxPlanes(hx, hy, hz)
		local points

		if shape == "Wedge" then
			local a, b, c = unit3(0, hz, -hy)
			planes[#planes + 1] = { a, b, c, 0 }

			points = {
				{ -hx, -hy, -hz },
				{ hx, -hy, -hz },
				{ -hx, -hy, hz },
				{ hx, -hy, hz },
				{ -hx, hy, hz },
				{ hx, hy, hz },
			}
		elseif shape == "CornerWedge" then
			local a, b, c = unit3(-hy, hx, 0)
			planes[#planes + 1] = { a, b, c, 0 }
			a, b, c = unit3(0, hz, hy)
			planes[#planes + 1] = { a, b, c, 0 }
			points = { { -hx, -hy, -hz }, { hx, -hy, -hz }, { -hx, -hy, hz }, { hx, -hy, hz }, { hx, hy, -hz } }
		else
			points = {}

			for _, x in ipairs({ -hx, hx }) do
				for _, y in ipairs({ -hy, hy }) do
					for _, z in ipairs({ -hz, hz }) do
						points[#points + 1] = { x, y, z }
					end
				end
			end
		end

		local edges = {}

		for i = 1, #points do
			for j = i + 1, #points do
				local shared = 0

				for _, plane in ipairs(planes) do
					local function on(q)
						return math.abs(plane[1] * q[1] + plane[2] * q[2] + plane[3] * q[3] - plane[4]) < 1e-9
					end

					if on(points[i]) and on(points[j]) then
						shared += 1
					end
				end

				if shared >= 2 then
					edges[#edges + 1] = { points[i], points[j] }
				end
			end
		end

		local hull =
			{ shape = shape, size = size, hx = hx, hy = hy, hz = hz, planes = planes, points = points, edges = edges }

		hulls[part] = hull
		return hull
	end

	local function closestLocal(hull, x, y, z)
		local shape = hull.shape

		if shape == "Ball" then
			local r = math.min(hull.hx, hull.hy, hull.hz)
			local m = math.sqrt(x * x + y * y + z * z)

			if m <= r then
				return x, y, z
			end

			return x / m * r, y / m * r, z / m * r
		elseif shape == "Cylinder" then
			local r = math.min(hull.hy, hull.hz)
			local cx = math.clamp(x, -hull.hx, hull.hx)
			local m = math.sqrt(y * y + z * z)

			if m <= r then
				return cx, y, z
			end

			return cx, y / m * r, z / m * r
		elseif shape ~= "Wedge" and shape ~= "CornerWedge" then
			return math.clamp(x, -hull.hx, hull.hx), math.clamp(y, -hull.hy, hull.hy), math.clamp(z, -hull.hz, hull.hz)
		end

		local inside = true

		for _, plane in ipairs(hull.planes) do
			if plane[1] * x + plane[2] * y + plane[3] * z > plane[4] then
				inside = false
				break
			end
		end

		if inside then
			return x, y, z
		end

		local bx, by, bz, best = 0, 0, 0, math.huge

		local function consider(qx, qy, qz)
			local d = (qx - x) ^ 2 + (qy - y) ^ 2 + (qz - z) ^ 2

			if d < best then
				best, bx, by, bz = d, qx, qy, qz
			end
		end

		for _, plane in ipairs(hull.planes) do
			local over = plane[1] * x + plane[2] * y + plane[3] * z - plane[4]

			if over > 0 then
				local qx, qy, qz = x - over * plane[1], y - over * plane[2], z - over * plane[3]
				local ok = true

				for _, other in ipairs(hull.planes) do
					if other[1] * qx + other[2] * qy + other[3] * qz > other[4] + 1e-9 then
						ok = false
						break
					end
				end

				if ok then
					consider(qx, qy, qz)
				end
			end
		end

		for _, edge in ipairs(hull.edges) do
			local a, b = edge[1], edge[2]
			local ex, ey, ez = b[1] - a[1], b[2] - a[2], b[3] - a[3]
			local len = ex * ex + ey * ey + ez * ez
			local u = len > 0 and math.clamp(((x - a[1]) * ex + (y - a[2]) * ey + (z - a[3]) * ez) / len, 0, 1) or 0
			consider(a[1] + ex * u, a[2] + ey * u, a[3] + ez * u)
		end

		for _, q in ipairs(hull.points) do
			consider(q[1], q[2], q[3])
		end

		return bx, by, bz
	end

	local function closestPoint(part, hull, point)
		local cf = frameOf(part)
		local o = cf:PointToObjectSpace(point)
		local x, y, z = closestLocal(hull, o.X, o.Y, o.Z)

		return cf:PointToWorldSpace(v3(x, y, z))
	end

	local function sphereHit(part, origin, radius, direction)
		local hull = hullOf(part)
		local cf = frameOf(part)
		local length = direction.Magnitude

		if length == 0 then
			return nil
		end

		local reach = math.sqrt(hull.hx ^ 2 + hull.hy ^ 2 + hull.hz ^ 2) + radius
		local rel = origin - cf.Position
		local along = math.clamp(-rel:Dot(direction) / (length * length), 0, 1)

		if (rel + direction * along).Magnitude > reach then
			return nil
		end

		local o = cf:PointToObjectSpace(origin)
		local d = cf:VectorToObjectSpace(direction)
		local ox, oy, oz, dx, dy, dz = o.X, o.Y, o.Z, d.X, d.Y, d.Z

		local function gap(t)
			local x, y, z = ox + dx * t, oy + dy * t, oz + dz * t
			local qx, qy, qz = closestLocal(hull, x, y, z)

			return math.sqrt((x - qx) ^ 2 + (y - qy) ^ 2 + (z - qz) ^ 2) - radius
		end

		if gap(0) <= 0 then
			return nil
		end

		local golden = (math.sqrt(5) - 1) / 2
		local lo, hi = 0, 1
		local m1, m2 = hi - golden * (hi - lo), lo + golden * (hi - lo)
		local g1, g2 = gap(m1), gap(m2)

		for _ = 1, 60 do
			if g1 < g2 then
				hi, m2, g2 = m2, m1, g1
				m1 = hi - golden * (hi - lo)
				g1 = gap(m1)
			else
				lo, m1, g1 = m1, m2, g2
				m2 = lo + golden * (hi - lo)
				g2 = gap(m2)
			end
		end

		local low = (lo + hi) / 2

		if gap(1) < gap(low) then
			low = 1
		end

		local lowest = gap(low)

		if lowest > 0 or (lowest == 0 and low >= 1 - 1e-9) then
			return nil
		end

		local a, b = 0, low

		for _ = 1, 60 do
			local m = (a + b) / 2

			if gap(m) > 0 then
				a = m
			else
				b = m
			end
		end

		local t = b

		if t >= 1 then
			return nil
		end

		local x, y, z = ox + dx * t, oy + dy * t, oz + dz * t
		local qx, qy, qz = closestLocal(hull, x, y, z)
		local contact = cf:PointToWorldSpace(v3(qx, qy, qz))
		local normal = cf:VectorToWorldSpace(v3(x - qx + 0, y - qy + 0, z - qz + 0))
		normal = normal.Magnitude > 0 and normal.Unit or -direction.Unit

		return t, contact, normal
	end

	local function frameNumbers(cf)
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()
		return { x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 }
	end

	local function toWorld(m, a, b, c)
		return m[1] + m[4] * a + m[5] * b + m[6] * c,
			m[2] + m[7] * a + m[8] * b + m[9] * c,
			m[3] + m[10] * a + m[11] * b + m[12] * c
	end

	local function turnWorld(m, a, b, c)
		return m[4] * a + m[5] * b + m[6] * c, m[7] * a + m[8] * b + m[9] * c, m[10] * a + m[11] * b + m[12] * c
	end

	local function dotArray(a, b)
		return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
	end

	local function crossArray(a, b)
		return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
	end

	local function cross2(a, b)
		return a[1] * b[2] - a[2] * b[1]
	end

	local function sub2(a, b)
		return { a[1] - b[1], a[2] - b[2] }
	end

	local function hull2D(points)
		table.sort(points, function(a, b)
			return a[1] == b[1] and a[2] < b[2] or a[1] < b[1]
		end)

		local unique = {}

		for _, p in ipairs(points) do
			local q = unique[#unique]

			if not q or (p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 >= 1e-14 then
				unique[#unique + 1] = p
			end
		end

		if #unique < 3 then
			return unique
		end

		local lower, upper = {}, {}

		for _, p in ipairs(unique) do
			while #lower >= 2 and cross2(sub2(lower[#lower], lower[#lower - 1]), sub2(p, lower[#lower - 1])) <= 1e-9 do
				lower[#lower] = nil
			end

			lower[#lower + 1] = p
		end

		for i = #unique, 1, -1 do
			local p = unique[i]

			while #upper >= 2 and cross2(sub2(upper[#upper], upper[#upper - 1]), sub2(p, upper[#upper - 1])) <= 1e-9 do
				upper[#upper] = nil
			end

			upper[#upper + 1] = p
		end

		lower[#lower], upper[#upper] = nil, nil

		for _, p in ipairs(upper) do
			lower[#lower + 1] = p
		end

		return lower
	end

	local function nearest2D(shape, p)
		if #shape == 0 then
			return p
		elseif #shape == 1 then
			return shape[1]
		end

		local function segment(a, b)
			local ab = sub2(b, a)
			local length = ab[1] ^ 2 + ab[2] ^ 2
			local t = length > 0 and math.clamp(((p[1] - a[1]) * ab[1] + (p[2] - a[2]) * ab[2]) / length, 0, 1) or 0

			return { a[1] + ab[1] * t, a[2] + ab[2] * t }
		end

		if #shape == 2 then
			return segment(shape[1], shape[2])
		end

		local inside = true

		for i = 1, #shape do
			if cross2(sub2(shape[i % #shape + 1], shape[i]), sub2(p, shape[i])) < -1e-6 then
				inside = false
				break
			end
		end

		if inside then
			return p
		end

		local best, distance

		for i = 1, #shape do
			local q = segment(shape[i], shape[i % #shape + 1])
			local d = (q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2

			if not distance or d < distance then
				best, distance = q, d
			end
		end

		return best
	end

	local function clip2D(subject, clip)
		if #subject == 0 or #clip == 0 then
			return {}
		elseif #clip == 1 then
			local q = nearest2D(subject, clip[1])
			return (q[1] - clip[1][1]) ^ 2 + (q[2] - clip[1][2]) ^ 2 < 1e-8 and { clip[1] } or {}
		elseif #subject == 1 then
			local q = nearest2D(clip, subject[1])
			return (q[1] - subject[1][1]) ^ 2 + (q[2] - subject[1][2]) ^ 2 < 1e-8 and { subject[1] } or {}
		elseif #subject == 2 and #clip == 2 then
			local a, b, c, d = subject[1], subject[2], clip[1], clip[2]
			local r, s = sub2(b, a), sub2(d, c)
			local denominator = cross2(r, s)

			if
				math.abs(denominator)
				< 1e-9 * math.max(math.sqrt((r[1] ^ 2 + r[2] ^ 2) * (s[1] ^ 2 + s[2] ^ 2)), 1e-12)
			then
				local length = math.sqrt(r[1] ^ 2 + r[2] ^ 2)

				if length == 0 then
					return {}
				end

				local along = { r[1] / length, r[2] / length }
				local ca, da = sub2(c, a), sub2(d, a)
				local cAt, dAt = ca[1] * along[1] + ca[2] * along[2], da[1] * along[1] + da[2] * along[2]
				local lo, hi = math.max(0, math.min(cAt, dAt)), math.min(length, math.max(cAt, dAt))

				if lo > hi + 1e-6 then
					return {}
				end

				return { { a[1] + along[1] * lo, a[2] + along[2] * lo }, { a[1] + along[1] * hi, a[2] + along[2] * hi } }
			end

			local ca = sub2(c, a)
			local t, w = cross2(ca, s) / denominator, cross2(ca, r) / denominator

			return t >= -1e-6
					and t <= 1 + 1e-6
					and w >= -1e-6
					and w <= 1 + 1e-6
					and { { a[1] + r[1] * t, a[2] + r[2] * t } }
				or {}
		elseif #clip == 2 then
			return clip2D(clip, subject)
		elseif #subject == 2 then
			local a, b = subject[1], subject[2]
			local lo, hi = 0, 1
			local d = sub2(b, a)

			for i = 1, #clip do
				local p, q = clip[i], clip[i % #clip + 1]
				local edge = sub2(q, p)
				local start = cross2(edge, sub2(a, p))
				local slope = cross2(edge, d)

				if math.abs(slope) < 1e-12 then
					if start < -1e-6 then
						return {}
					end
				else
					local t = -start / slope

					if slope > 0 then
						lo = math.max(lo, t)
					else
						hi = math.min(hi, t)
					end
				end
			end

			if lo > hi + 1e-9 then
				return {}
			end

			return { { a[1] + d[1] * lo, a[2] + d[2] * lo }, { a[1] + d[1] * hi, a[2] + d[2] * hi } }
		end

		local out = subject

		for i = 1, #clip do
			local p, q = clip[i], clip[i % #clip + 1]
			local edge = sub2(q, p)
			local input, closed = out, #out > 2
			out = {}

			for j = 1, #input do
				local cur, nextPoint = input[j], input[j % #input + 1]

				if not closed and j == #input then
					if cross2(edge, sub2(cur, p)) >= -1e-6 then
						out[#out + 1] = cur
					end

					break
				end

				local cin = cross2(edge, sub2(cur, p)) >= -1e-6
				local nin = cross2(edge, sub2(nextPoint, p)) >= -1e-6

				if cin then
					out[#out + 1] = cur
				end

				if cin ~= nin then
					local e = sub2(nextPoint, cur)
					local denominator = cross2(edge, e)

					if math.abs(denominator) > 1e-12 then
						local t = math.clamp(cross2(edge, sub2(p, cur)) / -denominator, 0, 1)
						out[#out + 1] = { cur[1] + e[1] * t, cur[2] + e[2] * t }
					end
				end
			end

			if #out == 0 then
				break
			end
		end

		return out
	end

	local function centroid2D(points)
		local x, y = 0, 0

		for _, p in ipairs(points) do
			x, y = x + p[1], y + p[2]
		end

		return { x / math.max(#points, 1), y / math.max(#points, 1) }
	end

	local function convexContact(moving, normal, target)
		local function feature(shape, sign)
			local out, best = {}, -math.huge

			for _, point in ipairs(shape.vertices) do
				best = math.max(best, sign * dotArray(point, normal))
			end

			for _, point in ipairs(shape.vertices) do
				if sign * dotArray(point, normal) >= best - 1e-6 * (1 + math.abs(best)) then
					out[#out + 1] = point
				end
			end

			return out
		end

		local theirs, mine = feature(target, 1), feature(moving, -1)
		local plane = dotArray(theirs[1], normal)

		if #theirs == 1 then
			return v3(theirs[1][1], theirs[1][2], theirs[1][3])
		elseif #mine == 1 then
			local q = mine[1]
			local scale = dotArray(q, normal) - plane

			return v3(q[1] - normal[1] * scale, q[2] - normal[2] * scale, q[3] - normal[3] * scale)
		end

		local ux, uy, uz

		if math.abs(normal[1]) > math.abs(normal[3]) then
			ux, uy, uz = -normal[2], normal[1], 0
		else
			ux, uy, uz = 0, -normal[3], normal[2]
		end

		ux, uy, uz = unit3(ux, uy, uz)
		local u = { ux, uy, uz }
		local v = crossArray(normal, u)

		local function flat(p)
			return { dotArray(p, u), dotArray(p, v) }
		end

		local function lift(p)
			return {
				u[1] * p[1] + v[1] * p[2] + normal[1] * plane,
				u[2] * p[1] + v[2] * p[2] + normal[2] * plane,
				u[3] * p[1] + v[3] * p[2] + normal[3] * plane,
			}
		end

		local theirFlat, myFlat = {}, {}

		for _, p in ipairs(theirs) do
			theirFlat[#theirFlat + 1] = flat(p)
		end

		for _, p in ipairs(mine) do
			myFlat[#myFlat + 1] = flat(p)
		end

		theirFlat, myFlat = hull2D(theirFlat), hull2D(myFlat)
		local common = clip2D(myFlat, theirFlat)
		local point = #common > 0 and centroid2D(common) or centroid2D(theirFlat)

		if #common > 0 then
			for k, axis in ipairs(target.axes) do
				if math.abs(dotArray(axis, normal)) <= 1e-6 then
					local offset = dotArray({
						moving.centre[1] - target.centre[1],
						moving.centre[2] - target.centre[2],
						moving.centre[3] - target.centre[3],
					}, axis)

					local lo, hi = math.huge, -math.huge

					for _, q in ipairs(moving.vertices) do
						local projection = dotArray(q, axis)
						lo, hi = math.min(lo, projection), math.max(hi, projection)
					end

					local radius, half = (hi - lo) / 2, target.half[k]

					local wanted = dotArray(target.centre, axis)
						+ (radius + half > 0 and offset - radius * offset / (radius + half) or offset)

					local projected = flat(axis)
					local length = math.sqrt(projected[1] ^ 2 + projected[2] ^ 2)

					if length > 0 then
						projected = { projected[1] / length, projected[2] / length }
						local now = dotArray(lift(point), axis)

						point = nearest2D(
							common,
							{ point[1] + projected[1] * (wanted - now), point[2] + projected[2] * (wanted - now) }
						)
					end
				end
			end
		end

		local q = lift(point)
		return v3(q[1], q[2], q[3])
	end

	local function blockHit(part, frame, size, direction)
		local hull = hullOf(part)
		local cf = frameOf(part)
		local A, B = frameNumbers(frame), frameNumbers(cf)
		local mine, theirs = {}, {}
		local sx, sy, sz = size.X, size.Y, size.Z
		local hx, hy, hz = math.max(sx, 0) / 2, math.max(sy, 0) / 2, math.max(sz, 0) / 2
		local shiftX, shiftY, shiftZ = math.min(sx, 0) / 2, math.min(sy, 0) / 2, math.min(sz, 0) / 2

		for _, x in ipairs({ -hx, hx }) do
			for _, y in ipairs({ -hy, hy }) do
				for _, z in ipairs({ -hz, hz }) do
					local wx, wy, wz = toWorld(A, x + shiftX, y + shiftY, z + shiftZ)
					mine[#mine + 1] = { wx, wy, wz }
				end
			end
		end

		for _, q in ipairs(hull.points) do
			local wx, wy, wz = toWorld(B, q[1], q[2], q[3])
			theirs[#theirs + 1] = { wx, wy, wz }
		end

		local myDirs = { { A[4], A[7], A[10] }, { A[5], A[8], A[11] }, { A[6], A[9], A[12] } }
		local axes = { myDirs[1], myDirs[2], myDirs[3] }

		for _, plane in ipairs(hull.planes) do
			local ax, ay, az = turnWorld(B, plane[1], plane[2], plane[3])
			axes[#axes + 1] = { ax, ay, az }
		end

		for _, edge in ipairs(hull.edges) do
			local a, b = edge[1], edge[2]
			local ex, ey, ez = turnWorld(B, b[1] - a[1], b[2] - a[2], b[3] - a[3])

			for _, m in ipairs(myDirs) do
				local cx, cy, cz = m[2] * ez - m[3] * ey, m[3] * ex - m[1] * ez, m[1] * ey - m[2] * ex
				local len = math.sqrt(cx * cx + cy * cy + cz * cz)

				if len > 1e-6 then
					axes[#axes + 1] = { cx / len, cy / len, cz / len }
				end
			end
		end

		local dx, dy, dz = direction.X, direction.Y, direction.Z
		local enter, leave, normal = -math.huge, math.huge, nil

		for _, axis in ipairs(axes) do
			local ax, ay, az = axis[1], axis[2], axis[3]
			local aLow, aHigh, bLow, bHigh = math.huge, -math.huge, math.huge, -math.huge

			for _, q in ipairs(mine) do
				local v = q[1] * ax + q[2] * ay + q[3] * az

				if v < aLow then
					aLow = v
				end

				if v > aHigh then
					aHigh = v
				end
			end

			for _, q in ipairs(theirs) do
				local v = q[1] * ax + q[2] * ay + q[3] * az

				if v < bLow then
					bLow = v
				end

				if v > bHigh then
					bHigh = v
				end
			end

			local speed = dx * ax + dy * ay + dz * az

			if math.abs(speed) < 1e-12 then
				if aHigh < bLow or aLow > bHigh then
					return nil
				end
			else
				local t1, t2 = (bLow - aHigh) / speed, (bHigh - aLow) / speed
				local sign = -1

				if t1 > t2 then
					t1, t2, sign = t2, t1, 1
				end

				if t1 > enter then
					enter, normal = t1, { ax * sign + 0, ay * sign + 0, az * sign + 0 }
				end

				if t2 < leave then
					leave = t2
				end
			end
		end

		if not normal or enter > leave or enter <= 0 or enter >= 1 then
			return nil
		end

		local cx, cy, cz = toWorld(A, shiftX, shiftY, shiftZ)
		cx, cy, cz = cx + dx * enter, cy + dy * enter, cz + dz * enter
		local centre = v3(cx, cy, cz)
		local hitNormal = v3(normal[1], normal[2], normal[3])

		if hull.shape == "Block" then
			local local_ = cf:PointToObjectSpace(centre)
			local n = cf:VectorToObjectSpace(hitNormal)
			local c = { local_.X, local_.Y, local_.Z }
			local wall = { hull.hx, hull.hy, hull.hz }
			local nn = { n.X, n.Y, n.Z }
			local face

			for k = 1, 3 do
				if math.abs(nn[k]) > 1 - 1e-6 then
					face = k
				end
			end

			if face then
				local rows = { { B[4], B[7], B[10] }, { B[5], B[8], B[11] }, { B[6], B[9], B[12] } }
				local out = {}

				for k = 1, 3 do
					if k == face then
						out[k] = nn[k] > 0 and wall[k] or -wall[k]
					else
						local axis = rows[k]
						local extent = 0

						for m, half in ipairs({ hx, hy, hz }) do
							local dir = myDirs[m]
							extent += math.abs(axis[1] * dir[1] + axis[2] * dir[2] + axis[3] * dir[3]) * half
						end

						if math.abs(c[k] + extent - wall[k]) < 1e-6 then
							out[k] = wall[k]
						elseif wall[k] + extent > 0 then
							out[k] = c[k] * wall[k] / (wall[k] + extent)
						else
							out[k] = c[k]
						end
					end
				end

				return enter, cf:PointToWorldSpace(v3(out[1], out[2], out[3])), hitNormal
			end
		end

		if hull.shape == "Wedge" or hull.shape == "CornerWedge" then
			local touching = {}

			for i, q in ipairs(mine) do
				touching[i] = { q[1] + dx * enter, q[2] + dy * enter, q[3] + dz * enter }
			end

			local moving = { vertices = touching, centre = { cx, cy, cz } }

			local target = {
				vertices = theirs,
				centre = { B[1], B[2], B[3] },
				axes = { { B[4], B[7], B[10] }, { B[5], B[8], B[11] }, { B[6], B[9], B[12] } },
				half = { hull.hx, hull.hy, hull.hz },
			}

			return enter, convexContact(moving, normal, target), hitNormal
		end

		return enter, closestPoint(part, hull, centre), hitNormal
	end

	local function finite(...)
		for index = 1, select("#", ...) do
			local n = select(index, ...)

			if n ~= n or n == math.huge or n == -math.huge then
				return false
			end
		end

		return true
	end

	local function hasNan(v)
		return v.X ~= v.X or v.Y ~= v.Y or v.Z ~= v.Z
	end

	local function checkFrame(cf)
		if not finite(cf:GetComponents()) then
			plain("Invalid CFrame. Must contain finite values.")
		end
	end

	local function checkSize(size)
		if not finite(size.X, size.Y, size.Z) then
			plain("Invalid size. Must contain finite values.")
		end
	end

	local function checkDirection(direction)
		local x, y, z = direction.X, direction.Y, direction.Z

		if math.abs(x) == math.huge or math.abs(y) == math.huge or math.abs(z) == math.huge then
			plain("Invalid direction. Must contain finite values.")
		end
	end

	local function checkDistance(direction)
		if direction.Magnitude > 1024 then
			plain(
				string.format(
					"Attempt to shapecast with distance %f. The maximum distance is 1024.",
					direction.Magnitude
				)
			)
		end
	end

	local function checkSide(size)
		local side = math.max(size.X, size.Y, size.Z)

		if side > 512 then
			plain(
				string.format("Attempt to shapecast with side length %f. The maximum side length is 512.000000.", side)
			)
		end
	end

	local function castResult(part, position, normal, distance)
		local result = host.userdata(resultMeta)

		data[result] = {
			Instance = part,
			Position = position,
			Normal = normal,
			Distance = f32(distance),
			Material = raw(part, "Material"),
		}

		return result
	end

	function methods.Spherecast(world, origin, radius, direction, params)
		emit("Spherecast")

		if type(radius) == "boolean" then
			radius = radius and 1 or 0
		elseif type(radius) == "string" then
			radius = tonumber(radius) or 0
		end

		if radius ~= radius or math.abs(radius) == math.huge then
			plain("Invalid Radius. Must contain finite values.")
		elseif radius < 0 then
			plain(string.format("Invalid Radius. Must be greater than or equal to 0, got %f.", radius))
		elseif f32(radius) > 256 then
			plain(string.format("Attempt to spherecast with radius %f. The maximum radius is 256.000000.", f32(radius)))
		end

		checkDirection(direction)

		if not hasNan(direction) then
			checkDistance(direction)
		end

		if not finite(origin.X, origin.Y, origin.Z) then
			plain("Invalid position. Must contain finite values.")
		end

		if hasNan(direction) then
			return nil
		end

		local best, bestT, contact, normal

		for _, part in ipairs(queryable(params, world)) do
			local t, at, n = sphereHit(part, origin, radius, direction)

			if t and (not bestT or t < bestT) then
				best, bestT, contact, normal = part, t, at, n
			end
		end

		return best and castResult(best, contact, normal, direction.Magnitude * bestT) or nil
	end

	function methods.Blockcast(world, frame, size, direction, params)
		emit("Blockcast")
		checkSize(size)
		checkSide(size)
		checkDirection(direction)

		if not hasNan(direction) then
			checkDistance(direction)
		end

		checkFrame(frame)

		if hasNan(direction) then
			return nil
		end

		local best, bestT, contact, normal

		for _, part in ipairs(queryable(params, world)) do
			local t, at, n = blockHit(part, frame, size, direction)

			if t and (not bestT or t < bestT) then
				best, bestT, contact, normal = part, t, at, n
			end
		end

		return best and castResult(best, contact, normal, direction.Magnitude * bestT) or nil
	end

	function methods.Shapecast(self, part, direction, params, frameOverride, sizeOverride)
		if part == nil or not nodes[part].info.isa.BasePart then
			plain("Shapecast argument #1 expects a BasePart")
		end

		if sizeOverride and (sizeOverride.X < 0 or sizeOverride.Y < 0 or sizeOverride.Z < 0) then
			plain("Invalid sizeOverride. Must contain values greater than or equal to 0.")
		end

		local size = sizeOverride or raw(part, "Size")
		local frame = frameOverride or frameOf(part)
		checkSize(size)
		checkSide(size)
		checkDirection(direction)
		checkDistance(direction)
		checkFrame(frame)

		if shapeOf(part) == "Ball" then
			return methods.Spherecast(self, frame.Position, math.min(size.X, size.Y, size.Z) / 2, direction, params)
		end

		return methods.Blockcast(self, frame, size, direction, params)
	end

	local function solid(cf, size, shape)
		local x, y, z, a, b, c, d, e, f, g, h, i = cf:GetComponents()
		local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
		local ex = math.abs(a) * hx + math.abs(b) * hy + math.abs(c) * hz
		local ey = math.abs(d) * hx + math.abs(e) * hy + math.abs(f) * hz
		local ez = math.abs(g) * hx + math.abs(h) * hy + math.abs(i) * hz

		local straight = shape == "Block"
			and math.abs(ex * ey * ez * 8 - size.X * size.Y * size.Z)
				<= 1e-3 * math.max(size.X * size.Y * size.Z, 1)

		return {
			x,
			y,
			z,
			a,
			b,
			c,
			d,
			e,
			f,
			g,
			h,
			i,
			hx = hx,
			hy = hy,
			hz = hz,
			shape = shape,
			ex = ex,
			ey = ey,
			ez = ez,
			straight = straight,
		}
	end

	local WEDGE = { { -1, -1, -1 }, { 1, -1, -1 }, { -1, -1, 1 }, { 1, -1, 1 }, { -1, 1, 1 }, { 1, 1, 1 } }
	local CORNER = { { -1, -1, -1 }, { 1, -1, -1 }, { -1, -1, 1 }, { 1, -1, 1 }, { 1, 1, -1 } }

	local function support(s, dx, dy, dz)
		local lx = s[4] * dx + s[7] * dy + s[10] * dz
		local ly = s[5] * dx + s[8] * dy + s[11] * dz
		local lz = s[6] * dx + s[9] * dy + s[12] * dz
		local px, py, pz
		local shape = s.shape

		if shape == "Ball" then
			local radius = math.min(s.hx, s.hy, s.hz)
			local length = math.sqrt(lx * lx + ly * ly + lz * lz)
			local k = length > 0 and radius / length or 0
			px, py, pz = lx * k, ly * k, lz * k
		elseif shape == "Cylinder" then
			local radius = math.min(s.hy, s.hz)
			local length = math.sqrt(ly * ly + lz * lz)
			local k = length > 0 and radius / length or 0
			px, py, pz = lx >= 0 and s.hx or -s.hx, ly * k, lz * k
		elseif shape == "Wedge" or shape == "CornerWedge" then
			local best = -math.huge

			for _, v in ipairs(shape == "Wedge" and WEDGE or CORNER) do
				local reach = v[1] * s.hx * lx + v[2] * s.hy * ly + v[3] * s.hz * lz

				if reach > best then
					best, px, py, pz = reach, v[1] * s.hx, v[2] * s.hy, v[3] * s.hz
				end
			end
		else
			px, py, pz = lx >= 0 and s.hx or -s.hx, ly >= 0 and s.hy or -s.hy, lz >= 0 and s.hz or -s.hz
		end

		return s[1] + s[4] * px + s[5] * py + s[6] * pz,
			s[2] + s[7] * px + s[8] * py + s[9] * pz,
			s[3] + s[10] * px + s[11] * py + s[12] * pz
	end

	local function dot(a, b)
		return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
	end

	local function sub(a, b)
		return { a[1] - b[1], a[2] - b[2], a[3] - b[3] }
	end

	local function cross(a, b)
		return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
	end

	local function neg(a)
		return { -a[1], -a[2], -a[3] }
	end

	local function nearest(simplex)
		local n = #simplex
		local a = simplex[n]
		local ao = neg(a)

		if n == 2 then
			local ab = sub(simplex[1], a)

			if dot(ab, ao) > 0 then
				return cross(cross(ab, ao), ab)
			end

			simplex[1], simplex[2] = a, nil
			return ao
		end

		if n == 3 then
			local b, c = simplex[2], simplex[1]
			local ab, ac = sub(b, a), sub(c, a)
			local abc = cross(ab, ac)

			if dot(cross(abc, ac), ao) > 0 then
				simplex[1], simplex[2], simplex[3] = c, a, nil
				return nearest(simplex)
			end

			if dot(cross(ab, abc), ao) > 0 then
				simplex[1], simplex[2], simplex[3] = b, a, nil
				return nearest(simplex)
			end

			if dot(abc, ao) > 0 then
				return abc
			end

			simplex[1], simplex[2] = b, c
			return neg(abc)
		end

		local b, c, d = simplex[3], simplex[2], simplex[1]

		for _, face in ipairs({ { b, c, d }, { c, d, b }, { d, b, c } }) do
			local p, q, other = face[1], face[2], face[3]
			local normal = cross(sub(p, a), sub(q, a))

			if dot(normal, sub(other, a)) > 0 then
				normal = neg(normal)
			end

			if dot(normal, ao) > 1e-12 then
				simplex[1], simplex[2], simplex[3], simplex[4] = q, p, a, nil
				return nearest(simplex)
			end
		end

		return nil
	end

	local function meet(s, t)
		if
			not (
				math.abs(s[1] - t[1]) <= s.ex + t.ex + 1e-5
				and math.abs(s[2] - t[2]) <= s.ey + t.ey + 1e-5
				and math.abs(s[3] - t[3]) <= s.ez + t.ez + 1e-5
			)
		then
			return false
		end

		if s.straight and t.straight then
			return true
		end

		local function furthest(d)
			local ax, ay, az = support(s, d[1], d[2], d[3])
			local bx, by, bz = support(t, -d[1], -d[2], -d[3])

			return { ax - bx, ay - by, az - bz }
		end

		local d = { s[1] - t[1], s[2] - t[2], s[3] - t[3] }

		if dot(d, d) < 1e-12 then
			return true
		end

		local simplex = { furthest(d) }
		d = neg(simplex[1])

		for _ = 1, 40 do
			local length = dot(d, d)

			if length < 1e-14 then
				return true
			end

			local point = furthest(d)

			if dot(point, d) < -1e-5 * math.sqrt(length) then
				return false
			end

			simplex[#simplex + 1] = point
			d = nearest(simplex)

			if not d then
				return true
			end
		end

		return true
	end

	local function solidOf(part, shape)
		return solid(frameOf(part), raw(part, "Size"), shape or shapeOf(part))
	end

	I.solidOf, I.meet = solidOf, meet
	local forwardNames = { CFrame = "CoordinateFrame" }

	local function forward(kinds, ...)
		local args = table.pack(...)

		for index, kind in ipairs(kinds) do
			local optional = kind:sub(-1) == "?"
			kind = optional and kind:sub(1, -2) or kind
			local value = args[index]

			if value == nil then
				if not optional then
					plain("Argument " .. index .. " missing or nil")
				end
			elseif kind == "float" then
				local number = type(value) == "number" and value
					or type(value) == "boolean" and (value and 1 or 0)
					or type(value) == "string" and tonumber(value)

				if not number then
					plain("Unable to cast " .. I.arguments.castName(value) .. " to float")
				end

				args[index] = number
			elseif typeof(value) ~= kind then
				plain("Unable to cast " .. I.arguments.castName(value) .. " to " .. (forwardNames[kind] or kind))
			end
		end

		return table.unpack(args, 1, #kinds)
	end

	local function capped(out, params)
		local most = params and params.MaxParts or 0

		if most > 0 and #out > most then
			for index = #out, most + 1, -1 do
				out[index] = nil
			end
		end

		return out
	end

	local function withinClamp(part, x, y, z)
		local s = solidOf(part, "Block")

		return math.abs(s[1] - x) <= 7500 + s.ex
			and math.abs(s[2] - y) <= 7500 + s.ey
			and math.abs(s[3] - z) <= 7500 + s.ez
	end

	function methods.GetPartBoundsInBox(world, ...)
		local cf, size, params = forward({ "CFrame", "Vector3", "OverlapParams?" }, ...)
		local out = {}
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()

		for _, v in ipairs({ x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 }) do
			if v - v ~= 0 then
				return out
			end
		end

		if size.X - size.X ~= 0 or size.Y - size.Y ~= 0 or size.Z - size.Z ~= 0 then
			if r00 ~= 1 or r11 ~= 1 or r22 ~= 1 then
				return out
			end

			local function sane(v)
				return v == math.huge and 1e7 or v - v ~= 0 and 0 or v
			end

			size = v3(sane(size.X), sane(size.Y), sane(size.Z))
		end

		local query = solid(cf, size, "Block")

		for _, part in ipairs(queryable(params, world)) do
			if meet(query, solidOf(part, "Block")) and withinClamp(part, x, y, z) then
				out[#out + 1] = part
			end
		end

		return capped(out, params)
	end

	function methods.GetPartBoundsInRadius(world, ...)
		local center, radius, params = forward({ "Vector3", "float", "OverlapParams?" }, ...)
		local out = {}

		if
			center.X - center.X ~= 0
			or center.Y - center.Y ~= 0
			or center.Z - center.Z ~= 0
			or radius ~= radius
			or radius == -math.huge
		then
			return out
		end

		for _, part in ipairs(queryable(params, world)) do
			local cf, size = frameOf(part), raw(part, "Size")
			local p = cf:PointToObjectSpace(center)

			local d = v3(
				math.max(math.abs(p.X) - size.X / 2, 0),
				math.max(math.abs(p.Y) - size.Y / 2, 0),
				math.max(math.abs(p.Z) - size.Z / 2, 0)
			)

			if d.Magnitude <= radius and withinClamp(part, center.X, center.Y, center.Z) then
				out[#out + 1] = part
			end
		end

		return out
	end

	function methods.GetPartsInPart(world, ...)
		local count = select("#", ...)
		local other, params = ...

		if count == 0 then
			plain("Argument 1 missing or nil")
		end

		if other ~= nil and typeof(other) ~= "Instance" then
			plain("Unable to cast value to Object")
		end

		if other == nil or not nodes[other].info.isa.BasePart then
			plain("Part parameter must be BasePart")
		end

		if params ~= nil and typeof(params) ~= "OverlapParams" then
			plain("Unable to cast " .. I.arguments.castName(params) .. " to OverlapParams")
		end

		local out = {}
		local query = solidOf(other)

		for _, part in ipairs(queryable(params, world)) do
			if part ~= other and meet(query, solidOf(part)) then
				out[#out + 1] = part
			end
		end

		return out
	end

	local function worldBox(part)
		local size = raw(part, "Size")
		local x, y, z, a, b, c, d, e, f, g, h, i = frameOf(part):GetComponents()
		local sx, sy, sz = size.X / 2, size.Y / 2, size.Z / 2

		return {
			x,
			y,
			z,
			math.abs(a) * sx + math.abs(b) * sy + math.abs(c) * sz,
			math.abs(d) * sx + math.abs(e) * sy + math.abs(f) * sz,
			math.abs(g) * sx + math.abs(h) * sy + math.abs(i) * sz,
		}
	end

	local function touchingNow(self, candidates, boxes)
		local mine = boxes[self] or worldBox(self)
		boxes[self] = mine
		local out, joined = {}, nil

		if raw(self, "CanTouch") == false then
			return out
		end

		for _, other in ipairs(candidates) do
			if
				other ~= self
				and raw(other, "CanTouch") ~= false
				and not (raw(self, "Anchored") and raw(other, "Anchored"))
			then
				local box = boxes[other]

				if not box then
					box = worldBox(other)
					boxes[other] = box
				end

				if
					math.abs(mine[1] - box[1]) <= mine[4] + box[4] + 1e-3
					and math.abs(mine[2] - box[2]) <= mine[5] + box[5] + 1e-3
					and math.abs(mine[3] - box[3]) <= mine[6] + box[6] + 1e-3
				then
					if not joined then
						joined = {}

						for _, member in ipairs(methods.GetConnectedParts(self, true)) do
							joined[member] = true
						end
					end

					if not joined[other] then
						out[#out + 1] = other
					end
				end
			end
		end

		return out
	end

	local function touchable()
		local out = {}

		for _, part in ipairs(parts(I.service("Workspace"))) do
			if nodes[part].ClassName ~= "Terrain" then
				out[#out + 1] = part
			end
		end

		return out
	end

	local function inWorld(self)
		return self:IsDescendantOf(I.service("Workspace"))
	end

	function methods.GetTouchingParts(self)
		if not inWorld(self) then
			return {}
		end

		return touchingNow(self, touchable(), {})
	end
	do
		local function bind(self, topic, fn)
			if nodes[self].ClassName == "Actor" and not self:FindFirstChildWhichIsA("LuaSourceContainer", true) then
				plain(
					"Calling BindToMessage on an Actor is only allowed in scripts that are a descendent of that Actor"
				)
			end

			return I.signal(self, "message " .. tostring(topic)):Connect(fn)
		end

		methods.BindToMessage = bind
		methods.BindToMessageParallel = bind
		local send = methods.SendMessage

		function methods.SendMessage(self, topic, ...)
			if nodes[self].ClassName ~= "Actor" then
				return send and send(self, topic, ...)
			end

			emit("SendMessage " .. I.fullName(self) .. " " .. tostring(topic))
			local signal, args = I.signal(self, "message " .. tostring(topic)), table.pack(...)

			R.later(function()
				I.fire(signal, table.unpack(args, 1, args.n))
			end)
		end

		local registry = {}

		function methods.GetSharedTable(_, name)
			registry[name] = registry[name] or D.SharedTable.new()
			return registry[name]
		end

		function methods.SetSharedTable(_, name, value)
			D.markShared(value)
			registry[name] = value
		end

		function methods.ArePartsTouchingOthers(_, list)
			local mine = {}

			for _, part in ipairs(list) do
				mine[part] = true
			end

			for _, part in ipairs(list) do
				local a = worldBox(part)

				for _, other in ipairs(methods.GetPartsInPart(I.service("Workspace"), part)) do
					local b = worldBox(other)

					if
						not mine[other]
						and math.abs(a[1] - b[1]) < a[4] + b[4] - 1e-3
						and math.abs(a[2] - b[2]) < a[5] + b[5] - 1e-3
						and math.abs(a[3] - b[3]) < a[6] + b[6] - 1e-3
					then
						return true
					end
				end
			end

			return false
		end

		function methods.TranslateBy(self, delta)
			methods.PivotTo(self, pivot(self) + delta)
		end

		local axes = {
			Right = { "X", 1 },
			Left = { "X", -1 },
			Top = { "Y", 1 },
			Bottom = { "Y", -1 },
			Back = { "Z", 1 },
			Front = { "Z", -1 },
		}

		function methods.Resize(self, face, amount)
			local axis, sign = table.unpack(axes[face.Name])
			local size = self.Size
			local x, y, z = size.X, size.Y, size.Z
			local grow = v3(axis == "X" and amount or 0, axis == "Y" and amount or 0, axis == "Z" and amount or 0)
			local old = ({ X = x, Y = y, Z = z })[axis]

			if old + amount <= 0 then
				amount = 0.001 - old
				grow = v3(axis == "X" and amount or 0, axis == "Y" and amount or 0, axis == "Z" and amount or 0)
			end

			local frame = self.CFrame
			self.Size = size + grow
			self.CFrame = frame * D.CFrame.new(grow * (sign / 2))

			return true
		end

		function methods.PlayEmote(_, name)
			emit("PlayEmote " .. tostring(name))
			plain("No emote exists with name " .. tostring(name))
		end

		function methods.GetSupportedGamepadKeyCodes()
			return {}
		end

		function methods.GetNavigationGamepads()
			local out = {}

			for i = 1, 8 do
				out[i] = item("UserInputType", "Gamepad" .. i)
			end

			return out
		end

		function methods.GetGamepadState(_, pad)
			local out = {}

			for _, key in ipairs({
				"ButtonA",
				"ButtonB",
				"ButtonX",
				"ButtonY",
				"ButtonL1",
				"ButtonR1",
				"ButtonL2",
				"ButtonR2",
				"ButtonL3",
				"ButtonR3",
				"ButtonStart",
				"ButtonSelect",
				"DPadUp",
				"DPadDown",
				"DPadLeft",
				"DPadRight",
				"Thumbstick1",
				"Thumbstick2",
				"ButtonCircle",
				"ButtonSquare",
				"ButtonTriangle",
				"ButtonCross",
				"ButtonOptions",
				"ButtonPS",
			}) do
				local input = I.create("InputObject")

				store(
					input,
					"KeyCode",
					item(
						"KeyCode",
						key == "ButtonCircle" and "ButtonB"
							or key == "ButtonSquare" and "ButtonX"
							or key == "ButtonTriangle" and "ButtonY"
							or (key == "ButtonCross" or key == "ButtonOptions" or key == "ButtonPS") and "ButtonA"
							or key
					)
				)

				store(input, "UserInputType", pad)
				out[#out + 1] = input
			end

			return out
		end

		function methods.GetDeviceRotation()
			return I.create("InputObject"), D.CFrame.new()
		end

		local f32 = D.f32

		local function mulV(m, x, y, z)
			local out = {}

			for row = 1, 3 do
				out[row] = f32(f32(f32(m[1][row] * x) + f32(m[2][row] * y)) + f32(m[3][row] * z))
			end

			return out[1], out[2], out[3]
		end

		local function mulM(a, b)
			local out = {}

			for col = 1, 3 do
				local x, y, z = mulV(a, b[col][1], b[col][2], b[col][3])
				out[col] = { x, y, z }
			end

			return out
		end

		local function transpose(m)
			return { { m[1][1], m[2][1], m[3][1] }, { m[1][2], m[2][2], m[3][2] }, { m[1][3], m[2][3], m[3][3] } }
		end

		local function cross(ax, ay, az, bx, by, bz)
			return f32(f32(ay * bz) - f32(by * az)), f32(f32(az * bx) - f32(bz * ax)), f32(f32(ax * by) - f32(bx * ay))
		end

		local function dot(ax, ay, az, bx, by, bz)
			return f32(f32(f32(ax * bx) + f32(ay * by)) + f32(az * bz))
		end

		local function inverse(m)
			local t0x, t0y, t0z = cross(m[2][1], m[2][2], m[2][3], m[3][1], m[3][2], m[3][3])
			local t1x, t1y, t1z = cross(m[3][1], m[3][2], m[3][3], m[1][1], m[1][2], m[1][3])
			local t2x, t2y, t2z = cross(m[1][1], m[1][2], m[1][3], m[2][1], m[2][2], m[2][3])
			local det = dot(m[3][1], m[3][2], m[3][3], t2x, t2y, t2z)
			local inv = f32(1 / det)
			local c = { { t0x, t0y, t0z }, { t1x, t1y, t1z }, { t2x, t2y, t2z } }
			local t = transpose(c)

			for i = 1, 3 do
				for j = 1, 3 do
					t[i][j] = f32(t[i][j] * inv)
				end
			end

			return t
		end

		local function partInertia(part)
			local shaped = I.massProperties(part)

			if shaped then
				local m = shaped.inertia

				return shaped.mass,
					{ { m[1][1], m[2][1], m[3][1] }, { m[1][2], m[2][2], m[3][2] }, { m[1][3], m[2][3], m[3][3] } }
			end

			local size = raw(part, "Size")
			local mass = I.massOf(part)
			local x, y, z = size.X, size.Y, size.Z
			local shape = raw(part, "Shape")
			local name = shape and shape.Name
			local mx, my, mz

			if nodes[part].ClassName == "Part" and name == "Ball" then
				local r = f32(math.min(x, y, z) * 0.5)
				mx = f32(f32(f32(0.4 * r) * r))
				my, mz = mx, mx
			elseif nodes[part].ClassName == "Part" and name == "Cylinder" then
				local r, h = f32(math.min(y, z) * 0.5), x
				mx = f32(f32(0.5 * r) * r)
				local across = f32(f32(f32(f32(3 * r) * r) + f32(h * h)) / 12)
				my, mz = across, across
			else
				return mass,
					{
						{ f32(f32(mass * f32(f32(y * y) + f32(z * z))) / 12), 0, 0 },
						{ 0, f32(f32(mass * f32(f32(x * x) + f32(z * z))) / 12), 0 },
						{ 0, 0, f32(f32(mass * f32(f32(x * x) + f32(y * y))) / 12) },
					}
			end

			return mass, { { f32(mx * mass), 0, 0 }, { 0, f32(my * mass), 0 }, { 0, 0, f32(mz * mass) } }
		end

		local function assemblyInertia(self)
			local root, group = I.assemblyRoot(self)

			if not root or raw(root, "Anchored") then
				return nil
			end

			local _, center = I.assemblyBody(self)
			local total = { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }

			for _, member in ipairs(group) do
				local mass, own = partInertia(member)

				if member ~= root and raw(member, "Massless") then
					mass, own = 0, { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }
				end

				local x, y, z, a, b, c, d, e, g, h, i, j = frameOf(member):GetComponents()
				local rot = { { a, d, h }, { b, e, i }, { c, g, j } }
				local turned = mulM(mulM(rot, own), transpose(rot))
				local shaped = I.massProperties(member)
				local point = shaped and frameOf(member):PointToWorldSpace(shaped.centre) or frameOf(member).Position
				local r = point - center
				local rx, ry, rz = r.X, r.Y, r.Z
				local sq = dot(rx, ry, rz, rx, ry, rz)

				local r3 = {
					{ f32(rx * rx), f32(rx * ry), f32(rx * rz) },
					{ f32(ry * rx), f32(ry * ry), f32(ry * rz) },
					{ f32(rz * rx), f32(rz * ry), f32(rz * rz) },
				}

				for col = 1, 3 do
					for row = 1, 3 do
						local shifted = f32((row == col and sq or 0) - r3[col][row])
						turned[col][row] = f32(turned[col][row] + f32(shifted * mass))
						total[col][row] = f32(total[col][row] + turned[col][row])
					end
				end
			end

			return total
		end

		local function conversion(self, vector, spin, toTorque)
			local inertia = assemblyInertia(self)

			if not inertia then
				local w = toTorque and math.huge or 0
				return v3(w, w, w)
			end

			local sx, sy, sz = spin.X, spin.Y, spin.Z
			local ix, iy, iz = mulV(inertia, sx, sy, sz)
			local cx, cy, cz = cross(sx, sy, sz, ix, iy, iz)

			if toTorque then
				local ax, ay, az = mulV(inertia, vector.X, vector.Y, vector.Z)
				return v3(f32(ax + cx), f32(ay + cy), f32(az + cz))
			end

			local back = inverse(inertia)
			local x, y, z = mulV(back, f32(vector.X - cx), f32(vector.Y - cy), f32(vector.Z - cz))

			return v3(x, y, z)
		end

		function methods.TorqueToAngularAcceleration(self, torque, spin)
			return conversion(self, torque, spin or v3(0, 0, 0), false)
		end

		function methods.AngularAccelerationToTorque(self, acceleration, spin)
			return conversion(self, acceleration, spin or v3(0, 0, 0), true)
		end

		derive("GuiService", "TopbarInset", function()
			return R.headless and D.Rect.new(0, 0, 0, 0) or D.Rect.new(208, 0, 1920, 58)
		end)

		derive("GuiService", "ViewportDisplaySize", function()
			return item("DisplaySize", R.headless and "Small" or "Medium")
		end)

		derive("TextChatService", "ChatVersion", function()
			return item("ChatVersion", R.headless and "LegacyChatService" or "TextChatService")
		end)

		function methods.GamepadSupports()
			return false
		end
	end

	local watched, order = setmetatable({}, { __mode = "k" }), 0

	function I.onSignal(instance, event)
		if
			(event == "Touched" or event == "TouchEnded")
			and nodes[instance].info.isa.BasePart
			and not watched[instance]
		then
			order += 1
			watched[instance] = { order = order, touching = {} }
		end
	end

	function R.touch()
		if next(watched) == nil then
			return false
		end

		local due = {}

		for part, entry in pairs(watched) do
			due[#due + 1] = { part, entry }
		end

		table.sort(due, function(a, b)
			return a[2].order < b[2].order
		end)

		local tracer = D.tracer
		D.tracer = nil
		local candidates, boxes, told = touchable(), {}, false

		for _, item in ipairs(due) do
			local part = item[1]

			if not nodes[part].locked and inWorld(part) then
				item[3] = touchingNow(part, candidates, boxes)
			end
		end

		D.tracer = tracer

		for _, item in ipairs(due) do
			local part, entry = item[1], item[2]
			local now, list = {}, item[3] or {}

			for _, other in ipairs(list) do
				now[other] = true
			end

			local before = entry.touching
			entry.touching = now

			for _, other in ipairs(list) do
				if not before[other] then
					told = true
					I.raise(part, "Touched", other)
				end
			end

			for other in pairs(before) do
				if not now[other] then
					told = true
					I.raise(part, "TouchEnded", other)
				end
			end
		end

		return told
	end

	function methods.GetScale(self)
		return nodes[self].scale or 1
	end

	function methods.ScaleTo(self, factor)
		if not (factor > 0) then
			plain("Model:ScaleTo() requires a scale factor greater than 0")
		end

		local ratio = factor / (nodes[self].scale or 1)

		if ratio == 1 then
			return
		end

		local centre = pivot(self)

		local function scaled(cf)
			return cf.Rotation + cf.Position * ratio
		end

		local function about(cf)
			return cf.Rotation + (centre.Position + (cf.Position - centre.Position) * ratio)
		end

		local below = I.walk(self, {})
		local frames = {}

		for _, other in ipairs(below) do
			if other ~= self and nodes[other].info.isa.BasePart then
				frames[other] = about(frameOf(other))
			end
		end

		for _, other in ipairs(below) do
			local node = nodes[other]

			if other ~= self then
				if node.info.isa.JointInstance then
					node.props.C0 = scaled(raw(other, "C0"))
					node.props.C1 = scaled(raw(other, "C1"))
				elseif node.info.isa.Attachment then
					other.CFrame = scaled(raw(other, "CFrame"))
				end

				if node.pivot then
					node.pivot = about(node.pivot)
				end
			end
		end

		for _, other in ipairs(below) do
			local target = frames[other]

			if target then
				other.Size = raw(other, "Size") * ratio
				nodes[other].props.CFrame = target
				I.changed(other, "CFrame", target)
				I.changed(other, "Position")
			end
		end

		nodes[self].scale = factor
	end

	function methods.GetPartsObscuringTarget(self, points, ignore)
		local from = raw(self, "CFrame").Position
		local skipped = {}

		for _, instance in ipairs(ignore or {}) do
			skipped[#skipped + 1] = instance
		end

		local out, seen = {}, {}

		for _, point in ipairs(points) do
			local params = D.RaycastParams.new()
			local excluded = table.clone(skipped)

			for part in pairs(seen) do
				excluded[#excluded + 1] = part
			end

			for _ = 1, typeof(point) == "Vector3" and 64 or 0 do
				params.FilterDescendantsInstances = excluded
				local result = methods.Raycast(I.service("Workspace"), from, point - from, params)

				if not result then
					break
				end

				seen[result.Instance] = true
				out[#out + 1] = result.Instance
				excluded[#excluded + 1] = result.Instance
			end
		end

		return out
	end

	function methods.IsTenFootInterface()
		return false
	end

	local function ignoring(list)
		local params = D.RaycastParams.new()
		params.FilterDescendantsInstances = typeof(list) == "Instance" and { list } or list or {}

		return params
	end

	local function onRay(world, ray, params)
		local result = methods.Raycast(world, ray.Origin, ray.Direction, params)

		if result then
			return result.Instance, result.Position, result.Normal, result.Material
		end

		return nil, ray.Origin + ray.Direction, v3(0, 0, 0), item("Material", "Air")
	end

	function methods.FindPartOnRay(world, ray, ignore)
		return onRay(world, ray, ignoring(ignore))
	end

	methods.findPartOnRay = methods.FindPartOnRay

	function methods.FindPartOnRayWithIgnoreList(world, ray, list)
		return onRay(world, ray, ignoring(list))
	end

	function methods.FindPartOnRayWithWhitelist(world, ray, list)
		local params = ignoring(list)
		params.FilterType = item("RaycastFilterType", "Include")

		return onRay(world, ray, params)
	end

	local function inRegion(world, region, params, limit)
		local out = {}
		local center, half = region.CFrame.Position, region.Size / 2

		for _, part in ipairs(queryable(params, world)) do
			local cf, size = bounds({ part }, D.CFrame.new())
			local p = cf.Position

			if
				#out < (limit or 20)
				and math.abs(p.X - center.X) < size.X / 2 + half.X
				and math.abs(p.Y - center.Y) < size.Y / 2 + half.Y
				and math.abs(p.Z - center.Z) < size.Z / 2 + half.Z
			then
				out[#out + 1] = part
			end
		end

		return out
	end

	for _, name in ipairs({
		"LogCustomEvent",
		"LogEconomyEvent",
		"LogFunnelStepEvent",
		"LogOnboardingFunnelStepEvent",
		"LogProgressionEvent",
		"LogProgressionStartEvent",
		"LogProgressionCompleteEvent",
		"LogProgressionFailEvent",
		"LogJourneyEvent",
	}) do
		methods[name] = function()
			R.logged("MessageWarning", "AnalyticsService can only be executed on the game server.")
		end
	end

	local previousPivotTo = methods.PivotTo

	if previousPivotTo then
		function methods.PivotTo(self, ...)
			if nodes[self].ClassName ~= "Terrain" then
				return previousPivotTo(self, ...)
			end

			return
		end
	end

	function methods.FindPartsInRegion3(world, region, ignore, limit)
		return inRegion(world, region, ignoring(ignore), limit)
	end

	function methods.FindPartsInRegion3WithIgnoreList(world, region, list, limit)
		return inRegion(world, region, ignoring(list), limit)
	end

	function methods.FindPartsInRegion3WithWhiteList(world, region, list, limit)
		local params = ignoring(list)
		params.FilterType = item("RaycastFilterType", "Include")

		return inRegion(world, region, params, limit)
	end

	function methods.IsRegion3Empty(world, region, ignore)
		return #inRegion(world, region, ignoring(ignore), 1) == 0
	end

	local function serverOnly(count)
		return function(_, ...)
			for i = 1, count do
				if select(i, ...) == nil then
					plain("Argument " .. i .. " missing or nil")
				end
			end

			plain("This API can only be used on the server!")
		end
	end

	for name, count in pairs({
		RegisterCollisionGroup = 1,
		UnregisterCollisionGroup = 1,
		RenameCollisionGroup = 2,
		CollisionGroupSetCollidable = 3,
		CreateCollisionGroup = 1,
		RemoveCollisionGroup = 1,
	}) do
		methods[name] = serverOnly(count)
	end

	for _, name in ipairs({ "CreateCollisionGroup", "RemoveCollisionGroup" }) do
		local refused = methods[name]

		methods[name] = function(self, group, ...)
			if name == "CreateCollisionGroup" then
				R.engineWarn(
					"CreateCollisionGroup is deprecated, please use RegisterCollisionGroup instead. More info: https://devforum.roblox.com/t/updates-to-collision-groups/1990215"
				)
			end

			if type(group) == "string" then
				if group == "Default" then
					plain("Can not use/change the Default collision group.")
				elseif group == "" then
					plain("Collision group requires a valid name.")
				elseif (utf8.len(group) or #group) > 100 then
					plain("Collision group name length cannot exceed 100 chars")
				end
			end

			return refused(self, group, ...)
		end
	end

	local function present(...)
		for i = 1, select("#", ...) do
			if select(i, ...) == nil then
				plain("Argument " .. i .. " missing or nil")
			end
		end
	end

	function methods.IsCollisionGroupRegistered(_, name)
		if name == nil then
			plain("Argument 1 missing or nil")
		end

		return name == "Default"
	end

	function methods.GetRegisteredCollisionGroups()
		return { { name = "Default", mask = -1 } }
	end

	function methods.GetCollisionGroups()
		return { { id = 0, name = "Default", mask = -1 } }
	end

	do
		local bound = { animation = {}, simulation = {} }

		local function bind(list, fn, priority)
			if type(fn) ~= "function" then
				plain("Argument 1 missing or nil")
			end

			local connection = I.namedSignal(I.service("RunService"), "boundStep"):Connect(function() end)
			list[#list + 1] = { fn = fn, priority = priority or 2000, order = #list, connection = connection }

			return connection
		end

		function methods.BindToSimulation(_, fn, _, priority)
			return bind(bound.simulation, fn, priority)
		end

		function methods.BindToAnimation(_, fn, _, priority)
			return bind(bound.animation, fn, priority)
		end

		R.afterPreSimulation[#R.afterPreSimulation + 1] = function(step)
			for _, list in ipairs({ bound.animation, bound.simulation }) do
				for i = #list, 1, -1 do
					if not list[i].connection.Connected then
						table.remove(list, i)
					end
				end

				if list[1] then
					R.flush()

					table.sort(list, function(a, b)
						if a.priority ~= b.priority then
							return a.priority < b.priority
						end

						return a.order < b.order
					end)

					for _, item in ipairs(table.clone(list)) do
						R.run(coroutine.create(item.fn), step)
					end
				end
			end
		end
	end

	methods["ValueCurve:InsertKeyValue"] = function(_, _, value)
		if value == nil then
			plain("Argument 2 missing or nil")
		end

		return {}
	end

	table.insert(I.onChanged, function(instance, key)
		if key == "ModalEnabled" and nodes[instance].ClassName == "UserInputService" then
			I.service("GuiService").TouchControlsEnabled = instance.ModalEnabled ~= true
		end
	end)

	methods["ValueCurve:GetKeyAtIndex"] = function()
		return D.blankValueKey()
	end

	function methods.GetMaxCollisionGroups()
		return 32
	end

	function methods.CollisionGroupsAreCollidable(_, a, b)
		if a == nil then
			plain("Argument 1 missing or nil")
		end

		if b == nil then
			plain("Argument 2 missing or nil")
		end

		return true
	end

	function methods.GetCollisionGroupName(_, id)
		present(id)
		local kind = typeof(id)
		local number = kind == "boolean" and (id and 1 or 0) or (kind == "number" or kind == "string") and tonumber(id)

		if not number then
			local name = kind == "table" and "Array" or kind
			plain("Unable to cast " .. name .. " to int")
		end

		local rounded = number < 0 and math.ceil(number - 0.5) or math.floor(number + 0.5)

		if number ~= number or rounded < 0 or rounded > 31 then
			plain("The Collision group Id must be between 0 and 32")
		end

		return rounded == 0 and "Default" or ""
	end

	local function basePart(value, index, method)
		if typeof(value) ~= "Instance" then
			if value ~= nil then
				plain("Unable to cast value to Object")
			end
		elseif nodes[value].info.isa.BasePart then
			return value
		end

		plain("Parameter " .. index .. " must be BasePart in " .. method .. ".")
	end

	function methods.CollisionGroupContainsPart(_, name, part)
		if name == nil then
			plain("Argument 1 missing or nil")
		end

		return basePart(part, 2, "CollisionGroupContainsPart").CollisionGroup == tostring(name)
	end

	function methods.SetPartCollisionGroup(_, part, name)
		if name == nil then
			plain("Argument 2 missing or nil")
		end

		basePart(part, 1, "SetPartCollisionGroup").CollisionGroup = tostring(name)
	end

	derive("BasePart", "CollisionGroup", function(self)
		return raw(self, "CollisionGroup")
	end, function(self, _, value)
		value = value:sub(1, 100)

		if value ~= "" and value ~= raw(self, "CollisionGroup") then
			I.store(self, "CollisionGroup", value)
		end
	end)

	function methods.GetCollisionGroupId(_, name)
		present(name)

		if name ~= "Default" then
			plain("Collision group not found.")
		end

		return 0
	end

	local function jsonNumber(n)
		if n ~= n then
			return '{"m":null,"t":"numeric","v":"nan"}'
		elseif math.abs(n) == math.huge then
			return '{"m":null,"t":"numeric","v":"' .. (n > 0 and "inf" or "-inf") .. '"}'
		elseif n == 0 then
			return 1 / n < 0 and "-0" or "0"
		end

		local digits, exponent = host.shortest(math.abs(n))
		local sign = n < 0 and "-" or ""
		local count = #digits
		local point = count + exponent

		if point > 21 or point <= -6 then
			local mantissa = count > 1 and digits:sub(1, 1) .. "." .. digits:sub(2) or digits
			return sign .. mantissa .. "e" .. (point - 1)
		elseif point <= 0 then
			return sign .. "0." .. string.rep("0", -point) .. digits
		elseif point >= count then
			return sign .. digits .. string.rep("0", point - count)
		end

		return sign .. digits:sub(1, point) .. "." .. digits:sub(point + 1)
	end

	local escapes = {
		['"'] = '\\"',
		["\\"] = "\\\\",
		["\b"] = "\\b",
		["\f"] = "\\f",
		["\n"] = "\\n",
		["\r"] = "\\r",
		["\t"] = "\\t",
	}

	local function jsonString(s)
		return '"'
			.. s:gsub('[%z\1-\31"\\]', function(ch)
				return escapes[ch] or string.format("\\u%04X", ch:byte())
			end)
			.. '"'
	end

	local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

	local function base64(s)
		local out = {}

		for i = 1, #s, 3 do
			local a, b, c = s:byte(i, i + 2)
			local n = a * 65536 + (b or 0) * 256 + (c or 0)

			for k = 0, 3 do
				local used = k < 2 or k == 2 and b or k == 3 and c
				local index = math.floor(n / 64 ^ (3 - k)) % 64 + 1
				out[#out + 1] = used and ALPHABET:sub(index, index) or "="
			end
		end

		return table.concat(out)
	end

	local function encode(value, seen, depth)
		depth = depth or 0
		local kind = type(value)

		if kind == "number" then
			return jsonNumber(value)
		elseif kind == "string" then
			if not utf8.len(value) then
				plain("Can't convert to JSON")
			end

			return jsonString(value)
		elseif kind == "boolean" then
			return tostring(value)
		elseif kind == "buffer" then
			return '{"m":null,"t":"buffer","base64":"' .. base64(buffer.tostring(value)) .. '"}'
		elseif kind ~= "table" then
			return "null"
		end

		local length = #value

		if depth + (length > 0 and 1 or 2) > 299 and next(value) ~= nil then
			plain("Max lua stack size reached")
		end

		if seen[value] then
			plain("tables cannot be cyclic")
		end

		seen[value] = true
		local out = {}
		local text

		if length > 0 then
			for i = 1, length do
				out[i] = encode(value[i], seen, depth + 1)
			end

			text = "[" .. table.concat(out, ",") .. "]"
		else
			for k, v in pairs(value) do
				out[#out + 1] = jsonString(I.keyName(k)) .. ":" .. encode(v, seen, depth + 2)
			end

			text = next(value) == nil and "[]" or "{" .. table.concat(out, ",") .. "}"
		end

		seen[value] = nil
		return text
	end

	local function engineValue(node)
		local kind = node.t

		if kind == "numeric" then
			if node.v == "nan" then
				return 0 / 0
			elseif node.v == "inf" then
				return math.huge
			elseif node.v == "-inf" then
				return -math.huge
			end

			plain("Unknown numeric value")
		elseif kind == "buffer" then
			local text = node.zbase64 or node.base64

			if type(text) ~= "string" then
				plain("invalid buffer node")
			end

			local ok, data = pcall(methods.Base64Decode, nil, buffer.fromstring(text))

			if not ok then
				plain("invalid base64 data")
			end

			if node.zbase64 then
				local raw, problem = I.zstd(buffer.tostring(data))

				if not raw then
					plain(problem)
				end

				return buffer.fromstring(raw)
			end

			return data
		end

		plain("Unknown engine type")
	end

	local function decode(text)
		local position = 1
		local deep = false

		local function fail()
			plain("Can't parse JSON")
		end

		local function skip()
			position = text:find("[^ \t\r\n]", position) or #text + 1
		end

		local value

		local function stringValue()
			position += 1
			local out = {}

			while true do
				local ch = text:sub(position, position)

				if ch == "" then
					fail()
				elseif ch == '"' then
					position += 1
					return table.concat(out)
				elseif ch == "\\" then
					local nextChar = text:sub(position + 1, position + 1)

					local simple =
						{ ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

					if simple[nextChar] then
						out[#out + 1] = simple[nextChar]
						position += 2
					elseif nextChar == "u" then
						local code = tonumber(text:match("^%x%x%x%x", position + 2) or "", 16) or fail()
						position += 6

						if code >= 0xD800 and code < 0xDC00 then
							local low = tonumber(text:match("^\\u(%x%x%x%x)", position) or "", 16)

							if low and low >= 0xDC00 and low < 0xE000 then
								code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
								position += 6
							end
						end

						if code >= 0xD800 and code < 0xE000 then
							fail()
						end

						out[#out + 1] = utf8.char(code)
					else
						fail()
					end
				else
					if ch:byte() < 32 then
						fail()
					end

					out[#out + 1] = ch
					position += 1
				end
			end
		end

		function value(depth)
			if depth >= 1024 then
				fail()
			end

			skip()
			local ch = text:sub(position, position)

			if ch == '"' then
				return stringValue()
			elseif ch == "{" or ch == "[" then
				local object = ch == "{"
				local close = object and "}" or "]"
				local out = {}
				local index = 0
				local marked = false
				position += 1
				skip()

				if depth >= 400 and text:sub(position, position) ~= close then
					deep = true
				end

				if text:sub(position, position) == close then
					position += 1
					return out
				end

				while true do
					index += 1
					local key = index

					if object then
						skip()

						if text:sub(position, position) ~= '"' then
							fail()
						end

						key = stringValue()
						skip()

						if text:sub(position, position) ~= ":" then
							fail()
						end

						position += 1
					end

					out[key] = value(depth + 1)

					if object and key == "m" and out[key] == nil then
						marked = true
					end

					skip()
					local after = text:sub(position, position)
					position += 1

					if after == close then
						if marked then
							return engineValue(out)
						end

						return out
					elseif after ~= "," then
						fail()
					end
				end
			end

			for word, result in pairs({ ["true"] = true, ["false"] = false }) do
				if text:sub(position, position + #word - 1) == word then
					position += #word
					return result
				end
			end

			if text:sub(position, position + 3) == "null" then
				position += 4
				return nil
			end

			local digits = text:match("^-?%d+%.?%d*[eE]?[+-]?%d*", position)
			local n = digits and tonumber(digits)

			if
				not n
				or n == math.huge
				or n == -math.huge
				or digits:match("^-?0%d")
				or digits:match("%.$")
				or digits:match("%.[eE]")
			then
				fail()
			end

			position += #digits

			if digits == "-0" then
				return 0
			end

			return n
		end

		local result = value(0)
		skip()

		if position <= #text then
			fail()
		end

		if deep then
			plain("WebParser conversion stack overflow")
		end

		return result
	end

	function methods.JSONEncode(_, value)
		return encode(value, {})
	end

	function methods.JSONDecode(_, text)
		if type(text) == "number" then
			text = tostring(text)
		end

		if type(text) ~= "string" then
			plain("Can't parse JSON")
		end

		return decode(text)
	end

	function methods.UrlEncode(_, text)
		return (tostring(text):gsub("[^%w]", function(ch)
			return string.format("%%%02X", ch:byte())
		end))
	end

	local guids = D.Random.new(20260729)

	function methods.GenerateGUID(_, braces)
		local guid = ("xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx"):gsub("[xy]", function(ch)
			return string.format("%x", ch == "x" and guids:NextInteger(0, 15) or guids:NextInteger(8, 11))
		end)

		if braces == false then
			return guid
		end

		return "{" .. guid .. "}"
	end

	for _, name in ipairs({ "GetAsync", "PostAsync", "RequestAsync" }) do
		methods[name] = function(self)
			emit(name .. " " .. nodes[self].ClassName)

			if nodes[self].ClassName == "HttpService" then
				plain("Http requests can only be executed by game server")
			end

			return nil
		end
	end

	local easing = {}
	local BACK = f32(1.70158)

	function easing.Linear(t)
		return t
	end

	function easing.Sine(t)
		return f32(1 - math.cos(t * math.pi / 2))
	end

	function easing.Quad(t)
		return f32(t * t)
	end

	function easing.Cubic(t)
		return f32(t ^ 3)
	end

	function easing.Quart(t)
		return f32(t ^ 4)
	end

	function easing.Quint(t)
		return f32(t ^ 5)
	end

	function easing.Exponential(t)
		return t == 0 and 0 or f32(2 ^ f32(10 * f32(t - 1)))
	end

	function easing.Circular(t)
		return f32(1 - f32(math.sqrt(f32(1 - f32(t * t)))))
	end

	function easing.Back(t)
		return f32(f32(t * t) * f32(f32(f32(BACK + 1) * t) - BACK))
	end

	function easing.Elastic(t)
		if t == 0 or t == 1 then
			return t
		end

		return f32(math.sin(13 * math.pi / 2 * t) * 2 ^ f32(10 * (t - 1)))
	end

	function easing.Bounce(t)
		local u = f32(1 - t)
		local n, d = 7.5625, 2.75
		local out

		if u < 1 / d then
			out = n * u * u
		elseif u < 2 / d then
			u -= 1.5 / d
			out = n * u * u + 0.75
		elseif u < 2.5 / d then
			u -= 2.25 / d
			out = n * u * u + 0.9375
		else
			u -= 2.625 / d
			out = n * u * u + 0.984375
		end

		return f32(1 - out)
	end

	local function ease(t, style, direction)
		local f = easing[style] or easing.Linear
		t = f32(t)

		if direction == "In" then
			return f32(f(t)) + 0
		elseif direction == "Out" then
			return f32(1 - f32(f(f32(1 - t)))) + 0
		end

		if t < 0.5 then
			return f32(f32(f(f32(2 * t))) / 2) + 0
		end

		return f32(1 - f32(f32(f(f32(2 - f32(2 * t)))) / 2))
	end

	local function enumArgument(value, enum, index)
		if value == nil then
			plain("Argument " .. index .. " missing or nil")
		end

		if typeof(value) == "EnumItem" then
			if tostring(value.EnumType) ~= enum then
				plain("Unable to cast " .. tostring(value.EnumType) .. " to " .. enum)
			end

			return value
		end

		for _, entry in ipairs(D.Enum[enum]:GetEnumItems()) do
			if type(value) == "number" and entry.Value == math.floor(value) or entry.Name == value then
				return entry
			end
		end

		plain("Unable to cast " .. I.arguments.castName(value) .. " to " .. enum)
	end

	function methods.GetValue(_, alpha, style, direction)
		alpha = tonumber(alpha) or 0
		style = enumArgument(style, "EasingStyle", 2)
		direction = enumArgument(direction, "EasingDirection", 3)

		if style.Name == "Spring" or style.Name == "Bezier" then
			plain("TweenService:GetValue does not support Enum.EasingStyle.Spring or Enum.EasingStyle.Bezier")
		end

		if alpha ~= alpha then
			return alpha
		end

		return f32(ease(f32(math.clamp(alpha, 0, 1)), style.Name, direction.Name))
	end

	local function between(a, b, t)
		local kind = typeof(a)

		if t == 0 and kind ~= "Color3" then
			return a
		elseif t == 1 and kind ~= "Color3" and kind ~= "number" then
			return b
		end

		if kind == "number" then
			return a + (b - a) * t
		elseif kind == "boolean" then
			return t >= 1 and b or a
		elseif kind == "UDim" then
			return D.UDim.new(a.Scale + (b.Scale - a.Scale) * t, a.Offset + (b.Offset - a.Offset) * t)
		elseif kind == "Vector3" or kind == "Vector2" then
			return a + (b - a) * t
		elseif kind == "Color3" then
			local w = f32(t)

			local function mix(x, y)
				return f32(x + f32(f32(y - x) * w))
			end

			return D.color(mix(a.R, b.R), mix(a.G, b.G), mix(a.B, b.B))
		elseif kind == "CFrame" or kind == "UDim2" then
			return a:Lerp(b, t)
		end

		return t >= 1 and b or a
	end

	local function playback(name)
		return item("PlaybackState", name)
	end

	local function finish(tween, state)
		local node = nodes[tween]
		node.props.PlaybackState = playback(state)
		R.stepping[tween] = nil
		I.raise(tween, "Completed", playback(state))
	end

	local function advance(tween, dt)
		local node = nodes[tween]
		local run = node.run
		local info = run.info

		if not run.target then
			return
		end

		local length = math.max(info.Time, 0)
		local leg = info.Reverses and length * 2 or length
		local delay = math.max(info.DelayTime, 0)
		local styleOf, directionOf = D.data[info].EasingStyle, D.data[info].EasingDirection

		local function write(eased)
			for property, goal in pairs(run.goals) do
				run.target[property] = between(run.from[property], goal, eased)
			end
		end

		local ending = info.Reverses and 0 or 1

		if run.phase == nil then
			run.phase, run.cycle, run.timer, run.play = delay > 0 and "delay" or "play", 0, 0, 0
		end

		if run.phase == "delay" then
			run.timer += dt

			if run.timer < delay then
				return
			end

			run.phase, run.play = "play", 0
		else
			run.play += dt
		end

		if run.play >= leg then
			write(ending)
			run.cycle += 1

			if info.RepeatCount >= 0 and run.cycle > info.RepeatCount then
				finish(tween, "Completed")
				return
			end

			if delay > 0 then
				run.phase, run.timer = "delay", 0
			else
				run.play = leg > 0 and run.play - leg or 0
			end

			return
		end

		local alpha = length > 0 and run.play / length or 1

		if alpha > 1 then
			alpha = math.max(2 - alpha, 0)
		end

		write(
			ease(
				math.clamp(alpha, 0, 1),
				styleOf and styleOf.Name or "Linear",
				directionOf and directionOf.Name or "In"
			)
		)
	end

	local function textInfo(text)
		local trimmed = text:match("^%s*(.-)%s*$")
		local time = trimmed == "" and 1 or tonumber(trimmed) or 0

		return D.makeTweenInfo({
			Time = f32(time),
			DelayTime = 0,
			RepeatCount = 0,
			Reverses = false,
			EasingStyle = false,
			EasingDirection = false,
		})
	end

	table.insert(I.onCreate, function(self, class)
		if class == "Tween" then
			nodes[self].props.TweenInfo = D.makeTweenInfo({
				Time = 1,
				DelayTime = 0,
				RepeatCount = 0,
				Reverses = false,
				EasingStyle = D.enum("EasingStyle", "Quad"),
				EasingDirection = D.enum("EasingDirection", "Out"),
			})
		end
	end)

	function methods.Create(self, instance, info, goals)
		if I.keepMotion and typeof(instance) == "Instance" and type(goals) == "table" and goals.Velocity then
			I.keepMotion(instance)
		end

		if not nodes[self] or nodes[self].ClassName ~= "TweenService" then
			return nil
		end

		if type(info) == "string" then
			if info == "" then
				plain("Unable to cast string to TweenInfo")
			end

			info = textInfo(info)

			if instance ~= nil and next(goals) ~= nil then
				local fields = table.clone(D.data[info])
				fields.EasingStyle = item("EasingStyle", "Linear")
				info = D.makeTweenInfo(fields)
			end
		end

		if instance == nil then
			if next(goals) ~= nil then
				plain("TweenService:Create failed because Instance is null")
			end
		end

		for property, goal in pairs(goals) do
			local ok, current = pcall(function()
				return instance[property]
			end)

			if not ok or type(property) ~= "string" then
				plain(
					"TweenService:Create no property named '"
						.. tostring(property)
						.. "' for object '"
						.. nodes[instance].Name
						.. "'"
				)
			end

			local tweenable = {
				number = true,
				boolean = true,
				CFrame = true,
				Rect = true,
				Color3 = true,
				UDim = true,
				UDim2 = true,
				Vector2 = true,
				Vector2int16 = true,
				Vector3 = true,
			}

			if not tweenable[typeof(current)] and current ~= nil then
				plain(
					"TweenService:Create property named '"
						.. property
						.. "' on object '"
						.. nodes[instance].Name
						.. "' is not a data type that can be tweened"
				)
			end

			if typeof(current) ~= typeof(goal) then
				local meta = nodes[instance].info.types[property]
				local wanted = meta and meta.type or typeof(current)

				plain(
					"TweenService:Create property named '"
						.. property
						.. "' cannot be tweened due to type mismatch (property is a '"
						.. wanted
						.. "', but given type is '"
						.. (type(goal) == "number" and "double" or typeof(goal))
						.. "')"
				)
			end
		end

		local tween = I.create("Tween", "Tween")
		I.set(tween, { Instance = instance, TweenInfo = info, PlaybackState = playback("Begin") })
		nodes[tween].goals = table.clone(goals)

		return tween
	end

	local ASSET_SECONDS = 1

	local function after(self, seconds, callback)
		local node = nodes[self]
		node.token = (node.token or 0) + 1
		local token = node.token

		if seconds then
			R.after(seconds, function()
				if node.token == token then
					callback()
				end
			end)
		end
	end

	local function asset(self, key)
		local id = raw(self, key)
		return id and tostring(id) ~= "" and ASSET_SECONDS or 0
	end

	local function soundId(self)
		return tostring(raw(self, "SoundId") or "")
	end

	local function soundRun(self)
		local speed = raw(self, "PlaybackSpeed") or 1
		local length = asset(self, "SoundId")
		local loops = 0

		local function ended()
			if raw(self, "Looped") then
				loops += 1
				I.raise(self, "DidLoop", soundId(self), loops)
				after(self, length / speed, ended)

				return
			end

			store(self, "Playing", false)
			I.raise(self, "Ended", soundId(self))
		end

		after(self, length > 0 and speed > 0 and length / speed or nil, ended)
	end

	local function soundAt(self)
		local node = nodes[self]
		local at = node.props.TimePosition or 0

		if node.playingSince then
			at += (R.clock() - node.playingSince) * (raw(self, "PlaybackSpeed") or 1)
			local length = asset(self, "SoundId")

			if length > 0 then
				at = raw(self, "Looped") and at % length or math.min(at, length)
			end
		end

		return at
	end

	derive("Sound", "TimePosition", soundAt, function(self, _, value)
		nodes[self].props.TimePosition = value

		if nodes[self].playingSince then
			nodes[self].playingSince = R.clock()
		end
	end)

	local function soundSet(self, playing, event)
		local node = nodes[self]

		if playing then
			node.playingSince = R.clock()
		elseif node.playingSince then
			node.props.TimePosition = soundAt(self)
			node.playingSince = nil
		end

		if event then
			I.raise(self, event, soundId(self))
		end

		store(self, "Playing", playing)

		if playing then
			soundRun(self)
		else
			after(self)
		end
	end

	derive("Sound", "Playing", function(self)
		return raw(self, "Playing") == true
	end, function(self, _, value)
		if value ~= (raw(self, "Playing") == true) then
			soundSet(self, value)
		end
	end)

	derive("Sound", "IsPlaying", function(self)
		return raw(self, "Playing") == true
	end)

	derive("Sound", "IsPaused", function(self)
		return raw(self, "Playing") ~= true
	end)

	derive("Sound", "TimeLength", function(self)
		return asset(self, "SoundId")
	end)

	derive("Sound", "IsLoaded", function(self)
		return asset(self, "SoundId") > 0
	end)

	local function position(self)
		local node = nodes[self]
		local at = node.props.TimePosition or 0

		if not node.since or I.clipSteppable and not I.clipSteppable(self) then
			return at
		end

		at += (R.clock() - node.since) * raw(self, "Speed")
		local length = raw(self, "Length")

		if length > 0 then
			at = raw(self, "Looped") and at % length or math.clamp(at, 0, length)
		end

		return at
	end

	local function rebase(self, at, running)
		nodes[self].props.TimePosition = at
		nodes[self].since = running and R.clock() or nil
	end

	local function trackRun(self)
		local speed = math.abs(raw(self, "Speed"))
		local length = raw(self, "Length")

		local function ended()
			if raw(self, "Looped") then
				I.raise(self, "DidLoop")
				after(self, length / speed, ended)

				return
			end

			rebase(self, 0, false)
			store(self, "IsPlaying", false)
			store(self, "WeightCurrent", 0)
			I.raise(self, "Stopped")
			I.raise(self, "Ended")
		end

		after(self, length > 0 and speed > 0 and length / speed or nil, ended)
	end

	I.trackRun = trackRun

	derive("AnimationTrack", "TimePosition", position, function(self, _, value)
		if I.clipTime then
			value = I.clipTime(self, value)
		end

		rebase(self, value, raw(self, "IsPlaying"))
	end)

	local function trackPlay(self, _, weight, speed)
		rebase(self, 0, true)
		store(self, "Speed", speed or 1)
		store(self, "WeightTarget", weight or 1)
		store(self, "WeightCurrent", weight or 1)
		store(self, "IsPlaying", true)
		trackRun(self)

		if I.clipPlay then
			I.clipPlay(self)
		end

		local animator = nodes[self].animator

		if animator then
			I.raise(animator, "AnimationPlayed", self)
			local holder = nodes[animator].Parent

			if holder and nodes[holder].ClassName == "Humanoid" then
				I.raise(holder, "AnimationPlayed", self)
			end
		end
	end

	I.animatePlay = trackPlay

	function I.animateStop(self, fade)
		if raw(self, "IsPlaying") then
			rebase(self, position(self), false)
			store(self, "IsPlaying", false)
			store(self, "WeightTarget", 0)

			after(self, fade or 0.1, function()
				store(self, "WeightCurrent", 0)
				I.raise(self, "Stopped")
				I.raise(self, "Ended")
			end)
		end
	end

	function methods.Stop(self, fade)
		local class = nodes[self].ClassName

		if class == "AudioPlayer" then
			emit("Stop " .. I.fullName(self))
			store(self, "IsPlaying", false)
		elseif class == "Sound" then
			emit("Stop " .. I.fullName(self))

			if raw(self, "Playing") then
				soundSet(self, false, "Stopped")
			end
		elseif class == "AnimationTrack" then
			emit("Stop " .. I.fullName(self))

			if raw(self, "IsPlaying") then
				rebase(self, position(self), false)
				store(self, "IsPlaying", false)
				store(self, "WeightTarget", 0)

				if I.clipStop and I.clipStop(self, fade) then
					return
				end

				after(self, fade or 0.1, function()
					store(self, "WeightCurrent", 0)
					I.raise(self, "Stopped")
					I.raise(self, "Ended")
				end)
			end
		end
	end

	function methods.Resume(self)
		if nodes[self].ClassName == "Sound" and not raw(self, "Playing") then
			soundSet(self, true, "Resumed")
		end
	end

	function methods.AdjustSpeed(self, speed)
		if nodes[self].since then
			rebase(self, position(self), true)
		end

		store(self, "Speed", speed or 1)

		if raw(self, "IsPlaying") then
			trackRun(self)
		end
	end

	function methods.AdjustWeight(self, weight)
		store(self, "WeightTarget", weight or 1)
		store(self, "WeightCurrent", weight or 1)
	end

	function methods.Play(self, ...)
		local node = nodes[self]

		if node.ClassName ~= "Tween" then
			emit("Play " .. I.fullName(self))

			if node.ClassName == "Sound" then
				soundSet(self, true, "Played")
			elseif node.ClassName == "AnimationTrack" then
				trackPlay(self, ...)
			elseif node.ClassName == "AudioPlayer" then
				store(self, "IsPlaying", true)
			end

			return
		end

		local run = node.run

		if not run or node.props.PlaybackState.Name ~= "Paused" then
			run = {
				elapsed = 0,
				info = node.props.TweenInfo,
				target = node.props.Instance,
				goals = node.goals,
				from = {},
			}

			for property in pairs(run.goals) do
				run.from[property] = run.target[property]
			end

			node.run = run
		end

		node.props.PlaybackState = playback("Playing")
		local target = node.props.Instance

		if target and target ~= node then
			for other in pairs(R.stepping) do
				local otherNode = nodes[other]

				if
					other ~= self
					and otherNode
					and otherNode.ClassName == "Tween"
					and otherNode.props.Instance == target
				then
					for property in pairs(node.goals) do
						if otherNode.goals[property] ~= nil then
							finish(other, "Cancelled")
							otherNode.run = nil

							break
						end
					end
				end
			end
		end

		R.stepping[self] = advance
	end

	function methods.Pause(self)
		local node = nodes[self]

		if node.ClassName == "Sound" then
			if raw(self, "Playing") then
				soundSet(self, false, "Paused")
			end

			return
		end

		if R.stepping[self] then
			R.stepping[self] = nil
			node.props.PlaybackState = playback("Paused")
		end
	end

	function methods.Cancel(self)
		local node = nodes[self]

		if node.ClassName == "AudioPlayer" then
			return true
		elseif node.ClassName ~= "Tween" then
			return
		end

		local state = raw(self, "PlaybackState")

		if R.stepping[self] or (state and state.Name == "Paused") then
			finish(self, "Cancelled")
			node.run = nil
		end
	end

	local function guiTween(self, goals, direction, style, seconds, override, callback)
		local node = nodes[self]
		local running = node.guiTween

		if running and not running.done then
			if not override then
				return false
			end

			running.done = true
			R.stepping[running.key] = nil

			if running.callback then
				R.run(coroutine.create(running.callback), item("TweenStatus", "Canceled"))
			end
		end

		local run = {
			key = {},
			elapsed = 0,
			from = {},
			goals = goals,
			callback = callback,
			time = tonumber(seconds) or 1,
			style = (style or item("EasingStyle", "Quad")).Name,
			direction = (direction or item("EasingDirection", "Out")).Name,
		}

		for key in pairs(goals) do
			run.from[key] = raw(self, key)
		end

		node.guiTween = run

		R.stepping[run.key] = function(_, dt)
			run.elapsed += dt
			local alpha = run.time > 0 and math.clamp(run.elapsed / run.time, 0, 1) or 1
			local eased = ease(alpha, run.style, run.direction)

			for key, goal in pairs(run.goals) do
				self[key] = alpha >= 1 and goal or run.from[key]:Lerp(goal, eased)
			end

			if alpha >= 1 then
				run.done = true
				R.stepping[run.key] = nil

				if run.callback then
					R.run(coroutine.create(run.callback), item("TweenStatus", "Completed"))
				end
			end
		end

		return true
	end

	local function tweenable(self, method, style)
		local name = typeof(style) == "EnumItem" and style.Name or type(style) == "string" and style

		if type(style) == "number" then
			name = style == 11 and "Spring" or style == 12 and "Bezier"

			for _, found in ipairs(D.Enum.EasingStyle:GetEnumItems()) do
				if found.Value == style then
					name = found.Name
				end
			end
		end

		if name == "Spring" or name == "Bezier" then
			plain("GuiObject:" .. method .. " does not support Enum.EasingStyle.Spring or Enum.EasingStyle.Bezier")
		end

		if not self:IsDescendantOf(I.game) then
			plain("Can only tween objects in the workspace")
		end
	end

	local function udim(value)
		return type(value) == "string" and I.arguments.udim2Text(value) or value
	end

	function methods.InsertMarkerAtTime(self, time, value)
		local node = nodes[self]
		node.markers = node.markers or {}
		local at = D.f32(time)

		for index, marker in ipairs(node.markers) do
			if marker.Time == at then
				marker.Value = value
				return
			elseif marker.Time > at then
				table.insert(node.markers, index, { Time = at, Value = value })
				return
			end
		end

		table.insert(node.markers, { Time = at, Value = value })
	end

	function methods.GetMarkers(self)
		local out = {}

		for index, marker in ipairs(nodes[self].markers or {}) do
			out[index] = { Time = marker.Time, Value = marker.Value }
		end

		return out
	end

	function methods.GetMarkerAtIndex(self, index)
		local marker = (nodes[self].markers or {})[index]
		return marker and { Time = marker.Time, Value = marker.Value } or nil
	end

	function methods.RemoveMarkerAtIndex(self, index)
		table.remove(nodes[self].markers or {}, index)
	end

	for _, row in ipairs({
		{ "ParticleEmitter", "TimeScale", 0, 1 },
		{ "ParticleEmitter2D", "TimeScale", 0, 1 },
		{ "ParticleEmitter2D", "Brightness", 0, 10000 },
		{ "ParticleEmitter2D", "Blend", 0, 1 },
		{ "ParticleEmitter2D", "FlipbookSizeX", 1, 64 },
		{ "ParticleEmitter2D", "FlipbookSizeY", 1, 64 },
		{ "UIBlur", "Transparency", 0, 1 },
	}) do
		local class, name, low, high = row[1], row[2], row[3], row[4]

		derive(class, name, function(self)
			return raw(self, name)
		end, function(self, _, value)
			I.store(self, name, math.clamp(value, low, high))
		end)
	end

	derive("InputBinding", "Deadzone", function(self)
		return raw(self, "Deadzone")
	end, function(self, _, value)
		I.store(self, "Deadzone", D.NumberRange.new(math.clamp(value.Min, 0, 1), math.clamp(value.Max, 0, 1)))
	end)

	derive("GuiService", "CoreGuiNavigationEnabled", function()
		return true
	end, function() end)

	derive("Players", "PreferredPlayers", function()
		return R.headless and 1 or 30
	end)

	derive("Players", "preferredPlayers", function()
		return R.headless and 1 or 30
	end)

	derive("UIPageLayout", "EasingStyle", function(self)
		return raw(self, "EasingStyle")
	end, function(self, _, value)
		if value.Name ~= "Spring" and value.Name ~= "Bezier" then
			I.store(self, "EasingStyle", value)
		end
	end)

	for _, name in ipairs({ "ProjectionType", "OrthographicMode", "OrthographicSize", "ViewStretch" }) do
		derive("Camera", name, function(self)
			return raw(self, name)
		end, function() end)
	end

	function methods.TweenPosition(self, position, direction, style, seconds, override, callback)
		tweenable(self, "TweenPosition", style)
		position = udim(position)

		return guiTween(self, { Position = position }, direction, style, seconds, override, callback)
	end

	function methods.TweenSize(self, size, direction, style, seconds, override, callback)
		tweenable(self, "TweenSize", style)
		size = udim(size)

		return guiTween(self, { Size = size }, direction, style, seconds, override, callback)
	end

	function methods.TweenSizeAndPosition(self, size, position, direction, style, seconds, override, callback)
		tweenable(self, "TweenSizeAndPosition", style)
		size, position = udim(size), udim(position)

		return guiTween(self, { Size = size, Position = position }, direction, style, seconds, override, callback)
	end

	function methods.GetPhysicsThrottling()
		return 100
	end

	function methods.AddItem(_, instance, seconds)
		if instance == nil then
			return
		end

		if seconds and seconds <= 0 then
			I.methods.Destroy(instance)
			return
		end

		R.after(seconds or 10, function()
			I.methods.Destroy(instance)
		end)
	end

	function methods.Kick(self, message)
		send("Kick", I.fullName(self), message)
	end

	function methods.DistanceFromCharacter(self, point)
		local character = raw(self, "Character")
		local root = character and character:FindFirstChild("HumanoidRootPart")

		return root and (root.Position - point).Magnitude or 0
	end

	function methods.GetJoinData()
		return {}
	end

	function methods.GetPlayer(self)
		return nodes[self].ClassName == "ClientReplicator" and I.localPlayer or nil
	end

	function methods.HasAppearanceLoaded()
		return true
	end

	local function group(answer)
		return function(_, ...)
			local id = ...

			if id == nil then
				plain("Argument 1 missing or nil")
			end

			if tonumber(id) == nil or type(id) == "string" and not id:match("^%s*%-?%d+%s*$") then
				plain("Unable to cast " .. (type(id) == "table" and "Array" or I.arguments.castName(id)) .. " to int64")
			end

			if not coroutine.isyieldable() then
				plain("thread is not yieldable")
			end

			return answer
		end
	end

	methods.IsInGroup = group(false)
	methods.IsInGroupAsync = methods.IsInGroup
	methods.GetRankInGroup = group(0)
	methods.GetRankInGroupAsync = methods.GetRankInGroup
	methods.GetRoleInGroup = group("Guest")
	methods.GetRoleInGroupAsync = methods.GetRoleInGroup

	function methods.IsFriendsWith(_, id)
		if id == nil then
			error("Argument 1 missing or nil", 0)
		end

		return false
	end

	methods.IsFriendsWithAsync = methods.IsFriendsWith

	function methods.GetFriendsOnline()
		return {}
	end

	methods.GetFriendsOnlineAsync = methods.GetFriendsOnline

	function methods.GetPlayerByUserId(_, ...)
		local id = ...

		if id == nil then
			plain("Argument 1 missing or nil")
		end

		local number = type(id) == "number" and id
			or type(id) == "boolean" and (id and 1 or 0)
			or type(id) == "string" and tonumber(id)

		if not number then
			plain("Unable to cast " .. I.arguments.castName(id) .. " to User")
		end

		return number == I.localPlayer.UserId and I.localPlayer or nil
	end

	local actions, bindSerial = {}, 0
	I.actions = actions

	local function stack()
		local list = {}

		for _, entry in pairs(actions) do
			list[#list + 1] = entry
		end

		table.sort(list, function(a, b)
			if a.priority ~= b.priority then
				return a.priority < b.priority
			end

			return a.serial < b.serial
		end)

		return list
	end

	I.actionStack = stack

	local function newInput(kind, state, key)
		local input = I.create("InputObject", "InputObject")

		I.set(input, {
			UserInputType = item("UserInputType", kind or "None"),
			UserInputState = item("UserInputState", state or "Cancel"),
			KeyCode = item("KeyCode", key or "None"),
			Position = v3(0, 0, 0),
			Delta = v3(0, 0, 0),
		})

		return input
	end

	I.newInput = newInput

	local function callHandler(entry, state, input)
		if type(entry.fn) ~= "function" then
			return nil
		end

		local co = coroutine.create(entry.fn)
		local ok, err, result = R.run(co, entry.name, item("UserInputState", state), input)

		if ok == false then
			local message = type(err) == "string" and err or ""
			R.logged("MessageError", "ContextActionService: Unexpected error while invoking callback: " .. message)
		end

		return result
	end

	I.callAction = callHandler

	local function cancel(entry)
		callHandler(entry, "Cancel", newInput())
	end

	local gamepadKeys = {}

	for name in
		("ButtonX ButtonY ButtonA ButtonB ButtonR1 ButtonL1 ButtonR2 ButtonL2 ButtonR3 ButtonL3 ButtonStart ButtonSelect DPadLeft DPadRight DPadUp DPadDown Thumbstick1 Thumbstick2 ButtonCenter ButtonBack ButtonUp ButtonDown ButtonLeft ButtonRight"):gmatch(
			"%S+"
		)
	do
		gamepadKeys[name] = true
	end

	local playerKeys = {
		W = "CharacterForward",
		Up = "CharacterForward",
		S = "CharacterBackward",
		Down = "CharacterBackward",
		A = "CharacterLeft",
		D = "CharacterRight",
		Space = "CharacterJump",
	}

	local function keyMeets(key, other)
		local enum = other.EnumType

		if enum == D.Enum.UserInputType then
			if gamepadKeys[key.Name] then
				return other.Name:match("^Gamepad%d$") ~= nil
			end

			return other.Name == "Keyboard"
		elseif enum == D.Enum.PlayerActions then
			return playerKeys[key.Name] == other.Name
		end

		return false
	end

	local function sameInput(a, b)
		if a == b then
			return true
		end

		if typeof(a) ~= "EnumItem" or typeof(b) ~= "EnumItem" then
			return false
		end

		if a.EnumType == D.Enum.KeyCode and b.EnumType ~= D.Enum.KeyCode then
			return keyMeets(a, b)
		elseif b.EnumType == D.Enum.KeyCode and a.EnumType ~= D.Enum.KeyCode then
			return keyMeets(b, a)
		end

		return false
	end

	I.sameInput = sameInput

	local function holder(input)
		local list = stack()

		for i = #list, 1, -1 do
			for _, other in ipairs(list[i].inputs) do
				if sameInput(other, input) then
					return list[i]
				end
			end
		end

		return nil
	end

	local function validInput(input)
		local kind = typeof(input)

		return kind == "string"
			or (
				kind == "EnumItem"
				and (
					input.EnumType == D.Enum.KeyCode
					or input.EnumType == D.Enum.UserInputType
					or input.EnumType == D.Enum.PlayerActions
				)
			)
	end

	local function round32(n)
		local r = n >= 0 and math.floor(n + 0.5) or -math.floor(-n + 0.5)

		if r ~= r or r >= 2 ^ 31 or r < -2 ^ 31 then
			return -2147483648
		end

		return r
	end

	local function bind(n, name, fn, touch, priority, prioritised, ...)
		local last = prioritised and 4 or 3

		if n < last then
			plain("Argument " .. last .. " missing or nil")
		end

		if name == "" then
			plain("ContextActionService:BindAction called with an empty actionName")
		end

		local inputs = prioritised and { ... } or { priority, ... }
		local count = n - last

		if name == nil then
			plain("Argument 1 missing or nil")
		end

		if fn == nil then
			plain("Argument 2 missing or nil")
		end

		if type(fn) ~= "function" and I.arguments.castName(fn) ~= "null" then
			plain("Unable to cast " .. I.arguments.castName(fn) .. " to Function")
		end

		if touch == nil then
			plain("Argument 3 missing or nil")
		end

		if
			type(touch) ~= "boolean"
			and type(touch) ~= "number"
			and not (type(touch) == "string" and (touch:lower() == "true" or touch:lower() == "false"))
		then
			plain("Unable to cast " .. I.arguments.castName(touch) .. " to bool")
		end

		if type(name) ~= "string" then
			if type(name) ~= "number" then
				R.engineWarn("argument #1 expects a string, but " .. typeof(name) .. " was passed")
			end

			name = I.arguments.asText(name)
		end

		local level = prioritised and priority or 2000

		for index = 1, count do
			local input = inputs[index]

			if not validInput(input) then
				plain(
					"ContextActionService:BindAction called with an invalid hotkey (should be either Enum.KeyCode, Enum.UserInputType or string)"
				)
			end

			local top = holder(input)

			if top then
				cancel(top)
			end
		end

		emit("BindAction " .. R.show(name))
		local old = actions[name]

		if old then
			actions[name] = nil
			cancel(old)
		end

		local kept = {}

		for index = 1, count do
			kept[index] = inputs[index]
		end

		local touchOn = touch

		if type(touchOn) == "string" then
			touchOn = touchOn:lower() == "true"
		elseif type(touchOn) == "number" then
			touchOn = touchOn ~= 0
		end

		bindSerial += 1

		actions[name] = {
			name = name,
			fn = fn,
			inputs = kept,
			touch = touchOn == true,
			priority = level,
			serial = bindSerial,
			texts = {},
		}
	end

	function methods.BindAction(self, ...)
		local name, fn, touch, first = ...
		bind(select("#", ...), name, fn, touch, first, false, select(5, ...))
	end

	function methods.BindActionToInputTypes(self, ...)
		methods.BindAction(self, ...)
	end

	function methods.BindActionAtPriority(self, ...)
		local name, fn, touch, priority = ...

		if select("#", ...) >= 4 then
			if priority == nil then
				plain("Argument 4 missing or nil")
			end

			if type(priority) ~= "number" and type(priority) ~= "boolean" and not tonumber(priority) then
				plain("Unable to cast " .. I.arguments.castName(priority) .. " to int")
			end

			priority = round32(tonumber(priority) or (priority and 1 or 0))
		end

		bind(select("#", ...), name, fn, touch, priority, true, select(5, ...))
	end

	function methods.UnbindAction(_, name)
		local entry = actions[name]

		if entry then
			actions[name] = nil
			cancel(entry)
		end
	end

	function methods.UnbindAllActions()
		table.clear(actions)
	end

	local function info(entry)
		if not entry then
			return {}
		end

		local out = { priorityLevel = entry.priority }

		for index, other in ipairs(stack()) do
			if other == entry then
				out.stackOrder = index
			end
		end

		if entry.touch then
			out.createTouchButton = true
		end

		if #entry.inputs > 0 then
			out.inputTypes = table.clone(entry.inputs)
		end

		for key, value in pairs(entry.texts) do
			out[key] = value
		end

		return out
	end

	function methods.GetBoundActionInfo(_, name)
		return info(actions[name])
	end

	methods.bindAction = function(self, ...)
		return methods.BindAction(self, ...)
	end

	methods.unbindAction = function(self, ...)
		return methods.UnbindAction(self, ...)
	end

	methods.bindActionToInputTypes = function(self, ...)
		return methods.BindActionToInputTypes(self, ...)
	end

	function methods.GetAllBoundActionInfo()
		local out = {}

		for name, entry in pairs(actions) do
			out[name] = info(entry)
		end

		return out
	end

	for method, key in pairs({ SetTitle = "title", SetDescription = "description", SetImage = "image" }) do
		methods[method] = function(_, name, text)
			local entry = actions[name]

			if entry then
				entry.texts[key] = text ~= "" and text or nil
			else
				R.engineWarn("ContextActionService could not find the function passed in, doing nothing.")
			end
		end
	end

	function methods.SetPosition(_, name)
		if not actions[name] then
			R.engineWarn("ContextActionService could not find the function passed in, doing nothing.")
		end
	end

	function methods.GetButton(_, name)
		if name == nil then
			plain("Argument 1 missing or nil")
		end

		if not actions[name] then
			R.engineWarn("ContextActionService could not find the function passed in, doing nothing.")
		end

		return nil
	end
	do
		local spec = api.signatures.ContextActionService and api.signatures.ContextActionService.GetButton

		if spec and spec.params[1] then
			spec.params[1].kind = "Variant"
		end
	end

	local activations = {}

	function methods.BindActivate(_, kind, ...)
		if kind.Name == "None" then
			plain(
				"ContextActionService:BindActivate called with Enum.UserInputType.None, must be some other input type."
			)
		end

		for i = 1, select("#", ...) do
			local key = select(i, ...)

			if typeof(key) ~= "EnumItem" or key.EnumType ~= D.Enum.KeyCode then
				plain("ContextActionService:BindActivate called with an invalid keyCode (should be Enum.KeyCode)")
			end
		end

		activations[kind] = { ... }
	end

	function methods.UnbindActivate(_, kind)
		if kind.Name == "None" then
			plain(
				"ContextActionService:UnbindActivate called with Enum.UserInputType.None, must be some other input type."
			)
		end

		activations[kind] = nil
	end

	local function serverOnly()
		plain("Must only be called from server scripts")
	end

	methods.FilterStringAsync = function(self, text, from, to)
		if nodes[self].ClassName == "TextService" then
			serverOnly()
		end

		local ends = { from, to }

		for index = 1, 2 do
			local player = ends[index]

			if player == nil then
				plain("Argument " .. (index + 1) .. " missing or nil")
			end

			if nodes[player].ClassName ~= "Player" then
				plain("Argument " .. (index + 1) .. " is invalid: expected 'Player' instance type")
			end
		end

		if not I.chatWarned then
			I.chatWarned = true

			R.logged(
				"MessageWarning",
				"Calling Chat:FilterStringAsync or Chat:FilterStringForBroadcast from LocalScripts is deprecated and will be disabled in the future. Text filtering should be done from server-side Scripts. For more info see: https://devforum.roblox.com/t/deprecating-text-filtering-from-localscripts/46403"
			)
		end

		return text
	end

	methods.FilterAndTranslateStringAsync = serverOnly

	function methods.FilterStringForBroadcast(_, text, from)
		if from == nil then
			plain("Argument 2 missing or nil")
		end

		if nodes[from].ClassName ~= "Player" then
			plain("Argument 2 is invalid: expected 'Player' instance type")
		end

		if not I.chatWarned then
			I.chatWarned = true

			R.logged(
				"MessageWarning",
				"Calling Chat:FilterStringAsync or Chat:FilterStringForBroadcast from LocalScripts is deprecated and will be disabled in the future. Text filtering should be done from server-side Scripts. For more info see: https://devforum.roblox.com/t/deprecating-text-filtering-from-localscripts/46403"
			)
		end

		return text
	end

	function methods.FilterStringForPlayerAsync(_, text, player)
		if player == nil then
			plain("Argument 2 missing or nil")
		end

		if nodes[player].ClassName ~= "Player" then
			plain("Argument 2 is invalid: expected 'Player' instance type")
		end

		R.logged(
			"MessageError",
			"Chat:FilterStringForPlayer is deprecated. Move to FilterStringAsync or FilterStringForBroadcast depending on your use case."
		)

		plain("ChatService:FilterString called on a client, only works from server.")
	end

	function methods.GetLocalPlayerTeleportData()
		return nil
	end

	methods.filterStringAsync = function(self, ...)
		return methods.FilterStringAsync(self, ...)
	end

	methods.filterStringForBroadcast = function(self, ...)
		return methods.FilterStringForBroadcast(self, ...)
	end

	function methods.IsLoaded()
		return true
	end

	function methods.IsClient()
		return true
	end

	function methods.IsServer()
		return false
	end

	function methods.IsStudio()
		return R.headless == true
	end

	function methods.IsRunning()
		return true
	end

	function methods.IsRunMode()
		return false
	end

	function methods.IsEdit()
		plain("The current thread cannot call 'IsEdit' (lacking capability PluginOrOpenCloud)")
	end

	function methods.GetServerTimeNow()
		return R.epoch + R.wall()
	end

	derive("Workspace", "DistributedGameTime", function()
		return R.gameTime or 0
	end, function(self, _, value)
		R.gameTime = value
		I.changed(self, "DistributedGameTime", value)
	end)

	derive("Player", "LocaleId", function(self)
		return R.headless and "" or raw(self, "LocaleId")
	end)

	derive("Player", "userId", function(self)
		return self.UserId
	end)

	derive("Debris", "maxItems", function(self)
		return self.MaxItems
	end)

	derive("DataModel", "Workspace", function()
		return I.service("Workspace")
	end)

	derive("DataModel", "workspace", function()
		return I.service("Workspace")
	end)

	local function teamOf(player)
		return raw(player, "Team")
	end

	local function teamList()
		local teams = I.existingService("Teams")
		local out = {}

		if teams then
			for _, other in ipairs(nodes[teams].children) do
				if nodes[other].ClassName == "Team" then
					out[#out + 1] = other
				end
			end
		end

		return out
	end

	local function joinTeam(player, team)
		local old = teamOf(player)

		if old == team then
			return
		end

		if old and nodes[old] then
			I.raise(old, "PlayerRemoved", player)
		end

		if team then
			I.raise(team, "PlayerAdded", player)
		end

		store(player, "Team", team)
	end

	local function refreshTeam(player)
		if raw(player, "Neutral") then
			joinTeam(player, nil)
			return
		end

		local color = raw(player, "TeamColor")
		local current = teamOf(player)
		local teams = I.existingService("Teams")

		if current and nodes[current].Parent == teams and raw(current, "TeamColor") == color then
			return
		end

		for _, team in ipairs(teamList()) do
			if raw(team, "TeamColor") == color then
				joinTeam(player, team)
				return
			end
		end

		joinTeam(player, nil)
	end

	I.refreshTeam = refreshTeam

	derive("Player", "Team", function(self)
		return teamOf(self)
	end, function(self, _, value)
		if value ~= nil then
			if not nodes[value] then
				plain("Unable to assign property Team. Team expected, got " .. typeof(value))
			end

			if nodes[value].ClassName ~= "Team" then
				plain("Expected Team got " .. nodes[value].ClassName .. " for Player.Team.")
			end

			store(self, "TeamColor", raw(value, "TeamColor"))
			store(self, "Neutral", false)
		else
			store(self, "Neutral", true)
		end

		joinTeam(self, value)
	end)

	derive("Player", "TeamColor", nil, function(self, _, value)
		if typeof(value) ~= "BrickColor" then
			plain("Unable to assign property TeamColor. BrickColor expected, got " .. typeof(value))
		end

		store(self, "TeamColor", value)
		refreshTeam(self)
	end)

	derive("Player", "Neutral", nil, function(self, _, value)
		store(self, "Neutral", not not value)
		refreshTeam(self)
	end)

	derive("Team", "TeamColor", nil, function(self, _, value)
		store(self, "TeamColor", value)

		if I.localPlayer then
			refreshTeam(I.localPlayer)
		end
	end)

	I.onMoved[#I.onMoved + 1] = function(below)
		local player = I.localPlayer

		if not player then
			return
		end

		for _, item in ipairs(below) do
			if nodes[item].ClassName == "Team" then
				refreshTeam(player)
				return
			end
		end
	end

	function methods.GetTeams(self)
		if nodes[self].ClassName ~= "Teams" then
			plain("GetTeams is not a valid member of " .. nodes[self].ClassName)
		end

		return teamList()
	end

	function methods.GetPlayers(self)
		if nodes[self].ClassName == "Team" then
			local player = I.localPlayer
			return (player and teamOf(player) == self) and { player } or {}
		end

		return { I.localPlayer }
	end

	function methods.GetPlayerFromCharacter(_, model)
		return model ~= nil and model == I.localPlayer.Character and I.localPlayer or nil
	end

	function methods.GetNetworkPing()
		return 0.05
	end

	function methods.GetMouseDelta()
		return D.vec2(0, 0)
	end

	function methods.IsGamepadButtonDown()
		return false
	end

	function methods.GetConnectedGamepads()
		return {}
	end

	function methods.IsVoiceEnabledForUserIdAsync()
		return true
	end

	function methods.GetLastInputType()
		return item("UserInputType", "MouseMovement")
	end

	function methods.GetPlatform()
		return item("Platform", "Windows")
	end

	function methods.BindToRenderStep(_, name, priority, fn)
		emit("BindToRenderStep " .. R.show(name) .. " " .. tostring(priority))
		R.bindRender(name, priority, fn)
	end

	function methods.UnbindFromRenderStep(_, name)
		R.unbindRender(name)
	end

	function methods.BindToClose() end

	function methods.GetFocused()
		return false
	end

	local registered = {}

	for _, name in ipairs({
		"SendNotification",
		"ResetButtonCallback",
		"TopbarEnabled",
		"ChatMakeSystemMessage",
		"ChatWindowPosition",
		"ChatWindowSize",
		"ChatBarDisabled",
		"ChatActive",
		"PointsNotificationsActive",
		"BadgesNotificationsActive",
		"GetBlockedUserIds",
		"PlayerBlockedEvent",
		"PlayerUnblockedEvent",
		"PlayerMutedEvent",
		"PlayerUnmutedEvent",
		"PlayerFriendedEvent",
		"PlayerUnfriendedEvent",
		"DevConsoleVisible",
		"AvatarContextMenuEnabled",
		"VREnableControllerModels",
		"VRLaserPointerMode",
		"CoreGuiChatConnections",
		"AvatarContextMenuTheme",
		"AvatarContextMenuTarget",
		"AddAvatarContextMenuOption",
		"RemoveAvatarContextMenuOption",
		"PromptSendFriendRequest",
		"PromptUnfriend",
		"PromptBlockPlayer",
		"PromptUnblockPlayer",
		"EmotesMenuOpen",
		"VRRotationIntensity",
	}) do
		registered[name] = true
	end

	local function checkValue(value, seen, depth)
		if type(value) ~= "table" then
			return
		end

		if seen[value] then
			plain("tables cannot be cyclic")
		end

		if depth > 150 then
			plain("Max lua stack size reached")
		end

		seen[value] = true

		for key, inner in pairs(value) do
			if type(key) ~= "string" and type(key) ~= "number" and typeof(key) ~= "Instance" then
				plain("Invalid table key type used")
			end

			checkValue(inner, seen, depth + 1)
		end

		seen[value] = nil
	end

	local function coreName(method, name)
		if name == nil then
			plain("Argument 1 missing or nil")
		end

		if type(name) == "boolean" or type(name) == "table" then
			R.engineWarn("argument #1 expects a string, but " .. type(name) .. " was passed")
		end

		local text = type(name) == "table" and "{}" or tostring(name)

		if R.headless or not registered[text] then
			plain(method .. ": " .. text .. " has not been registered by the CoreScripts")
		end

		return text
	end

	function methods.SetCore(_, ...)
		local name, value = ...
		checkValue(value, {}, 0)
		emit("SetCore " .. coreName("SetCore", name))
	end

	local coreHidden = {}

	local coreNames = {
		"PlayerList",
		"Health",
		"Backpack",
		"Chat",
		"All",
		"EmotesMenu",
		"SelfView",
		"Captures",
		"AvatarSwitcher",
		"ExperienceShop",
	}

	local function coreType(...)
		local kind = ...

		if kind == nil then
			plain("Argument 1 missing or nil")
		end

		local found

		for _, name in ipairs(coreNames) do
			local one = item("CoreGuiType", name)

			if kind == one or kind == name or kind == one.Value then
				found = one
			end
		end

		if not found then
			plain("Unable to cast " .. I.arguments.castName(kind) .. " to CoreGuiType")
		end

		return found
	end

	function methods.SetCoreGuiEnabled(_, ...)
		local kind = coreType(...)
		local enabled = select(2, ...)
		emit("SetCoreGuiEnabled " .. tostring(kind) .. " " .. tostring(enabled))

		if enabled == nil then
			plain("Argument 2 missing or nil")
		end

		if type(enabled) == "string" then
			plain("Unable to cast string to bool")
		end

		local off = enabled == false or enabled == 0

		if kind.Name == "All" then
			for _, name in ipairs(coreNames) do
				coreHidden[name] = off or nil
			end
		else
			coreHidden[kind.Name] = off or nil
		end
	end

	function methods.GetCore(_, ...)
		local name = coreName("GetCore", ...)
		emit("GetCore " .. name)

		if name == "PointsNotificationsActive" or name == "BadgesNotificationsActive" or name == "TopbarEnabled" then
			return true
		elseif name == "GetBlockedUserIds" then
			return {}
		end

		return nil
	end

	function methods.GetCoreGuiEnabled(_, ...)
		local kind = coreType(...)

		if kind.Name == "All" then
			return next(coreHidden) == nil
		end

		return not coreHidden[kind.Name]
	end

	function methods.PreloadAsync() end

	function methods.GetTotalMemoryUsageMb()
		return 900
	end

	function methods.GetLogHistory()
		return table.clone(R.history)
	end

	local function templateValue(v)
		local kind = typeof(v)

		if kind == "number" then
			if v == math.floor(v) and math.abs(v) < 1e21 then
				return string.format("%.0f", v)
			end

			return string.format("%.16g", v)
		elseif kind == "string" then
			return v
		elseif kind == "Instance" or kind == "BrickColor" then
			return v.Name
		end

		return tostring(v)
	end

	local function fillTemplate(template, context)
		local out, i, n = {}, 1, #template

		while i <= n do
			local ch, nextCh = string.sub(template, i, i), string.sub(template, i + 1, i + 1)

			if (ch == "{" or ch == "}") and nextCh == ch then
				table.insert(out, ch)
				i = i + 2
			elseif ch == "{" and string.find(template, "}", i + 1, true) then
				local close = string.find(template, "}", i + 1, true)
				local key = string.sub(template, i + 1, close - 1)
				local value = context[key]
				table.insert(out, value ~= nil and templateValue(value) or ("{" .. key .. "}"))
				i = close + 1
			else
				table.insert(out, ch)
				i = i + 1
			end
		end

		return table.concat(out)
	end

	local messageTypes = { [0] = "MessageOutput", "MessageInfo", "MessageWarning", "MessageError" }

	local function contextForEvent(context)
		local out = {}
		local mixed = false

		for key in pairs(context) do
			mixed = mixed or type(key) ~= "string"
		end

		for key, value in pairs(context) do
			if type(key) == "boolean" then
				continue
			end

			if mixed and type(value) ~= "string" and type(value) ~= "number" and type(value) ~= "boolean" then
				value = tostring(value)
			elseif typeof(value) == "Instance" then
				value = value:GetFullName()
			elseif
				type(value) == "function"
				or type(value) == "thread"
				or (type(value) == "table" and getmetatable(value) == nil)
			then
				value = tostring(value)
			end

			local name = key

			if type(key) == "number" then
				name = tostring(
					key >= -2147483648 and key <= 2147483647 and (key >= 0 and math.floor(key) or math.ceil(key))
						or -2147483648
				)
			end

			if type(key) == "string" then
				out[key] = value
			elseif out[name] == nil then
				out[name] = value
			end
		end

		return out
	end

	local function logText(kind, message, context)
		local text = type(message) == "string" and message or tostring(message)

		if type(context) == "table" then
			local filled = fillTemplate(text, context)
			R.logged(kind, filled, contextForEvent(context))

			return filled, context
		end

		R.logged(kind, text, {})
		return text, {}
	end

	local function needMessage(message, index)
		if message == nil then
			plain("Argument " .. index .. " missing or nil")
		end
	end

	local function messageType(kind)
		if kind == nil then
			plain("Argument 2 missing or nil")
		end

		if typeof(kind) == "EnumItem" then
			if string.match(tostring(kind), "^Enum%.MessageType%.") then
				return kind.Name
			end
		elseif type(kind) == "number" and messageTypes[kind] then
			return messageTypes[kind]
		elseif type(kind) == "string" then
			for _, name in messageTypes do
				if name == kind then
					return kind
				end
			end
		end

		plain("Unable to cast " .. I.arguments.castName(kind) .. " to MessageType")
	end

	function methods.Output(self, message, context)
		needMessage(message, 2)
		logText("MessageOutput", message, context)
	end

	function methods.Info(self, message, context)
		needMessage(message, 2)
		logText("MessageInfo", message, context)
	end

	function methods.Warn(self, message, context)
		needMessage(message, 2)
		logText("MessageWarning", message, context)
	end

	function methods.Error(self, message, context)
		needMessage(message, 2)
		local text = type(message) == "string" and message or tostring(message)
		local filled, ctx = logText("MessageError", message, context)
		local frames = R.stack()
		local stack = #frames > 0 and "Stack Begin\n" .. table.concat(frames, "\n") .. "\nStack End" or ""

		local thrown = setmetatable(
			{ message = filled, template = text, context = contextForEvent(ctx), stack = stack },
			{
				__tostring = function(t)
					local m = t.message
					return (type(m) == "string" or type(m) == "number") and tostring(m) or "Error occurred"
				end,
			}
		)

		R.thrown = R.thrown or setmetatable({}, { __mode = "k" })
		R.thrown[thrown] = true
		error(thrown, 0)
	end

	function methods.Log(self, kind, message, context)
		local name = messageType(kind)
		needMessage(message, 3)

		if name == "MessageError" then
			return methods.Error(self, message, context)
		end

		logText(name, message, context)
	end

	function methods.GetMarkerReachedSignal(self, name)
		return I.signal(self, "marker " .. tostring(name))
	end

	local function animatorOf(self)
		if nodes[self].ClassName ~= "Humanoid" then
			return self
		end

		for _, child in ipairs(nodes[self].children) do
			if nodes[child].ClassName == "Animator" then
				return child
			end
		end

		return self
	end

	function methods.LoadAnimation(self, animation)
		local node = nodes[animatorOf(self)]
		node.tracks = node.tracks or {}
		local track = I.create("AnimationTrack", "Animation")
		local id = animation and raw(animation, "AnimationId")

		I.set(track, {
			Animation = animation,
			IsPlaying = false,
			Length = id and tostring(id) ~= "" and 1 or 0,
			Looped = false,
			Priority = item("AnimationPriority", "Core"),
			Speed = 1,
			TimePosition = 0,
			WeightCurrent = 0,
			WeightTarget = 1,
		})

		table.insert(node.tracks, track)
		nodes[track].animator = animatorOf(self)

		if typeof(animation) == "Instance" then
			nodes[track].Name = nodes[animation].Name
		end

		return track
	end

	local unlogged = methods.LoadAnimation

	function I.animateTrack(humanoid, animation, looped)
		local track = unlogged(humanoid, animation)
		nodes[track].props.Looped = looped

		return track
	end

	function methods.GetPlayingAnimationTracks(self)
		local out = {}

		for _, track in ipairs(nodes[animatorOf(self)].tracks or {}) do
			if raw(track, "IsPlaying") then
				out[#out + 1] = track
			end
		end

		return out
	end

	do
		local function always(text)
			return function()
				return text
			end
		end

		local function notLocal(text)
			return function(_, who)
				local player = I.localPlayer

				if who ~= player and who ~= player.UserId then
					return text
				end

				return nil
			end
		end

		function methods.UnionAsync()
			return { I.create("UnionOperation") }
		end

		local inside = setmetatable({}, { __mode = "k" })

		local function watch(model)
			local part = nodes[model].props.PrimaryPart

			if part and part ~= nodes[model] then
				inside[model] = part:IsDescendantOf(model) or inside[model] == part
			else
				inside[model] = nil
			end

			if inside[model] then
				inside[model] = part
			end
		end

		local models = setmetatable({}, { __mode = "k" })

		table.insert(I.onChanged, function(instance, key)
			if key == "PrimaryPart" and nodes[instance].info.isa.Model then
				models[instance] = true
				watch(instance)
			end
		end)

		table.insert(I.onMoved, function()
			for model in pairs(models) do
				local part = nodes[model].props.PrimaryPart

				if part and part ~= nodes[model] then
					if part:IsDescendantOf(model) then
						inside[model] = part
					elseif inside[model] == part then
						inside[model] = nil
						store(model, "PrimaryPart", nil)
					end
				end
			end
		end)

		function methods.GetStyledPropertyChangedSignal(self, name)
			return methods.GetPropertyChangedSignal(self, name)
		end

		local receivers, values = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
		local order = 0

		local function same(a, b)
			return a == b or (a ~= a and b ~= b)
		end

		local function receive(receiver, value)
			if not same(values[receiver] or 0, value) then
				values[receiver] = value
				I.raise(receiver, "SourceValueChanged", value)
			end
		end

		derive("CustomEventReceiver", "Source", function(self)
			return nodes[self].source
		end, function(self, node, value)
			node.source = value
			order += 1
			receivers[self] = value and order or nil
			receive(self, value and values[value] or 0)
		end)

		local function attached(event)
			local out = {}

			for receiver in pairs(receivers) do
				if nodes[receiver].source == event then
					out[#out + 1] = receiver
				end
			end

			table.sort(out, function(a, b)
				return receivers[a] < receivers[b]
			end)

			return out
		end

		function methods.GetAttachedReceivers(self)
			return attached(self)
		end

		function methods.GetCurrentValue(self)
			return values[self] or 0
		end

		local setValue = methods.SetValue

		function methods.SetValue(self, ...)
			if nodes[self].ClassName ~= "CustomEvent" then
				return setValue and setValue(self, ...)
			end

			if select("#", ...) == 0 then
				plain("Argument 1 missing or nil")
			end

			local value = ...
			local number = type(value) == "boolean" and (value and 1 or 0) or tonumber(value)

			if not number then
				plain("Unable to cast " .. I.arguments.castName(value) .. " to float")
			end

			number = number ~= number and number or math.clamp(f32(number), 0, 1)
			values[self] = number

			for _, receiver in ipairs(attached(self)) do
				receive(receiver, number)
			end
		end

		function methods.GetAppliedInstance(self)
			local class = nodes[self].ClassName
			local above = nodes[self].Parent

			if class == "AccessoryDescription" or class == "MakeupDescription" then
				if not above or nodes[above].ClassName ~= "HumanoidDescription" then
					plain(class .. " is not parented to a HumanoidDescription. Did you call ApplyDescription()?")
				end

				above = nodes[above].Parent

				if not above or nodes[above].ClassName ~= "Humanoid" then
					plain(
						(class == "AccessoryDescription" and "HumanoidDescription" or class)
							.. " is not parented to a Humanoid. Did you call ApplyDescription()?"
					)
				end
			end

			return nil
		end

		function methods.AddLines(_, points)
			if type(points) ~= "table" then
				plain("Unable to cast " .. I.arguments.castName(points) .. " to Array")
			end

			for _, point in ipairs(points) do
				if typeof(point) ~= "Vector3" then
					plain("Variant cast failed")
				end
			end
		end

		table.insert(I.onChanged, function(instance, key)
			if nodes[instance].ClassName == "Lighting" and key ~= "Name" and key ~= "Parent" then
				I.raise(instance, "LightingChanged", false)
			end
		end)

		table.insert(I.onMoved, function(moved)
			for _, instance in ipairs(moved) do
				if nodes[instance].ClassName == "Sky" then
					I.raise(I.service("Lighting"), "LightingChanged", true)
					I.raise(I.service("Lighting"), "LightingChanged", true)
				end
			end
		end)

		for view, real in pairs({
			BackgroundColor = "BackgroundColor3",
			BorderColor = "BorderColor3",
			TextColor = "TextColor3",
		}) do
			derive(view == "TextColor" and "GuiObject" or "GuiObject", view, function(self)
				local c = self[real]
				local sum = c.R + c.G + c.B

				if not (sum > -math.huge and sum < math.huge) then
					return D.BrickColor.new(194)
				end

				return D.BrickColor.new(c.R, c.G, c.B)
			end, function(self, _, value)
				self[real] = value.Color
			end)
		end

		local overrides = {}

		local function materialName(value, call)
			if typeof(value) == "EnumItem" then
				return value.Name
			end

			if type(value) == "number" then
				for _, entry in ipairs(D.Enum.Material:GetEnumItems()) do
					if entry.Value == value then
						return entry.Name
					end
				end
			end

			plain("Unable to cast " .. I.arguments.castName(value) .. " to Material")
		end

		local unsupported = { Neon = true, Glass = true, ForceField = true, Air = true, Water = true }

		function methods.GetMaterialVariant(self, ...)
			if select("#", ...) < 2 then
				plain("Argument " .. (select("#", ...) + 1) .. " missing or nil")
			end

			local material, name = ...
			local wanted, found = materialName(material), nil

			for _, other in ipairs(self:GetDescendants()) do
				if
					other.ClassName == "MaterialVariant"
					and other.Name == name
					and other.BaseMaterial.Name == wanted
				then
					found = other
				end
			end

			return found
		end

		function methods.GetBaseMaterialOverride(_, ...)
			if select("#", ...) < 1 then
				plain("Argument 1 missing or nil")
			end

			local name = materialName((...))

			if unsupported[name] then
				plain("GetBaseMaterialOverride failed: Material '" .. name .. "' is not supported.")
			end

			return overrides[name] or name
		end

		function methods.SetBaseMaterialOverride(_, ...)
			if select("#", ...) < 2 then
				plain("Argument " .. (select("#", ...) + 1) .. " missing or nil")
			end

			local material, value = ...
			local name = materialName(material)

			if unsupported[name] then
				plain("SetBaseMaterialOverride failed: Material '" .. name .. "' is not supported.")
			end

			emit("SetBaseMaterialOverride " .. name .. " " .. tostring(value))
			overrides[name] = tostring(value)
		end

		function methods.PromptJoinAsync(_, group)
			if not (tonumber(group) and tonumber(group) > 0) then
				plain("GroupService:PromptJoinAsync: argument is not a valid groupId")
			end

			emit("PromptJoinAsync " .. tostring(group))
		end

		for name, index in pairs({ PromptSaveAvatar = 1, PromptCreateOutfit = 1, PromptUpdateOutfit = 2 }) do
			methods[name] = function(_, ...)
				local description = select(index, ...)

				if typeof(description) ~= "Instance" or nodes[description].ClassName ~= "HumanoidDescription" then
					plain("HumanoidDescription must not be nil")
				end

				emit(name)
			end
		end

		function methods.GetDistributedCounter(_, name)
			if name == nil then
				plain("Argument 1 missing or nil")
			end

			plain("MemoryStoreDistributedCounter is not enabled.")
		end

		function methods.SetRateLimitForRequestType(_, kind, base)
			local name = typeof(kind) == "EnumItem" and kind.Name or tostring(kind)

			if name == "UpdateAsync" or name == "OnUpdate" then
				plain("SetRateLimitForRequestType: Does not apply to DataStoreRequestType." .. name .. ".")
			end

			if type(base) == "number" and (base < 0 or base > 60) then
				plain(
					"SetRateLimitForRequestType: proposed base limit "
						.. tostring(base)
						.. " for DataStoreRequestType."
						.. name
						.. " is out of range [0, 60]."
				)
			end
		end

		local storeRefusal = always("DataStore can't be accessed from client")
		local memoryRefusal = always("MemoryStoreService must be called from a Server.")
		local messagingRefusal = always("MessagingService can only be executed by game server")

		local function wired(self)
			return self:FindFirstAncestorOfClass("DataModel") ~= nil
		end

		local function serverRemote(text)
			return function(self)
				return wired(self) and text or nil
			end
		end

		local refused = {
			DataStoreService = {
				GetDataStore = function(_, _, _, options)
					if typeof(options) == "Instance" and nodes[options].ClassName ~= "DataStoreOptions" then
						return "510: Options instance not of type DataStoreOptions"
					end

					return "DataStore can't be accessed from client"
				end,
				GetOrderedDataStore = storeRefusal,
				GetGlobalDataStore = storeRefusal,
			},
			MemoryStoreService = { GetSortedMap = memoryRefusal, GetQueue = memoryRefusal, GetHashMap = memoryRefusal },
			MessagingService = { SubscribeAsync = messagingRefusal, PublishAsync = messagingRefusal },
			Player = {
				LoadCharacter = always("LoadCharacter can only be called by the backend server"),
				LoadCharacterAsync = always("LoadCharacter can only be called by the backend server"),
			},
			Humanoid = {
				ApplyDescription = always("Humanoid::ApplyDescription() can only be called by the backend server"),
				ApplyDescriptionAsync = always("Humanoid::ApplyDescription() can only be called by the backend server"),
			},
			Model = {
				AddPersistentPlayer = always("PersistentPerPlayer API can only be called from the Server."),
				RemovePersistentPlayer = always("PersistentPerPlayer API can only be called from the Server."),
			},
			Part = {
				UnionAsync = always("CSG API can only be called from the Server."),
				SubtractAsync = always("CSG API can only be called from the Server."),
				IntersectAsync = always("CSG API can only be called from the Server."),
			},
			AvatarEditorService = {
				GetInventory = always(
					"Permission must be obtained with PromptAllowInventoryReadAccess before calling this method"
				),
			},
			AdService = {
				GetCampaignEligibilityAsync = function(_, id)
					return id ~= nil and #tostring(id) > 36 and "Campaign ID should not be longer than 36 characters"
						or nil
				end,
			},
			AnalyticsService = {
				GetPlayerSegmentsAsync = always(
					"AnalyticsService:GetPlayerSegmentsAsync can only be called on the server"
				),
			},
			AssetService = {
				CreatePlaceAsync = always(
					"CreatePlaceAsync can only be called from a server script, aborting create function"
				),
				LoadAssetAsync = always("LoadAssetAsync cannot be used to load assets from the client"),
				PromptCreatePlatformContentAsync = always(
					"AssetService::PromptCreatePlatformContentAsync can only be called from a server script."
				),
			},
			AvatarCreationService = {
				AutoSetupAvatarAsync = always(
					"AvatarCreationService::AutoSetupAvatarAsync can only be called on the server"
				),
				PromptSelectAvatarGenerationImageAsync = always("ServerOnly: Method can only be called on the server"),
			},
			Chat = {
				CanUserChatAsync = notLocal("Must only be called for the local user from local scripts"),
				CanUsersChatAsync = always("Must only be called from server scripts"),
				RegisterChatCallback = function(_, kind)
					local name = typeof(kind) == "EnumItem" and kind.Name or tostring(kind)

					return name:sub(1, 8) == "OnServer"
							and "Chat server callbacks can only be set from a server script."
						or nil
				end,
			},
			ConfigService = {
				GetConfigAsync = always("ConfigService is only available in the game server."),
				GetConfigForPlayerAsync = always("ConfigService is only available in the game server."),
			},
			DataModel = { BindToClose = always("BindToClose can only be called on the server.") },
			GenerationService = {
				GenerateMeshAsync = always("Mesh generation should only be called from the server."),
				GenerateModelAsync = always("Model generation should only be called from the server."),
			},
			InsertService = {
				LoadAsset = always("InsertService cannot be used to load assets from the client"),
				LoadAssetVersion = always("InsertService cannot be used to load assets from the client"),
				loadAsset = always("InsertService cannot be used to load assets from the client"),
			},
			MarketplaceService = {
				BindReceiptHandler = always("BindReceiptHandler can only be called from the server"),
				GetRobloxSubscriptionDetailsAsync = always(
					"Can only call GetRobloxSubscriptionDetailsAsync from Script with RunContext = Server"
				),
				PromptRobuxTransferAsync = function(_, _, receiver, amount)
					if not (tonumber(receiver) and tonumber(receiver) > 0) then
						return "receiverUserId must be a positive integer"
					elseif not (tonumber(amount) and tonumber(amount) > 0) then
						return "amount must be a positive integer"
					end

					return "Can only call PromptRobuxTransferAsync from Script with RunContext = Server"
				end,
			},
			ModerationService = {
				BindReviewableContentEventProcessor = always(
					"BindReviewableContentEventProcessor() may only be called on the server"
				),
				CreateReviewableContentAsync = always(
					"CreateReviewableContentAsync() can only be called on the server"
				),
			},
			OpenCloudService = { InvokeAsync = always("InvokeAsync should only be called from the server.") },
			Players = {
				BanAsync = always("BanAsync() can only be called on the server"),
				GetBanHistoryAsync = always("GetBanHistoryAsync() can only be called on the server"),
				UnbanAsync = always("UnbanAsync() can only be called on the server"),
			},
			PolicyService = {
				CanViewBrandProjectAsync = always(
					"PolicyService:CanViewBrandProjectAsync can only be called on the server"
				),
			},
			RecommendationService = {
				GetRecommendationItemAsync = always("GetRecommendationItemAsync must run as Server Script."),
				RegisterItemAsync = always("RegisterItemAsync must run as Server Script."),
				UpdateItemAsync = always("UpdateItemAsync must run as Server Script."),
			},
			SocialService = {
				CanSendCallInviteAsync = notLocal(
					"SocialService:CanSendCallInviteAsync Must prompt the LocalPlayer when called from a local script."
				),
				CanSendGameInviteAsync = notLocal(
					"SocialService:CanSendGameInviteAsync Must prompt the LocalPlayer when called from a local script."
				),
				GetPartyAsync = always("SocialService:GetPartyAsync Must be called from a server script."),
				GetPlayersByPartyId = always("SocialService:GetPlayersByPartyId Must be called from a server script."),
				PromptLinkSharing = always(
					"SocialService:PromptLinkSharing can only be called from script with Server RunContext"
				),
				PromptLinkSharingAsync = function(_, who)
					if typeof(who) == "Instance" and nodes[who].ClassName ~= "Player" then
						return "Argument 1 is invalid: expected 'Player' instance type"
					end

					return "SocialService:PromptLinkSharing can only be called from script with Server RunContext"
				end,
			},
			StudioTestService = {
				AddPlayers = always(
					"AddPlayers: can only be called from the server DataModel of a running Studio test session"
				),
				LeaveTest = always(
					"CanLeaveTest/LeaveTest: can only be called from the client DataModel of a running Studio test session"
				),
			},
			RemoteEvent = {
				FireClient = serverRemote("FireClient can only be called from the server"),
				FireAllClients = serverRemote("FireAllClients can only be called from the server"),
			},
			UnreliableRemoteEvent = {
				FireClient = serverRemote("FireClient can only be called from the server"),
				FireAllClients = serverRemote("FireAllClients can only be called from the server"),
			},
			RemoteFunction = {
				InvokeClient = function(_, player)
					if player == nil then
						return "Argument 1 missing or nil"
					elseif typeof(player) == "Instance" and not player:IsA("Player") then
						return "Argument 1 is invalid: expected 'Player' instance type"
					elseif not coroutine.isyieldable() then
						return "thread is not yieldable"
					elseif not wired(_) then
						coroutine.yield()
					end

					return "InvokeClient can only be called from the server"
				end,
			},
			TeleportService = {
				GetPlayerPlaceInstanceAsync = always(
					"TeleportService::GetPlayerPlaceInstanceAsync can only be called from the server."
				),
				ReserveServer = always("TeleportService:ReserveServer can only be called by the server."),
				ReserveServerAsync = always("TeleportService:ReserveServer can only be called by the server."),
				TeleportAsync = always("TeleportUnknown must be called from a Server"),
				TeleportPartyAsync = always("TeleportPartyAsync must be called from a Server"),
				TeleportToPrivateServer = function()
					R.logged(
						"MessageError",
						"TeleportService::TeleportToPrivateServer can only be called from the server"
					)

					return "TeleportToPrivateServer can only be called from the server"
				end,
			},
			TextChatService = {
				CanUserChatAsync = notLocal("Must only be called for the local user from local scripts"),
				CanUsersChatAsync = always("Must only be called from server scripts"),
				CanUsersDirectChatAsync = function(_, _, others)
					if type(others) == "table" and #others == 0 then
						return "At least one user ID must be provided"
					elseif type(others) == "table" and #others > 50 then
						return "The number of provided user IDs exceeds the maximum allowed"
					end

					return "This method can only be called on the server"
				end,
			},
		}

		for _, name in ipairs({
			"PromptCreateAvatarAssetAsync",
			"PromptCreateAvatarAsync",
			"PromptCreateMakeupAsync",
			"ValidateUGCAccessoryAsync",
			"ValidateUGCBodyPartAsync",
			"ValidateUGCFullBodyAsync",
		}) do
			refused.AvatarCreationService[name] =
				always("AvatarCreationService::" .. name .. " - Can Only be Called on the Server.")
		end

		local byName = {}

		for class, list in pairs(refused) do
			for name, check in pairs(list) do
				byName[name] = byName[name] or {}
				byName[name][class] = check
			end
		end

		for name, classes in pairs(byName) do
			local before = methods[name]

			methods[name] = function(self, ...)
				local check = classes[nodes[self].ClassName]

				if check then
					local text = check(self, ...)

					if text then
						emit("refused " .. nodes[self].ClassName .. ":" .. name)
						plain(text)
					end
				end

				if before then
					return before(self, ...)
				end

				return false
			end
		end

		for _, name in ipairs({ "AwardBadge", "AwardBadgeAsync" }) do
			methods[name] = function()
				R.engineWarn("Sorry, badges can only be awarded by Roblox game servers")
				return false
			end
		end

		function methods.IsDisabled()
			R.engineWarn("Sorry, badges can only be tested if they are disabled on Roblox game servers")
			return true
		end

		for name, text in pairs({ ClearTestingValue = "Clear testing value", SetTestingValue = "Set testing value" }) do
			methods[name] = function()
				R.engineWarn("ConfigService: " .. text .. " can only be called from the server.", "MessageError")
			end
		end
	end

	do
		local function unreadable(id)
			if id == "" then
				return "null id"
			end

			if id:sub(1, 13) == "rbxassetid://" then
				return not id:match("^rbxassetid://%d") and " assetid does not start with a number" or nil
			end

			local lower = id:lower()

			if lower:match("^https?://[%w%.]*roblox%.com/asset/?%?id=") then
				return not lower:match("[?&]id=%d") and " assetid does not start with a number" or nil
			end

			if id:match("^https?://") then
				return "id not found in first 128 char for http AssetId"
			end

			if id:match("^rbxasset://.*%.rbxm$") then
				return "rbxasset:// file not found"
			elseif id:match("^rbxtemp://") then
				return "rbxtemp:// not allowed"
			elseif id:match("^file://") then
				return "file:// not allowed"
			end

			if id:match("^rbxasset://") or id:match("^rbxgameasset://") then
				return nil
			end

			return "unknown AssetId protocol"
		end

		I.unreadableId = unreadable

		local function badQuery(id)
			local lower = id:lower()

			if lower:match("^https?://[%w%.]*roblox%.com/asset/?%?id=") then
				for key, value in lower:gmatch("&([^=&]*)=?([^&]*)") do
					if key ~= "version" or not value:match("^%d+$") then
						return true
					end
				end
			end

			return false
		end

		local function refuse(id)
			local problem = unreadable(id)

			if problem then
				plain("Invalid animation id '<error: " .. problem .. ">': ")
			end

			local asset, query = id:lower():match("^https?://[%w%.]*roblox%.com/asset/?%?id=(%d+)&(.*)$")

			if asset and not query:match("^version=%d+$") then
				plain("Invalid animation id 'rbxassetid://" .. asset .. "': ")
			end
		end

		local load = methods.LoadAnimation

		function methods.LoadAnimation(self, animation)
			if typeof(animation) == "Instance" and nodes[animation].ClassName == "Animation" then
				local id = animation.AnimationId

				if id == "" then
					plain("LoadAnimation requires the asset id to not be empty")
				end

				refuse(id)
			end

			return load(self, animation)
		end

		function methods.GetKeyframeSequenceAsync(_, id)
			if id ~= nil and type(id) ~= "number" and not coroutine.isyieldable() then
				plain("thread is not yieldable")
			end

			refuse(id)
		end

		function methods.GetAnimationClipAsync(_, id)
			if id ~= nil and type(id) ~= "number" and not coroutine.isyieldable() then
				plain("thread is not yieldable")
			end

			refuse(id)
		end

		local assetProperties = {
			Animation = "AnimationId",
			Sound = "SoundId",
			ImageLabel = "Image",
			ImageButton = "Image",
			Decal = "Texture",
			Texture = "Texture",
			MeshPart = "MeshId",
		}

		function methods.PreloadAsync(_, list, callback)
			local ids = {}

			local function add(value)
				if type(value) == "string" then
					ids[#ids + 1] = value
					return
				end

				if typeof(value) ~= "Instance" then
					return
				end

				local property = assetProperties[nodes[value].ClassName]

				if property then
					local id = value[property]

					if type(id) == "string" and id ~= "" then
						ids[#ids + 1] = id
					end
				end

				for _, child in ipairs(nodes[value].children) do
					add(child)
				end
			end

			for _, value in ipairs(list) do
				add(value)
			end

			emit("PreloadAsync " .. #ids .. " ids")

			if type(callback) == "function" then
				for _, id in ipairs(ids) do
					callback(id, item("AssetFetchStatus", (unreadable(id) or badQuery(id)) and "Failure" or "Success"))
				end
			end
		end

		for _, pair in ipairs({
			{ "Animation", "AnimationContent", "AnimationId" },
			{ "MeshPart", "MeshContent", "MeshId" },
		}) do
			local class, view, text = pair[1], pair[2], pair[3]

			if class ~= "MeshPart" then
				derive(class, view, function(self)
					local id = raw(self, text)

					if id == "" then
						return D.Content.none
					end

					if typeof(id) == "Content" then
						return id
					end

					return D.Content.fromUri(id)
				end, function(self, _, value)
					self[text] = value.Uri or ""
				end)
			end
		end
	end

	do
		local arrived = {}
		local playing = setmetatable({}, { __mode = "k" })

		local function clipOf(self)
			local animation = nodes[self].props.Animation
			local id = typeof(animation) == "Instance" and tostring(raw(animation, "AnimationId"))
			local number = id and (id:match("id=(%d+)") or id:match("^rbxassetid://(%d+)"))

			return R.clips and number and R.clips[number], number
		end

		local function inside(instance, class)
			while instance do
				if nodes[instance].info.isa[class] then
					return true
				end

				instance = nodes[instance].Parent
			end

			return false
		end

		local function rigOf(self)
			local animator = nodes[self].animator
			local holder = animator and nodes[animator].Parent

			return holder and nodes[holder].Parent
		end

		local function joints(model)
			local out = {}

			for _, other in ipairs(methods.GetDescendants(model)) do
				if nodes[other].info.isa.Motor6D or nodes[other].ClassName == "Bone" then
					out[#out + 1] = other
				end
			end

			return out
		end

		local function steppable(self)
			local model = rigOf(self)

			return model ~= nil and (inside(model, "Workspace") or inside(model, "WorldModel")) and #joints(model) > 0
		end

		I.clipSteppable = function(self)
			if clipOf(self) and not steppable(self) then
				return false
			end

			return true
		end

		I.clipTime = function(self, value)
			local length = raw(self, "Length") or 0

			if not clipOf(self) or length <= 0 then
				return value
			end

			value = f32(value)

			if raw(self, "Looped") then
				return f32(math.fmod(math.fmod(value, length) + length, length))
			end

			return math.clamp(value, 0, length)
		end

		local function arrive(self, clip, number)
			arrived[number] = true
			store(self, "Length", f32(clip.keyframes[#clip.keyframes].time))
			store(self, "Looped", clip.loop)
			store(self, "Priority", D.Enum.AnimationPriority:FromValue(clip.priority))

			if raw(self, "IsPlaying") then
				I.trackRun(self)
			end
		end

		local load = methods.LoadAnimation

		function methods.LoadAnimation(self, animation)
			local track = load(self, animation)
			local clip, number = clipOf(track)

			if clip then
				store(track, "Length", 0)

				if inside(nodes[track].animator, "DataModel") then
					if arrived[number] then
						arrive(track, clip, number)
					else
						R.after(1 / 60, function()
							arrive(track, clip, number)
						end)
					end
				end
			end

			return track
		end

		I.clipPlay = function(self)
			if clipOf(self) then
				playing[self] = true

				if not steppable(self) then
					store(self, "WeightCurrent", 0)
				end
			end
		end

		I.clipStop = function(self, fade)
			if not clipOf(self) or fade ~= 0 then
				return false
			end

			playing[self] = nil

			if rigOf(self) and (inside(rigOf(self), "Workspace") or inside(rigOf(self), "WorldModel")) then
				local animator = nodes[self].animator
				local list = nodes[animator].tracks
				local index = table.find(list, self)

				if index then
					table.remove(list, index)
				end
			end

			I.raise(self, "Stopped")
			I.raise(self, "Ended")

			return true
		end

		function methods.GetTimeOfKeyframe(self, name)
			local clip = clipOf(self)

			if not clip then
				return 0
			end

			if raw(self, "Length") <= 0 then
				plain("Invalid operation for this animation format.")
			end

			for _, keyframe in ipairs(clip.keyframes) do
				if keyframe.name == name then
					return f32(keyframe.time)
				end
			end

			plain("Could not find a keyframe by that name!")
		end

		local function sample(clip, at, key)
			local before, after, from, to

			for _, keyframe in ipairs(clip.keyframes) do
				local pose = keyframe.poses[key]

				if pose then
					if keyframe.time <= at then
						before, from = pose, keyframe.time
					elseif not after then
						after, to = pose, keyframe.time
					end
				end
			end

			if not before then
				return after
			elseif not after or before.style == 1 then
				return before
			end

			local alpha = (at - from) / (to - from)

			return {
				cf = D.CFrame.new(table.unpack(before.cf)):Lerp(D.CFrame.new(table.unpack(after.cf)), alpha),
				weight = before.weight + (after.weight - before.weight) * alpha,
			}
		end

		R.physics[#R.physics + 1] = function()
			local posed = {}

			for track in pairs(playing) do
				local clip = clipOf(track)

				if raw(track, "IsPlaying") and raw(track, "Length") > 0 and steppable(track) then
					local at = track.TimePosition

					for _, joint in ipairs(joints(rigOf(track))) do
						local node = nodes[joint]
						local motor = node.info.isa.Motor6D
						local part = motor and node.props.Part1
						local key = part and part ~= node and nodes[part].Name or not motor and node.Name
						local pose = key and sample(clip, at, key)

						if pose and pose.weight > 0 then
							local cf = type(pose.cf) == "table" and D.CFrame.new(table.unpack(pose.cf)) or pose.cf
							local weight = math.clamp(raw(track, "WeightCurrent") * pose.weight, 0, 1)
							posed[joint] = (posed[joint] or D.CFrame.new()):Lerp(cf, weight)
						end
					end
				end
			end

			for joint, cf in pairs(posed) do
				nodes[joint].props.Transform = cf
				I.poke(joint, "Transform")
			end
		end
	end
end