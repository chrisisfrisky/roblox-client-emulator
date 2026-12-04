local function S(n)
	return game:GetService(n)
end

local plr = S("Players").LocalPlayer
local char = plr.Character or plr.CharacterAdded:Wait()
local root, hum = char:WaitForChild("HumanoidRootPart"), char:WaitForChild("Humanoid")
local V, CF = Vector3.new, CFrame.new

local function new(c, parent, props)
	local i = Instance.new(c)

	for k, v in props or {} do
		i[k] = v
	end

	i.Parent = parent
	return i
end

local function part(p)
	p = p or {}
	p.Anchored = true

	return new("Part", workspace, p)
end

local gui = new("ScreenGui", plr:WaitForChild("PlayerGui"))
local L = S("Lighting")

P("smooth1", function()
	return S("TweenService"):SmoothDamp(0, 10, 0, 0.5, nil, 0.1)
end)

P("smooth2", function()
	return S("TweenService"):SmoothDamp(0, 10, 3, 1, nil, 0.25)
end)

P("smoothmax", function()
	return S("TweenService"):SmoothDamp(0, 100, 0, 0.5, 10, 0.1)
end)

P("smoothv3", function()
	return S("TweenService"):SmoothDamp(V(), V(10, 0, 0), V(), 0.5, nil, 0.1)
end)

P("smoothcf", function()
	return S("TweenService"):SmoothDamp(CF(), CF(10, 0, 0), CF(), 0.5, nil, 0.1)
end)

for _, t in { { 0, 0 }, { 6, 0 }, { 12, 0 }, { 14, 41.733 }, { 18, 41.733 }, { 3, 20 }, { 12, 90 } } do
	P("sun " .. t[1] .. " " .. t[2], function()
		L.ClockTime = t[1]
		L.GeographicLatitude = t[2]

		return L:GetSunDirection(), L:GetMoonDirection()
	end)
end

P("terrain cells", function()
	local T = workspace.Terrain

	return T:WorldToCell(V(5, -3, 2)),
		T:CellCenterToWorld(1, 2, 3),
		T:CellCornerToWorld(1, 2, 3),
		T:GetCell(500, 500, 500)
end)

P("terrain color", function()
	return workspace.Terrain:GetMaterialColor(Enum.Material.Grass),
		workspace.Terrain:GetMaterialColor(Enum.Material.Sand)
end)

P("terrain read", function()
	local m, o = workspace.Terrain:ReadVoxels(Region3.new(V(500, 500, 500), V(508, 504, 512)), 4)
	return m.Size, o.Size, m[1][1][1], o[1][1][1]
end)

P("closest out", function()
	local p = part({ Size = V(4, 2, 6), CFrame = CF(100, 50, 0) })

	return p:GetClosestPointOnSurface(V(110, 50, 0)),
		p:GetClosestPointOnSurface(V(100, 50.5, 0)),
		p:GetClosestPointOnSurface(V(110, 60, 10))
end)

P("closest ball", function()
	local p = part({ Shape = Enum.PartType.Ball, Size = V(4, 4, 4), CFrame = CF(100, 60, 0) })
	return p:GetClosestPointOnSurface(V(110, 70, 0))
end)

P("cancollide", function()
	local a, b = part(), part()
	local x = a:CanCollideWith(b)
	b.CanCollide = false

	return x, a:CanCollideWith(b), a:CanCollideWith(a)
end)

P("resize", function()
	local p = part({ Size = V(4, 1, 2), CFrame = CF(200, 50, 0) })
	local ok = p:Resize(Enum.NormalId.Top, 2)

	return ok, p.Size, p.Position, p:Resize(Enum.NormalId.Right, -10), p.Size
end)

P("resize inc", function()
	local p = part({ Size = V(4, 1, 2) })
	return p.ResizeIncrement, p.ResizeableFaces
end)

P("translateby", function()
	local m = new("Model", workspace)
	local p = part({ Position = V(0, 80, 0) })
	p.Parent = m
	m:TranslateBy(V(1, 2, 3))

	return p.Position, m.WorldPivot.Position
end)

P("worldpivot", function()
	local m = new("Model", workspace)
	local p = part({ Position = V(5, 80, 5) })
	p.Parent = m
	local a = m.WorldPivot
	m.WorldPivot = CF(1, 1, 1)

	return a, m:GetPivot(), m:GetBoundingBox()
end)

P("worldpivot primary", function()
	local m = new("Model", workspace)
	local p = part({ Position = V(5, 80, 5) })
	p.Parent = m
	m.PrimaryPart = p

	return m.WorldPivot, m:GetPivot().Position
end)

P("worldpivot empty", function()
	local m = new("Model", workspace)
	return m.WorldPivot, m:GetPivot()
end)

P("modelcf", function()
	local m = new("Model", workspace)
	local p = part({ Position = V(5, 80, 5) })
	p.Parent = m

	return m:GetModelCFrame(), m:GetModelSize()
end)

P("limbs", function()
	local out = {}

	for _, n in { "Head", "UpperTorso", "LowerTorso", "HumanoidRootPart", "LeftHand", "RightFoot" } do
		local p = char:FindFirstChild(n)
		table.insert(out, n .. "=" .. hum:GetLimb(p).Name .. "/" .. hum:GetBodyPartR15(p).Name)
	end

	return table.concat(out, " ")
end)

P("limb other", function()
	local p = part()
	return hum:GetLimb(p), hum:GetBodyPartR15(p)
end)

P("emote", function()
	return hum:PlayEmote("wave")
end)

P("emote bad", function()
	return hum:PlayEmote("nothing_here")
end)

P("friends", function()
	local f = S("Players"):GetFriendsAsync(1)
	return f, f.ClassName, f.IsFinished, #f:GetCurrentPage()
end)

P("friends next", function()
	local f = S("Players"):GetFriendsAsync(1)

	while not f.IsFinished do
		f:AdvanceToNextPageAsync()
	end

	f:AdvanceToNextPageAsync()
end)

P("userinfo", function()
	local t = S("UserService"):GetUserInfosByUserIdsAsync({ 1 })
	local keys = {}

	for k in t[1] do
		table.insert(keys, k)
	end

	table.sort(keys)
	return #t, table.concat(keys, ","), t[1].Username, t[1].DisplayName, t[1].HasVerifiedBadge
end)

P("userid", function()
	return S("Players"):GetNameFromUserIdAsync(1), S("Players"):GetUserIdFromNameAsync("Roblox")
end)

P("thumb", function()
	return S("Players"):GetUserThumbnailAsync(1, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size420x420)
end)

P("badge", function()
	local b = S("BadgeService"):GetBadgeInfoAsync(1)
	local keys = {}

	for k in b do
		table.insert(keys, k)
	end

	table.sort(keys)
	return table.concat(keys, ",")
end)

P("owns", function()
	return S("MarketplaceService"):UserOwnsGamePassAsync(plr.UserId, 1),
		S("MarketplaceService"):PlayerOwnsAsset(plr, 1),
		S("BadgeService"):UserHasBadgeAsync(plr.UserId, 1)
end)

P("devproducts", function()
	local d = S("MarketplaceService"):GetDeveloperProductsAsync()
	return d.ClassName, d.IsFinished, #d:GetCurrentPage()
end)

P("productinfo", function()
	local t = S("MarketplaceService"):GetProductInfo(1818, Enum.InfoType.Asset)
	local keys = {}

	for k in t do
		table.insert(keys, k)
	end

	table.sort(keys)
	return table.concat(keys, ",")
end)

P("policy", function()
	local t = S("PolicyService"):GetPolicyInfoForPlayerAsync(plr)
	local keys = {}

	for k, v in t do
		table.insert(keys, k .. "=" .. type(v))
	end

	table.sort(keys)
	return table.concat(keys, ",")
end)

P("voice", function()
	return S("VoiceChatService"):IsVoiceEnabledForUserIdAsync(plr.UserId)
end)

P("emotesmenu", function()
	local G = S("GuiService")
	local a = G:GetEmotesMenuOpen()
	G:SetEmotesMenuOpen(true)
	local b = G:GetEmotesMenuOpen()
	G:SetEmotesMenuOpen(false)

	return a, b
end)

P("guiinset", function()
	local G = S("GuiService")
	return G:GetGuiInset()
end)

P("topbar", function()
	local G = S("GuiService")
	return G.TopbarInset, G.ViewportDisplaySize, G.PreferredTextSize
end)

P("camera", function()
	local c = workspace.CurrentCamera
	return c.ViewportSize, c.FieldOfView, c.CameraType, c:GetPanSpeed(), c:GetTiltSpeed(), c:GetRoll()
end)

P("gpcodes", function()
	local U = S("UserInputService")

	return #U:GetSupportedGamepadKeyCodes(Enum.UserInputType.Gamepad1),
		U:GamepadSupports(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA),
		#U:GetGamepadState(Enum.UserInputType.Gamepad1),
		#U:GetNavigationGamepads()
end)

P("devicerot", function()
	return S("UserInputService"):GetDeviceRotation()
end)

P("sharedreg", function()
	local R = S("SharedTableRegistry")
	local t = R:GetSharedTable("emu")
	t.a = 1
	R:SetSharedTable("emu2", nil)

	return typeof(t), R:GetSharedTable("emu").a
end)

P("actor", function()
	local a = new("Actor", workspace)
	local got = {}

	local c = a:BindToMessage("m", function(x)
		table.insert(got, x)
	end)

	a:SendMessage("m", 5)
	local now = #got
	task.wait()
	task.wait()

	return c, now, got[1]
end)

P("touchothers", function()
	local a = part({ Position = V(0, 300, 0) })
	local b = part({ Position = V(0, 301, 0) })

	return workspace:ArePartsTouchingOthers({ a }), workspace:ArePartsTouchingOthers({ a, b })
end)

P("pagelayout", function()
	local f = new("Frame", gui, { Size = UDim2.fromOffset(100, 100) })
	local a = new("Frame", f, { Name = "A", LayoutOrder = 1 })
	local b = new("Frame", f, { Name = "B", LayoutOrder = 2 })
	local p = new("UIPageLayout", f, { Animated = false })
	local log = {}

	p.PageEnter:Connect(function(x)
		table.insert(log, "enter " .. x.Name)
	end)

	p.PageLeave:Connect(function(x)
		table.insert(log, "leave " .. x.Name)
	end)

	p.Stopped:Connect(function(x)
		table.insert(log, "stopped " .. x.Name)
	end)

	local first = p.CurrentPage and p.CurrentPage.Name
	p:Next()
	local n = p.CurrentPage.Name
	p:Next()
	local m = p.CurrentPage.Name
	p:Previous()
	p:JumpToIndex(1)
	p:JumpTo(a)
	task.wait(0.3)

	return first, n, m, p.CurrentPage.Name, table.concat(log, ",")
end)

P("stylerule", function()
	local r = Instance.new("StyleRule")
	r:SetProperty("Transparency", 1)
	r:SetProperties({ Name = "x" })
	local t = r:GetProperties()
	local n = 0

	for _ in t do
		n += 1
	end

	return r:GetProperty("Transparency"), r:GetProperty("Nope"), n
end)

P("chat children", function()
	local T = S("TextChatService")
	local c = T:WaitForChild("TextChannels", 3)
	local names = {}

	for _, x in c and c:GetChildren() or {} do
		table.insert(names, x.Name)
	end

	table.sort(names)
	return T.ChatVersion, table.concat(names, ",")
end)

P("chat send", function()
	local T = S("TextChatService")
	local ch = T.TextChannels.RBXGeneral
	local log = {}

	T.OnIncomingMessage = function(m)
		table.insert(log, "incoming " .. m.Status.Name)
		return nil
	end

	ch.MessageReceived:Connect(function(m)
		table.insert(log, "channel " .. m.Status.Name)
	end)

	T.MessageReceived:Connect(function(m)
		table.insert(log, "service " .. m.Status.Name)
	end)

	T.SendingMessage:Connect(function(m)
		table.insert(log, "sending " .. m.Status.Name)
	end)

	local m = ch:SendAsync("hello")
	local status = m.Status.Name
	task.wait(1.5)

	return status, m.ClassName, m.Text, m.PrefixText, m.TextSource and m.TextSource.ClassName, table.concat(log, ",")
end)

P("chat system", function()
	local ch = S("TextChatService").TextChannels.RBXGeneral
	local m = ch:DisplaySystemMessage("sys")

	return m.Status, m.Text, m.TextSource
end)

P("read callback", function()
	return S("TextChatService").OnIncomingMessage
end)

P("set shoulddeliver", function()
	Instance.new("TextChannel").ShouldDeliverCallback = function() end
end)

P("set processreceipt", function()
	S("MarketplaceService").ProcessReceipt = function() end
end)

P("set onclose", function()
	game.OnClose = function() end
end)

P("set bad callback", function()
	Instance.new("BindableFunction").OnInvoke = 5
end)

P("fireclient", function()
	local r = Instance.new("RemoteEvent")
	r:FireClient(plr)
end)

P("fireclient none", function()
	local r = Instance.new("RemoteEvent")
	r:FireClient()
end)

P("fireall", function()
	local r = Instance.new("RemoteEvent")
	r:FireAllClients()
end)

P("invokeclient", function()
	local r = Instance.new("RemoteFunction")
	r:InvokeClient(plr)
end)

P("onserverevent", function()
	local r = Instance.new("RemoteEvent")
	r.OnServerEvent:Connect(print)
end)

P("datastore", function()
	return S("DataStoreService"):GetDataStore("x")
end)

P("ordered", function()
	return S("DataStoreService"):GetOrderedDataStore("x")
end)

P("memorymap", function()
	return S("MemoryStoreService"):GetSortedMap("x")
end)

P("memoryqueue", function()
	return S("MemoryStoreService"):GetQueue("x")
end)

P("msg sub", function()
	return S("MessagingService"):SubscribeAsync("x", print)
end)

P("msg pub", function()
	return S("MessagingService"):PublishAsync("x", 1)
end)

P("loadchar", function()
	plr:LoadCharacter()
end)

P("streamaround", function()
	plr:RequestStreamAroundAsync(V())
end)

P("applydesc", function()
	hum:ApplyDescription(Instance.new("HumanoidDescription"))
end)

P("addpersistent", function()
	local m = new("Model", workspace)
	m:AddPersistentPlayer(plr)
end)

P("union", function()
	local a, b = part(), part()
	return a:UnionAsync({ b })
end)

P("geometry union", function()
	local a, b = part(), part()
	local r = S("GeometryService"):UnionAsync(a, { b })

	return #r, r[1] and r[1].ClassName
end)

P("angtorque", function()
	local p = new("Part", workspace, { Size = V(2, 4, 6), Position = V(0, 400, 0) })
	return p:AngularAccelerationToTorque(V(1, 0, 0)), p:TorqueToAngularAcceleration(V(1, 0, 0)), p.Mass
end)

P("bindsim", function()
	local c = S("RunService"):BindToSimulation(function() end)
	return c
end)

P("inventory", function()
	return S("AvatarEditorService"):GetInventory({ Enum.AvatarAssetType.Hat })
end)

P("camprompt", function()
	return S("ExperienceNotificationService"):CanPromptOptInAsync()
end)

P("vr cf", function()
	return S("VRService"):GetUserCFrame(Enum.UserCFrame.Head), S("VRService").VREnabled
end)

P("teleport data", function()
	local T = S("TeleportService")
	return T:GetLocalPlayerTeleportData(), T:GetArrivingTeleportGui(), T:GetTeleportSetting("a")
end)

P("humdesc user", function()
	local d = S("Players"):GetHumanoidDescriptionFromUserId(1)
	return d.ClassName, d.Name
end)

P("jumpto signal", function()
	return Instance.new("Part"):GetPropertyChangedSignal("Name"), Instance.new("Part").childAdded
end)

P("namecall field", function()
	local p = Instance.new("Part")
	return p:anchored()
end)

P("namecall child", function()
	local f = Instance.new("Folder")
	local c = new("Folder", f, { Name = "Destroy" })
	f:Destroy()

	return c.Parent
end)

P("wait misused", function()
	return S("RunService").Heartbeat.Wait(5)
end)

P("humtorso", function()
	return hum.torso, hum.RootPart
end)

P("starterlower", function()
	return game.workspace.currentCamera.className, workspace.Terrain.className, plr.userId, plr.character == char
end)