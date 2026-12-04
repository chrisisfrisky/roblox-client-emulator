local function try(n, f)
	local r = table.pack(pcall(f))
	print(r[1] and "ok" or "ERR", n, table.unpack(r, 2, r.n))
end

local Players = game:GetService("Players")
local p = Players.LocalPlayer
local part = Instance.new("Part")

try("lower method", function()
	return part:anchored()
end)

try("missing method", function()
	return part:Nope()
end)

try("prop method", function()
	return part:Name()
end)

try("dot call", function()
	return part.Destroy()
end)

try("wrong self", function()
	return part.Destroy(1)
end)

try("shadow", function()
	local f = Instance.new("Folder")
	local c = Instance.new("Folder", f)
	c.Name = "GetChildren"

	return #f:GetChildren(), f.GetChildren
end)

try("service method", function()
	return game:GetServices()
end)

try("num method", function()
	return workspace:floop(1)
end)

try("event call", function()
	return part:Touched()
end)

try("child call", function()
	local f = Instance.new("Folder")
	Instance.new("Folder", f).Name = "x"

	return f:x()
end)

try("lerp identity", function()
	local a = Vector3.new()
	return a.Lerp == a.Lerp, part.Destroy == part.Destroy, rawequal(part.Destroy, Instance.new("Part").Destroy)
end)

try("vec method", function()
	return Vector3.new():Nope()
end)

try("textchatcommands", function()
	local c = game:GetService("TextChatService"):FindFirstChild("TextChatCommands")
	return c, c and #c:GetChildren()
end)

try("channels index", function()
	local t = game:GetService("TextChatService")
	return t:FindFirstChild("TextChannels"), t.TextChannels.RBXGeneral
end)

try("wait nonsignal", function()
	local x = {}
	return x:Wait()
end)

try("task.wait str", function()
	return task.wait("x")
end)

local L = game:GetService("LogService")
local got = {}

L.MessageOut:Connect(function(m, t)
	table.insert(got, t.Name .. "|" .. m)
end)

game:GetService("ScriptContext").Error:Connect(function(m, tr, s)
	table.insert(got, "SC|" .. m .. "|" .. tr .. "|" .. tostring(s))
end)

task.spawn(function()
	error("boom")
end)

task.spawn(function()
	part:SetAttribute("a b", 1)
end)

task.spawn(function()
	Instance.new("Nope")
end)

task.delay(0, function()
	workspace:FindFirstChild()
end)

task.spawn(function()
	error({})
end)

part.Changed:Connect(function()
	error("in signal")
end)

part.Name = "z"
warn("w", 1, nil)
task.wait(0.2)

for i, v in table.clone(got) do
	print("log", i, (v:gsub("\n", "\\n")))
end

local h = L:GetLogHistory()
print("history", #h, h[#h] and h[#h].message, h[#h] and h[#h].messageType)
local char = p.Character or p.CharacterAdded:Wait()
local hum = char:WaitForChild("Humanoid")
task.wait(1)

try("tracks", function()
	local o = {}

	for _, t in hum.Animator:GetPlayingAnimationTracks() do
		table.insert(
			o,
			t.Name .. ":" .. t.Animation.AnimationId .. ":" .. tostring(t.Priority) .. ":" .. tostring(t.Looped)
		)
	end

	return #o, table.concat(o, " ")
end)

try("animate", function()
	local a = char:FindFirstChild("Animate")
	local o = {}

	for _, c in a:GetChildren() do
		table.insert(o, c.Name)
	end

	table.sort(o)
	return a.ClassName, table.concat(o, " ")
end)

try("health", function()
	return hum:GetState(), hum.FloorMaterial, hum.MoveDirection, char.HumanoidRootPart.Position
end)

try("anim played / changer", function()
	local log = {}

	local function names()
		local o = {}

		for _, t in hum:GetPlayingAnimationTracks() do
			table.insert(o, t.Name .. "=" .. t.Animation.AnimationId:match("%d+$"))
		end

		table.sort(o)
		return "[" .. table.concat(o, " ") .. "]"
	end

	hum.Animator.AnimationPlayed:Connect(function(t)
		table.insert(log, t.Name)
	end)

	char.Animate.walk.WalkAnim.AnimationId = "rbxassetid://1"
	hum:MoveTo(char.HumanoidRootPart.Position + Vector3.new(40, 0, 0))
	task.wait(0.5)
	local walking = names()
	hum.Jump = true
	task.wait(0.15)
	local jumping = names()
	task.wait(4)

	return walking, jumping, names(), table.concat(log, " ")
end)