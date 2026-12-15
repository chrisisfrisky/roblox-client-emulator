return function(D, I, api, R)
	local nodes, methods, raw, store, derive = I.nodes, I.methods, I.raw, I.store, I.derive
	local f32 = D.f32

	local function plain(message)
		error(message, 0)
	end

	local function typeName(action)
		local kind = raw(action, "Type")
		return kind and kind.Name or "Bool"
	end

	local resting = {
		Bool = function()
			return false
		end,
		Direction1D = function()
			return 0
		end,
		Direction2D = function()
			return D.vec2(0, 0)
		end,
		Direction3D = function()
			return D.v3(0, 0, 0)
		end,
		ViewportPosition = function()
			return D.vec2(-1, -1)
		end,
	}

	local wanted = {
		Bool = "bool",
		Direction1D = "number",
		Direction2D = "Vector2",
		Direction3D = "Vector3",
		ViewportPosition = "Vector2",
	}

	local function stateOf(action)
		local value = nodes[action].inputState

		if value == nil then
			return (resting[typeName(action)] or resting.Bool)()
		end

		return value
	end

	local function contextOf(instance)
		local above = nodes[instance].Parent

		while above do
			if nodes[above].ClassName == "InputContext" then
				return above
			end

			above = nodes[above].Parent
		end

		return nil
	end

	local function live(action)
		if raw(action, "Enabled") == false then
			return false
		end

		local context = contextOf(action)

		if context then
			return raw(context, "Enabled") ~= false
		end

		return I.inGame(action)
	end

	local function setState(action, value)
		local old = stateOf(action)

		if old == value then
			return
		end

		nodes[action].inputState = value

		if typeName(action) == "Bool" then
			I.raise(action, value and "Pressed" or "Released")
		end

		I.raise(action, "StateChanged", value)
	end

	local function reset(action)
		setState(action, (resting[typeName(action)] or resting.Bool)())
	end

	local function cast(action, value, who)
		local kind = typeName(action)
		local ok

		if kind == "Bool" then
			ok = type(value) == "boolean"
		elseif kind == "Direction1D" then
			ok = type(value) == "number"
			value = ok and f32(value) or value
		elseif kind == "Direction3D" then
			ok = typeof(value) == "Vector3"
		else
			ok = typeof(value) == "Vector2"
		end

		if not ok then
			plain(
				who .. ":Fire() on InputActionType." .. kind .. " should be called with a " .. wanted[kind] .. " state"
			)
		end

		return value
	end

	local function fireAction(action, value, who)
		value = cast(action, value, who)

		if live(action) then
			setState(action, value)
		end
	end

	local function actionOf(binding)
		local above = nodes[binding].Parent

		while above do
			if nodes[above].ClassName == "InputAction" then
				return above
			end

			above = nodes[above].Parent
		end

		return nil
	end

	local previousFire = methods.Fire

	function methods.Fire(self, ...)
		local class = nodes[self].ClassName

		if class == "InputAction" then
			if select("#", ...) == 0 or (...) == nil then
				plain("Argument 1 missing or nil")
			end

			fireAction(self, (...), "Action")
			return
		elseif class == "InputBinding" then
			local value = ...

			if select("#", ...) == 0 or value == nil then
				plain("Argument 1 missing or nil")
			end

			local kind = raw(self, "Type")

			if not kind or kind.Name ~= "Scriptable" then
				plain("InputBinding:Fire() can only be called when Type is Scriptable")
			end

			local action = actionOf(self)

			if action then
				fireAction(action, value, "InputBinding")
			end

			return
		end

		return previousFire(self, ...)
	end

	local previousGetState = methods.GetState

	function methods.GetState(self, ...)
		if nodes[self].ClassName == "InputAction" then
			return stateOf(self)
		elseif nodes[self].ClassName == "ControlState" then
			return {}
		end

		return previousGetState(self, ...)
	end

	local function actionsBelow(instance)
		local out = {}

		for _, other in ipairs(I.walk(instance, {})) do
			if nodes[other].ClassName == "InputAction" then
				out[#out + 1] = other
			end
		end

		return out
	end

	derive("InputAction", "Enabled", function(self)
		return raw(self, "Enabled")
	end, function(self, _, value)
		store(self, "Enabled", value)

		if not value then
			reset(self)
		end
	end)

	derive("InputAction", "Type", function(self)
		return raw(self, "Type")
	end, function(self, _, value)
		if raw(self, "Type") == value then
			return
		end

		local before = stateOf(self)
		nodes[self].inputState = nil
		store(self, "Type", value)
		local after = stateOf(self)

		if before ~= after and typeof(before) == typeof(after) then
			I.raise(self, "StateChanged", after)
		elseif typeof(before) ~= typeof(after) and before ~= (resting.Bool)() then
			I.raise(self, "StateChanged", after)
		end
	end)

	derive("InputContext", "Enabled", function(self)
		return raw(self, "Enabled")
	end, function(self, _, value)
		store(self, "Enabled", value)

		if not value then
			for _, action in ipairs(actionsBelow(self)) do
				reset(action)
			end
		end
	end)

	I.onMoved[#I.onMoved + 1] = function(below)
		for _, item in ipairs(below) do
			if nodes[item].ClassName == "InputAction" and nodes[item].inputState ~= nil then
				reset(item)
			end
		end
	end

	local held, holder = {}, nil

	local function character()
		local player = I.localPlayer
		return player and raw(player, "Character") or nil
	end

	local function isTool(instance)
		return nodes[instance].info.isa.Tool == true
	end

	local function cas()
		return I.service("ContextActionService")
	end

	I.onLeaving[#I.onLeaving + 1] = function(self, old)
		local at = table.find(held, self)

		if at and old == holder then
			table.remove(held, at)
			I.raise(cas(), "LocalToolUnequipped", self)
		end
	end

	I.onArriving[#I.onArriving + 1] = function(self, parent)
		if parent == character() and isTool(self) then
			if holder ~= parent then
				table.clear(held)
				holder = parent
			end

			if not table.find(held, self) then
				held[#held + 1] = self
			end

			I.raise(cas(), "LocalToolEquipped", self)
		end
	end

	derive("Player", "Character", function(self)
		return raw(self, "Character")
	end, function(self, _, value)
		store(self, "Character", value)

		if self == I.localPlayer and value ~= nil then
			table.clear(held)

			holder = value
			do
				for _, child in ipairs(nodes[value].children) do
					if isTool(child) then
						held[#held + 1] = child
					end
				end
			end
		end
	end)

	function methods.GetCurrentLocalToolIcon()
		local tool = held[1]

		if not tool or nodes[tool].Parent ~= character() or raw(tool, "Enabled") == false then
			return ""
		end

		return tostring(raw(tool, "TextureId") or "")
	end

	local v3, vec2 = D.v3, D.vec2

	local function item(enum, name)
		return D.enum(enum, name)
	end

	local uis = function()
		return I.service("UserInputService")
	end

	local pressed, pressedOrder = {}, {}
	local mouseButtons = {}
	local takenBy = {}

	local function mousePosition()
		local at = I.mouseLocation()
		return v3(at.X, at.Y - I.inset, 0)
	end

	local function newInput(kind, key, state)
		local input = I.newInput(kind, state, key)
		I.set(input, { Position = mousePosition(), Delta = v3(0, 0, 0) })

		return input
	end

	local function setState(input, state)
		store(input, "UserInputState", item("UserInputState", state))
	end

	local function ask(entry, state, input)
		if type(entry.fn) ~= "function" then
			return nil
		end

		local answer

		local co = coroutine.create(function(...)
			answer = entry.fn(...)
		end)

		local ok, err = R.run(co, entry.name, item("UserInputState", state), input)

		if ok == false then
			R.logged(
				"MessageError",
				"ContextActionService: Unexpected error while invoking callback: "
					.. (type(err) == "string" and err or "")
			)
		end

		return answer
	end

	local function dispatchBegin(id, input, matches)
		local list = I.actionStack()

		for i = #list, 1, -1 do
			local entry = list[i]
			local hit = false

			for _, bound in ipairs(entry.inputs) do
				for _, key in ipairs(matches) do
					if I.sameInput(bound, key) then
						hit = true
					end
				end
			end

			if hit then
				local answer = ask(entry, "Begin", input)

				if answer ~= D.Enum.ContextActionResult.Pass then
					takenBy[id] = entry
					return true
				end
			end
		end

		return false
	end

	local function dispatchEnd(id, input)
		local entry = takenBy[id]
		takenBy[id] = nil

		if entry and I.actions[entry.name] == entry then
			ask(entry, "End", input)
			return true
		end

		return false
	end

	local function guiAt(x, y)
		local player = I.localPlayer
		local gui = player and player:FindFirstChildOfClass("PlayerGui")

		if not gui then
			return nil
		end

		local best, bestKey = nil, nil
		local order = 0

		local function visit(instance, screen, display)
			for _, child in ipairs(nodes[instance].children) do
				local node = nodes[child]
				order += 1

				if node.info.isa.ScreenGui then
					if raw(child, "Enabled") ~= false then
						visit(child, child, raw(child, "DisplayOrder") or 0)
					end
				elseif node.info.isa.GuiObject then
					if raw(child, "Visible") ~= false and screen then
						local origin, size = I.guiFrame(child)
						local gy = y - I.inset

						local inside = x >= origin.X
							and x < origin.X + size.X
							and gy >= origin.Y
							and gy < origin.Y + size.Y

						if inside and (node.info.isa.GuiButton or raw(child, "Active")) then
							local key = { display, raw(child, "ZIndex") or 1, order }

							if
								not bestKey
								or key[1] > bestKey[1]
								or (
									key[1] == bestKey[1]
									and (key[2] > bestKey[2] or (key[2] == bestKey[2] and key[3] > bestKey[3]))
								)
							then
								best, bestKey = child, key
							end
						end

						if not raw(child, "ClipsDescendants") or inside then
							visit(child, screen, display)
						end
					end
				else
					visit(child, screen, display)
				end
			end
		end

		visit(gui, nil, 0)

		if I.hiddenGui then
			visit(I.hiddenGui, nil, 0)
		end

		return best
	end

	I.guiAt = guiAt

	function methods.GetGuiObjectsAtPosition(self, x, y)
		local found, order = {}, 0

		local function visit(parent, display)
			for _, child in ipairs(nodes[parent].children) do
				local node = nodes[child]
				order += 1

				if node.info.isa.ScreenGui then
					if raw(child, "Enabled") ~= false then
						visit(child, raw(child, "DisplayOrder") or 0)
					end
				elseif node.info.isa.GuiObject then
					if raw(child, "Visible") ~= false and display then
						local origin, size = I.guiFrame(child)

						local inside = x >= origin.X
							and x < origin.X + size.X
							and y >= origin.Y
							and y < origin.Y + size.Y

						if inside then
							found[#found + 1] = { child, display, raw(child, "ZIndex") or 1, order }
						end

						if inside or not raw(child, "ClipsDescendants") then
							visit(child, display)
						end
					end
				else
					visit(child, display)
				end
			end
		end

		visit(self, nil)

		table.sort(found, function(a, b)
			for i = 2, 4 do
				if a[i] ~= b[i] then
					return a[i] > b[i]
				end
			end

			return false
		end)

		local out = {}

		for i, item in ipairs(found) do
			out[i] = item[1]
		end

		return out
	end

	local function heldTool()
		local character = I.localPlayer and raw(I.localPlayer, "Character")
		return character and character:FindFirstChildOfClass("Tool") or nil
	end

	local keyMoves =
		{ W = v3(0, 0, -1), Up = v3(0, 0, -1), S = v3(0, 0, 1), Down = v3(0, 0, 1), A = v3(-1, 0, 0), D = v3(1, 0, 0) }

	function I.moveVector()
		local sum = v3(0, 0, 0)

		if I.controlsOff then
			return sum
		end

		for name, direction in pairs(keyMoves) do
			if pressed[name] and not pressed[name].taken then
				sum += direction
			end
		end

		return sum
	end

	local function steer()
		local character = I.localPlayer and raw(I.localPlayer, "Character")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")

		if not humanoid then
			return
		end

		if I.controlsOff then
			return
		end

		local sum = I.moveVector()
		local camera = raw(I.service("Workspace"), "CurrentCamera")

		if sum.Magnitude > 0 and camera then
			local look = raw(camera, "CFrame")
			local forward = v3(look.LookVector.X, 0, look.LookVector.Z)
			local right = v3(look.RightVector.X, 0, look.RightVector.Z)
			forward = forward.Magnitude > 0 and forward.Unit or v3(0, 0, -1)
			right = right.Magnitude > 0 and right.Unit or v3(1, 0, 0)
			sum = right * sum.X - forward * sum.Z
		end

		humanoid:Move(sum.Magnitude > 0 and sum.Unit or sum)
	end

	local prompts = setmetatable({}, { __mode = "k" })

	I.onCreate[#I.onCreate + 1] = function(self, class)
		if class == "ProximityPrompt" then
			prompts[self] = true
		end
	end

	local function characterRoot()
		local character = I.localPlayer and raw(I.localPlayer, "Character")
		local root = character and character:FindFirstChild("HumanoidRootPart")

		return root, character
	end

	local function placeOf(instance)
		local above = instance

		while above do
			local node = nodes[above]

			if node.info.isa.BasePart then
				return above.Position
			elseif node.info.isa.Attachment then
				return above.WorldPosition
			elseif node.info.isa.Model then
				return above:GetPivot().Position
			end

			above = node.Parent
		end

		return nil
	end

	local function promptFor(name)
		local root = characterRoot()
		local workspace = I.service("Workspace")
		local best, distance = nil, math.huge

		if not root then
			return nil
		end

		for prompt in pairs(prompts) do
			local node = nodes[prompt]
			local key = raw(prompt, "KeyboardKeyCode")

			if
				not node.locked
				and raw(prompt, "Enabled") ~= false
				and key
				and key.Name == name
				and prompt:IsDescendantOf(workspace)
			then
				local at = placeOf(node.Parent)
				local away = at and (at - root.Position).Magnitude

				if
					away
					and away <= raw(prompt, "MaxActivationDistance")
					and (away < distance or (away == distance and node.serial < nodes[best].serial))
				then
					best, distance = prompt, away
				end
			end
		end

		return best
	end

	local function clickDetector(at, event)
		local root, character = characterRoot()
		local camera = raw(I.service("Workspace"), "CurrentCamera")

		if not root or not camera then
			return
		end

		local aim = camera:ViewportPointToRay(at.X, at.Y)
		local params = D.RaycastParams.new()
		params.FilterDescendantsInstances = { character }

		local result = (I.rawRaycast or methods.Raycast)(
			I.service("Workspace"),
			aim.Origin,
			aim.Direction * 1000,
			params
		)

		local above = result and result.Instance

		while above do
			local detector = above:FindFirstChildOfClass("ClickDetector")

			if detector then
				if (result.Position - root.Position).Magnitude <= raw(detector, "MaxActivationDistance") then
					I.raise(detector, event, I.localPlayer)
				end

				return
			end

			above = nodes[above].Parent
		end
	end

	local api = {}
	R.input = api

	function api.key(name, down)
		local key = D.Enum.KeyCode[name]

		if down == nil then
			down = true
		end

		if down then
			if pressed[name] then
				return
			end

			R.emit("input key down " .. name)
			local input = newInput("Keyboard", name, "Begin")
			local entry = { input = input }
			pressed[name] = entry
			pressedOrder[#pressedOrder + 1] = name
			local box = I.focusedBox
			local taken = box ~= nil

			if not taken then
				taken = dispatchBegin(name, input, { key })
			end

			entry.taken = taken
			I.raise(uis(), "InputBegan", input, taken)
			local mouse = I.mouseObject

			if mouse and #name == 1 then
				I.raise(mouse, "KeyDown", name:lower())
			end

			if not taken then
				entry.prompt = promptFor(name)

				if entry.prompt then
					entry.prompt:InputHoldBegin()
				end
			end

			if name == "Space" and not taken and not I.controlsOff then
				local character = I.localPlayer and raw(I.localPlayer, "Character")
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")

				if humanoid then
					humanoid.Jump = true
				end
			end
		else
			local entry = pressed[name]

			if not entry then
				return
			end

			R.emit("input key up " .. name)
			pressed[name] = nil
			table.remove(pressedOrder, table.find(pressedOrder, name))
			local input = entry.input
			setState(input, "End")
			dispatchEnd(name, input)

			if entry.prompt and not nodes[entry.prompt].locked then
				entry.prompt:InputHoldEnd()
			end

			I.raise(uis(), "InputEnded", input, entry.taken)
			local mouse = I.mouseObject

			if mouse and #name == 1 then
				I.raise(mouse, "KeyUp", name:lower())
			end
		end

		steer()
	end

	function api.tap(name, seconds)
		api.key(name, true)

		R.after(seconds or 0.1, function()
			api.key(name, false)
		end)
	end

	function api.move(x, y)
		local before = I.mouseLocation()
		I.setMouseLocation(vec2(x, y))
		local input = newInput("MouseMovement", "None", "Change")
		store(input, "Delta", v3(x - before.X, y - before.Y, 0))
		I.raise(uis(), "InputChanged", input, false)

		if I.mouseObject then
			I.raise(I.mouseObject, "Move")
		end
	end

	local buttonNames = { "MouseButton1", "MouseButton2", "MouseButton3" }

	function api.button(index, down, x, y)
		index = index or 1

		if x and y then
			api.move(x, y)
		end

		local kind = buttonNames[index]
		local at = I.mouseLocation()

		if down then
			local input = newInput(kind, "None", "Begin")
			local entry = { input = input }
			mouseButtons[index] = entry
			local target = guiAt(at.X, at.Y)
			entry.gui = target
			local taken = target ~= nil

			R.emit(
				"input "
					.. kind
					.. " down at "
					.. at.X
					.. ", "
					.. at.Y
					.. (target and " on " .. I.fullName(target) or "")
			)

			if target then
				if nodes[target].info.isa.GuiButton then
					I.raise(target, "MouseButton" .. index .. "Down", at.X, at.Y - I.inset)
				end

				I.raise(target, "InputBegan", input)
			else
				taken = dispatchBegin(kind, input, { item("UserInputType", kind) })

				if not taken and index < 3 then
					clickDetector(at, index == 1 and "MouseClick" or "RightMouseClick")
				end
			end

			entry.taken = taken
			I.raise(uis(), "InputBegan", input, taken)
			local mouse = I.mouseObject

			if mouse then
				I.raise(mouse, "Button" .. index .. "Down")
			end

			if index == 1 and not taken then
				local tool = heldTool()

				if tool and raw(tool, "Enabled") ~= false then
					entry.tool = tool
					I.raise(tool, "Activated")
				end
			end
		else
			local entry = mouseButtons[index]

			if not entry then
				return
			end

			mouseButtons[index] = nil
			local input = entry.input
			setState(input, "End")
			R.emit("input " .. kind .. " up")
			local target = entry.gui

			if target then
				local still = guiAt(at.X, at.Y) == target

				if nodes[target].info.isa.GuiButton then
					I.raise(target, "MouseButton" .. index .. "Up", at.X, at.Y - I.inset)

					if still then
						if index == 1 then
							I.raise(target, "MouseButton1Click")
							I.raise(target, "Activated", input, 1)
						else
							I.raise(target, "MouseButton" .. index .. "Click")
						end
					end
				end

				I.raise(target, "InputEnded", input)
			else
				dispatchEnd(kind, input)
			end

			I.raise(uis(), "InputEnded", input, entry.taken)
			local mouse = I.mouseObject

			if mouse then
				I.raise(mouse, "Button" .. index .. "Up")
			end

			if entry.tool then
				I.raise(entry.tool, "Deactivated")
			end
		end
	end

	function api.click(x, y, index, seconds)
		api.button(index or 1, true, x, y)

		R.after(seconds or 0.05, function()
			api.button(index or 1, false)
		end)
	end

	function api.press(target, seconds)
		if type(target) == "string" then
			local node = I.localPlayer:FindFirstChildOfClass("PlayerGui")

			for part in target:gmatch("[^%.]+") do
				node = node and node:FindFirstChild(part)
			end

			if not node and I.hiddenGui then
				node = I.hiddenGui

				for part in target:gmatch("[^%.]+") do
					node = node and node:FindFirstChild(part)
				end
			end

			target = node
		end

		if not target then
			R.emit("input press: nothing there")
			return
		end

		local origin, size = I.guiFrame(target)
		api.click(origin.X + size.X / 2, origin.Y + size.Y / 2 + I.inset, 1, seconds)
	end

	local vimButtons = { [0] = 1, [1] = 2, [2] = 3 }

	function methods.SendMouseButtonEvent(_, x, y, button, down)
		api.button(vimButtons[button] or 1, down, x, y)
	end

	function methods.SendMouseMoveEvent(_, x, y)
		api.move(x, y)
	end

	function methods.SendKeyEvent(_, down, key)
		api.key(typeof(key) == "EnumItem" and key.Name or tostring(key), down)
	end

	function methods.IsKeyDown(_, key)
		return key ~= nil and pressed[key.Name] ~= nil
	end

	function methods.GetKeysPressed()
		local out = {}

		for _, name in ipairs(pressedOrder) do
			out[#out + 1] = pressed[name].input
		end

		return out
	end

	function methods.IsMouseButtonPressed(_, kind)
		for index, name in ipairs(buttonNames) do
			if kind and kind.Name == name then
				return mouseButtons[index] ~= nil
			end
		end

		return false
	end

	function methods.GetMouseButtonsPressed()
		local out = {}

		for index = 1, 3 do
			if mouseButtons[index] then
				out[#out + 1] = mouseButtons[index].input
			end
		end

		return out
	end

	function methods.GetFocusedTextBox()
		return I.focusedBox
	end

	local previousCapture = methods.CaptureFocus

	function methods.CaptureFocus(self, ...)
		if nodes[self].ClassName == "TextBox" then
			if I.focusedBox ~= self then
				I.focusedBox = self
				I.raise(self, "Focused")
				I.raise(uis(), "TextBoxFocused", self)
			end

			return
		end

		if previousCapture then
			return previousCapture(self, ...)
		end
	end

	function methods.ReleaseFocus(self, submitted)
		if I.focusedBox == self then
			I.focusedBox = nil
			I.raise(self, "FocusLost", submitted == true, nil)
			I.raise(uis(), "TextBoxFocusReleased", self)
		end
	end

	function methods.IsFocused(self)
		return I.focusedBox == self
	end

	function api.type(text, submit)
		local box = I.focusedBox

		if not box then
			R.emit("input type: no TextBox has focus")
			return
		end

		box.Text = tostring(box.Text) .. text

		if submit then
			methods.ReleaseFocus(box, true)
		end
	end

	function api.timeline(text)
		for entry in (text or ""):gmatch("[^;\n]+") do
			local words = {}

			for word in entry:gmatch("%S+") do
				words[#words + 1] = word
			end

			local at, action = tonumber(words[1]), words[2]

			if at and action then
				local a, b, c = words[3], words[4], words[5]

				R.after(at, function()
					if action == "key" then
						api.key(a, true)
					elseif action == "keyup" then
						api.key(a, false)
					elseif action == "tap" then
						api.tap(a, tonumber(b))
					elseif action == "click" then
						api.click(tonumber(a), tonumber(b), tonumber(c))
					elseif action == "down" then
						api.button(tonumber(c) or 1, true, tonumber(a), tonumber(b))
					elseif action == "up" then
						api.button(tonumber(a) or 1, false)
					elseif action == "move" then
						api.move(tonumber(a), tonumber(b))
					elseif action == "press" then
						api.press(a, tonumber(b))
					elseif action == "focus" then
						local node = I.localPlayer:FindFirstChildOfClass("PlayerGui")

						for part in a:gmatch("[^%.]+") do
							node = node and node:FindFirstChild(part)
						end

						if node then
							node:CaptureFocus()
						end
					elseif action == "type" then
						api.type(entry:match("type%s+(.*)$") or "")
					elseif action == "enter" then
						api.type("", true)
					else
						R.emit("input: unknown action " .. action)
					end
				end)
			end
		end
	end
end