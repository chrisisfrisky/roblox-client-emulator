local function try(n, f)
	local r = table.pack(pcall(f))
	print(r[1] and "ok" or "ERR", n, table.unpack(r, 2, r.n))
end

local function S(n)
	return game:GetService(n)
end

local Players, RS, UIS, CAS = S("Players"), S("RunService"), S("UserInputService"), S("ContextActionService")
local p = Players.LocalPlayer
local char = p.Character or p.CharacterAdded:Wait()
local hum = char:WaitForChild("Humanoid")
local root = char:WaitForChild("HumanoidRootPart")
local camera = workspace.CurrentCamera

try("input state", function()
	return UIS:IsKeyDown(Enum.KeyCode.W),
		UIS:GetMouseLocation(),
		UIS.TouchEnabled,
		UIS.MouseBehavior,
		UIS:GetFocusedTextBox(),
		UIS:GetLastInputType(),
		#UIS:GetKeysPressed(),
		UIS.PreferredInput,
		UIS:GetMouseDelta(),
		UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1),
		UIS:GetStringForKeyCode(Enum.KeyCode.E),
		#UIS:GetConnectedGamepads(),
		UIS:GetNavigationGamepads()
end)

try("runservice", function()
	local n, d = 0

	local c = RS.RenderStepped:Connect(function(dt)
		n += 1
		d = dt
	end)

	task.wait(0.5)
	c:Disconnect()
	local s, dt = RS.Stepped:Wait()

	return n, d, s, dt, RS:IsClient(), RS:IsServer(), RS:IsRunning(), c.Connected
end)

try("input events", function()
	local log = {}

	UIS.InputBegan:Connect(function(i, g)
		table.insert(
			log,
			i.KeyCode.Name .. "/" .. i.UserInputType.Name .. "/" .. i.UserInputState.Name .. "/" .. tostring(g)
		)
	end)

	UIS.InputEnded:Connect(function(i)
		table.insert(log, "end " .. i.KeyCode.Name)
	end)

	UIS.JumpRequest:Connect(function()
		table.insert(log, "jr")
	end)

	local vim = S("VirtualInputManager")

	local ok = pcall(function()
		vim:SendKeyEvent(true, Enum.KeyCode.E, false, game)
	end)

	task.wait(0.1)
	return ok, table.concat(log, " ")
end)

try("tool", function()
	local t = Instance.new("Tool")
	t.Name = "Sword"
	local h = Instance.new("Part", t)
	h.Name = "Handle"
	t.Parent = p.Backpack
	local log = {}

	t.Equipped:Connect(function()
		table.insert(log, "eq")
	end)

	t.Unequipped:Connect(function()
		table.insert(log, "uneq")
	end)

	t.Activated:Connect(function()
		table.insert(log, "act")
	end)

	hum:EquipTool(t)
	t:Activate()
	task.wait(0.2)
	local anims = {}

	for _, a in hum:GetPlayingAnimationTracks() do
		table.insert(anims, a.Name)
	end

	table.sort(anims)
	local parent = t.Parent.Name
	hum:UnequipTools()

	return table.concat(log, " "),
		parent,
		t.Parent.Name,
		table.concat(anims, " "),
		t.GripPos,
		h:FindFirstChild("TouchInterest"),
		char:FindFirstChild("Right Arm"),
		char.RightHand:FindFirstChild("RightGrip")
end)

try("spatial", function()
	local params = OverlapParams.new()
	params.FilterDescendantsInstances = { char }
	local a = workspace:GetPartBoundsInRadius(root.Position, 10, params)
	local b = workspace:GetPartBoundsInBox(root.CFrame, Vector3.one * 5)
	local pt = Instance.new("Part", workspace)
	pt.Anchored = true
	pt.Position = Vector3.new(0, 3, -10)
	local r = workspace:Raycast(Vector3.new(0, 3, 0), Vector3.new(0, 0, -50), RaycastParams.new())

	return #a,
		#b > 0,
		r and r.Instance,
		r and r.Distance,
		r and r.Normal,
		workspace:Spherecast(Vector3.new(0, 3, 0), 1, Vector3.new(0, 0, -50)) ~= nil,
		workspace:FindPartOnRayWithIgnoreList(Ray.new(Vector3.new(0, 3, 0), Vector3.new(0, 0, -50)), { char })
end)

try("instance utils", function()
	local f = Instance.new("Folder")
	local v = Instance.new("IntValue", f)
	v.Value = 3
	local seen = {}

	v.Changed:Connect(function(x)
		table.insert(seen, x)
	end)

	v.Value = 4
	local o = Instance.new("ObjectValue", f)
	o.Value = v
	local c = f:Clone()

	return table.concat(seen, ","),
		c:FindFirstChildOfClass("ObjectValue").Value == c:FindFirstChildOfClass("IntValue"),
		f:GetFullName(),
		#f:QueryDescendants("IntValue"),
		f:FindFirstChild("Value", true) == v,
		v:IsA("ValueBase")
end)

try("signals", function()
	local b = Instance.new("BindableEvent")
	local got = {}

	local c = b.Event:Connect(function(...)
		table.insert(got, select("#", ...))
	end)

	b:Fire(1, nil, 3)
	c:Disconnect()
	b:Fire()
	local f = Instance.new("BindableFunction")

	f.OnInvoke = function(x)
		return x * 2
	end

	task.defer(b.Fire, b, "w")
	return table.concat(got, ","), f:Invoke(21), b.Event:Wait()
end)

try("proximity", function()
	local pt = Instance.new("Part", workspace)
	pt.Anchored = true
	pt.Position = root.Position + Vector3.new(0, 0, -3)
	local pp = Instance.new("ProximityPrompt", pt)
	local cd = Instance.new("ClickDetector", pt)
	local log = {}

	pp.Triggered:Connect(function(who)
		table.insert(log, who.Name)
	end)

	S("ProximityPromptService").PromptShown:Connect(function()
		table.insert(log, "shown")
	end)

	pp:InputHoldBegin()
	task.wait(0.2)
	pp:InputHoldEnd()

	return table.concat(log, " "), pp.MaxActivationDistance, cd.MaxActivationDistance
end)

try("viewport frame", function()
	local g = Instance.new("ScreenGui", p.PlayerGui)
	local vf = Instance.new("ViewportFrame", g)
	local cam = Instance.new("Camera", vf)
	vf.CurrentCamera = cam
	local wm = Instance.new("WorldModel", vf)

	local clone = (function()
		char.Archivable = true
		return char:Clone()
	end)()

	clone.Parent = wm
	return #clone:GetChildren(), clone:FindFirstChildOfClass("Humanoid") ~= nil
end)

try("desc", function()
	local d = Players:GetHumanoidDescriptionFromUserId(p.UserId)
	local m = Players:CreateHumanoidModelFromDescription(d, Enum.HumanoidRigType.R15)

	return d.ClassName, m.ClassName, #m:GetChildren()
end)

try("character apps", function()
	return #hum:GetAccessories(),
		hum:GetPlayingAnimationTracks()[1] ~= nil,
		char:GetAttribute("x"),
		char:GetExtentsSize().Y > 4,
		char:GetScale(),
		hum:GetMoveVelocity()
end)

try("playerscripts", function()
	local m = p.PlayerScripts:FindFirstChild("PlayerModule")

	return m,
		p.PlayerScripts:GetChildren() ~= nil,
		p.PlayerGui:FindFirstChild("TouchGui"),
		p:FindFirstChild("leaderstats")
end)

try("textchat", function()
	local t = S("TextChatService")
	local ch = t.TextChannels.RBXGeneral
	ch:SendAsync("hi")
	local got

	ch.MessageReceived:Connect(function(m)
		got = m.Text
	end)

	ch:DisplaySystemMessage("sys")
	task.wait(0.1)

	return got, t.ChatInputBarConfiguration.IsFocused, t.BubbleChatConfiguration.Enabled
end)

try("memory", function()
	return gcinfo() > 0,
		collectgarbage("count") > 0,
		elapsedTime() > 0,
		tick() > 0,
		version(),
		settings,
		UserSettings():GetService("UserGameSettings").MouseSensitivity
end)

try("string ids", function()
	return game.PlaceId,
		game.GameId,
		game.JobId ~= "",
		game.PrivateServerId,
		game.PrivateServerOwnerId,
		game:IsLoaded(),
		game.Name,
		workspace.StreamingEnabled,
		workspace.Gravity,
		workspace.DistributedGameTime > 0,
		workspace.FallenPartsDestroyHeight
end)

try("playermodule", function()
	local pm = require(p.PlayerScripts:WaitForChild("PlayerModule"))

	local c = pm:GetControls()
	local before = root.Position
	c:Disable()
	hum:Move(Vector3.zero)
	local mv = c:GetMoveVector()
	c:Enable()

	return mv,
		pm:GetCameras() ~= nil,
		require(p.PlayerScripts.PlayerModule.ControlModule) == c,
		c:GetActiveController():GetMoveVector()
end)

try("chat config", function()
	local t = S("TextChatService")

	return t.BubbleChatConfiguration.Enabled,
		t.ChatInputBarConfiguration.IsFocused,
		t.ChatInputBarConfiguration.KeyboardKeyCode,
		t.ChatWindowConfiguration.Enabled
end)