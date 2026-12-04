return function(D, I, api, R)
	local data = D.data
	local nodes, methods, emit = I.nodes, I.methods, R.emit

	local function plain(message)
		error(message, 0)
	end

	local function parse(text)
		local position = 1

		local function skip()
			local from = position
			position = text:find("%S", position) or #text + 1

			return position > from
		end

		local function name(what)
			local found = text:match("^[%w_%-]+", position)

			if not found then
				plain("Expected identifier for " .. what)
			end

			position += #found
			return found
		end

		local function value()
			skip()
			local quote = text:sub(position, position)

			if quote == '"' or quote == "'" then
				local stop = text:find(quote, position + 1, true)

				if not stop then
					plain("Expected a property value")
				end

				local found = text:sub(position + 1, stop - 1)
				position = stop + 1

				return found
			end

			local found = text:match("^[%w_%-%.]+", position)

			if not found then
				plain("Expected a property value")
			end

			position += #found
			return found
		end

		local list

		local function compound()
			local filters = {}

			while true do
				local ch = text:sub(position, position)

				if ch == "." then
					position += 1
					table.insert(filters, { "tag", name("a tag name") })
				elseif ch == "#" then
					position += 1
					table.insert(filters, { "name", name("a name") })
				elseif ch == "[" then
					position += 1
					skip()
					local kind = "property"

					if text:sub(position, position) == "$" then
						kind = "attribute"
						position += 1
					end

					local key = name(kind == "attribute" and "an attribute name" or "a property name")
					skip()
					local wanted

					if text:sub(position, position) == "=" then
						position += 1
						wanted = value()
						skip()
					end

					if text:sub(position, position) ~= "]" then
						plain("Expected ']'")
					end

					position += 1
					table.insert(filters, { kind, key, wanted })
				elseif ch == ":" then
					position += 1
					local pseudo = name("a pseudo-class")

					if pseudo ~= "not" and pseudo ~= "has" then
						plain("Pseudo-class '" .. pseudo .. "' filter is not supported")
					end

					if text:sub(position, position) ~= "(" then
						plain("Expected '('")
					end

					position += 1
					local inner = list()

					if text:sub(position, position) ~= ")" then
						plain("Expected ')'")
					end

					position += 1
					table.insert(filters, { pseudo, inner })
				elseif ch:match("[%w_]") then
					table.insert(filters, { "class", name("a class name") })
				else
					return filters
				end
			end
		end

		local function combinator()
			if text:sub(position, position + 1) == ">>" then
				position += 2
				return ">>"
			elseif text:sub(position, position) == ">" then
				position += 1
				return ">"
			end

			return nil
		end

		list = function()
			local alternatives = {}

			while true do
				skip()
				local steps = {}
				local before = combinator()

				while true do
					skip()
					local filters = compound()

					if #filters == 0 then
						local nothing = #steps == 0 and not before and position > #text

						plain(
							nothing and "Expected at least one combinator or a filter" or "Expected at least one filter"
						)
					end

					table.insert(steps, { filters = filters, before = before })
					local spaced = skip()
					before = combinator()

					if not before then
						local ch = text:sub(position, position)

						if spaced and ch ~= "" and ch ~= "," and ch ~= ")" then
							before = ">>"
						else
							break
						end
					end
				end

				table.insert(alternatives, steps)

				if text:sub(position, position) ~= "," then
					return alternatives
				end

				position += 1
			end
		end

		local alternatives = list()

		if position <= #text then
			plain("Expected at least one filter")
		end

		return alternatives
	end

	local function below(instance, root)
		local node = nodes[instance]

		while node and node.Parent do
			if node.Parent == root then
				return true
			end

			node = nodes[node.Parent]
		end

		return false
	end

	local matches

	local function passes(instance, filter)
		local node = nodes[instance]
		local kind = filter[1]

		if kind == "class" then
			return node.info.isa[filter[2]] == true
		elseif kind == "tag" then
			return table.find(node.tags, filter[2]) ~= nil
		elseif kind == "name" then
			return node.Name == filter[2]
		elseif kind == "attribute" then
			local found = node.attributes[filter[2]]
			return found ~= nil and (filter[3] == nil or tostring(found) == filter[3])
		elseif kind == "property" then
			local ok, found = pcall(function()
				return (instance :: any)[filter[2]]
			end)

			if not ok then
				return false
			end

			if filter[3] == nil then
				return found ~= nil and found ~= false
			end

			if typeof(found) == "EnumItem" then
				return found.Name == filter[3] or tostring(found) == filter[3]
			end

			return tostring(found) == filter[3]
		elseif kind == "not" then
			return not matches(instance, filter[2], nil)
		elseif kind == "has" then
			for _, other in ipairs(I.walk(instance, {})) do
				if matches(other, filter[2], instance) then
					return true
				end
			end

			return false
		end

		return false
	end

	local function all(instance, filters)
		for _, filter in ipairs(filters) do
			if not passes(instance, filter) then
				return false
			end
		end

		return true
	end

	local function chain(instance, steps, index, root)
		if not all(instance, steps[index].filters) then
			return false
		end

		local before = steps[index].before

		if not before then
			return true
		end

		local parent = nodes[instance].Parent

		if index == 1 then
			if not root then
				return true
			end

			return before == ">>" or parent == root
		end

		while parent and parent ~= root do
			if chain(parent, steps, index - 1, root) then
				return true
			end

			if before == ">" then
				break
			end

			parent = nodes[parent].Parent
		end

		return false
	end

	matches = function(instance, alternatives, root)
		for _, steps in ipairs(alternatives) do
			if chain(instance, steps, #steps, root) then
				return true
			end
		end

		return false
	end

	local function query(self, alternatives)
		local out = {}
		local below = I.walk(self, {})

		for _, steps in ipairs(alternatives) do
			for _, other in ipairs(below) do
				if chain(other, steps, #steps, self) then
					table.insert(out, other)
				end
			end
		end

		return out
	end

	if api.signatures.Instance and api.signatures.Instance.QueryDescendants then
		api.signatures.Instance.QueryDescendants.raw = true
	end

	function methods.QueryDescendants(self, ...)
		local text = ...

		if select("#", ...) == 0 then
			error("\1missing argument #2 (string expected)", 0)
		end

		if type(text) ~= "string" and type(text) ~= "number" then
			error(string.char(1) .. "invalid argument #2 (string expected, got " .. typeof(text) .. ")", 0)
		end

		emit("QueryDescendants " .. I.fullName(self) .. " " .. tostring(text))

		if text == "" then
			return {}
		end

		return query(self, parse(tostring(text)))
	end

	local handles = {}
	local assignable = { OnAdded = true, OnRemoved = true, OnChanged = true, OnItemAdded = true, OnItemRemoved = true }

	local function current(state, instance)
		local node = nodes[instance]
		return not node.locked and below(instance, state.root) and matches(instance, state.selector, state.root)
	end

	local function call(state, callback, ...)
		local fn = state.callbacks[callback]

		if fn then
			R.run(coroutine.create(fn), ...)
		end
	end

	local function refresh(state, instance, property)
		if state.destroyed then
			return
		end

		local now, was = current(state, instance), state.held[instance]

		if now and not was then
			state.held[instance] = true
			state.members[table.find(state.members, false) or #state.members + 1] = instance
			call(state, "OnAdded", instance)

			if property then
				call(state, "OnChanged", instance, property)
			end
		elseif was and not now then
			state.held[instance] = nil
			state.members[table.find(state.members, instance)] = false
			call(state, "OnRemoved", instance)
		elseif was and property then
			call(state, "OnChanged", instance, property)
		end
	end

	local function record(state, instance, property)
		state.pending[instance] = (state.pending[instance] or 0) + 1

		R.later(function()
			state.pending[instance] = (state.pending[instance] or 1) > 1 and state.pending[instance] - 1 or nil
			refresh(state, instance, property)
		end)
	end

	local function held(state)
		local out = {}

		for _, instance in ipairs(state.members) do
			if instance then
				table.insert(out, instance)
			end
		end

		return out
	end

	local function retire(state)
		if state.destroyed then
			return
		end

		state.destroyed = true
		table.remove(handles, table.find(handles, state))
		local members = held(state)

		R.later(function()
			for _, instance in ipairs(members) do
				call(state, "OnRemoved", instance)
			end
		end)
	end

	table.insert(I.onPlaced, function(moved, parent)
		for _, state in ipairs(handles) do
			for _, instance in ipairs(moved) do
				local inside = parent ~= nil and below(instance, state.root)

				if inside and current(state, instance) then
					record(state, instance, "Parent")
				elseif state.held[instance] then
					record(state, instance, nil)
				end
			end
		end
	end)

	table.insert(I.onTagged, function(instance)
		for _, state in ipairs(handles) do
			if below(instance, state.root) then
				record(state, instance, nil)

				for _, other in ipairs(I.walk(instance, {})) do
					record(state, other, nil)
				end
			end
		end
	end)

	local late = {}

	table.insert(I.onChanging, function(instance, key)
		if #handles == 0 or key == "Parent" then
			return
		end

		for _, state in ipairs(handles) do
			if state.held[instance] or state.pending[instance] or below(instance, state.root) then
				if state.pending[instance] or not state.held[instance] then
					record(state, instance, key)
				else
					table.insert(late, { state, instance, key })
				end

				if key == "Name" then
					for _, other in ipairs(I.walk(instance, {})) do
						record(state, other, nil)
					end
				end
			end
		end
	end)

	table.insert(I.onChanged, function(instance)
		for index = #late, 1, -1 do
			if late[index][2] == instance then
				local entry = table.remove(late, index)

				R.later(function()
					refresh(entry[1], entry[2], entry[3])
				end)
			end
		end
	end)

	table.insert(I.onAttribute, function(instance)
		for _, state in ipairs(handles) do
			if below(instance, state.root) then
				record(state, instance, nil)
			end
		end
	end)

	table.insert(I.onDestroying, function(instance)
		for _, state in ipairs(handles) do
			if state.root == instance then
				R.later(function()
					retire(state)
				end)
			end
		end
	end)

	local meta = { __type = "CollectionHandle", __metatable = "The metatable is locked" }

	local function selfState(name, ...)
		if select("#", ...) == 0 then
			error("\1missing argument #1 to '" .. name .. "' (CollectionHandle expected)", 0)
		end

		local self = ...

		if typeof(self) ~= "CollectionHandle" then
			error(
				"\1invalid argument #1 to '" .. name .. "' (CollectionHandle expected, got " .. typeof(self) .. ")",
				0
			)
		end

		local state = data[self]

		if state.destroyed then
			plain("Collection does not exist")
		end

		return state
	end

	local members = {
		GetCount = host.cfunction(function(...)
			local state = selfState("GetCount", ...)
			local count = 0

			for _, instance in ipairs(held(state)) do
				if current(state, instance) then
					count += 1
				end
			end

			return count
		end, "GetCount"),
		Destroy = host.cfunction(function(...)
			retire(selfState("Destroy", ...))
		end, "Destroy"),
	}

	meta.__index = function(self, key)
		local state = data[self]

		if type(key) ~= "string" then
			error("\1invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
		end

		if state.destroyed then
			plain("Collection does not exist")
		end

		if key == "Query" then
			return state.query
		elseif key == "Root" then
			return state.root
		end

		return members[key] or plain(key .. " is not a valid member of CollectionHandle")
	end

	meta.__newindex = function(self, key, value)
		local state = data[self]

		if state.destroyed then
			plain("Collection does not exist")
		end

		key = tostring(key)

		if key == "Query" or key == "Root" then
			plain("Collection." .. key .. " is read-only and cannot be written to")
		end

		if type(value) ~= "function" then
			plain("Expected function, got " .. typeof(value))
		end

		if key:sub(1, 2) ~= "On" then
			plain(key .. " is not a valid signal name, must start with 'On'")
		end

		if not assignable[key] then
			plain(key .. " cannot be assigned to")
		end

		if state.callbacks[key] then
			plain("Callback " .. key .. " already assigned")
		end

		state.callbacks[key] = value
		local present = key == "OnAdded" and held(state) or {}

		if #present > 0 then
			R.later(function()
				for _, instance in ipairs(present) do
					if not state.destroyed and state.held[instance] then
						call(state, "OnAdded", instance)
					end
				end
			end)
		end
	end

	meta.__tostring = function()
		return "Collection"
	end

	D.seal(meta)

	function methods.CreateCollection(_, text, root)
		if text == nil then
			plain("Argument 1 missing or nil")
		end

		if root ~= nil and typeof(root) ~= "Instance" then
			plain("Unable to cast value to Object")
		end

		if type(text) ~= "string" and type(text) ~= "number" then
			plain("Expected at least one filter")
		end

		text = tostring(text)
		local selector = parse(text)
		root = root or I.service("Workspace")
		emit("CreateCollection " .. text .. " " .. I.fullName(root))
		local handle = host.userdata(meta)

		local state = {
			handle = handle,
			query = text,
			selector = selector,
			root = root,
			held = {},
			members = {},
			callbacks = {},
			pending = {},
		}

		data[handle] = state

		for _, instance in ipairs(query(root, selector)) do
			state.held[instance] = true
			table.insert(state.members, instance)
		end

		table.insert(handles, state)
		return handle
	end

	function methods.GetCollections(_, instance)
		if instance == nil then
			plain("Argument 1 missing or nil")
		end

		if typeof(instance) ~= "Instance" then
			plain("Unable to cast value to Object")
		end

		local out = {}

		for _, state in ipairs(handles) do
			if current(state, instance) then
				table.insert(out, state.handle)
			end
		end

		return out
	end

	local WARNING =
		": UseWorkspaceCollisionGroups is true, so this WorldModel's own collision groups are not the ones used for its simulation. If you meant to access or change the simulated groups, set UseWorkspaceCollisionGroups to false or edit them on the Workspace."

	local function registry(model)
		local node = nodes[model]
		node.groups = node.groups or { { name = "Default", mask = -1 } }

		return node.groups
	end

	local function slot(groups, name)
		for index = 1, 32 do
			if groups[index] and groups[index].name == name then
				return index
			end
		end

		return nil
	end

	local function worldOf(part)
		local at = nodes[part].Parent

		while at do
			if nodes[at].ClassName == "WorldModel" then
				return at
			end

			at = nodes[at].Parent
		end

		return nil
	end

	local function groupId(part)
		local name = I.raw(part, "CollisionGroup")

		if name == nil or name == "" or name == "Default" then
			return 0
		end

		local world = worldOf(part)

		if world and I.raw(world, "UseWorkspaceCollisionGroups") ~= true then
			local index = slot(registry(world), name)
			return index and index - 1 or -1
		end

		return -1
	end

	local function refreshId(part, silent)
		local node = nodes[part]

		if not node.info.isa.BasePart or not I.inGame(part) then
			return
		end

		local id = groupId(part)

		if id ~= (node.groupId or 0) then
			node.groupId = id

			if not silent then
				I.changed(part, "CollisionGroupId", id)
			end
		end
	end

	I.derive("BasePart", "CollisionGroupId", function(self)
		return nodes[self].groupId or 0
	end, function(self, _, value)
		if value ~= (nodes[self].groupId or 0) then
			nodes[self].groupId = value
			I.changed(self, "CollisionGroupId", value)
		end
	end)

	table.insert(I.onPlaced, function(moved)
		for _, instance in ipairs(moved) do
			local node = nodes[instance]

			if node.info.isa.BasePart then
				local home = I.inGame(instance) and (worldOf(instance) or I.game) or nil

				if home and home ~= node.home then
					refreshId(instance)
				end

				node.home = home
			end
		end
	end)

	table.insert(I.onChanged, function(instance, key)
		if key == "CollisionGroup" then
			refreshId(instance)
		elseif key == "UseWorkspaceCollisionGroups" then
			for _, other in ipairs(I.walk(instance, {})) do
				if nodes[other].info.isa.BasePart and worldOf(other) == instance then
					refreshId(other, true)
				end
			end
		end
	end)

	table.insert(I.onClone, function(source, made)
		if nodes[source].groups then
			local copy = {}

			for index, entry in pairs(nodes[source].groups) do
				copy[index] = table.clone(entry)
			end

			nodes[made].groups = copy
		end
	end)

	local function warnOnce(model)
		local node = nodes[model]

		if I.raw(model, "UseWorkspaceCollisionGroups") == true and not node.warnedGroups then
			node.warnedGroups = true
			R.logged("MessageWarning", I.fullName(model) .. WARNING)
		end
	end

	local function required(...)
		for index = select("#", ...), 1, -1 do
			if select(index, ...) == nil then
				plain("Argument " .. index .. " missing or nil")
			end
		end
	end

	local function own(name, count, writes, body)
		local previous = methods[name]

		methods[name] = function(self, ...)
			if nodes[self].ClassName ~= "WorldModel" then
				return previous(self, ...)
			end

			local a, b, c = ...

			if count == 1 then
				required(a)
			elseif count == 2 then
				required(a, b)
			elseif count == 3 then
				required(a, b, c)

				if type(c) == "number" then
					c = c ~= 0
				elseif type(c) == "string" and (c:lower() == "true" or c:lower() == "false") then
					c = c:lower() == "true"
				elseif type(c) ~= "boolean" then
					plain("Unable to cast " .. (type(c) == "number" and "double" or typeof(c)) .. " to bool")
				end
			end

			warnOnce(self)

			if writes and I.inGame(self) then
				plain("This API can only be used on the server!")
			end

			return body(self, registry(self), a, b, c)
		end
	end

	local function text(name)
		return type(name) == "string" and name or I.arguments.asText(name)
	end

	local function valid(name)
		name = text(name)

		if name == "" then
			plain("Collision group requires a valid name.")
		end

		if #name > 100 then
			plain("Collision group name length cannot exceed 100 chars")
		end

		return name
	end

	local function changeable(name)
		name = valid(name)

		if name == "Default" then
			plain("Can not use/change the Default collision group.")
		end

		return name
	end

	local function register(_, groups, name)
		name = changeable(name)
		local count = 0

		for index = 1, 32 do
			count += groups[index] and 1 or 0
		end

		if count >= 32 then
			plain("Cannot register more than 32 collision groups in this world.")
		end

		if not slot(groups, name) then
			for index = 1, 32 do
				if not groups[index] then
					groups[index] = { name = name, mask = -1 }
					return
				end
			end
		end
	end

	local function unregister(_, groups, name)
		local index = slot(groups, changeable(name))

		if index and index > 1 then
			groups[index] = nil

			for _, entry in pairs(groups) do
				local mask = bit32.bor(bit32.band(entry.mask, 0xFFFFFFFF), bit32.lshift(1, index - 1))
				entry.mask = mask >= 0x80000000 and mask - 0x100000000 or mask
			end
		end
	end

	own("RegisterCollisionGroup", 1, true, register)
	own("UnregisterCollisionGroup", 1, true, unregister)

	own("RenameCollisionGroup", 2, true, function(_, groups, from, to)
		local old, new = valid(from), valid(to)

		if old == "Default" or new == "Default" then
			plain("Can not use/change the Default collision group.")
		end

		local index = slot(groups, old)

		if index then
			groups[index].name = new
		end
	end)

	own("CollisionGroupSetCollidable", 3, true, function(_, groups, a, b, collide)
		local first, second = slot(groups, tostring(a)), slot(groups, tostring(b))

		if not first or not second then
			plain("Both collision groups must be registered.")
		end

		for _, pair in ipairs({ { first, second }, { second, first } }) do
			local entry, bit = groups[pair[1]], bit32.lshift(1, pair[2] - 1)
			local mask = bit32.band(entry.mask, 0xFFFFFFFF)
			mask = collide and bit32.bor(mask, bit) or bit32.band(mask, bit32.bnot(bit))
			entry.mask = mask >= 0x80000000 and mask - 0x100000000 or mask
		end
	end)

	own("CollisionGroupsAreCollidable", 2, false, function(_, groups, a, b)
		local first, second = slot(groups, tostring(a)), slot(groups, tostring(b))

		if not first or not second then
			return true
		end

		return bit32.band(groups[first].mask, bit32.lshift(1, second - 1)) ~= 0
	end)

	own("IsCollisionGroupRegistered", 1, false, function(_, groups, name)
		return slot(groups, tostring(name)) ~= nil
	end)

	own("GetRegisteredCollisionGroups", 0, false, function(_, groups)
		local out = {}

		for index = 1, 32 do
			if groups[index] then
				table.insert(out, table.clone(groups[index]))
			end
		end

		return out
	end)

	own("GetMaxCollisionGroups", 0, false, function()
		return 32
	end)
end