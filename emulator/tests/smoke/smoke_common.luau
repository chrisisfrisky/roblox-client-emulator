local function try(n, f)
	local r = table.pack(pcall(f))
	print(r[1] and "ok" or "ERR", n, table.unpack(r, 2, r.n))
end

local Players = game:GetService("Players")
local p = Players.LocalPlayer
local RS = game:GetService("RunService")

try("loaded", function()
	return game:IsLoaded(),
		game.Loaded,
		RS:IsStudio(),
		RS:IsClient(),
		RS:IsServer(),
		RS:IsRunning(),
		RS:IsRunMode(),
		RS:IsEdit()
end)

try("version", function()
	return version(),
		_VERSION,
		gcinfo() > 0,
		collectgarbage("count") > 0,
		os.clock() >= 0,
		os.time(),
		os.date("!%Y-%m-%d", 0),
		tick() > 0,
		time(),
		elapsedTime() > 0,
		UserSettings,
		settings,
		PluginManager
end)

try("ping", function()
	return p:GetNetworkPing(), workspace.DistributedGameTime, workspace:GetServerTimeNow() > 0
end)

try("kick", function()
	return p.Kick,
		typeof(p.Idled),
		p:IsInGroup(1),
		p:GetRankInGroup(1),
		p:GetRoleInGroup(1),
		p.MembershipType,
		p.AccountAge,
		p.LocaleId,
		p:IsFriendsWith(1)
end)

try("friends", function()
	return #p:GetFriendsOnline(),
		Players:GetNameFromUserIdAsync(1),
		Players:GetUserIdFromNameAsync("Roblox"),
		Players.MaxPlayers,
		#Players:GetPlayers()
end)

try("thumb", function()
	return Players:GetUserThumbnailAsync(p.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
end)

try("userinfo", function()
	return game:GetService("UserService"):GetUserInfosByUserIdsAsync({ 1 })[1].Username
end)

try("product", function()
	local i = game:GetService("MarketplaceService"):GetProductInfo(1818)
	return i.Name, i.Creator and i.Creator.Id, i.PriceInRobux, i.AssetTypeId
end)

try("pass", function()
	return game:GetService("MarketplaceService"):UserOwnsGamePassAsync(p.UserId, 1),
		game:GetService("MarketplaceService"):PlayerOwnsAsset(p, 1)
end)

try("mouse", function()
	local m = p:GetMouse()
	m.Icon = "rbxassetid://1"

	return m.X, m.Y, m.Hit, m.Target, m.UnitRay, m.Origin, m.TargetSurface, m.ViewSizeX, m.ViewSizeY
end)

try("camera", function()
	local c = workspace.CurrentCamera

	return c:WorldToViewportPoint(Vector3.zero),
		c:WorldToScreenPoint(Vector3.zero),
		c:ViewportPointToRay(1, 1),
		c:ScreenPointToRay(1, 1),
		c.ViewportSize,
		c.DiagonalFieldOfView,
		#c:GetPartsObscuringTarget({ Vector3.zero }, {})
end)

try("uis", function()
	local U = game:GetService("UserInputService")

	return U:GetMouseLocation(),
		U:GetMouseDelta(),
		U.TouchEnabled,
		U.VREnabled,
		U.GamepadEnabled,
		U.MouseBehavior,
		U:GetFocusedTextBox(),
		U:GetLastInputType(),
		#U:GetKeysPressed()
end)

try("uis2", function()
	local U = game:GetService("UserInputService")
	return U.PreferredInput, U:GetNavigationGamepads(), U.OnScreenKeyboardVisible, U.AccelerometerEnabled
end)

try("gui", function()
	local g = Instance.new("ScreenGui")
	g.Parent = p.PlayerGui
	local l = Instance.new("TextLabel")
	l.Parent = g
	l.Size = UDim2.fromScale(0.5, 0.5)
	l.Text = "hi"
	l.TextScaled = true
	task.wait()

	return l.AbsoluteSize, l.AbsolutePosition, l.TextBounds, l.TextFits, g.AbsoluteSize
end)

try("textservice", function()
	local T = game:GetService("TextService")
	return T:GetTextSize("hello world", 14, Enum.Font.Gotham, Vector2.new(1000, 1000))
end)

try("anim", function()
	local h = (p.Character or p.CharacterAdded:Wait()):WaitForChild("Humanoid")
	local a = Instance.new("Animation")
	a.AnimationId = "rbxassetid://1"
	local t = h:WaitForChild("Animator"):LoadAnimation(a)
	t:Play()
	task.wait(0.1)

	return t.IsPlaying, t.Length, t.TimePosition, #h:GetPlayingAnimationTracks(), t.Name, t.Priority
end)

try("char", function()
	local c = p.Character

	return c.PrimaryPart,
		c:GetPivot().Position,
		c.Humanoid.Health,
		c.Humanoid.WalkSpeed,
		c.Humanoid.JumpPower,
		c.Humanoid.JumpHeight,
		c.Humanoid.UseJumpPower,
		c.Humanoid:GetState(),
		c.Humanoid.MoveDirection,
		c.Humanoid.RigType
end)

try("light", function()
	local L = game:GetService("Lighting")
	return L.ClockTime, L.TimeOfDay, L.Brightness, L.Ambient, L:GetMinutesAfterMidnight()
end)

try("json", function()
	local H = game:GetService("HttpService")
	return H:JSONEncode({ a = 1, b = { 1, 2 }, c = "x" }), H:GenerateGUID(false), H:UrlEncode("a b&")
end)

try("httpenabled", function()
	return game:GetService("HttpService").HttpEnabled
end)

try("sound", function()
	local s = Instance.new("Sound")
	s.SoundId = "rbxassetid://1"
	s.Parent = workspace
	s:Play()
	task.wait(0.1)

	return s.IsPlaying, s.IsLoaded, s.TimeLength, s.PlaybackLoudness, s.TimePosition
end)

try("content", function()
	local C = game:GetService("ContentProvider")
	C:PreloadAsync({ "rbxassetid://1" })

	return C.RequestQueueSize, C:GetAssetFetchStatus("rbxassetid://1")
end)

try("terrain", function()
	return workspace.Terrain:WorldToCell(Vector3.zero),
		workspace.Terrain:GetMaterialColor(Enum.Material.Grass),
		workspace.Gravity,
		workspace.FallenPartsDestroyHeight,
		workspace.StreamingEnabled
end)

try("ray", function()
	local part = Instance.new("Part")
	part.Anchored = true
	part.Position = Vector3.new(0, 10, 0)
	part.Size = Vector3.new(10, 1, 10)
	part.Parent = workspace
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = { p.Character }
	local r = workspace:Raycast(Vector3.new(0, 20, 0), Vector3.new(0, -30, 0), rp)

	return r and r.Instance, r and r.Position, r and r.Normal, r and r.Material, r and r.Distance
end)

try("findray", function()
	return workspace:FindPartOnRayWithIgnoreList(
		Ray.new(Vector3.new(0, 20, 0), Vector3.new(0, -30, 0)),
		{ p.Character }
	)
end)

try("region", function()
	return #workspace:FindPartsInRegion3(Region3.new(Vector3.new(-5, -5, -5), Vector3.new(5, 15, 5)), nil, 100),
		#workspace:GetPartBoundsInRadius(Vector3.new(0, 10, 0), 5)
end)

try("debug", function()
	return debug.traceback(), debug.info(1, "slnaf")
end)

try("script", function()
	return script:GetFullName(), script.ClassName, script.Disabled, script.Enabled
end)

try("source", function()
	return script.Source
end)

try("setcore", function()
	local S = game:GetService("StarterGui")
	S:SetCore("SendNotification", { Title = "a", Text = "b" })
	S:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)

	return S:GetCoreGuiEnabled(Enum.CoreGuiType.Chat)
end)

try("loading", function()
	game:GetService("ReplicatedFirst"):RemoveDefaultLoadingScreen()
	return game:GetService("ContentProvider").BaseUrl
end)

try("gamesettings", function()
	local s = UserSettings():GetService("UserGameSettings")
	return s.SavedQualityLevel, s.MasterVolume, s.MouseSensitivity, s.RotationType, s.ComputerMovementMode
end)

try("signals", function()
	local n = 0

	local c = RS.RenderStepped:Connect(function(dt)
		n += 1
	end)

	task.wait(0.2)
	c:Disconnect()
	RS.Heartbeat:Wait()
	RS.Stepped:Wait()
	RS.PreRender:Wait()
	RS.PostSimulation:Wait()

	return n, c.Connected
end)

try("once", function()
	local b = Instance.new("BindableEvent")
	local n = 0

	b.Event:Once(function()
		n += 1
	end)

	b:Fire()
	b:Fire()

	task.spawn(function()
		task.wait(0.1)
		b:Fire(7)
	end)

	return n, b.Event:Wait()
end)

try("localization", function()
	local L = game:GetService("LocalizationService")
	return L.RobloxLocaleId, L.SystemLocaleId, L:GetCountryRegionForPlayerAsync(p)
end)

try("policy", function()
	local i = game:GetService("PolicyService"):GetPolicyInfoForPlayerAsync(p)
	return i.ArePaidRandomItemsRestricted, i.IsSubjectToChinaPolicies
end)

try("gs", function()
	local G = game:GetService("GuiService")
	return G:GetGuiInset(), G.MenuIsOpen, G:IsTenFootInterface(), G.PreferredTransparency, G.ReducedMotionEnabled
end)

try("haptic", function()
	return game:GetService("HapticService"):IsVibrationSupported(Enum.UserInputType.Gamepad1)
end)

try("badge", function()
	return game:GetService("BadgeService"):UserHasBadgeAsync(p.UserId, 1)
end)

try("social", function()
	return game:GetService("SocialService"):CanSendGameInviteAsync(p)
end)

try("groups", function()
	return game:GetService("GroupService"):GetGroupInfoAsync(1).Name,
		#game:GetService("GroupService"):GetGroupsAsync(p.UserId)
end)

try("highlight", function()
	local h = Instance.new("Highlight")
	h.Adornee = p.Character
	h.Parent = p.PlayerGui
	local b = Instance.new("BillboardGui")
	b.Adornee = p.Character.Head
	local v = Instance.new("ViewportFrame")
	local w = Instance.new("WorldModel", v)

	return h.FillColor, b.Size
end)

try("chat", function()
	local T = game:GetService("TextChatService")
	local got

	T.MessageReceived:Connect(function(m)
		got = m.Text
	end)

	T.TextChannels.RBXGeneral:SendAsync("hi")
	task.wait(0.1)

	return T.ChatInputBarConfiguration.TargetTextChannel, got
end)