return function(D, api, P, R)
	local function denies(capability)
		return capability ~= nil and capability ~= "" and not (R.elevated and capability ~= "InternalTest")
	end

	local LOCKED = "The metatable is locked"
	local data, c, v3, f32 = D.data, D.c, D.v3, D.f32
	local emit, send = R.emit, R.send

	local I = {}
	local nodes = setmetatable({}, { __mode = "k" })
	I.nodes = nodes
	I.onCreate, I.onMoved, I.onClone, I.onPartMoved, I.onLeaving, I.onArriving = {}, {}, {}, {}, {}, {}
	I.onPlaced, I.onTagged, I.onChanging, I.onChanged, I.onAttribute, I.onDestroying = {}, {}, {}, {}, {}, {}

	local function hooks(list, ...)
		for _, hook in ipairs(list) do
			hook(...)
		end
	end

	local resolved = {}

	local function classInfo(name)
		local info = resolved[name]

		if info then
			return info
		end

		local raw = api.classes[name]

		if not raw then
			return nil
		end

		local base = raw.super ~= "" and classInfo(raw.super) or nil

		for _, spec in pairs(api.signatures[name] or {}) do
			spec.owner = spec.owner or name
		end

		info = {
			name = name,
			creatable = raw.creatable,
			defaultName = (name == "Hint" and "Message")
				or name:find("ConstrainedValue$") and "Value"
				or raw.defaultName
				or name,
			props = setmetatable(table.clone(raw.props), base and { __index = base.props }),
			types = setmetatable(table.clone(raw.types), base and { __index = base.types }),
			methods = setmetatable(table.clone(raw.methods), base and { __index = base.methods }),
			signatures = setmetatable(table.clone(api.signatures[name] or {}), base and { __index = base.signatures }),
			security = setmetatable(table.clone(api.security[name] or {}), base and { __index = base.security }),
			events = setmetatable(table.clone(raw.events), base and { __index = base.events }),
			isa = base and table.clone(base.isa) or { ["<<<ROOT>>>"] = true, Object = true },
		}

		info.isa[name] = true
		resolved[name] = info

		return info
	end

	local function numbers(text)
		local out = {}

		for piece in text:gmatch("[^%s,{}]+") do
			out[#out + 1] = piece == "inf" and math.huge or piece == "-inf" and -math.huge or tonumber(piece) or 0
		end

		return out
	end

	local function parse(prop, name)
		local kind, text = prop.kind, prop.default

		if kind == "boolean" then
			return text == "true"
		elseif kind == "number" then
			return numbers(text)[1] or 0
		elseif kind == "string" then
			return text
		elseif kind == "Content" then
			return (text == "" or text:sub(1, 7) == "Content") and D.Content.none or D.Content.fromUri(text)
		elseif kind == "EnumItem" then
			local enum, item = text:match("^Enum%.([%w_]+)%.(.+)$")
			return enum and D.enum(enum, item)
		elseif kind == "Vector3" then
			local n = numbers(text)
			return v3(n[1], n[2], n[3])
		elseif kind == "Vector2" then
			local n = numbers(text)
			return D.vec2(n[1], n[2])
		elseif kind == "UDim2" then
			local n = numbers(text)
			return D.udim2(n[1], n[2], n[3], n[4])
		elseif kind == "UDim" then
			local n = numbers(text)
			return D.udim(n[1], n[2])
		elseif kind == "Color3" then
			local n = numbers(text)
			local first = math.floor((n[1] or 0) * 255 + 0.5)
			local second = math.floor((n[2] or 0) * 255 + 0.5)

			if
				first == 27 and second == 42 and name ~= "TextColor3"
				or first == second and (first == 200 or first == 140)
			then
				for i = 1, 3 do
					n[i] = D.f32(math.floor(n[i] * 255 + 0.5) / 255)
				end

				return D.color(n[1], n[2], n[3])
			end

			for i = 1, 3 do
				local byte = math.floor(n[i] * 255 + 0.5)

				if math.abs(n[i] * 255 - byte) < 2e-4 then
					n[i] = D.f32(byte * D.f32(1 / 255))
				end
			end

			return D.color(n[1], n[2], n[3])
		elseif kind == "CFrame" then
			return D.CFrame.new(table.unpack(numbers(text)))
		elseif kind == "Axes" or kind == "Faces" then
			local out = {}

			for name in text:gmatch("%a+") do
				out[#out + 1] = D.enum(#name == 1 and "Axis" or "NormalId", name)
			end

			return D[kind].new(table.unpack(out))
		elseif kind == "NumberRange" then
			local n = numbers(text)
			return D.NumberRange.new(n[1], n[2])
		elseif kind == "Rect" then
			local n = numbers(text)
			return D.Rect.new(n[1], n[2], n[3], n[4])
		elseif kind == "BrickColor" then
			return D.BrickColor.new(text)
		elseif kind == "NumberSequence" then
			local n = numbers(text)
			return D.NumberSequence.new(n[2] or 0, n[5] or n[2] or 0)
		elseif kind == "ColorSequence" then
			local n = numbers(text)
			return D.ColorSequence.new(D.color(n[2] or 1, n[3] or 1, n[4] or 1))
		elseif kind == "Font" then
			local family = text:match("Family = ([^,]+),")
			local weight, style = text:match("Weight = (%w+)"), text:match("Style = (%w+)")

			return family and D.font(family, D.enum("FontWeight", weight), D.enum("FontStyle", style))
		end

		return nil
	end

	local function inherits(node, class)
		return node.info.isa[class] == true
	end

	local connectionOf = setmetatable({}, { __mode = "k" })
	local signalConnections = setmetatable({}, { __mode = "k" })
	local connectionMeta = { __type = "RBXScriptConnection", __metatable = LOCKED }

	local function drop(entry)
		local list = entry.list
		local i = table.find(list, entry)

		if i then
			table.remove(list, i)
		end
	end

	local function badSelf(name, kind, ...)
		if select("#", ...) == 0 then
			error("\1missing argument #1 to '" .. name .. "' (" .. kind .. " expected)", 0)
		end

		error("\1invalid argument #1 to '" .. name .. "' (" .. kind .. " expected, got " .. typeof((...)) .. ")", 0)
	end

	local function disconnect(...)
		local self = ...
		local entry = self ~= nil and connectionOf[self]

		if not entry then
			badSelf("Disconnect", "RBXScriptConnection", ...)
		end

		entry.dead = true
		entry.gone = true
		drop(entry)
	end

	connectionMeta.__index = function(self, key)
		if key == "Connected" or key == "connected" then
			return not connectionOf[self].gone
		elseif key == "Disconnect" or key == "disconnect" then
			return c(disconnect, "Disconnect")
		end

		error(tostring(key) .. " is not a valid member of RBXScriptConnection", 0)
	end

	connectionMeta.__tostring = function()
		return "Connection"
	end

	local signalMeta = { __type = "RBXScriptSignal", __metatable = LOCKED }

	local function listOf(self)
		local list = signalConnections[self]

		if not list then
			error("Expected ':' not '.' calling member function Connect", 0)
		end

		return list
	end

	local function connect(once, called)
		return function(...)
			local self, fn = ...

			if type(self) ~= "userdata" or not signalConnections[self] then
				badSelf(called or "Connect", "RBXScriptSignal", ...)
			end

			local list = signalConnections[self]

			if
				data[self].refused
				and (data[self].refused.always or data[self].refused.owner:FindFirstAncestorOfClass("DataModel"))
			then
				error(data[self].refused.text, 0)
			end

			local refused = type(fn) ~= "function"

			if refused then
				R.logged("MessageError", "Attempt to connect failed: Passed value is not a function")

				fn = function()
					R.logged("MessageError", "Attempt to connect failed: Passed value is not a function")
				end
			end

			local name = data[self].name
			emit("connect " .. name, data[self].instance)
			local entry = { fn = fn, once = once, list = list }
			entry.gone = refused or nil
			table.insert(list, entry)

			local connection = host.userdata(connectionMeta)
			connectionOf[connection] = entry

			return connection
		end
	end

	local parallel = connect(false)

	local signalMethods = {
		Connect = connect(false),
		ConnectParallel = function(self, fn)
			local caller = R.callerScript()

			if not (caller and caller:FindFirstAncestorOfClass("Actor")) then
				if caller and not R.headless and not R.executorThread then
					error("Event.ConnectParallel: The calling script must be rooted under an Actor.", 0)
				end

				error("Function Event.ConnectParallel can only be used inside scripts", 0)
			end

			return parallel(self, fn)
		end,
		Once = connect(true, "Once"),
		Wait = function(...)
			local self = ...

			if type(self) ~= "userdata" or not signalConnections[self] then
				badSelf("Wait", "RBXScriptSignal", ...)
			end

			local list = listOf(self)

			if
				data[self].refused
				and (data[self].refused.always or data[self].refused.owner:FindFirstAncestorOfClass("DataModel"))
			then
				error(data[self].refused.text, 0)
			end

			if not coroutine.isyieldable() then
				error("thread cannot be yielded to Wait", 0)
			end

			emit("signal wait " .. data[self].name, data[self].instance)
			table.insert(list, { co = coroutine.running(), list = list })

			return coroutine.yield()
		end,
	}

	local signalNames = { connect = "Connect", wait = "Wait", connectParallel = "ConnectParallel" }
	signalMethods.connect, signalMethods.wait = signalMethods.Connect, signalMethods.Wait
	signalMethods.connectParallel = signalMethods.ConnectParallel

	I.newConnection = function()
		local entry = { fn = function() end, list = {} }
		local connection = host.userdata(connectionMeta)
		connectionOf[connection] = entry

		return connection
	end

	signalMeta.__index = function(_, key)
		local m = signalMethods[key]

		if m then
			return c(m, signalNames[key] or key)
		end

		error(tostring(key) .. " is not a valid member of RBXScriptSignal", 0)
	end

	signalMeta.__tostring = function(self)
		local event = data[self].event
		local which, tag = event:match("^tag (%a+) (.*)$")

		if which then
			return "Signal " .. tag .. (which == "added" and "InstanceAdded" or "InstanceRemoved")
		end

		local property = event:match("^prop:(.*)$")

		if property then
			return "Signal " .. property .. "Changed"
		end

		return "Signal " .. event
	end

	signalMeta.__newindex = function(_, key)
		error(tostring(key) .. " is not a valid member of RBXScriptSignal", 0)
	end

	signalMeta.__eq = function(a, b)
		return signalConnections[a] == signalConnections[b] and data[a].event == data[b].event
	end

	D.seal(connectionMeta)
	D.seal(signalMeta)

	local function wrapSignal(record)
		local signal = host.userdata(signalMeta)
		data[signal] = record
		signalConnections[signal] = record.list

		return signal
	end

	local function newSignal(owner, event)
		return wrapSignal({ name = owner .. "." .. event, event = event, list = {} })
	end

	function I.signalLabel(record)
		local property = record.event:match("^prop:(.*)")

		if property then
			return "Object." .. property .. "Changed"
		end

		local node = record.instance and nodes[record.instance]

		return node and node.ClassName .. "." .. record.event or record.name
	end

	function I.fire(signal, ...)
		local copy = I.copyFor
		I.copyFor = nil
		local list = signalConnections[signal]

		if #list == 0 then
			return
		end

		local current = table.clone(list)

		for i = #current, 1, -1 do
			local entry = current[i]

			if entry.co then
				local co = entry.co
				entry.co = nil
				drop(entry)

				if coroutine.status(co) ~= "dead" then
					if copy then
						R.deliver(co, nil, nil, copy(...))
					else
						R.deliver(co, nil, nil, ...)
					end
				end
			elseif entry.fn and not entry.dead and not entry.spent then
				local fn = entry.fn

				if entry.once then
					entry.spent = true
					entry.gone = true
					drop(entry)
				end

				if copy then
					R.deliver(coroutine.create(fn), entry, I.signalLabel(data[signal]), copy(...))
				else
					R.deliver(coroutine.create(fn), entry, I.signalLabel(data[signal]), ...)
				end
			end
		end
	end

	function I.signal(instance, event)
		local node = nodes[instance]

		if not node.signals[event] then
			node.signals[event] = newSignal(node.Name, event)
			data[node.signals[event]].instance = instance

			if
				event == "OnServerEvent"
				and (node.ClassName == "RemoteEvent" or node.ClassName == "UnreliableRemoteEvent")
			then
				data[node.signals[event]].refused =
					{ owner = instance, text = "OnServerEvent can only be used on the server" }
			end

			if event == "InputActionsChanged" or event == "InputBindingsChanged" or event == "ErrorDetailed" then
				data[node.signals[event]].refused = {
					owner = I.game,
					always = true,
					text = "The current thread cannot connect '" .. event .. "' (lacking capability RobloxScript)",
				}
			end

			if I.onSignal then
				I.onSignal(instance, event)
			end
		end

		return node.signals[event]
	end

	local function raise(instance, event, ...)
		local signal = nodes[instance].signals[event]

		if signal then
			I.fire(signal, ...)
		end
	end

	I.raise = raise

	local methods = {}
	local engine = {}
	local later
	local create, setParent, destroy
	local instanceMeta = { __type = "Instance", __metatable = LOCKED }

	local function notInstance(value)
		error("invalid argument #1 (Instance expected, got " .. typeof(value) .. ")", 0)
	end

	local function fullName(self)
		local names = {}
		local node = nodes[self]

		while node and node.ClassName ~= "DataModel" do
			table.insert(names, 1, node.Name)
			node = node.Parent and nodes[node.Parent]
		end

		if #names == 0 then
			return nodes[self].Name
		end

		return table.concat(names, ".")
	end

	I.fullName = fullName

	local function missing(self, key)
		local node = nodes[self]
		return string.format('%s is not a valid member of %s "%s"', tostring(key), node.ClassName, fullName(self))
	end

	local extra = {
		Instance = {
			children = true,
			clone = true,
			destroy = true,
			findFirstChild = true,
			getChildren = true,
			remove = true,
		},
		Humanoid = { getState = true, changeState = true, moveTo = true },
		ContextActionService = { bindAction = true, unbindAction = true, bindActionToInputTypes = true },
		TextService = { filterStringAsync = true },
		Chat = { filterStringForBroadcast = true },
	}

	I.extra = extra

	local function hasMethod(info, key)
		if info.methods[key] then
			return true
		end

		for class, names in pairs(extra) do
			if info.isa[class] == true and names[key] == true then
				return true
			end
		end

		return false
	end

	local renamed = { Selection = { get = "Get" }, Terrain = { countCells = "CountCells" } }

	local function method(info, key)
		for class, names in pairs(renamed) do
			if names[key] and info.isa[class] then
				key = names[key]
			end
		end

		local added = false

		for class, names in pairs(extra) do
			added = added or (info.isa[class] == true and names[key] == true)
		end

		if not info.methods[key] and not added then
			return nil
		end

		local own = info.signatures[key]
		local special = info.name .. ":" .. key
		local slot = methods[special] and special or own or key

		if not engine[slot] then
			local real = methods[special]
				or methods[key]
				or (key:find("^%l") and methods[key:sub(1, 1):upper() .. key:sub(2)])

			local impl = real

			if not impl then
				impl = function(self)
					emit("unimplemented method " .. nodes[self].ClassName .. ":" .. key, self)
					return nil
				end
			end

			engine[slot] = c(function(self, ...)
				local node = nodes[self]

				if
					not node
					or not hasMethod(node.info, key)
					or (own and own.owner and not node.info.isa[own.owner])
				then
					if node and own and denies(own.capability) then
						error(
							"The current thread cannot call '"
								.. key
								.. "' (lacking capability "
								.. own.capability
								.. ")",
							0
						)
					end

					error("Expected ':' not '.' calling member function " .. key, 0)
				end

				local spec = own or node.info.signatures[key] or (key == "isA" and node.info.signatures.IsA)
				local refused = own and denies(own.capability) and own or spec and denies(spec.capability) and spec

				if refused then
					error(
						"The current thread cannot call '"
							.. key
							.. "' (lacking capability "
							.. refused.capability
							.. ")",
						0
					)
				end

				if spec and not node.lenient then
					local n = select("#", ...)
					I.arguments.standIn = not real
					I.arguments.check(spec, n, ...)

					if not real then
						if spec.yields and not coroutine.isyieldable() then
							error("thread is not yieldable", 0)
						end

						impl(self)

						if later[key] then
							R.sleep()
						end

						if spec.returns == "Void" or spec.returns == "Tuple" then
							return
						end

						return I.arguments.fallback(spec.returns, key)
					end

					if n > 0 and spec.params[1] then
						local args = I.arguments.strings(spec, n, table.pack(...))
						return impl(self, table.unpack(args, 1, args.n))
					end
				end

				return impl(self, ...)
			end, key)
		end

		return engine[slot]
	end

	later = { GetScriptMemoryAsync = true, PromptFeedbackSubmissionAsync = true }

	local derived = {}

	local function viewOf(node, key)
		local list = derived[key]

		if list then
			for _, view in ipairs(list) do
				if node.info.isa[view.class] then
					return view
				end
			end
		end

		return nil
	end

	function I.derive(class, key, get, set)
		derived[key] = derived[key] or {}
		table.insert(derived[key], { class = class, get = get, set = set })
	end

	local function raw(self, key)
		local node = nodes[self]
		local value = node.props[key]

		if value ~= nil then
			if value == node then
				return true, nil
			end

			return true, value
		end

		local prop = node.info.props[key]

		if prop then
			if prop.kind == "!" then
				error(prop.default, 0)
			end

			local parsed = parse(prop, key)

			if parsed ~= nil then
				node.props[key] = parsed
			end

			return true, parsed
		end

		return false
	end

	local callbacks = {
		BindableFunction = { OnInvoke = true },
		RemoteFunction = { OnClientInvoke = true, OnServerInvoke = "server" },
		TextChatService = { OnBubbleAdded = true, OnChatWindowAdded = true, OnIncomingMessage = true },
		TextChannel = { OnIncomingMessage = true, ShouldDeliverCallback = true },
		MarketplaceService = { ProcessReceipt = "server" },
		DataModel = { OnClose = true },
	}

	local function callbackOf(node, key)
		local list = callbacks[node.ClassName]
		return list and list[key]
	end

	local function read(self, key)
		local view = viewOf(nodes[self], key)

		if view and view.get then
			return true, view.get(self, nodes[self])
		end

		return raw(self, key)
	end

	I.read = read

	function I.raw(self, key)
		local _, value = raw(self, key)
		return value
	end

	local function child(node, name)
		for _, other in ipairs(node.children) do
			if nodes[other].Name == name then
				return other
			end
		end

		return nil
	end

	local function current(info, key)
		if type(key) == "string" and key:find("^%l") then
			local upper = key:sub(1, 1):upper() .. key:sub(2)

			if info.props[key] and info.props[upper] then
				return upper
			end
		end

		return key
	end

	instanceMeta.__index = function(self, key)
		local node = nodes[self]

		if not node then
			notInstance(self)
		end

		if type(key) ~= "string" and type(key) ~= "number" then
			error("invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
		end

		if I.executorIndex and (key == "HttpGet" or key == "HttpGetAsync") and node.ClassName == "DataModel" then
			local hooked = I.executorIndex(key)

			if hooked then
				return hooked
			end
		end

		key = current(node.info, key)

		if key == "ClassName" or key == "Name" or key == "Parent" then
			if R.logReads then
				host.write("READ " .. node.ClassName .. "." .. key .. " = " .. tostring(node[key]))
			end

			return node[key]
		elseif key == "className" then
			return node.ClassName
		end

		if I.readMotion then
			I.readMotion(self, key)
		end

		if R.verbose then
			emit("index " .. node.ClassName .. " " .. node.Name .. "." .. tostring(key))
		end

		local secured = node.info.security[key == "voiceChatState" and "VoiceChatState" or key]

		if not secured and key == "dataCost" then
			error("The current thread cannot read 'DataCost' (lacking capability LocalUser)", 0)
		end

		if secured and denies(secured.read) then
			if (key == "VoiceChatState" or key == "voiceChatState") and node.ClassName == "VoiceChatInternal" then
				error("VoiceChatInternal API security check failed", 0)
			end

			error("The current thread cannot read '" .. key .. "' (lacking capability " .. secured.read .. ")", 0)
		end

		if callbackOf(node, key) then
			error(
				key
					.. " is a callback member of "
					.. node.ClassName
					.. "; you can only set the callback value, get is not available",
				0
			)
		end

		if key == "torso" and node.ClassName == "Humanoid" then
			key = "RootPart"
		end

		local found, value = read(self, key)

		if type(value) == "userdata" then
			value = D.fresh(value)
		end

		if R.logReads then
			host.write("READ " .. node.ClassName .. "." .. tostring(key) .. " = " .. tostring(value))
		end

		if key == "lighting" and node.ClassName == "DataModel" then
			return I.service("Lighting")
		end

		if found and value == nil and node.ClassName == "DataModel" then
			local access = api.access[key]

			if access and access.index == "inst" and I.existingService(key) then
				return I.existingService(key)
			end
		end

		if found then
			return value
		end

		local info = node.info
		local m = method(info, key)

		if m then
			return m
		end

		if info.events[key] then
			local upper = type(key) == "string" and key:find("^%l") and key:sub(1, 1):upper() .. key:sub(2)

			if upper and info.events[upper] then
				local record = data[I.signal(self, upper)]
				return wrapSignal({ name = record.name, event = key, list = record.list, refused = record.refused })
			end

			return wrapSignal(data[I.signal(self, key)])
		end

		local other = child(node, key)

		if other then
			return other
		end

		if node.ClassName == "DataModel" then
			local access = api.access[key]

			if access and access.index == "inst" and I.existingService(key) then
				return I.existingService(key)
			elseif access and access.index == "nil" then
				return nil
			end
		end

		if type(key) == "string" and key:find("^%l") then
			local upper = key:sub(1, 1):upper() .. key:sub(2)

			if upper == "ClassName" or upper == "Name" or upper == "Parent" then
				return node[upper]
			end

			if callbackOf(node, upper) then
				error(
					upper
						.. " is a callback member of "
						.. node.ClassName
						.. "; you can only set the callback value, get is not available",
					0
				)
			end

			local hidden = info.security[upper]

			if not (hidden and hidden.read ~= "") then
				local has, got = read(self, upper)

				if has then
					return D.fresh(got)
				end

				local lowered = method(info, upper)

				if lowered then
					return lowered
				end

				if info.events[upper] then
					return wrapSignal(data[I.signal(self, upper)])
				end
			end
		end

		if node.lenient then
			emit("read " .. fullName(self) .. "." .. tostring(key) .. " (unset)", self)
			return nil
		end

		error(missing(self, key), 0)
	end

	local function ancestors(instance)
		local out = {}

		while instance do
			out[#out + 1] = instance
			instance = nodes[instance].Parent
		end

		return out
	end

	local function walk(instance, out)
		for _, other in ipairs(nodes[instance].children) do
			out[#out + 1] = other
			walk(other, out)
		end

		return out
	end

	local function inGame(instance)
		while instance do
			if instance == I.game then
				return true
			end

			instance = nodes[instance].Parent
		end

		return false
	end

	I.inGame = inGame

	local announce

	function I.poke(self, key)
		hooks(I.onChanged, self, key)
	end

	local function changed(self, key, value)
		hooks(I.onChanging, self, key)

		if key ~= "Transform" or not (nodes[self].info.isa.Motor6D or nodes[self].ClassName == "Bone") then
			announce(self, key, value)
		end

		hooks(I.onChanged, self, key)
	end

	announce = function(self, key, value)
		local node = nodes[self]
		local top = I.game and nodes[I.game]

		if top and top.signals.ItemChanged and self ~= I.game then
			local above = node

			while above.Parent and above.Parent ~= I.game do
				above = nodes[above.Parent]
			end

			if above.Parent == I.game then
				raise(I.game, "ItemChanged", self, key)
			end
		end

		if inherits(node, "ValueBase") then
			local class = node.ClassName

			local first = class == "IntValue"
				or class == "NumberValue"
				or class == "ObjectValue"
				or class == "IntConstrainedValue"
				or class == "DoubleConstrainedValue"

			if first then
				raise(self, "prop:" .. key)
			end

			if key == "Value" then
				raise(self, "changed", value)
				raise(self, "Changed", value)
			end

			if not first then
				raise(self, "prop:" .. key)
			end

			return
		end

		raise(self, "Changed", key)
		raise(self, "prop:" .. key)
	end

	I.changed = changed

	local tagged = {}
	I.tagged = tagged
	local worldTags = {}

	local function tagWorld(tag, step)
		local before = worldTags[tag] or 0
		worldTags[tag] = before + step
		local collection = I.existingService and I.existingService("CollectionService")

		if collection then
			if before == 0 and step > 0 then
				raise(collection, "TagAdded", tag)
			elseif before == 1 and step < 0 then
				raise(collection, "TagRemoved", tag)
			end
		end
	end

	local function tagSignal(tag, which, instance)
		local collection = I.service("CollectionService")

		if collection then
			raise(collection, "tag " .. which .. " " .. tag, instance)
		end
	end

	setParent = function(self, parent)
		local node = nodes[self]
		local old = node.Parent

		if parent == old then
			return
		end

		local below = walk(self, { self })
		local wasIn = inGame(self)
		local newChain = parent and ancestors(parent) or {}

		if old then
			local leaving = {}

			for _, above in ipairs(ancestors(old)) do
				if not table.find(newChain, above) then
					leaving[#leaving + 1] = above
				end
			end

			for _, item in ipairs(below) do
				for _, above in ipairs(leaving) do
					raise(above, "DescendantRemoving", item)
				end
			end
		end

		local oldChain = old and ancestors(old) or {}

		if old then
			for _, hook in ipairs(I.onLeaving) do
				hook(self, old)
			end

			local list = nodes[old].children
			local i = table.find(list, self)

			if i then
				if #list >= 21 and i < #list then
					list[i] = list[#list]
					list[#list] = nil
				else
					table.remove(list, i)
				end
			end
		end

		node.Parent = parent

		if parent then
			table.insert(nodes[parent].children, self)
		end

		hooks(I.onPlaced, below, parent)
		local isIn = inGame(self)

		if isIn ~= wasIn then
			for _, item in ipairs(below) do
				for _, tag in ipairs(nodes[item].tags) do
					tagWorld(tag, isIn and 1 or -1)
					tagSignal(tag, isIn and "added" or "removed", item)
				end
			end
		end

		if old then
			raise(old, "ChildRemoved", self)
		end

		if parent then
			for _, above in ipairs(newChain) do
				if not table.find(oldChain, above) then
					for _, item in ipairs(below) do
						raise(above, "DescendantAdded", item)
					end
				end
			end

			for _, hook in ipairs(I.onArriving) do
				hook(self, parent)
			end

			raise(parent, "ChildAdded", self)
			I.arrived(parent, self)
		end

		local function settled(item)
			for _, child in ipairs(nodes[item].children) do
				settled(child)
			end

			raise(item, "AncestryChanged", self, parent)
		end

		settled(self)

		for _, item in ipairs(below) do
			if I.isJoint and I.isJoint(nodes[item].ClassName) then
				I.jointChanged(item, true)
			end
		end

		for _, hook in ipairs(I.onMoved) do
			hook(below)
		end

		changed(self, "Parent", parent)

		if node.ClassName == "Tool" and I.toolMoved then
			I.toolMoved(self, old, parent)
		end
	end

	function I.setParentRaw(self, parent)
		setParent(self, parent)
	end

	local windowed = {
		Script = true,
		LocalScript = true,
		ModuleScript = true,
		UICorner = true,
		UIAspectRatioConstraint = true,
		UISizeConstraint = true,
	}

	function I.parentRule(class, parent)
		local over = nodes[parent]

		if over.ClassName == "TextChannelWindow" and not windowed[class] then
			error(
				"TextChannelWindow only accepts Script, LocalScript, ModuleScript, UICorner, UIAspectRatioConstraint, or UISizeConstraint as children",
				0
			)
		elseif over.ClassName == "UserSettings" or over.ClassName == "UserGameSettings" then
			error("Not allowed to add that under settings", 0)
		end

		if class == "AdPortal" and over.ClassName ~= "Part" then
			error("AdPortal must be parented to a Part.", 0)
		elseif class == "Animator" and not over.info.isa.Humanoid and not over.info.isa.AnimationController then
			error("Animator has to be placed under Humanoid or AnimationController!", 0)
		elseif class == "Bone" and not over.info.isa.BasePart and not over.info.isa.Bone then
			error("Bones must be parented to a BasePart or another Bone.", 0)
		elseif (class == "WrapLayer" or class == "WrapTarget") and not over.info.isa.MeshPart then
			error("BaseWrap must be parented to a MeshPart.", 0)
		end
	end

	local function reparent(self, parent)
		local node = nodes[self]

		if parent ~= nil and not nodes[parent] then
			error("\1invalid argument #3 (Instance expected, got " .. typeof(parent) .. ")", 0)
		end

		local lock = api.locks[node.ClassName]

		if lock == "forbidden" then
			error("Cannot change Parent of type " .. node.ClassName, 0)
		end

		if parent == node.Parent then
			return
		end

		if node.ClassName == "UserSettings" and parent ~= self then
			error("The current thread cannot set 'UserSettings parent' (lacking capability RobloxScript)", 0)
		end

		if node.ClassName == "TestService" and parent and node.Parent == nil and not node.locked then
			error("Invalid parent for Service. TestService cannot be parented to " .. nodes[parent].Name .. " .", 0)
		end

		if lock == "locked" then
			error(
				"The Parent property of "
					.. node.Name
					.. " is locked, current parent: "
					.. (node.Parent and nodes[node.Parent].Name or "NULL")
					.. ", new parent "
					.. (parent and nodes[parent].Name or "NULL"),
				0
			)
		end

		if node.locked then
			error(
				string.format(
					"The Parent property of %s is locked, current parent: NULL, new parent %s",
					node.Name,
					parent and nodes[parent].Name or "NULL"
				),
				0
			)
		end

		if parent == self then
			error("Attempt to set " .. fullName(self) .. " as its own parent", 0)
		end

		if parent and table.find(ancestors(parent), self) then
			error(
				"Attempt to set parent of "
					.. fullName(self)
					.. " to "
					.. fullName(parent)
					.. " would result in circular reference",
				0
			)
		end

		if parent then
			I.parentRule(node.ClassName, parent)
		end

		setParent(self, parent)
	end

	local expected = {
		Vector3 = "Vector3",
		Vector2 = "Vector2",
		CoordinateFrame = "CFrame",
		Color3 = "Color3",
		Color3uint8 = "Color3",
		UDim2 = "UDim2",
		UDim = "UDim",
		BrickColor = "BrickColor",
		NumberRange = "NumberRange",
		NumberSequence = "NumberSequence",
		ColorSequence = "ColorSequence",
		Rect2D = "Rect",
		Font = "Font",
		Ray = "Ray",
		Faces = "Faces",
		Axes = "Axes",
		Content = "Content",
		PhysicalProperties = "PhysicalProperties",
		SecurityCapabilities = "SecurityCapabilities",
	}

	local function whole(n)
		local m = n >= 0 and n or -n
		local below = math.floor(m)
		local r = m - below >= 0.5 and below + 1 or below

		return n >= 0 and r or -r
	end

	function I.asNumber(value)
		if type(value) == "number" then
			return value
		elseif type(value) == "string" then
			return tonumber(value) or 0
		end

		return 0
	end

	function I.int32(n)
		if n ~= n or n >= 2 ^ 31 or n < -2 ^ 31 then
			return -2147483648
		end

		return (n >= 0 and math.floor(n) or -math.floor(-n)) + 0
	end

	local function coerce(key, meta, value, owner)
		local engineType = meta.type

		local function refuse(wanted)
			error("Unable to assign property " .. key .. ". " .. wanted .. " expected, got " .. typeof(value), 0)
		end

		if
			engineType == "Content" and typeof(value) ~= "Content"
			or engineType == "ContentId" and type(value) ~= "string" and type(value) ~= "number"
		then
			refuse(engineType)
		end

		if engineType == "bool" then
			return not not value
		elseif engineType == "float" or engineType == "double" then
			local n = I.asNumber(value)
			return engineType == "float" and f32(n) or n
		elseif engineType == "int" then
			return I.int32(I.asNumber(value))
		elseif engineType == "int64" then
			local n = I.asNumber(value)

			if n ~= n or math.abs(n) > 2 ^ 63 then
				return 0
			elseif math.abs(n) == 2 ^ 63 then
				return -(2 ^ 63)
			end

			return whole(n)
		elseif engineType == "string" or engineType == "ContentId" or engineType == "ProtectedString" then
			if type(value) == "string" then
				return value
			end

			return type(value) == "number" and tostring(value) or refuse("string")
		elseif engineType == "Enum" then
			local enum = D.Enum[meta.enum]
			local item

			if typeof(value) == "EnumItem" then
				if value.EnumType ~= enum then
					error(
						"Unable to assign property "
							.. key
							.. ". EnumItem of type "
							.. meta.enum
							.. " expected, got an EnumItem of type "
							.. tostring(value.EnumType),
						0
					)
				end

				item = value
			elseif type(value) == "number" then
				item = enum:FromValue(math.floor(value))
			elseif type(value) == "string" then
				item = enum:FromName(value) or (tonumber(value) and enum:FromValue(math.floor(tonumber(value))))
			else
				refuse("EnumItem, number, or string")
			end

			if not item then
				error(
					"Unable to assign property "
						.. key
						.. ". Invalid value "
						.. (tonumber(value) and tostring(math.floor(tonumber(value))) or type(value) == "string" and '"' .. value .. '"' or tostring(
							value
						))
						.. " for enum "
						.. meta.enum,
					0
				)
			end

			return item
		elseif engineType == "RefType" then
			if value == nil then
				return value
			end

			if not nodes[value] then
				return refuse(meta.enum ~= "" and meta.enum or "Instance")
			end

			if meta.enum ~= "" and meta.enum ~= "Instance" and not nodes[value].info.isa[meta.enum] then
				error(
					"Expected "
						.. meta.enum
						.. " got "
						.. nodes[value].ClassName
						.. " for "
						.. owner
						.. "."
						.. key
						.. ".",
					0
				)
			end

			return value
		end

		local wanted = expected[engineType]

		if wanted and typeof(value) ~= wanted and not (value == nil and engineType == "PhysicalProperties") then
			refuse(engineType == "Color3uint8" and "Color3" or engineType)
		end

		return value
	end

	local function same(a, b)
		return a == b
	end

	local refusals, refuseWrite

	local function store(self, key, value)
		local node = nodes[self]
		local old = node.props[key]

		if old == node then
			old = nil
		elseif old == nil then
			local prop = node.info.props[key]
			old = prop and parse(prop, key)
		end

		if same(old, value) then
			return
		end

		node.props[key] = value == nil and node or value
		changed(self, key, value)

		if
			(
				key == "Part0"
				or key == "Part1"
				or key == "Enabled"
				or key == "C0"
				or key == "C1"
				or key == "CurrentAngle"
			)
			and I.isJoint
			and I.isJoint(node.ClassName)
		then
			I.jointChanged(self)
		end
	end

	I.store = store

	local function devMode(name)
		return {
			cast = true,
			text = "The current thread cannot set '" .. name .. "' (lacking capability RobloxScript)",
			log = "Insufficent permissions to set " .. name,
		}
	end

	local playerId = {
		cast = true,
		same = true,
		text = "The current thread cannot set 'Player's ID' (lacking capability WritePlayer)",
	}

	refusals = {
		Debris = {
			MaxItems = {
				text = "The current thread cannot access 'DebrisService MaxItems is restricted' (lacking capability LocalUser)",
			},
		},
		Player = {
			UserId = playerId,
			userId = playerId,
			DisplayName = {
				cast = true,
				same = true,
				text = "The current thread cannot set 'Player's display name' (lacking capability WritePlayer)",
			},
			DevCameraOcclusionMode = devMode("DevCameraOcclusionMode"),
			DevComputerCameraMode = devMode("DevComputerCameraMode"),
			DevComputerMovementMode = devMode("DevComputerMovementMode"),
			DevTouchCameraMode = devMode("DevTouchCameraMode"),
			DevTouchMovementMode = devMode("DevTouchMovementMode"),
			DevEnableMouseLock = devMode("DevEnableMouseLockOption"),
		},
	}

	refusals.Player.DevEnableMouseLock.cast = false

	for name, capability in pairs({
		AgeChecked = "RobloxEngine",
		HasRobloxSubscription = "RobloxEngine",
		PartyId = "RobloxEngine",
		User = "RobloxEngine",
		GameplayPaused = "NotAccessible",
	}) do
		refusals.Player[name] =
			{ text = "The current thread cannot write '" .. name .. "' (lacking capability " .. capability .. ")" }
	end

	I.refusals = refusals

	refuseWrite = function(refusal, key)
		if refusal.log then
			R.logged("MessageError", refusal.log)
		end

		error(refusal.text, 0)
	end

	local terrainKeeps = {}

	for word in
		string.gmatch(
			"Archivable Anchored Locked Transparency Size CFrame Position Orientation Rotation CanCollide Material Reflectance Velocity RotVelocity BrickColor brickColor",
			"%a+"
		)
	do
		terrainKeeps[word] = true
	end

	if R.readEvents then
		local index = instanceMeta.__index

		instanceMeta.__index = function(self, key)
			local value = index(self, key)
			R.readEvent(self, key, value)

			return value
		end
	end

	instanceMeta.__newindex = function(self, key, value)
		local node = nodes[self]

		if not node then
			notInstance(self)
		end

		if type(key) ~= "string" then
			error("\1invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
		end

		if type(value) == "string" then
			local cut = string.find(value, "\0", 1, true)

			if cut then
				value = string.sub(value, 1, cut - 1)
			end

			if key == "Name" then
				value = string.sub(value, 1, 100)
			end
		end

		if node.ClassName == "UserGameSettings" and key == "Name" then
			return
		end

		if node.ClassName == "Terrain" then
			if key == "Name" and type(value) == "string" then
				return
			end

			if key == "BrickColor" or key == "brickColor" then
				if typeof(value) == "BrickColor" then
					local grey = D.color(D.f32(163 / 255), D.f32(162 / 255), D.f32(165 / 255))

					if node.props.Color and node.props.Color ~= node and node.props.Color ~= grey then
						I.changed(self, "BrickColor", value)
						store(self, "Color", grey)
					end

					return
				end
			elseif terrainKeeps[key] then
				local flag = key == "Archivable" or key == "Anchored" or key == "Locked" or key == "CanCollide"
				local current = not flag and (self :: any)[key]

				if flag or typeof(value) == typeof(current) then
					return
				end
			end
		end

		if key == "HasVerifiedBadge" and node.ClassName == "Player" then
			if value ~= nil and value ~= false then
				error("setHasVerifiedBadge can only be called by the backend server", 0)
			end

			return
		end

		if key == "Parent" then
			reparent(self, value)
			return
		end

		if key == "Name" then
			if type(value) ~= "string" and type(value) ~= "number" then
				error("Unable to assign property Name. string expected, got " .. typeof(value), 0)
			end

			if node.Name ~= tostring(value) then
				node.Name = tostring(value)
				changed(self, "Name", node.Name)

				if node.Parent then
					I.arrived(node.Parent, self)
				end
			end

			return
		end

		if key == "ClassName" then
			if type(value) ~= "string" and type(value) ~= "number" then
				error("Unable to assign property ClassName. string expected, got " .. typeof(value), 0)
			end

			error("Unable to assign property ClassName. Property is read only", 0)
		end

		if key == "EmptyCutoff" and node.ClassName == "PathfindingService" then
			return
		end

		if key == "MaxExtents" and node.ClassName == "Terrain" then
			error("Unable to set property MaxExtents, type Region3int16", 0)
		elseif key == "TweenInfo" and node.ClassName == "Tween" then
			error("TweenInfo", 0)
		end

		local restricted = node.info.security[key]
		local needed = restricted and (restricted.read ~= "" and restricted.read or restricted.write)

		if key == "VoiceChatState" and node.ClassName == "VoiceChatInternal" then
			if typeof(value) ~= "EnumItem" and type(value) ~= "number" and type(value) ~= "string" then
				error(
					"Unable to assign property VoiceChatState. EnumItem, number, or string expected, got "
						.. typeof(value),
					0
				)
			end

			error("Unable to assign property VoiceChatState. Property is read only", 0)
		end

		if denies(needed) then
			error("The current thread cannot write '" .. key .. "' (lacking capability " .. needed .. ")", 0)
		end

		local callback = callbackOf(node, key)

		if callback == "server" then
			error(
				key == "ProcessReceipt" and "Can only register ProcessReceipt callback on server"
					or key .. " can only be implemented on the server",
				0
			)
		end

		if not node.info.props[key] and not node.info.types[key] and not node.lenient and not callback then
			error(missing(self, key), 0)
		end

		local refusal = refusals[node.ClassName] and refusals[node.ClassName][key]

		if refusal and not refusal.cast then
			refuseWrite(refusal, key)
		end

		local meta = node.info.types[key]
		local target = key ~= "size" and current(node.info, key) or key
		local view = viewOf(node, target)

		if meta and not node.lenient then
			value = coerce(key, meta, value, node.ClassName)

			if not meta.write then
				error("Unable to assign property " .. key .. ". Property is read only", 0)
			end
		end

		if refusal then
			local _, current = read(self, key)

			if not (refusal.same and current == value) then
				refuseWrite(refusal, key)
			end

			return
		end

		if R.writes then
			emit("write " .. fullName(self) .. "." .. tostring(key) .. " = " .. R.show(value), self)
		end

		if view and view.set then
			view.set(self, node, value)
		else
			store(self, target, value)
		end
	end

	instanceMeta.__tostring = function(self)
		return nodes[self].Name
	end

	D.seal(instanceMeta, "Instance")

	local serial = 0

	create = function(class, name, parent)
		local info = classInfo(class)
		local self = host.userdata(instanceMeta)
		local lenient = info == nil
		info = info or classInfo("Folder")
		serial += 1

		nodes[self] = {
			serial = serial,
			ClassName = class,
			Name = name or info.defaultName,
			children = {},
			attributes = {},
			props = {},
			signals = {},
			info = info,
			lenient = lenient,
			tags = {},
			waiting = {},
		}

		for _, hook in ipairs(I.onCreate) do
			hook(self, class)
		end

		if parent then
			setParent(self, parent)
		end

		return self
	end

	I.create = create

	function I.set(instance, props)
		for k, v in pairs(props) do
			local meta = nodes[instance].info.types[k]

			if meta and meta.type == "float" and type(v) == "number" then
				v = f32(v)
			end

			local view = viewOf(nodes[instance], k)

			if view and view.set then
				view.set(instance, nodes[instance], v)
			else
				nodes[instance].props[k] = v
			end
		end
	end

	local function find(self, test, recursive)
		for _, other in ipairs(nodes[self].children) do
			if test(nodes[other]) then
				return other
			end
		end

		if recursive then
			for _, other in ipairs(nodes[self].children) do
				local found = find(other, test, true)

				if found then
					return found
				end
			end
		end

		return nil
	end

	local function ancestor(self, test)
		local above = nodes[self].Parent

		while above do
			if test(nodes[above], above) then
				return above
			end

			above = nodes[above].Parent
		end

		return nil
	end

	function I.arrived(parent, instance)
		local waiting = nodes[parent].waiting
		local name = nodes[instance].Name
		local list = waiting[name]

		if not list then
			return
		end

		waiting[name] = nil

		for _, entry in ipairs(list) do
			if not entry.done then
				entry.done = true
				R.resume(entry.co, instance)
			end
		end
	end

	function methods.GetFullName(self)
		return fullName(self)
	end

	function methods.IsA(self, class)
		return nodes[self].info.isa[class] == true
	end

	methods.isA = methods.IsA

	function methods.GetChildren(self)
		emit("GetChildren " .. fullName(self), self)
		return table.clone(nodes[self].children)
	end

	methods.getChildren, methods.children = methods.GetChildren, methods.GetChildren

	function methods.GetDescendants(self)
		emit("GetDescendants " .. fullName(self), self)
		return walk(self, {})
	end

	function methods.FindFirstChild(self, name, recursive)
		local found = find(self, function(n)
			return n.Name == name
		end, recursive)

		if not found then
			emit("FindFirstChild miss " .. fullName(self) .. " / " .. R.show(name), self)
		end

		return found
	end

	methods.findFirstChild = methods.FindFirstChild

	function methods.FindFirstChildOfClass(self, class)
		return find(self, function(n)
			return n.ClassName == class
		end)
	end

	function methods.FindFirstChildWhichIsA(self, class, recursive)
		return find(self, function(n)
			return n.info.isa[class] == true
		end, recursive)
	end

	function methods.FindFirstDescendant()
		error("FindFirstDescendant is not enabled", 0)
	end

	function methods.FindFirstAncestor(self, name)
		return ancestor(self, function(n)
			return n.Name == name
		end)
	end

	function methods.FindFirstAncestorOfClass(self, class)
		return ancestor(self, function(n)
			return n.ClassName == class
		end)
	end

	function methods.FindFirstAncestorWhichIsA(self, class)
		return ancestor(self, function(n)
			return n.info.isa[class] == true
		end)
	end

	local function objectArgument(...)
		if select("#", ...) == 0 then
			error("Argument 1 missing or nil", 0)
		end

		local other = ...

		if other == nil then
			return nil
		end

		local kind = typeof(other)

		if kind == "Instance" then
			return other
		end

		if kind == "Enum" or kind == "Enums" or kind == "thread" or kind == "userdata" then
			return nil
		end

		error("Unable to cast value to Object", 0)
	end

	function methods.IsDescendantOf(self, ...)
		local other = objectArgument(...)

		if other == nil then
			return true
		end

		return ancestor(self, function(_, above)
			return above == other
		end) ~= nil
	end

	function methods.IsAncestorOf(self, ...)
		local other = objectArgument(...)

		return other ~= nil and ancestor(other, function(_, above)
			return above == self
		end) ~= nil
	end

	function methods.WaitForChild(self, name, timeout)
		if name == nil then
			error("Argument 1 missing or nil", 0)
		end

		if type(timeout) == "number" and timeout <= 0 then
			error("illegal argument #2 (timeOut must be greater than 0)", 0)
		end

		local found = find(self, function(n)
			return n.Name == name
		end)

		if found then
			return found
		end

		if name == "TextChannels" and nodes[self].ClassName == "TextChatService" then
			local folder = create("Folder", name, self)

			for _, channel in ipairs({ "RBXGeneral", "RBXSystem" }) do
				create("TextChannel", channel, folder)
			end

			return folder
		end

		if R.invent then
			emit("WaitForChild created " .. fullName(self) .. " / " .. R.show(name), self)
			local made = create("Folder", name, self)
			nodes[made].lenient = true

			return made
		end

		emit("WaitForChild " .. fullName(self) .. " / " .. R.show(name), self)

		if not coroutine.isyieldable() then
			error("thread is not yieldable", 0)
		end

		local entry = { co = coroutine.running() }
		local waiting = nodes[self].waiting
		waiting[name] = waiting[name] or {}
		table.insert(waiting[name], entry)

		if timeout then
			R.after(timeout, function()
				if not entry.done then
					entry.done = true
					R.resume(entry.co, nil)
				end
			end)
		else
			local path = fullName(self)

			R.after(5, function()
				if not entry.done then
					R.send(
						"warn",
						"",
						"Infinite yield possible on '" .. path .. ':WaitForChild("' .. tostring(name) .. "\")'"
					)
				end
			end)
		end

		return coroutine.yield()
	end

	local emptyHandle = {}

	local function attributeOut(value)
		if value == emptyHandle then
			return D.instanceHandle(nil)
		end

		if typeof(value) == "Instance" and D.instanceHandle then
			return D.instanceHandle(value)
		end

		return D.fresh(value)
	end

	function methods.GetAttribute(self, name)
		local value = nodes[self].attributes[name]
		emit("GetAttribute " .. fullName(self) .. " " .. R.show(name) .. " -> " .. R.show(value), self)

		return attributeOut(value)
	end

	function methods.GetAttributes(self)
		local out = {}

		for key, value in pairs(nodes[self].attributes) do
			out[key] = attributeOut(value)
		end

		return out
	end

	local attributeTypes = {
		string = true,
		boolean = true,
		number = true,
		UDim = true,
		UDim2 = true,
		BrickColor = true,
		Color3 = true,
		Vector2 = true,
		Vector3 = true,
		NumberSequence = true,
		ColorSequence = true,
		NumberRange = true,
		Rect = true,
		Font = true,
		CFrame = true,
		EnumItem = true,
		Instance = true,
		["nil"] = true,
	}

	function methods.SetAttribute(self, name, value)
		D.markShared(value)
		name = tostring(name)

		if name == "" then
			error('Attribute name cannot be empty ("")', 0)
		end

		if name:sub(1, 3) == "RBX" then
			error("Attempt to assign attribute " .. name .. ". CoreScript permission required", 0)
		end

		if #name > 100 then
			error(string.format('Attribute name exceeds 100 character limit ("%s")', name), 0)
		end

		local bad = name:match("[^%w_%.%-/]")

		if bad then
			error(string.format("Attribute name contains illegal character '%s' (\"%s\")", bad, name), 0)
		end

		local kind = typeof(value)

		if kind == "InstanceHandle" then
			value = D.handleTarget(value)
			kind = typeof(value)

			if value == nil then
				value = emptyHandle
				kind = "Instance"
			end
		end

		if not attributeTypes[kind] then
			if kind == "table" then
				kind = (next(value) == nil or value[1] ~= nil) and "Array" or "Dictionary"
			elseif kind == "function" then
				kind = "Function"
			end

			error(kind .. " is not a supported attribute type", 0)
		end

		emit("SetAttribute " .. fullName(self) .. " " .. R.show(name) .. " = " .. R.show(value), self)
		local node = nodes[self]

		if node.attributes[name] == value then
			return
		end

		node.attributes[name] = value
		hooks(I.onAttribute, self)

		raise(self, "AttributeChanged", name)
		raise(self, "attr:" .. name)
	end

	local function secured(node, name)
		return node.info.security[name]
			or name == "UniqueId" and { read = "RobloxScript", write = "RobloxScript" }
			or nil
	end

	local function refuseProperty(node, name, call)
		local restricted = secured(node, name)

		if not restricted then
			return
		end

		if call == "ResetPropertyToDefault" then
			local capability = restricted.write ~= "" and restricted.write or restricted.read

			if name == "UniqueId" then
				capability = "RobloxScript"
			end

			if capability ~= "" then
				error(
					string.format(
						"The current thread cannot call ResetPropertyToDefault() on %s.%s (lacking capability %s)",
						node.ClassName,
						name,
						capability
					),
					0
				)
			end
		elseif restricted.read ~= "" then
			if restricted.write == "" then
				error(string.format("Invalid argument to %s(): %s.%s is read-only", call, node.ClassName, name), 0)
			end

			error(
				string.format(
					"The current thread cannot call %s() on %s.%s (lacking capability %s)",
					call,
					node.ClassName,
					name,
					restricted.read
				),
				0
			)
		end
	end

	local HIDDEN = { Tags = true, Attributes = true, HistoryId = true }

	local function resettable(self, name, call)
		local node = nodes[self]
		local locked = node.info.security[name]

		if locked and name ~= "UniqueId" and locked.read == "RobloxEngine" and locked.write == "RobloxEngine" then
			error(
				string.format(
					"Invalid argument to %s(): Class %s has no property named `%s`",
					call,
					node.ClassName,
					name
				),
				0
			)
		end

		refuseProperty(node, name, call)
		local meta = node.info.types[name]

		if not (node.info.props[name] or meta or name == "Name" or name == "Parent") then
			error(
				string.format(
					"Invalid argument to %s(): Class %s has no property named `%s`",
					call,
					node.ClassName,
					name
				),
				0
			)
		end

		if name == "ClassName" or (meta and not meta.write) then
			error(string.format("Invalid argument to %s(): %s.%s is read-only", call, node.ClassName, name), 0)
		end

		return node
	end

	local function initial(self, name)
		local node = nodes[self]

		if name == "Name" then
			return node.info.defaultName
		end

		local stored = node.props[name]
		node.props[name] = nil
		local ok, found, value = pcall(raw, self, name)
		node.props[name] = stored

		if ok and found then
			return value
		end

		return nil
	end

	function methods.IsPropertyModified(self, name)
		local hidden = nodes[self].info.security[name]

		if hidden and hidden.read == "" then
			return false
		end

		local node = resettable(self, name, "IsPropertyModified")

		if name == "FrustumStreaming" and node.ClassName == "Player" then
			return false
		end

		if name == "ConstrainedValue" and node.ClassName:find("ConstrainedValue$") then
			name = "Value"
		end

		if name == "Name" then
			return node.Name ~= initial(self, name)
		end

		local stored = node.props[name]

		if stored == nil or name == "Parent" then
			return false
		end

		if stored == node then
			stored = nil
		end

		return stored ~= initial(self, name)
	end

	function methods.ResetPropertyToDefault(self, name)
		if nodes[self].ClassName == "Path" then
			error("ResetPropertyToDefault() cannot be used on Path instances", 0)
		end

		resettable(self, name, "ResetPropertyToDefault")

		if name == "FrustumStreaming" and nodes[self].ClassName == "Player" then
			error("Variant cast failed", 0)
		end

		if name ~= "Parent" and methods.IsPropertyModified(self, name) then
			self[name] = initial(self, name)
		end
	end

	function I.namedSignal(self, name)
		return wrapSignal(data[I.signal(self, name)])
	end

	function methods.GetAttributeChangedSignal(self, name)
		return wrapSignal(data[I.signal(self, "attr:" .. tostring(name))])
	end

	function methods.GetPropertyChangedSignal(self, name)
		local node = nodes[self]

		if HIDDEN[name] then
			error(name .. " is not a scriptable property.", 0)
		end

		local restricted = secured(node, name)

		if restricted and denies(restricted.read) and name ~= "VoiceChatState" then
			error("The current thread cannot read '" .. name .. "' (lacking capability " .. restricted.read .. ")", 0)
		end

		if
			not node.info.props[name]
			and not node.info.types[name]
			and name ~= "Name"
			and not (name == "User" and node.ClassName == "Player")
			and name ~= "VoiceChatState"
			and name ~= "Parent"
			and not node.lenient
		then
			error(
				tostring(name)
					.. (
						name == "value"
							and node.ClassName:find("ConstrainedValue$")
							and " is not a scriptable property."
						or " is not a valid property name."
					),
				0
			)
		end

		if I.watchLayout then
			I.watchLayout(self, name)
		end

		return wrapSignal(data[I.signal(self, "prop:" .. name)])
	end

	destroy = function(self)
		local node = nodes[self]

		if node.locked then
			return
		end

		hooks(I.onDestroying, self)
		raise(self, "Destroying")
		node.locked = true

		if node.Parent then
			setParent(self, nil)
		end

		for _, other in ipairs(table.clone(node.children)) do
			destroy(other)
		end

		for _, signal in pairs(node.signals) do
			local list = signalConnections[signal]

			for i = #list, 1, -1 do
				if list[i].fn then
					list[i].gone = true
					table.remove(list, i)
				end
			end
		end

		for _, tag in ipairs(node.tags) do
			local list = tagged[tag]
			local i = list and table.find(list, self)

			if i then
				table.remove(list, i)
			end
		end

		table.clear(node.tags)
	end

	local saved = {
		ChatWindowConfiguration = true,
		ChatInputBarConfiguration = true,
		BubbleChatConfiguration = false,
		ChannelTabsConfiguration = true,
		StarterPlayerScripts = true,
		StarterCharacterScripts = true,
	}

	function methods.Destroy(self)
		local class = nodes[self].ClassName

		if class == "Terrain" then
			error("Cannot Destroy() Terrain", 0)
		elseif class == "ClientReplicator" then
			error("The Parent property of NetworkClient." .. nodes[self].Name .. " is locked", 0)
		elseif saved[class] then
			error("The Parent property of " .. fullName(self) .. " is locked", 0)
		elseif nodes[self].info.creatable == "service" and nodes[self].Parent == I.game then
			error("The Parent property of " .. nodes[self].Name .. " is locked", 0)
		end

		emit("Destroy " .. fullName(self), self)
		destroy(self)
	end

	methods.Remove = function(self)
		reparent(self, nil)
	end

	methods.remove = methods.Remove
	methods.destroy = methods.Destroy

	function methods.ClearAllChildren(self)
		local list = table.clone(nodes[self].children)

		for i = #list, 1, -1 do
			destroy(list[i])
		end
	end

	local function archivable(self)
		local found, value = read(self, "Archivable")
		return not found or value ~= false
	end

	local uncopied, emptied = {}, { ScreenshotHud = true, ClientReplicator = true }

	for name in
		("Workspace|TimerService|SoundService|VideoCaptureService|Chat|Players|ReplicatedFirst|TweenService|MaterialService|TextChatService|PermissionsService|StarterPlayer|StarterPack|StarterGui|LocalizationService|Teleport Service|CollectionService|PhysicsService|InsertService|GamePassService|Debris|CookiesService|Selection|VRService|ContextActionService|ScriptService|AssetService|TouchInputService|Packages|GuidRegistryService|ServerScriptService|DataStoreService|HttpService|ReplicatedStorage|Lighting|Teams|VoiceChatService|VideoService|OpenCloudService"):gmatch(
			"[^|]+"
		)
	do
		uncopied[name] = true
	end

	for name in
		("Run Service|GuiService|Stats|LogService|MicroProfilerService|ContentProvider|KeyframeSequenceProvider|AnimationClipProvider|MarketplaceService|PointsService|NotificationService|HttpRbxApiService|TextService|SharedTableRegistry|PolicyService|BadgeService|FriendService|UserInputService|KeyboardService|MouseService|BrowserService|CaptureService|AnalyticsService|SlimContentProvider|Script Context|MessagingService|NetworkClient|FeatureRestrictionManager|CommerceService|RecommendationService|AdService|SocialService|AvatarCreationService|AvatarEditorService|GenerationService|ScriptProfilerService|HeapProfilerService|ModerationService|JointsService|PathfindingService|HapticService|GroupService|ReflectionService|EncodingService"):gmatch(
			"[^|]+"
		)
	do
		emptied[name] = true
	end

	api.locks.PlayerMouse = "locked"

	for _, class in ipairs({
		"ScreenshotHud",
		"ClientReplicator",
		"Terrain",
		"Translator",
		"UserGameSettings",
		"PlayerGui",
		"PlayerScripts",
	}) do
		api.locks[class] = "forbidden"
	end

	for class in pairs(saved) do
		api.locks[class] = "forbidden"
	end

	function methods.Clone(self)
		local node = nodes[self]
		local class = node.ClassName
		local service = node.Parent and nodes[node.Parent].ClassName == "DataModel"

		if class == "Player" then
			return nil
		elseif class == "Terrain" then
			error("Cannot Clone() Terrain", 0)
		elseif saved[class] ~= nil then
			error(fullName(self) .. " cannot be cloned", 0)
		elseif class == "DataModel" or class == "StatsItem" or service and (uncopied[node.Name] or uncopied[class]) then
			error((class == "StatsItem" and fullName(self) or node.Name) .. " cannot be cloned", 0)
		end

		if
			emptied[class]
			or service and emptied[node.Name]
			or class == "Translator"
			or class == "Path"
			or class == "PathfindingService"
		then
			return nil
		end

		if not archivable(self) then
			return nil
		end

		local copies = {}

		local function copy(source)
			local node = nodes[source]
			local made = create(node.ClassName, node.Name)
			local target = nodes[made]
			target.props = table.clone(node.props)

			for k, v in pairs(target.props) do
				if v == node then
					target.props[k] = target
				end
			end

			target.attributes = table.clone(node.attributes)
			target.lenient = node.lenient
			target.points = node.points and table.clone(node.points)
			target.loc = node.loc and I.cloneLoc(node.loc)

			for _, tag in ipairs(node.tags) do
				I.tag(made, tag)
			end

			copies[source] = made

			for _, hook in ipairs(I.onClone) do
				hook(source, made)
			end

			for _, other in ipairs(node.children) do
				local kind = nodes[other].ClassName

				if archivable(other) and kind ~= "Path" and kind ~= "Player" then
					setParent(copy(other), made)
				end
			end

			return made
		end

		local made = copy(self)

		for _, new in pairs(copies) do
			local props = nodes[new].props

			for k, v in pairs(props) do
				if copies[v] then
					props[k] = copies[v]
				end
			end

			local attributes = nodes[new].attributes

			for k, v in pairs(attributes) do
				if copies[v] then
					attributes[k] = copies[v]
				end
			end
		end

		return made
	end

	methods.clone = methods.Clone

	function methods.GetDebugId()
		return "0_1"
	end

	function methods.GetActor(self)
		local current = self

		while current do
			if nodes[current].ClassName == "Actor" then
				return current
			end

			current = nodes[current].Parent
		end

		return nil
	end

	function I.tag(instance, tag)
		local node = nodes[instance]

		if table.find(node.tags, tag) then
			return
		end

		table.insert(node.tags, tag)
		tagged[tag] = tagged[tag] or {}
		table.insert(tagged[tag], instance)

		if inGame(instance) then
			tagWorld(tag, 1)
			tagSignal(tag, "added", instance)
		end

		hooks(I.onTagged, instance)
	end

	local function untag(instance, tag)
		local node = nodes[instance]
		local i = table.find(node.tags, tag)

		if not i then
			return
		end

		table.remove(node.tags, i)
		table.remove(tagged[tag], table.find(tagged[tag], instance))

		if inGame(instance) then
			tagWorld(tag, -1)
			tagSignal(tag, "removed", instance)
		end

		hooks(I.onTagged, instance)
	end

	local function tagText(value, index)
		if type(value) == "string" then
			return value
		elseif type(value) == "number" then
			return tostring(value)
		end

		local kind = typeof(value)
		R.engineWarn("argument #" .. (index or 1) .. " expects a string, but " .. kind .. " was passed")

		return kind == "Instance" and "Instance"
			or kind == "table" and "{}"
			or kind == "EnumItem" and value.Name
			or tostring(value)
	end

	local function tagArguments(self, ...)
		local count = select("#", ...)
		local a, b = ...

		if nodes[self].ClassName == "CollectionService" then
			if count >= 2 and typeof(a) ~= "Instance" then
				if a == nil then
					return nil
				end

				return self, tagText(a)
			end

			if count == 0 then
				error("Argument 1 missing or nil", 0)
			elseif a == nil then
				error("Argument 2 missing or nil", 0)
			elseif count >= 2 then
				if b == nil then
					error("Argument 3 missing or nil", 0)
				end

				return a, tagText(b, 2)
			end

			return self, tagText(a)
		end

		if a == nil then
			error("Argument 1 missing or nil", 0)
		end

		return self, tagText(a)
	end

	function methods.AddTag(self, ...)
		local instance, tag = tagArguments(self, ...)

		if instance then
			I.tag(instance, tag)
		end
	end

	function methods.RemoveTag(self, ...)
		local instance, tag = tagArguments(self, ...)

		if instance then
			untag(instance, tag)
		end
	end

	function methods.HasTag(self, ...)
		local instance, tag = tagArguments(self, ...)
		return instance ~= nil and table.find(nodes[instance].tags, tag) ~= nil
	end

	function methods.GetTags(self, other)
		local out = table.clone(nodes[nodes[other] and other or self].tags)
		table.sort(out)

		return out
	end

	function methods.GetAllTags()
		local out = {}

		for tag, list in pairs(tagged) do
			for _, instance in ipairs(list) do
				if inGame(instance) then
					out[#out + 1] = tag
					break
				end
			end
		end

		table.sort(out)
		return out
	end

	function methods.GetTagged(_, tag)
		emit("GetTagged " .. R.show(tag))
		local out = {}

		for _, instance in ipairs(tagged[tag] or {}) do
			if inGame(instance) then
				out[#out + 1] = instance
			end
		end

		return out
	end

	function methods.GetInstanceAddedSignal(self, tag)
		if tag == nil then
			error("Argument 1 missing or nil", 0)
		end

		if type(tag) == "table" then
			R.engineWarn("argument #1 expects a string, but table was passed")
			tag = "{}"
		elseif tag == "" then
			error("Empty tag string provided to GetInstanceAddedSignal", 0)
		end

		return wrapSignal(data[I.signal(self, "tag added " .. tostring(tag))])
	end

	function methods.GetInstanceRemovedSignal(self, tag)
		if tag == nil then
			error("Argument 1 missing or nil", 0)
		end

		if type(tag) == "table" then
			R.engineWarn("argument #1 expects a string, but table was passed")
			tag = "{}"
		elseif tag == "" then
			error("Empty tag string provided to GetInstanceRemovedSignal", 0)
		end

		return wrapSignal(data[I.signal(self, "tag removed " .. tostring(tag))])
	end

	local keyNames = {
		InstanceHandle = "InstanceRef",
		["function"] = "Function",
		table = "Table",
		vector = "Vector3",
		buffer = "Buffer",
		CFrame = "CoordinateFrame",
		EnumItem = "token",
		Rect = "Rect2D",
		BrickColor = "int",
		RBXScriptSignal = "EventInstance",
		RBXScriptConnection = "Connection",
		userdata = "null",
		Enum = "null",
		Enums = "null",
		RotationCurveKey = "null",
	}

	local function keyName(k)
		if type(k) == "string" then
			return k
		elseif type(k) == "number" then
			return string.format("%d", k)
		elseif type(k) == "boolean" or type(k) == "thread" then
			error("Invalid table key type used", 0)
		end

		local kind = typeof(k)
		local shown = kind == "Instance" and k.Name or tostring(k)

		return "<" .. (keyNames[kind] or kind) .. "> (" .. shown .. ")"
	end

	I.keyName = keyName

	local function packed(value, seen, depth)
		if type(value) == "thread" then
			return nil
		end

		if type(value) ~= "table" then
			if type(value) == "buffer" then
				local copy = buffer.create(buffer.len(value))
				buffer.copy(copy, 0, value)

				return copy
			end

			if typeof(value) == "User" then
				return I.copyUser(value)
			end

			if typeof(value) == "InstanceHandle" then
				return D.instanceHandle(D.handleTarget(value))
			end

			return value
		end

		local length = #value
		local isList = length > 0 or rawget(value, 1) ~= nil

		if depth + (isList and 1 or 2) > 299 and next(value) ~= nil then
			error("Max lua stack size reached", 0)
		end

		if seen[value] then
			error("tables cannot be cyclic", 0)
		end

		seen[value] = true
		local out = {}

		if isList then
			out = table.create(math.max(length, 1))

			for i = 1, math.max(length, 1) do
				out[i] = packed(rawget(value, i), seen, depth + 1)
			end
		else
			for k, v in pairs(value) do
				local key = keyName(k)

				if type(v) ~= "thread" then
					out[key] = packed(v, seen, depth + 2)
				end
			end
		end

		seen[value] = nil
		return out
	end

	local function copied(...)
		local args = table.pack(...)

		for i = 1, args.n do
			args[i] = packed(args[i], {}, args.n)
		end

		return table.unpack(args, 1, args.n)
	end

	local function copiedResults(...)
		local args = table.pack(...)

		for i = 1, args.n do
			args[i] = packed(args[i], {}, args.n - 1)
		end

		return table.unpack(args, 1, args.n)
	end

	D.copyTable = function(value, depth)
		return packed(value, {}, depth)
	end

	function methods.FireServer(self, ...)
		send("FireServer", fullName(self), ...)
	end

	function methods.InvokeServer(self, ...)
		send("InvokeServer", fullName(self), ...)

		if not coroutine.isyieldable() then
			error("thread is not yieldable", 0)
		end

		local reply = R.serverReplies and R.serverReplies[fullName(self)]

		if reply then
			local results = table.pack(reply(...))
			local shown = {}

			for i = 1, results.n do
				shown[i] = R.value(results[i])
			end

			R.event("server", { api = "InvokeServer reply", target = R.value(self), ret = shown }, true)
			return table.unpack(results, 1, results.n)
		end

		local full = fullName(self)
		R.pendingInvokes[full] = R.pendingInvokes[full] or {}
		table.insert(R.pendingInvokes[full], { co = coroutine.running(), args = table.pack(...) })

		return coroutine.yield()
	end

	function methods.Fire(self, ...)
		send("Fire", fullName(self), ...)

		if nodes[self].signals.Event then
			I.copyFor = copied
			I.fire(nodes[self].signals.Event, copied(...))
		end
	end

	function methods.Invoke(self, ...)
		for i = 1, select("#", ...) do
			D.markShared((select(i, ...)))
		end

		send("Invoke", fullName(self), ...)
		local f = nodes[self].props.OnInvoke

		if type(f) == "function" then
			return copiedResults(f(copied(...)))
		end

		if not coroutine.isyieldable() then
			error("thread is not yieldable", 0)
		end

		local co = coroutine.running()
		return coroutine.yield(co)
	end

	local services = {}

	I.existingService = function(name)
		return services[name]
	end

	local function serviceName(name)
		local access = api.access[name]
		return access and access.got and access.got:sub(1, 1) ~= "!" and access.got or api.services[name] or name
	end

	function I.service(name)
		if name == "CoreGui" and not I.hiddenGui then
			return nil
		end

		if services[name] then
			return services[name]
		end

		if not api.classes[name] then
			return nil
		end

		local made = create(name, name == "Workspace" and "Workspace" or serviceName(name))
		services[name] = made
		setParent(made, I.game)

		raise(I.game, "ServiceAdded", made)
		return made
	end

	local known

	local function isName(name)
		if not known then
			known = { x = true, y = true, z = true, r = true, g = true, b = true, p = true }

			for _, listed in ipairs(api.known) do
				known[listed] = true
			end

			for class, info in pairs(api.classes) do
				known[class] = true

				for _, group in ipairs({ info.props, info.methods, info.events, info.types }) do
					for member in pairs(group) do
						known[member] = true
					end
				end
			end

			for enum, items in pairs(api.enums) do
				known[enum] = true

				for item in items:gmatch("([^,=]+)=") do
					known[item] = true
				end
			end
		end

		return known[name] == true
	end

	local serviceNames

	local function isService(name)
		if not serviceNames then
			serviceNames = {}

			for _, listed in ipairs(api.gettable) do
				serviceNames[listed] = true
			end
		end

		return serviceNames[name] == true
	end

	local function lookup(name, making)
		if type(name) == "number" then
			name = tostring(name)
		end

		if type(name) ~= "string" then
			if name == nil then
				error("Argument 1 missing or nil", 0)
			end

			return nil
		end

		local access = api.access[name]

		if access and not services[name] then
			if making and access.got and access.got:sub(1, 1) == "!" then
				error((access.got:sub(2):gsub("<game>", nodes[I.game].Name)), 0)
			end

			return making and access.got and I.service(name) or nil
		end

		local found = (services[name] or isService(name) or not api.classes[name]) and I.service(name) or nil

		if not found and not isName(name) then
			error("'" .. name .. "' is not a valid Service name", 0)
		end

		return found
	end

	function methods.GetService(self, name)
		local own = nodes[self] and nodes[self].services

		if own then
			return own[name]
		end

		emit("GetService " .. tostring(name))

		if name == "CoreGui" and not I.hiddenGui then
			return nil
		end

		return lookup(name, true)
	end

	methods.service = methods.GetService

	function methods.FindService(_, name)
		return lookup(name)
	end

	local function points(self)
		local node = nodes[self]
		node.points = node.points or {}

		return node.points
	end

	local function space(self)
		local parent = nodes[self].Parent

		if parent and nodes[parent].info.isa.GuiBase2d then
			return I.absoluteSize(parent)
		end

		return D.vec2(0, 0)
	end

	local function point(value)
		return D.copyPoint(value)
	end

	local function index(value, name, count)
		local n = type(value) == "boolean" and (value and 1 or 0) or tonumber(value)
		n = n < 0 and math.ceil(n - 0.5) or math.floor(n + 0.5)

		if n ~= n or n >= 2 ^ 31 or n < -2 ^ 31 then
			n = -2 ^ 31
		end

		if n < 1 or n > count then
			error("Path2D:" .. name .. "() at index " .. string.format("%.0f", n) .. " access out of bounds", 0)
		end

		return n
	end

	local function parented(self)
		local parent = nodes[self].Parent

		if not parent or not (nodes[parent].info.isa.GuiObject or nodes[parent].info.isa.LayerCollector) then
			error("Attempting to use Path2D with invalid parent", 0)
		end
	end

	local function measured(self)
		P.setClosed(self.Closed == true)

		if #points(self) > 0 then
			parented(self)
		end

		nodes[self].spline = #points(self)
	end

	local function queried(self, name)
		if #points(self) < 2 then
			error("Path2D:" .. name .. "() attempting to query with zero segments", 0)
		end

		measured(self)
	end

	local function edited(self)
		I.raise(self, "ControlPointChanged")
	end

	local function splineError(action, at)
		error("Spline " .. action .. " control point at index " .. at .. " access out of bounds", 0)
	end

	function methods.GetControlPoints(self)
		local out = {}

		for i, value in ipairs(points(self)) do
			out[i] = point(value)
		end

		return out
	end

	function methods.GetControlPoint(self, i)
		return point(points(self)[index(i, "GetControlPoint", #points(self))])
	end

	function methods.SetControlPoints(self, list)
		if next(list) ~= nil and #list == 0 then
			error("Unable to cast Dictionary to Array", 0)
		end

		if #list > 100 then
			methods.SetControlPoints(self, table.move(list, 1, 100, 1, {}))
			error("Path2D:SetControlPoints() only supports 100 control points.", 0)
		end

		local out = {}

		for i = 1, #list do
			if typeof(list[i]) ~= "Path2DControlPoint" then
				error("Variant cast failed", 0)
			end

			out[i] = point(list[i])
		end

		nodes[self].points = out
		edited(self)
	end

	function methods.GetMaxControlPoints()
		return 100
	end

	function methods.InsertControlPoint(self, i, p)
		local at = index(i, "InsertControlPoint", #points(self) + 1)

		if #points(self) >= 100 then
			error("Path2D:InsertControlPoint() only supports 100 control points.", 0)
		end

		parented(self)
		table.insert(points(self), at, point(p))
		local held = nodes[self].spline or 0

		if at - 1 > held then
			splineError("inserting", at - 1)
		end

		nodes[self].spline = held + 1
		edited(self)
	end

	function methods.RemoveControlPoint(self, i)
		local at = index(i, "RemoveControlPoint", #points(self))
		table.remove(points(self), at)
		local held = nodes[self].spline or 0

		if at - 1 >= held then
			splineError("removing", at - 1)
		end

		nodes[self].spline = held - 1
		edited(self)
	end

	function methods.UpdateControlPoint(self, i, p)
		local at = index(i, "UpdateControlPoint", #points(self))
		parented(self)
		points(self)[at] = point(p)

		if at - 1 >= (nodes[self].spline or 0) then
			splineError("updating", at - 1)
		end

		edited(self)
	end

	function methods.GetLength(self)
		measured(self)
		return P.length(points(self), space(self))
	end

	function methods.GetBoundingRect(self)
		measured(self)
		return P.bounds(points(self), space(self), self.Thickness)
	end

	function methods.GetPositionOnCurve(self, t)
		queried(self, "GetPositionOnCurve")
		return P.position("GetPositionOnCurve", points(self), space(self), t)
	end

	function methods.GetPositionOnCurveArcLength(self, t)
		queried(self, "GetPositionOnCurveArcLength")
		return P.position("GetPositionOnCurveArcLength", points(self), space(self), t)
	end

	function methods.GetTangentOnCurve(self, t)
		queried(self, "GetTangentOnCurve")
		return P.tangent("GetTangentOnCurve", points(self), space(self), t)
	end

	function methods.GetTangentOnCurveArcLength(self, t)
		queried(self, "GetTangentOnCurveArcLength")
		return P.tangent("GetTangentOnCurveArcLength", points(self), space(self), t)
	end

	I.methods = methods
	I.find = find
	I.walk = walk
	local game = create("DataModel", "Game")
	I.game = game

	return I
end