return function(D, I, api, R)
	local nodes, methods, raw, store, derive = I.nodes, I.methods, I.raw, I.store, I.derive
	local v2 = D.vec2
	local SCREEN_W, SCREEN_H = 1920, 1080

	local function isa(instance, class)
		return nodes[instance].info.isa[class]
	end

	local function childOf(instance, class)
		for _, child in ipairs(nodes[instance].children) do
			if nodes[child].info.isa[class] then
				return child
			end
		end

		return nil
	end

	local function rendered(instance)
		local above = instance

		while above do
			local node = nodes[above]

			if node.info.isa.PlayerGui or node.ClassName == "CoreGui" then
				return true
			end

			above = node.Parent
		end

		return false
	end

	local function scaleOf(instance)
		local scale = childOf(instance, "UIScale")
		return scale and raw(scale, "Scale") or 1
	end

	local function guiChildren(instance, out)
		for _, child in ipairs(nodes[instance].children) do
			if isa(child, "GuiObject") then
				out[#out + 1] = child
			elseif not isa(child, "GuiBase2d") then
				guiChildren(child, out)
			end
		end

		return out
	end

	local childArea, arrange, sizeOf

	I.onCreate[#I.onCreate + 1] = function(self, class)
		if class == "UIListLayout" then
			nodes[self].props.FillDirection = D.enum("FillDirection", "Vertical")
		end
	end

	local function padded(instance, area)
		local padding = childOf(instance, "UIPadding")

		if not padding then
			return area
		end

		local function side(name, total)
			local value = raw(padding, name)
			return value.Scale * total + value.Offset * area.s
		end

		local left, right = side("PaddingLeft", area.w), side("PaddingRight", area.w)
		local top, bottom = side("PaddingTop", area.h), side("PaddingBottom", area.h)

		return {
			x = area.x + left,
			y = area.y + top,
			w = area.w - left - right,
			h = area.h - top - bottom,
			s = area.s,
			right = right,
			bottom = bottom,
			left = left,
			top = top,
		}
	end

	local function free(object, area)
		local w, h, k = sizeOf(object, area)
		local position, anchor = raw(object, "Position"), raw(object, "AnchorPoint")
		local x = area.x + position.X.Scale * area.w + position.X.Offset * area.s - anchor.X * w
		local y = area.y + position.Y.Scale * area.h + position.Y.Offset * area.s - anchor.Y * h

		return { x = x, y = y, w = w, h = h, s = area.s * k }
	end

	local function extent(instance, rect)
		local area = padded(instance, { x = 0, y = 0, w = rect.w, h = rect.h, s = rect.s })
		local w, h = 0, 0
		local layout = childOf(instance, "UIGridStyleLayout")

		if layout then
			local _, cw, ch = arrange(instance, layout, area)
			w, h = cw, ch
		else
			for _, child in ipairs(guiChildren(instance, {})) do
				if raw(child, "Visible") then
					local box = free(child, area)
					w = math.max(w, box.x + box.w - area.x)
					h = math.max(h, box.y + box.h - area.y)
				end
			end
		end

		if (isa(instance, "TextLabel") or isa(instance, "TextButton") or isa(instance, "TextBox")) and I.textBounds then
			local bounds = I.textBounds(instance, raw(instance, "TextWrapped") and area.w or math.huge)
			w, h = math.max(w, bounds.X * rect.s), math.max(h, bounds.Y * rect.s)
		end

		return w + (area.left or 0) + (area.right or 0), h + (area.top or 0) + (area.bottom or 0)
	end

	sizeOf = function(object, area)
		local size = raw(object, "Size")
		local baseW, baseH = area.w, area.h
		local relative = raw(object, "SizeConstraint")

		if relative and relative.Name == "RelativeXX" then
			baseH = baseW
		elseif relative and relative.Name == "RelativeYY" then
			baseW = baseH
		end

		local w = size.X.Scale * baseW + size.X.Offset * area.s
		local h = size.Y.Scale * baseH + size.Y.Offset * area.s
		local limits = childOf(object, "UISizeConstraint")

		if limits then
			local low, high = raw(limits, "MinSize"), raw(limits, "MaxSize")
			w = math.max(math.min(w, high.X * area.s), low.X * area.s)
			h = math.max(math.min(h, high.Y * area.s), low.Y * area.s)
		end

		local aspect = childOf(object, "UIAspectRatioConstraint")

		if aspect then
			local ratio = raw(aspect, "AspectRatio")

			if raw(aspect, "AspectType").Name == "FitWithinMaxSize" then
				local f = D.f32

				if raw(aspect, "DominantAxis").Name == "Height" then
					local fitted = f(h * ratio)

					if fitted > w then
						h = f(h * f(w / fitted))
					else
						w = fitted
					end
				else
					local fitted = f(w / ratio)

					if fitted > h then
						w = f(w * f(h / fitted))
					else
						h = fitted
					end
				end
			else
				local parent = nodes[object].Parent

				if not parent or not isa(parent, "GuiBase2d") then
					w, h = 0, 0
				elseif raw(aspect, "DominantAxis").Name == "Height" then
					w = h * ratio
				else
					h = w / ratio
				end
			end
		end

		local automatic = raw(object, "AutomaticSize")

		if automatic and automatic.Name ~= "None" then
			local ew, eh = extent(object, { w = w, h = h, s = area.s })

			if automatic.Name ~= "Y" then
				w = math.max(w, ew)
			end

			if automatic.Name ~= "X" then
				h = math.max(h, eh)
			end
		end

		local k = scaleOf(object)
		return w * k, h * k, k
	end

	local function aligned(alignment, space, used)
		if alignment == "Center" then
			return (space - used) / 2
		elseif alignment == "Right" or alignment == "Bottom" then
			return space - used
		end

		return 0
	end

	local function ordered(owner, layout)
		local items = {}

		for index, child in ipairs(guiChildren(owner, {})) do
			if raw(child, "Visible") then
				items[#items + 1] = { object = child, index = index }
			end
		end

		local sort = raw(layout, "SortOrder").Name

		table.sort(items, function(a, b)
			local x, y

			if sort == "LayoutOrder" then
				x, y = raw(a.object, "LayoutOrder"), raw(b.object, "LayoutOrder")
			elseif sort == "Name" then
				x, y = nodes[a.object].Name, nodes[b.object].Name
			end

			if x ~= y then
				return x < y
			end

			return a.index < b.index
		end)

		return items
	end

	local function grid(layout, items, area, placed)
		local cell, gap = raw(layout, "CellSize"), raw(layout, "CellPadding")
		local cw, ch = cell.X.Scale * area.w + cell.X.Offset * area.s, cell.Y.Scale * area.h + cell.Y.Offset * area.s
		local gx, gy = gap.X.Scale * area.w + gap.X.Offset * area.s, gap.Y.Scale * area.h + gap.Y.Offset * area.s
		local across = raw(layout, "FillDirection").Name == "Horizontal"
		local space, step, pad = area.w, cw, gx

		if not across then
			space, step, pad = area.h, ch, gy
		end

		local per = step + pad > 0 and math.max(1, math.floor((space + pad) / (step + pad) + 1e-4)) or 1
		local most = raw(layout, "FillDirectionMaxCells")

		if most > 0 then
			per = math.min(per, most)
		end

		local n = #items
		local first, lines = math.min(n, per), math.ceil(n / per)
		local columns, rows = first, lines

		if not across then
			columns, rows = lines, first
		end

		local width = columns > 0 and columns * cw + (columns - 1) * gx or 0
		local height = rows > 0 and rows * ch + (rows - 1) * gy or 0
		local left = area.x + aligned(raw(layout, "HorizontalAlignment").Name, area.w, width)
		local top = area.y + aligned(raw(layout, "VerticalAlignment").Name, area.h, height)
		local corner = raw(layout, "StartCorner").Name

		for i, item in ipairs(items) do
			local a, b = (i - 1) % per, math.floor((i - 1) / per)
			local column, row = a, b

			if not across then
				column, row = b, a
			end

			if corner == "TopRight" or corner == "BottomRight" then
				column = columns - 1 - column
			end

			if corner == "BottomLeft" or corner == "BottomRight" then
				row = rows - 1 - row
			end

			placed[item.object] = {
				x = left + column * (cw + gx),
				y = top + row * (ch + gy),
				w = cw,
				h = ch,
				s = area.s * scaleOf(item.object),
			}
		end

		return placed, width, height, { columns = columns, rows = rows, cw = cw, ch = ch }
	end

	local function list(layout, items, area, placed)
		local vertical = raw(layout, "FillDirection").Name == "Vertical"
		local space, other = area.w, area.h

		if vertical then
			space, other = area.h, area.w
		end

		local padding = raw(layout, "Padding")
		local gap = padding.Scale * space + padding.Offset * area.s
		local wraps = raw(layout, "Wraps")
		local lines = {}
		local line

		for _, item in ipairs(items) do
			local w, h, k = sizeOf(item.object, area)
			item.w, item.h, item.k = w, h, k
			item.main, item.cross = vertical and h or w, vertical and w or h

			if wraps then
				item.main = math.max(item.main, 0)
			end

			if not line or (wraps and line.main + gap + item.main > space + 1e-4) then
				line = { items = {}, main = -gap, cross = 0 }
				lines[#lines + 1] = line
			end

			line.items[#line.items + 1] = item
			line.main += gap + item.main
			line.cross = math.max(line.cross, item.cross)
		end

		local longest, thickness = #lines > 0 and -math.huge or 0, 0

		for i, each in ipairs(lines) do
			longest = math.max(longest, each.main)
			thickness += each.cross + (i > 1 and gap or 0)
		end

		local horizontalAlignment, verticalAlignment =
			raw(layout, "HorizontalAlignment").Name, raw(layout, "VerticalAlignment").Name

		local mainAlignment, crossAlignment = horizontalAlignment, verticalAlignment

		if vertical then
			mainAlignment, crossAlignment = verticalAlignment, horizontalAlignment
		end

		local across = #lines > 1 and aligned(crossAlignment, other, thickness) or 0

		for _, each in ipairs(lines) do
			local along = aligned(mainAlignment, space, each.main)
			local room = #lines > 1 and each.cross or other

			for _, item in ipairs(each.items) do
				local cross = across + aligned(crossAlignment, room, item.cross)
				local x, y = along, cross

				if vertical then
					x, y = cross, along
				end

				placed[item.object] = { x = area.x + x, y = area.y + y, w = item.w, h = item.h, s = area.s * item.k }
				along += item.main + gap
			end

			across += each.cross + gap
		end

		if vertical then
			return placed, thickness, longest
		end

		return placed, longest, thickness
	end

	local function measureTable(owner, layout, area)
		local rows, widths = ordered(owner, layout), {}

		for _, row in ipairs(rows) do
			local own = raw(row.object, "Size")
			row.cells = ordered(row.object, layout)
			row.height = #row.cells == 0 and own.Y.Scale * area.h + own.Y.Offset * area.s or 0

			for column, cell in ipairs(row.cells) do
				local size = raw(cell.object, "Size")
				widths[column] = math.max(widths[column] or 0, size.X.Scale * area.w + size.X.Offset * area.s)
				row.height = math.max(row.height, size.Y.Scale * area.h + size.Y.Offset * area.s)
			end

			if #row.cells == 0 then
				widths[1] = math.max(widths[1] or 0, own.X.Scale * area.w + own.X.Offset * area.s)
			end
		end

		return rows, widths
	end

	local function tableRows(owner, layout, area, placed)
		local rows, widths = measureTable(owner, layout, area)
		local width, top = 0, area.y

		for _, w in ipairs(widths) do
			width += w
		end

		for _, row in ipairs(rows) do
			placed[row.object] = { x = area.x, y = top, w = width, h = row.height, s = area.s }
			top += row.height
		end

		return placed, width, top - area.y
	end

	local function tableCells(row, layout, area, rect)
		local rows, widths = measureTable(nodes[row].Parent, layout, area)
		local placed = {}

		for _, entry in ipairs(rows) do
			if entry.object == row then
				local left = rect.x

				for column, cell in ipairs(entry.cells) do
					placed[cell.object] = { x = left, y = rect.y, w = widths[column], h = entry.height, s = rect.s }
					left += widths[column]
				end
			end
		end

		return placed
	end

	arrange = function(owner, layout, area)
		local items = ordered(owner, layout)

		if isa(layout, "UIGridLayout") then
			return grid(layout, items, area, {})
		elseif isa(layout, "UIListLayout") then
			return list(layout, items, area, {})
		elseif isa(layout, "UITableLayout") then
			return tableRows(owner, layout, area, {})
		end

		return {}, 0, 0
	end

	local function scrolling(frame, rect)
		local canvas = raw(frame, "CanvasSize")
		local w = math.max(canvas.X.Scale * rect.w + canvas.X.Offset * rect.s, rect.w)
		local h = math.max(canvas.Y.Scale * rect.h + canvas.Y.Offset * rect.s, rect.h)
		local automatic = raw(frame, "AutomaticCanvasSize").Name

		if automatic ~= "None" then
			local ew, eh = extent(frame, { w = w, h = h, s = rect.s })

			if automatic ~= "Y" then
				w = math.max(w, ew)
			end

			if automatic ~= "X" then
				h = math.max(h, eh)
			end
		end

		local bar = raw(frame, "ScrollBarThickness")
		bar = bar > 0 and bar + 1 or 0
		local direction = raw(frame, "ScrollingDirection").Name
		local vertical = h > rect.h and direction ~= "X"
		local horizontal = w > rect.w and direction ~= "Y"
		local windowW = rect.w - (vertical and bar or 0)
		local windowH = rect.h - (horizontal and bar or 0)
		local at = nodes[frame].props.CanvasPosition or v2(0, 0)
		local x = math.clamp(at.X, 0, horizontal and math.max(w - windowW, 0) or 0)
		local y = math.clamp(at.Y, 0, vertical and math.max(h - windowH, 0) or 0)

		if (x ~= at.X or y ~= at.Y) and rendered(frame) then
			nodes[frame].props.CanvasPosition = v2(x, y)
		end

		return w, h, windowW, windowH, x, y
	end

	childArea = function(instance, rect)
		local area = { x = rect.x, y = rect.y, w = rect.w, h = rect.h, s = rect.s }

		if isa(instance, "ScrollingFrame") then
			local w, h, _, _, x, y = scrolling(instance, rect)
			area.x, area.y, area.w, area.h = rect.x - x, rect.y - y, w, h
		end

		return padded(instance, area)
	end

	local function guiParent(instance)
		local above = nodes[instance].Parent

		while above do
			if isa(above, "GuiBase2d") then
				return above
			end

			if isa(above, "PlayerGui") or isa(above, "ServiceProvider") then
				return nil
			end

			above = nodes[above].Parent
		end

		return nil
	end

	local function rectOf(instance)
		local node = nodes[instance]
		local class = node.info.isa

		if class.ScreenGui then
			local s = scaleOf(instance)

			if not rendered(instance) then
				return { x = 0, y = 0, w = 800, h = 600, s = s }
			end

			local insets = raw(instance, "ScreenInsets")

			if
				raw(instance, "IgnoreGuiInset")
				or (insets and (insets.Name == "None" or insets.Name == "DeviceSafeInsets"))
			then
				return { x = 0, y = -I.inset, w = SCREEN_W, h = SCREEN_H, s = s }
			end

			return { x = 0, y = 0, w = SCREEN_W, h = SCREEN_H - I.inset, s = s }
		end

		if class.SurfaceGui then
			local canvas = raw(instance, "CanvasSize")
			return { x = 0, y = 0, w = canvas.X, h = canvas.Y, s = scaleOf(instance) }
		end

		if class.BillboardGui then
			local size = raw(instance, "Size")

			return {
				x = 0,
				y = 0,
				w = size.X.Offset + size.X.Scale * 50,
				h = size.Y.Offset + size.Y.Scale * 50,
				s = scaleOf(instance),
			}
		end

		if not class.GuiObject then
			return { x = 0, y = 0, w = 0, h = 0, s = 1 }
		end

		local parent = guiParent(instance)

		if not parent then
			return free(instance, { x = 0, y = 0, w = 0, h = 0, s = 1 })
		end

		local area = childArea(parent, rectOf(parent))
		local above = nodes[parent].Parent
		local outer = above and childOf(above, "UITableLayout")

		if outer and not childOf(parent, "UIGridStyleLayout") then
			local cells = tableCells(parent, outer, childArea(above, rectOf(above)), rectOf(parent))

			if cells[instance] then
				return cells[instance]
			end
		end

		local layout = childOf(parent, "UIGridStyleLayout")

		if layout and raw(instance, "Visible") then
			local placed = arrange(parent, layout, area)

			if placed[instance] then
				return placed[instance]
			end
		end

		return free(instance, area)
	end

	local function frameOf(instance)
		local rect = rectOf(instance)
		return v2(rect.x, rect.y), v2(rect.w, rect.h)
	end

	I.guiFrame = frameOf

	local function describe(instance)
		local size = raw(instance, "Size")
		local text = string.format("S=%g,%g,%g,%g", size.X.Scale, size.X.Offset, size.Y.Scale, size.Y.Offset)

		for _, child in ipairs(nodes[instance].children) do
			local class = nodes[child].ClassName

			if class == "UIAspectRatioConstraint" then
				text ..= string.format(
					" A=%.17g,%s,%s",
					raw(child, "AspectRatio"),
					raw(child, "AspectType").Name,
					raw(child, "DominantAxis").Name
				)
			elseif class == "UISizeConstraint" then
				local low, high = raw(child, "MinSize"), raw(child, "MaxSize")
				text ..= string.format(" C=%g,%g,%g,%g", low.X, low.Y, high.X, high.Y)
			end
		end

		return text
	end

	local SERIAL = {
		Frame = { "Size", "Position", "AnchorPoint", "AutomaticSize", "LayoutOrder", "SizeConstraint", "Visible" },
		UIListLayout = {
			"FillDirection",
			"Wraps",
			"Padding",
			"SortOrder",
			"HorizontalAlignment",
			"VerticalAlignment",
			"ItemLineAlignment",
		},
		UIAspectRatioConstraint = { "AspectRatio", "AspectType", "DominantAxis" },
		UISizeConstraint = { "MinSize", "MaxSize" },
		UIPadding = { "PaddingLeft", "PaddingRight", "PaddingTop", "PaddingBottom" },
		UIScale = { "Scale" },
	}

	local function lit(value)
		local kind = typeof(value)

		if kind == "UDim2" then
			return string.format(
				"UDim2.new(%.9g,%.9g,%.9g,%.9g)",
				value.X.Scale,
				value.X.Offset,
				value.Y.Scale,
				value.Y.Offset
			)
		elseif kind == "UDim" then
			return string.format("UDim.new(%.9g,%.9g)", value.Scale, value.Offset)
		elseif kind == "Vector2" then
			return string.format("Vector2.new(%.9g,%.9g)", value.X, value.Y)
		elseif kind == "EnumItem" then
			return string.format("Enum.%s.%s", tostring(value.EnumType), value.Name)
		elseif kind == "number" then
			return string.format("%.17g", value)
		end

		return tostring(value)
	end

	local function serialize(instance)
		local class = nodes[instance].ClassName
		local props = {}

		for _, name in ipairs(SERIAL[class] or {}) do
			local value = raw(instance, name)

			if value ~= nil then
				props[#props + 1] = string.format("%s=%s", name, lit(value))
			end
		end

		local kids = {}

		for _, child in ipairs(nodes[instance].children) do
			if SERIAL[nodes[child].ClassName] then
				kids[#kids + 1] = serialize(child)
			end
		end

		return string.format("{c=%q,p={%s},k={%s}}", class, table.concat(props, ","), table.concat(kids, ","))
	end

	function I.absoluteSize(instance)
		local rect = rectOf(instance)

		if R.logGui and nodes[instance].ClassName == "Frame" then
			host.write(string.format("GUITREE size %s %s", serialize(instance), tostring(v2(rect.w, rect.h))))
		end

		return v2(rect.w, rect.h)
	end

	derive("GuiBase2d", "AbsoluteSize", I.absoluteSize)

	derive("GuiBase2d", "AbsolutePosition", function(self)
		local rect = rectOf(self)
		return v2(rect.x, rect.y)
	end)

	local function laid(layout)
		local owner = nodes[layout].Parent

		if not owner or not isa(owner, "GuiBase2d") then
			return 0, 0, nil
		end

		local _, w, h, cells = arrange(owner, layout, childArea(owner, rectOf(owner)))
		return w, h, cells
	end

	derive("UIGridStyleLayout", "AbsoluteContentSize", function(self)
		local w, h = laid(self)

		if R.logGui then
			local owner = nodes[self].Parent
			host.write(string.format("GUITREE list %s %s", owner and serialize(owner) or "nil", tostring(v2(w, h))))
		end

		return v2(w, h)
	end)

	derive("UIGridLayout", "AbsoluteCellCount", function(self)
		local _, _, cells = laid(self)
		return cells and v2(cells.columns, cells.rows) or v2(0, 0)
	end)

	derive("UIGridLayout", "AbsoluteCellSize", function(self)
		local _, _, cells = laid(self)

		if cells then
			return v2(cells.cw, cells.ch)
		end

		local cell = raw(self, "CellSize")
		return v2(cell.X.Offset, cell.Y.Offset)
	end)

	function methods.ApplyLayout() end

	derive("ScrollingFrame", "AbsoluteCanvasSize", function(self)
		local w, h = scrolling(self, rectOf(self))
		return v2(w, h)
	end)

	derive("ScrollingFrame", "AbsoluteWindowSize", function(self)
		local _, _, w, h = scrolling(self, rectOf(self))
		return v2(w, h)
	end)

	derive("ScrollingFrame", "CanvasPosition", function(self)
		if not rendered(self) then
			return nodes[self].props.CanvasPosition or v2(0, 0)
		end

		local _, _, _, _, x, y = scrolling(self, rectOf(self))
		return v2(x, y)
	end, function(self, _, value)
		if rendered(self) then
			local before = nodes[self].props.CanvasPosition
			nodes[self].props.CanvasPosition = value
			local _, _, _, _, x, y = scrolling(self, rectOf(self))
			nodes[self].props.CanvasPosition = before
			value = v2(x, y)
		end

		if I.toldLayout then
			I.toldLayout(self, "CanvasPosition", value)
		end

		store(self, "CanvasPosition", value)
	end)

	local WATCHABLE = {
		AbsoluteSize = true,
		AbsolutePosition = true,
		AbsoluteContentSize = true,
		AbsoluteWindowSize = true,
		AbsoluteCanvasSize = true,
		AbsoluteCellCount = true,
		AbsoluteCellSize = true,
		TextBounds = true,
		CanvasPosition = true,
	}

	local watched, count = setmetatable({}, { __mode = "k" }), 0

	function I.watchLayout(instance, name)
		if not WATCHABLE[name] then
			return
		end

		local entry = watched[instance]

		if not entry then
			count += 1
			entry = { order = count, names = {}, values = {} }
			watched[instance] = entry
		end

		if entry.values[name] == nil then
			local ok, value = pcall(function()
				return instance[name]
			end)

			if ok then
				table.insert(entry.names, name)

				if name ~= "CanvasPosition" and not rendered(instance) then
					value = v2(0, 0)
				end

				entry.values[name] = value
			end
		end
	end

	function I.toldLayout(instance, name, value)
		local entry = watched[instance]

		if entry and entry.values[name] ~= nil then
			entry.values[name] = value
		end
	end

	function R.layout()
		if count == 0 then
			return false
		end

		local moved = false
		local due = {}

		for instance, entry in pairs(watched) do
			due[#due + 1] = { instance, entry }
		end

		table.sort(due, function(a, b)
			return a[2].order < b[2].order
		end)

		for _, item in ipairs(due) do
			local instance, entry = item[1], item[2]

			if not nodes[instance].locked and rendered(instance) then
				for _, name in ipairs(entry.names) do
					local ok, value = pcall(function()
						return instance[name]
					end)

					if ok and value ~= entry.values[name] then
						entry.values[name] = value
						moved = true
						I.changed(instance, name, value)
					end
				end
			end
		end

		return moved
	end
end