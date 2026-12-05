return function(D, I, api, R)
	local nodes, methods, derive, store = I.nodes, I.methods, I.derive, I.store
	local EMPTY = "Cannot create entry with empty source text and no key."
	local CONFLICT = "The modified entry would conflict with an existing entry."

	local SPECS = {
		int = true,
		fixed = true,
		num = true,
		hex = true,
		HEX = true,
		datetime = true,
		shortdatetime = true,
		shortdate = true,
		shorttime = true,
		iso8601 = true,
		translate = true,
	}

	local function plain(message)
		error(message, 0)
	end

	local function normal(locale)
		return (tostring(locale):lower():gsub("_", "-"))
	end

	local function parse(text)
		local parts, kind = {}, nil

		if text == "{}" then
			return parts
		end

		local i, n = 1, #text

		while i <= n do
			local ch = text:sub(i, i)

			if ch == "{" and text:sub(i + 1, i + 1) ~= "{" then
				local close = text:find("}", i + 1, true)

				if not close then
					if i == n then
						return nil, "Incomplete parameter or unescaped '{' at end of string.", false
					end

					return nil, "Incomplete parameter token at end of string.", true
				end

				local body = text:sub(i + 1, close - 1)

				if body == "" then
					return nil, "Empty parameter token at [" .. i .. "]", true
				end

				local colon = body:find(":", 1, true)
				local name = colon and body:sub(1, colon - 1) or body
				local spec = colon and body:sub(colon + 1)

				if name == "" then
					return nil, "Empty parameter name at [" .. i .. "]", true
				end

				local index

				if name:match("^%d") then
					if not name:match("^%d+$") then
						return nil, 'Invalid parameter index "' .. name .. '".', true
					end

					index = tonumber(name)

					if index <= 0 then
						return nil,
							'Parameter index "' .. name .. '" out of range. Parameter indexes must be > 0.',
							true
					end
				elseif not name:match("^[%a_][%w_]*$") then
					return nil,
						'Invalid parameter name "'
							.. name
							.. '". Parameter names can only contain letters (A-Z, a-z), digits (0-9), and underscores (_).',
						true
				end

				if spec then
					if spec == "" then
						return nil, "Empty parameter format specifier at [" .. (i + colon) .. "]", true
					end

					if not SPECS[spec] then
						return nil, 'Unknown format specifier "' .. spec .. '"', true
					end
				end

				local mine = index and "numeric" or "named"

				if kind and kind ~= mine then
					return nil,
						"Inconsistent parameter types. Found "
							.. mine
							.. ' parameter "'
							.. name
							.. '" after '
							.. kind
							.. " parameter.",
						true
				end

				kind = mine
				parts[#parts + 1] = { name = name, index = index, spec = spec }
				i = close + 1
			elseif ch == "}" and text:sub(i + 1, i + 1) ~= "}" then
				return nil, "Unescaped '}' at end of string, not part of a parameter token.", false
			else
				parts[#parts + 1] = ch
				i += (ch == "{" or ch == "}") and 2 or 1
			end
		end

		return parts
	end

	local function sourceProblem(source)
		local parts, message, quoted = parse(source)

		if parts then
			return nil
		end

		return quoted and '"' .. source .. '". ' .. message or message
	end

	local function checkValue(value)
		local parts, message = parse(value)

		if not parts then
			plain(message)
		end
	end

	local function checkSource(source)
		local problem = sourceProblem(source)

		if problem then
			plain(problem)
		end
	end

	local function newStore()
		return { groups = {}, slots = {}, free = {}, keys = {} }
	end

	local function kept(value)
		return value == "{}" and "" or value
	end

	local function storeOf(self)
		local node = nodes[self]
		node.loc = node.loc or newStore()

		return node.loc
	end

	local function before(a, b)
		if a.Context ~= b.Context then
			return a.Context < b.Context
		end

		return a.Key < b.Key
	end

	local function add(data, entry)
		local slot = data.slots[entry.Source]

		if not slot then
			slot = table.remove(data.free) or #data.groups + 1
			data.groups[slot] = {}
			data.slots[entry.Source] = slot
		end

		local list = data.groups[slot]
		local at = 1

		while list[at] and before(list[at], entry) do
			at += 1
		end

		table.insert(list, at, entry)

		if entry.Key ~= "" then
			data.keys[entry.Key] = entry
		end
	end

	local function remove(data, entry)
		local slot = data.slots[entry.Source]
		local list = data.groups[slot]
		table.remove(list, table.find(list, entry))

		if #list == 0 then
			data.groups[slot] = false
			data.slots[entry.Source] = nil
			table.insert(data.free, slot)
		end

		if data.keys[entry.Key] == entry then
			data.keys[entry.Key] = nil
		end
	end

	local function each(data)
		local out = {}

		for _, group in ipairs(data.groups) do
			if group then
				table.move(group, 1, #group, #out + 1, out)
			end
		end

		return out
	end

	local function find(data, key, source, context)
		if key ~= "" then
			return data.keys[key]
		end

		local slot = data.slots[source]

		for _, entry in ipairs(slot and data.groups[slot] or {}) do
			if entry.Key == "" and entry.Context == context then
				return entry
			end
		end

		return nil
	end

	local function blank(key, source, context)
		return { Key = key, Source = source, Context = context, Example = "", Values = {} }
	end

	local function ensure(data, key, source, context)
		local entry = find(data, key, source, context)

		if not entry then
			if key == "" and source == "" then
				plain(EMPTY)
			end

			checkSource(source)
			entry = blank(key, source, context)
			add(data, entry)
		end

		return entry
	end

	function I.cloneLoc(data)
		local out = newStore()

		for _, entry in ipairs(each(data)) do
			local copy = table.clone(entry)
			copy.Values = table.clone(entry.Values)
			add(out, copy)
		end

		return out
	end

	local function replaceAll(self, list)
		local data = newStore()

		for i, entry in ipairs(list) do
			if entry.Key ~= "" and data.keys[entry.Key] then
				plain(
					"Entry at index "
						.. i
						.. ' has the same (key) or (key,source,context) tuple as another entry. key: "'
						.. entry.Key
						.. '", source: "'
						.. entry.Source
						.. '", context: "'
						.. entry.Context
						.. '"'
				)
			end

			if entry.Key ~= "" or not find(data, "", entry.Source, entry.Context) then
				add(data, entry)
			end
		end

		nodes[self].loc = data
	end

	local function dictionary(v)
		return type(v) == "table" and next(v) ~= nil and rawget(v, 1) == nil
	end

	function methods.SetEntries(self, entries)
		if entries == nil then
			plain("Argument 1 missing or nil")
		end

		if type(entries) ~= "table" or (next(entries) ~= nil and rawget(entries, 1) == nil) then
			plain("entries was not an array.")
		end

		local list = {}

		for i, given in ipairs(entries) do
			local at = "Entry at index " .. i

			if not dictionary(given) then
				plain(at .. " was not a table.")
			end

			local fields = {}

			for _, name in ipairs({ "Key", "Source", "Context" }) do
				local value = given[name]

				if value ~= nil and type(value) ~= "string" then
					plain(at .. " had invalid Key/Source/Context: " .. at .. ' "' .. name .. '" was not a string.')
				end

				fields[name] = value or ""
			end

			if fields.Key == "" and fields.Source == "" then
				plain(at .. " had invalid Key/Source/Context: " .. EMPTY)
			end

			local problem = sourceProblem(fields.Source)

			if problem then
				plain(at .. " had invalid Key/Source/Context: " .. problem)
			end

			local example = given.Example

			if example ~= nil and type(example) ~= "string" then
				plain(at .. ' "Example" was not a string.')
			end

			local values = given.Values

			if values == nil then
				plain(at .. ' had was missing "Values".')
			end

			if type(values) ~= "table" or rawget(values, 1) ~= nil then
				plain(at .. ' ["Values"] was not a table.')
			end

			local entry = blank(fields.Key, kept(fields.Source), fields.Context)
			entry.Example = example or ""

			local ordered = {}

			for key in pairs(values) do
				ordered[#ordered + 1] = key
			end

			table.sort(ordered, function(a, b)
				return tostring(a) < tostring(b)
			end)

			for _, key in ipairs(ordered) do
				local text = values[key]
				local locale = I.keyName(key)

				if type(text) ~= "string" then
					plain(at .. ' "' .. locale .. '" was not a string.')
				end

				if locale ~= "" and entry.Values[normal(locale)] == nil then
					entry.Values[normal(locale)] = kept(text)
				end
			end

			list[#list + 1] = entry
		end

		replaceAll(self, list)
	end

	function methods.GetEntries(self)
		local out = {}

		for i, entry in ipairs(each(storeOf(self))) do
			out[i] = table.clone(entry)
			out[i].Values = table.clone(entry.Values)
		end

		return out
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

	local function quote(s)
		return '"'
			.. s:gsub('[%z\1-\31"\\]', function(ch)
				return escapes[ch] or string.format("\\u%04X", ch:byte())
			end)
			.. '"'
	end

	function methods.GetContents(self)
		local out = {}

		for _, entry in ipairs(each(storeOf(self))) do
			local fields = {}

			for _, pair in ipairs({
				{ "key", entry.Key },
				{ "context", entry.Context },
				{ "examples", entry.Example },
				{ "source", entry.Source },
			}) do
				if pair[2] ~= "" then
					fields[#fields + 1] = '"' .. pair[1] .. '":' .. quote(pair[2])
				end
			end

			local locales, values = {}, {}

			for locale in pairs(entry.Values) do
				locales[#locales + 1] = locale
			end

			table.sort(locales)

			for i, locale in ipairs(locales) do
				values[i] = quote(locale) .. ":" .. quote(entry.Values[locale])
			end

			fields[#fields + 1] = '"values":{' .. table.concat(values, ",") .. "}"
			out[#out + 1] = "{" .. table.concat(fields, ",") .. "}"
		end

		return "[" .. table.concat(out, ",") .. "]"
	end

	local function readJson(text)
		local position = 1

		local function fail()
			plain("JSON parse error: Unspecific syntax error.")
		end

		local function skip()
			position = text:find("[^ \t\r\n]", position) or #text + 1
		end

		local function take(ch)
			skip()

			if text:sub(position, position) ~= ch then
				return false
			end

			position += 1
			return true
		end

		local function stringValue()
			local out = {}

			while true do
				local ch = text:sub(position, position)
				position += 1

				if ch == "" then
					fail()
				elseif ch == '"' then
					return table.concat(out)
				elseif ch == "\\" then
					local escape = text:sub(position, position)

					local simple =
						{ ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

					position += 1

					if simple[escape] then
						out[#out + 1] = simple[escape]
					elseif escape == "u" then
						out[#out + 1] = utf8.char(tonumber(text:match("^%x%x%x%x", position) or "", 16) or fail())
						position += 4
					else
						fail()
					end
				else
					out[#out + 1] = ch
				end
			end
		end

		local function value(depth)
			if depth > 200 then
				fail()
			end

			if take('"') then
				return stringValue()
			end

			local object = take("{")

			if object or take("[") then
				local close = object and "}" or "]"
				local node = { kind = object and "object" or "array", items = {} }

				if take(close) then
					return node
				end

				while true do
					if object then
						if not take('"') then
							fail()
						end

						local key = stringValue()

						if not take(":") then
							fail()
						end

						node.items[key] = value(depth + 1)
					else
						node.items[#node.items + 1] = value(depth + 1)
					end

					if take(close) then
						return node
					end

					if not take(",") then
						fail()
					end
				end
			end

			for _, word in ipairs({ "true", "false", "null" }) do
				if text:sub(position, position + #word - 1) == word then
					position += #word
					return { kind = word }
				end
			end

			local digits = text:match("^-?%d+%.?%d*[eE]?[+-]?%d*", position)

			if not digits or not tonumber(digits) then
				fail()
			end

			position += #digits
			return tonumber(digits)
		end

		skip()

		if position > #text then
			plain("JSON parse error: The document is empty.")
		end

		local result = value(0)
		skip()

		if position <= #text then
			plain("JSON parse error: The document root must not be followed by other values.")
		end

		return result
	end

	function methods.SetContents(self, contents)
		local root = readJson(contents)

		if type(root) ~= "table" or root.kind ~= "array" then
			plain("Root is not an array")
		end

		local list = {}

		for _, given in ipairs(root.items) do
			if type(given) ~= "table" or given.kind ~= "object" then
				plain("Entry is not an object")
			end

			local items = given.items

			local function text(name)
				return type(items[name]) == "string" and items[name] or ""
			end

			if items.values == nil then
				plain('Entry does not have "values"')
			end

			if type(items.values) ~= "table" or items.values.kind ~= "object" then
				plain('Entry "values" is not an object')
			end

			local entry = blank(text("key"), kept(text("source")), text("context"))
			entry.Example = text("example")

			if entry.Key == "" and entry.Source == "" then
				plain(EMPTY)
			end

			local problem = sourceProblem(entry.Source)

			if problem then
				plain('Entry had invalid source "' .. entry.Source .. '": ' .. problem)
			end

			for locale, translated in pairs(items.values.items) do
				if type(translated) ~= "string" then
					plain("Entry values value is not a string")
				end

				entry.Values[normal(locale)] = kept(translated)
			end

			list[#list + 1] = entry
		end

		replaceAll(self, list)
	end

	function methods.SetEntry(self, key, locale, text)
		checkValue(text)
		local entry = ensure(storeOf(self), key, "", "")

		if locale ~= "" then
			entry.Values[normal(locale)] = kept(text)
		end
	end

	function methods.SetEntryValue(self, key, source, context, locale, text)
		checkValue(text)
		local entry = ensure(storeOf(self), key, kept(source), context)

		if locale ~= "" then
			entry.Values[normal(locale)] = kept(text)
		end
	end

	local function modify(self, key, source, context, field, value)
		local data = storeOf(self)
		local entry = ensure(data, key, source, context)
		local changed = table.clone(entry)
		changed[field] = value
		local empty = changed.Key == "" and changed.Source == ""

		if empty then
			if field == "Source" then
				remove(data, entry)
			end

			plain("Failed to add entry to index after modifying.")
		end

		local other = find(data, changed.Key, changed.Source, changed.Context)

		if other and other ~= entry then
			plain(CONFLICT)
		end

		if field == "Source" then
			remove(data, entry)
			entry.Source = value
			add(data, entry)
		else
			remove(data, entry)
			entry[field] = value
			add(data, entry)
		end
	end

	function methods.SetEntryContext(self, key, source, context, value)
		modify(self, key, source, context, "Context", value)
	end

	function methods.SetEntryKey(self, key, source, context, value)
		modify(self, key, source, context, "Key", value)
	end

	function methods.SetEntrySource(self, key, source, context, value)
		checkSource(value)
		modify(self, key, source, context, "Source", kept(value))
	end

	function methods.SetEntryExample(self, key, source, context, value)
		local entry = find(storeOf(self), key, source, context)

		if entry then
			entry.Example = value
		end
	end

	function methods.RemoveEntry(self, key, source, context)
		local data = storeOf(self)
		local entry = find(data, key, source, context)

		if entry then
			remove(data, entry)
		end
	end

	function methods.RemoveKey(self, key)
		local data = storeOf(self)

		if data.keys[key] then
			remove(data, data.keys[key])
		end
	end

	function methods.RemoveEntryValue(self, key, source, context, locale)
		local entry = find(storeOf(self), key, source, context)

		if entry then
			entry.Values[normal(locale)] = nil
		end
	end

	function methods.RemoveTargetLocale(self, locale)
		for _, entry in ipairs(each(storeOf(self))) do
			entry.Values[locale] = nil
		end
	end

	function methods.GetString(self, locale, key)
		local entry = storeOf(self).keys[key]

		if not entry then
			plain('LocalizationTable does not contain key "' .. key .. '"')
		end

		local text = entry.Values[normal(locale)]

		if not text then
			plain('LocalizationTable entry with key "' .. key .. '" does not contain locale "' .. normal(locale) .. '"')
		end

		return text
	end

	local function sourceLocale(self)
		local value = nodes[self].props.SourceLocaleId
		return value or "en-us"
	end

	local function setSourceLocale(self, _, value)
		store(self, "SourceLocaleId", normal(value))
	end

	derive("LocalizationTable", "SourceLocaleId", sourceLocale, setSourceLocale)
	derive("LocalizationTable", "DevelopmentLanguage", sourceLocale, setSourceLocale)

	local function translator(locale, home)
		local made = I.create("Translator", "Instance")
		nodes[made].translator = { locale = normal(locale), home = home }

		return made
	end

	derive("Translator", "LocaleId", function(self)
		return nodes[self].translator.locale
	end)

	function methods.GetTranslator(self, locale)
		return translator(locale, self)
	end

	local function tables(self)
		local home = nodes[self].translator.home
		local out = {}

		if not home then
			local function walk(instance)
				for _, child in ipairs(nodes[instance].children) do
					if nodes[child].ClassName == "LocalizationTable" then
						walk(child)
						out[#out + 1] = child
					end
				end
			end

			walk(I.service("LocalizationService"))
			return out
		end

		local above = home

		while above and nodes[above].ClassName == "LocalizationTable" do
			out[#out + 1] = above
			above = nodes[above].Parent
		end

		local root = nodes[home].props.Root

		if
			root
			and root ~= nodes[home]
			and nodes[root]
			and nodes[root].ClassName == "LocalizationTable"
			and not table.find(out, root)
		then
			out[#out + 1] = root
		end

		return out
	end

	local function language(locale)
		return locale:match("^[^%-]*")
	end

	local PAIRED = { ["es-es"] = "es-mx", ["fr-fr"] = "fr-ca", ["zh-hk"] = "zh-tw" }
	local CHINESE = { ["zh-cn"] = true, ["zh-tw"] = true, ["zh-hk"] = true, ["zh-sg"] = true }

	local function translation(entry, locale)
		local function found(name)
			local text = name and entry.Values[name]
			return (text ~= "" or entry.Source == "") and text or nil
		end

		local mine = language(locale)

		if found(locale) or mine == "" or mine == "zh" and not CHINESE[locale] then
			return found(locale)
		end

		local near = found(mine) or found(PAIRED[locale])

		if near then
			return near
		end

		local best

		for other, text in pairs(entry.Values) do
			if
				text ~= ""
				and #other > #mine
				and other:sub(1, #mine + 1) == mine .. "-"
				and (not best or other < best)
			then
				best = other
			end
		end

		return best and entry.Values[best]
	end

	local function readsSource(home, locale)
		return language(sourceLocale(home)) == language(locale)
	end

	local function resolve(entry, home, locale)
		local text = translation(entry, locale)

		if text then
			return text
		end

		if entry.Source ~= "" and readsSource(home, locale) then
			return entry.Source
		end

		return nil
	end

	local function contextScore(context, path)
		if context == "" then
			return 0, 0
		end

		local a, b = context:split("."), path:split(".")
		local names, exact = 0, 0

		while names < #a and names < #b and a[#a - names]:lower() == b[#b - names]:lower() do
			if a[#a - names] == b[#b - names] then
				exact += 1
			end

			names += 1
		end

		return names, exact
	end

	local function bySource(self, text, fullName)
		local locale = nodes[self].translator.locale

		if text == "" then
			return ""
		end

		for _, home in ipairs(tables(self)) do
			local data = storeOf(home)
			local slot = data.slots[text]
			local candidates = slot and data.groups[slot]

			if candidates and #candidates > 0 then
				local best, names, exact = nil, -1, -1

				for _, entry in ipairs(candidates) do
					local found = translation(entry, locale)

					if found then
						local n, e = contextScore(entry.Context, fullName)

						if n > names or n == names and e >= exact then
							best, names, exact = found, n, e
						end
					end
				end

				if best then
					return best
				end

				if readsSource(home, locale) then
					return text
				end
			end
		end

		return nil
	end

	local function shown(value)
		local kind = typeof(value)

		if kind == "nil" then
			return "nil"
		elseif kind == "Instance" then
			return "Instance"
		elseif kind == "table" then
			return "{}"
		elseif kind == "EnumItem" then
			return value.Name
		end

		return tostring(value)
	end

	local function wrap32(n)
		local v = n % 4294967296
		return v >= 2147483648 and v - 4294967296 or v
	end

	local function stamp(value, spec)
		local fields

		if type(value) == "string" then
			local y, mo, d, h, mi, s = value:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)Z$")

			if not y then
				plain(
					"Error interpreting string as a date/time. ("
						.. value
						.. ")  Must be of the form YYYY-mm-ddTHH:MM:SSZ\n"
				)
			end

			fields = {
				year = tonumber(y),
				month = tonumber(mo),
				day = tonumber(d),
				hour = tonumber(h),
				min = tonumber(mi),
				sec = tonumber(s),
			}

			if
				fields.year < 1970
				or fields.year > 3000
				or fields.month < 1
				or fields.month > 12
				or fields.day < 1
				or fields.day > 31
				or fields.hour > 23
				or fields.min > 59
				or fields.sec > 59
			then
				plain(
					"Error interpreting string as a date/time. (" .. value .. ")  Date/time fields failed bound check\n"
				)
			end
		elseif type(value) == "number" or type(value) == "boolean" then
			local n = value == true and 1 or value == false and 0 or value
			n = n ~= n and 0 or math.abs(n) >= 2 ^ 63 and 0 or n < 0 and math.ceil(n - 0.5) or math.floor(n + 0.5)
			local v = wrap32(n)

			if v ~= n or v < 0 or v >= 2147483647 then
				plain("Error interpreting number as a date/time (" .. v .. ") out of range.\n")
			end

			fields = os.date("!*t", v)
		else
			plain(
				"Format string date/time parameters are encoded as numbers (seconds since Epoch) or iso8601 strings.\n"
			)
		end

		local day = string.format("%04d-%02d-%02d", fields.year, fields.month, fields.day)
		local clock = string.format("%02d:%02d:%02d", fields.hour, fields.min, fields.sec)

		if spec == "datetime" then
			return day .. " " .. clock
		elseif spec == "iso8601" then
			return day .. "T" .. clock .. "Z"
		end

		local half = fields.hour >= 12 and "PM" or "AM"
		local short = string.format("%d/%d/%d", fields.month, fields.day, fields.year)
		local time = string.format("%d:%02d %s", (fields.hour - 1) % 12 + 1, fields.min, half)

		return spec == "shortdate" and short or spec == "shorttime" and time or short .. " " .. time
	end

	local commaDecimal = { es = ".", de = ".", pt = ".", it = ".", fr = utf8.char(160), ru = utf8.char(160) }

	local function fixed(n, places)
		if n ~= n then
			return "-nan(ind)"
		elseif math.abs(n) == math.huge then
			return n > 0 and "inf" or "-inf"
		end

		return string.format(places == 0 and "%.0f" or "%.2f", n)
	end

	local function grouped(n, locale)
		local text = fixed(n, 2)
		local sign, whole, rest = text:match("^(%-?)(%d+)%.(%d+)$")

		if not whole then
			return text
		end

		local group = commaDecimal[language(locale)]

		if locale == "es-mx" then
			group = nil
		elseif locale == "pt-pt" then
			group = utf8.char(160)
		end

		local separator = group or ","
		local out = whole:reverse():gsub("%d%d%d", "%0\1"):reverse():gsub("^\1", ""):gsub("\1", separator)

		return sign .. out .. (group and "," or ".") .. rest
	end

	local function numberFor(value, spec)
		if type(value) == "boolean" then
			return value and 1 or 0
		end

		if type(value) ~= "number" then
			plain("Format type " .. (spec:lower() == "hex" and "hex/HEX" or spec) .. " requires numerical parameter.\n")
		end

		return value
	end

	local function render(self, value, spec)
		if spec == nil then
			if type(value) == "string" then
				return value
			elseif type(value) == "number" then
				return fixed(value, 2)
			elseif type(value) == "boolean" then
				return value and "1" or "0"
			end

			return shown(value)
		elseif spec == "translate" then
			if type(value) == "string" then
				return bySource(self, value, "") or value
			elseif type(value) == "number" then
				if value ~= value then
					return "NAN"
				elseif math.abs(value) == math.huge then
					return value > 0 and "INF" or "-INF"
				end

				return string.format("%.20g", value)
			end

			return shown(value)
		elseif spec == "int" then
			return fixed(numberFor(value, spec), 0)
		elseif spec == "fixed" then
			return fixed(numberFor(value, spec), 2)
		elseif spec == "num" then
			return grouped(numberFor(value, spec), nodes[self].translator.locale)
		elseif spec == "hex" or spec == "HEX" then
			local n = numberFor(value, spec)

			if n ~= n then
				plain("Format type hex/HEX received nan parameter\n")
			elseif n > 2 ^ 64 or n < -2 ^ 63 then
				plain(
					"Number out of range for hex/HEX format ("
						.. (math.abs(n) == math.huge and fixed(n, 2) or string.format("%.6f", n))
						.. ")\n"
				)
			end

			if n == 2 ^ 64 then
				n = -2 ^ 63
			end

			return string.format(spec == "hex" and "%x" or "%X", n >= 0 and math.floor(n) or math.ceil(n))
		end

		return stamp(value, spec)
	end

	local function format(self, text, args)
		local parts = parse(text)

		if not parts then
			return text
		end

		local out = {}

		for _, part in ipairs(parts) do
			if type(part) == "string" then
				out[#out + 1] = part
				continue
			end

			if args == nil then
				plain("Found parameter token, but had no parameters")
			elseif type(args) ~= "table" then
				plain("Found parameter token but parameters was not a table")
			end

			local empty = next(args) == nil
			local count = #args
			local array = rawget(args, 1) ~= nil or count > 0
			local value

			if part.index then
				if not array and not empty then
					plain("Expected array table, but table contained named arguments.")
				elseif empty then
					plain('Parameter index "' .. part.index .. '" was out of range of empty array')
				elseif part.index > count then
					plain('Parameter index "' .. part.index .. '" was out of range [1-' .. count .. "]")
				end

				value = args[part.index]
			else
				if empty then
					plain('Parameter index "0" was out of range of empty array')
				elseif array then
					plain('Parameter index "0" was out of range [1-' .. count .. "]")
				end

				value = args[part.name]

				if value == nil then
					plain('Parameter name "' .. part.name .. '" not found in table')
				end
			end

			out[#out + 1] = render(self, value, part.spec)
		end

		return table.concat(out)
	end

	function methods.FormatByKey(self, key, args)
		if type(args) == "table" and rawget(args, 1) == nil then
			for name in pairs(args) do
				I.keyName(name)
			end
		end

		local locale = nodes[self].translator.locale

		for _, home in ipairs(tables(self)) do
			local entry = storeOf(home).keys[key]
			local text = entry and resolve(entry, home, locale)

			if text then
				return format(self, text, args)
			end
		end

		plain("Key " .. key .. " not found for locale " .. locale)
	end

	function methods.Translate(self, context, text)
		if context == nil then
			plain("Context must be an Instance.")
		end

		return bySource(self, text, context:GetFullName()) or text
	end

	local function forLocale(locale)
		return translator(locale, nil)
	end

	function methods.GetTranslatorForLocaleAsync(self, locale)
		local node = self ~= nil and nodes[self]

		if not node or node.ClassName ~= "LocalizationService" then
			plain("Expected ':' not '.' calling member function GetTranslatorForLocaleAsync")
		end

		local kind = typeof(locale)

		if kind == "table" then
			locale = "{}"
		elseif kind == "Instance" then
			locale = "instance"
		elseif kind ~= "string" then
			locale = tostring(locale)
		end

		if #locale < 2 then
			plain("Too few characters in locale id!")
		end

		if not coroutine.isyieldable() then
			plain("thread is not yieldable")
		end

		if R.headless then
			R.sleep(10)
		end

		return forLocale(locale)
	end

	function methods.GetTranslatorForPlayerAsync()
		if R.headless then
			plain("Publishing the game is required to use GetTranslatorForPlayerAsync API.")
		end

		return forLocale("en-us")
	end

	function methods.GetTranslatorForPlayer()
		return forLocale(R.headless and "" or "en-us")
	end

	function methods.GetTableEntries(_, instance)
		if instance ~= nil and typeof(instance) ~= "Instance" then
			plain("Unable to cast value to Object")
		end

		local made = translator("en-us", nil)
		local out = {}

		for _, home in ipairs(tables(made)) do
			out[#out + 1] = methods.GetEntries(home)
		end

		out[#out + 1] = {}
		return out
	end

	function methods.GetCountryRegionForPlayerAsync(_, player)
		if not nodes[player] or nodes[player].ClassName ~= "Player" then
			plain("Instance was not a player")
		end

		return "US"
	end

	function methods.GetCorescriptLocalizations()
		return {}
	end
end