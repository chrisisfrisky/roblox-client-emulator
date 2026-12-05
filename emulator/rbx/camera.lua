return function(D, I, api, R)
	local v3, f32 = D.v3, D.f32
	local nodes, methods, raw, store, derive = I.nodes, I.methods, I.raw, I.store, I.derive
	local INSET = 58
	local mouseAt = D.vec2(960, 540)

	local function current(camera)
		local workspace = I.service("Workspace")
		return raw(workspace, "CurrentCamera") == camera
	end

	local function viewport(camera)
		if current(camera) then
			return 1920, 1080, f32(0.1), INSET
		end

		return 1, 1, 0.5, 0
	end

	derive("Camera", "ViewportSize", function(self)
		local w, h = viewport(self)
		return D.vec2(w, h)
	end)

	derive("Camera", "NearPlaneZ", function(self)
		local _, _, near = viewport(self)
		return -near
	end)

	local PI = f32(math.pi)

	local function toRadians(degrees)
		return f32(f32(degrees * PI) / 180)
	end

	local function toDegrees(radians)
		return f32(f32(radians * 180) / PI)
	end

	local function aspect(camera)
		local w, h = viewport(camera)
		return f32(w / h)
	end

	local function radiansOf(camera)
		return nodes[camera].fovRadians or toRadians(raw(camera, "FieldOfView") or 70)
	end

	local function tangents(camera)
		local t = f32(math.tan(f32(radiansOf(camera) / 2)))
		return t, f32(t * aspect(camera))
	end

	local function diagonal(camera)
		local t, th = tangents(camera)
		return toDegrees(f32(2 * f32(math.atan(f32(f32(t * t) + f32(th * th))))))
	end

	local function maxAxis(camera)
		local t, th = tangents(camera)

		if th <= t then
			return toDegrees(radiansOf(camera))
		end

		return toDegrees(f32(2 * f32(math.atan(th))))
	end

	local function setView(camera, first, radians)
		local clamped = math.clamp(radians, toRadians(1), toRadians(120))
		local fov = toDegrees(clamped)

		if fov == raw(camera, "FieldOfView") then
			return
		end

		nodes[camera].fovRadians = clamped

		if first then
			I.changed(camera, first)
		end

		nodes[camera].props.FieldOfView = fov
		I.changed(camera, "FieldOfView")

		for _, name in ipairs({ "DiagonalFieldOfView", "MaxAxisFieldOfView" }) do
			if name ~= first then
				I.changed(camera, name)
			end
		end
	end

	derive("Camera", "FieldOfView", function(self)
		return raw(self, "FieldOfView")
	end, function(self, _, value)
		if value == value then
			setView(self, nil, toRadians(math.clamp(value, 1, 120)))
		end
	end)

	derive("Camera", "DiagonalFieldOfView", diagonal, function(self, _, value)
		if value ~= value then
			return
		end

		local a = aspect(self)
		local squared = f32(f32(math.tan(f32(toRadians(value) / 2))) / f32(1 + f32(a * a)))
		setView(self, "DiagonalFieldOfView", f32(2 * f32(math.atan(f32(math.sqrt(squared))))))
	end)

	derive("Camera", "MaxAxisFieldOfView", maxAxis, function(self, _, value)
		if value ~= value then
			return
		end

		local t = f32(f32(math.tan(f32(toRadians(value) / 2))) / math.max(aspect(self), 1))
		setView(self, "MaxAxisFieldOfView", f32(2 * f32(math.atan(t))))
	end)

	derive("Camera", "CFrame", function(self)
		return raw(self, "CFrame")
	end, function(self, _, value)
		local parts = { value:GetComponents() }

		for i, v in ipairs(parts) do
			if v ~= v or math.abs(v) == math.huge or (i > 3 and math.abs(v) >= f32(1.2)) then
				return
			end
		end

		if raw(self, "CFrame") ~= value then
			store(self, "CFrame", value)
			I.changed(self, "CoordinateFrame", value)
		end
	end)

	derive("Camera", "CoordinateFrame", function(self)
		return raw(self, "CFrame")
	end, function(self, _, value)
		self.CFrame = value
	end)

	local function inWorkspace(instance, workspace)
		local above = nodes[instance].Parent

		while above do
			if above == workspace then
				return true
			end

			above = nodes[above].Parent
		end

		return false
	end

	derive("Workspace", "CurrentCamera", function(self)
		return raw(self, "CurrentCamera")
	end, function(self, _, value)
		if raw(self, "CurrentCamera") == value then
			return
		end

		store(self, "CurrentCamera", value)

		if value ~= nil then
			for _, child in ipairs(table.clone(nodes[self].children)) do
				if child ~= value and nodes[child].ClassName == "Camera" then
					child.Parent = nil
				end
			end
		end
	end)

	R.afterSimulation[#R.afterSimulation + 1] = function()
		local workspace = I.service("Workspace")
		local camera = raw(workspace, "CurrentCamera")

		if camera ~= nil and inWorkspace(camera, workspace) then
			return
		end

		for _, child in ipairs(nodes[workspace].children) do
			if nodes[child].ClassName == "Camera" then
				workspace.CurrentCamera = child
				return
			end
		end

		local made = I.create("Camera", "Camera", nil)
		made.Parent = workspace
		workspace.CurrentCamera = made
	end

	local function view(camera)
		local cf = raw(camera, "CFrame") or D.CFrame.new()
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()
		local degrees = raw(camera, "FieldOfView") or 70
		local tangent = f32(math.tan(f32(f32(f32(degrees * f32(math.pi)) / 180) / 2)))
		local width, height, near, inset = viewport(camera)

		return {
			position = { x, y, z },
			right = { r00, r10, r20 },
			up = { r01, r11, r21 },
			back = { r02, r12, r22 },
			tangent = tangent,
			width = width,
			height = height,
			near = near,
			inset = inset,
		}
	end

	local function project(camera, point)
		local seen = view(camera)
		local c = seen.position
		local f = f32(1 / seen.tangent)
		local sx = f32(f / f32(seen.width / seen.height))

		local function row(axis, scale)
			local shift = -f32(f32(f32(axis[1] * c[1]) + f32(axis[2] * c[2])) + f32(axis[3] * c[3]))
			return { f32(scale * axis[1]), f32(scale * axis[2]), f32(scale * axis[3]), f32(scale * shift) }
		end

		local m0, m1, m3 = row(seen.right, sx), row(seen.up, f), row(seen.back, -1)

		local function dot(r)
			return f32(f32(f32(f32(r[1] * point.X) + f32(r[2] * point.Y)) + f32(r[3] * point.Z)) + r[4])
		end

		local cx, cy, cw = dot(m0), dot(m1), dot(m3)
		local iw = f32(1 / cw)
		local x = f32(f32(f32(f32(cx * iw) * 0.5) + 0.5) * seen.width)
		local y = f32(f32(0.5 - f32(f32(cy * iw) * 0.5)) * seen.height)
		local visible = cw > 0 and x >= 0 and x <= seen.width and y >= 0 and y <= seen.height

		return v3(x, y, cw), visible, seen.inset
	end

	local function ray(camera, x, y, depth)
		local seen = view(camera)
		local focal = f32(f32(seen.height * 0.5) / seen.tangent)
		local lx = f32(f32(x - f32(seen.width * 0.5)) / focal)
		local ly = f32(f32(f32(seen.height * 0.5) - y) / focal)
		local length = f32(math.sqrt(f32(f32(f32(lx * lx) + f32(ly * ly)) + 1)))
		local ux, uy, uz = f32(lx / length), f32(ly / length), f32(-1 / length)

		local function turned(i)
			return f32(f32(f32(seen.right[i] * ux) + f32(seen.up[i] * uy)) + f32(seen.back[i] * uz))
		end

		local direction = v3(turned(1), turned(2), turned(3))
		local along = f32(f32(seen.near / f32(0 - uz)) + depth)
		local c = seen.position

		local origin = v3(
			f32(c[1] + f32(direction.X * along)),
			f32(c[2] + f32(direction.Y * along)),
			f32(c[3] + f32(direction.Z * along))
		)

		return D.Ray.new(origin, direction), seen.inset
	end

	function methods.WorldToViewportPoint(self, point)
		local at, visible = project(self, point)
		return at, visible
	end

	function methods.WorldToScreenPoint(self, point)
		local at, visible, inset = project(self, point)
		return v3(at.X, f32(at.Y - inset), at.Z), visible
	end

	function methods.ViewportPointToRay(self, x, y, depth)
		return (ray(self, f32(x or 0), f32(y or 0), f32(depth or 0)))
	end

	function methods.ScreenPointToRay(self, x, y, depth)
		local _, _, _, inset = viewport(self)
		return (ray(self, f32(x or 0), f32((y or 0) + inset), f32(depth or 0)))
	end

	local function int(value, at)
		if value == nil then
			error("Argument " .. at .. " missing or nil", 0)
		end

		local number = type(value) == "boolean" and (value and 1 or 0) or tonumber(value)

		if not number then
			error("Unable to cast " .. I.arguments.castName(value) .. " to int", 0)
		end

		local rounded = number >= 0 and math.floor(number + 0.5) or -math.floor(-number + 0.5)

		if rounded ~= rounded or rounded < -2147483648 or rounded > 2147483647 then
			return -2147483648
		end

		return rounded
	end

	local function round(x)
		return x >= 0 and math.floor(x + 0.5) or -math.floor(-x + 0.5)
	end

	local function orbit(camera, tilting, turn)
		local frame, focus = raw(camera, "CFrame") or D.CFrame.new(), (raw(camera, "Focus") or D.CFrame.new()).Position
		local look = frame.LookVector
		local distance = (frame.Position - focus).Magnitude

		if distance == 0 then
			distance = 1
		end

		local before = math.asin(math.clamp(look.Y, -1, 1))
		local yaw, pitch = turn(math.atan2(0 - look.X, 0 - look.Z), before)

		if tilting and pitch == before then
			return false
		end

		local aim = v3(-math.sin(yaw) * math.cos(pitch), math.sin(pitch), -math.cos(yaw) * math.cos(pitch))
		local up = math.abs(aim.Y) > 0.99 and v3(1, 0, 0) or v3(0, 1, 0)
		local z = -aim.Unit
		local x = -(z:Cross((up - aim * aim:Dot(up)).Unit)).Unit
		local y = z:Cross(x)

		local function snap(n)
			return math.abs(n) < 1e-6 and 0 or n
		end

		camera.CFrame = D.CFrame.fromMatrix(
			focus + z * distance,
			v3(snap(x.X), snap(x.Y), snap(x.Z)),
			v3(snap(y.X), snap(y.Y), snap(y.Z)),
			v3(snap(z.X), snap(z.Y), snap(z.Z))
		)

		return pitch ~= before
	end

	function methods.PanUnits(self, units)
		units = int(units, 1)

		orbit(self, false, function(yaw, pitch)
			local step = f32(math.pi / 4)
			return f32(f32(round(f32(f32(yaw) / step)) * step) - f32(f32(units) * step)), pitch
		end)
	end

	function methods.TiltUnits(self, units)
		units = int(units, 1)

		return orbit(self, true, function(yaw, pitch)
			local step, limit = math.pi / 18, 81 * math.pi / 180
			return yaw, math.clamp(round(pitch / step) * step + units * step, -limit, limit)
		end)
	end

	function methods.ZoomToExtents(self, center, size)
		if typeof(size) ~= "Vector3" then
			error(
				size == nil and "Argument 2 missing or nil"
					or "Unable to cast " .. I.arguments.castName(size) .. " to Vector3",
				0
			)
		end

		if typeof(center) ~= "CFrame" then
			error(
				center == nil and "Argument 1 missing or nil"
					or "Unable to cast " .. I.arguments.castName(center) .. " to CoordinateFrame",
				0
			)
		end

		R.emit("ZoomToExtents " .. tostring(size))
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = center:GetComponents()
		local hx, hy, hz = size.X * 0.5, size.Y * 0.5, size.Z * 0.5
		local middle, extent = {}, {}

		for axis, row in ipairs({ { r00, r01, r02, x }, { r10, r11, r12, y }, { r20, r21, r22, z } }) do
			local reach = f32(f32(math.abs(row[1]) * hx + math.abs(row[2]) * hy) + math.abs(row[3]) * hz)
			local low, high = f32(row[4] - reach), f32(row[4] + reach)
			middle[axis], extent[axis] = f32(f32(low + high) * 0.5), f32(f32(high - low) * 0.5)
		end

		local radius = f32(math.sqrt(extent[1] ^ 2 + extent[2] ^ 2 + extent[3] ^ 2))

		local largest = math.max(math.abs(extent[1]), math.abs(extent[2]), math.abs(extent[3]))

		if largest < math.huge and f32(largest * largest) == math.huge then
			return
		end

		if radius < 0.5 then
			radius = 0.5
		end

		local radians = radiansOf(self)
		local w, h = viewport(self)
		local horizontal = math.atan(math.tan(radians * 0.5) * (w / h))
		local distance = radius / math.sin(math.max(horizontal, radians * 0.5))
		local frame = raw(self, "CFrame") or D.CFrame.new()
		local at = v3(middle[1], middle[2], middle[3])
		self.CFrame = frame.Rotation + (at - frame.LookVector * distance)
		self.Focus = D.CFrame.new(at)
	end

	local tweens = setmetatable({}, { __mode = "k" })

	function methods.Interpolate(self, goal, focus, duration)
		if duration == nil then
			error("Argument 3 missing or nil", 0)
		end

		if type(duration) ~= "number" and not tonumber(duration) then
			error("Unable to cast " .. I.arguments.castName(duration) .. " to float", 0)
		end

		for at, value in ipairs({ goal, focus }) do
			if typeof(value) ~= "CFrame" then
				error(
					value == nil and "Argument " .. at .. " missing or nil"
						or "Unable to cast " .. I.arguments.castName(value) .. " to CoordinateFrame",
					0
				)
			end
		end

		duration = tonumber(duration)

		if duration <= 0 then
			error("Interpolation time must be positive.", 0)
		end

		if raw(self, "CameraType").Name ~= "Scriptable" then
			error("Attempted to use interpolation with a camera mode other than scriptable.", 0)
		end

		R.emit("Camera:Interpolate " .. R.show(goal))
		local token = {}
		tweens[self] = token

		R.after(duration, function()
			if tweens[self] == token then
				tweens[self] = nil
				self.CFrame = goal
				self.Focus = focus
				I.raise(self, "InterpolationFinished")
			end
		end)
	end

	table.insert(I.onChanged, function(instance, key)
		local token = key == "Focus" and tweens[instance]

		if token then
			local ending = {}
			tweens[instance] = ending

			R.after(0, function()
				if tweens[instance] == ending then
					tweens[instance] = nil
					I.raise(instance, "InterpolationFinished")
				end
			end)
		end
	end)

	function methods.GetRenderCFrame(self)
		return raw(self, "CFrame")
	end

	function methods.GetRoll(self)
		return nodes[self].roll or 0
	end

	function methods.SetRoll(self, roll)
		nodes[self].roll = f32(roll)
	end

	local followed = setmetatable({}, { __mode = "k" })
	local follows = { Custom = true, Follow = true, Track = true, Attach = true }

	function R.followCamera()
		local camera = raw(I.service("Workspace"), "CurrentCamera")

		if not camera then
			return
		end

		local subject, kind = raw(camera, "CameraSubject"), raw(camera, "CameraType")

		if not subject or not kind or not follows[kind.Name] or nodes[subject].locked then
			followed[camera] = nil
			return
		end

		local at, offset
		local node = nodes[subject]

		if node.info.isa.Humanoid then
			local root = subject.RootPart

			if root then
				local cf = raw(root, "CFrame") or D.CFrame.new()
				at, offset = cf.Position, raw(subject, "CameraOffset") or v3(0, 0, 0)
			end
		elseif node.info.isa.BasePart then
			at, offset = (raw(subject, "CFrame") or D.CFrame.new()).Position, v3(0, 0, 0)
		end

		if not at then
			return
		end

		local focus = at + offset + v3(0, 1.5, 0)
		local last = followed[camera]
		followed[camera] = { subject = subject, focus = focus }

		if last and last.subject == subject and last.focus ~= focus then
			local frame = raw(camera, "CFrame") or D.CFrame.new()
			nodes[camera].props.CFrame = frame + (focus - last.focus)
			nodes[camera].props.Focus = D.CFrame.new(focus)
		end
	end

	local function mouseRay()
		local camera = raw(I.service("Workspace"), "CurrentCamera")

		if not camera then
			return D.Ray.new(D.v3(0, 0, 0), D.v3(0, 0, -1))
		end

		return (ray(camera, mouseAt.X, mouseAt.Y, 0))
	end

	local function mouseHit(self)
		local aim = mouseRay()
		local params = D.RaycastParams.new()
		local ignored = { I.localPlayer.Character }
		local filter = nodes[self].filter

		if filter then
			ignored[#ignored + 1] = filter
		end

		for part in pairs(I.unindexed or {}) do
			ignored[#ignored + 1] = part
		end

		params.FilterDescendantsInstances = ignored
		local direction = aim.Direction * 1000

		return aim,
			(I.rawRaycast or methods.Raycast)(I.service("Workspace"), aim.Origin, direction, params),
			aim.Origin + direction
	end

	derive("Mouse", "X", function()
		return mouseAt.X
	end)

	derive("Mouse", "Y", function()
		return mouseAt.Y - INSET
	end)

	derive("Mouse", "ViewSizeX", function()
		return 1920
	end)

	derive("Mouse", "ViewSizeY", function()
		return 1080 - INSET
	end)

	derive("Mouse", "UnitRay", function()
		return mouseRay()
	end)

	derive("Mouse", "Origin", function()
		local aim = mouseRay()
		return D.CFrame.lookAt(aim.Origin, aim.Origin + aim.Direction)
	end)

	derive("Mouse", "Hit", function(self)
		local aim, result, far = mouseHit(self)
		local position = result and result.Position or far

		return D.CFrame.lookAt(position, position + aim.Direction)
	end)

	derive("Mouse", "Target", function(self)
		local _, result = mouseHit(self)
		return result and result.Instance or nil
	end)

	derive("Mouse", "TargetSurface", function(self)
		local _, result = mouseHit(self)

		if not result then
			return D.enum("NormalId", "Right")
		end

		local n = result.Instance.CFrame:VectorToObjectSpace(result.Normal)
		local ax, ay, az = math.abs(n.X), math.abs(n.Y), math.abs(n.Z)
		local name

		if ax >= ay and ax >= az then
			name = n.X > 0 and "Right" or "Left"
		elseif ay >= az then
			name = n.Y > 0 and "Top" or "Bottom"
		else
			name = n.Z > 0 and "Back" or "Front"
		end

		return D.enum("NormalId", name)
	end)

	derive("Mouse", "TargetFilter", function(self)
		return nodes[self].filter
	end, function(self, _, value)
		nodes[self].filter = value
	end)

	derive("Mouse", "Icon", function(self)
		return nodes[self].icon or ""
	end, function(self, _, value)
		nodes[self].icon = value
	end)

	local mouse

	function methods.GetMouse()
		if not mouse then
			mouse = I.create("PlayerMouse", "Instance")
			I.mouseObject = mouse
		end

		return mouse
	end

	function methods.GetMouseLocation()
		return mouseAt
	end

	I.inset = INSET

	function I.mouseLocation()
		return mouseAt
	end

	function I.setMouseLocation(at)
		mouseAt = at
	end

	function methods.GetGuiInset()
		return D.vec2(0, R.headless and 0 or INSET), D.vec2(0, 0)
	end
end