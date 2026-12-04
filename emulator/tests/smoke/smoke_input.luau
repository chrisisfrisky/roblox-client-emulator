local function try(name, f)
	local r = table.pack(pcall(f))
	local out = {}

	for i = 2, r.n do
		out[#out + 1] = tostring(r[i])
	end

	print(r[1] and "ok" or "ERR", name, table.concat(out, " | "))
end

local player = game:GetService("Players").LocalPlayer
local char = player.Character or player.CharacterAdded:Wait()
local root = char:WaitForChild("HumanoidRootPart")
local cam = workspace.CurrentCamera
local gui = Instance.new("ScreenGui", player:WaitForChild("PlayerGui"))

try("prompt", function()
	local p = Instance.new("ProximityPrompt", root)
	local got = {}

	p.Triggered:Connect(function()
		got[#got + 1] = "t"
	end)

	game:GetService("ProximityPromptService").PromptTriggered:Connect(function()
		got[#got + 1] = "s"
	end)

	p:InputHoldBegin()
	task.wait(0.1)
	p:InputHoldEnd()
	task.wait()

	return table.concat(got), p.ActionText, p.KeyboardKeyCode, p.HoldDuration
end)

try("clickdetector", function()
	local d = Instance.new("ClickDetector", root)
	return d.MaxActivationDistance, d.MouseClick
end)

try("viewportframe", function()
	local v = Instance.new("ViewportFrame", gui)
	local c = Instance.new("Camera", v)
	v.CurrentCamera = c
	local w = Instance.new("WorldModel", v)

	return v.CurrentCamera, w
end)

try("highlight", function()
	local h = Instance.new("Highlight", char)
	h.FillColor = Color3.new(1, 0, 0)
	h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop

	return h.Adornee, h.FillTransparency
end)

try("billboard", function()
	local b = Instance.new("BillboardGui", gui)
	b.Adornee = root
	b.Size = UDim2.fromScale(2, 1)
	b.AlwaysOnTop = true

	return b.AbsoluteSize
end)

try("drawingesp", function()
	local v, on = cam:WorldToScreenPoint(root.Position)
	return v, on, (cam.CFrame.Position - root.Position).Magnitude
end)

try("tweenvalue", function()
	return game:GetService("TweenService"):GetValue(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
end)

try("sequences", function()
	return NumberSequence.new(0, 1).Keypoints[2].Value,
		ColorSequence.new(Color3.new(), Color3.new(1, 1, 1)).Keypoints[1].Time,
		NumberRange.new(1, 2).Max
end)

try("tablelib", function()
	return table.find({ 1, 2 }, 2),
		string.split("a,b", ",")[2],
		utf8.char(65),
		bit32.band(6, 3),
		buffer.len(buffer.create(4)),
		math.map(1, 0, 2, 0, 10),
		vector.create(1, 2, 3)
end)

try("chatversion", function()
	local c = game:GetService("TextChatService")
	return c.ChatVersion, c:FindFirstChild("TextChannels"), c.ChatInputBarConfiguration
end)

try("chatted", function()
	return player.Chatted,
		game:GetService("TextChatService").MessageReceived,
		game:GetService("TextChatService").SendingMessage
end)

try("remotefunction", function()
	local f = Instance.new("RemoteFunction", game:GetService("ReplicatedStorage"))
	return f:InvokeServer("x")
end)

try("onclient", function()
	local e = Instance.new("RemoteEvent", game:GetService("ReplicatedStorage"))
	e.OnClientEvent:Connect(function() end)
	local f = Instance.new("RemoteFunction")
	f.OnClientInvoke = function() end

	return true
end)

try("idled", function()
	return player.Idled, game:GetService("GuiService").MenuOpened, game:GetService("UserInputService").WindowFocused
end)

try("virtualuser", function()
	return game:GetService("VirtualUser")
end)

try("teleportservice", function()
	game:GetService("TeleportService"):Teleport(1, player)
	return true
end)

try("characterstuff", function()
	local h = char.Humanoid

	return h:GetAppliedDescription().ClassName,
		h:GetAccessories(),
		char:FindFirstChild("Animate") ~= nil,
		h.RootPart == root,
		#h.Animator:GetPlayingAnimationTracks()
end)

try("applyimpulse", function()
	root:ApplyImpulse(Vector3.new(0, 100, 0))
	local p = root.Position
	task.wait(0.2)

	return root.Position - p, root.AssemblyLinearVelocity, root:GetMass(), root.AssemblyMass > 0
end)

try("networkowner", function()
	return root:GetNetworkOwner()
end)

try("camera", function()
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = CFrame.lookAt(Vector3.new(0, 10, 10), Vector3.zero)

	return cam.CFrame.LookVector, cam.Focus.Position, cam:GetRenderCFrame().Position, cam:ScreenPointToRay(0, 0).Origin
end)

try("getdescendants", function()
	return #game:GetDescendants() > 50,
		#workspace:QueryDescendants("BasePart"),
		char:FindFirstChildWhichIsA("BasePart") ~= nil,
		root:FindFirstAncestorOfClass("Model") == char
end)

try("signals", function()
	local e = Instance.new("BindableEvent")
	local c = e.Event:Once(function() end)
	e:Fire()
	task.wait()
	local p = e.Event:ConnectParallel(function() end)

	return c.Connected, p.Connected
end)

try("taskstuff", function()
	local t = task.delay(1, function() end)
	task.cancel(t)
	task.defer(function() end)
	task.spawn(function() end)

	return coroutine.status(t), wait(0.1)
end)

try("legacy", function()
	local n = 0

	spawn(function()
		n = 1
	end)

	delay(0, function() end)
	wait(0.1)

	return n, ypcall, version(), PluginManager, printidentity
end)

try("env", function()
	return getfenv().script == script,
		shared,
		_G,
		typeof(newproxy(true)),
		select("#", getfenv(0)),
		debug.traceback() ~= "",
		debug.info(1, "s"),
		debug.profilebegin("x")
end)

try("loadstring", function()
	return loadstring("return 1")
end)

try("marketplaceevents", function()
	return game:GetService("MarketplaceService").PromptGamePassPurchaseFinished
end)

try("humanoidprops", function()
	local h = char.Humanoid
	return h.CameraOffset, h.AutoRotate, h.PlatformStand, h.UseJumpPower, h.NameDisplayDistance, h.DisplayName
end)

try("destroyheight", function()
	return workspace.FallenPartsDestroyHeight, workspace.Gravity, workspace.StreamingEnabled
end)

try("lighting", function()
	local l = game:GetService("Lighting")
	l.Brightness = 5
	local b = Instance.new("BlurEffect", l)
	b.Size = 10
	local a = l:FindFirstChildOfClass("Atmosphere")

	return l.Brightness, l.FogEnd, l.Ambient, a
end)

try("soundservice", function()
	local s = game:GetService("SoundService")
	s:PlayLocalSound(Instance.new("Sound"))

	return s.RespectFilteringEnabled
end)

try("guiprops", function()
	local f = Instance.new("TextBox", gui)
	f.Text = "abc"
	f:CaptureFocus()
	local c = f.CursorPosition
	f:ReleaseFocus()

	return f:IsFocused(), c, game:GetService("UserInputService"):GetFocusedTextBox()
end)

try("tweenpos", function()
	local f = Instance.new("Frame", gui)
	f:TweenPosition(UDim2.fromOffset(10, 10), "Out", "Quad", 0.1, true)
	task.wait(0.3)

	return f.Position, f.AbsolutePosition
end)

print("done")