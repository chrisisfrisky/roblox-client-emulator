return function(D, I, api, R, config)
	local v3 = D.v3
	local nodes, methods, raw = I.nodes, I.methods, I.raw
	local ground = config.ground or 0
	local STEP = 1.2

	local all = setmetatable({}, { __mode = "k" })
	local movers = setmetatable({}, { __mode = "k" })
	local members, solids = 1, 1
	local built, solidsBuilt = 0, 0
	local groups, colliders, restingBoxes = {}, {}, {}
	local frame = 0

	local MOVERS = {
		BodyVelocity = true,
		BodyForce = true,
		BodyPosition = true,
		BodyGyro = true,
		BodyAngularVelocity = true,
		LinearVelocity = true,
		VectorForce = true,
		AlignPosition = true,
		AlignOrientation = true,
		AngularVelocity = true,
	}

	function I.physicsChanged()
		members += 1
		solids += 1
	end

	I.onCreate[#I.onCreate + 1] = function(self, class)
		local node = nodes[self]

		if node.info.isa.BasePart then
			all[self] = true
			I.physicsChanged()
		elseif MOVERS[class] then
			movers[self] = true
		elseif node.info.isa.JointInstance or class == "WeldConstraint" then
			I.physicsChanged()
		end
	end

	I.onMoved[#I.onMoved + 1] = function()
		I.physicsChanged()
	end

	I.onPartMoved[#I.onPartMoved + 1] = function(part)
		if raw(part, "Anchored") then
			solids += 1
		end
	end

	local function inWorld(self)
		local above = nodes[self].Parent

		while above do
			local node = nodes[above]

			if node.ClassName == "Workspace" then
				return true
			end

			if node.info.isa.WorldRoot then
				return false
			end

			above = node.Parent
		end

		return false
	end

	local function box(part)
		local node = nodes[part]
		local cf, size = node.props.CFrame or D.CFrame.new(), raw(part, "Size")
		local kept = node.box

		if kept and kept.cf == cf and kept.size == size then
			return kept
		end

		local x, y, z, a, b, c, d, e, f, g, h, i = cf:GetComponents()
		local sx, sy, sz = size.X / 2, size.Y / 2, size.Z / 2
		local ex = math.abs(a) * sx + math.abs(b) * sy + math.abs(c) * sz
		local ey = math.abs(d) * sx + math.abs(e) * sy + math.abs(f) * sz
		local ez = math.abs(g) * sx + math.abs(h) * sy + math.abs(i) * sz
		kept = { x - ex, y - ey, z - ez, x + ex, y + ey, z + ez, cf = cf, size = size, part = part }
		node.box = kept

		return kept
	end

	local function sortedParts()
		local list = {}

		for part in pairs(all) do
			if
				not nodes[part].locked
				and not nodes[part].lenient
				and nodes[part].ClassName ~= "Terrain"
				and inWorld(part)
			then
				list[#list + 1] = part
			end
		end

		table.sort(list, function(a, b)
			return nodes[a].serial < nodes[b].serial
		end)

		return list
	end

	local function humanoidFor(part)
		local model = nodes[part].Parent

		if not model then
			return nil
		end

		for _, child in ipairs(nodes[model].children) do
			if nodes[child].info.isa.Humanoid and child.RootPart == part then
				return child
			end
		end

		return nil
	end

	local anchoredParts = {}

	local function regroup()
		local list = sortedParts()
		local parent = {}

		for _, part in ipairs(list) do
			parent[part] = part
		end

		local function find(x)
			while parent[x] ~= x do
				parent[x] = parent[parent[x]]
				x = parent[x]
			end

			return x
		end

		for _, link in ipairs(I.activeJoints()) do
			if parent[link.a] and parent[link.b] then
				parent[find(link.a)] = find(link.b)
			end
		end

		local byRoot, order, held = {}, {}, {}

		for _, part in ipairs(list) do
			local key = find(part)

			if not byRoot[key] then
				byRoot[key] = {}
				order[#order + 1] = key
			end

			table.insert(byRoot[key], part)

			if raw(part, "Anchored") then
				held[key] = true
			end
		end

		local before = {}

		for _, group in ipairs(groups) do
			before[group.root] = group
		end

		groups, anchoredParts = {}, {}

		for _, key in ipairs(order) do
			local set = byRoot[key]

			if held[key] then
				for _, part in ipairs(set) do
					anchoredParts[#anchoredParts + 1] = part
				end
			else
				local group = { parts = set, root = #set > 1 and I.assemblyRoot(set[1]) or set[1] }

				for _, part in ipairs(set) do
					local humanoid = humanoidFor(part)

					if humanoid and raw(humanoid, "Health") > 0 then
						group.humanoid, group.rootPart = humanoid, part
						break
					end
				end

				local old = before[group.root]

				if old and #old.parts == #set then
					group.rest, group.supported = old.rest, old.supported
				end

				groups[#groups + 1] = group
			end
		end
	end

	local function rebuildColliders()
		colliders = {}

		for _, part in ipairs(anchoredParts) do
			if not nodes[part].locked and raw(part, "CanCollide") then
				colliders[#colliders + 1] = box(part)
			end
		end
	end

	local function sweep(mine, axis, delta, ignore)
		if delta == 0 then
			return 0, nil
		end

		local a, b = axis % 3 + 1, (axis + 1) % 3 + 1
		local hit

		local function against(other)
			if
				mine[a] < other[a + 3] - 1e-3
				and mine[a + 3] > other[a] + 1e-3
				and mine[b] < other[b + 3] - 1e-3
				and mine[b + 3] > other[b] + 1e-3
			then
				if delta < 0 then
					if mine[axis] >= other[axis + 3] - 0.01 and mine[axis] + delta < other[axis + 3] then
						delta, hit = math.min(other[axis + 3] - mine[axis], 0), other
					end
				elseif mine[axis + 3] <= other[axis] + 0.01 and mine[axis + 3] + delta > other[axis] then
					delta, hit = math.max(other[axis] - mine[axis + 3], 0), other
				end
			end
		end

		for _, other in ipairs(colliders) do
			if other.part ~= ignore then
				against(other)
			end
		end

		for _, other in ipairs(restingBoxes) do
			if other.owner ~= ignore then
				against(other)
			end
		end

		if axis == 2 and delta < 0 and mine[2] >= ground - 0.01 and mine[2] + delta < ground then
			delta, hit = math.min(ground - mine[2], 0), true
		end

		return delta, hit
	end

	local function floorUnder(x0, z0, x1, z1, feet)
		local best, found = nil, nil

		if feet >= ground - STEP then
			best, found = ground, true
		end

		local function against(other)
			if x0 < other[4] - 1e-3 and x1 > other[1] + 1e-3 and z0 < other[6] - 1e-3 and z1 > other[3] + 1e-3 then
				local top = other[5]

				if top <= feet + STEP and (not best or top > best) then
					best, found = top, other
				end
			end
		end

		for _, other in ipairs(colliders) do
			against(other)
		end

		for _, other in ipairs(restingBoxes) do
			against(other)
		end

		return best, found
	end

	local function massOf(group)
		local total = 0

		for _, part in ipairs(group.parts) do
			if part == group.root or not raw(part, "Massless") then
				total += I.massOf(part)
			end
		end

		return math.max(total, 1e-3)
	end

	local function frameOf(part)
		return nodes[part].props.CFrame or D.CFrame.new()
	end

	local function worldVector(vector, relative, attachment)
		if relative and relative.Name == "Attachment0" then
			return attachment.WorldCFrame:VectorToWorldSpace(vector)
		end

		return vector
	end

	local function toward(current, target, limit)
		local delta = target - current
		local size = delta.Magnitude

		if size <= limit or size == 0 then
			return target
		end

		return current + delta * (limit / size)
	end

	local function axis(current, target, limit)
		return current + math.clamp(target - current, -limit, limit)
	end

	local function push(mover, group, velocity, spin, position, mass, h)
		local node = nodes[mover]
		local class = node.ClassName

		if class == "BodyVelocity" then
			local goal, force = raw(mover, "Velocity"), raw(mover, "MaxForce")

			velocity = v3(
				axis(velocity.X, goal.X, force.X / mass * h),
				axis(velocity.Y, goal.Y, force.Y / mass * h),
				axis(velocity.Z, goal.Z, force.Z / mass * h)
			)
		elseif class == "BodyForce" then
			velocity += raw(mover, "Force") * (h / mass)
		elseif class == "BodyAngularVelocity" then
			if raw(mover, "MaxTorque").Magnitude > 0 then
				spin = raw(mover, "AngularVelocity")
			end
		elseif class == "BodyPosition" then
			local limit = raw(mover, "MaxForce")
			local force = (raw(mover, "Position") - position) * raw(mover, "P") - velocity * raw(mover, "D")

			force = v3(
				math.clamp(force.X, -limit.X, limit.X),
				math.clamp(force.Y, -limit.Y, limit.Y),
				math.clamp(force.Z, -limit.Z, limit.Z)
			)

			local change = force * (h / mass)

			if change.Magnitude > velocity.Magnitude + (raw(mover, "Position") - position).Magnitude / h then
				change = (raw(mover, "Position") - position) * (0.1 / h) - velocity
			end

			velocity += change
		elseif class == "BodyGyro" then
			if raw(mover, "MaxTorque").Magnitude > 0 then
				return velocity, v3(0, 0, 0), raw(mover, "CFrame").Rotation
			end
		else
			if raw(mover, "Enabled") == false then
				return velocity, spin
			end

			local attachment = mover.Attachment0

			if not attachment then
				return velocity, spin
			end

			if class == "VectorForce" then
				velocity += worldVector(raw(mover, "Force"), raw(mover, "RelativeTo"), attachment) * (h / mass)
			elseif class == "LinearVelocity" then
				local limit = raw(mover, "ForceLimitsEnabled") == false and math.huge
					or raw(mover, "MaxForce") / mass * h

				local relative = raw(mover, "RelativeTo")
				local style = raw(mover, "VelocityConstraintMode").Name

				if style == "Vector" then
					velocity = toward(velocity, worldVector(raw(mover, "VectorVelocity"), relative, attachment), limit)
				elseif style == "Line" then
					local direction = worldVector(raw(mover, "LineDirection"), relative, attachment)

					if direction.Magnitude > 0 then
						direction = direction.Unit
						local along = velocity:Dot(direction)
						velocity += direction * math.clamp(raw(mover, "LineVelocity") - along, -limit, limit)
					end
				else
					local first = worldVector(raw(mover, "PrimaryTangentAxis"), relative, attachment)
					local second = worldVector(raw(mover, "SecondaryTangentAxis"), relative, attachment)
					local goal = raw(mover, "PlaneVelocity")

					if first.Magnitude > 0 and second.Magnitude > 0 then
						first, second = first.Unit, second.Unit

						velocity += first * math.clamp(goal.X - velocity:Dot(first), -limit, limit) + second * math.clamp(
							goal.Y - velocity:Dot(second),
							-limit,
							limit
						)
					end
				end
			elseif class == "AlignPosition" then
				local goal

				if raw(mover, "Mode").Name == "OneAttachment" then
					goal = raw(mover, "Position")
				elseif mover.Attachment1 then
					goal = mover.Attachment1.WorldPosition
				end

				if goal then
					local gap = goal - attachment.WorldPosition - (position - frameOf(group.root).Position)
					local rigid = raw(mover, "RigidityEnabled")
					local wanted = gap * (rigid and 60 or math.min(raw(mover, "Responsiveness"), 200))
					local top = rigid and math.huge or raw(mover, "MaxVelocity")

					if wanted.Magnitude > top then
						wanted = wanted.Unit * top
					end

					velocity = toward(velocity, wanted, rigid and math.huge or raw(mover, "MaxForce") / mass * h)
				end
			elseif class == "AngularVelocity" then
				spin = worldVector(raw(mover, "AngularVelocity"), raw(mover, "RelativeTo"), attachment)
			elseif class == "AlignOrientation" then
				local goal

				if raw(mover, "Mode").Name == "OneAttachment" then
					goal = raw(mover, "CFrame").Rotation
				elseif mover.Attachment1 then
					goal = mover.Attachment1.WorldCFrame.Rotation
				end

				if goal then
					local held = attachment.WorldCFrame.Rotation
					return velocity, v3(0, 0, 0), goal * held:Inverse() * frameOf(group.root).Rotation
				end
			end
		end

		return velocity, spin
	end

	local function moversOf(owners)
		local found = {}

		for mover in pairs(movers) do
			if not nodes[mover].locked then
				local target
				local class = nodes[mover].ClassName

				if class:sub(1, 4) == "Body" then
					target = nodes[mover].Parent
				else
					local attachment = mover.Attachment0
					target = attachment and nodes[attachment].Parent
				end

				local group = target and owners[target]

				if group then
					group.movers = group.movers or {}
					table.insert(group.movers, mover)
					found[group] = true
				end
			end
		end

		for group in pairs(found) do
			table.sort(group.movers, function(a, b)
				return nodes[a].serial < nodes[b].serial
			end)
		end
	end

	local function about(centre, turn)
		return D.CFrame.new(centre) * turn * D.CFrame.new(-centre)
	end

	local function shift(group, offset, turn, centre)
		for _, part in ipairs(group.parts) do
			local cf = frameOf(part)

			if turn then
				cf = about(centre, turn) * cf
			end

			nodes[part].props.CFrame = cf + offset
		end
	end

	local function setVelocity(group, velocity, spin)
		local node = nodes[group.root]
		node.props.AssemblyLinearVelocity = velocity
		node.props.AssemblyAngularVelocity = spin
	end

	local function floorMaterial(humanoid, surface)
		local name = "Air"

		if surface == true then
			name = "Grass"
		elseif surface then
			local part = surface.part or surface.owner
			local material = raw(part, "Material")
			name = material and material.Name or "Plastic"
		end

		local value = D.enum("Material", name)

		if raw(humanoid, "FloorMaterial") ~= value then
			I.store(humanoid, "FloorMaterial", value)
		end
	end

	local function stance(humanoid, root)
		local height = raw(root, "Size").Y / 2 + (raw(humanoid, "HipHeight") or 0)
		local rig = raw(humanoid, "RigType")

		if rig and rig.Name == "R6" then
			local model = nodes[humanoid].Parent

			for _, child in ipairs(nodes[model].children) do
				if nodes[child].Name == "Left Leg" and nodes[child].info.isa.BasePart then
					return height + raw(child, "Size").Y
				end
			end
		end

		return height
	end

	local function stepCharacter(group, dt, gravity, velocity, spin, mass)
		local humanoid, root = group.humanoid, group.rootPart
		local start = frameOf(root).Position
		local position, facing = start, nil
		local h = dt / 4
		local walking = I.walking(humanoid)

		for _ = 1, 4 do
			velocity = v3(velocity.X, velocity.Y - gravity * h, velocity.Z)

			for _, mover in ipairs(group.movers or {}) do
				local turn
				velocity, spin, turn = push(mover, group, velocity, spin, position, mass, h)
				facing = turn or facing
			end

			position += v3(walking and 0 or velocity.X * h, velocity.Y * h, walking and 0 or velocity.Z * h)
		end

		local feet = stance(humanoid, root)
		local half = math.max(raw(root, "Size").X, 1) / 2
		local bottom = start.Y - feet
		local body = { start.X - half, bottom + STEP, start.Z - 0.5, start.X + half, start.Y + 2, start.Z + 0.5 }
		local dx = sweep(body, 1, position.X - start.X)
		body[1] += dx
		body[4] += dx
		local dz = sweep(body, 3, position.Z - start.Z)
		body[3] += dz
		body[6] += dz
		local dy = position.Y - start.Y
		local floor, surface = floorUnder(body[1], body[3], body[4], body[6], bottom)
		local supported = false

		if velocity.Y <= 0 then
			if floor and bottom + dy <= floor + 0.02 then
				dy, supported = floor - bottom, true
			elseif floor and group.supported and bottom - floor <= 0.6 then
				dy, supported = floor - bottom, true
			end
		else
			local up = sweep({ body[1], bottom, body[3], body[4], start.Y + 2, body[6] }, 2, dy)

			if up < dy then
				velocity = v3(velocity.X, 0, velocity.Z)
			end

			dy = up
		end

		if supported then
			local keep = walking and 1 or math.max(1 - 20 * dt, 0)
			local x, z = velocity.X * keep, velocity.Z * keep

			if x * x + z * z < 0.01 then
				x, z = 0, 0
			end

			velocity, spin = v3(x, 0, z), v3(0, 0, 0)
		end

		group.supported = supported
		I.supported(humanoid, supported)
		floorMaterial(humanoid, supported and surface or nil)
		local seat = supported and type(surface) == "table" and surface.part
		local offset = v3(dx, dy, dz)
		local turn

		if facing then
			turn = facing * frameOf(root).Rotation:Inverse()
		end

		if offset.Magnitude > 1e-6 or turn then
			shift(group, offset, turn, start)
		end

		setVelocity(group, velocity, spin)
		I.touchedSeat(humanoid, seat or nil)
	end

	local function stepBody(group, dt, gravity, velocity, spin, mass)
		local root = group.root
		local start = frameOf(root).Position
		local position, facing = start, nil
		local h = dt / 4

		for _ = 1, 4 do
			velocity = v3(velocity.X, velocity.Y - gravity * h, velocity.Z)

			for _, mover in ipairs(group.movers or {}) do
				local turn
				velocity, spin, turn = push(mover, group, velocity, spin, position, mass, h)
				facing = turn or facing
			end

			position += velocity * h
		end

		local wanted = position - start
		local whole

		for _, part in ipairs(group.parts) do
			if raw(part, "CanCollide") then
				local each = box(part)

				if not whole then
					whole = { each[1], each[2], each[3], each[4], each[5], each[6] }
				else
					for i = 1, 3 do
						whole[i] = math.min(whole[i], each[i])
						whole[i + 3] = math.max(whole[i + 3], each[i + 3])
					end
				end
			end
		end

		local moved = { wanted.X, wanted.Y, wanted.Z }
		local landed = false

		if whole then
			for _, which in ipairs({ 2, 1, 3 }) do
				local delta, hit = sweep(whole, which, moved[which], root)

				if hit then
					if which == 2 then
						landed = moved[2] < 0
						velocity = v3(velocity.X, 0, velocity.Z)
					elseif which == 1 then
						velocity = v3(0, velocity.Y, velocity.Z)
					else
						velocity = v3(velocity.X, velocity.Y, 0)
					end
				end

				moved[which] = delta
				whole[which] += delta
				whole[which + 3] += delta
			end
		end

		if landed then
			local speed = math.sqrt(velocity.X * velocity.X + velocity.Z * velocity.Z)
			local left = math.max(speed - 0.3 * gravity * dt, 0)
			local keep = speed > 0 and left / speed or 0
			velocity = v3(velocity.X * keep, velocity.Y, velocity.Z * keep)
			spin = v3(0, 0, 0)
		end

		local offset = v3(moved[1], moved[2], moved[3])
		local turn

		if facing then
			turn = facing * frameOf(root).Rotation:Inverse()
		elseif spin.Magnitude > 1e-6 then
			turn = D.CFrame.fromAxisAngle(spin.Unit, spin.Magnitude * dt)
		end

		if offset.Magnitude > 1e-9 or turn then
			shift(group, offset, turn, start)
		end

		setVelocity(group, velocity, spin)

		if landed and velocity.Magnitude < 1e-3 and spin.Magnitude < 1e-3 and not group.movers then
			group.rest = { cf = frameOf(root), at = frame }
		end
	end

	local zero = v3(0, 0, 0)

	local function refresh()
		if built ~= members then
			built = members
			regroup()
			solidsBuilt = 0
		end
	end

	local function refreshColliders()
		if solidsBuilt ~= solids then
			solidsBuilt = solids
			rebuildColliders()
		end
	end

	function I.walkOffset(humanoid, root, offset)
		local tracer = D.tracer
		D.tracer = nil
		refresh()
		refreshColliders()
		local position = (nodes[root].props.CFrame or D.CFrame.new()).Position
		local half = math.max(raw(root, "Size").X, 1) / 2

		local body = {
			position.X - half,
			position.Y - stance(humanoid, root) + STEP,
			position.Z - 0.5,
			position.X + half,
			position.Y + 2,
			position.Z + 0.5,
		}

		local dx = sweep(body, 1, offset.X)
		body[1] += dx
		body[4] += dx
		local dz = sweep(body, 3, offset.Z)
		D.tracer = tracer

		return v3(dx, offset.Y, dz)
	end

	function I.route(start, goal, radius, height, jumps)
		local tracer = D.tracer
		D.tracer = nil
		refresh()
		refreshColliders()
		D.tracer = tracer
		local floor = floorUnder(start.X - 0.5, start.Z - 0.5, start.X + 0.5, start.Z + 0.5, start.Y - 1)
		local feet = floor or (start.Y - 3)
		local walls = {}

		for _, other in ipairs(colliders) do
			if other[5] > feet + STEP and other[2] < feet + height then
				walls[#walls + 1] = other
			end
		end

		if #walls == 0 then
			return nil
		end

		local jumpable = jumps and feet + 7.2 or -math.huge

		local function cost(x, z)
			local result = 0

			for _, other in ipairs(walls) do
				if
					x > other[1] - radius
					and x < other[4] + radius
					and z > other[3] - radius
					and z < other[6] + radius
				then
					if other[5] > jumpable then
						return nil
					end

					result = 1
				end
			end

			return result
		end

		local function clear(ax, az, bx, bz)
			local steps = math.max(1, math.ceil(math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)))

			for i = 1, steps - 1 do
				local t = i / steps

				if cost(ax + (bx - ax) * t, az + (bz - az) * t) ~= 0 then
					return false
				end
			end

			return true
		end

		if clear(start.X, start.Z, goal.X, goal.Z) then
			return nil
		end

		local size = math.max(radius, 1.5)
		local margin = 48
		local x0, z0 = math.min(start.X, goal.X) - margin, math.min(start.Z, goal.Z) - margin
		local x1, z1 = math.max(start.X, goal.X) + margin, math.max(start.Z, goal.Z) + margin

		if (x1 - x0) > 4000 or (z1 - z0) > 4000 then
			return false
		end

		while (x1 - x0) * (z1 - z0) / (size * size) > 40000 do
			size *= 1.5
		end

		local wide, deep = math.floor((x1 - x0) / size) + 1, math.floor((z1 - z0) / size) + 1

		local function cell(x, z)
			return math.floor((x - x0) / size + 0.5), math.floor((z - z0) / size + 0.5)
		end

		local si, sj = cell(start.X, start.Z)
		local gi, gj = cell(goal.X, goal.Z)
		local first, last = sj * wide + si, gj * wide + gi
		local known = {}

		local function at(index)
			local value = known[index]

			if value == nil then
				value = cost(x0 + (index % wide) * size, z0 + (index // wide) * size)

				if value == nil then
					value = false
				end

				known[index] = value
			end

			return value
		end

		local best, from, done = { [first] = 0 }, {}, {}
		local heap = {}

		local function push(priority, index)
			local n = #heap + 1
			heap[n] = { priority, index }

			while n > 1 and heap[n // 2][1] > heap[n][1] do
				heap[n], heap[n // 2] = heap[n // 2], heap[n]
				n //= 2
			end
		end

		local function pop()
			local top = heap[1]
			local n = #heap
			heap[1] = heap[n]
			heap[n] = nil
			n -= 1
			local i = 1

			while true do
				local child = i * 2

				if child > n then
					break
				end

				if child < n and heap[child + 1][1] < heap[child][1] then
					child += 1
				end

				if heap[i][1] <= heap[child][1] then
					break
				end

				heap[i], heap[child] = heap[child], heap[i]
				i = child
			end

			return top[2]
		end

		push(0, first)

		while #heap > 0 do
			local current = pop()

			if current == last then
				break
			end

			if not done[current] then
				done[current] = true
				local i, j = current % wide, current // wide

				for di = -1, 1 do
					for dj = -1, 1 do
						local a, b = i + di, j + dj

						if (di ~= 0 or dj ~= 0) and a >= 0 and b >= 0 and a < wide and b < deep then
							local index = b * wide + a
							local extra = index == last and 0 or at(index)

							if extra and (di == 0 or dj == 0 or (at(j * wide + a) and at(b * wide + i))) then
								local total = best[current] + math.sqrt(di * di + dj * dj) + extra * 2

								if not best[index] or total < best[index] then
									best[index], from[index] = total, current
									push(total + math.sqrt((a - gi) ^ 2 + (b - gj) ^ 2), index)
								end
							end
						end
					end
				end
			end
		end

		if first ~= last and not from[last] then
			return false
		end

		local cells = {}
		local index = last

		while index and index ~= first do
			table.insert(cells, 1, index)
			index = from[index]
		end

		local points = {}

		for _, each in ipairs(cells) do
			points[#points + 1] = { x0 + (each % wide) * size, z0 + (each // wide) * size, at(each) == 1 }
		end

		points[math.max(#points, 1)] = { goal.X, goal.Z, false }
		local corners = {}
		local ax, az = start.X, start.Z
		local i = 1

		while i <= #points do
			local reach = i

			if not points[i][3] then
				while
					reach < #points
					and not points[reach + 1][3]
					and clear(ax, az, points[reach + 1][1], points[reach + 1][2])
				do
					reach += 1
				end
			end

			corners[#corners + 1] = points[reach]
			ax, az = points[reach][1], points[reach][2]
			i = reach + 1
		end

		return corners
	end

	local function step(dt)
		frame += 1
		refresh()

		if #groups == 0 then
			return
		end

		local workspace = I.service("Workspace")
		local gravity = raw(workspace, "Gravity")
		local lowest = raw(workspace, "FallenPartsDestroyHeight") or -500
		local owners = {}

		for _, group in ipairs(groups) do
			group.movers = nil

			for _, part in ipairs(group.parts) do
				owners[part] = group
			end
		end

		if next(movers) ~= nil then
			moversOf(owners)
		end

		local awake = {}
		restingBoxes = {}

		for _, group in ipairs(groups) do
			local root = group.root

			if not nodes[root].locked then
				local rest = group.rest

				local still = rest
					and not group.movers
					and rest.cf == frameOf(root)
					and frame - rest.at < 30
					and (nodes[root].props.AssemblyLinearVelocity or zero) == zero
					and (nodes[root].props.AssemblyAngularVelocity or zero) == zero

				if still and not group.humanoid then
					for _, part in ipairs(group.parts) do
						if raw(part, "CanCollide") then
							local each = box(part)

							restingBoxes[#restingBoxes + 1] =
								{ each[1], each[2], each[3], each[4], each[5], each[6], owner = root }
						end
					end
				elseif not still then
					awake[#awake + 1] = group
				end
			end
		end

		if #awake == 0 then
			return
		end

		refreshColliders()
		local fallen = {}

		for _, group in ipairs(awake) do
			local node = nodes[group.root]
			local velocity, spin = node.props.AssemblyLinearVelocity or zero, node.props.AssemblyAngularVelocity or zero
			local mass = massOf(group)

			if group.humanoid then
				if not I.holdsStill(group.humanoid) then
					local before = frameOf(group.rootPart)
					stepCharacter(group, dt, gravity, velocity, spin, mass)

					if
						group.supported
						and not group.movers
						and frameOf(group.rootPart) == before
						and node.props.AssemblyLinearVelocity == zero
					then
						group.rest = { cf = frameOf(group.root), at = frame }
					end
				end
			else
				stepBody(group, dt, gravity, velocity, spin, mass)
			end

			if frameOf(group.root).Position.Y < lowest then
				if group.humanoid and raw(group.humanoid, "Health") > 0 then
					R.emit("fell out of the world " .. I.fullName(group.humanoid))
					I.kill(group.humanoid)
				elseif not group.humanoid then
					fallen[#fallen + 1] = group
				end
			end
		end

		for _, group in ipairs(fallen) do
			for _, part in ipairs(group.parts) do
				if not nodes[part].locked then
					R.emit("fell out of the world " .. I.fullName(part))
					methods.Destroy(part)
				end
			end
		end
	end

	function R.simulate(dt)
		local tracer = D.tracer
		D.tracer = nil
		local ok, problem = pcall(step, dt)
		D.tracer = tracer

		if not ok then
			error(problem, 0)
		end
	end
end