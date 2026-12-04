local T = game:GetService("TextChatService")

T.OnIncomingMessage = function(m)
	return nil
end

T.MessageReceived:Connect(function(m)
	print("received", m.Text)
end)

local c = Instance.new("TextChannel")
c.Name = "x"
c.Parent = T

print(pcall(function()
	local m = c:SendAsync("hello")
	return m, m and m.Text, m and m.Status
end))

print(pcall(function()
	c:DisplaySystemMessage("sys")
end))

local r = Instance.new("RemoteEvent", game.ReplicatedStorage)
r:FireServer("hi", { a = 1 })

print(pcall(function()
	game:GetService("Chat"):Chat(game.Players.LocalPlayer.Character, "yo")
end))

print(pcall(function()
	game.Players:Chat("yo")
end))

print(pcall(function()
	game.Players.LocalPlayer:Kick("bye")
	print("after kick")
end))

print(pcall(function()
	game:Shutdown()
end))

print(pcall(function()
	game:GetService("TeleportService"):Teleport(5)
end))

print(pcall(function()
	game:GetService("HttpService"):RequestAsync({ Url = "http://x" })
end))

print("channels", T:WaitForChild("TextChannels", 1))
local g = T:WaitForChild("TextChannels").RBXGeneral

T.MessageReceived:Connect(function(m)
	print("got", m.Text, m.TextSource.Name)
end)

print(g:SendAsync("hi there").Status)