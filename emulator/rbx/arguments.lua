return function(D, I, api, R)
	local datatypes = {
		Vector3 = "Vector3",
		Vector2 = "Vector2",
		CoordinateFrame = "CFrame",
		Color3 = "Color3",
		UDim2 = "UDim2",
		Ray = "Ray",
		Rect2D = "Rect",
		Region3 = "Region3",
		Region3Int16 = "Region3int16",
		Vector3Int16 = "Vector3int16",
		NumberRange = "NumberRange",
		TweenInfo = "TweenInfo",
		RaycastParams = "RaycastParams",
		OverlapParams = "OverlapParams",
		Path2DControlPoint = "Path2DControlPoint",
		Font = "Font",
		CatalogSearchParams = "CatalogSearchParams",
		FloatCurveKey = "FloatCurveKey",
		RotationCurveKey = "RotationCurveKey",
		ValueCurveKey = "ValueCurveKey",
	}

	local textual = { Vector3 = 3, Vector3Int16 = 3, Color3 = 3, NumberRange = 1, TweenInfo = 1 }

	local function plain(message)
		error(message, 0)
	end

	local function castName(v)
		local t = typeof(v)

		if t == "number" then
			return "double"
		elseif t == "boolean" then
			return "bool"
		elseif t == "table" then
			return (#v > 0 or next(v) == nil) and "Array" or "Dictionary"
		elseif t == "function" then
			return "Function"
		elseif t == "CFrame" then
			return "CoordinateFrame"
		elseif t == "Rect" then
			return "Rect2D"
		elseif t == "InstanceHandle" then
			return "InstanceRef"
		elseif t == "EnumItem" then
			return v.EnumType and tostring(v.EnumType) or t
		elseif t == "Enum" or t == "Enums" or t == "thread" or t == "userdata" then
			return "null"
		elseif t == "RBXScriptSignal" then
			return "EventInstance"
		end

		return t
	end

	local function numeric(v, whole)
		local t = type(v)

		if t == "number" or t == "boolean" then
			return true
		end

		if t ~= "string" then
			return false
		end

		if whole then
			return tonumber(v) ~= nil
		end

		local word = v:match("^%s*[+-]?(%a%a%a)")

		if word and (word:lower() == "inf" or word:lower() == "nan") then
			return true
		end

		return tonumber(v) ~= nil or v:match("^%s*[+-]?%.?%d") ~= nil
	end

	local arguments = {}

	local function leading(piece, whole)
		piece = piece:match("^%s*(.-)%s*$")
		local hex = piece:match("^[+-]?0[xX]%x+")

		if hex then
			return tonumber(hex)
		end

		if whole then
			return tonumber(piece:match("^[+-]?%d+")) or 0
		end

		if piece:lower():match("^nan") then
			return 0 / 0
		end

		return tonumber(
			piece:match("^[+-]?%d*%.?%d+[eE][+-]?%d+") or piece:match("^[+-]?%d+%.?%d*") or piece:match("^[+-]?%.%d+")
		) or 0
	end

	function arguments.udim2Text(text)
		local values = {}

		if text:sub(1, 1) == "{" and text:sub(2, 2) ~= "{" then
			local groups = 0

			for inside in text:gmatch("{([^{}]*)}") do
				local pieces = inside:split(";")
				pieces = table.concat(pieces, ","):split(",")

				if #pieces < 2 then
					return nil
				end

				groups += 1

				if groups <= 2 then
					table.insert(values, pieces[1])
					table.insert(values, pieces[2])
				end
			end

			if groups < 2 then
				return nil
			end
		else
			if text:sub(1, 1) == "}" then
				return nil
			end

			values = table.concat(text:split(";"), ","):split(",")

			if #values < 4 then
				return nil
			end
		end

		local out = {}

		for i = 1, 4 do
			local piece = values[i]:gsub("%z", ""):gsub("^%s*{", "")
			out[i] = leading(piece, i % 2 == 0)
		end

		return D.UDim2.new(out[1], out[2], out[3], out[4])
	end

	local function accepts(kind, v, yields)
		local enum = kind:match("^Enum:(.+)$")

		if enum then
			local items = D.Enum[enum]
			local found

			if typeof(v) == "EnumItem" then
				found = v.EnumType == items
			elseif type(v) == "number" then
				found = items:FromValue(v >= 0 and math.floor(v) or math.ceil(v)) ~= nil
			elseif type(v) == "string" then
				found = enum == "Status" or items:FromName(v) ~= nil
			end

			return found, enum
		end

		if kind == "int" and yields and type(v) == "string" then
			return v:match("^%s*%-?%d+%s*$") ~= nil and math.abs(tonumber(v)) < 2 ^ 31, kind
		end

		if kind == "int" or kind == "float" or kind == "double" then
			return numeric(v, kind == "int"), kind
		elseif kind == "int64" or kind == "User" then
			if kind == "User" and typeof(v) == "User" then
				return true, kind
			end

			if type(v) == "string" then
				return v:match("^%s*%-?%d+%s*$") ~= nil, kind
			end

			return type(v) == "number" or type(v) == "boolean", kind
		elseif kind == "bool" then
			return type(v) == "boolean"
				or type(v) == "number"
				or (type(v) == "string" and (v:lower() == "true" or v:lower() == "false")),
				"bool"
		elseif kind == "Instance" or kind == "Object" then
			local t = typeof(v)
			return I.nodes[v] ~= nil or t == "Enum" or t == "Enums" or t == "thread" or t == "userdata", "Object"
		elseif kind == "ValueArray" or kind == "Instances" then
			return type(v) == "table" and (#v > 0 or next(v) == nil), kind == "Instances" and "Objects" or "Array"
		elseif kind == "ValueTable" then
			return type(v) == "table" and rawlen(v) == 0, "Dictionary"
		elseif kind == "WeakFunctionRef" then
			local t = typeof(v)
			return t == "function" or t == "Enum" or t == "Enums" or t == "thread" or t == "userdata", "Function"
		elseif kind == "ContentId" then
			return type(v) == "string", "ContentId"
		elseif kind == "Content" then
			return type(v) == "string" or typeof(v) == "Content", "Content"
		elseif kind == "Buffer" then
			return type(v) == "buffer", "Buffer"
		end

		local wanted = datatypes[kind]

		if wanted then
			if type(v) == "string" and kind == "UDim2" then
				return arguments.udim2Text(v) ~= nil, kind
			end

			if type(v) == "string" and textual[kind] then
				local parts = #v:split(",") + #v:split(";") - 1
				local hex = kind == "Color3" and (#v == 7 and v:sub(1, 1) == "#" or #v == 8 and v:sub(1, 2) == "0x")

				return v ~= "" and (hex or parts >= textual[kind]), kind:match("Int16$") and datatypes[kind] or kind
			end

			return typeof(v) == wanted, kind:match("Int16$") and wanted or kind
		end

		return true, kind
	end

	local function asText(v)
		local t = typeof(v)

		if t == "string" then
			return v
		elseif t == "number" then
			if v ~= v then
				return "NAN"
			elseif math.abs(v) == math.huge then
				return v > 0 and "INF" or "-INF"
			end

			return host.digits(v)
		elseif t == "Vector3" or t == "vector" then
			local function part(n)
				if n ~= n then
					return "NAN"
				elseif math.abs(n) == math.huge then
					return n > 0 and "INF" or "-INF"
				end

				return string.format("%.9g", n)
			end

			return part(v.X) .. ", " .. part(v.Y) .. ", " .. part(v.Z)
		elseif t == "table" then
			return "{}"
		elseif t == "function" then
			return "function"
		elseif t == "buffer" then
			return "buffer { Size = " .. buffer.len(v) .. " }"
		elseif t == "Instance" then
			return "Instance"
		elseif t == "thread" or t == "Enum" or t == "Enums" or t == "userdata" then
			return "nil"
		elseif t == "RBXScriptSignal" then
			return "EventInstance"
		elseif t == "EnumItem" then
			return v.Name
		end

		return tostring(v)
	end

	arguments.asText = asText
	arguments.castName = castName

	function arguments.strings(spec, n, args)
		if spec.raw then
			return args
		end

		for index = #spec.params, 1, -1 do
			local param = spec.params[index]
			local value = args[index]

			if value == nil then
				continue
			end

			local kind = param.kind:match("^~?(.*)$")
			local given = type(value)

			if param.kind == "string" or param.kind == "~string" then
				if given ~= "string" then
					args[index] = asText(value)
				end
			elseif kind == "float" or kind == "double" then
				if given == "boolean" then
					args[index] = value and 1 or 0
				elseif given == "string" and numeric(value, false) then
					args[index] = tonumber(value) or leading(value, false)
				end
			elseif kind == "int" or kind == "int64" then
				local number = given == "boolean" and (value and 1 or 0) or given == "string" and tonumber(value)

				if number then
					args[index] = number
				end
			else
				local enum = kind:match("^Enum:(.+)$")
				local items = enum and D.Enum[enum]

				if items and (given == "number" or given == "string") then
					local found

					if given == "number" then
						found = items:FromValue(value >= 0 and math.floor(value) or math.ceil(value))
					else
						found = items:FromName(value)
					end

					args[index] = found or value
				end
			end
		end

		return args
	end

	local function copyable(value, seen, room, cost)
		room, cost = room or 298, cost or 0

		if seen[value] then
			plain("tables cannot be cyclic")
		end

		seen[value] = true

		if next(value) ~= nil then
			local count = #value
			cost += count > 0 and 1 or 2

			if cost > room then
				plain("Max lua stack size reached")
			end

			if count > 0 then
				for i = 1, count do
					if type(value[i]) == "table" then
						copyable(value[i], seen, room, cost)
					end
				end
			else
				for k, v in pairs(value) do
					if type(k) == "boolean" or type(k) == "thread" then
						plain("Invalid table key type used")
					elseif type(k) == "table" and arguments.naming then
						tostring(k)
					end

					if type(v) == "table" then
						copyable(v, seen, room, cost)
					end
				end
			end
		end

		seen[value] = nil
	end

	arguments.copyable = copyable

	function arguments.check(spec, n, ...)
		if spec.raw then
			return
		end

		local params = spec.params
		local room = 299 - n
		local tuple = #params > 0 and params[#params].kind == "Tuple"

		if tuple then
			for index = #params, n do
				local value = (select(index, ...))

				if type(value) == "table" then
					copyable(value, {}, room)
				end
			end
		end

		for index = #params, 1, -1 do
			local param = params[index]
			local value = (select(index, ...))
			local kind = param.kind

			if
				kind == "~string"
				and (spec.owner == "CollectionService" or spec.owner == "LogService" or spec.owner == "ReflectionService")
				and value ~= nil
				and type(value) ~= "string"
				and type(value) ~= "number"
			then
				R.engineWarn("argument #" .. index .. " expects a string, but " .. typeof(value) .. " was passed")
			end

			if kind:sub(1, 1) == "~" then
				continue
			end

			if
				kind == "string"
				and value ~= nil
				and type(value) ~= "string"
				and type(value) ~= "number"
				and not spec.yields
			then
				R.engineWarn("argument #" .. index .. " expects a string, but " .. typeof(value) .. " was passed")
			end

			if type(value) == "table" and (kind ~= "Instances" or spec.yields) and not (tuple and index == #params) then
				arguments.naming = arguments.standIn or kind == "Instance" or kind == "Object"
				copyable(value, {}, room)
			end

			if value == nil then
				local object = (kind == "Instance" or kind == "Object") and index <= n

				if
					spec.classes and spec.classes[index]
					or not (param.optional or object or kind == "Variant" and index <= n or kind == "Tuple")
				then
					if kind == "Buffer" or index > n or kind ~= "Instances" or spec.yields then
						plain("Argument " .. index .. " missing or nil")
					end

					plain("Expected table argument, got nil")
				end
			elseif kind == "Instances" then
				if spec.yields then
					if not accepts(kind, value) then
						plain("Unable to cast value to Objects")
					end
				elseif type(value) ~= "table" then
					plain("Expected table argument, got " .. type(value))
				end

				for i = 1, #value do
					local item = value[i]

					if type(item) == "table" then
						copyable(item, {})
					end

					if item ~= nil and typeof(item) ~= "Instance" then
						plain("Unable to cast value to Object")
					end
				end
			elseif kind ~= "string" and kind ~= "Variant" and kind ~= "Tuple" then
				local ok, name = accepts(kind, value, spec.yields)

				if not ok then
					if name == "Object" then
						plain("Unable to cast value to Object")
					end

					if name == "Buffer" then
						plain("Argument " .. index .. " missing or nil")
					end

					plain("Unable to cast " .. castName(value) .. " to " .. name)
				end

				local class = spec.classes and spec.classes[index]

				if
					class
					and (typeof(value) ~= "Instance" or not (class == "Instance" or I.nodes[value].info.isa[class]))
				then
					plain("Argument " .. index .. " is invalid: expected '" .. class .. "' instance type")
				end
			end
		end
	end

	for name, wanted in pairs({
		PromptCreateAvatarAssetAsync = { [3] = "Instance" },
		PrepareAvatarForPreviewAsync = { [1] = "Model" },
	}) do
		local spec = api.signatures.AvatarCreationService and api.signatures.AvatarCreationService[name]

		if spec then
			spec.classes = wanted
		end
	end

	local empty = {
		ValueArray = function()
			return {}
		end,
		Instances = function()
			return {}
		end,
		ValueTable = function()
			return {}
		end,
		ValueMap = function()
			return {}
		end,
		bool = function()
			return false
		end,
		int = function()
			return 0
		end,
		int64 = function()
			return 0
		end,
		float = function()
			return 0
		end,
		double = function()
			return 0
		end,
		string = function()
			return ""
		end,
		Vector3 = function()
			return D.Vector3.zero
		end,
		Vector2 = function()
			return D.Vector2.zero
		end,
		CoordinateFrame = function()
			return D.CFrame.identity
		end,
		Color3 = function()
			return D.Color3.new()
		end,
		UDim2 = function()
			return D.UDim2.new()
		end,
		Content = function()
			return D.Content.none
		end,
		ContentId = function()
			return ""
		end,
		double = function()
			return 0
		end,
	}

	local answers = {
		GetAccessoryType = function()
			return D.enum("AccessoryType", "Unknown")
		end,
		GetPredictionStatus = function()
			return D.enum("PredictionStatus", "None")
		end,
		GetTouchpadMode = function()
			return D.enum("VRTouchpadMode", "Touch")
		end,
		CopyRegion = function()
			return (I.create("TerrainRegion", "TerrainRegion"))
		end,
	}

	function arguments.fallback(returns, method)
		if answers[method] then
			return answers[method]()
		end

		if returns == "Connection" and I.newConnection then
			return I.newConnection()
		end

		local make = empty[returns]

		if make then
			return make()
		end

		return nil
	end

	return arguments
end