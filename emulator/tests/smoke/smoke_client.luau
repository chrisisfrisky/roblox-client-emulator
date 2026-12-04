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

local Players = S("Players")
local player = Players.LocalPlayer
local char = player.Character or player.CharacterAdded:Wait()
local root = char:WaitForChild("HumanoidRootPart")
local hum = char:WaitForChild("Humanoid")
local cam = workspace.CurrentCamera
local pg = player:WaitForChild("PlayerGui")
local gui = Instance.new("ScreenGui", pg)
local f = Instance.new("Frame", gui)
f.Size = UDim2.fromOffset(100, 100)

try("textservice", function()
	return S("TextService"):GetTextSize("hello", 14, Enum.Font.SourceSans, Vector2.new(1000, 1000))
end)

try("textbounds", function()
	local p = Instance.new("GetTextBoundsParams")
	p.Text = "hello"
	p.Size = 14
	p.Width = 100

	return S("TextService"):GetTextBoundsAsync(p)
end)

try("filter", function()
	return S("TextService").FilterStringAsync
end)

try("guiservice", function()
	local G = S("GuiService")

	return G:GetGuiInset(),
		G.TopbarInset,
		G.MenuIsOpen,
		G:IsTenFootInterface(),
		G.SelectedObject,
		G.PreferredTransparency,
		G.ReducedMotionEnabled,
		G.ViewportDisplaySize
end)

try("guiservice2", function()
	local G = S("GuiService")
	G:SetGameplayPausedNotificationEnabled(false)
	G:SetEmotesMenuOpen(false)
	G:CloseInspectMenu()
	G.MenuOpened:Connect(function() end)

	return G:GetEmotesMenuOpen()
end)

try("startergui", function()
	local G = S("StarterGui")
	G:SetCore("SendNotification", { Title = "a", Text = "b" })
	G:SetCore("ResetButtonCallback", false)
	G:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	G:SetCore("TopbarEnabled", false)

	return G:GetCore("PointsNotificationsActive"), G:GetCoreGuiEnabled(Enum.CoreGuiType.Backpack)
end)

try("chatsys", function()
	local T = S("TextChatService")
	local ch = T:FindFirstChild("TextChannels")

	return T.ChatVersion, ch, T.MessageReceived, T.OnIncomingMessage
end)

try("textchannel", function()
	local c = Instance.new("TextChannel")
	c.Parent = workspace

	return c.SendAsync, c.DisplaySystemMessage ~= nil
end)

try("lighting", function()
	local L = S("Lighting")
	return L.ClockTime, L.TimeOfDay, L.Brightness, L:GetSunDirection(), L:GetMinutesAfterMidnight(), L.FogEnd
end)

try("soundservice", function()
	local s = Instance.new("Sound")
	S("SoundService"):PlayLocalSound(s)

	return S("SoundService").RespectFilteringEnabled, s.IsLoaded, s.TimeLength
end)

try("sounds2", function()
	local s = Instance.new("Sound", workspace)
	s.SoundId = "rbxassetid://1"
	s.Loaded:Connect(function() end)
	s:Play()
	s:Pause()
	s:Resume()

	return s.IsPlaying, s.IsPaused, s.PlaybackLoudness
end)

try("http", function()
	local H = S("HttpService")

	return #H:GenerateGUID(false),
		H:JSONEncode({ a = 1, b = { 1, 2 } }),
		H:JSONDecode('{"x":[1,2]}').x[2],
		H:UrlEncode("a b&")
end)

try("market", function()
	local M = S("MarketplaceService")
	M.PromptProductPurchaseFinished:Connect(function() end)
	M:PromptProductPurchase(player, 1)
	M:PromptGamePassPurchase(player, 1)
	M:PromptPurchase(player, 1)

	return M:UserOwnsGamePassAsync(player.UserId, 1), M:GetProductInfo(1).Name, M:PlayerOwnsAsset(player, 1)
end)

try("market2", function()
	local M = S("MarketplaceService")
	return M:GetProductInfoAsync(1, Enum.InfoType.Asset).Name, M:GetDeveloperProductsAsync() ~= nil
end)

try("badge", function()
	return S("BadgeService").UserHasBadgeAsync ~= nil, S("BadgeService"):GetBadgeInfoAsync(1).Name
end)

try("groups", function()
	return player:IsInGroup(1),
		player:GetRankInGroup(1),
		player:GetRoleInGroup(1),
		#S("GroupService"):GetGroupsAsync(player.UserId),
		player:IsInGroupAsync(1),
		player:GetRankInGroupAsync(1)
end)

try("friends", function()
	return player:IsFriendsWith(1),
		player:IsFriendsWithAsync(1),
		player:GetFriendsOnline(5),
		Players:GetFriendsAsync(player.UserId):GetCurrentPage(),
		player:GetFriendsOnlineAsync(1)
end)

try("playerapi", function()
	return Players:GetNameFromUserIdAsync(1),
		Players:GetUserIdFromNameAsync("Roblox"),
		Players:GetUserThumbnailAsync(1, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size420x420),
		Players:GetHumanoidDescriptionFromUserId(1),
		Players.MaxPlayers,
		Players.NumPlayers
end)

try("userinfo", function()
	return S("UserService"):GetUserInfosByUserIdsAsync({ 1 })[1].Username
end)

try("playerfields", function()
	return player.AccountAge,
		player.MembershipType,
		player.LocaleId,
		player.FollowUserId,
		player.UserId,
		player.DisplayName,
		player.HasVerifiedBadge,
		player.Team,
		player.TeamColor,
		player.Neutral,
		player.GameplayPaused
end)

try("playerfns", function()
	return player:GetNetworkPing(),
		player:GetMouse().Hit,
		player:DistanceFromCharacter(Vector3.new()),
		player:GetJoinData(),
		player:HasAppearanceLoaded(),
		player.CharacterAppearanceId
end)

try("policy", function()
	return S("PolicyService"):GetPolicyInfoForPlayerAsync(player).ArePaidRandomItemsRestricted,
		S("PolicyService"):CanViewBrandedContentAsync(player)
end)

try("social", function()
	return S("SocialService"):CanSendGameInviteAsync(player), S("SocialService").PromptGameInvite ~= nil
end)

try("voice", function()
	return S("VoiceChatService"):IsVoiceEnabledForUserIdAsync(player.UserId)
end)

try("avatar", function()
	local A = S("AvatarEditorService")
	return A.PromptSaveAvatar ~= nil, S("AvatarEditorService"):GetItemDetails(1, Enum.AvatarItemType.Asset)
end)

try("vr", function()
	local V = S("VRService")
	return V.VREnabled, V:GetUserCFrame(Enum.UserCFrame.Head), S("UserInputService").VREnabled
end)

try("haptic", function()
	local H = S("HapticService")
	H:SetMotor(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Large, 0.5)

	return H:IsVibrationSupported(Enum.UserInputType.Gamepad1),
		H:IsMotorSupported(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Large)
end)

try("uis", function()
	local U = S("UserInputService")

	return U.TouchEnabled,
		U.KeyboardEnabled,
		U.MouseEnabled,
		U.GamepadEnabled,
		U.MouseBehavior,
		U.MouseIconEnabled,
		U:GetMouseLocation(),
		U:IsKeyDown(Enum.KeyCode.W),
		U:GetFocusedTextBox(),
		#U:GetConnectedGamepads(),
		U:GetPlatform()
end)

try("uis2", function()
	local U = S("UserInputService")
	U.MouseBehavior = Enum.MouseBehavior.LockCenter
	U.InputBegan:Connect(function() end)
	U.WindowFocused:Connect(function() end)
	U.JumpRequest:Connect(function() end)
	U.TouchTapInWorld:Connect(function() end)
	U.LastInputTypeChanged:Connect(function() end)

	return U.PreferredInput,
		U:GetNavigationGamepads(),
		U:GetGamepadState(Enum.UserInputType.Gamepad1),
		U:GetDeviceRotation()
end)

try("cas", function()
	local C = S("ContextActionService")
	C:BindAction("a", function() end, true, Enum.KeyCode.E)
	C:SetTitle("a", "t")
	C:SetPosition("a", UDim2.new())
	C:SetImage("a", "")
	C:SetDescription("a", "d")
	local b = C:GetButton("a")
	local i = C:GetAllBoundActionInfo()
	C:UnbindAction("a")
	C:BindActionAtPriority("b", function() end, false, 5, Enum.KeyCode.F)

	return b, i.a ~= nil
end)

try("runservice", function()
	local R = S("RunService")
	R:BindToRenderStep("x", 200, function() end)
	R.RenderStepped:Wait()
	R:UnbindFromRenderStep("x")

	return R:IsClient(),
		R:IsServer(),
		R:IsStudio(),
		R.PreRender:Wait() > 0,
		R.PreSimulation:Wait() > 0,
		R.PostSimulation:Wait() > 0,
		R.Heartbeat:Wait() > 0,
		R.PreAnimation:Wait() > 0
end)

try("tween", function()
	local T = S("TweenService")
	local t = T:Create(f, TweenInfo.new(0.1), { Position = UDim2.fromOffset(10, 10) })
	t:Play()
	local state = t.Completed:Wait()

	return state,
		f.Position,
		t.PlaybackState,
		T:GetValue(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		T:SmoothDamp(0, 1, 0, 0.1)
end)

try("workspace", function()
	local p = RaycastParams.new()
	p.FilterDescendantsInstances = { char }
	p.FilterType = Enum.RaycastFilterType.Exclude

	return workspace:Raycast(root.Position, Vector3.new(0, -100, 0), p),
		#workspace:GetPartBoundsInRadius(root.Position, 5),
		workspace:GetServerTimeNow() > 0,
		workspace.Gravity,
		workspace.DistributedGameTime,
		workspace.StreamingEnabled,
		workspace:GetRealPhysicsFPS()
end)

try("oldrays", function()
	local r = Ray.new(root.Position, Vector3.new(0, -100, 0))

	return workspace:FindPartOnRay(r, char),
		workspace:FindPartOnRayWithIgnoreList(r, { char }),
		workspace:FindPartOnRayWithWhitelist(r, { char }),
		workspace:FindPartsInRegion3(Region3.new(Vector3.zero, Vector3.one), nil, 10),
		workspace:IsRegion3Empty(Region3.new(Vector3.zero, Vector3.one))
end)

try("terrain", function()
	local T = workspace.Terrain

	return T:WorldToCell(Vector3.new(1, 2, 3)),
		T:ReadVoxels(Region3.new(Vector3.zero, Vector3.new(8, 8, 8)), 4),
		T:CellCenterToWorld(0, 0, 0),
		T:GetMaterialColor(Enum.Material.Grass),
		T:CountCells()
end)

try("camera", function()
	local v, on = cam:WorldToViewportPoint(root.Position)
	local s = cam:WorldToScreenPoint(root.Position)

	return v,
		on,
		s,
		cam:ViewportPointToRay(1, 1).Direction.Magnitude > 0,
		cam:ScreenPointToRay(1, 1).Origin ~= nil,
		cam.ViewportSize,
		cam.CameraType,
		cam.CameraSubject,
		cam.FieldOfView,
		cam.Focus ~= nil
end)

try("camera2", function()
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = CFrame.lookAt(Vector3.new(0, 10, 10), Vector3.zero)
	cam:Interpolate(cam.CFrame, cam.Focus, 0)

	return cam:GetRenderCFrame(), cam:GetRoll(), cam:GetPanSpeed(), cam:GetTiltSpeed()
end)

try("camera3", function()
	cam:ZoomToExtents(CFrame.new(), Vector3.one)
	return nil
end)

try("stats", function()
	local St = S("Stats")

	return St:GetTotalMemoryUsageMb(),
		St.DataReceiveKbps,
		St.DataSendKbps,
		St.InstanceCount,
		St.PrimitivesCount,
		St.PhysicsReceiveKbps,
		St.Network.ServerStatsItem["Data Ping"]:GetValue()
end)

try("memory", function()
	local St = S("Stats")

	return St:GetMemoryUsageMbForTag(Enum.DeveloperMemoryTag.Gui),
		St.HeartbeatTimeMs,
		St.FrameTime,
		St.RenderCPUFrameTime
end)

try("gcinfo", function()
	return gcinfo() > 0, collectgarbage("count") > 0
end)

try("scriptcontext", function()
	local C = S("ScriptContext")
	C.Error:Connect(function() end)

	return true
end)

try("logservice", function()
	local L = S("LogService")
	L.MessageOut:Connect(function() end)

	return #L:GetLogHistory() >= 0
end)

try("teleport", function()
	local T = S("TeleportService")
	T.TeleportInitFailed:Connect(function() end)
	T:Teleport(1, player)
	local o = Instance.new("TeleportOptions")
	o:SetTeleportData({})

	return T:GetLocalPlayerTeleportData(),
		T:GetArrivingTeleportGui(),
		T:SetTeleportGui(gui),
		T:GetTeleportSetting("a"),
		T:SetTeleportSetting("a", 1)
end)

try("content", function()
	local C = S("ContentProvider")
	C:PreloadAsync({ f })

	return C.RequestQueueSize, C:GetAssetFetchStatus("rbxassetid://1"), C.BaseUrl
end)

try("insert", function()
	return S("InsertService").LoadAsset ~= nil, S("AssetService"):GetBundleDetailsAsync(1)
end)

try("assetservice", function()
	return S("AssetService"):CreateEditableImage({ Size = Vector2.new(4, 4) }).Size,
		S("AssetService"):CreateEditableMesh() ~= nil
end)

try("collection", function()
	local C = S("CollectionService")
	C:AddTag(f, "z")

	return #C:GetTagged("z"), C:HasTag(f, "z"), f:HasTag("z"), f:GetTags()[1], C:GetInstanceAddedSignal("z") ~= nil
end)

try("debris", function()
	local p = Instance.new("Part", workspace)
	S("Debris"):AddItem(p, 0.05)
	task.wait(0.2)

	return p.Parent
end)

try("pathfind", function()
	local P = S("PathfindingService"):CreatePath({ AgentRadius = 2 })
	P:ComputeAsync(root.Position, root.Position + Vector3.new(20, 0, 0))
	P.Blocked:Connect(function() end)

	return P.Status, #P:GetWaypoints()
end)

try("physics", function()
	local P = S("PhysicsService")
	return P.RegisterCollisionGroup, P:IsCollisionGroupRegistered("Default")
end)

try("proximity", function()
	local P = S("ProximityPromptService")
	P.PromptShown:Connect(function() end)
	P.PromptTriggered:Connect(function() end)

	return P.Enabled, P.MaxPromptsVisible
end)

try("localization", function()
	local L = S("LocalizationService")
	local t = L:GetTranslatorForPlayerAsync(player)

	return L.RobloxLocaleId, L.SystemLocaleId, t:Translate(game, "hi"), L:GetCountryRegionForPlayerAsync(player)
end)

try("analytics", function()
	local A = S("AnalyticsService")
	A:LogEconomyEvent(player, Enum.AnalyticsEconomyFlowType.Source, "c", 1, 1, "x")

	return true
end)

try("datastore", function()
	return S("DataStoreService"):GetDataStore("x")
end)

try("memorystore", function()
	return S("MemoryStoreService"):GetSortedMap("x")
end)

try("messaging", function()
	return S("MessagingService"):SubscribeAsync("x", function() end)
end)

try("serverstorage", function()
	return S("ServerStorage"):GetChildren(), #S("ServerScriptService"):GetChildren()
end)

try("replicated", function()
	local r = Instance.new("RemoteEvent")
	r.Parent = S("ReplicatedStorage")
	r:FireServer(1)
	local rf = Instance.new("RemoteFunction")
	rf.OnClientInvoke = function() end
	local u = Instance.new("UnreliableRemoteEvent")
	u:FireServer(buffer.create(4))
	local b = Instance.new("BindableFunction")

	b.OnInvoke = function(x)
		return x + 1
	end

	return b:Invoke(1)
end)

try("firebad", function()
	Instance.new("RemoteEvent"):FireAllClients()
end)

try("instances", function()
	return f:GetFullName(), nil
end)

try("instances2", function()
	return f:GetFullName(),
		f:FindFirstAncestorOfClass("ScreenGui").ClassName,
		f:FindFirstAncestorWhichIsA("LayerCollector") ~= nil,
		f:FindFirstChildWhichIsA("GuiObject", true),
		f:IsA("GuiBase2d"),
		#f:GetDescendants(),
		f.ClassName,
		f:GetActor(),
		f.UniqueId
end)

try("instances3", function()
	local c = f:Clone()
	c.AncestryChanged:Connect(function() end)
	c.Parent = gui
	c:ClearAllChildren()
	c:Destroy()

	return c.Parent, pcall(function()
		c.Parent = gui
	end)
end)

try("styled", function()
	local x = Instance.new("TextButton", gui)
	x.Activated:Connect(function() end)
	x.MouseButton1Click:Connect(function() end)
	x.MouseEnter:Connect(function() end)
	x.TouchTap:Connect(function() end)
	x.SelectionGained:Connect(function() end)

	return x.TextBounds, x.TextFits, x.AbsoluteSize, x.GuiState, x.AbsoluteRotation
end)

try("viewport", function()
	local v = Instance.new("ViewportFrame", gui)
	local c = Instance.new("Camera", v)
	v.CurrentCamera = c
	local w = Instance.new("WorldModel", v)

	return v.CurrentCamera ~= nil, w:Raycast(Vector3.zero, Vector3.yAxis)
end)

try("billboard", function()
	local b = Instance.new("BillboardGui", pg)
	b.Adornee = root
	local s = Instance.new("SurfaceGui", pg)

	return b.AbsoluteSize, s.AbsoluteSize, b.CurrentDistance
end)

try("tween2", function()
	return f:TweenSizeAndPosition(UDim2.new(), UDim2.new(), "Out", "Quad", 0.1, true)
end)

try("humanoid", function()
	return hum:GetState(),
		hum.FloorMaterial,
		hum.MoveDirection,
		hum.RigType,
		hum.RootPart,
		hum:GetAppliedDescription(),
		hum.WalkSpeed,
		hum.JumpPower,
		hum.UseJumpPower
end)

try("humanoid2", function()
	hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	hum:ChangeState(Enum.HumanoidStateType.Physics)
	hum:Move(Vector3.xAxis)
	hum:UnequipTools()
	hum.StateChanged:Connect(function() end)
	hum.Running:Connect(function() end)
	hum:AddAccessory(Instance.new("Accessory"))

	return hum:GetStateEnabled(Enum.HumanoidStateType.Jumping),
		hum:GetPlayingAnimationTracks(),
		hum:GetLimb(root),
		hum:GetBodyPartR15(root)
end)

try("character", function()
	return char:GetPivot().Position ~= nil,
		char:GetBoundingBox(),
		char:GetExtentsSize(),
		char.PrimaryPart,
		root.AssemblyLinearVelocity,
		root.Anchored
end)

try("character2", function()
	return root.AssemblyMass,
		root.Mass,
		root:GetTouchingParts(),
		root:GetConnectedParts()[1] ~= nil,
		root:GetJoints()[1] ~= nil,
		root:CanCollideWith(root),
		root:GetClosestPointOnSurface(Vector3.zero),
		root.CurrentPhysicalProperties
end)

try("backpack", function()
	local b = player:WaitForChild("Backpack")
	local t = Instance.new("Tool", b)
	t.RequiresHandle = false
	hum:EquipTool(t)

	return t.Parent == char
end)

try("replicatedfirst", function()
	local R = S("ReplicatedFirst")
	R:RemoveDefaultLoadingScreen()

	return game:IsLoaded(),
		game.PlaceId,
		game.GameId,
		game.JobId,
		game.PlaceVersion,
		game.CreatorId,
		game.CreatorType,
		game.PrivateServerId,
		game.PrivateServerOwnerId
end)

try("gamefns", function()
	return game.Loaded ~= nil, nil
end)

try("gamefns2", function()
	return game:GetObjects("rbxassetid://1")
end)

try("settings", function()
	return settings().Rendering,
		UserSettings():GetService("UserGameSettings").MasterVolume,
		UserSettings().GameSettings.SavedQualityLevel,
		UserSettings():IsUserFeatureEnabled("x")
end)

try("env", function()
	return version(),
		nil,
		elapsedTime() > 0,
		time(),
		tick() > 0,
		os.clock() >= 0,
		shared,
		_G,
		plugin,
		workspace == game.Workspace,
		typeof(newproxy(true))
end)

try("identity", function()
	printidentity("id")
	return PluginManager
end)

try("buffer", function()
	local b = buffer.fromstring("abcd")

	return buffer.readu32(b, 0),
		buffer.len(b),
		bit32.bxor(5, 3),
		table.freeze({}) ~= nil,
		vector and vector.magnitude(vector.create(1, 2, 2))
end)

try("serialization", function()
	local E = S("EncodingService")

	return buffer.len(E:Base64Encode(buffer.fromstring("hi"))),
		buffer.len(E:CompressBuffer(buffer.fromstring("hi"), Enum.CompressionAlgorithm.Zstd))
end)

try("gp", function()
	return S("GamepadService"):EnableGamepadCursor(nil), S("GamepadService"):DisableGamepadCursor()
end)

try("input", function()
	local p = S("UserInputService")
	return S("KeyboardService"), S("MouseService"), S("TouchInputService")
end)

try("notification", function()
	return S("ExperienceNotificationService"):CanPromptOptInAsync()
end)

try("capture", function()
	S("CaptureService"):CaptureScreenshot(function() end)
	return true
end)

try("marketing", function()
	return S("AvatarEditorService"):GetInventory({ Enum.AvatarAssetType.Hat })
end)

try("mouse", function()
	local m = player:GetMouse()
	m.Icon = "rbxassetid://1"
	m.TargetFilter = char

	return m.X, m.Y, m.Target, m.UnitRay, m.Origin, m.ViewSizeX, m.ViewSizeY, m.TargetSurface
end)

try("modelmove", function()
	local m = Instance.new("Model", workspace)
	local p = Instance.new("Part", m)
	m.PrimaryPart = p
	m:SetPrimaryPartCFrame(CFrame.new(1, 2, 3))
	m:PivotTo(CFrame.new(4, 5, 6))

	return m:GetPrimaryPartCFrame().Position, m:GetScale()
end)

try("welds", function()
	local a, b = Instance.new("Part", workspace), Instance.new("Part", workspace)
	local w = Instance.new("WeldConstraint", a)
	w.Part0 = a
	w.Part1 = b
	a:MakeJoints()
	a:BreakJoints()

	return w.Active, a:GetMass(), b.AssemblyRootPart
end)

try("raycastold", function()
	return S("RunService"):IsRunning(),
		S("Players"):GetPlayerFromCharacter(char),
		S("Players"):GetPlayers()[1] == player
end)

print("done")