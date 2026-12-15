return function(D, api)
	local LOCKED = "The metatable is locked"
	local data = D.data
	local enums, order = {}, {}

	for name, items in pairs(api.enums) do
		order[#order + 1] = name
	end

	table.sort(order)

	local legacyNames = {
		AccessoryType = { ["TeeShirt"] = "TShirt" },
		AssetType = { ["TeeShirt"] = "TShirt", ["TeeShirtAccessory"] = "TShirtAccessory" },
		AvatarAssetType = { ["TeeShirtAccessory"] = "TShirtAccessory" },
		Axis = { ["Left"] = "X", ["Right"] = "X", ["Bottom"] = "Y", ["Top"] = "Y", ["Back"] = "Z", ["Front"] = "Z" },
		BinType = { ["Laser"] = "Script", ["Rocket"] = "Script", ["Slingshot"] = "Script" },
		CatalogSortType = { ["RecentlyUpdated"] = "RecentlyCreated" },
		ConnectionError = { ["DisconnectNoResponse"] = "DisconnectRaknetErrors" },
		ContextActionPriority = { ["Default"] = "Medium" },
		ControlMode = { ["Mouse Lock Switch"] = "MouseLockSwitch" },
		DeveloperMemoryTag = { ["PhysicsParts"] = "BaseParts" },
		ExplosionType = { ["CratersAndDebris"] = "Craters" },
		ExternalEditorMode = { ["CustomEditor"] = "UserSelectedEditor" },
		FluidForces = { ["Enabled"] = "Experimental" },
		Font = {
			["Montserrat"] = "Gotham",
			["GothamSemibold"] = "GothamMedium",
			["MontserratMedium"] = "GothamMedium",
			["MontserratBold"] = "GothamBold",
			["MontserratBlack"] = "GothamBlack",
		},
		FormFactor = { ["Block"] = "Brick" },
		InputType = {
			["Action1"] = "NoInput",
			["Action2"] = "NoInput",
			["Action3"] = "NoInput",
			["Action4"] = "NoInput",
			["Action5"] = "NoInput",
			["LeftTread"] = "NoInput",
			["RightTread"] = "NoInput",
			["Steer"] = "NoInput",
			["Throtle"] = "NoInput",
			["Throttle"] = "NoInput",
			["UpDown"] = "NoInput",
		},
		KeyCode = { ["Unknown"] = "None", ["Touch"] = "TouchPosition" },
		Material = { ["Corroded Metal"] = "CorrodedMetal", ["Aluminum"] = "Foil" },
		ModelLevelOfDetail = { ["Deactivated"] = "Disabled" },
		QualityLevel = {
			["Level  1"] = "Level01",
			["Level  2"] = "Level02",
			["Level  3"] = "Level03",
			["Level  4"] = "Level04",
			["Level  5"] = "Level05",
			["Level  6"] = "Level06",
			["Level  7"] = "Level07",
			["Level  8"] = "Level08",
			["Level  9"] = "Level09",
			["Level 10"] = "Level10",
			["Level 11"] = "Level11",
			["Level 12"] = "Level12",
			["Level 13"] = "Level13",
			["Level 14"] = "Level14",
			["Level 15"] = "Level15",
			["Level 16"] = "Level16",
			["Level 17"] = "Level17",
			["Level 18"] = "Level18",
			["Level 19"] = "Level19",
			["Level 20"] = "Level20",
			["Level 21"] = "Level21",
		},
		RaycastFilterType = { ["Blacklist"] = "Exclude", ["Whitelist"] = "Include" },
		Style = {
			["Alternating Supports"] = "AlternatingSupports",
			["Bridge Style Supports"] = "BridgeStyleSupports",
			["No Supports"] = "NoSupports",
		},
		SurfaceType = { ["Spawn"] = "Smooth", ["Unjoinable"] = "Smooth", ["Bumps"] = "Glue" },
		ThreadPoolConfig = { ["PartialThread"] = "Auto" },
	}

	local itemMeta = { __type = "EnumItem", __metatable = LOCKED }

	itemMeta.__index = function(self, key)
		local d = data[self]

		if key == "Name" then
			return d.Name
		elseif key == "Value" then
			return d.Value
		elseif key == "EnumType" then
			return d.EnumType
		elseif key == "IsA" then
			return D.freshMethod(d.isA)
		end

		error(tostring(key) .. ' is not a valid member of "' .. tostring(self) .. '"', 0)
	end

	itemMeta.__newindex = function(_, key)
		error(tostring(key) .. " is not a valid member of EnumItem", 0)
	end

	itemMeta.__tostring = function(self)
		local d = data[self]
		return "Enum." .. d.enum .. "." .. d.Name
	end

	local isA = D.c(function(...)
		local count = select("#", ...)
		local self, name = ...
		local item = self ~= nil and data[self]

		if not item or not item.enum then
			if count == 0 then
				error("missing argument #1 to 'IsA' (EnumItem expected)", 0)
			end

			error("invalid argument #1 to 'IsA' (EnumItem expected, got " .. typeof(self) .. ")", 0)
		end

		if count < 2 then
			error("missing argument #2 to 'IsA' (string expected)", 0)
		end

		if type(name) ~= "string" and type(name) ~= "number" then
			error("invalid argument #2 to 'IsA' (string expected, got " .. typeof(name) .. ")", 0)
		end

		return item.enum == tostring(name)
	end, "IsA")

	local enumMeta = { __type = "Enum", __metatable = LOCKED }

	local function build(name)
		local record = { name = name, list = {}, byName = {}, byValue = {} }
		local self = host.userdata(enumMeta)
		data[self] = record

		for pair in api.enums[name]:gmatch("[^,]+") do
			local itemName, value = pair:match("^(.-)=(%-?%d+)$")

			if itemName then
				local item = host.userdata(itemMeta)
				data[item] = { Name = itemName, Value = tonumber(value), EnumType = self, enum = name, isA = isA }
				record.list[#record.list + 1] = item
				record.byName[itemName] = item
				record.byValue[tonumber(value)] = record.byValue[tonumber(value)] or item
			end
		end

		record.legacy = {}

		for old, current in pairs(legacyNames[name] or {}) do
			record.legacy[old] = record.byName[current]
		end

		return self
	end

	local function get(name)
		if enums[name] == nil and api.enums[name] then
			enums[name] = build(name)
		end

		return enums[name]
	end

	local enumMethods = {
		GetEnumItems = D.c(function(self)
			return table.clone(data[self].list)
		end, "GetEnumItems"),
		FromName = D.c(function(self, name)
			local record = data[self]

			if name == "Unknown" and record.byName.None then
				return record.byName.None
			end

			return record.byName[name]
		end, "FromName"),
		FromValue = D.c(function(self, value)
			return data[self].byValue[value]
		end, "FromValue"),
	}

	D.methodTables.Enum = enumMethods

	enumMeta.__index = function(self, key)
		local record = data[self]
		local item = record.byName[key] or record.legacy[key]

		if item then
			return item
		end

		if enumMethods[key] then
			return D.freshMethod(enumMethods[key])
		end

		error(tostring(key) .. ' is not a valid member of "Enum.' .. record.name .. '"', 0)
	end

	enumMeta.__newindex = function(_, key)
		error(tostring(key) .. " is not a valid member of Enum", 0)
	end

	enumMeta.__tostring = function(self)
		return data[self].name
	end

	D.seal(itemMeta)
	D.seal(enumMeta)
	local root

	local getEnums = D.c(function(...)
		local self = ...

		if self ~= root then
			if select("#", ...) == 0 then
				error("missing argument #1 to 'GetEnums' (Enums expected)", 0)
			end

			error("invalid argument #1 to 'GetEnums' (Enums expected, got " .. typeof(self) .. ")", 0)
		end

		local out = {}

		for i, name in ipairs(order) do
			out[i] = get(name)
		end

		return out
	end, "GetEnums")

	local rootMeta = { __type = "Enums", __metatable = LOCKED }

	rootMeta.__index = function(_, key)
		local enum = get(key)

		if enum then
			return enum
		end

		if key == "GetEnums" then
			return getEnums
		end

		error(tostring(key) .. ' is not a valid member of "Enum"', 0)
	end

	rootMeta.__tostring = function()
		return "Enums"
	end

	rootMeta.__newindex = function(_, key)
		error(tostring(key) .. " is not a valid member of Enums", 0)
	end

	D.seal(rootMeta)
	root = host.userdata(rootMeta)

	D.Enum = root

	D.enum = function(name, item)
		local enum = get(name)
		return enum and data[enum].byName[item]
	end
end