local function try(name, f)
	local r = table.pack(pcall(f))
	local out = {}

	for i = 2, r.n do
		out[#out + 1] = tostring(r[i])
	end

	print(r[1] and "ok" or "ERR", name, table.concat(out, " | "))
end

local Players = game:GetService("Players")
local RS = game:GetService("RunService")
local player = Players.LocalPlayer
local char = player.Character or player.CharacterAdded:Wait()
local hum, root = char:WaitForChild("Humanoid"), char:WaitForChild("HumanoidRootPart")
local pg = player:WaitForChild("PlayerGui")

try("emit", function()
	local e = Instance.new("ParticleEmitter", root)
	e:Emit(5)
	e:Clear()
	local t = Instance.new("Trail", root)
	t:Clear()
	local b = Instance.new("Beam", root)

	return e.Enabled, b:SetTextureOffset(0)
end)

try("explosion", function()
	local x = Instance.new("Explosion")
	local hit = 0

	x.Hit:Connect(function()
		hit += 1
	end)

	x.BlastPressure = 0
	x.Position = root.Position
	x.Parent = workspace
	task.wait(0.2)

	return hit > 0
end)

try("animevents", function()
	local a = Instance.new("Animation")
	a.AnimationId = "rbxassetid://7"
	local t = hum:WaitForChild("Animator"):LoadAnimation(a)
	local looped = 0

	t.DidLoop:Connect(function()
		looped += 1
	end)

	t.Looped = true
	t:Play()
	task.wait(2.5)
	local p = t.TimePosition
	t:Stop()
	t:AdjustSpeed(2)

	return looped, p > 0, t:GetMarkerReachedSignal("x"), t.Speed, hum:LoadAnimation(a).Length
end)

try("soundended", function()
	local s = Instance.new("Sound", workspace)
	s.SoundId = "rbxassetid://2"
	local n = 0

	s.Ended:Connect(function()
		n += 1
	end)

	s:Play()
	task.wait(1.5)

	return n, s.Playing, s.TimePosition
end)

try("mousedelta", function()
	local U = game:GetService("UserInputService")

	return U:GetMouseDelta(),
		#U:GetKeysPressed(),
		U:GetLastInputType(),
		U:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA)
end)

try("stringforkey", function()
	local U = game:GetService("UserInputService")
	return U:GetStringForKeyCode(Enum.KeyCode.E), U:GetImageForKeyCode(Enum.KeyCode.E) ~= nil
end)

try("guiwait", function()
	local g = Instance.new("ScreenGui")
	g.Name = "Keep"
	g.ResetOnSpawn = false
	g.Parent = pg
	local d = Instance.new("ScreenGui")
	d.Name = "Drop"
	d.Parent = pg

	return pg:FindFirstChild("Keep") ~= nil
end)

try("richtext", function()
	local t = Instance.new("TextLabel")
	t.RichText = true
	t.Text = "<b>hi</b> &amp;"

	return t.ContentText
end)

try("camshake", function()
	local c = workspace.CurrentCamera
	c.CFrame = c.CFrame * CFrame.Angles(0, 0.1, 0)

	return c.CFrame.LookVector.X ~= 0, c:GetPartsObscuringTarget({ root.Position }, {})
end)

try("lerp", function()
	return Color3.new():Lerp(Color3.new(1, 1, 1), 0.5),
		Vector2.new():Lerp(Vector2.one, 0.5),
		UDim2.new():Lerp(UDim2.fromScale(1, 1), 0.5),
		CFrame.new():Lerp(CFrame.new(2, 0, 0), 0.5).X
end)

try("numbers", function()
	return math.noise(0.5, 1.5),
		math.clamp(5, 1, 3),
		math.round(2.5),
		math.sign(-3),
		math.lerp and math.lerp(0, 2, 0.5),
		Random.new(1):NextInteger(1, 10)
end)

try("date", function()
	return os.date("!%Y", 0),
		DateTime.fromUnixTimestamp(0):ToIsoDate(),
		DateTime.now():FormatUniversalTime("YYYY", "en-us") ~= ""
end)

try("format", function()
	return string.format("%.2f %s %d %q", 1 / 3, nil, 3, "a"),
		("a b"):gsub(" ", "_"),
		#string.pack("i4", 1),
		utf8.len("héllo")
end)

try("attrsignal", function()
	local n = 0

	local c = root:GetAttributeChangedSignal("z"):Connect(function()
		n += 1
	end)

	root:SetAttribute("z", 1)
	root:SetAttribute("z", 1)
	root:SetAttribute("z", 2)
	task.wait()
	c:Disconnect()

	return n, root:GetAttributes().z
end)

try("childadded", function()
	local f = Instance.new("Folder", workspace)
	local got = {}

	f.ChildAdded:Connect(function(x)
		got[#got + 1] = x.Name
	end)

	f.DescendantAdded:Connect(function(x)
		got[#got + 1] = "d" .. x.Name
	end)

	local m = Instance.new("Model")
	m.Name = "m"
	m.Parent = f
	task.wait()

	return table.concat(got, ",")
end)

try("waitforchild", function()
	task.delay(0.2, function()
		local f = Instance.new("Folder", workspace)
		f.Name = "Late"
	end)

	return workspace:WaitForChild("Late", 2)
end)

try("xpcall", function()
	return xpcall(function()
		error("x")
	end, debug.traceback)
end)

try("coroutines", function()
	local co = coroutine.create(function(a)
		local b = coroutine.yield(a + 1)
		return b * 2
	end)

	local _, x = coroutine.resume(co, 1)
	local _, y = coroutine.resume(co, 5)

	return x, y, coroutine.status(co), coroutine.running() ~= nil
end)

try("framework", function()
	return task.synchronize,
		task.desynchronize,
		script:GetActor(),
		game:GetService("RunService"):IsRunning(),
		RS:IsRunMode(),
		RS:IsEdit()
end)

try("physicsservice", function()
	local P = game:GetService("PhysicsService")
	return #P:GetRegisteredCollisionGroups() > 0, P:CollisionGroupsAreCollidable("Default", "Default")
end)

try("highlightmodel", function()
	return Instance.new("SelectionBox", root).Adornee,
		Instance.new("BoxHandleAdornment", root).Size,
		Instance.new("Highlight").OutlineColor
end)

try("starterplayer", function()
	local S = game:GetService("StarterPlayer")
	return S.CameraMaxZoomDistance, S.CharacterWalkSpeed, player.CameraMaxZoomDistance, player.CameraMode
end)

try("respawn", function()
	local added, removing, died = 0, 0, 0

	player.CharacterAdded:Connect(function()
		added += 1
	end)

	player.CharacterRemoving:Connect(function()
		removing += 1
	end)

	hum.Died:Connect(function()
		died += 1
	end)

	hum.Health = 0
	task.wait(7)

	return added,
		removing,
		died,
		player.Character ~= char,
		pg:FindFirstChild("Keep") ~= nil,
		pg:FindFirstChild("Drop") ~= nil
end)

print("done")