return function(D, I, api, R, db)
	local methods = I.methods

	local function plainError(message)
		error(message, 0)
	end

	local castName = I.arguments.castName

	local ALIAS = { AssetRequire = "LoadUnownedAsset", Avatar = "AvatarAppearance" }

	local function capsOfText(text)
		local out = {}

		for name in string.gmatch(text or "", "[^|]+") do
			name = string.match(name, "^%s*(.-)%s*$")

			if name ~= "" then
				out[ALIAS[name] or name] = true
			end
		end

		return out
	end

	local function holds(held, need)
		for name in need do
			if not held[name] and name ~= "Unassigned" then
				return false
			end
		end

		return true
	end

	local byName, ordered, subclasses = {}, {}, {}

	for _, cls in db.classes do
		byName[cls.name] = cls
		cls.listSet = capsOfText(cls.list)
		cls.memberSet = capsOfText(cls.members or cls.list)

		for _, m in cls.props do
			m.visibleSet = capsOfText(m.visible)
		end

		table.insert(ordered, cls)

		if cls.super then
			subclasses[cls.super] = subclasses[cls.super] or {}
			table.insert(subclasses[cls.super], cls.name)
		end
	end

	table.sort(ordered, function(a, b)
		return a.name < b.name
	end)

	for _, list in subclasses do
		table.sort(list)
	end

	local current = D.capabilitySet(D.SecurityCapabilities.fromCurrent())

	local function dictionaryOf(filter)
		if filter == nil then
			return nil
		end

		if type(filter) ~= "table" then
			plainError("Unable to cast " .. castName(filter) .. " to Dictionary")
		end

		if #filter > 0 then
			plainError("Unable to cast Array to Dictionary")
		end

		return filter
	end

	local function securityOf(filter, kind)
		if filter == nil then
			return current
		end

		local value = rawget(filter, "Security")

		if value == nil then
			return current
		end

		if typeof(value) ~= "SecurityCapabilities" then
			plainError(kind .. "'s Security field is expected to be type SecurityCapabilities")
		end

		return D.capabilitySet(value)
	end

	local function flagOf(filter, kind, key)
		if filter == nil then
			return false
		end

		local value = rawget(filter, key)

		if value == nil then
			return false
		end

		if type(value) ~= "boolean" then
			plainError(kind .. "'s " .. key .. " field is expected to be type bool")
		end

		return value
	end

	local function nameOf(name)
		if name == nil then
			plainError("Argument 2 missing or nil")
		end

		if type(name) == "string" then
			return name
		end

		if type(name) ~= "number" then
			R.engineWarn("argument #1 expects a string, but " .. typeof(name) .. " was passed")
		end

		return I.arguments.asText(name)
	end

	local function permitTable(permits, security)
		local out = {}

		for key, text in permits or {} do
			local need = capsOfText(text)

			if holds(security, need) then
				local names = {}

				for name in need do
					table.insert(names, name)
				end

				out[key] = D.capabilitiesOf(names)
			end
		end

		return table.freeze(out)
	end

	local function displayTable(display)
		local out = {}

		for key, text in display or {} do
			out[key] = text
		end

		return table.freeze(out)
	end

	local function typeTable(t)
		local out = {}

		if t.engine then
			out.EngineType = t.engine
		end

		if t.script then
			out.ScriptType = t.script
		end

		if t.enum then
			out.EnumType = t.enum
		end

		if t.instance then
			out.InstanceType = t.instance
		end

		return table.freeze(out)
	end

	local function opaque(kind, text)
		return host.userdata({
			__type = kind,
			__tostring = function()
				return text or ""
			end,
		})
	end

	local function defaultValue(def)
		if type(def) ~= "table" then
			return def
		end

		local kind = rawget(def, "$t")

		if kind == "table" then
			local out = {}
			local items = rawget(def, "v")

			if type(items) == "table" then
				for key, item in items do
					out[tonumber(key) or key] = defaultValue(item)
				end
			end

			return table.freeze(out)
		elseif kind == "RaycastParams" or kind == "OverlapParams" then
			return D[kind].new()
		elseif kind == "EnumItem" then
			return D.enum(rawget(def, "e"), rawget(def, "n"))
		elseif kind == "Vector3" then
			local v = rawget(def, "v")
			return D.v3(v[1], v[2], v[3])
		elseif kind == "Vector2" then
			local v = rawget(def, "v")
			return D.vec2(v[1], v[2])
		elseif kind == "CFrame" then
			local v = rawget(def, "v")
			return D.cframe(D.v3(v[1], v[2], v[3]), { table.unpack(v, 4, 12) })
		elseif kind == "User" then
			local ok, user = pcall(D.User.fromString, rawget(def, "s"))

			if ok then
				return user
			end
		end

		return opaque(kind, rawget(def, "s"))
	end

	local function paramList(params)
		local out = {}

		for _, p in params or {} do
			local entry = { Name = p.name, Type = typeTable(p.ty) }

			if p.def ~= nil then
				entry.DefaultValue = defaultValue(p.def)
			end

			table.insert(out, table.freeze(entry))
		end

		return table.freeze(out)
	end

	local function contentItem(name)
		local ok, item = pcall(D.enum, "AssetType", name)

		if ok then
			return item
		end

		return nil
	end

	local function memberEntry(kind, m, owner, security, display)
		local entry = { Name = m.name, Owner = owner.name }

		if kind == "property" then
			entry.Serialized = m.ser
			entry.Type = typeTable(m.ty)

			if m.content then
				local item = contentItem(m.content)

				if item then
					entry.ContentType = item
				end
			end
		else
			entry.Parameters = paramList(m.params)

			if kind == "method" then
				entry.ReturnType = typeTable(m.ret)
			end
		end

		if display then
			entry.Display = displayTable(m.display)
		end

		entry.Permits = permitTable(m.permits, security)
		return table.freeze(entry)
	end

	local function chainOf(cls)
		local out = {}

		while cls do
			table.insert(out, cls)
			cls = cls.super and byName[cls.super]
		end

		return out
	end

	local function inherits(cls, name)
		for _, owner in chainOf(cls) do
			if owner.name == name then
				return true
			end
		end

		return false
	end

	local function membersList(cls, field, kind, security, own, display)
		local out, seen = {}, {}
		local at = cls

		while at do
			if not (own and at ~= cls) then
				for _, m in at[field] do
					if kind == "property" and not holds(security, m.visibleSet) then
						continue
					end

					if not seen[m.name] then
						seen[m.name] = true
						table.insert(out, memberEntry(kind, m, at, security, display))
					end
				end
			end

			at = at.super and byName[at.super] or nil
		end

		return table.freeze(out)
	end

	local function classEntry(cls, security, display)
		local out = { Name = cls.name }

		if cls.super then
			out.Superclass = cls.super
		end

		if cls.serialized then
			out.Serialized = true
		end

		local subs = subclasses[cls.name]

		if subs then
			out.Subclasses = table.freeze(table.clone(subs))
		end

		if display then
			out.Display = displayTable(cls.display)
		end

		out.Permits = permitTable(cls.permits, security)
		return table.freeze(out)
	end

	local function classListed(cls, security)
		return cls.listed ~= false and not cls.subclass and holds(security, cls.listSet)
	end

	local function classFilter(filter)
		local security = securityOf(filter, "ReflectionClassFilter")
		local isA = filter and rawget(filter, "IsA") or nil

		if isA ~= nil and type(isA) ~= "string" then
			plainError("ReflectionClassFilter's IsA field is expected to be type string")
		end

		return security, isA, not flagOf(filter, "ReflectionClassFilter", "ExcludeDisplay")
	end

	methods.GetClasses = function(self, filter)
		local security, isA, display = classFilter(dictionaryOf(filter))
		local out = {}

		for _, cls in ordered do
			if classListed(cls, security) and (isA == nil or inherits(cls, isA)) then
				table.insert(out, classEntry(cls, security, display))
			end
		end

		return table.freeze(out)
	end

	methods.GetClass = function(self, name, filter)
		name = nameOf(name)
		filter = dictionaryOf(filter)
		local cls = byName[name]

		if not cls then
			return nil
		end

		local security, isA, display = classFilter(filter)

		if not classListed(cls, security) or (isA ~= nil and not inherits(cls, isA)) then
			return nil
		end

		return classEntry(cls, security, display)
	end

	local function memberQuery(name, filter, field, kind)
		name = nameOf(name)
		filter = dictionaryOf(filter)
		local cls = byName[name]

		if not cls then
			return nil
		end

		local security = securityOf(filter, "ReflectionMemberFilter")
		local own = flagOf(filter, "ReflectionMemberFilter", "ExcludeInherited")
		local display = not flagOf(filter, "ReflectionMemberFilter", "ExcludeDisplay")

		if cls.subclass or not holds(security, cls.memberSet) then
			return nil
		end

		return membersList(cls, field, kind, security, own, display)
	end

	methods.GetPropertiesOfClass = function(self, name, filter)
		return memberQuery(name, filter, "props", "property")
	end

	methods.GetMethodsOfClass = function(self, name, filter)
		return memberQuery(name, filter, "methods", "method")
	end

	methods.GetEventsOfClass = function(self, name, filter)
		return memberQuery(name, filter, "events", "event")
	end
end