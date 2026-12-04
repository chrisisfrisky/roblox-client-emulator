local a, b = Vector3.new(1, 2, 3), Vector2.new(3, 4)
local c = CFrame.new()
print(a.magnitude, b.magnitude, a:lerp(a, 0), c:lerp(c, 0), b:lerp(b, 0), UDim2.new():lerp(UDim2.new(), 0), c:inverse())
game:getService("Players").LocalPlayer.characterAdded:connect(function() end)

print(workspace.currentCamera, game:findFirstChild("Workspace"))

do
	local function try(name, f)
		local r = table.pack(pcall(f))
		local o = {}

		for i = 2, r.n do
			o[#o + 1] = tostring(r[i])
		end

		print(r[1] and "ok" or "ERR", name, table.concat(o, " | "))
	end

	local plr = game.Players.localPlayer

	try("localPlayer", function()
		return plr
	end)

	local char = plr.Character or plr.CharacterAdded:wait()
	local hum = char:WaitForChild("Humanoid")

	try("table", function()
		local n = 0

		table.foreach({ 1, 2 }, function()
			n += 1
		end)

		table.foreachi({ 1 }, function()
			n += 1
		end)

		return table.getn({ 1, 2, 3 }), n
	end)

	try("service", function()
		return game:service("Players"), game:FindService("Lighting")
	end)

	try("anim", function()
		local a = Instance.new("Animation")
		a.AnimationId = "rbxassetid://1"
		local t = hum:loadAnimation(a)
		t:play()
		t:stop()

		return t.isPlaying, t.length
	end)

	try("sound", function()
		local s = Instance.new("Sound", workspace)
		s:play()
		s:stop()

		return s.isPlaying
	end)

	try("remove", function()
		local p = Instance.new("Part", workspace)
		p:remove()

		return p.Parent
	end)

	try("children", function()
		local f = Instance.new("Folder", workspace)
		Instance.new("Part", f)

		return #f:children(), #f:getChildren(), f:findFirstChild("Part"), f:isA("Folder")
	end)

	try("velocity", function()
		local p = Instance.new("Part", workspace)
		p.Velocity = Vector3.new(1, 0, 0)
		p.RotVelocity = Vector3.zero

		return p.Velocity, p.brickColor, p.CFrame.lookVector
	end)

	try("mouse", function()
		local m = plr:GetMouse()
		m.KeyDown:connect(function() end)
		m.Button1Down:connect(function() end)

		return m.hit.p, m.target, m.X
	end)

	try("ray", function()
		local r = Ray.new(Vector3.new(0, 10, 0), Vector3.new(0, -20, 0))
		return workspace:findPartOnRay(r), workspace:FindPartOnRayWithIgnoreList(r, {})
	end)

	try("model", function()
		local m = Instance.new("Model", workspace)
		local p = Instance.new("Part", m)
		m:makeJoints()
		m:moveTo(Vector3.new(1, 1, 1))

		return m:getModelCFrame().p, m:GetModelSize(), m:breakJoints()
	end)

	try("globals", function()
		return Wait,
			Delay,
			Spawn,
			printidentity == nil,
			Game == game,
			Workspace == workspace,
			elapsedTime() > 0,
			ypcall(function() end)
	end)

	try("hum", function()
		hum:TakeDamage(1)
		return hum.maxHealth, hum.health, hum.walkSpeed, hum.torso, hum:getState()
	end)

	try("lighting", function()
		local l = game.Lighting
		return l:GetMinutesAfterMidnight(), l.timeOfDay
	end)

	try("debris", function()
		game.Debris:addItem(Instance.new("Part"), 1)
		game:GetService("Debris"):AddItem(Instance.new("Part"))

		return true
	end)

	try("collection", function()
		return game:GetService("CollectionService"):getTagged("x")
	end)

	try("tween", function()
		local p = Instance.new("Part")
		local t = game:GetService("TweenService"):create(p, TweenInfo.new(1), { Transparency = 1 })
		t:play()

		return t.PlaybackState
	end)

	try("gui", function()
		local g = Instance.new("ScreenGui", plr.PlayerGui)
		local b = Instance.new("TextButton", g)
		b.MouseButton1Click:connect(function() end)
		b.MouseButton1Down:connect(function() end)
		b:TweenPosition(UDim2.new(), "Out", "Quad", 1)

		return b.absolutePosition, b.text
	end)

	try("remote", function()
		local r = Instance.new("RemoteEvent")
		r:fireServer(1)

		return true
	end)

	try("value", function()
		local v = Instance.new("NumberValue")
		v.changed:connect(function() end)
		v.Value = 3

		return v.value
	end)

	print("done")
end