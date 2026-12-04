case("order.basic", function(put)
	local log = {}

	task.defer(function()
		log[#log + 1] = "defer"
	end)

	task.delay(0, function()
		log[#log + 1] = "delay0"
	end)

	task.spawn(function()
		log[#log + 1] = "spawn"
	end)

	log[#log + 1] = "main"
	task.wait(0.1)
	put(log)
end)

case("order.nested", function(put)
	local log = {}

	task.defer(function()
		log[#log + 1] = "d1"

		task.defer(function()
			log[#log + 1] = "d1.1"
		end)

		task.spawn(function()
			log[#log + 1] = "d1.s"
		end)

		log[#log + 1] = "d1 end"
	end)

	task.defer(function()
		log[#log + 1] = "d2"
	end)

	task.spawn(function()
		log[#log + 1] = "s1"
		task.wait()
		log[#log + 1] = "s1 woke"
	end)

	task.spawn(function()
		task.wait()
		log[#log + 1] = "s2 woke"
	end)

	task.wait(0.1)
	put(log)
end)

case("order.delays", function(put)
	local log = {}

	task.delay(0.06, function()
		log[#log + 1] = "c"
	end)

	task.delay(0.02, function()
		log[#log + 1] = "a"
	end)

	task.delay(0.04, function()
		log[#log + 1] = "b"
	end)

	task.delay(0.02, function()
		log[#log + 1] = "a2"
	end)

	task.wait(0.15)
	put(log)
end)

case("spawn.values", function(put, try)
	local co = task.spawn(function(a, b)
		task.wait()
		return a, b
	end, 1, 2)

	put(typeof(co), coroutine.status(co))
	task.wait(0.05)
	put(coroutine.status(co))

	local parked = coroutine.create(function(...)
		put("resumed with", ...)
		put("then", coroutine.yield())
	end)

	put(task.spawn(parked, "x") == parked)
	put(task.spawn(parked, "y") == parked, coroutine.status(parked))

	try(function()
		task.spawn(5)
	end)

	try(function()
		task.defer()
	end)

	try(function()
		task.delay("x", print)
	end)

	try(function()
		task.spawn(parked)
	end)

	try(function()
		return task.wait("x")
	end)
end)

case("cancel", function(put, try)
	local ran = 0

	local a = task.delay(0.02, function()
		ran += 1
	end)

	local b = task.defer(function()
		ran += 10
	end)

	local c = task.spawn(function()
		task.wait(0.02)
		ran += 100
	end)

	task.cancel(a)
	task.cancel(b)
	task.cancel(c)
	task.wait(0.08)
	put(ran, coroutine.status(a), coroutine.status(b), coroutine.status(c))

	try(function()
		task.cancel(a)
	end)

	try(function()
		task.cancel(coroutine.running())
	end)

	try(function()
		task.cancel(5)
	end)
end)

case("wait.results", function(put)
	local a = task.wait()
	local b = task.wait(0.05)
	local c, d = wait(0.05)
	put(type(a), a > 0, a < 0.2, b >= 0.049, b < 0.2, type(c), c >= 0.049, type(d), select("#", task.wait()))
end)

case("coroutines", function(put, try)
	put(coroutine.isyieldable(), typeof(coroutine.running()), coroutine.status(coroutine.running()))

	local co = coroutine.create(function()
		task.wait(0.02)
		return "done"
	end)

	put(coroutine.resume(co))
	put(coroutine.status(co))
	task.wait(0.06)
	put(coroutine.status(co))

	local w = coroutine.wrap(function()
		task.wait(0.02)
		return 5
	end)

	try(w)

	local y = coroutine.create(function()
		coroutine.yield(1, 2)
	end)

	put(coroutine.resume(y))
	put(coroutine.close(y), coroutine.status(y))
end)

case("pcall.yield", function(put)
	put(pcall(function()
		task.wait(0.02)
		return 1
	end))

	put(pcall(function()
		task.wait(0.02)
		error("late")
	end))

	put(xpcall(function()
		task.wait(0.02)
		error("late2")
	end, function(m)
		return "handled " .. (m:match("late2") or "?")
	end))
end)

case("runservice", function(put)
	local rs = game:GetService("RunService")
	local log, conns = {}, {}

	for _, name in ipairs({ "Heartbeat", "Stepped", "PreAnimation", "PreSimulation", "PostSimulation" }) do
		conns[#conns + 1] = rs[name]:Connect(function(...)
			if #log < 14 then
				log[#log + 1] = name .. "/" .. select("#", ...)
			end
		end)
	end

	rs.Heartbeat:Wait()
	table.clear(log)
	task.wait(0.1)

	for _, c in ipairs(conns) do
		c:Disconnect()
	end

	put({ table.unpack(log, 1, 7) })
	put(type(rs.Heartbeat:Wait()), type(rs.RenderStepped:Wait()))
end)

case("bindrender", function(put, try)
	local rs = game:GetService("RunService")
	local log = {}

	rs:BindToRenderStep("parityB", 300, function()
		if #log < 4 then
			log[#log + 1] = "b"
		end
	end)

	rs:BindToRenderStep("parityA", 100, function()
		if #log < 4 then
			log[#log + 1] = "a"
		end
	end)

	for _ = 1, 40 do
		if #log >= 4 then
			break
		end

		task.wait(0.05)
	end

	rs:UnbindFromRenderStep("parityA")
	rs:UnbindFromRenderStep("parityB")
	put(log)

	try(function()
		rs:UnbindFromRenderStep("never")
	end)
end)

case("clocks", function(put)
	local a, b, c, d = os.clock(), time(), tick(), workspace:GetServerTimeNow()
	task.wait(0.1)

	put(
		os.clock() - a >= 0,
		time() - b > 0.09,
		time() - b < 0.4,
		tick() - c > 0.09,
		workspace:GetServerTimeNow() - d > 0.09
	)

	put(
		math.floor(os.time() / 100) == math.floor(tick() / 100),
		type(elapsedTime()),
		type(workspace.DistributedGameTime)
	)
end)