local function try(n, f)
	local r = table.pack(pcall(f))
	print(r[1] and "ok" or "ERR", n, table.unpack(r, 2, r.n))
end

local function S(n)
	return game:GetService(n)
end

local Players, RS, UIS, TS = S("Players"), S("RunService"), S("UserInputService"), S("TweenService")
local p = Players.LocalPlayer
local char = p.Character or p.CharacterAdded:Wait()
local hum = char:WaitForChild("Humanoid")
local root = char:WaitForChild("HumanoidRootPart")
local camera = workspace.CurrentCamera
local mouse = p:GetMouse()

try("mouse", function()
	return mouse.X,
		mouse.Y,
		mouse.Hit.Position,
		mouse.Target,
		mouse.UnitRay.Direction,
		mouse.ViewSizeX,
		mouse.Icon,
		mouse.TargetFilter,
		mouse.TargetSurface,
		mouse.Origin.Position
end)

try("camera", function()
	local v, on = camera:WorldToViewportPoint(root.Position)
	local s = camera:WorldToScreenPoint(root.Position)
	local r = camera:ViewportPointToRay(10, 10)

	return v,
		on,
		s,
		r.Direction,
		camera:GetPartsObscuringTarget({ root.Position }, {}),
		camera.ViewportSize,
		camera.Focus.Position
end)

try("raycast", function()
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { char }
	params.FilterType = Enum.RaycastFilterType.Exclude
	local r = workspace:Raycast(root.Position, Vector3.new(0, -100, 0), params)

	return r and r.Instance, r and r.Material
end)

try("input state", function()
	return UIS:IsKeyDown(Enum.KeyCode.W),
		UIS:GetMouseLocation(),
		UIS.TouchEnabled,
		UIS.GamepadEnabled,
		UIS.MouseBehavior,
		UIS:GetFocusedTextBox(),
		UIS:GetLastInputType(),
		#UIS:GetKeysPressed(),
		UIS:GetPlatform()
end)

try("runservice", function()
	local n, d = 0

	local c = RS.RenderStepped:Connect(function(dt)
		n += 1
		d = dt
	end)

	task.wait(0.5)
	c:Disconnect()
	local s = RS.Stepped:Wait()

	return n, d, s, RS:IsClient(), RS:IsServer(), RS:IsRunning(), RS:IsRunMode(), RS:IsEdit(), c.Connected
end)

try("heartbeat once", function()
	local t = RS.Heartbeat:Once(function() end)
	local pre = RS.PreRender:Wait()
	local sim = RS.PreSimulation:Wait()
	local post = RS.PostSimulation:Wait()

	return t.Connected, pre > 0, sim > 0, post > 0
end)

try("stats", function()
	local st = S("Stats")

	return st.Network.ServerStatsItem["Data Ping"]:GetValue(),
		st:GetTotalMemoryUsageMb(),
		st.HeartbeatTimeMs,
		p:GetNetworkPing(),
		workspace:GetRealPhysicsFPS()
end)

try("gui", function()
	local g = Instance.new("ScreenGui")
	g.ResetOnSpawn = false
	g.IgnoreGuiInset = true
	g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	g.Parent = p:WaitForChild("PlayerGui")
	local f = Instance.new("Frame", g)
	f.Size = UDim2.fromScale(0.5, 0.5)
	f.Position = UDim2.fromOffset(10, 20)
	f.Active = true
	f.Draggable = true
	local c = Instance.new("UICorner", f)
	c.CornerRadius = UDim.new(0, 8)
	Instance.new("UIStroke", f).Thickness = 2
	local gr = Instance.new("UIGradient", f)
	gr.Color = ColorSequence.new(Color3.new(1, 0, 0), Color3.new(0, 0, 1))
	local b = Instance.new("TextButton", f)
	b.Text = "hi"
	b.RichText = true
	b.Font = Enum.Font.GothamBold
	b.AutoButtonColor = false
	b.MouseButton1Click:Connect(function() end)
	b.Activated:Connect(function() end)
	b.MouseEnter:Connect(function() end)
	b.InputBegan:Connect(function() end)

	return f.AbsoluteSize, f.AbsolutePosition, b.TextBounds, b.ContentText, g.AbsoluteSize
end)

try("gui tween", function()
	local f = Instance.new("Frame", p.PlayerGui:FindFirstChildOfClass("ScreenGui"))
	local ok = f:TweenSizeAndPosition(UDim2.fromScale(1, 1), UDim2.new(), "Out", "Quad", 0.2, true)

	local t = TS:Create(
		f,
		TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.InOut),
		{ BackgroundColor3 = Color3.new(), BackgroundTransparency = 0.5, Rotation = 90 }
	)

	t:Play()
	t.Completed:Wait()

	return ok, f.Rotation, t.PlaybackState
end)

try("starter gui", function()
	local SG = S("StarterGui")
	SG:SetCore("SendNotification", { Title = "a", Text = "b", Duration = 3 })
	SG:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)

	return SG:GetCoreGuiEnabled(Enum.CoreGuiType.Chat), SG.ResetPlayerGuiOnSpawn
end)

try("highlight", function()
	local h = Instance.new("Highlight")
	h.Adornee = char
	h.FillColor = Color3.new(1, 0, 0)
	h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	h.Parent = char
	local bb = Instance.new("BillboardGui", root)
	bb.AlwaysOnTop = true
	bb.Size = UDim2.fromOffset(100, 20)
	bb.StudsOffset = Vector3.new(0, 2, 0)
	local box = Instance.new("BoxHandleAdornment", root)
	box.Adornee = root
	box.ZIndex = 5
	local sel = Instance.new("SelectionBox", root)
	sel.Adornee = root
	local beam = Instance.new("Beam", root)
	local trail = Instance.new("Trail", root)
	local pe = Instance.new("ParticleEmitter", root)
	pe:Emit(5)
	trail:Clear()
	pe:Clear()

	return h.Parent, bb.AbsoluteSize
end)

try("lighting", function()
	local L = S("Lighting")
	L.ClockTime = 14
	L.FogEnd = 1e6
	L.Brightness = 2
	L.GlobalShadows = false
	L.Ambient = Color3.new(1, 1, 1)

	return L.TimeOfDay, L:GetMinutesAfterMidnight(), L:GetSunDirection(), #L:GetChildren()
end)

try("players", function()
	local list = Players:GetPlayers()

	return #list,
		Players.MaxPlayers,
		p.Name,
		p.UserId,
		p.Team,
		p.AccountAge,
		p.MembershipType,
		p:IsFriendsWith(1),
		p:GetRankInGroup(1),
		p:GetRoleInGroup(1),
		p.FollowUserId,
		p.LocaleId,
		p.CameraMode,
		p.CameraMaxZoomDistance,
		p:DistanceFromCharacter(Vector3.new())
end)

try("name lookups", function()
	return Players:GetNameFromUserIdAsync(1),
		Players:GetUserIdFromNameAsync("Roblox"),
		Players:GetUserThumbnailAsync(p.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size420x420)
end)

try("userservice", function()
	return S("UserService"):GetUserInfosByUserIdsAsync({ 1 })
end)

try("group service", function()
	return S("GroupService"):GetGroupInfoAsync(1), S("GroupService"):GetGroupsAsync(p.UserId)
end)

try("market", function()
	local M = S("MarketplaceService")
	return M:UserOwnsGamePassAsync(p.UserId, 1), M:GetProductInfo(1).Name, M:PlayerOwnsAsset(p, 1)
end)

try("teleport", function()
	local T = S("TeleportService")
	T:Teleport(game.PlaceId, p)
	T:TeleportToPlaceInstance(game.PlaceId, game.JobId, p)

	return T:GetTeleportSetting("a"), T:GetLocalPlayerTeleportData()
end)

try("http", function()
	local H = S("HttpService")
	return H:JSONDecode('{"a":[1,null,3]}').a[3], H:GenerateGUID(false):len(), H:UrlEncode("a b&c"), H.HttpEnabled
end)

try("guiservice", function()
	local G = S("GuiService")
	return G:GetGuiInset(), G.MenuIsOpen, G.SelectedObject, G:IsTenFootInterface()
end)

try("vim", function()
	local v = S("VirtualInputManager")
	return v.Name
end)

try("virtualuser", function()
	local v = S("VirtualUser")

	p.Idled:Connect(function()
		v:CaptureController()
		v:ClickButton2(Vector2.new())
	end)

	return v.Name
end)

try("coregui", function()
	local c = S("CoreGui")
	return c.Name, c:FindFirstChild("RobloxGui")
end)

try("sound", function()
	local s = Instance.new("Sound", workspace)
	s.SoundId = "rbxassetid://1"
	s.Volume = 1
	s.Looped = true
	s:Play()
	task.wait(0.2)
	local at, playing, loaded = s.TimePosition, s.IsPlaying, s.IsLoaded
	s:Stop()
	S("SoundService"):PlayLocalSound(s)

	return at > 0, playing, loaded, s.TimeLength
end)

try("humanoid", function()
	hum.WalkSpeed = 50
	hum.JumpPower = 100
	hum:ChangeState(Enum.HumanoidStateType.Jumping)
	hum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	hum:EquipTool(Instance.new("Tool", p.Backpack))
	hum:UnequipTools()
	local d = hum:GetAppliedDescription()
	hum:Move(Vector3.new(1, 0, 0), true)
	task.wait(0.2)
	hum:Move(Vector3.zero)

	return hum:GetState(), hum:GetStateEnabled(Enum.HumanoidStateType.Dead), d.Head, hum.SeatPart, hum.RootPart
end)

try("teleport char", function()
	root.CFrame = CFrame.new(0, 50, 0)
	root.AssemblyLinearVelocity = Vector3.zero
	root.Anchored = true
	task.wait(0.2)
	local at = root.Position
	root.Anchored = false
	char:PivotTo(CFrame.new(10, 5, 10))

	return at, root.Position, hum.FloorMaterial
end)

try("bodymovers", function()
	local bv = Instance.new("BodyVelocity", root)
	bv.MaxForce = Vector3.one * 1e9
	bv.Velocity = Vector3.new(0, 10, 0)
	local bg = Instance.new("BodyGyro", root)
	bg.CFrame = camera.CFrame
	local lv = Instance.new("LinearVelocity", root)
	lv.Attachment0 = root:FindFirstChildOfClass("Attachment")
	local ao = Instance.new("AlignOrientation", root)
	local vf = Instance.new("VectorForce", root)
	task.wait(0.2)
	local y = root.Position.Y
	bv:Destroy()
	bg:Destroy()

	return y > 5
end)

try("noclip", function()
	local n = 0

	for _, d in char:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			n += 1
		end
	end

	return n
end)

try("find", function()
	return workspace:FindFirstChild(p.Name) == char,
		workspace:FindFirstChildWhichIsA("Model"),
		game:FindService("Players").Name,
		char:FindFirstAncestorOfClass("Workspace"),
		root:FindFirstAncestorWhichIsA("Model"),
		root:GetFullName(),
		#game:GetDescendants() > 100
end)

try("debounce", function()
	local n = 0

	root.Touched:Connect(function()
		n += 1
	end)

	local pt = Instance.new("Part", workspace)
	pt.Anchored = true
	pt.Size = Vector3.one * 10
	pt.CFrame = root.CFrame
	task.wait(0.2)

	return n > 0, #pt:GetTouchingParts() > 0, #workspace:GetPartsInPart(pt) > 0
end)

try("pathfind", function()
	local path = S("PathfindingService"):CreatePath()
	path:ComputeAsync(root.Position, root.Position + Vector3.new(20, 0, 0))

	return path.Status, #path:GetWaypoints()
end)

try("datetime", function()
	return DateTime.now():FormatUniversalTime("YYYY-MM-DD", "en-us") ~= nil,
		os.date("%H") ~= nil,
		os.clock() >= 0,
		time() > 0,
		workspace:GetServerTimeNow() > 0
end)

try("task", function()
	local co = task.spawn(function()
		task.wait(10)
	end)

	task.cancel(co)
	local d = task.defer(function() end)
	task.synchronize()
	task.desynchronize()

	return coroutine.status(co), typeof(d)
end)

try("respawn", function()
	local added

	p.CharacterAdded:Once(function(c)
		added = c
	end)

	hum:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
	local died = false

	hum.Died:Once(function()
		died = true
	end)

	hum.Health = 0
	task.wait(7)

	return died, added ~= nil, added and added.Name, p.Character == added
end)