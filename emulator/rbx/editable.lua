return function(D, I, api, R)
	local nodes, methods = I.nodes, I.methods
	local f32 = D.f32
	local floor = math.floor

	local function plain(message)
		error(message, 0)
	end

	local function required(n, ...)
		for index = n, 1, -1 do
			if index > select("#", ...) or select(index, ...) == nil then
				plain("Argument " .. index .. " missing or nil")
			end
		end
	end

	local images = setmetatable({}, { __mode = "k" })
	local meta = { __type = "Object", __metatable = "The metatable is locked" }

	local function clamp(value, low, high)
		return value < low and low or value > high and high or value
	end

	local function combine(kind, pixels, offset, sr, sg, sb, sa)
		local dr, dg, db, da =
			buffer.readu8(pixels, offset),
			buffer.readu8(pixels, offset + 1),
			buffer.readu8(pixels, offset + 2),
			buffer.readu8(pixels, offset + 3)

		local r, g, b, a

		if kind == "Overwrite" then
			r, g, b, a = sr, sg, sb, sa
		elseif kind == "BlendSourceOver" then
			local s = f32(sa / 255)
			local w = f32(f32(da / 255) * f32(1 - s))
			local total = f32(s + w)

			if total <= 0 then
				return
			end

			local function mix(from, onto)
				return floor(f32(f32(f32(f32(f32(from / 255) * s) + f32(f32(onto / 255) * w)) / total) * 255))
			end

			r, g, b, a = mix(sr, dr), mix(sg, dg), mix(sb, db), floor(f32(total * 255))
		elseif kind == "AlphaBlend" then
			local s = f32(sa / 255)
			local rest = f32(1 - s)

			local function mix(from, onto)
				return floor(f32(f32(from * s) + f32(onto * rest)))
			end

			r, g, b, a = mix(sr, dr), mix(sg, dg), mix(sb, db), (sa * sa + da * (255 - sa)) // 255
		elseif kind == "Add" then
			local s = sa / 255
			r, g, b, a = floor(dr + sr * s), floor(dg + sg * s), floor(db + sb * s), da + sa
		elseif kind == "Subtract" then
			local s = sa / 255
			r, g, b, a = dr - floor(sr * s), dg - floor(sg * s), db - floor(sb * s), da - sa
		else
			r, g, b, a =
				math.ceil(dr * sr / 255 - 1e-9),
				math.ceil(dg * sg / 255 - 1e-9),
				math.ceil(db * sb / 255 - 1e-9),
				math.ceil(da * sa / 255 - 1e-9)
		end

		buffer.writeu8(pixels, offset, clamp(r, 0, 255))
		buffer.writeu8(pixels, offset + 1, clamp(g, 0, 255))
		buffer.writeu8(pixels, offset + 2, clamp(b, 0, 255))
		buffer.writeu8(pixels, offset + 3, clamp(a, 0, 255))
	end

	local function plot(image, x, y, kind, r, g, b, a)
		if x >= 0 and y >= 0 and x < image.width and y < image.height then
			combine(kind, image.pixels, (y * image.width + x) * 4, r, g, b, a)
		end
	end

	local function channel(value)
		if value ~= value then
			return 0
		end

		local byte = floor(value * 256)

		if byte < 0 then
			return byte % 256
		end

		return math.min(byte, 255)
	end

	local function paint(color, transparency)
		local alpha = floor((1 - transparency) * 256)
		local clamped = alpha < 0 and alpha % 256 or math.min(255, alpha)

		return channel(color.R), channel(color.G), channel(color.B), clamped, alpha < 0 and clamped or alpha
	end

	local function combineName(value, method, alpha)
		if type(value) == "string" or type(value) == "number" then
			for _, item in ipairs(D.Enum.ImageCombineType:GetEnumItems()) do
				if item.Name == value or item.Value == value then
					value = item
					break
				end
			end
		end

		if typeof(value) ~= "EnumItem" then
			plain("Unable to cast " .. I.arguments.castName(value) .. " to ImageCombineType")
		end

		if method and value.Value >= 8 then
			plain("EditableImage:" .. method .. ": the requested Enum.ImageCombineType is not yet supported")
		end

		if typeof(alpha) == "EnumItem" and alpha.Name ~= "Default" then
			plain("EditableImage:" .. method .. ": Enum.ImageAlphaType other than Default is not yet supported")
		end

		return value.Name
	end

	local function colorArgument(value)
		if typeof(value) ~= "Color3" then
			plain("Unable to cast " .. I.arguments.castName(value) .. " to Color3")
		end

		return value
	end

	local function antialiased(value)
		return not (typeof(value) == "EnumItem" and value.Name == "Disabled")
	end

	local function sourceOf(value, method, wording)
		local image = value ~= nil and images[value]

		if not image then
			plain("EditableImage:" .. method .. " expects " .. wording .. " srcImage")
		end

		return image
	end

	local function within(image, position, size, method)
		local x, y, w, h = floor(position.X), floor(position.Y), floor(size.X), floor(size.Y)

		if x < 0 or y < 0 or w < 0 or h < 0 or x + w > image.width or y + h > image.height then
			plain("EditableImage:" .. method .. " expects position + size to be within EditableImage bounds")
		end

		return x, y, w, h
	end

	local function touched(image)
		image.version += 1
	end

	local body = {}

	function body.ReadPixelsBuffer(image, ...)
		required(2, ...)
		local position, size = ...

		if image.destroyed then
			return buffer.create(0)
		end

		local x, y, w, h = within(image, position, size, "ReadPixelsBuffer")
		local out = buffer.create(w * h * 4)

		for row = 0, h - 1 do
			buffer.copy(out, row * w * 4, image.pixels, ((y + row) * image.width + x) * 4, w * 4)
		end

		return out
	end

	function body.WritePixelsBuffer(image, ...)
		required(3, ...)
		local position, size, data = ...

		if image.destroyed then
			return
		end

		local x, y, w, h = within(image, position, size, "WritePixelsBuffer")

		if buffer.len(data) ~= w * h * 4 then
			plain("EditableImage:WritePixelsBuffer expects buffer length to equal size.X * size.Y * 4 bytes")
		end

		for row = 0, h - 1 do
			buffer.copy(image.pixels, ((y + row) * image.width + x) * 4, data, row * w * 4, w * 4)
		end

		touched(image)
	end

	function body.DrawRectangle(image, ...)
		required(5, ...)
		local position, size, color, transparency, kind, alphaType = ...
		kind = combineName(kind, "DrawRectangle", alphaType)
		local r, g, b, a = paint(colorArgument(color), transparency)

		if image.destroyed then
			return
		end

		local x0, y0 = floor(position.X), floor(position.Y)

		for y = math.max(y0, 0), math.min(y0 + floor(size.Y), image.height) - 1 do
			for x = math.max(x0, 0), math.min(x0 + floor(size.X), image.width) - 1 do
				local at = (y * image.width + x) * 4

				if kind == "BlendSourceOver" and a == 0 and buffer.readu8(image.pixels, at + 3) == 0 then
					buffer.writeu8(image.pixels, at, r)
					buffer.writeu8(image.pixels, at + 1, g)
					buffer.writeu8(image.pixels, at + 2, b)
				else
					plot(image, x, y, kind, r, g, b, a)
				end
			end
		end

		touched(image)
	end

	function body.DrawImage(image, ...)
		required(1, ...)
		local position, source, kind, alphaType = ...
		source = sourceOf(source, "DrawImage", "non nil")
		required(3, ...)
		kind = combineName(kind, "DrawImage", alphaType)

		if image.destroyed then
			return
		end

		local x0, y0 = floor(position.X), floor(position.Y)
		local pixels = source == image and buffer.fromstring(buffer.tostring(source.pixels)) or source.pixels

		for row = 0, source.height - 1 do
			for column = 0, source.width - 1 do
				local at = (row * source.width + column) * 4

				plot(
					image,
					x0 + column,
					y0 + row,
					kind,
					buffer.readu8(pixels, at),
					buffer.readu8(pixels, at + 1),
					buffer.readu8(pixels, at + 2),
					buffer.readu8(pixels, at + 3)
				)
			end
		end

		touched(image)
	end

	function body.DrawCircle(image, ...)
		required(5, ...)
		local center, radius, color, transparency, kind, mode, alphaType = ...
		radius = floor(radius + 0.5)

		if not (radius > 0) then
			plain("EditableImage:DrawCircle expects radius must be > 0")
		end

		kind = combineName(kind, "DrawCircle", alphaType)
		local r, g, b, a = paint(colorArgument(color), transparency)

		if image.destroyed then
			return
		end

		local cx, cy, smooth = floor(center.X), floor(center.Y), antialiased(mode)

		for y = math.max(cy - radius, 0), math.min(cy + radius, image.height - 1) do
			for x = math.max(cx - radius, 0), math.min(cx + radius, image.width - 1) do
				local distance = math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
				local cover

				if smooth then
					local t = clamp(radius - distance, 0, 1)
					cover = t * t * (3 - 2 * t)
				else
					cover = distance <= radius and 1 or 0
				end

				local alpha = floor(a * cover + 1e-6)

				if kind == "Overwrite" and cover > 0 and cover < 1 then
					local at = (y * image.width + x) * 4

					for c, value in ipairs({ r, g, b, a }) do
						local old = buffer.readu8(image.pixels, at + c - 1)
						buffer.writeu8(image.pixels, at + c - 1, floor(old + (value - old) * cover))
					end
				elseif cover > 0 and alpha > 0 then
					plot(image, x, y, kind, r, g, b, alpha)
				end
			end
		end

		touched(image)
	end

	function body.DrawLine(image, ...)
		required(5, ...)
		local from, to, color, transparency, kind, mode, alphaType = ...
		kind = combineName(kind, "DrawLine", alphaType)
		local r, g, b, a = paint(colorArgument(color), transparency)

		if image.destroyed then
			return
		end

		for index, point in ipairs({ from, to }) do
			if point.X < 0 or point.Y < 0 then
				plain("EditableImage:DrawLine expects p" .. index .. " to be greater than or equal to 0, 0")
			end
		end

		local x0, y0, x1, y1 = floor(from.X), floor(from.Y), floor(to.X), floor(to.Y)
		local steep = math.abs(y1 - y0) > math.abs(x1 - x0)

		if steep then
			x0, y0, x1, y1 = y0, x0, y1, x1
		end

		if x0 > x1 then
			x0, x1, y0, y1 = x1, x0, y1, y0
		end

		local slope = x1 == x0 and 0 or f32((y1 - y0) / (x1 - x0))

		local function put(major, minor, cover)
			local alpha = math.min(255, floor(a * cover))

			if alpha > 0 then
				if steep then
					plot(image, minor, major, kind, r, g, b, alpha)
				else
					plot(image, major, minor, kind, r, g, b, alpha)
				end
			end
		end

		if not antialiased(mode) then
			for x = x0, x1 do
				put(x, floor(y0 + slope * (x - x0) + 0.5), 1)
			end
		else
			if x0 == x1 then
				local function down(v)
					return math.max(v - 1, 0)
				end

				plot(
					image,
					steep and y0 or x0,
					steep and x0 or y0,
					kind,
					down(r),
					down(g),
					down(b),
					math.min(255, floor(a * 0.75))
				)

				touched(image)
				return
			end

			put(x0, y0, 0.5)
			put(x1, y1, 0.5)
			local y = y0

			for x = x0 + 1, x1 - 1 do
				y = f32(y + slope)
				local whole = floor(y)
				local part = f32(y - whole)
				put(x, whole, f32(1 - part))
				put(x, whole + 1, part)
			end
		end

		touched(image)
	end

	function body.DrawImageTransformed(image, ...)
		required(3, ...)
		local position, scale, rotation, source, options = ...
		source = sourceOf(source, "DrawImageTransformed", "non-nil")
		options = type(options) == "table" and options or {}

		if options.CombineType ~= nil then
			combineName(options.CombineType, "DrawImageTransformed", options.AlphaBlendType)
		end

		if image.destroyed or scale.X == 0 or scale.Y == 0 then
			return
		end

		local kind = typeof(options.CombineType) == "EnumItem" and options.CombineType.Name or "AlphaBlend"
		local nearest = typeof(options.SamplingMode) == "EnumItem" and options.SamplingMode.Name == "Pixelated"
		local width, height = source.width, source.height
		local pivot = typeof(options.PivotPoint) == "Vector2" and options.PivotPoint or D.vec2(width / 2, height / 2)
		local angle = f32(math.rad(rotation))
		local cos, sin = f32(math.cos(angle)), f32(math.sin(angle))
		local pixels = source.pixels

		local function read(x, y, c)
			return buffer.readu8(pixels, (clamp(y, 0, height - 1) * width + clamp(x, 0, width - 1)) * 4 + c)
		end

		for y = 0, image.height - 1 do
			for x = 0, image.width - 1 do
				local dx, dy = x + 0.5 - position.X, y + 0.5 - position.Y
				local u = f32(f32(f32(f32(dx * cos) + f32(dy * sin)) / scale.X) + pivot.X)
				local v = f32(f32(f32(f32(dy * cos) - f32(dx * sin)) / scale.Y) + pivot.Y)

				if u >= -1e-9 and v >= -1e-9 and u < width - 1e-9 and v < height - 1e-9 then
					local sample = {}

					if nearest then
						for c = 0, 3 do
							sample[c + 1] = read(floor(u + 1e-9), floor(v + 1e-9), c)
						end
					else
						local tu, tv = f32(u - 0.5), f32(v - 0.5)
						local iu, iv = floor(tu), floor(tv)
						local fu, fv = f32(tu - iu), f32(tv - iv)

						local function mix(a, b, t)
							return f32(a + f32(f32(b - a) * t))
						end

						for c = 0, 3 do
							local top = mix(read(iu, iv, c), read(iu + 1, iv, c), fu)
							local bottom = mix(read(iu, iv + 1, c), read(iu + 1, iv + 1, c), fu)
							sample[c + 1] = floor(mix(top, bottom, fv) + 0.5)
						end
					end

					plot(image, x, y, kind, sample[1], sample[2], sample[3], sample[4])
				end
			end
		end

		touched(image)
	end

	local function projected(_, ...)
		required(3, ...)
		local _, a, b = ...

		for _, given in ipairs({ a, b }) do
			if type(given) == "table" and next(given) == nil then
				plain("EditableImage::DrawImageProjected Param ProjectionParams, is missing Direction")
			end
		end
	end

	body.DrawImageProjected = projected
	body.SampleImageProjected = projected

	function body.Destroy(image)
		image.destroyed = true
		image.pixels = buffer.create(4)
		image.width, image.height = 1, 1
	end

	local bound = {}

	for name, fn in pairs(body) do
		bound[name] = host.cfunction(function(self, ...)
			local image = self ~= nil and images[self]

			if not image then
				error("Expected ':' not '.' calling member function " .. name, 0)
			end

			return fn(image, ...)
		end, name)
	end

	meta.__index = function(self, key)
		local image = images[self]

		if key == "Size" then
			return D.vec2(image.width, image.height)
		elseif key == "ClassName" or key == "Name" then
			return "EditableImage"
		elseif key == "DrawTriangle" then
			return host.cfunction(function()
				plain("The current thread cannot call 'DrawTriangle' (lacking capability RobloxScript)")
			end, key)
		elseif bound[key] then
			return bound[key]
		end

		return plain(tostring(key) .. " is not a valid member of EditableImage")
	end

	meta.__tostring = function()
		return "EditableImage"
	end

	D.seal(meta)

	local function create(width, height)
		local made = host.userdata(meta)
		images[made] = { width = width, height = height, pixels = buffer.create(width * height * 4), version = 0 }

		return made
	end

	function methods.CreateEditableImage(_, options)
		local size = type(options) == "table" and options.Size

		if not size then
			return create(512, 512)
		end

		local width, height = floor(size.X), floor(size.Y)

		if not (width > 0 and height > 0) then
			plain("AssetService:CreateEditableImage expects size.X and size.Y to be positive")
		end

		if width > 1024 or height > 1024 then
			plain("AssetService:CreateEditableImage expects size.X and size.Y to be less than 1024")
		end

		return create(width, height)
	end

	function methods.CreateSurfaceAppearanceAsync(_, maps)
		local made = I.create("SurfaceAppearance", "SurfaceAppearance")

		for name, value in pairs(type(maps) == "table" and maps or {}) do
			nodes[made].contents = nodes[made].contents or {}
			nodes[made].contents[tostring(name) .. "Content"] = value
		end

		return made
	end

	local function holder(class, view, text)
		I.derive(class, view, function(self)
			local held = nodes[self].contents and nodes[self].contents[view]

			if held then
				return held
			end

			local id = I.raw(self, text)

			if id == nil or id == "" then
				return D.Content.none
			end

			if typeof(id) == "Content" then
				return id
			end

			return D.Content.fromUri(id)
		end, function(self, _, value)
			if typeof(value) ~= "Content" then
				plain("Unable to assign property " .. view .. ". Content expected, got " .. typeof(value))
			end

			local node = nodes[self]
			node.contents = node.contents or {}
			node.contents[view] = nil

			if value.Object then
				(self :: any)[text] = ""
				node.contents[view] = value
				I.changed(self, text, "")
			else
				(self :: any)[text] = value.Uri or ""
			end

			I.changed(self, view, value)
		end)
	end

	local views = {}

	for _, row in ipairs({
		{ "ImageLabel", "ImageContent", "Image" },
		{ "ImageButton", "ImageContent", "Image" },
		{ "ImageButton", "HoverImageContent", "HoverImage" },
		{ "ImageButton", "PressedImageContent", "PressedImage" },
		{ "ImageHandleAdornment", "ImageContent", "Image" },
		{ "MeshPart", "TextureContent", "TextureID" },
		{ "SpecialMesh", "TextureContent", "TextureId" },
		{ "ParticleEmitter", "TextureContent", "Texture" },
		{ "Beam", "TextureContent", "Texture" },
		{ "Trail", "TextureContent", "Texture" },
	}) do
		holder(row[1], row[2], row[3])
		views[row[1] .. "." .. row[3]] = views[row[1] .. "." .. row[3]] or {}
		table.insert(views[row[1] .. "." .. row[3]], row[2])
	end

	for _, name in ipairs({ "ColorMapContent", "NormalMapContent", "MetalnessMapContent", "RoughnessMapContent" }) do
		I.derive("SurfaceAppearance", name, function(self)
			return nodes[self].contents and nodes[self].contents[name] or D.Content.none
		end)
	end
	do
		local function id(self)
			return I.raw(self, "Texture") or ""
		end

		local function held(self)
			return nodes[self].contents and nodes[self].contents.Decal
		end

		local function put(self, text, content)
			local node = nodes[self]

			if id(self) == text and held(self) == content then
				return
			end

			node.props.Texture = text
			node.contents = node.contents or {}
			node.contents.Decal = content

			for _, name in ipairs({ "TextureContent", "Texture", "ColorMap", "ColorMapContent" }) do
				I.changed(self, name, text)
			end
		end

		for _, name in ipairs({ "Texture", "ColorMap" }) do
			I.derive("Decal", name, id, function(self, _, value)
				if type(value) ~= "string" and type(value) ~= "number" then
					plain("Unable to assign property " .. name .. ". string expected, got " .. typeof(value))
				end

				put(self, tostring(value), nil)
			end)
		end

		for _, name in ipairs({ "TextureContent", "ColorMapContent" }) do
			I.derive("Decal", name, function(self)
				if held(self) then
					return held(self)
				end

				return id(self) == "" and D.Content.none or D.Content.fromUri(id(self))
			end, function(self, _, value)
				if typeof(value) ~= "Content" then
					plain("Unable to assign property " .. name .. ". Content expected, got " .. typeof(value))
				end

				if value.Object then
					put(self, "", value)
				else
					put(self, value.Uri or "", nil)
				end
			end)
		end
	end

	table.insert(I.onChanging, function(instance, key)
		local node = nodes[instance]

		if node.contents then
			for _, view in ipairs(views[node.ClassName .. "." .. key] or {}) do
				if (I.raw(instance, key) or "") ~= "" then
					node.contents[view] = nil
				end
			end
		end
	end)

	table.insert(I.onClone, function(source, made)
		if nodes[source].contents then
			nodes[made].contents = table.clone(nodes[source].contents)
		end
	end)
end