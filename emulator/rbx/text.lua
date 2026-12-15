return function(D, I, api, R, fonts)
	local methods, raw, derive = I.methods, I.raw, I.derive

	local LIGATURE = 0x110000
	local marks = { ['"'] = true, ["'"] = true, [","] = true, ["."] = true }
	local kernCache = {}

	local function kernsAt(column)
		local out = kernCache[column]

		if not out then
			out = {}

			for a, b, k in string.gmatch(fonts.fredoka.kerns[column], "(%d+),(%d+),(%-?%d+)") do
				out[tonumber(a) * 0x200000 + tonumber(b)] = tonumber(k)
			end

			kernCache[column] = out
		end

		return out
	end

	local function shape(font, column, paragraph, size, state)
		local pens, spaces, pen = {}, {}, 0
		local chars = {}

		for _, code in utf8.codes(paragraph) do
			chars[#chars + 1] = code
		end

		if not column then
			local meanA, meanC = 0, 0

			for i = 1, #font.a do
				meanA += font.a[i] / #font.a
				meanC += font.c[i] / #font.c
			end

			for _, code in ipairs(chars) do
				local a, c = font.a[code - 31], font.c[code - 31]

				if code < 32 or code > 126 then
					a, c = meanA, meanC
				end

				pens[#pens + 1] = pen
				spaces[#spaces + 1] = code == 32
				pen += math.max(math.floor(a * size + c + 0.5), 0)
			end

			pens[#pens + 1] = pen
			return pens, spaces
		end

		local sized = fonts.fredoka

		local function advance(code)
			local row = sized.advances[code - 31]

			if code >= 32 and code <= 126 and row then
				return row[column]
			end

			local sum = 0

			for _, other in ipairs(sized.advances) do
				sum += other[column]
			end

			return sum / #sized.advances
		end

		local kerns = kernsAt(column)
		local at, left, last = 1, nil, nil

		while at <= #chars do
			local code, following = chars[at], chars[at + 1]
			local joined

			if following and code < 128 and following < 128 then
				joined = table.find(sized.ligatures, string.char(code, following))
			end

			local cluster, width = code, nil

			if joined then
				cluster = LIGATURE + joined - 1
				width = advance(code) + advance(following) + (kerns[code * 0x200000 + following] or 0)
				at += 2
			else
				width = advance(code)
				at += 1
			end

			if left and (state.lettered or not marks[last]) then
				pen += kerns[left * 0x200000 + cluster] or 0
			end

			pens[#pens + 1] = pen
			spaces[#spaces + 1] = code == 32
			pen += width
			state.lettered = state.lettered or (code < 128 and string.char(code):match("%a") ~= nil) or code >= 192
			left, last = cluster, not joined and code < 128 and string.char(code) or ""
		end

		pens[#pens + 1] = pen
		return pens, spaces
	end

	local function measure(name, text, size, limit)
		local column = nil

		if
			name == "FredokaOne"
			and size % 1 == 0
			and size >= fonts.fredoka.first
			and fonts.fredoka.heights[size - fonts.fredoka.first + 1]
		then
			column = size - fonts.fredoka.first + 1
		end

		local font = fonts[name] or fonts.SourceSans
		size = size == size and math.clamp(math.floor(size), 1, 100) or 1
		local lineHeight = column and fonts.fredoka.heights[column] or math.floor(font.height * size + 1e-6)
		local widest, lines, state = 0, 0, {}

		for _, paragraph in ipairs(text:split("\n")) do
			lines += 1

			if not utf8.len(paragraph) then
				continue
			end

			local pens, spaces = shape(font, column, paragraph, size, state)
			local count = #spaces

			if count == 0 then
				continue
			end

			local function width(from, to)
				return pens[to + 1] - pens[from + 1]
			end

			local function trimmed(from, to)
				while to > from and spaces[to] do
					to -= 1
				end

				return width(from, to)
			end

			if not spaces[1] and width(0, 1) > limit then
				lines += 1
			end

			local start, opening = 0, 0

			for index = 0, count - 1 do
				if spaces[index + 1] then
					opening = index + 1
					continue
				end

				if index > start and width(start, index + 1) > limit then
					if opening > start and width(opening, index + 1) <= limit then
						widest = math.max(widest, trimmed(start, opening))
						start = opening
					else
						widest = math.max(widest, width(start, index))
						start = index
					end

					lines += 1
				end
			end

			local full, content = width(start, count), trimmed(start, count)
			local only = true

			for i = start + 1, count do
				only = only and spaces[i]
			end

			widest = math.max(widest, (full <= limit or content > limit or only) and full or content)
		end

		return math.floor(widest + 0.5), lines * lineHeight
	end

	local faceAliases = { SourceSansPro = "SourceSans", GothamSSm = "Gotham" }

	local function faceOf(font)
		local family, weight, style = font.Family, font.Weight.Name, font.Style.Name
		local key = weight .. " " .. style
		local own = family .. " " .. key
		local near = fonts.near[family] and fonts.near[family][key]

		if near then
			return near, own
		end

		for _, entry in ipairs(D.Enum.Font:GetEnumItems()) do
			if fonts[entry.Name] and entry.Name ~= "Unknown" then
				local ok, made = pcall(D.Font.fromEnum, entry)

				if ok and made.Family == family and made.Weight == font.Weight and made.Style == font.Style then
					return entry.Name, own
				end
			end
		end

		local same = fonts.same[family] and fonts.same[family][key]

		if same then
			local ok, made = pcall(function()
				return D.Font.fromEnum(D.Enum.Font[same])
			end)

			return same, ok and (made.Family .. " " .. made.Weight.Name .. " " .. made.Style.Name) or own
		end

		return "SourceSans", own
	end

	local loadedFaces = nil

	local function alreadyLoaded(load)
		if not loadedFaces then
			loadedFaces = {}

			for _, name in ipairs({
				"SourceSans",
				"SourceSansBold",
				"SourceSansItalic",
				"SourceSansLight",
				"SourceSansSemibold",
				"Arial",
				"ArialBold",
				"Arimo",
				"ArimoBold",
			}) do
				local ok, made = pcall(function()
					return D.Font.fromEnum(D.Enum.Font[name])
				end)

				if ok then
					loadedFaces[made.Family .. " " .. made.Weight.Name .. " " .. made.Style.Name] = true
				end
			end
		end

		local was = loadedFaces[load]
		loadedFaces[load] = true

		return was
	end

	function methods.GetTextSize(_, text, size, font, frame)
		local limit = frame and frame.X > 0 and frame.X or math.huge
		local width, height = measure(font.Name, tostring(text), size, limit)

		return D.vec2(width, height)
	end

	local richTags = {
		b = true,
		i = true,
		u = true,
		s = true,
		font = true,
		stroke = true,
		mark = true,
		uc = true,
		uppercase = true,
		sc = true,
		smallcaps = true,
	}

	local entities = { lt = "<", gt = ">", amp = "&", quot = '"', apos = "'" }

	local function richRuns(text, size)
		local lines, open, at = { {} }, {}, 1

		local function failed()
			error("Error parsing rich text", 0)
		end

		local function add(piece, now)
			piece = piece:gsub("&(%a+);", entities)

			if piece ~= "" then
				local line = lines[#lines]
				line[#line + 1] = { text = piece, size = now }
			end
		end

		local now = size

		while at <= #text do
			local from, to, closing, tag, rest = text:find("<(/?)(%a+)([^<>]*)>", at)
			local plainTo = from and from - 1 or #text
			local piece = text:sub(at, plainTo)

			if piece:find("<", 1, true) then
				failed()
			end

			add(piece, now)

			if not from then
				break
			end

			tag = tag:lower()

			if tag == "br" then
				lines[#lines + 1] = {}
			elseif closing == "/" then
				local top = table.remove(open)

				if not top or top.tag ~= tag then
					failed()
				end

				now = top.size
			else
				if not richTags[tag] then
					failed()
				end

				open[#open + 1] = { tag = tag, size = now }
				now = tonumber(rest:match("size%s*=%s*[\"'](%d+)[\"']")) or now
			end

			at = to + 1
		end

		if #open > 0 then
			failed()
		end

		return lines
	end

	function methods.GetTextBoundsAsync(self, params)
		if params == nil then
			error("Argument 1 missing or nil", 0)
		end

		if typeof(params) ~= "Instance" then
			error("Unable to cast value to Object", 0)
		end

		if params.ClassName ~= "GetTextBoundsParams" then
			error("Argument 1 is invalid: expected 'GetTextBoundsParams' instance type", 0)
		end

		local font = params.Font

		if font.Family == "" then
			error("Font with empty asset ID passed to TextService:GetTextBoundsAsync()", 0)
		end

		local name, load = faceOf(font)
		local limit = params.Width > 0 and params.Width or math.huge
		local size = params.Size
		size = size == size and math.clamp(size >= 0 and math.floor(size) or math.ceil(size), 1, 100) or 1
		local width, height

		if params.RichText then
			width, height = 0, 0

			for _, line in ipairs(richRuns(params.Text, size)) do
				local across, tall = 0, 0

				for _, run in ipairs(line) do
					local w, h = measure(name, run.text, run.size, limit)
					across += w
					tall = math.max(tall, h)
				end

				width = math.max(width, across)
				height += tall > 0 and tall or size
			end
		else
			width, height = measure(name, params.Text, size, limit)
		end

		local bounds = D.vec2(width, height)

		if alreadyLoaded(load) then
			return bounds
		end

		if not coroutine.isyieldable() then
			error("thread is not yieldable", 0)
		end

		local thread = coroutine.running()

		R.later(function()
			R.resume(thread, bounds)
		end)

		return coroutine.yield()
	end

	local boundsBag = D.bag("GetTextBoundsParams", {
		Text = "",
		Size = 20,
		Width = 0,
		RichText = false,
		Font = function()
			return D.Font.new("rbxasset://fonts/families/SourceSansPro.json")
		end,
	})

	D.GetTextBoundsParams = { new = D.c(function()
		return boundsBag()
	end, "new") }

	function I.textBounds(self, limit)
		local text = self.ContentText

		if text == "" then
			return D.vec2(0, 0)
		end

		local font = raw(self, "Font")
		local width, height = measure(font and font.Name or "SourceSans", text, raw(self, "TextSize"), limit)

		return D.vec2(width, height)
	end

	derive("GetTextBoundsParams", "Size", function(self)
		return raw(self, "Size")
	end, function(self, _, value)
		local number = tonumber(value) or 0

		I.store(
			self,
			"Size",
			number ~= number and -2147483648 or math.clamp(number >= 0 and math.floor(number) or 1, 1, 100)
		)
	end)

	local function scaledSize(self, name, text, space)
		local low, high = 1, 100
		local constraint = self:FindFirstChildOfClass("UITextSizeConstraint")

		if constraint then
			low = math.clamp(math.floor(constraint.MinTextSize), 1, 100)
			high = math.clamp(math.floor(constraint.MaxTextSize), low, 100)
		end

		while low < high do
			local middle = math.ceil((low + high) / 2)
			local width, height = measure(name, text, middle, space.X)

			if width <= space.X and height <= space.Y then
				low = middle
			else
				high = middle - 1
			end
		end

		return low
	end

	local function enumOf(face)
		for _, item in ipairs(D.Enum.Font:GetEnumItems()) do
			local ok, made = pcall(D.Font.fromEnum, item)

			if ok and made == face then
				return item
			end
		end

		return D.Enum.Font.Unknown
	end

	for _, class in ipairs({ "TextLabel", "TextButton", "TextBox" }) do
		local function bounds(self)
			local text = self.ContentText

			if text == "" then
				return D.vec2(0, 0)
			end

			local scaled = raw(self, "TextScaled")
			local limit = (scaled or raw(self, "TextWrapped")) and self.AbsoluteSize.X or math.huge
			local font = raw(self, "Font")
			local name = font and font.Name or "SourceSans"
			local size = scaled and scaledSize(self, name, text, self.AbsoluteSize) or raw(self, "TextSize")
			local width, height = measure(name, text, size, limit)

			return D.vec2(width, height)
		end

		derive(class, "TextScaled", nil, function(self, _, value)
			I.store(self, "TextScaled", value)

			if value then
				I.store(self, "TextWrapped", true)
			end
		end)

		derive(class, "TextWrapped", nil, function(self, _, value)
			I.store(self, "TextWrapped", value)

			if not value then
				I.store(self, "TextScaled", false)
			end
		end)

		derive(class, "TextBounds", function(self)
			if not self:IsDescendantOf(I.game) then
				return D.vec2(0, 0)
			end

			return bounds(self)
		end)

		derive(class, "LocalizedText", function(self)
			return self:IsDescendantOf(I.game) and raw(self, "Text") or ""
		end)

		derive(class, "Font", nil, function(self, _, value)
			I.store(self, "Font", value)
			local ok, face = pcall(D.Font.fromEnum, value)

			if ok then
				I.store(self, "FontFace", face)
			end
		end)

		derive(class, "FontFace", nil, function(self, _, value)
			I.store(self, "FontFace", value)
			I.store(self, "Font", enumOf(value))
		end)

		derive(class, "TextFits", function(self)
			local used, space = bounds(self), self.AbsoluteSize
			return used.X <= space.X and used.Y <= space.Y
		end)
	end
end