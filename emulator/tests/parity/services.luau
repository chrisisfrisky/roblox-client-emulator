case("services.names", function(put, try)
	for _, n in ipairs({
		"Workspace",
		"Players",
		"Lighting",
		"ReplicatedStorage",
		"ReplicatedFirst",
		"StarterGui",
		"StarterPack",
		"StarterPlayer",
		"SoundService",
		"TweenService",
		"RunService",
		"UserInputService",
		"ContextActionService",
		"HttpService",
		"Debris",
		"CollectionService",
		"PhysicsService",
		"TextService",
		"Teams",
		"MarketplaceService",
		"TeleportService",
		"GuiService",
		"ContentProvider",
		"PathfindingService",
		"TextChatService",
		"Chat",
		"LocalizationService",
		"PolicyService",
		"GroupService",
		"BadgeService",
		"SocialService",
		"VRService",
		"HapticService",
		"Stats",
		"LogService",
		"AssetService",
		"InsertService",
		"ProximityPromptService",
		"MaterialService",
		"AvatarEditorService",
		"NetworkClient",
	}) do
		local ok, s = pcall(game.GetService, game, n)
		put(n, ok and s and s.ClassName == n, ok and s and s.Name or "-")
	end

	try(function()
		return game:GetService("Nope")
	end)

	try(function()
		return game:GetService()
	end)

	try(function()
		return game:FindService("Nope")
	end)

	try(function()
		return game.Players == game:GetService("Players"), game.Workspace == workspace, game:IsLoaded()
	end)
end)

case("json.encode", function(put, try)
	local h = game:GetService("HttpService")

	for _, v in ipairs({
		1,
		1.5,
		-0,
		1e100,
		1e-7,
		0.1,
		123456789012345,
		'a"b\\c\n\t/\1é',
		true,
		{},
		{ 1, 2, 3 },
		{ a = 1 },
		{ { b = { 2 } } },
	}) do
		try(function()
			return h:JSONEncode(v)
		end)
	end

	try(function()
		return h:JSONEncode(nil)
	end)

	try(function()
		return h:JSONEncode({ 1, nil, 3 })
	end)

	try(function()
		return h:JSONEncode({ 1, 2, x = 3 })
	end)

	try(function()
		return h:JSONEncode(0 / 0)
	end)

	try(function()
		return h:JSONEncode(math.huge)
	end)

	try(function()
		return h:JSONEncode(print)
	end)

	try(function()
		return h:JSONEncode(Vector3.new())
	end)

	try(function()
		local t = {}
		t.t = t

		return h:JSONEncode(t)
	end)
end)

case("json.decode", function(put, try)
	local h = game:GetService("HttpService")

	for _, s in ipairs({
		"1",
		"1.5e3",
		'"a\\u00e9\\n"',
		"true",
		"null",
		"[]",
		"{}",
		"[1,null,3]",
		'{"a":{"b":[1,2]},"c":null}',
		" [ 1 ] ",
		'"\\ud83d\\ude00"',
	}) do
		try(function()
			return h:JSONDecode(s)
		end)
	end

	for _, s in ipairs({ "", "{", "[1,]", "nope", "{a:1}", "'x'" }) do
		try(function()
			return h:JSONDecode(s)
		end)
	end

	try(function()
		return h:JSONDecode(5)
	end)
end)

case("http.misc", function(put, try)
	local h = game:GetService("HttpService")
	local g = h:GenerateGUID()
	local g2 = h:GenerateGUID(false)

	put(
		#g,
		#g2,
		g ~= h:GenerateGUID(),
		g:match("^{%x+%-%x+%-%x+%-%x+%-%x+}$") ~= nil,
		g2 == g2:upper(),
		g2 == g2:lower()
	)

	try(function()
		return h:UrlEncode("a b&c=d/é")
	end)

	try(function()
		return h:GetAsync("http://example.invalid")
	end)

	try(function()
		return game:HttpGet("http://example.invalid")
	end)

	try(function()
		return h.HttpEnabled
	end)
end)

case("tween", function(put, try)
	local ts = game:GetService("TweenService")
	local v = Instance.new("NumberValue")
	local t = ts:Create(v, TweenInfo.new(0.1, Enum.EasingStyle.Linear), { Value = 10 })
	put(t.ClassName, t.PlaybackState, t.Instance == v, t.TweenInfo.Time)
	local done = {}

	t.Completed:Connect(function(state)
		done[#done + 1] = tostring(state)
	end)

	t:Play()
	put(t.PlaybackState)
	task.wait(0.3)
	put(v.Value, t.PlaybackState, done)
	local u = ts:Create(v, TweenInfo.new(5), { Value = 100 })
	u:Play()
	task.wait(0.05)
	u:Cancel()
	task.wait(0.05)
	put(u.PlaybackState, v.Value > 10, v.Value < 20)
	local p = Instance.new("Part", workspace)
	p.Anchored = true

	local w = ts:Create(
		p,
		TweenInfo.new(0.05, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, true),
		{ Position = Vector3.new(10, 0, 0) }
	)

	w:Play()
	w.Completed:Wait()
	put(p.Position)
	p:Destroy()

	try(function()
		return ts:Create(v, TweenInfo.new(1), { Nope = 1 })
	end)

	try(function()
		return ts:Create(v, TweenInfo.new(1), { Value = "x" })
	end)

	for _, style in ipairs({
		"Linear",
		"Sine",
		"Back",
		"Quad",
		"Quart",
		"Quint",
		"Bounce",
		"Elastic",
		"Exponential",
		"Circular",
		"Cubic",
	}) do
		put(
			style,
			ts:GetValue(0.3, Enum.EasingStyle[style], Enum.EasingDirection.In),
			ts:GetValue(0.3, Enum.EasingStyle[style], Enum.EasingDirection.Out),
			ts:GetValue(0.3, Enum.EasingStyle[style], Enum.EasingDirection.InOut)
		)
	end
end)

case("debris", function(put)
	local f = Instance.new("Folder", workspace)
	game:GetService("Debris"):AddItem(f, 0.05)
	put(f.Parent ~= nil)
	task.wait(0.2)
	put(f.Parent)
end)

case("player", function(put)
	local players = game:GetService("Players")
	local lp = players.LocalPlayer

	put(
		lp.ClassName,
		lp.Parent == players,
		#players:GetPlayers(),
		type(lp.UserId),
		lp.Name == lp.DisplayName,
		players:GetPlayerByUserId(lp.UserId) == lp,
		players:FindFirstChild(lp.Name) == lp
	)

	local char = lp.Character or lp.CharacterAdded:Wait()
	local hum = char:WaitForChild("Humanoid", 5)

	put(
		char.ClassName,
		char.Parent == workspace,
		char.Name == lp.Name,
		hum and hum.ClassName,
		hum and hum.RigType,
		char.PrimaryPart and char.PrimaryPart.Name
	)

	put(players:GetPlayerFromCharacter(char) == lp, lp:GetMouse().ClassName, lp.Team, lp.TeamColor, lp.Neutral)

	put(
		lp:FindFirstChild("PlayerGui"),
		lp:FindFirstChild("PlayerScripts"),
		lp:FindFirstChild("Backpack"),
		script.Parent,
		script.ClassName,
		script.Name
	)
end)

case("runflags", function(put, try)
	local rs = game:GetService("RunService")
	put(rs:IsClient(), rs:IsServer(), rs:IsStudio(), rs:IsRunning(), rs:IsRunMode())

	try(function()
		return rs:IsEdit()
	end)

	local u = game:GetService("UserInputService")

	put(
		u.KeyboardEnabled,
		u.MouseEnabled,
		u.TouchEnabled,
		u.GamepadEnabled,
		u.MouseBehavior,
		u.MouseIconEnabled,
		u:IsKeyDown(Enum.KeyCode.W)
	)

	put(type(game.PlaceId), type(game.GameId), type(game.JobId), type(game.PlaceVersion), game.CreatorType)
end)

case("workspace", function(put)
	put(
		workspace.Gravity,
		workspace.CurrentCamera.ClassName,
		workspace.CurrentCamera.CameraType,
		workspace.CurrentCamera.FieldOfView,
		workspace.FallenPartsDestroyHeight,
		workspace.StreamingEnabled
	)

	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = Vector3.new(4, 4, 4)
	p.CFrame = CFrame.new(500, 500, 500)
	p.Parent = workspace
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { p }
	local hit = workspace:Raycast(Vector3.new(500, 520, 500), Vector3.new(0, -100, 0), params)

	put(
		hit and hit.Instance == p,
		hit and hit.Position,
		hit and hit.Normal,
		hit and hit.Distance,
		hit and hit.Material,
		typeof(hit)
	)

	put(workspace:Raycast(Vector3.new(500, 520, 500), Vector3.new(0, 100, 0), params))
	local o = OverlapParams.new()
	o.FilterType = Enum.RaycastFilterType.Include
	o.FilterDescendantsInstances = { p }

	put(
		workspace:GetPartBoundsInBox(CFrame.new(500, 500, 500), Vector3.new(1, 1, 1), o),
		workspace:GetPartBoundsInRadius(Vector3.new(500, 500, 510), 1, o),
		workspace:GetPartsInPart(p, o)
	)

	p:Destroy()
end)

case("text", function(put, try)
	try(function()
		return game:GetService("TextService")
			:GetTextSize("hello world", 14, Enum.Font.SourceSans, Vector2.new(1000, 1000))
	end)

	try(function()
		return game:GetService("TextService"):GetTextSize("", 14, Enum.Font.Code, Vector2.new(1000, 1000))
	end)
end)

case("context.action", function(put, try)
	local cas = game:GetService("ContextActionService")

	try(function()
		cas:BindAction("parity", function() end, false, Enum.KeyCode.F)
	end)

	try(function()
		return cas:GetBoundActionInfo("parity").inputTypes
	end)

	try(function()
		cas:UnbindAction("parity")
	end)

	try(function()
		return cas:GetBoundActionInfo("parity")
	end)
end)