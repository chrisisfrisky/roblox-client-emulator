local function spin(name, clock, span)
	local from, turns = clock(), 0

	while clock() - from < span do
		turns += 1

		if turns > 2e7 then
			print("FAIL", name, "clock does not move")
			return
		end
	end

	print("ok", name, turns > 0)
end

spin("tick", tick, 0.2)
spin("os.clock", os.clock, 0.2)
spin("os.time", os.time, 1)
spin("elapsedTime", elapsedTime, 0.2)

spin("GetServerTimeNow", function()
	return workspace:GetServerTimeNow()
end, 0.2)

spin("DateTime", function()
	return DateTime.now().UnixTimestampMillis
end, 200)

local before = time()
spin("tick again", tick, 0.1)
print(time() == before and "ok" or "FAIL", "time() holds within a frame")
task.wait(1)
print(math.abs(time() - before - 1) < 0.1 and "ok" or "FAIL", "time() moves with frames")

local function poll(name, read, span)
	local from = read()

	for _ = 1, 600 do
		task.wait()

		if read() - from >= span then
			print("ok", name)
			return
		end
	end

	print("FAIL", name, "does not move", from, read())
end

poll("DistributedGameTime", function()
	return workspace.DistributedGameTime
end, 1)

local sound = Instance.new("Sound", workspace)
sound.SoundId = "rbxassetid://1"
sound.Looped = true
sound:Play()

poll("Sound.TimePosition", function()
	return sound.TimePosition
end, 0.5)

local track = game:GetService("Players").LocalPlayer.Character.Humanoid.Animator:LoadAnimation((function()
	local animation = Instance.new("Animation")
	animation.AnimationId = "rbxassetid://2"

	return animation
end)())

track.Looped = true
track:Play()

poll("AnimationTrack.TimePosition", function()
	return track.TimePosition
end, 0.5)

local rounds = 0

local function again()
	rounds += 1
	spawn(again)
end

spawn(again)
task.wait(1)
print(rounds > 10 and rounds < 100 and "ok" or "FAIL", "self spawning loop", rounds)