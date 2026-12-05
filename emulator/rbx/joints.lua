return function(D, I, api, R)
	local v3, f32 = D.v3, D.f32
	local nodes, methods, raw, derive = I.nodes, I.methods, I.raw, I.derive

	local KINDS =
		{
			Weld = 1,
			ManualWeld = 1,
			Snap = 1,
			Glue = 1,
			ManualGlue = 1,
			WeldConstraint = 2,
			RigidConstraint = 2,
			Motor = 3,
			Motor6D = 4,
		}

	local joints = setmetatable({}, { __mode = "k" })
	local added = 0

	local function part(joint, name)
		local value = nodes[joint].props[name]

		if value == nodes[joint] or value == nil then
			return nil
		end

		return nodes[value] and value or nil
	end

	local function world(instance)
		local above = instance

		while above do
			local node = nodes[above]

			if node.info.isa.WorldRoot then
				return above
			end

			above = node.Parent
		end

		return nil
	end

	local function links(joint)
		local node = nodes[joint]

		if node.locked or node.props.Enabled == false then
			return nil
		end

		local a, b

		if node.ClassName == "RigidConstraint" then
			local x, y = node.props.Attachment0, node.props.Attachment1

			for index, attachment in ipairs({ x, y }) do
				local at = attachment ~= node and attachment and nodes[attachment] and nodes[attachment].Parent

				while at and not nodes[at].info.isa.BasePart do
					at = nodes[at].Parent
				end

				if index == 1 then
					a = at or nil
				else
					b = at or nil
				end
			end
		else
			a, b = part(joint, "Part0"), part(joint, "Part1")
		end

		if not a or not b or a == b then
			return nil
		end

		local home = world(a)
		local kept = world(joint) == home

		if not kept and home and node.info.isa.JointInstance and nodes[home].ClassName == "Workspace" then
			local above = node.Parent

			while above and nodes[above].ClassName ~= "JointsService" do
				above = nodes[above].Parent
			end

			kept = above ~= nil
		end

		if not home or world(b) ~= home or not kept then
			return nil
		end

		return a, b
	end

	local lists = setmetatable({}, { __mode = "k" })
	local held = setmetatable({}, { __mode = "k" })
	local named = setmetatable({}, { __mode = "k" })
	local stamp = 0

	local function drop(entry, from)
		local list = lists[from]
		local at = list and table.find(list, entry)

		if at then
			list[at] = list[#list]
			list[#list] = nil
		end
	end

	local ROTATE = { Rotate = true, RotateP = true, RotateV = true }
	local ONE = { VectorForce = true, Torque = true, LinearVelocity = true, AngularVelocity = true }

	local function partAbove(attachment)
		local at = attachment and nodes[attachment] and nodes[attachment].Parent

		while at and not nodes[at].info.isa.BasePart do
			at = nodes[at].Parent
		end

		return at
	end

	local function loose(joint)
		local node = nodes[joint]
		return ROTATE[node.ClassName]
			or node.info.isa.Constraint
				and node.ClassName ~= "NoCollisionConstraint"
				and node.ClassName ~= "RigidConstraint"
	end

	local function ends(joint)
		local node = nodes[joint]

		if ROTATE[node.ClassName] then
			return part(joint, "Part0"), part(joint, "Part1")
		end

		local a, b = node.props.Attachment0, node.props.Attachment1
		return a ~= node and partAbove(a) or nil, b ~= node and partAbove(b) or nil
	end

	local function looseLinks(joint)
		local node = nodes[joint]

		if node.locked or node.props.Enabled == false then
			return nil
		end

		local a, b = ends(joint)

		if ONE[node.ClassName] then
			b = nil
		elseif not a or not b or a == b then
			return nil
		end

		local home = a and world(a)

		if not home or b and world(b) ~= home then
			return nil
		end

		if world(joint) ~= home then
			local above = node.Parent

			while above and nodes[above].ClassName ~= "JointsService" do
				above = nodes[above].Parent
			end

			if not (ROTATE[node.ClassName] and above) then
				return nil
			end
		end

		return a, b
	end

	local function refresh(joint)
		local other = loose(joint)
		local first, second

		if other then
			first, second = ends(joint)
		else
			first, second = part(joint, "Part0"), part(joint, "Part1")
		end

		local watched = { first, second }

		if nodes[joint].ClassName == "RigidConstraint" or other and not ROTATE[nodes[joint].ClassName] then
			local node = nodes[joint]

			for _, side in ipairs({ "Attachment0", "Attachment1" }) do
				local attachment = node.props[side]

				if attachment and attachment ~= node then
					table.insert(watched, attachment)
				end
			end
		end

		for _, each in pairs(watched) do
			named[each] = named[each] or {}

			if not table.find(named[each], joint) then
				table.insert(named[each], joint)
			end
		end

		local a, b

		if other then
			a, b = looseLinks(joint)
		else
			a, b = links(joint)
		end

		local entry = held[joint]

		if entry and entry.a == a and entry.b == b then
			return
		end

		if entry then
			drop(entry, entry.a)

			if entry.b then
				drop(entry, entry.b)
			end

			held[joint] = nil

			if entry.rigid and I.gridLink then
				I.gridLink(entry.a, entry.b, false)
			end
		end

		if a then
			stamp += 1

			entry =
				{ joint = joint, a = a, b = b, stamp = stamp, kind = KINDS[nodes[joint].ClassName], rigid = not other }

			local function add()
				held[joint] = entry

				for _, each in pairs({ a, b }) do
					lists[each] = lists[each] or {}
					table.insert(lists[each], entry)
				end
			end

			if entry.rigid and I.onJoinRoots then
				I.onJoinRoots(a, b, add)
			else
				add()
			end

			if entry.rigid and I.gridLink then
				I.gridLink(a, b, true)
			end
		end
	end

	table.insert(I.onChanged, function(instance, key)
		if
			(key == "Attachment0" or key == "Attachment1" or key == "Enabled" or key == "Part0" or key == "Part1")
			and loose(instance)
		then
			refresh(instance)
		end
	end)

	table.insert(I.onMoved, function(moved)
		local pending = {}

		for _, instance in ipairs(moved) do
			pending[instance] = true
		end

		local function arrived(joint)
			if
				not pending[joint]
				and not pending[part(joint, "Part0") or joint]
				and not pending[part(joint, "Part1") or joint]
			then
				refresh(joint)
			end
		end

		local order = {}

		if #moved > 0 then
			local function take(instance, isRoot)
				if isRoot then
					order[#order + 1] = instance
				end

				for _, child in ipairs(nodes[instance].children) do
					if pending[child] then
						take(child, false)
					end
				end

				if not isRoot then
					order[#order + 1] = instance
				end
			end

			take(moved[1], true)

			if #order ~= #moved then
				order = moved
			end
		end

		if I.gridArrive then
			local waiting = table.clone(pending)

			local function link(joint)
				if not KINDS[nodes[joint].ClassName] or waiting[joint] then
					return
				end

				local a, b = links(joint)

				if a and not waiting[a] and not waiting[b] then
					I.gridLink(a, b, true)
				end
			end

			for _, instance in ipairs(order) do
				waiting[instance] = nil
				I.gridArrive(instance)
				local mine = named[instance]

				if mine then
					for i = #mine, 1, -1 do
						link(mine[i])
					end
				end

				if KINDS[nodes[instance].ClassName] then
					link(instance)
				end
			end
		end

		local function unlist(joint)
			local entry = held[joint]

			if entry and entry.rigid and not links(joint) then
				drop(entry, entry.a)

				if entry.b then
					drop(entry, entry.b)
				end
			end
		end

		for _, instance in ipairs(order) do
			local mine = named[instance]

			for i = mine and #mine or 0, 1, -1 do
				unlist(mine[i])
			end

			unlist(instance)
		end

		for _, instance in ipairs(moved) do
			pending[instance] = nil
			local mine = named[instance]

			if mine then
				for i = #mine, 1, -1 do
					arrived(mine[i])
				end
			end

			if nodes[instance] and (KINDS[nodes[instance].ClassName] or loose(instance)) then
				arrived(instance)

				if KINDS[nodes[instance].ClassName] and not pending[instance] then
					I.settleJoint(instance)
				end
			end
		end
	end)

	local function jointsOf(self)
		local out = {}

		for _, entry in ipairs(lists[self] or {}) do
			if entry.rigid and links(entry.joint) then
				out[#out + 1] = entry
			end
		end

		return out
	end

	local function listed()
		local out = {}

		for joint in pairs(joints) do
			local entry = held[joint]

			if entry and entry.rigid and links(joint) then
				out[#out + 1] = entry
			end
		end

		table.sort(out, function(x, y)
			return x.stamp < y.stamp
		end)

		return out
	end

	I.activeJoints = listed

	function I.jointsByAge(self)
		local links = {}

		for _, entry in ipairs(lists[self] or {}) do
			if entry.rigid then
				links[#links + 1] = entry
			end
		end

		table.sort(links, function(x, y)
			return nodes[x.joint].serial < nodes[y.joint].serial
		end)

		local out = {}

		for _, link in ipairs(links) do
			out[#out + 1] = link.a == self and link.b or link.a
		end

		return out
	end

	function I.jointedTo(self)
		local out = {}

		for _, link in ipairs(jointsOf(self)) do
			out[#out + 1] = link.a == self and link.b or link.a
		end

		return out
	end

	local function component(self)
		local seen, order, all, taken = { [self] = true }, { self }, {}, {}
		local i = 1

		while order[i] do
			local current = order[i]
			i += 1

			for _, link in ipairs(jointsOf(current)) do
				if not taken[link] then
					taken[link] = true
					all[#all + 1] = link
				end

				local other = link.a == current and link.b or link.a

				if not seen[other] then
					seen[other] = true
					order[#order + 1] = other
				end
			end
		end

		return order, all
	end

	local function anchored(self)
		return raw(self, "Anchored") == true
	end

	local function rank(self)
		local size = raw(self, "Size")
		local x, y, z = size.X, size.Y, size.Z
		local area = math.max(x * y, y * z, x * z)
		local node = nodes[self]

		if node.info.isa.Seat or node.info.isa.VehicleSeat then
			area *= 20
		elseif node.Name == "HumanoidRootPart" then
			area *= 10
		elseif node.Name == "Torso" then
			area *= 5
		end

		return {
			anchored(self) and 1 or 0,
			raw(self, "Massless") and 0 or 1,
			raw(self, "RootPriority") or 0,
			area,
			node.serial,
		}
	end

	local function better(a, b)
		local x, y = rank(a), rank(b)

		for i = 1, #x do
			if x[i] ~= y[i] then
				return x[i] > y[i]
			end
		end

		return false
	end

	function I.rootFirst(a, b)
		return a == b or better(a, b)
	end

	local function assembly(self)
		local members, all = component(self)
		local parent, fixed = {}, {}

		for _, member in ipairs(members) do
			parent[member] = member
			fixed[member] = anchored(member) and member or nil
		end

		local function find(x)
			while parent[x] ~= x do
				x = parent[x]
			end

			return x
		end

		local ordered = table.clone(all)

		table.sort(ordered, function(x, y)
			if x.kind ~= y.kind then
				return x.kind < y.kind
			end

			return nodes[x.joint].serial > nodes[y.joint].serial
		end)

		for _, link in ipairs(ordered) do
			if parent[link.a] and parent[link.b] then
				local a, b = find(link.a), find(link.b)

				if a ~= b and not (fixed[a] and fixed[b]) then
					parent[a] = b
					fixed[b] = fixed[b] or fixed[a]
				end
			end
		end

		local root = find(self)
		local group, best = {}, nil

		for _, member in ipairs(members) do
			if find(member) == root then
				group[#group + 1] = member

				if not best or better(member, best) then
					best = member
				end
			end
		end

		return best, group
	end

	derive("BasePart", "AssemblyRootPart", function(self)
		if not world(self) then
			return nil
		end

		return (assembly(self))
	end)

	function methods.GetRootPart(self)
		return self.AssemblyRootPart
	end

	local function weight(self, root)
		if raw(self, "Massless") and self ~= root then
			return 0
		end

		return I.massOf(self)
	end

	local function centreOfMass(part)
		local own = I.massProperties(part)
		return own and part.CFrame:PointToWorldSpace(own.centre) or part.Position
	end

	local function body(self)
		if not world(self) then
			return I.massOf(self), centreOfMass(self), v3(0, 0, 0)
		end

		local root, group = assembly(self)
		local total, held = 0, false
		local base = centreOfMass(root)
		local sx, sy, sz = 0, 0, 0

		for _, member in ipairs(group) do
			local m = weight(member, root)
			local offset = centreOfMass(member) - base
			total = f32(total + m)
			sx, sy, sz = f32(sx + f32(offset.X * m)), f32(sy + f32(offset.Y * m)), f32(sz + f32(offset.Z * m))
			held = held or anchored(member)
		end

		local inverse = total ~= 0 and f32(1 / total) or 0
		local offset = v3(f32(sx * inverse), f32(sy * inverse), f32(sz * inverse))
		local center = base + offset

		return held and math.huge or total, center, offset
	end

	derive("BasePart", "AssemblyMass", function(self)
		local mass = body(self)
		return mass
	end)

	derive("BasePart", "AssemblyCenterOfMass", function(self)
		local _, center = body(self)
		return center
	end)

	local zero = v3(0, 0, 0)
	local kept = setmetatable({}, { __mode = "k" })
	local motionRoots = setmetatable({}, { __mode = "k" })

	I.onJoinRoots = function(a, b, link)
		if next(motionRoots) == nil then
			link()
			return
		end

		local one, two = assembly(a), assembly(b)
		link()
		local winner = assembly(a)

		for _, root in ipairs({ one, two }) do
			if root ~= winner then
				local props = nodes[root].props

				if motionRoots[root] then
					kept[root] = { props.AssemblyLinearVelocity or zero, props.AssemblyAngularVelocity or zero }
				end

				props.AssemblyLinearVelocity, props.AssemblyAngularVelocity = nil, nil
				motionRoots[root] = nil
			end
		end
	end

	local function holder(self)
		if not world(self) then
			return self
		end

		local root, group = assembly(self)
		local props = nodes[root].props

		if props.AssemblyLinearVelocity == nil and props.AssemblyAngularVelocity == nil then
			local held = kept[root]

			if held then
				kept[root] = nil
				props.AssemblyLinearVelocity, props.AssemblyAngularVelocity = held[1], held[2]
			end
		end

		return root, group
	end

	local reading = false

	local function remember(self)
		if reading or next(motionRoots) == nil and next(kept) == nil or not world(self) then
			return
		end

		local root = holder(self)

		if self == root then
			return
		end

		local linear, angular =
			nodes[root].props.AssemblyLinearVelocity or zero, nodes[root].props.AssemblyAngularVelocity or zero
		local from, queue = { [root] = root }, { root }

		for _, member in ipairs(queue) do
			for _, link in ipairs(jointsOf(member)) do
				local other = link.a == member and link.b or link.a

				if other and not from[other] then
					from[other] = member
					queue[#queue + 1] = other
				end
			end
		end

		local part = self
		reading = true

		while part and part ~= root do
			kept[part] = {
				linear + (angular == zero and zero or angular:Cross(part.Position - root.Position)),
				angular,
			}
			part = from[part]
		end

		reading = false
	end

	I.keepMotion = remember

	local plainClone = methods.Clone

	methods.Clone = function(self, ...)
		local held = kept[self]
		local made = plainClone(self, ...)

		if held and made then
			nodes[made].props.AssemblyLinearVelocity, nodes[made].props.AssemblyAngularVelocity = held[1], held[2]
		end

		return made
	end

	methods.clone = methods.Clone

	table.insert(R.physics, function()
		for root in pairs(motionRoots) do
			local node = nodes[root]

			if node and node.props.Anchored and world(root) then
				for _, link in ipairs(jointsOf(root)) do
					local other = link.a == root and link.b or link.a

					if other then
						remember(other)
					end
				end
			end
		end
	end)

	local readKeys = {
		AssemblyAngularVelocity = true,
		Velocity = true,
		RotVelocity = true,
		CFrame = true,
		Position = true,
		Orientation = true,
		Rotation = true,
		GetPivot = true,
		Clone = true,
	}

	local function byScript()
		for level = 3, 8 do
			local source = debug.info(level, "s")

			if not source then
				return false
			end

			if source ~= "[C]" and source ~= "instances" then
				return string.find(source, "Players.", 1, true) ~= nil
			end
		end

		return false
	end

	I.readMotion = function(self, key)
		if next(motionRoots) == nil or not readKeys[key] then
			return
		end

		local node = nodes[self]

		if key == "GetPivot" and node.info.isa.Model then
			self = node.props.PrimaryPart
			node = self and nodes[self]
		end

		if node and node.info.isa.BasePart and byScript() then
			remember(self)
		end
	end

	local function motion(self)
		local node = nodes[(holder(self))]
		return node.props.AssemblyLinearVelocity or zero, node.props.AssemblyAngularVelocity or zero
	end

	local function swing(self, angular, point)
		if angular == zero then
			return zero
		end

		return angular:Cross(point - holder(self).Position)
	end

	local function swingAbout(angular, offset)
		return angular == zero and zero or angular:Cross(offset)
	end

	local function centre(self)
		local _, _, offset = body(self)
		local root = holder(self)

		return root.Position + offset
	end

	local function keep(self, name, value)
		local root = holder(self)
		motionRoots[root] = true

		if (nodes[root].props[name] or zero) ~= value then
			I.store(root, name, value)
		end
	end

	local function spin(self, value)
		local linear, angular = motion(self)
		local _, _, offset = body(self)
		local mine = linear + swingAbout(angular, offset)
		keep(self, "AssemblyAngularVelocity", value)
		keep(self, "AssemblyLinearVelocity", mine - swingAbout(value, offset))
	end

	derive("BasePart", "AssemblyAngularVelocity", function(self)
		return nodes[holder(self)].props.AssemblyAngularVelocity or zero
	end, function(self, _, value)
		spin(self, value)
	end)

	derive("BasePart", "AssemblyLinearVelocity", function(self)
		local linear, angular = motion(self)
		local _, _, offset = body(self)

		return linear + swingAbout(angular, offset)
	end, function(self, _, value)
		local _, angular = motion(self)
		local _, _, offset = body(self)
		keep(self, "AssemblyLinearVelocity", value - swingAbout(angular, offset))
	end)

	derive("BasePart", "Velocity", function(self)
		local linear, angular = motion(self)

		return linear + swing(self, angular, self.Position)
	end, function(self, _, value)
		local _, angular = motion(self)
		keep(self, "AssemblyLinearVelocity", value)
	end)

	derive("BasePart", "RotVelocity", function(self)
		local _, angular = motion(self)

		return angular
	end, function(self, _, value)
		keep(self, "AssemblyAngularVelocity", value)
	end)

	function methods.SetDesiredAngle(self, value)
		self.DesiredAngle = tonumber(value)
	end

	function methods.GetVelocityAtPosition(self, position)
		local linear, angular = motion(self)

		if angular == zero then
			return linear
		end

		return linear + swing(self, angular, position)
	end

	local function impulse(self, push, at)
		local mass, center = body(self)

		if mass == math.huge or mass <= 0 then
			return
		end

		local linear, angular = motion(self)
		keep(self, "AssemblyLinearVelocity", linear + push / mass)

		if at then
			local size = raw(self, "Size")
			local inertia = mass * (size.X * size.X + size.Y * size.Y + size.Z * size.Z) / 18
			keep(self, "AssemblyAngularVelocity", angular + (at - center):Cross(push) / inertia)
		end
	end

	function methods.ApplyImpulse(self, push)
		impulse(self, push)
	end

	function methods.ApplyImpulseAtPosition(self, push, at)
		impulse(self, push, at)
	end

	function methods.ApplyAngularImpulse(self, push)
		local mass = body(self)

		if mass == math.huge or mass <= 0 then
			return
		end

		local size = raw(self, "Size")
		local inertia = mass * (size.X * size.X + size.Y * size.Y + size.Z * size.Z) / 18
		local _, angular = motion(self)
		keep(self, "AssemblyAngularVelocity", angular + push / inertia)
	end

	local function referring(class, first, second, part)
		local out = {}

		for _, other in ipairs(methods.GetDescendants(I.service("Workspace"))) do
			local node = nodes[other]

			if node.info.isa[class] and (other[first] == part or other[second] == part) then
				out[#out + 1] = other
			end
		end

		table.sort(out, function(x, y)
			return nodes[x].serial < nodes[y].serial
		end)

		return out
	end

	function methods.GetNoCollisionConstraints(self)
		local out = {}

		for _, joint in ipairs(referring("NoCollisionConstraint", "Part0", "Part1", self)) do
			if joint.Enabled then
				out[#out + 1] = joint
			end
		end

		return out
	end

	function methods.GetConstraints(self)
		return referring("Constraint", "Attachment0", "Attachment1", self)
	end

	function methods.GetJoints(self)
		local out = {}

		if not world(self) then
			return out
		end

		for _, entry in ipairs(lists[self] or {}) do
			local a = if entry.rigid then links(entry.joint) else looseLinks(entry.joint)

			if a then
				out[#out + 1] = entry.joint
			end
		end

		return out
	end

	local function assemblyTree(members, root)
		local inside = {}

		for _, member in ipairs(members) do
			inside[member] = true
		end

		local function above(a, b)
			local x, y = rank(a), rank(b)

			for i = 1, 4 do
				if x[i] ~= y[i] then
					return x[i] > y[i]
				end
			end

			return false
		end

		local edges, taken = {}, {}

		for _, member in ipairs(members) do
			for _, link in ipairs(jointsOf(member)) do
				if not taken[link] and inside[link.a] and inside[link.b] then
					taken[link] = true
					edges[#edges + 1] = { link = link, best = above(link.b, link.a) and link.b or link.a }
				end
			end
		end

		table.sort(edges, function(x, y)
			if x.link.kind ~= y.link.kind then
				return x.link.kind < y.link.kind
			end

			if above(x.best, y.best) then
				return true
			elseif above(y.best, x.best) then
				return false
			end

			return x.link.stamp > y.link.stamp
		end)

		local parent = {}

		for _, member in ipairs(members) do
			parent[member] = member
		end

		local function find(x)
			while parent[x] ~= x do
				x = parent[x]
			end

			return x
		end

		local beside, used = {}, {}

		for _, edge in ipairs(edges) do
			local link = edge.link
			local a, b = find(link.a), find(link.b)

			if a ~= b then
				parent[a] = b
				used[link.joint] = true
				beside[link.a] = beside[link.a] or {}
				beside[link.b] = beside[link.b] or {}
				table.insert(beside[link.a], { table.find(lists[link.a], link) or 0, link.b })
				table.insert(beside[link.b], { table.find(lists[link.b], link) or 0, link.a })
			end
		end

		local children, seen, queue = {}, { [root] = true }, { root }

		while #queue > 0 do
			local at = table.remove(queue)

			for _, edge in ipairs(beside[at] or {}) do
				if not seen[edge[2]] then
					seen[edge[2]] = true
					children[at] = children[at] or {}
					table.insert(children[at], edge)
					table.insert(queue, edge[2])
				end
			end
		end

		for _, list in pairs(children) do
			table.sort(list, function(x, y)
				return x[1] > y[1]
			end)
		end

		return children, used
	end

	function methods.GetConnectedParts(self, recursive)
		if not recursive then
			local out = { self }

			if world(self) then
				for _, link in ipairs(jointsOf(self)) do
					out[#out + 1] = link.a == self and link.b or link.a
				end
			end

			return out
		end

		if not world(self) then
			return {}
		end

		local members = component(self)

		for _, member in ipairs(members) do
			if anchored(member) then
				local found, seen, stack = { self }, { [self] = true }, { self }

				while #stack > 0 do
					local at = table.remove(stack)

					for _, link in ipairs(jointsOf(at)) do
						local other = link.a == at and link.b or link.a

						if not seen[other] then
							seen[other] = true
							found[#found + 1] = other
							stack[#stack + 1] = other
						end
					end
				end

				return found
			end
		end

		local root = assembly(self)
		local children = assemblyTree(members, root)
		local found, stack = {}, { root }

		while #stack > 0 do
			local at = table.remove(stack)
			found[#found + 1] = at
			local list = children[at] or {}

			for i = #list, 1, -1 do
				stack[#stack + 1] = list[i][2]
			end
		end

		return found
	end

	local function active(self)
		local a, b = links(self)

		if not a or anchored(a) and anchored(b) then
			return false
		end

		local root, group = assembly(a)

		if not table.find(group, b) then
			return false
		end

		local _, used = assemblyTree(group, root)
		return used[self] == true
	end

	for class in pairs(KINDS) do
		derive(class, "Active", active)
	end

	local moving = false

	local function follow(member, value)
		if raw(member, "CFrame") == value then
			return
		end

		nodes[member].props.CFrame = value

		for _, hook in ipairs(I.onPartMoved) do
			hook(member)
		end
	end

	function I.carry(self, before, after)
		if moving or not world(self) then
			return
		end

		local members = component(self)

		if #members < 2 then
			return
		end

		moving = true
		local tracer = D.tracer
		D.tracer = nil
		local delta = after * before:Inverse()

		for _, member in ipairs(members) do
			if member ~= self then
				follow(member, delta * (raw(member, "CFrame") or D.CFrame.new()))
			end
		end

		D.tracer = tracer
		moving = false
	end

	function I.moveTogether(list, delta, pivot, target)
		local seen, all = {}, {}

		local function add(member)
			if not seen[member] then
				seen[member] = true
				all[#all + 1] = member
			end
		end

		for _, member in ipairs(list) do
			if not seen[member] and world(member) then
				for _, other in ipairs((component(member))) do
					add(other)
				end
			end

			add(member)
		end

		local targets = {}

		for i, member in ipairs(all) do
			local own = raw(member, "CFrame") or D.CFrame.new()
			targets[i] = own == pivot and target or delta * own
		end

		local was = moving
		moving = true

		for i, member in ipairs(all) do
			I.setFrame(member, targets[i])
		end

		moving = was
	end

	local transformed = setmetatable({}, { __mode = "k" })
	local pendingTransforms = {}
	local motors = setmetatable({}, { __mode = "k" })

	table.insert(I.onChanged, function(instance, key)
		if
			(key == "CurrentAngle" or key == "DesiredAngle" or key == "MaxVelocity") and nodes[instance].info.isa.Motor
		then
			if raw(instance, "MaxVelocity") ~= 0 and raw(instance, "CurrentAngle") ~= raw(instance, "DesiredAngle") then
				motors[instance] = true
			end
		end
	end)

	local function between(joint)
		local node = nodes[joint]
		local c0, c1 = raw(joint, "C0"), raw(joint, "C1")
		local isMotor = node.info.isa.Motor
		local isM6 = node.info.isa.Motor6D
		local turn = D.CFrame.new()

		if isMotor and not (isM6 and transformed[joint]) then
			local angle = D.f32(raw(joint, "CurrentAngle") or 0)

			if angle ~= 0 then
				local s, c = math.sin(angle), math.cos(angle)

				turn = D.CFrame.new(0, 0, 0, 0, 0, 0, 1)
					* D.CFrame.fromMatrix(
						v3(0, 0, 0),
						v3(D.f32(c), D.f32(s), 0),
						v3(-D.f32(s), D.f32(c), 0),
						v3(0, 0, 1)
					)
			end
		end

		local transform = isM6 and (raw(joint, "Transform") or D.CFrame.new()) or D.CFrame.new()
		return c0 * turn * transform * c1:Inverse(), turn * transform
	end

	local function settle(joint)
		local a, b = links(joint)

		if not a or nodes[joint].ClassName == "WeldConstraint" then
			return
		end

		local root = assembly(a)
		local placed, queue, i = { [root] = true }, { root }, 1

		while queue[i] do
			local at = queue[i]
			i += 1

			for _, link in ipairs(jointsOf(at)) do
				if link.kind ~= 2 then
					local other = link.a == at and link.b or link.a

					if not placed[other] then
						placed[other] = true
						queue[#queue + 1] = other

						if not anchored(other) then
							local across = between(link.joint)
							local target = link.a == at and at.CFrame * across or at.CFrame * across:Inverse()

							if raw(other, "CFrame") ~= target then
								moving = true
								follow(other, target)
								moving = false
							end
						end
					end
				end
			end
		end
	end

	function I.settleJoint(joint)
		settle(joint)
	end

	function I.assemblyRoot(self)
		return assembly(self)
	end

	function I.assemblyBody(self)
		return body(self)
	end

	function I.jointChanged(joint, moving)
		if I.physicsChanged then
			I.physicsChanged()
		end

		if not joints[joint] then
			added += 1
			joints[joint] = added
		end

		if not moving then
			refresh(joint)
			settle(joint)
		end
	end

	table.insert(I.onChanged, function(instance, key)
		if key == "Transform" and nodes[instance].info.isa.Motor6D then
			transformed[instance] = true
			pendingTransforms[instance] = true
		end
	end)

	table.insert(R.afterPreSimulation, function()
		for joint in pairs(pendingTransforms) do
			pendingTransforms[joint] = nil
			settle(joint)
		end

		for joint in pairs(motors) do
			local node = nodes[joint]

			if not links(joint) then
				continue
			end

			local current, desired, step =
				D.f32(raw(joint, "CurrentAngle") or 0),
				D.f32(raw(joint, "DesiredAngle") or 0),
				math.abs(D.f32(raw(joint, "MaxVelocity") or 0)) * 0.25

			local moved = false

			for _ = 1, 4 do
				local left = desired - current

				if step == 0 or math.abs(left) < step then
					break
				end

				current += left > 0 and step or -step
				moved = true
			end

			if moved then
				node.props.CurrentAngle = D.f32(current)
				settle(joint)
			else
				motors[joint] = nil
			end
		end
	end)

	function I.rewriteJoints(part)
		for _, link in ipairs(jointsOf(part)) do
			if link.kind ~= 2 then
				local joint = link.joint
				local _, middle = between(joint)

				if part == link.b then
					nodes[joint].props.C1 = part.CFrame:Inverse() * link.a.CFrame * raw(joint, "C0") * middle
				else
					nodes[joint].props.C0 = link.a.CFrame:Inverse()
						* link.b.CFrame
						* raw(joint, "C1")
						* middle:Inverse()
				end
			end
		end
	end

	function I.isJoint(class)
		return KINDS[class] ~= nil
	end

	local function breakJoints(self)
		local later = {}

		for _, link in ipairs(jointsOf(self)) do
			if nodes[link.joint].ClassName == "WeldConstraint" then
				later[#later + 1] = link.joint
			else
				link.joint.Parent = nil
			end
		end

		for _, joint in ipairs(later) do
			joint.Parent = nil
		end
	end

	function methods.BreakJoints(self)
		if nodes[self].info.isa.BasePart then
			breakJoints(self)
			return
		end

		for _, other in ipairs(I.walk(self, {})) do
			if nodes[other].info.isa.BasePart then
				breakJoints(other)
			end
		end
	end
	do
		local f32 = D.f32
		local ALIGNED, CLOSE, OVERLAP = f32(0.01), f32(0.01), f32(f32(0.1) - f32(1e-7))
		local SQUARE = { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }
		local WEDGE_SIDE = { { -1, -1 }, { 1, 1 }, { -1, 1 } }
		local CORNER_X = { { -1, -1 }, { -1, 1 }, { 1, -1 } }
		local CORNER_Z = { { -1, -1 }, { 1, -1 }, { 1, 1 } }
		local FACES = { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 1, -1 }, { 2, -1 }, { 3, -1 } }

		local function outline(shape, axis, side)
			if shape == "Block" then
				return SQUARE
			elseif shape == "Cylinder" then
				return axis == 1 and SQUARE or nil
			elseif shape == "Wedge" then
				if (axis == 2 and side == -1) or (axis == 3 and side == 1) then
					return SQUARE
				end

				return axis == 1 and WEDGE_SIDE or nil
			elseif shape == "CornerWedge" then
				if axis == 2 and side == -1 then
					return SQUARE
				elseif axis == 1 and side == 1 then
					return CORNER_X
				elseif axis == 3 and side == -1 then
					return CORNER_Z
				end
			end

			return nil
		end

		local function body(part)
			local frame = part.CFrame
			local x, y, z, a, b, c, d, e, f, g, h, i = frame:GetComponents()
			local size = part.Size
			local class = nodes[part].ClassName
			local shape = class == "Terrain" and "Faceless" or I.shapeOf and I.shapeOf(part) or "Block"

			if class == "TrussPart" or class == "MeshPart" then
				shape = "Block"
			end

			return {
				frame = frame,
				pos = { x, y, z },
				rows = { { a, b, c }, { d, e, f }, { g, h, i } },
				half = { size.X * 0.5, size.Y * 0.5, size.Z * 0.5 },
				shape = shape,
			}
		end

		local function column(rows, axis)
			return { rows[1][axis], rows[2][axis], rows[3][axis] }
		end

		local function dot(a, b)
			return f32(f32(f32(a[1] * b[1]) + f32(a[2] * b[2])) + f32(a[3] * b[3]))
		end

		local function toWorld(of, p)
			local out = {}

			for i = 1, 3 do
				out[i] = f32(dot(of.rows[i], p) + of.pos[i])
			end

			return out
		end

		local function faceCentre(of, axis, side)
			local c = { 0, 0, 0 }
			c[axis] = side * of.half[axis]

			return c
		end

		local function matched(a, b)
			local out = {}

			for axis = 1, 3 do
				local mine = column(a.rows, axis)
				local dots, best = {}, 1

				for theirs = 1, 3 do
					dots[theirs] = dot(mine, column(b.rows, theirs))

					if math.abs(dots[theirs]) > math.abs(dots[best]) then
						best = theirs
					end
				end

				local u, v = dots[best % 3 + 1], dots[(best + 1) % 3 + 1]

				if not (math.sqrt(u * u + v * v) <= ALIGNED) then
					return nil
				end

				out[axis] = { best, dots[best] < 0 and -1 or 1 }
			end

			return out
		end

		local function overlaps(first, second)
			for _, one in ipairs({ first, second }) do
				for index, p0 in ipairs(one) do
					local p1 = one[index % #one + 1]
					local dx, dy = p1[1] - p0[1], p1[2] - p0[2]
					local ax, ay

					if dx == 0 then
						ax, ay = 1, 0
					elseif dy == 0 then
						ax, ay = 0, 1
					else
						local length = math.sqrt(dx * dx + dy * dy)
						ax, ay = dy / length, -dx / length
					end

					local function span(points)
						local low, high = math.huge, -math.huge

						for _, p in ipairs(points) do
							local along = ay == 0 and p[1] or ax == 0 and p[2] or p[1] * ax + p[2] * ay
							low, high = math.min(low, along), math.max(high, along)
						end

						return low, high
					end

					local low0, high0 = span(first)
					local low1, high1 = span(second)

					if not (f32(math.min(high0 - low1, high1 - low0)) > OVERLAP) then
						return false
					end
				end
			end

			return true
		end

		local function clip(subject, window)
			local mx, my = 0, 0

			for _, p in ipairs(window) do
				mx += p[1] / #window
				my += p[2] / #window
			end

			local points = subject

			for index, start in ipairs(window) do
				local finish = window[index % #window + 1]

				local function side(p)
					return (finish[1] - start[1]) * (p[2] - start[2]) - (finish[2] - start[2]) * (p[1] - start[1])
				end

				local inward = math.sign(side({ mx, my }))
				local input = points
				points = {}

				for at, p in ipairs(input) do
					local previous = input[(at - 2) % #input + 1]

					local function cross(a, b)
						local sa, sb = side(a), side(b)
						local t = sa / (sa - sb)

						return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
					end

					local here, there = side(p) * inward >= 0, side(previous) * inward >= 0

					if here and there then
						points[#points + 1] = p
					elseif here then
						points[#points + 1] = cross(previous, p)
						points[#points + 1] = p
					elseif there then
						points[#points + 1] = cross(previous, p)
					end
				end

				if #points == 0 then
					break
				end
			end

			return points
		end

		local function meets(a, axis, side, mine, b, axis2, side2, theirs)
			local centre = toWorld(b, faceCentre(b, axis2, side2))
			local u1, u2 = axis2 % 3 + 1, (axis2 + 1) % 3 + 1
			local u, v = column(b.rows, u1), column(b.rows, u2)
			local normal = column(b.rows, axis2)

			if side2 < 0 then
				normal = { -normal[1], -normal[2], -normal[3] }
			end

			local flat = {}

			for i, p in ipairs(theirs) do
				flat[i] = { p[1] * b.half[u1], p[2] * b.half[u2] }
			end

			local m1, m2 = axis % 3 + 1, (axis + 1) % 3 + 1
			local laid = {}

			for i, p in ipairs(mine) do
				local at = faceCentre(a, axis, side)
				at[m1], at[m2] = p[1] * a.half[m1], p[2] * a.half[m2]
				local world = toWorld(a, at)
				local off = { f32(world[1] - centre[1]), f32(world[2] - centre[2]), f32(world[3] - centre[3]) }
				laid[i] = { dot(off, u), dot(off, v), dot(off, normal) }
			end

			if not overlaps(flat, laid) then
				return false
			end

			local clipped = clip(laid, flat)

			for _, p in ipairs(clipped) do
				if not (math.abs(p[3]) <= CLOSE) then
					return false
				end
			end

			return #clipped > 0
		end

		local function touching(a, b)
			if a.shape == "Ball" or a.shape == "Faceless" or b.shape == "Ball" or b.shape == "Faceless" then
				return nil
			end

			local pairs_ = matched(a, b)

			if not pairs_ then
				return nil
			end

			for _, face in ipairs(FACES) do
				local axis, side = face[1], face[2]
				local mine = outline(a.shape, axis, side)

				if mine then
					local axis2, sign = pairs_[axis][1], pairs_[axis][2]
					local side2 = side * sign > 0 and -1 or 1
					local theirs = outline(b.shape, axis2, side2)

					if theirs and meets(a, axis, side, mine, b, axis2, side2, theirs) then
						return axis, side
					end
				end
			end

			return nil
		end

		local Z = -0

		local FRAMES = {
			[1] = { [1] = { 0, 0, 1, 0, 1, 0, -1, Z, Z }, [-1] = { Z, Z, -1, 0, 1, 0, 1, 0, 0 } },
			[2] = { [1] = { -1, Z, Z, 0, 0, 1, 0, 1, 0 }, [-1] = { 1, 0, 0, Z, Z, -1, 0, 1, 0 } },
			[3] = { [1] = { 1, 0, 0, 0, 1, 0, 0, 0, 1 }, [-1] = { -1, Z, Z, 0, 1, 0, Z, Z, -1 } },
		}

		local function worldOf(instance)
			local above = nodes[instance].Parent

			while above do
				if nodes[above].info.isa.WorldRoot then
					return above
				end

				above = nodes[above].Parent
			end

			return nil
		end

		local entered, ticket = setmetatable({}, { __mode = "k" }), 0
		local enteredIn = setmetatable({}, { __mode = "k" })

		local function track(moved)
			local ordered = moved

			if moved[2] then
				ordered = { moved[1] }
				local inside = {}

				for _, instance in ipairs(moved) do
					inside[instance] = true
				end

				local function after(instance)
					for _, child in ipairs(instance:GetChildren()) do
						after(child)

						if inside[child] then
							ordered[#ordered + 1] = child
						end
					end
				end

				after(moved[1])
			end

			for _, instance in ipairs(ordered) do
				if nodes[instance].info.isa.BasePart then
					local world = I.inGame(instance) and worldOf(instance) or nil

					if enteredIn[instance] ~= world then
						enteredIn[instance] = world
						ticket += 1
						entered[instance] = world and ticket or nil
					end
				end
			end
		end

		table.insert(I.onPlaced, track)
		table.insert(I.onMoved, track)

		local function listed(list)
			if type(list) ~= "table" then
				local kind = type(list)

				error(
					"Expected table argument, got "
						.. (typeof(list) == "Vector3" and "vector" or kind == "userdata" and "userdata" or kind),
					0
				)
			end

			local parts, seen = {}, {}

			local function walk(instance)
				if seen[instance] then
					return
				end

				seen[instance] = true

				if nodes[instance].info.isa.BasePart and nodes[instance].ClassName ~= "Terrain" then
					parts[#parts + 1] = instance
				end

				for _, child in ipairs(nodes[instance].children) do
					walk(child)
				end
			end

			local entries = {}

			for index = 1, rawlen(list) do
				local entry = rawget(list, index)

				if entry ~= nil then
					if typeof(entry) ~= "Instance" then
						error("Unable to cast value to Object", 0)
					end

					entries[#entries + 1] = entry
				end
			end

			for _, entry in ipairs(entries) do
				walk(entry)
			end

			return parts, seen
		end

		local NOT_UNJOINED =
			{ Rotate = true, RotateP = true, RotateV = true, VelocityMotor = true, WeldConstraint = true }

		local function joined(a, b)
			for _, joint in ipairs(methods.GetJoints(a)) do
				local class = nodes[joint].ClassName

				if class ~= "NoCollisionConstraint" and class ~= "VelocityMotor" and joint.Enabled ~= false then
					if nodes[joint].info.isa.Constraint and class ~= "WeldConstraint" then
						local x, y = joint.Attachment0, joint.Attachment1
						local p, q = x and x:FindFirstAncestorWhichIsA("BasePart"), y and y:FindFirstAncestorWhichIsA("BasePart")

						if (p == a and q == b) or (p == b and q == a) then
							return true
						end
					else
						local p, q = joint.Part0, joint.Part1

						if (p == a and q == b) or (p == b and q == a) then
							return true
						end
					end
				end
			end

			return false
		end

		function methods.UnjoinFromOutsiders(self, ...)
			if select("#", ...) < 1 then
				error("Argument 1 missing or nil", 0)
			end

			local parts, seen = listed((...))
			local removed, taken = {}, {}

			for _, part in ipairs(parts) do
				if worldOf(part) == self then
					for _, joint in ipairs(methods.GetJoints(part)) do
						local node = nodes[joint]

						if
							not taken[joint]
							and node.info.isa.JointInstance
							and not NOT_UNJOINED[node.ClassName]
							and joint.Enabled ~= false
						then
							local p, q = joint.Part0, joint.Part1
							local other = p == part and q or q == part and p or nil

							if other and other ~= part and not seen[other] and worldOf(other) == self then
								local world = worldOf(joint)

								local service = nodes[joint].Parent
									and nodes[nodes[joint].Parent].ClassName == "JointsService"

								if world == self or service then
									taken[joint] = true
									removed[#removed + 1] = joint
								end
							end
						end
					end
				end
			end

			for _, joint in ipairs(removed) do
				joint.Parent = nil
			end
		end

		local MODES = { All = 0, Surface = 1, None = 2 }

		function methods.JoinToOutsiders(self, ...)
			local list, mode = ...

			if mode == nil then
				error("Argument 2 missing or nil", 0)
			end

			local name

			if typeof(mode) == "EnumItem" and tostring(mode.EnumType) == "JointCreationMode" then
				name = mode.Name
			elseif type(mode) == "string" and MODES[mode] then
				name = mode
			elseif type(mode) == "number" and mode == mode and math.abs(mode) < math.huge then
				local cut = mode >= 0 and math.floor(mode) or math.ceil(mode)

				for key, value in pairs(MODES) do
					if value == cut then
						name = key
					end
				end
			end

			if not name then
				error("Unable to cast " .. I.arguments.castName(mode) .. " to JointCreationMode", 0)
			end

			local parts, seen = listed(list)

			if name == "None" or #parts == 0 then
				return
			end

			local candidates = {}

			for index, other in ipairs(I.walk(self, {})) do
				if
					nodes[other].info.isa.BasePart
					and nodes[other].ClassName ~= "Terrain"
					and not seen[other]
					and worldOf(other) == self
				then
					candidates[#candidates + 1] = { other, entered[other] or 0, index }
				end
			end

			table.sort(candidates, function(a, b)
				if a[2] ~= b[2] then
					return a[2] < b[2]
				end

				return a[3] < b[3]
			end)

			for _, part in ipairs(parts) do
				if worldOf(part) == self then
					local mine = body(part)

					for _, candidate in ipairs(candidates) do
						local other = candidate[1]
						local theirs = body(other)
						local near = true

						for i = 1, 3 do
							local a, b = 0.02, 0

							for j = 1, 3 do
								a += math.abs(mine.rows[i][j]) * mine.half[j]
								b += math.abs(theirs.rows[i][j]) * theirs.half[j]
							end

							near = near and math.abs(mine.pos[i] - theirs.pos[i]) <= a + b
						end

						if near and not joined(part, other) then
							local axis, side = touching(mine, theirs)

							if axis then
								local at = faceCentre(mine, axis, side)
								local c0 = D.CFrame.new(at[1], at[2], at[3], table.unpack(FRAMES[axis][side]))
								local weld = I.create("Weld", "Weld", nil)
								weld.Part0 = part
								weld.Part1 = other
								weld.C0 = c0
								weld.C1 = theirs.frame:Inverse() * (mine.frame * c0)
								weld.Parent = part
							end
						end
					end
				end
			end
		end
	end

	function methods.MakeJoints() end

	function methods.IsGrounded(self)
		local members = component(self)

		for _, member in ipairs(members) do
			if anchored(member) then
				return true
			end
		end

		return false
	end

	local function holding(self)
		local above = nodes[self].Parent

		if above and nodes[above].info.isa.BasePart then
			return raw(above, "CFrame") or D.CFrame.new()
		end

		if above and nodes[above].info.isa.Attachment then
			return holding(above) * (nodes[above].props.CFrame or D.CFrame.new())
		end

		return D.CFrame.new()
	end

	local function localFrame(self)
		return nodes[self].props.CFrame or D.CFrame.new()
	end

	local function degreesOf(x, y, z)
		return v3(D.f32(math.deg(x)), D.f32(math.deg(y)), D.f32(math.deg(z)))
	end

	local function place(self, value)
		local before = localFrame(self)

		if before == value then
			return
		end

		local turned = before.Rotation ~= value.Rotation
		local moved = before.Position ~= value.Position
		local firstColumn = before.RightVector ~= value.RightVector
		nodes[self].props.CFrame = value

		if turned then
			for _, name in ipairs({
				"Axis",
				"WorldAxis",
				"SecondaryAxis",
				"WorldSecondaryAxis",
				"Orientation",
				"WorldOrientation",
			}) do
				if firstColumn or (name ~= "Axis" and name ~= "WorldAxis") then
					I.raise(self, "Changed", name)
				end
			end
		end

		if moved then
			I.raise(self, "Changed", "Position")
			I.raise(self, "Changed", "WorldPosition")
		end

		I.changed(self, "CFrame", value)
		I.raise(self, "Changed", "WorldCFrame")
	end

	derive("Attachment", "CFrame", localFrame, function(self, _, value)
		place(self, D.attachmentCFrame(value))
	end)

	local function setAxis(self, value, second)
		local cf = localFrame(self)
		local x, y = cf.RightVector, cf.UpVector
		local length = value.Magnitude

		if second then
			if x:Cross(value).Magnitude < 9.95e-5 then
				return
			end

			y = (value - x * x:Dot(value)).Unit
		else
			if length < 9.95e-5 then
				return
			end

			local to = length == length and value.Unit or value
			local c = x:Dot(to)

			if c < -0.999999 then
				y = y
			else
				local k = x:Cross(to)
				y = y * c + k:Cross(y) + k * (k:Dot(y) / (1 + c))
			end

			x = to
		end

		place(self, D.CFrame.fromMatrix(cf.Position, x, y, x:Cross(y)))
	end

	for _, prefix in ipairs({ "", "World" }) do
		local world = prefix == "World"

		local function read(self)
			if world then
				return holding(self) * localFrame(self)
			end

			return localFrame(self)
		end

		local function write(self, value)
			if world then
				value = holding(self):Inverse() * value
			end

			place(self, value)
		end

		if world then
			derive("Attachment", "WorldCFrame", read, function(self, _, value)
				write(self, value)
			end)
		end

		derive("Attachment", prefix .. "Position", function(self)
			return read(self).Position
		end, function(self, _, value)
			local cf = read(self)
			write(self, cf.Rotation + value)
		end)

		derive("Attachment", prefix .. "Orientation", function(self)
			local x, y, z = read(self):ToOrientation()
			return degreesOf(x, y, z)
		end, function(self, _, value)
			write(
				self,
				D.CFrame.fromOrientation(math.rad(value.X), math.rad(value.Y), math.rad(value.Z)) + read(self).Position
			)
		end)

		derive("Attachment", prefix .. "Rotation", function(self)
			local x, y, z = read(self):ToEulerAnglesXYZ()
			return degreesOf(x, y, z)
		end, function(self, _, value)
			write(
				self,
				D.CFrame.fromEulerAnglesXYZ(math.rad(value.X), math.rad(value.Y), math.rad(value.Z))
					+ read(self).Position
			)
		end)

		for _, axisName in ipairs({ "Axis", "SecondaryAxis" }) do
			local second = axisName == "SecondaryAxis"

			derive("Attachment", prefix .. axisName, function(self)
				local cf = read(self)

				if second then
					return cf.UpVector
				end

				return cf.RightVector
			end, function(self, _, value)
				if world then
					value = holding(self):VectorToObjectSpace(value)
				end

				setAxis(self, value, second)
			end)
		end
	end

	function methods.SetAxis(self, value)
		setAxis(self, value, false)
	end

	function methods.SetSecondaryAxis(self, value)
		setAxis(self, value, true)
	end

	function methods.GetAxis(self)
		return localFrame(self).RightVector
	end

	function methods.GetSecondaryAxis(self)
		return localFrame(self).UpVector
	end

	derive("Humanoid", "MaxHealth", function(self)
		return raw(self, "MaxHealth")
	end, function(self, _, value)
		local limit = value == value and math.max(value, 0) or 0
		limit = f32(limit)

		if limit == raw(self, "MaxHealth") then
			return
		end

		I.store(self, "MaxHealth", limit)
		I.raise(self, "HealthChanged", raw(self, "Health"))
	end)
end