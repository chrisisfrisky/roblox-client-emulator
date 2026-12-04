local id = game.GameId

if id == 182381238 then
	print("right game")
else
	print("wrong game")
end

local allowed = { [182381238] = true }

if allowed[game.PlaceId] then
	print("allowed place")
end

local banned = { 5, 111111111 }

if table.find(banned, game.Players.LocalPlayer.UserId) then
	print("banned user")
end

local name = game.Players.LocalPlayer.Name

if name == "Builderman" or name ~= "LocalName" then
	print("odd name")
end

if game.PlaceId > 100000 then
	print("big place")
end

local hum = game.Players.LocalPlayer.Character:WaitForChild("Humanoid")

if hum.WalkSpeed <= 16 then
	print("normal speed")
end

pcall(function()
	error("caught on purpose")
end)

task.spawn(function()
	if id ~= 1 then
		print("in a thread")
	end
end)

game:GetService("RunService").Heartbeat:Once(function()
	if game.GameId == 42 then
		print("never")
	end

	print("in an event")
end)

task.wait(0.2)