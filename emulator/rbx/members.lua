return function(D, I, api, R)
	local nodes, methods = I.nodes, I.methods
	local raw = I.raw

	local function plain(message)
		error(message, 0)
	end

	local function required(...)
		for index = 1, select("#", ...) do
			if select(index, ...) == nil then
				plain("Argument " .. index .. " missing or nil")
			end
		end
	end

	local function classOf(self)
		return nodes[self].ClassName
	end

	local function castName(value)
		if type(value) == "table" then
			return (value[1] ~= nil or next(value) == nil) and "Array" or "Dictionary"
		end

		return I.arguments.castName(value)
	end

	local function studioOnly(name)
		return function()
			plain("Usage error: " .. name .. " can only be called in Studio.")
		end
	end

	methods.RegisterKeyframeSequence = studioOnly("RegisterKeyframeSequence")
	methods.RegisterAnimationClip = studioOnly("RegisterAnimationClip")

	local function soloOnly()
		plain("Usage error: RegisterActiveKeyframeSequence can only be used in Solo mode.")
	end

	function methods.RegisterActiveKeyframeSequence()
		soloOnly()
	end

	function methods.RegisterActiveAnimationClip()
		soloOnly()
	end

	local function fetch(_, user)
		if user == nil then
			plain("Argument 1 missing or nil")
		end

		if not (type(user) == "number" or type(user) == "boolean" or type(user) == "string" and tonumber(user)) then
			plain(
				"Unable to cast "
					.. (typeof(user) == "EnumItem" and tostring(user.EnumType) or castName(user))
					.. " to User"
			)
		end

		if not coroutine.isyieldable() then
			plain("thread is not yieldable")
		end

		local co = coroutine.running()

		R.after(0, function()
			R.resume(co)
		end)

		coroutine.yield()
		plain("HTTP 403")
	end

	methods.GetAnimationsAsync = fetch
	methods.GetAnimations = fetch

	function methods.GetClipEvaluatorAsync(_, id)
		required(id)

		if type(id) ~= "string" and typeof(id) ~= "Content" then
			plain("Unable to cast " .. castName(id) .. " to ContentId")
		end

		plain("AnimationClipProvider:GetClipEvaluatorAsync is not currently enabled")
	end

	local plays = 0
	local previousPlay = methods.Play

	function methods.Play(self, ...)
		if classOf(self) == "AnimationTrack" then
			plays += 1
			nodes[self].playedAt = plays
		end

		return previousPlay(self, ...)
	end

	function methods.GetTrackByAnimationId(self, id)
		required(id)

		if type(id) ~= "string" then
			plain("Unable to cast " .. castName(id) .. " to ContentId")
		end

		local found, latest = nil, 0

		for _, track in ipairs(nodes[self].tracks or {}) do
			local animation = track.Animation
			local at = nodes[track].playedAt

			if at and at > latest and animation and animation.AnimationId == id then
				found, latest = track, at
			end
		end

		return found
	end

	local function array(list)
		if type(list) ~= "table" then
			return false
		end

		local count = 0

		for _ in pairs(list) do
			count += 1
		end

		for index = 1, count do
			if rawget(list, index) == nil then
				return false
			end
		end

		return true
	end

	function methods.ApplyJointVelocities(_, motors)
		required(motors)

		if not array(motors) then
			plain("motors must be an array.")
		end

		for index, motor in ipairs(motors) do
			if typeof(motor) ~= "Instance" then
				plain("Value at index " .. index .. " was not an instance.")
			end
		end

		for index, motor in ipairs(motors) do
			if not nodes[motor].info.isa.Motor6D then
				plain("Value at index " .. index .. " was not a Motor6D.")
			end
		end
	end

	function methods.RegisterEvaluationParallelCallback(_, callback)
		required(callback)

		if type(callback) ~= "function" then
			plain("Unable to cast " .. castName(callback) .. " to Function")
		end

		plain("RegisterEvaluationParallelCallback is not enabled!")
	end

	local parameterKinds = {
		Vector3 = true,
		CFrame = true,
		Vector2 = true,
		Color3 = true,
		UDim2 = true,
		EnumItem = true,
		number = true,
		string = true,
		boolean = true,
		NumberRange = true,
		BrickColor = true,
	}

	function methods.SetParameter(self, ...)
		local key, value = ...
		required(key)

		if select("#", ...) < 2 or value == nil then
			plain("Argument 2 missing or nil")
		end

		local node = nodes[self]
		node.parameters = node.parameters or {}

		if not parameterKinds[typeof(value)] or value ~= value then
			if type(value) == "table" and node.parameters[tostring(key)] == nil then
				return
			end

			value = 0
		end

		node.parameters[tostring(key)] = value
	end

	local previousGetParameter = methods.GetParameter

	function methods.GetParameter(self, ...)
		if classOf(self) ~= "AnimationTrack" and previousGetParameter then
			return previousGetParameter(self, ...)
		end

		local key = ...
		required(key)
		local held = nodes[self].parameters

		return held and held[tostring(key)]
	end

	function methods.GetParameterDefaults()
		return {}
	end

	local function unavailable(name)
		return function()
			plain("AnimationTrack:" .. name .. " is not available yet!")
		end
	end

	methods.GetTargetNames = unavailable("GetTargetNames")
	methods.GetTargetInstance = unavailable("GetTargetInstance")
	methods.SetTargetInstance = unavailable("SetTargetInstance")

	local function pins(self)
		local node = nodes[self]
		node.pins = node.pins or {}

		return node.pins
	end

	local function pinsChanged(self)
		I.raise(self, "InputPinsChanged")
	end

	local function pinName(value)
		return type(value) == "string" and value or tostring(value)
	end

	function methods.GetOrderedInputPinNames(self)
		return table.clone(pins(self))
	end

	function methods.AddInputPin(self, name)
		required(name)
		table.insert(pins(self), pinName(name))
		pinsChanged(self)
	end

	function methods.RemoveInputPin(self, name)
		required(name)
		local list = pins(self)
		local at = table.find(list, pinName(name))

		if at then
			table.remove(list, at)
		end

		pinsChanged(self)
	end

	function methods.SetOrderedInputPinNames(self, list)
		required(list)

		if type(list) ~= "table" then
			plain("Unable to cast " .. castName(list) .. " to Array")
		end

		if not array(list) then
			plain("Unable to cast Dictionary to Array")
		end

		local made = {}

		for index, value in ipairs(list) do
			if type(value) ~= "string" then
				return
			end

			made[index] = value
		end

		nodes[self].pins = made

		pinsChanged(self)
	end

	do
		local function frameOfPart(part)
			return I.raw(part, "CFrame") or D.CFrame.new()
		end

		local function driver(part)
			for _, joint in ipairs(I.walk(I.game, {})) do
				local class = nodes[joint].ClassName

				if (class == "Motor6D" or class == "Motor") and joint.Part1 == part then
					return joint
				end
			end

			return nil
		end

		local function chain(self)
			local from, to = self.ChainRoot, self.EndEffector

			if not from or not to then
				return {}
			end

			if to:IsA("Attachment") and not to:IsA("Bone") then
				to = to.Parent
			end

			local out = {}

			if to:IsA("Bone") then
				local current = to

				while current and current:IsA("Bone") do
					table.insert(out, 1, current.WorldCFrame)

					if current == from then
						local above = current.Parent
						out.before = above:IsA("Bone") and above.WorldCFrame or frameOfPart(above)

						return out
					end

					current = current.Parent
				end

				if current == from then
					table.insert(out, 1, frameOfPart(current))
				end

				return out
			end

			local current = to
			local parents

			while current and #out < 100 do
				local joint = driver(current)

				if not joint then
					parents = nil

					if #out == 0 then
						out[1] = frameOfPart(current)
					end

					break
				end

				table.insert(out, 1, frameOfPart(joint.Part0) * joint.C0)
				parents = driver(joint.Part0)

				if current == from then
					break
				end

				current = joint.Part0
			end

			if parents then
				out.before = frameOfPart(parents.Part0) * parents.C0
			end

			return out
		end

		function methods.GetChainCount(self)
			return math.max(#chain(self) - 1, 0)
		end

		function methods.GetChainLength(self)
			local list, total = chain(self), 0

			for index = 2, #list do
				total = D.f32(total + D.f32((list[index].Position - list[index - 1].Position).Magnitude))
			end

			return total
		end

		local function index(value)
			return math.floor(tonumber(value) + 0.5)
		end

		function methods.GetNodeWorldCFrame(self, at)
			return chain(self)[index(at)] or D.CFrame.new()
		end

		function methods.GetNodeLocalCFrame(self, at)
			local list = chain(self)
			local i = index(at)
			local here, before = list[i], list[i - 1] or i == 1 and list.before

			if not here then
				return D.CFrame.new()
			end

			return before and before:ToObjectSpace(here) or here
		end

		local all = {
			"Root",
			"Waist",
			"Spine",
			"Chest",
			"Neck",
			"HeadBase",
			"LeftClavicle",
			"LeftShoulder",
			"LeftElbow",
			"LeftWrist",
			"RightClavicle",
			"RightShoulder",
			"RightElbow",
			"RightWrist",
			"LeftHip",
			"LeftKnee",
			"LeftAnkle",
			"LeftToeBase",
			"RightHip",
			"RightKnee",
			"RightAnkle",
			"RightToeBase",
		}
		local r15 = {
			"Root",
			"Waist",
			"Neck",
			"LeftShoulder",
			"LeftElbow",
			"LeftWrist",
			"RightShoulder",
			"RightElbow",
			"RightWrist",
			"LeftHip",
			"LeftKnee",
			"LeftAnkle",
			"RightHip",
			"RightKnee",
			"RightAnkle",
		}
		local r6 = { "Root", "Neck", "LeftShoulder", "RightShoulder", "LeftHip", "RightHip" }

		function methods.GetJointNames()
			return table.clone(all)
		end

		function methods.GetR15JointNames()
			return table.clone(r15)
		end

		function methods.GetR6JointNames()
			return table.clone(r6)
		end

		function methods.GetJointFromName(self, name)
			for _, known in ipairs(all) do
				if known:lower() == tostring(name):lower() then
					return self[known]
				end
			end

			return nil
		end

		local fingers = setmetatable({}, { __mode = "k" })

		function methods.SetFingerControl(self, at, value)
			local i = index(at)

			if value == nil then
				plain("Argument 2 missing or nil")
			end

			if i >= 1 and i <= 5 then
				fingers[self] = fingers[self] or {}
				fingers[self][i] = D.v3(
					math.clamp(value.X, 0, 1),
					math.clamp(value.Y, -1, 1),
					math.clamp(value.Z, -1, 1)
				)
			end
		end

		function methods.GetFingerControl(self, at)
			return fingers[self] and fingers[self][index(at)] or D.v3(0, 0, 0)
		end

		function methods.SetFingerTip(_, _, value)
			if value == nil then
				plain("Argument 2 missing or nil")
			end
		end

		function methods.GetFingerTip()
			return D.v3(0, 0, 0)
		end

		function methods.GetRawFinalTarget()
			return D.CFrame.new()
		end

		methods.GetSmoothedFinalTarget = methods.GetRawFinalTarget
	end

	function methods.GetStyled(self, name)
		required(name)
		local node = nodes[self]
		local restricted = node.info.security[name] or name == "UniqueId" and { read = "RobloxScript" }

		if
			restricted
			and not (restricted.read == "RobloxEngine" and restricted.write == "RobloxEngine")
			and restricted.read ~= ""
		then
			plain(
				"The current thread cannot call GetStyled() on '"
					.. name
					.. "' (lacking capability "
					.. restricted.read
					.. ")"
			)
		end

		if
			not (
				node.info.props[name]
				or node.info.types[name]
				or name == "Name"
				or name == "ClassName"
				or name == "Parent"
			)
		then
			plain("GetStyled(): No such property named `" .. tostring(name) .. "`")
		end

		return (self :: any)[name]
	end

	local function whole(n)
		return n >= 0 and math.floor(n + 0.5) or -math.floor(-n + 0.5)
	end

	table.insert(I.onClone, function(original, copy)
		if nodes[original].emotes then
			nodes[copy].emotes = { owned = {}, equipped = {} }

			for name, ids in pairs(nodes[original].emotes.owned) do
				nodes[copy].emotes.owned[name] = table.clone(ids)
			end

			for index, entry in ipairs(nodes[original].emotes.equipped) do
				nodes[copy].emotes.equipped[index] = table.clone(entry)
			end
		end
	end)

	local function emotes(self)
		local node = nodes[self]
		node.emotes = node.emotes or { owned = {}, equipped = {} }

		return node.emotes
	end

	local function copyEmotes(owned)
		local out = {}

		for name, ids in pairs(owned) do
			out[name] = table.clone(ids)
		end

		return out
	end

	local function copyEquipped(list)
		local out = {}

		for index, entry in ipairs(list) do
			out[index] = table.clone(entry)
		end

		return out
	end

	local function ownedChanged(self)
		I.raise(self, "EmotesChanged", copyEmotes(emotes(self).owned))
	end

	function methods.GetEmotes(self)
		return copyEmotes(emotes(self).owned)
	end

	function methods.GetEquippedEmotes(self)
		return copyEquipped(emotes(self).equipped)
	end

	function methods.SetEmotes(self, given)
		required(given)

		if type(given) ~= "table" then
			plain("Unable to cast " .. castName(given) .. " to Dictionary")
		end

		if given[1] ~= nil then
			plain("Unable to cast Array to Dictionary")
		end

		local owned = {}

		for name, ids in pairs(given) do
			local kept = {}

			if type(ids) == "table" then
				for key, id in pairs(ids) do
					if type(key) == "number" and type(id) == "number" then
						local one = whole(id)

						if not table.find(kept, one) then
							table.insert(kept, one)
						end
					end
				end
			end

			table.sort(kept)

			if #kept > 0 then
				owned[tostring(name)] = kept
			end
		end

		emotes(self).owned = owned
		ownedChanged(self)
	end

	function methods.AddEmote(self, name, id)
		required(name)
		required(nil == id and nil or name, id)

		if not tonumber(id) then
			plain("Unable to cast " .. castName(id) .. " to int64")
		end

		local owned = emotes(self).owned
		local ids = owned[tostring(name)] or {}
		local whole = whole(tonumber(id))

		if not table.find(ids, whole) then
			table.insert(ids, whole)
			table.sort(ids)
		end

		owned[tostring(name)] = ids
		ownedChanged(self)
	end

	function methods.RemoveEmote(self, name)
		required(name)
		local owned = emotes(self).owned

		if owned[tostring(name)] then
			owned[tostring(name)] = nil
			ownedChanged(self)
		end
	end

	function methods.SetEquippedEmotes(self, given)
		required(given)

		if type(given) ~= "table" then
			plain("Unable to cast " .. castName(given) .. " to Array")
		end

		local keys, dictionary = {}, false

		for key in pairs(given) do
			if type(key) == "number" then
				table.insert(keys, key)
			else
				dictionary = true
			end
		end

		if dictionary and #keys == 0 then
			plain("Unable to cast Dictionary to Array")
		end

		table.sort(keys)
		local slots, strings = {}, 0

		for _, key in ipairs(keys) do
			local entry = given[key]

			if type(entry) == "string" then
				strings += 1
				slots[strings] = entry
			elseif type(entry) == "table" and type(entry.Name) == "string" and type(entry.Slot) == "number" then
				local slot = whole(entry.Slot)

				if slot >= 0 then
					slots[slot] = entry.Name
				end
			end
		end

		local order = {}

		for slot in pairs(slots) do
			table.insert(order, slot)
		end

		table.sort(order)
		local list = {}

		for _, slot in ipairs(order) do
			if slot >= 0 then
				table.insert(list, { Name = slots[slot], Slot = slot })
			end
		end

		emotes(self).equipped = list
		I.raise(self, "EquippedEmotesChanged", copyEquipped(list))
	end

	local loggers = {}
	local loggerMeta = { __type = "Object", __metatable = "The metatable is locked" }
	local loggerState = setmetatable({}, { __mode = "k" })

	loggerMeta.__tostring = function()
		return "Logger"
	end

	loggerMeta.__index = function(self, key)
		local state = loggerState[self]

		if key == "Name" then
			return state.name
		elseif key == "ClassName" then
			return "Logger"
		elseif key == "Info" or key == "Warn" or key == "Error" or key == "Log" then
			return host.cfunction(function(_, ...)
				local count = select("#", ...)
				local a, b = ...

				if count == 0 or a == nil then
					plain("Argument 2 missing or nil")
				end

				if key == "Log" then
					if typeof(a) ~= "EnumItem" then
						plain("Unable to cast " .. castName(a) .. " to MessageType")
					end

					if b == nil then
						plain("Argument 3 missing or nil")
					end
				end

				local kind = key == "Log" and a.Name
					or key == "Info" and "MessageInfo"
					or key == "Warn" and "MessageWarning"
					or "MessageError"

				R.logged(kind, tostring(key == "Log" and b or a))
			end, key)
		end

		return plain(tostring(key) .. " is not a valid member of Logger")
	end

	D.seal(loggerMeta)

	function methods.GetLogger(_, name)
		if name == nil then
			error(string.char(1) .. "missing argument #2 to 'GetLogger' (string expected)", 0)
		end

		name = tostring(name)

		if not loggers[name] then
			local made = host.userdata(loggerMeta)
			loggerState[made] = { name = name }
			loggers[name] = made
		end

		return loggers[name]
	end

	do
		local users = setmetatable({}, { __mode = "k" })
		local meta = { __type = "User", __metatable = "The metatable is locked" }
		local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
		local INDETERMINATE = -2 ^ 63

		local function bytesOf(value)
			local out = {}

			for index = 8, 1, -1 do
				local byte = value % 256
				out[index] = byte
				value = (value - byte) / 256
			end

			return string.char(table.unpack(out))
		end

		local function numberOf(bytes)
			local value = 0

			for index = 1, 8 do
				local byte = string.byte(bytes, index)

				if index == 1 and byte >= 128 then
					byte -= 256
				end

				value = value * 256 + byte
			end

			return value
		end

		local function encode(raw)
			local out, bits, held = {}, 0, 0

			for index = 1, #raw do
				held = held * 256 + string.byte(raw, index)
				bits += 8

				while bits >= 6 do
					bits -= 6
					local digit = math.floor(held / 2 ^ bits)
					held -= digit * 2 ^ bits
					out[#out + 1] = string.sub(alphabet, digit + 1, digit + 1)
				end
			end

			if bits > 0 then
				local digit = held * 2 ^ (6 - bits)
				out[#out + 1] = string.sub(alphabet, digit + 1, digit + 1)
			end

			return table.concat(out)
		end

		local function decode(text)
			local out, bits, held = {}, 0, 0

			for ch in string.gmatch(text, ".") do
				ch = ch == "+" and "-" or ch == "/" and "_" or ch
				local digit = string.find(alphabet, ch, 1, true)

				if not digit then
					return nil
				end

				held = held * 64 + digit - 1
				bits += 6

				if bits >= 8 then
					bits -= 8
					local byte = math.floor(held / 2 ^ bits)
					held -= byte * 2 ^ bits
					out[#out + 1] = string.char(byte)
				end
			end

			return table.concat(out)
		end

		local function make(domain, domainId, id, domainBytes, idBytes, parsed)
			local user = host.userdata(meta)

			users[user] = {
				domain = domain,
				domainId = domainId,
				id = id,
				domainBytes = domainBytes or bytesOf(domainId),
				idBytes = idBytes or bytesOf(id),
				parsed = parsed,
			}

			return user
		end

		local function text(user)
			local state = users[user]
			return "U1." .. encode(string.char(state.domain) .. state.domainBytes .. state.idBytes)
		end

		I.copyUser = function(user)
			local state = users[user]
			return make(state.domain, state.domainId, state.id, state.domainBytes, state.idBytes, state.parsed)
		end

		local function callToString(...)
			if select("#", ...) == 0 then
				error("\1missing argument #1 to 'ToString' (User expected)", 0)
			end

			local self = ...

			if not users[self] then
				error("\1invalid argument #1 to 'ToString' (User expected, got " .. typeof(self) .. ")", 0)
			end

			return text(self)
		end

		local fixed = { Id = true, DomainId = true, DomainType = true }

		meta.__index = function(self, key)
			if type(key) ~= "string" then
				error("\1invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
			end

			local state = users[self]

			if key == "Id" then
				return state.id
			elseif key == "DomainId" then
				return state.domainId
			elseif key == "DomainType" then
				return D.Enum.DomainType:FromValue(state.domain)
			elseif key == "ToString" then
				return host.cfunction(callToString, "ToString")
			end

			return plain(key .. " is not a valid member of User")
		end

		meta.__newindex = function(_, key)
			if type(key) ~= "string" and type(key) ~= "number" then
				error("\1invalid argument #2 (string expected, got " .. typeof(key) .. ")", 0)
			end

			if fixed[key] then
				plain(key .. " member of User is read-only and cannot be assigned to")
			end

			plain(tostring(key) .. " is not a valid member of User")
		end

		meta.__tostring = text

		meta.__eq = function(a, b)
			return text(a) == text(b)
		end

		meta.__namecall = host.namecall
		meta.__notmethod = function(_, name)
			return plain(name .. " is not a valid member of User")
		end
		D.seal(meta)

		local function whole(value, index)
			local number = (type(value) == "number" or type(value) == "string") and tonumber(value)

			if not number then
				error(
					"\1invalid argument #" .. index .. " to 'fromId' (number expected, got " .. typeof(value) .. ")",
					0
				)
			end

			if number ~= number or math.abs(number) >= 2 ^ 63 then
				return INDETERMINATE
			end

			return number < 0 and math.ceil(number) + 0 or math.floor(number)
		end

		local library = {
			fromId = host.cfunction(function(...)
				local count = select("#", ...)

				if count ~= 1 and count ~= 3 then
					plain(
						"Invalid number of arguments. Expected either (domainUserId) or (domainUserId, domainType, domainId)."
					)
				end

				local id, domain, domainId = ...
				id = whole(id, 1)

				if count == 1 then
					plain("User: universe ID is not set")
				end

				if typeof(domain) == "EnumItem" and tostring(domain.EnumType) ~= "DomainType" then
					plain("Invalid type '" .. tostring(domain.EnumType) .. "' for enum 'DomainType'")
				end

				if typeof(domain) ~= "EnumItem" then
					plain("Invalid value for enum 'DomainType'")
				end

				return make(domain.Value, whole(domainId, 3), id)
			end, "fromId"),
			fromString = host.cfunction(function(...)
				local given = ...

				if given ~= nil and type(given) ~= "string" and type(given) ~= "number" then
					error("\1invalid argument #1 to 'fromString' (string expected, got " .. typeof(given) .. ")", 0)
				end

				local source = given == nil and "" or tostring(given)
				source = string.split(source, "\0")[1]

				if string.sub(source, 1, 3) ~= "U1." or #source == 3 then
					plain("User string is missing required prefix")
				end

				local payload = string.sub(source, 4)
				local body = string.split(payload, "=")[1]
				local kept = string.gsub(body, "[!]", "")
				local raw = #kept == 23 and not (#payload == #body and #body % 4 == 0) and decode(kept)

				if not raw then
					plain("User string has invalid payload length")
				end

				local domain = string.byte(raw, 1)

				if domain ~= 1 and domain ~= 3 then
					plain("User string has invalid domain type")
				end

				local domainBytes, idBytes = string.sub(raw, 2, 9), string.sub(raw, 10, 17)
				return make(domain, numberOf(domainBytes), numberOf(idBytes), domainBytes, idBytes, true)
			end, "fromString"),
		}

		table.freeze(library)
		D.User = library

		local function userId(value)
			if typeof(value) == "User" then
				local state = users[value]

				if state.parsed or state.domain == 1 and (state.id <= 0 or state.id >= 556755813888) then
					return 0
				end

				return state.id
			end

			local number = type(value) == "boolean" and (value and 1 or 0) or tonumber(value)

			if number then
				if number ~= number then
					return INDETERMINATE
				end

				return math.floor(number + 0.5)
			end

			plain("Unable to cast " .. castName(value) .. " to User")
		end

		for _, name in ipairs({ "GetUserThumbnailAsync", "GetPlayerByUserId", "IsFriendsWith", "IsFriendsWithAsync" }) do
			local previous = methods[name]

			methods[name] = function(self, value, ...)
				if value == nil then
					return previous(self, value, ...)
				end

				if typeof(value) == "User" and name == "GetPlayerByUserId" and not users[value].parsed then
					return previous(
						self,
						users[value].id == I.localPlayer.UserId and users[value].id or userId(value),
						...
					)
				end

				return previous(self, userId(value), ...)
			end
		end

		I.derive("Player", "User", function(self)
			return make(1, 0, 0)
		end)
	end

	local fresh = setmetatable({}, { __mode = "k" })
	local known = setmetatable({}, { __mode = "k" })

	table.insert(I.onPlaced, function(moved)
		for _, instance in ipairs(moved) do
			if nodes[instance].info.isa.BasePart and I.inGame(instance) and not known[instance] then
				fresh[instance] = true
				known[instance] = true
			end
		end
	end)

	table.insert(I.onMoved, function(moved)
		for _, instance in ipairs(moved) do
			if known[instance] and not I.inGame(instance) then
				known[instance] = nil
			end
		end
	end)

	R.physics[#R.physics + 1] = function()
		table.clear(fresh)
	end

	I.rawRaycast = methods.Raycast
	I.unindexed = fresh

	for _, name in ipairs({ "Raycast", "GetPartBoundsInBox", "GetPartBoundsInRadius", "GetPartsInPart" }) do
		local previous = methods[name]

		methods[name] = function(...)
			table.clear(fresh)
			return previous(...)
		end
	end

	local cast = I.rawRaycast

	function methods.GetLargestCutoffDistance(self, ignore)
		if ignore == nil then
			plain("Argument 1 missing or nil")
		end

		local frame, focus = self.CFrame, self.Focus.Position
		local near, view = -self.NearPlaneZ, self.ViewportSize
		local half = near * math.tan(math.rad(self.FieldOfView) / 2)
		local wide = half * (view.Y > 0 and view.X / view.Y or 1)
		local back = -frame.LookVector
		local reach = (frame.Position - focus):Dot(back) - near

		if not (reach > 0) then
			return 0
		end

		local excluded = type(ignore) == "table" and table.clone(ignore) or {}
		local params = D.RaycastParams.new()
		params.FilterType = D.Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = excluded
		local nearest = nil
		local held = table.clone(fresh)

		for _, corner in ipairs({ { 0, 0 }, { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }) do
			local origin = focus + frame.RightVector * (corner[1] * wide) + frame.UpVector * (corner[2] * half)

			for _ = 1, 64 do
				local hit = cast(I.service("Workspace"), origin, back * reach, params)

				if not hit then
					break
				end

				local part = hit.Instance

				if
					not held[part]
					and part.CanCollide
					and part.Transparency <= 0.95001
					and part.Transparency < 0.9500001
				then
					nearest = math.min(nearest or reach, hit.Distance)
					break
				end

				table.insert(excluded, part)
				params.FilterDescendantsInstances = excluded
			end
		end

		return nearest and reach - nearest or 0
	end

	for _, name in ipairs({ "GetDataStore", "GetOrderedDataStore" }) do
		local previous = methods[name]

		methods[name] = function(self, store, scope, ...)
			if store == "" then
				plain("DataStore name can't be empty string")
			elseif type(store) == "string" and #store > 50 then
				plain("DataStore name is too long")
			elseif scope == "" then
				plain("DataStore scope can't be empty string")
			elseif type(scope) == "string" and #scope > 50 then
				plain("DataStore scope is too long")
			end

			if previous then
				return previous(self, store, scope, ...)
			end

			return nil
		end
	end

	local previousParty = methods.TeleportPartyAsync

	function methods.TeleportPartyAsync(self, place, players, ...)
		if players == nil then
			plain("Argument 2 missing or nil")
		elseif type(players) ~= "table" then
			plain("Unable to cast value to Objects")
		end

		return previousParty(self, place, players, ...)
	end

	local function holder(class, child, add, get, remove)
		local previousAdd, previousGet, previousRemove = methods[add], methods[get], methods[remove]

		methods[add] = function(self, ...)
			if not nodes[self].info.isa[class] then
				return previousAdd and previousAdd(self, ...)
			end

			if select("#", ...) == 0 then
				plain("Argument 1 missing or nil")
			end

			local given = ...

			if given == nil then
				return
			end

			if typeof(given) ~= "Instance" then
				plain("Unable to cast value to Object")
			end

			given.Parent = self
		end

		methods[get] = function(self, ...)
			if not nodes[self].info.isa[class] then
				if previousGet then
					return previousGet(self, ...)
				end

				return {}
			end

			local out = {}

			for _, other in ipairs(nodes[self].children) do
				if nodes[other].info.isa[child] then
					table.insert(out, other)
				end
			end

			return out
		end

		methods[remove] = function(self, ...)
			if not nodes[self].info.isa[class] then
				return previousRemove and previousRemove(self, ...)
			end

			local given = ...

			if given == nil then
				return
			end

			if typeof(given) ~= "Instance" then
				plain("Unable to cast value to Object")
			end

			if nodes[given].Parent == self then
				given.Parent = nil
			end
		end
	end

	holder("KeyframeSequence", "Keyframe", "AddKeyframe", "GetKeyframes", "RemoveKeyframe")
	holder("Keyframe", "Pose", "AddPose", "GetPoses", "RemovePose")
	holder("Keyframe", "KeyframeMarker", "AddMarker", "GetMarkers", "RemoveMarker")

	holder("Pose", "Pose", "AddSubPose", "GetSubPoses", "RemoveSubPose")

	do
		local owned = {
			GameSettings = true,
			DebugSettings = true,
			PhysicsSettings = true,
			RenderSettings = true,
			Studio = true,
			GlobalSettings = true,
			UserSettings = true,
			GenericSettings = true,
			ServiceProvider = true,
			Players = true,
			Workspace = true,
			RunService = true,
			TweenService = true,
			CoreGui = true,
			DraftsService = true,
			DraggerService = true,
			ScriptEditorService = true,
			SerializationService = true,
			StudioService = true,
			TeamCreateData = true,
			TeamCreateService = true,
			VersionControlService = true,
			Part = true,
		}

		local misplaced = { LuaSettings = true, NetworkSettings = true, TaskScheduler = true }
		local refused = { ReplicatedStorage = true, Lighting = true, HttpService = true, Teams = true }

		for _, method in ipairs({ "GetService", "FindService", "service", "getService" }) do
			local previous = methods[method]

			if previous then
				methods[method] = function(self, name, ...)
					if classOf(self) ~= "UserSettings" then
						return previous(self, name, ...)
					end

					local find = method == "FindService"

					if name == "UserGameSettings" then
						return self:FindFirstChild("GameSettings") or self:FindFirstChildOfClass("UserGameSettings")
					elseif name == "NotAService" then
						plain("'NotAService' is not a valid Service name")
					elseif find then
						return nil
					elseif misplaced[name] then
						plain("Invalid parent for Service. " .. name .. " cannot be parented to GlobalBasicSettings .")
					elseif refused[name] then
						plain("Not allowed to add that under settings")
					elseif name == "NetworkClient" then
						plain("The current thread cannot create 'NetworkClient' (lacking capability Plugin)")
					elseif name == "NetworkServer" then
						plain("The current thread cannot create 'NetworkServer' (lacking capability RobloxEngine)")
					elseif owned[name] then
						return nil
					end

					plain("'" .. tostring(name) .. "' is not a valid Service name")
				end
			end
		end

		local clone = methods.Clone

		function methods.Clone(self)
			local class = classOf(self)

			if class == "UserSettings" then
				plain("GlobalBasicSettings cannot be cloned")
			elseif class == "UserGameSettings" then
				plain("GameSettings cannot be cloned")
			end

			return clone(self)
		end
	end

	for _, name in ipairs({
		"GameSettings",
		"DebugSettings",
		"PhysicsSettings",
		"RenderSettings",
		"Studio",
		"ServiceProvider",
	}) do
		api.access[name] = api.access[name] or { start = false, got = false, index = "err" }
	end

	for _, name in ipairs({ "LuaSettings", "NetworkSettings", "TaskScheduler", "UserGameSettings" }) do
		api.access[name] = api.access[name]
			or {
				start = false,
				got = "!Invalid parent for Service. " .. name .. " cannot be parented to <game> .",
				index = "err",
			}
	end
	do
		local FAR, MARGIN, f32 = 2 ^ 23, 0.3, D.f32
		local grids = setmetatable({}, { __mode = "k" })
		local filed = setmetatable({}, { __mode = "k" })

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

		local function cellRange(lo, hi, level, lowEdge)
			local s = 8 * 2 ^ level
			local from, to = {}, {}

			for axis = 1, 3 do
				local l, h = lo[axis] / s, hi[axis] / s
				local first = math.floor(l)

				if lowEdge and first == l then
					first -= 1
				end

				local last = math.floor(h)
				first = math.max(math.clamp(first, -FAR - 1, FAR + 1), -FAR)
				last = math.min(math.clamp(last, -FAR - 1, FAR + 1), FAR - 1)
				from[axis], to[axis] = first, last

				if first > last then
					from[axis], to[axis] = 1, 0
				end
			end

			return from, to
		end

		local function bounds(part)
			local x, y, z, a, b, c, d, e, g, h, i, j = part.CFrame:GetComponents()
			local size = part.Size

			local ox, oy, oz =
				math.abs(size.X) * 0.5 + MARGIN, math.abs(size.Y) * 0.5 + MARGIN, math.abs(size.Z) * 0.5 + MARGIN

			local hx = f32(math.abs(a) * ox + math.abs(b) * oy + math.abs(c) * oz)
			local hy = f32(math.abs(d) * ox + math.abs(e) * oy + math.abs(g) * oz)
			local hz = f32(math.abs(h) * ox + math.abs(i) * oy + math.abs(j) * oz)
			local lo = { f32(x - hx), f32(y - hy), f32(z - hz) }
			local hi = { f32(x + hx), f32(y + hy), f32(z + hz) }

			return lo, hi
		end

		local function filing(unit)
			local lo, hi, anchored, off
			off = true

			for _, part in ipairs(unit.parts) do
				local from, to = bounds(part)

				if not lo then
					lo, hi = from, to
				else
					for axis = 1, 3 do
						lo[axis], hi[axis] = math.min(lo[axis], from[axis]), math.max(hi[axis], to[axis])
					end
				end

				anchored = anchored or raw(part, "Anchored")
				off = off and raw(part, "CanCollide") == false and raw(part, "CanTouch") == false
			end

			if not lo then
				return nil
			end

			for axis = 1, 3 do
				if lo[axis] - lo[axis] ~= 0 or hi[axis] - hi[axis] ~= 0 then
					return nil
				end
			end

			local volume = (hi[1] - lo[1] + 16) * (hi[2] - lo[2] + 16) * (hi[3] - lo[3] + 16)
			local level, bound = 0, 51200

			while level < 7 and volume > bound do
				level += 1
				bound *= 8
			end

			local from, to = cellRange(lo, hi, level, true)
			return { level = level, lo = from, hi = to, list = anchored and 2 or 1, off = off }
		end

		local function eachCell(of, f)
			for x = of.lo[1], of.hi[1] do
				for y = of.lo[2], of.hi[2] do
					for z = of.lo[3], of.hi[3] do
						f(x, y, z)
					end
				end
			end
		end

		local function node(grid, level, x, y, z)
			local key = x .. "," .. y .. "," .. z
			local found = grid.levels[level][key]

			if not found then
				found = { {}, {}, x = x, y = y, z = z }
				grid.levels[level][key] = found

				if level < 7 then
					node(grid, level + 1, math.floor(x / 2), math.floor(y / 2), math.floor(z / 2))
				end
			end

			return found
		end

		local function append(grid, of, x, y, z, part)
			table.insert(node(grid, of.level, x, y, z)[of.list], part)
		end

		local function take(grid, of, x, y, z, part)
			local list = node(grid, of.level, x, y, z)[of.list]
			local at = table.find(list, part)

			if at then
				list[at] = list[#list]
				list[#list] = nil
			end
		end

		local function file(grid, part, of)
			filed[part] = of or false

			if of then
				eachCell(of, function(x, y, z)
					append(grid, of, x, y, z, part)
				end)

				grid.counts[of.level] += 1
			else
				table.insert(grid.loose, part)
			end
		end

		local function unfile(grid, part)
			local of = filed[part]
			filed[part] = nil

			if of then
				eachCell(of, function(x, y, z)
					take(grid, of, x, y, z, part)
				end)

				grid.counts[of.level] -= 1
			elseif of == false then
				local at = table.find(grid.loose, part)

				if at then
					table.remove(grid.loose, at)
				end
			end
		end

		local function refile(grid, part)
			local old = filed[part]

			if old == nil then
				return
			end

			local new = filing(part)

			if not old or not new or old.level ~= new.level or old.list ~= new.list or old.off ~= new.off then
				unfile(grid, part)
				file(grid, part, new)

				return
			end

			local function holds(of, x, y, z)
				return x >= of.lo[1]
					and x <= of.hi[1]
					and y >= of.lo[2]
					and y <= of.hi[2]
					and z >= of.lo[3]
					and z <= of.hi[3]
			end

			eachCell(old, function(x, y, z)
				if not holds(new, x, y, z) then
					take(grid, old, x, y, z, part)
				end
			end)

			eachCell(new, function(x, y, z)
				if not holds(old, x, y, z) then
					append(grid, new, x, y, z, part)
				end
			end)

			filed[part] = new
		end

		local home = setmetatable({}, { __mode = "k" })
		local unitOf = setmetatable({}, { __mode = "k" })

		local function wanted(part)
			return nodes[part].info.isa.BasePart and nodes[part].ClassName ~= "Terrain" and worldOf(part) or nil
		end

		local function gridOf(world)
			local grid = grids[world]

			if not grid then
				grid = { levels = {}, counts = {}, waiting = {}, loose = {}, top = 5 }

				for level = 0, 7 do
					grid.levels[level], grid.counts[level] = {}, 0
				end

				grids[world] = grid
			end

			return grid
		end

		local function wait(grid, unit)
			table.insert(grid.waiting, unit)
			unit.at = #grid.waiting
		end

		local function takeOut(grid, unit)
			local at = unit.at

			if at and grid.waiting[at] == unit then
				local last = table.remove(grid.waiting)

				if last ~= unit then
					grid.waiting[at] = last
					last.at = at
				end

				unit.at = nil
			else
				unfile(grid, unit)
			end
		end

		local function requeue(grid, unit)
			if filed[unit] ~= nil then
				unfile(grid, unit)
				wait(grid, unit)
			end
		end

		local function arrive(grid, part)
			local unit = { parts = { part }, root = part }
			unitOf[part], home[part] = unit, grid
			wait(grid, unit)
		end

		local function bestOf(parts)
			local best = parts[1]

			for i = 2, #parts do
				if I.rootFirst(parts[i], best) then
					best = parts[i]
				end
			end

			return best
		end

		local function rootOf(unit)
			unit.root = unit.root or bestOf(unit.parts)
			return unit.root
		end

		local function holdsAnchor(unit)
			if unit.anchored == nil then
				unit.anchored = false

				for _, part in ipairs(unit.parts) do
					if raw(part, "Anchored") then
						unit.anchored = true
						break
					end
				end
			end

			return unit.anchored
		end

		local function join(a, b)
			local one, two, grid = unitOf[a], unitOf[b], home[a]

			if not one or not two or one == two or grid ~= home[b] or holdsAnchor(one) and holdsAnchor(two) then
				return
			end

			if I.rootFirst(rootOf(two), rootOf(one)) then
				one, two = two, one
			end

			takeOut(grid, two)
			one.anchored = holdsAnchor(one) or holdsAnchor(two)

			for _, part in ipairs(two.parts) do
				table.insert(one.parts, part)
				unitOf[part] = one
			end

			requeue(grid, one)
		end

		local function piecesOf(unit)
			local inside = {}

			for _, part in ipairs(unit.parts) do
				inside[part] = true
			end

			local seen, pieces = {}, {}

			for _, start in ipairs(unit.parts) do
				if not seen[start] then
					local piece = { start }
					seen[start] = true
					local i = 1

					while piece[i] do
						for _, other in ipairs(I.jointedTo(piece[i])) do
							if inside[other] and not seen[other] then
								seen[other] = true
								piece[#piece + 1] = other
							end
						end

						i += 1
					end

					pieces[#pieces + 1] = piece
				end
			end

			return pieces
		end

		local function pieceWith(pieces, part)
			for index, piece in ipairs(pieces) do
				if table.find(piece, part) then
					return index
				end
			end

			return nil
		end

		local function spread(grid, unit, pieces, kept, order)
			requeue(grid, unit)
			local done = { [kept] = true }

			local function give(index, into)
				into.parts, into.root, into.anchored = pieces[index], nil, nil

				for _, part in ipairs(into.parts) do
					unitOf[part] = into
				end
			end

			give(kept, unit)

			local function other(index)
				if index and not done[index] then
					done[index] = true
					local into = { parts = {} }
					wait(grid, into)
					give(index, into)
				end
			end

			for _, part in ipairs(order) do
				other(pieceWith(pieces, part))
			end

			for index in ipairs(pieces) do
				other(index)
			end
		end

		local function split(a, b)
			local unit = unitOf[a]

			if not unit or unitOf[b] ~= unit then
				return
			end

			local pieces = piecesOf(unit)

			if #pieces < 2 then
				return
			end

			spread(home[a], unit, pieces, pieceWith(pieces, rootOf(unit)) or pieceWith(pieces, a) or 1, {})
		end

		local function leave(part)
			local grid, unit = home[part], unitOf[part]
			home[part], unitOf[part] = nil, nil

			if not grid then
				return
			end

			local old = rootOf(unit)
			table.remove(unit.parts, table.find(unit.parts, part))
			unit.anchored = nil

			if #unit.parts == 0 then
				takeOut(grid, unit)
				return
			end

			local near = I.jointsByAge(part)
			local held = 0

			for _, other in ipairs(near) do
				if unitOf[other] == unit then
					held += 1
				end
			end

			if held <= 1 then
				if unit.root == part then
					unit.root = nil
				end

				requeue(grid, unit)
				return
			end

			local pieces = piecesOf(unit)
			local kept = old ~= part and pieceWith(pieces, old) or nil

			for _, other in ipairs(near) do
				kept = kept or pieceWith(pieces, other)
			end

			local newest = {}

			for i = #near, 1, -1 do
				table.insert(newest, near[i])
			end

			spread(grid, unit, pieces, kept or 1, newest)
		end

		function I.gridLink(a, b, on)
			if on then
				join(a, b)
			else
				split(a, b)
			end
		end

		function I.gridArrive(part)
			if not nodes[part].info.isa.BasePart then
				return
			end

			local world = wanted(part)
			local grid = world and gridOf(world)

			if home[part] ~= grid then
				leave(part)

				if grid then
					arrive(grid, part)
				end
			end
		end

		local function takeIn(grid)
			if grid.dirty then
				for unit in pairs(grid.dirty) do
					if #unit.parts > 0 and unitOf[unit.parts[1]] == unit then
						refile(grid, unit)
					end
				end

				grid.dirty = nil
			end

			if #grid.waiting > 0 then
				local waiting = grid.waiting
				grid.waiting = {}

				for _, unit in ipairs(waiting) do
					unit.at, unit.root = nil, nil
					file(grid, unit, filing(unit))
				end
			end
		end

		local function stored(part)
			local grid = home[part]
			local unit = grid and unitOf[part]

			if unit and filed[unit] ~= nil then
				if #unit.parts > 16 then
					grid.dirty = grid.dirty or {}
					grid.dirty[unit] = true
				else
					refile(grid, unit)
				end
			end
		end

		table.insert(I.onPartMoved, stored)
		local keys = { Size = true, Anchored = true, CanCollide = true, CanTouch = true, CFrame = true }
		local ranks = { Size = true, Massless = true, RootPriority = true, Name = true }

		table.insert(I.onChanged, function(instance, key)
			local unit = unitOf[instance]

			if not unit then
				return
			end

			if ranks[key] and #unit.parts > 1 then
				unit.root = nil
				requeue(home[instance], unit)
			elseif keys[key] then
				if key == "Anchored" then
					unit.root, unit.anchored = nil, nil
				end

				stored(instance)
			end
		end)

		local function listed(unit)
			local out = table.clone(unit.parts)

			if #out == 2 then
				if out[2] == rootOf(unit) then
					out[1], out[2] = out[2], out[1]
				end
			else
				table.sort(out, function(x, y)
					return nodes[x].serial < nodes[y].serial
				end)
			end

			return out
		end

		local function walk(world, lo, hi)
			local grid = gridOf(world)
			takeIn(grid)
			local top = 5

			for level = 7, 6, -1 do
				if grid.counts[level] > 0 then
					top = level
					break
				end
			end

			local side = math.max(hi[1] - lo[1], hi[2] - lo[2], hi[3] - lo[3])
			local lq = 0

			while lq < 30 and side > 8 * 2 ^ lq do
				lq += 1
			end

			local root = math.min(lq, top)
			local order, count = {}, 0

			local function visit(found)
				for list = 1, 2 do
					for _, unit in ipairs(found[list]) do
						for _, part in ipairs(listed(unit)) do
							if not order[part] then
								count += 1
								order[part] = count
							end
						end
					end
				end
			end

			local ranges = {}

			for level = 0, 7 do
				ranges[level] = { cellRange(lo, hi, level, true) }
			end

			local function within(found, level)
				local from, to = ranges[level][1], ranges[level][2]

				return found.x >= from[1]
					and found.x <= to[1]
					and found.y >= from[2]
					and found.y <= to[2]
					and found.z >= from[3]
					and found.z <= to[3]
			end

			local function raster(level)
				local list = {}

				for _, found in pairs(grid.levels[level]) do
					if within(found, level) then
						list[#list + 1] = found
					end
				end

				table.sort(list, function(a, b)
					if a.x ~= b.x then
						return a.x < b.x
					elseif a.y ~= b.y then
						return a.y < b.y
					end

					return a.z < b.z
				end)

				return list
			end

			local function descend(found, level)
				visit(found)

				if level == 0 then
					return
				end

				for m = 0, 7 do
					local x, y, z =
						2 * found.x + m % 2, 2 * found.y + math.floor(m / 2) % 2, 2 * found.z + math.floor(m / 4)

					local child = grid.levels[level - 1][x .. "," .. y .. "," .. z]

					if child and within(child, level - 1) then
						descend(child, level - 1)
					end
				end
			end

			for _, found in ipairs(raster(root)) do
				descend(found, root)
			end

			for level = lq + 1, top do
				for _, found in ipairs(raster(level)) do
					visit(found)
				end
			end

			for _, unit in ipairs(grid.loose) do
				for _, part in ipairs(listed(unit)) do
					if not order[part] then
						count += 1
						order[part] = count
					end
				end
			end

			return order
		end

		local function sorted(list, world, lo, hi)
			if #list > 1 then
				local order = walk(world, lo, hi)
				local at = {}

				for index, part in ipairs(list) do
					at[part] = index
				end

				table.sort(list, function(a, b)
					local x, y = order[a] or math.huge, order[b] or math.huge

					if x ~= y then
						return x < y
					end

					return at[a] < at[b]
				end)
			elseif not grids[world] or #grids[world].waiting > 0 then
				takeIn(gridOf(world))
			end

			return list
		end

		local function around(cf, size)
			local x, y, z, a, b, c, d, e, g, h, i, j = cf:GetComponents()
			local sx, sy, sz = math.abs(size.X) / 2, math.abs(size.Y) / 2, math.abs(size.Z) / 2
			local hx = math.abs(a) * sx + math.abs(b) * sy + math.abs(c) * sz
			local hy = math.abs(d) * sx + math.abs(e) * sy + math.abs(g) * sz
			local hz = math.abs(h) * sx + math.abs(i) * sy + math.abs(j) * sz

			return { x - hx, y - hy, z - hz }, { x + hx, y + hy, z + hz }
		end

		for name, box in pairs({
			GetPartBoundsInBox = function(cf, size)
				return around(cf, size)
			end,
			GetPartBoundsInRadius = function(center, radius)
				radius = type(radius) == "boolean" and (radius and 1 or 0) or tonumber(radius)

				return { center.X - radius, center.Y - radius, center.Z - radius }, {
					center.X + radius,
					center.Y + radius,
					center.Z + radius,
				}
			end,
			GetPartsInPart = function(part)
				return around(part.CFrame, part.Size)
			end,
		}) do
			local previous = methods[name]

			methods[name] = function(self, ...)
				local out = previous(self, ...)
				local lo, hi = box(...)

				for axis = 1, 3 do
					if lo[axis] - lo[axis] ~= 0 or hi[axis] - hi[axis] ~= 0 then
						return out
					end

					lo[axis], hi[axis] = math.clamp(lo[axis], -1e7, 1e7), math.clamp(hi[axis], -1e7, 1e7)
				end

				return sorted(out, self, lo, hi)
			end
		end
	end
end