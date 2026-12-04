local function try(name, f)
	local r = table.pack(pcall(f))
	local out = {}

	for i = 2, r.n do
		out[#out + 1] = tostring(r[i])
	end

	print(r[1] and "ok" or "ERR", name, table.concat(out, " | "))
end

local function S(n)
	return game:GetService(n)
end

local player = S("Players").LocalPlayer
local char = player.Character or player.CharacterAdded:Wait()
local root = char:WaitForChild("HumanoidRootPart")
local hum = char:WaitForChild("Humanoid")
local pg = player:WaitForChild("PlayerGui")
local gui = Instance.new("ScreenGui", pg)

try("task", function()
	local n = 0

	local t = task.delay(0.1, function()
		n += 1
	end)

	task.cancel(t)

	task.defer(function()
		n += 10
	end)

	task.spawn(function()
		n += 100
	end)

	task.wait(0.2)
	return n
end)

try("listlayout", function()
	local f = Instance.new("ScrollingFrame", gui)
	f.Size = UDim2.fromOffset(100, 100)
	local l = Instance.new("UIListLayout", f)
	local a = Instance.new("Frame", f)
	a.Size = UDim2.fromOffset(50, 200)
	task.wait()

	return l.AbsoluteContentSize, f.AbsoluteWindowSize, f.AbsoluteCanvasSize, f.CanvasPosition
end)

try("tablelayout", function()
	local f = Instance.new("Frame", gui)
	f.Size = UDim2.fromOffset(300, 300)
	Instance.new("UITableLayout", f)
	local r = Instance.new("Frame", f)
	r.Size = UDim2.fromOffset(100, 20)
	Instance.new("Frame", r)
	task.wait()

	return r.AbsolutePosition, r.AbsoluteSize
end)

try("pagelayout", function()
	local f = Instance.new("Frame", gui)
	f.Size = UDim2.fromOffset(100, 100)
	local p = Instance.new("UIPageLayout", f)
	local a = Instance.new("Frame", f)
	local b = Instance.new("Frame", f)
	p:JumpTo(b)
	local cur = p.CurrentPage == b
	p:Next()
	p:Previous()
	p:JumpToIndex(0)

	return cur, p.CurrentPage == a
end)

try("uidrag", function()
	local f = Instance.new("Frame", gui)
	local d = Instance.new("UIDragDetector", f)
	d.DragStart:Connect(function() end)
	local a = Instance.new("TextButton", gui)
	a.AutoButtonColor = false

	return d.Enabled, a.Modal, a.Selected
end)

try("guifocus", function()
	local t = Instance.new("TextBox", gui)
	t:CaptureFocus()
	local a = t:IsFocused()
	t.Text = "abc"
	t:ReleaseFocus()

	return a, t:IsFocused(), t.CursorPosition
end)

try("select", function()
	local b = Instance.new("TextButton", gui)
	local G = S("GuiService")
	G.SelectedObject = b

	return G.SelectedObject == b, G:Select(gui)
end)

try("hsv", function()
	return Color3.fromHSV(0.5, 1, 1),
		Color3.fromHex("#ff8800"):ToHex(),
		BrickColor.new("Really red").Color,
		ColorSequence.new(Color3.new()).Keypoints[2].Time,
		NumberSequence.new(1).Keypoints[1].Value
end)

try("typeof", function()
	return typeof(player),
		typeof(Vector3.zero),
		type(Vector3.zero),
		typeof(task.spawn),
		type(game),
		typeof(Enum),
		typeof(Enum.KeyCode),
		Enum.KeyCode.E.Value,
		Enum.KeyCode:FromName("E"),
		Enum.KeyCode:FromValue(101)
end)

try("tostrings", function()
	return tostring(game),
		tostring(workspace),
		game.Name,
		workspace.Name,
		tostring(CFrame.new()),
		tostring(UDim2.new()),
		tostring(Ray.new(Vector3.zero, Vector3.xAxis)),
		tostring(Enum.Material.Wood)
end)

try("debug", function()
	local s, l, n = debug.info(1, "sln")
	return s, l, n, debug.traceback("x", 1):sub(1, 40)
end)

try("pcallerr", function()
	return pcall(function()
		local x = nil
		return x.y
	end)
end)

try("fenv", function()
	return getfenv(1).script == script,
		script.Name,
		script.Parent.Name,
		script.ClassName,
		script:GetFullName(),
		script.Disabled,
		script.Enabled
end)

try("require", function()
	return pcall(require, 12345)
end)

try("httpget", function()
	return game:HttpGet("https://x")
end)

try("shared", function()
	local R = S("SharedTableRegistry")
	R:SetSharedTable("a", SharedTable.new({ x = 1 }))

	return R:GetSharedTable("a").x
end)

try("actor", function()
	local a = Instance.new("Actor", workspace)
	a:BindToMessage("m", function() end)
	a:SendMessage("m", 1)

	return true
end)

try("sim", function()
	local R = S("RunService")
	R.PreRender:Once(function() end)
	local c = R:BindToSimulation(function() end)

	return typeof(c), R.FrameNumber, R.ClientGitHash
end)

try("clock", function()
	return os.time({ year = 2020, month = 1, day = 1, hour = 0 }),
		os.date("*t", 0).year,
		os.difftime(5, 3),
		DateTime.fromIsoDate("2020-01-01T00:00:00Z").UnixTimestamp,
		DateTime.now():ToUniversalTime().Year
end)

try("region", function()
	local p = Instance.new("Part", workspace)
	p.Anchored = true
	p.Position = Vector3.new(50, 50, 50)
	local o = OverlapParams.new()

	return #workspace:GetPartBoundsInBox(p.CFrame, p.Size, o),
		#p:GetTouchingParts(),
		workspace:ArePartsTouchingOthers({ p }),
		workspace:Spherecast(Vector3.new(50, 70, 50), 1, Vector3.new(0, -30, 0)) ~= nil
end)

try("csg", function()
	local a, b = Instance.new("Part", workspace), Instance.new("Part", workspace)
	return S("GeometryService"):UnionAsync(a, { b }), a:UnionAsync({ b })
end)

try("part", function()
	local p = Instance.new("Part", workspace)
	p.CustomPhysicalProperties = PhysicalProperties.new(Enum.Material.Wood)
	p:ApplyImpulse(Vector3.yAxis)
	p:Resize(Enum.NormalId.Top, 1)

	return p.Size,
		p:GetRenderCFrame() ~= nil,
		p:IsGrounded(),
		p.AssemblyAngularVelocity,
		p:GetVelocityAtPosition(Vector3.zero),
		p:AngularAccelerationToTorque(Vector3.one),
		p.ExtentsCFrame,
		p.ExtentsSize
end)

try("model", function()
	local m = Instance.new("Model", workspace)
	local p = Instance.new("Part", m)
	m:MoveTo(Vector3.new(1, 2, 3))
	m:TranslateBy(Vector3.one)
	m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	m:AddPersistentPlayer(player)

	return p.Position, m.WorldPivot.Position
end)

try("streaming", function()
	player:RequestStreamAroundAsync(Vector3.zero)
	return player:RequestStreamAroundAsync(Vector3.zero)
end)

try("loadchar", function()
	player:LoadCharacter()
end)

try("kick", function()
	return typeof(player.Kick)
end)

try("humdesc", function()
	local d = hum:GetAppliedDescription()
	return d.HeadColor, d:GetAccessories(true), d:GetEmotes(), hum:ApplyDescription(d)
end)

try("emote", function()
	return hum:PlayEmote("wave")
end)

try("tool", function()
	local t = Instance.new("Tool")
	t.RequiresHandle = false
	t.Parent = player.Backpack
	local n = 0

	t.Equipped:Connect(function()
		n += 1
	end)

	t.Activated:Connect(function()
		n += 10
	end)

	hum:EquipTool(t)
	t:Activate()
	t:Deactivate()
	task.wait()

	return n
end)

try("seat", function()
	local s = Instance.new("Seat", workspace)
	s:Sit(hum)

	return s.Occupant == hum, hum.Sit, hum.SeatPart == s
end)

try("damage", function()
	hum:TakeDamage(10)
	return hum.Health, hum.MaxHealth, hum:GetState()
end)

try("jump", function()
	hum.Jump = true
	task.wait(0.1)

	return hum:GetState(), root.Position.Y
end)

try("walkto", function()
	local done

	hum.MoveToFinished:Connect(function(x)
		done = x
	end)

	hum:MoveTo(root.Position + Vector3.new(4, 0, 0))
	task.wait(1.5)

	return done, hum.WalkToPoint ~= nil
end)

try("animate", function()
	local a = char:FindFirstChild("Animate")
	return a, hum:FindFirstChildOfClass("Animator"), #hum.Animator:GetPlayingAnimationTracks()
end)

try("kfp", function()
	return S("KeyframeSequenceProvider"):RegisterKeyframeSequence(Instance.new("KeyframeSequence"))
end)

try("blur", function()
	local L = S("Lighting")
	local b = Instance.new("BlurEffect", L)
	S("TweenService"):Create(b, TweenInfo.new(0.1), { Size = 0 }):Play()
	local a = Instance.new("Atmosphere", L)
	local s = Instance.new("Sky", L)

	return L:GetMoonPhase(), L:FindFirstChildOfClass("Sky") == s
end)

try("soundgroup", function()
	local g = Instance.new("SoundGroup", S("SoundService"))
	local s = Instance.new("Sound", g)
	s.SoundGroup = g
	S("SoundService"):SetListener(Enum.ListenerType.Camera)

	return S("SoundService"):GetListener()
end)

try("audio", function()
	local p = Instance.new("AudioPlayer", workspace)
	p.Asset = "rbxassetid://1"
	p:Play()
	local o = Instance.new("AudioDeviceOutput", workspace)
	local w = Instance.new("Wire", workspace)
	w.SourceInstance = p
	w.TargetInstance = o

	return p.IsPlaying, p.TimeLength, p:GetConnectedWires("Output")
end)

try("textfilter", function()
	return S("TextService"):FilterStringAsync("a", 1)
end)

try("chat", function()
	local C = S("Chat")
	C:Chat(root, "hi")

	return C.BubbleChatEnabled
end)

try("input", function()
	local U = S("UserInputService")
	local m = U:GetMouseLocation()

	return m,
		U:GetMouseButtonsPressed(),
		U:IsMouseButtonPressed(Enum.UserInputType.MouseButton1),
		U.MouseDeltaSensitivity,
		U.ModalEnabled,
		U:GetSupportedGamepadKeyCodes(Enum.UserInputType.Gamepad1),
		U:GamepadSupports(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA)
end)

try("controls", function()
	return player.DevComputerMovementMode,
		player.DevEnableMouseLock,
		S("StarterPlayer").EnableMouseLockOption,
		S("StarterPlayer"):FindFirstChild("StarterPlayerScripts")
end)

try("rs", function()
	local rs = S("ReplicatedStorage")
	local f = Instance.new("Folder", rs)
	f.Name = "q"

	return rs.q == f, rs:FindFirstChild("q", true) == f, game:GetDescendants() ~= nil, #game:GetChildren() > 10
end)

try("attributes", function()
	local f = Instance.new("Folder")
	f:SetAttribute("a", Vector3.one)
	f:SetAttribute("b", Color3.new())
	f:SetAttribute("c", UDim2.new())
	f:SetAttribute("d", NumberRange.new(1))
	f:SetAttribute("e", "s")

	return f:GetAttribute("a"), f:GetAttributes().e, pcall(f.SetAttribute, f, "t", {})
end)

try("values", function()
	local v = Instance.new("IntValue")
	local n = 0

	v.Changed:Connect(function(x)
		n = x
	end)

	v.Value = 5.7
	local o = Instance.new("ObjectValue")
	o.Value = v

	return n, v.Value, o.Value == v
end)

try("stylesheet", function()
	local s = Instance.new("StyleSheet")
	local r = Instance.new("StyleRule", s)
	r.Selector = ".a"
	r:SetProperty("BackgroundTransparency", 1)
	local f = Instance.new("Frame", gui)
	f:AddTag("a")
	local l = Instance.new("StyleLink", gui)
	l.StyleSheet = s

	return r:GetProperty("BackgroundTransparency"), f.BackgroundTransparency
end)

try("misc", function()
	return S("RunService"):IsStudio(),
		S("TeleportService").Name,
		S("GuiService"):GetErrorMessage(),
		S("GuiService"):GetErrorType(),
		S("NetworkClient").Name,
		S("ScriptContext").Name,
		game:GetService("CookiesService")
end)

try("netclient", function()
	local N = S("NetworkClient")
	return N:FindFirstChildOfClass("ClientReplicator") ~= nil, N.ConnectionAccepted
end)

try("textsource", function()
	return S("TextChatService"):CanUserChatAsync(player.UserId)
end)

try("assetsvc", function()
	return S("AssetService"):GetGamePlacesAsync():GetCurrentPage()
end)

try("inventory", function()
	return S("InsertService"):GetLatestAssetVersionAsync(1)
end)

try("hapticfx", function()
	local h = Instance.new("HapticEffect", workspace)
	h:Play()
	h:Stop()

	return true
end)

try("video", function()
	local v = Instance.new("VideoFrame", gui)
	v:Play()

	return v.Playing, v.IsLoaded, v.TimeLength
end)

try("highlight", function()
	local h = Instance.new("Highlight", char)
	return h.Adornee, h.DepthMode
end)

try("beamdraw", function()
	local d = Instance.new("DragDetector", workspace)
	local c = Instance.new("ClickDetector", workspace)
	c.MouseClick:Connect(function() end)

	return d.Enabled, c.MaxActivationDistance
end)

print("done")