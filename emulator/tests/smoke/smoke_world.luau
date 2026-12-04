local function try(name, f)
	local r = table.pack(pcall(f))
	local out = {}

	for i = 2, r.n do
		out[#out + 1] = tostring(r[i])
	end

	print(r[1] and "ok" or "ERR", name, table.concat(out, " | "))
end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Run = game:GetService("RunService")
local player = Players.LocalPlayer
local char = player.Character or player.CharacterAdded:Wait()
local hum = char:WaitForChild("Humanoid")
local root = char:WaitForChild("HumanoidRootPart")
local cam = workspace.CurrentCamera
local gui = Instance.new("ScreenGui", player:WaitForChild("PlayerGui"))

try("pivotrig", function()
	char:PivotTo(CFrame.new(0, 10, 0))
	return root.Position, char.Head.Position
end)

try("modelmoveto", function()
	char:MoveTo(Vector3.new(0, 3, 0))
	return root.Position, char.Head.Position
end)

try("raycast", function()
	return workspace:Raycast(root.Position, Vector3.new(0, -50, 0))
end)

try("floormat", function()
	return hum.FloorMaterial, hum.SeatPart, hum.Sit
end)

try("velocity", function()
	root.AssemblyLinearVelocity = Vector3.new(0, 50, 0)
	task.wait(0.5)

	return root.Position, root.AssemblyLinearVelocity, root.Velocity
end)

try("fall", function()
	local p = Instance.new("Part", workspace)
	p.Position = Vector3.new(0, 50, 0)
	task.wait(1)

	return p.Position, p.AssemblyLinearVelocity
end)

try("touched", function()
	local a = Instance.new("Part", workspace)
	a.Anchored = true
	a.Position = root.Position
	local n = 0

	a.Touched:Connect(function()
		n += 1
	end)

	task.wait(0.3)
	return n, #a:GetTouchingParts(), #workspace:GetPartsInPart(a)
end)

try("anim", function()
	local a = Instance.new("Animation")
	a.AnimationId = "rbxassetid://1"
	local t = hum:WaitForChild("Animator"):LoadAnimation(a)
	local got = {}

	t.Stopped:Connect(function()
		got[#got + 1] = "s"
	end)

	t.Ended:Connect(function()
		got[#got + 1] = "e"
	end)

	t:Play()
	local p = t.IsPlaying
	task.wait(1.5)

	return p, t.IsPlaying, t.Length, table.concat(got), #hum.Animator:GetPlayingAnimationTracks()
end)

try("sound", function()
	local s = Instance.new("Sound", workspace)
	s.SoundId = "rbxassetid://1"
	s:Play()

	return s.IsPlaying, s.TimeLength, s.PlaybackLoudness, s.IsLoaded
end)

try("content", function()
	game:GetService("ContentProvider"):PreloadAsync({ gui })
	return true
end)

try("http", function()
	local H = game:GetService("HttpService")

	return H:JSONEncode({ a = 1, b = { 1, 2 } }),
		H:JSONDecode('{"x":[1]}').x[1],
		#H:GenerateGUID(false),
		H:UrlEncode("a b")
end)

try("httpget", function()
	return game:HttpGet("https://example.com")
end)

try("leaderstats", function()
	return player:FindFirstChild("leaderstats"),
		player.UserId,
		player.AccountAge,
		player.MembershipType,
		player.LocaleId,
		player.FollowUserId
end)

try("playergui", function()
	return #player.PlayerGui:GetChildren(), player.PlayerScripts.Name, player.Backpack.Name
end)

try("viewport", function()
	return cam.ViewportSize, cam:WorldToViewportPoint(root.Position), cam:ViewportPointToRay(10, 10).Direction
end)

try("guiabs", function()
	local f = Instance.new("Frame", gui)
	f.Size = UDim2.fromScale(0.5, 0.5)

	return f.AbsoluteSize, f.AbsolutePosition, gui.AbsoluteSize, cam.ViewportSize
end)

try("listlayout", function()
	local f = Instance.new("Frame", gui)
	f.Size = UDim2.fromOffset(200, 200)
	local l = Instance.new("UIListLayout", f)
	l.Padding = UDim.new(0, 5)
	local a = Instance.new("Frame", f)
	a.Size = UDim2.fromOffset(20, 20)
	local b = a:Clone()
	b.Parent = f

	return a.AbsolutePosition, b.AbsolutePosition, l.AbsoluteContentSize
end)

try("gridlayout", function()
	local f = Instance.new("Frame", gui)
	f.Size = UDim2.fromOffset(200, 200)
	local l = Instance.new("UIGridLayout", f)
	local a = Instance.new("Frame", f)
	local b = Instance.new("Frame", f)

	return a.AbsoluteSize, b.AbsolutePosition, l.AbsoluteContentSize
end)

try("padding", function()
	local f = Instance.new("Frame", gui)
	f.Size = UDim2.fromOffset(200, 200)
	local p = Instance.new("UIPadding", f)
	p.PaddingLeft = UDim.new(0, 10)
	local a = Instance.new("Frame", f)

	return a.AbsolutePosition
end)

try("uiscale", function()
	local f = Instance.new("Frame", gui)
	f.Size = UDim2.fromOffset(100, 100)
	Instance.new("UIScale", f).Scale = 2

	return f.AbsoluteSize
end)

try("textbounds", function()
	local t = Instance.new("TextLabel", gui)
	t.Text = "hello world"

	return t.TextBounds, t.TextFits
end)

try("textboundsasync", function()
	local P = Instance.new("GetTextBoundsParams")
	P.Text = "hi"
	P.Size = 14

	return game:GetService("TextService"):GetTextBoundsAsync(P)
end)

try("guiat", function()
	return #player.PlayerGui:GetGuiObjectsAtPosition(5, 5), game:GetService("GuiService").MenuIsOpen
end)

try("tweenwait", function()
	local t = game:GetService("TweenService"):Create(root, TweenInfo.new(0.1), { Transparency = 1 })
	t:Play()

	return t.Completed:Wait(), root.Transparency
end)

try("debris", function()
	local p = Instance.new("Part", workspace)
	game:GetService("Debris"):AddItem(p, 0.1)
	task.wait(0.3)

	return p.Parent
end)

try("bindables", function()
	local e = Instance.new("BindableEvent")
	local g

	e.Event:Connect(function(x)
		g = x
	end)

	e:Fire(5)
	local f = Instance.new("BindableFunction")

	f.OnInvoke = function(a)
		return a + 1
	end

	task.wait()
	return g, f:Invoke(1)
end)

try("remotes", function()
	local r = Instance.new("RemoteEvent", RS)
	r:FireServer(1, root)
	local u = Instance.new("UnreliableRemoteEvent", RS)
	u:FireServer(buffer.create(2))

	return true
end)

try("stepped", function()
	local a = Run.RenderStepped:Wait()
	Run:BindToRenderStep("z", Enum.RenderPriority.Camera.Value, function() end)
	Run:UnbindFromRenderStep("z")

	return a > 0, Run.Heartbeat:Wait() > 0, Run.PreRender:Wait() > 0
end)

try("clock", function()
	return os.clock() > 0,
		tick() > 1e9,
		time() > 0,
		elapsedTime() > 0,
		os.time() > 1e9,
		DateTime.now().UnixTimestamp > 1e9,
		workspace:GetServerTimeNow() > 1e9
end)

try("memory", function()
	local S = game:GetService("Stats")
	return gcinfo() > 0, S.DataReceiveKbps, S.HeartbeatTimeMs, player:GetNetworkPing()
end)

try("scriptinfo", function()
	return script.Name, script.Parent, script.Enabled, script.Disabled
end)

try("coregui", function()
	return #game:GetService("CoreGui"):GetChildren()
end)

try("setcore", function()
	local S = game:GetService("StarterGui")
	S:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)

	return S:GetCoreGuiEnabled(Enum.CoreGuiType.Backpack)
end)

try("loghistory", function()
	print("zz")
	warn("ww")
	local h = game:GetService("LogService"):GetLogHistory()

	return #h, h[#h] and h[#h].message, h[#h] and h[#h].messageType
end)

try("gameids", function()
	return game.PlaceId, #game.JobId, game.GameId, game.PlaceVersion, game.CreatorId, game.CreatorType, game:IsLoaded()
end)

try("settings", function()
	return UserSettings():GetService("UserGameSettings").SavedQualityLevel
end)

try("collision", function()
	local P = game:GetService("PhysicsService")
	return P:IsCollisionGroupRegistered("Default"), root.CollisionGroup
end)

try("region", function()
	return #workspace:GetPartBoundsInRadius(root.Position, 5),
		#workspace:FindPartsInRegion3(Region3.new(root.Position - Vector3.one, root.Position + Vector3.one))
end)

try("findpartonray", function()
	return workspace:FindPartOnRay(Ray.new(root.Position, Vector3.new(0, -100, 0)), char)
end)

try("obscuring", function()
	return #cam:GetPartsObscuringTarget({ root.Position }, {})
end)

try("scaleto", function()
	local m = Instance.new("Model", workspace)
	local p = Instance.new("Part", m)
	p.Anchored = true
	p.Position = Vector3.new(1, 2, 3)
	m.PrimaryPart = p
	m:ScaleTo(2)

	return m:GetScale(), p.Size, m.WorldPivot.Position
end)

try("weldfollow", function()
	local a = Instance.new("Part", workspace)
	a.Anchored = true
	local b = Instance.new("Part", workspace)
	b.Position = Vector3.new(5, 0, 0)
	local w = Instance.new("WeldConstraint", a)
	w.Part0 = a
	w.Part1 = b
	a.CFrame = CFrame.new(0, 10, 0)

	return b.Position
end)

try("bodyvelocity", function()
	local v = Instance.new("BodyVelocity", root)
	v.MaxForce = Vector3.one * 1e9
	v.Velocity = Vector3.new(10, 0, 0)
	local p = root.Position
	task.wait(0.5)
	local q = root.Position
	v:Destroy()

	return q - p
end)

try("linearvelocity", function()
	local at = Instance.new("Attachment", root)
	local v = Instance.new("LinearVelocity", root)
	v.Attachment0 = at
	v.VectorVelocity = Vector3.new(10, 0, 0)
	v.MaxForce = 1e9
	local p = root.Position
	task.wait(0.5)
	local q = root.Position
	v:Destroy()

	return q - p
end)

try("clientid", function()
	return #game:GetService("RbxAnalyticsService"):GetClientId()
end)

try("textchat", function()
	local c = game:GetService("TextChatService")
	return c:FindFirstChild("TextChatInputBarConfiguration"), c:FindFirstChild("TextChannels")
end)

try("guiservice", function()
	local G = game:GetService("GuiService")
	return G.TopbarInset, G:IsTenFootInterface(), G.ViewportDisplaySize
end)

try("uisprops", function()
	local U = game:GetService("UserInputService")
	return U.MouseBehavior, U.MouseIconEnabled, U.PreferredInput, U:GetPlatform()
end)

try("jump", function()
	hum.Jump = true
	local y = root.Position.Y
	task.wait(0.2)

	return root.Position.Y > y, hum:GetState()
end)

try("walkdir", function()
	local p = root.Position

	for _ = 1, 30 do
		hum:Move(Vector3.new(1, 0, 0))
		task.wait()
	end

	return (root.Position - p).X > 1, hum.MoveDirection
end)

try("localmodifier", function()
	root.LocalTransparencyModifier = 1
	hum.WalkSpeed = 100

	return hum.WalkSpeed, hum.JumpPower, hum.JumpHeight, hum.HipHeight, hum.RigType
end)

print("done")