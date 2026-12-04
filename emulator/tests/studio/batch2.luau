local function S(n)
	return game:GetService(n)
end

local plr = S("Players").LocalPlayer
local char = plr.Character or plr.CharacterAdded:Wait()
local hum = char:WaitForChild("Humanoid")
local V = Vector3.new

P("material colors", function()
	local T, out = workspace.Terrain, {}

	for _, n in
		{
			"Air",
			"Water",
			"Grass",
			"Sand",
			"Rock",
			"Slate",
			"Concrete",
			"Brick",
			"WoodPlanks",
			"Snow",
			"Mud",
			"Ground",
			"Sandstone",
			"Basalt",
			"CrackedLava",
			"Glacier",
			"Asphalt",
			"LeafyGrass",
			"Salt",
			"Limestone",
			"Pavement",
			"Ice",
			"Cobblestone",
		}
	do
		local ok, c = pcall(T.GetMaterialColor, T, Enum.Material[n])

		table.insert(
			out,
			n
				.. "="
				.. (
					ok
						and string.format(
							"%d,%d,%d",
							math.round(c.R * 255),
							math.round(c.G * 255),
							math.round(c.B * 255)
						)
					or "err"
				)
		)
	end

	return table.concat(out, " ")
end)

P("remote in game", function()
	local r = Instance.new("RemoteEvent", S("ReplicatedStorage"))

	return pcall(r.FireClient, r, plr), pcall(function()
		r.OnServerEvent:Connect(print)
	end)
end)

P("rig", function()
	return hum.RigType.Name, #char:GetChildren()
end)

P("limbs real", function()
	local out = {}

	for _, p in char:GetChildren() do
		if p:IsA("BasePart") then
			table.insert(out, p.Name .. "=" .. hum:GetLimb(p).Name .. "/" .. hum:GetBodyPartR15(p).Name)
		end
	end

	table.sort(out)
	return table.concat(out, " ")
end)

P("limb nil", function()
	return hum:GetLimb(nil)
end)

P("bodypart nil", function()
	return hum:GetBodyPartR15(nil)
end)

P("badge real keys", function()
	local t = S("MarketplaceService"):GetProductInfo(1818)
	return t.Name, t.AssetTypeId, t.Creator.Name
end)

P("defaults", function()
	return S("TextChatService").ChatVersion,
		S("StarterPlayer").CharacterWalkSpeed,
		S("Lighting").ClockTime,
		S("RunService"):IsStudio()
end)

P("textchat tree", function()
	local out = {}

	for _, c in S("TextChatService"):GetChildren() do
		table.insert(out, c.ClassName .. ":" .. c.Name)
	end

	table.sort(out)
	return table.concat(out, " ")
end)

P("humanoid defaults", function()
	return hum.WalkSpeed,
		hum.JumpPower,
		hum.JumpHeight,
		hum.UseJumpPower,
		hum.HipHeight,
		hum.MaxSlopeAngle,
		hum.DisplayDistanceType,
		hum.BreakJointsOnDeath,
		hum.RequiresNeck,
		hum.AutoRotate
end)

P("player defaults", function()
	return plr.CameraMaxZoomDistance,
		plr.CameraMinZoomDistance,
		plr.CameraMode,
		plr.DevCameraOcclusionMode,
		plr.NameDisplayDistance,
		plr.AutoJumpEnabled,
		plr.ReplicationFocus
end)

P("character children", function()
	local out = {}

	for _, c in char:GetChildren() do
		table.insert(out, c.ClassName .. ":" .. c.Name)
	end

	table.sort(out)
	return table.concat(out, " ")
end)

P("humanoid children", function()
	local out = {}

	for _, c in hum:GetChildren() do
		table.insert(out, c.ClassName)
	end

	table.sort(out)
	return table.concat(out, " ")
end)

P("root children", function()
	local out = {}

	for _, c in char.HumanoidRootPart:GetChildren() do
		table.insert(out, c.ClassName .. ":" .. c.Name)
	end

	table.sort(out)
	return table.concat(out, " ")
end)

P("player children", function()
	local out = {}

	for _, c in plr:GetChildren() do
		table.insert(out, c.ClassName .. ":" .. c.Name)
	end

	table.sort(out)
	return table.concat(out, " ")
end)

P("playergui children", function()
	local out = {}

	for _, c in plr.PlayerGui:GetChildren() do
		table.insert(out, c.ClassName)
	end

	table.sort(out)
	return table.concat(out, " ")
end)

P("camera defaults", function()
	local c = workspace.CurrentCamera
	return c.CameraSubject == hum, c.HeadLocked, c.FieldOfViewMode, c.Name
end)

P("playing anims", function()
	task.wait(1)
	local out = {}

	for _, t in hum.Animator:GetPlayingAnimationTracks() do
		table.insert(out, t.Name .. " " .. t.Priority.Name .. " " .. tostring(t.Looped))
	end

	return #out, out[1]
end)

P("floor", function()
	task.wait(2)
	return hum.FloorMaterial, hum:GetState(), math.floor(char.HumanoidRootPart.Size.Y * 100) / 100
end)

P("mouse", function()
	local m = plr:GetMouse()
	return m.ViewSizeX > 0, m.Icon, m.TargetSurface
end)

P("uis", function()
	local U = S("UserInputService")

	return U.TouchEnabled,
		U.KeyboardEnabled,
		U.MouseEnabled,
		U.GamepadEnabled,
		U.VREnabled,
		U.MouseBehavior,
		U.MouseDeltaSensitivity,
		U.PreferredInput
end)

P("guiservice", function()
	local G = S("GuiService")

	return G.MenuIsOpen,
		G.PreferredTransparency,
		G.ReducedMotionEnabled,
		G.SelectedObject,
		G.AutoSelectGuiEnabled,
		G.GuiNavigationEnabled,
		G.CoreGuiNavigationEnabled,
		G.TouchControlsEnabled
end)

P("screengui size", function()
	local g = Instance.new("ScreenGui", plr.PlayerGui)
	local f = Instance.new("Frame", g)
	f.Size = UDim2.fromScale(1, 1)
	task.wait()

	return g.AbsoluteSize,
		g.AbsolutePosition,
		f.AbsolutePosition,
		g.ScreenInsets,
		g.IgnoreGuiInset,
		workspace.CurrentCamera.ViewportSize
end)

P("textsize", function()
	local T = S("TextService")

	return T:GetTextSize("Hello World", 14, Enum.Font.SourceSans, V and Vector2.new(1000, 1000)),
		T:GetTextSize("AVATAR WAVE To.", 36, Enum.Font.Gotham, Vector2.new(1000, 1000)),
		T:GetTextSize("Hello", 100, Enum.Font.FredokaOne, Vector2.new(1000, 1000))
end)

P("tablelayout", function()
	local g = Instance.new("ScreenGui", plr.PlayerGui)
	local f = Instance.new("Frame", g)
	f.Size = UDim2.fromOffset(300, 300)
	Instance.new("UITableLayout", f)
	local r1 = Instance.new("Frame", f)
	r1.Name = "a"
	r1.Size = UDim2.fromOffset(100, 20)
	local c1 = Instance.new("Frame", r1)
	c1.Size = UDim2.fromOffset(50, 30)
	local c2 = Instance.new("Frame", r1)
	c2.Size = UDim2.fromOffset(60, 10)
	local r2 = r1:Clone()
	r2.Name = "b"
	r2.Parent = f
	task.wait()

	return r1.AbsoluteSize,
		c1.AbsoluteSize,
		c2.AbsolutePosition - f.AbsolutePosition,
		r2.AbsolutePosition - f.AbsolutePosition
end)

P("errors", function()
	local out = {}

	for _, f in
		{
			function()
				return workspace.Nope
			end,
			function()
				return game:GetService("Nope")
			end,
			function()
				Instance.new("Nope")
			end,
			function()
				return Vector3.new().Nope
			end,
			function()
				workspace:FindFirstChild()
			end,
			function()
				local p = Instance.new("Part")
				p.Size = 5
			end,
			function()
				return Enum.Material.Nope
			end,
			function()
				error({})
			end,
			function()
				return nil .. "a"
			end,
		}
	do
		local ok, e = pcall(f)
		table.insert(out, (tostring(e):gsub("^[%w_%.]+:%d+: ", "")))
	end

	return table.concat(out, " ; ")
end)

P("namecall errors", function()
	local out = {}
	local p = Instance.new("Part")

	for _, f in
		{
			function()
				p:anchored()
			end,
			function()
				p:Anchored()
			end,
			function()
				p:Nope()
			end,
			function()
				workspace:Terrain()
			end,
			function()
				p.Destroy()
			end,
			function()
				local x = Instance.new("Folder")
				local c = Instance.new("Folder", x)
				c.Name = "Destroy"
				x:Destroy()
			end,
		}
	do
		local ok, e = pcall(f)
		table.insert(out, tostring(ok) .. " " .. tostring(e):gsub("^[%w_%.]+:%d+: ", ""))
	end

	return table.concat(out, " ; ")
end)

P("invoke yields in sort", function()
	local b = Instance.new("BindableFunction")

	b.OnInvoke = function()
		return coroutine.isyieldable()
	end

	local r

	table.sort({ 2, 1 }, function()
		r = select(2, pcall(b.Invoke, b))
		return false
	end)

	return r
end)

P("signal order", function()
	local e = Instance.new("BindableEvent")
	local o = {}

	e.Event:Connect(function()
		table.insert(o, "a")
	end)

	e.Event:Connect(function()
		table.insert(o, "b")
	end)

	e:Fire()
	table.insert(o, "after")
	task.wait()

	return table.concat(o, ",")
end)

P("task order", function()
	local o = {}

	task.defer(function()
		table.insert(o, "defer")
	end)

	task.spawn(function()
		table.insert(o, "spawn")
	end)

	spawn(function()
		table.insert(o, "legacy")
	end)

	task.delay(0, function()
		table.insert(o, "delay0")
	end)

	coroutine.wrap(function()
		table.insert(o, "wrap")
	end)()

	task.wait(0.2)
	return table.concat(o, ",")
end)

P("wait returns", function()
	local a = task.wait()
	local x, y = wait()

	return a > 0, x > 0, y > 0
end)

P("tween done", function()
	local p = Instance.new("Part")
	p.Anchored = true
	p.Parent = workspace
	local t = S("TweenService"):Create(p, TweenInfo.new(0.1, Enum.EasingStyle.Linear), { Transparency = 1 })
	local o = {}

	t.Completed:Connect(function(s)
		table.insert(o, s.Name)
	end)

	p.Changed:Connect(function(n)
		if n == "Transparency" and #o < 2 then
			table.insert(o, "c")
		end
	end)

	t:Play()
	t.Completed:Wait()

	return p.Transparency, o[#o], t.PlaybackState
end)

P("debris", function()
	local p = Instance.new("Part", workspace)
	S("Debris"):AddItem(p, 0)
	local a = p.Parent ~= nil
	task.wait(0.1)

	return a, p.Parent == nil
end)

P("clone script env", function()
	return script.ClassName, script.Parent.ClassName, typeof(getfenv), typeof(shared), _VERSION, version() ~= ""
end)

P("gc", function()
	return gcinfo() > 100, collectgarbage("count") > 100, pcall(collectgarbage, "collect")
end)

P("os", function()
	return typeof(os.getenv),
		typeof(io),
		typeof(require),
		typeof(loadstring),
		typeof(newproxy),
		typeof(setfenv),
		typeof(load),
		typeof(dofile)
end)

P("capabilities", function()
	local out = {}

	for _, f in
		{
			function()
				return game:GetService("CoreGui"):GetChildren()
			end,
			function()
				return game:HttpGet("http://x")
			end,
			function()
				return loadstring("return 1")
			end,
			function()
				return game:GetService("HttpService"):GetAsync("http://x")
			end,
			function()
				return game:GetService("ScriptContext"):SetTimeout(1)
			end,
			function()
				return settings().Rendering
			end,
			function()
				return UserSettings():GetService("UserGameSettings").MasterVolume
			end,
			function()
				return game:GetService("VirtualInputManager").Name
			end,
			function()
				return game:GetObjects("rbxassetid://1")
			end,
		}
	do
		local ok, e = pcall(f)
		table.insert(out, tostring(ok) .. " " .. tostring(e):gsub("^[%w_%.]+:%d+: ", ""))
	end

	return table.concat(out, " ; ")
end)