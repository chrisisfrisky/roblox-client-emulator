local function try(name, f)
	local ok, a, b = pcall(f)
	print(ok and "ok" or "ERR", name, a, b)
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer
local character = player.Character or player.CharacterAdded:Wait()
local humanoid = character:WaitForChild("Humanoid")
local root = character:WaitForChild("HumanoidRootPart")
local camera = workspace.CurrentCamera

try("state", function()
	return humanoid:GetState(), humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
end)

try("changestate", function()
	local seen = {}

	humanoid.StateChanged:Connect(function(old, new)
		table.insert(seen, new.Name)
	end)

	humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
	task.wait(1)

	return humanoid:GetState(), table.concat(seen, ",")
end)

try("moveto", function()
	local goal = root.Position + Vector3.new(10, 0, 0)
	humanoid:MoveTo(goal)
	local reached = humanoid.MoveToFinished:Wait()

	return reached, (root.Position - goal).Magnitude < 5
end)

try("path", function()
	local path = game:GetService("PathfindingService"):CreatePath()
	path:ComputeAsync(root.Position, root.Position + Vector3.new(20, 0, 0))

	return path.Status, #path:GetWaypoints()
end)

try("marketplace", function()
	local m = game:GetService("MarketplaceService")
	return m:UserOwnsGamePassAsync(player.UserId, 1), m:GetProductInfo(1).Name
end)

try("players", function()
	return #Players:GetPlayers(), Players:GetPlayerFromCharacter(character) == player
end)

try("thumbnail", function()
	return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
end)

try("names", function()
	return Players:GetNameFromUserIdAsync(player.UserId), Players:GetUserIdFromNameAsync("builderman")
end)

try("friends", function()
	return player:IsFriendsWith(1), player:GetRankInGroup(1), player:IsInGroup(1)
end)

try("input", function()
	local u = game:GetService("UserInputService")
	return u:IsKeyDown(Enum.KeyCode.W), u:GetMouseLocation()
end)

try("inputflags", function()
	local u = game:GetService("UserInputService")
	return u.KeyboardEnabled, u.TouchEnabled
end)

try("run", function()
	return RunService:IsClient(), RunService:IsStudio()
end)

try("time", function()
	return workspace:GetServerTimeNow() > 0, workspace.DistributedGameTime >= 0
end)

try("inset", function()
	return game:GetService("GuiService"):GetGuiInset()
end)

try("notify", function()
	game:GetService("StarterGui"):SetCore("SendNotification", { Title = "a", Text = "b" })
	return true
end)

try("teleport", function()
	return game:GetService("TeleportService"):GetLocalPlayerTeleportData()
end)

try("textsize", function()
	return game:GetService("TextService"):GetTextSize("hello", 14, Enum.Font.Gotham, Vector2.new(100, 100))
end)

try("tool", function()
	local tool = Instance.new("Tool")
	tool.Name = "T"
	tool.RequiresHandle = false
	local events = {}

	tool.Equipped:Connect(function()
		table.insert(events, "eq")
	end)

	tool.Unequipped:Connect(function()
		table.insert(events, "un")
	end)

	tool.Activated:Connect(function()
		table.insert(events, "act")
	end)

	tool.Parent = player.Backpack
	humanoid:EquipTool(tool)
	task.wait()
	tool:Activate()
	humanoid:UnequipTools()
	task.wait()

	return tool.Parent == player.Backpack, table.concat(events, ",")
end)

try("model", function()
	return character:GetPivot() ~= nil,
		character:GetBoundingBox() ~= nil,
		character:GetExtentsSize(),
		character.PrimaryPart == root
end)

try("pivot", function()
	character:PivotTo(CFrame.new(0, 10, 0))
	task.wait()

	return root.Position
end)

try("distance", function()
	return player:DistanceFromCharacter(Vector3.zero) > 0
end)

try("mouse", function()
	local mouse = player:GetMouse()
	return mouse.X, mouse.Hit ~= nil, mouse.Target
end)

try("lighting", function()
	local l = game:GetService("Lighting")
	l.ClockTime = 14

	return l.ClockTime, l.TimeOfDay, l:GetMinutesAfterMidnight()
end)

try("text", function()
	local t = game:GetService("TextService"):FilterStringAsync("hi", player.UserId)
	return t ~= nil
end)

try("chat", function()
	local c = game:GetService("TextChatService")
	return c.ChatVersion, c:FindFirstChild("TextChannels")
end)

try("log", function()
	local got

	game:GetService("LogService").MessageOut:Connect(function(m)
		got = m
	end)

	print("probe message")
	task.wait()

	return got
end)

try("policy", function()
	return game:GetService("PolicyService"):GetPolicyInfoForPlayerAsync(player).ArePaidRandomItemsRestricted
end)

try("analytics", function()
	game:GetService("AnalyticsService"):LogCustomEvent(player, "x")
	return true
end)

try("haptic", function()
	return game:GetService("HapticService"):IsVibrationSupported(Enum.UserInputType.Gamepad1)
end)

try("gamepad", function()
	return #game:GetService("UserInputService"):GetConnectedGamepads()
end)

try("group", function()
	return game:GetService("GroupService"):GetGroupInfoAsync(1).Name
end)

try("badge", function()
	return game:GetService("BadgeService"):UserHasBadgeAsync(player.UserId, 1)
end)

try("social", function()
	return game:GetService("SocialService"):CanSendGameInviteAsync(player)
end)

try("vr", function()
	return game:GetService("VRService").VREnabled
end)

try("fps", function()
	return workspace:GetRealPhysicsFPS(), game:GetService("Stats"):GetTotalMemoryUsageMb()
end)

print("done")