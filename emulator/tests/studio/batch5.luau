local me = debug.info(1, "s")

local function raw(ok, e)
	e = tostring(e)
	local s = e:gsub(me:gsub("%p", "%%%0"), "$S")

	return (ok and "ok [" or "[") .. s .. "] " .. (#e - (e:find(me, 1, true) and #me or 0))
end

local function shapes(f, ...)
	local a = table.pack(...)
	local out = {}
	out[1] = raw(pcall(f, table.unpack(a, 1, a.n)))

	out[2] = raw(pcall(function()
		return f(table.unpack(a, 1, a.n))
	end))

	out[3] = raw(pcall(function()
		local r = f(table.unpack(a, 1, a.n))
		return r
	end))

	local co = coroutine.create(f)
	out[4] = raw(coroutine.resume(co, table.unpack(a, 1, a.n)))
	out[5] = raw(pcall(coroutine.wrap(f), table.unpack(a, 1, a.n)))

	out[6] = raw(xpcall(f, function(m)
		return m
	end, table.unpack(a, 1, a.n)))

	return table.concat(out, " ")
end

local RunService = game:GetService("RunService")
local signal = game.ChildRemoved
local connection = signal:Connect(function() end)

P("isa", function()
	return shapes(Enum.Material.Grass.IsA)
end)

P("fromname", function()
	return shapes(Enum.Material.FromName)
end)

P("fromvalue", function()
	return shapes(Enum.Material.FromValue)
end)

P("random", function()
	return shapes(Random.new, {})
end)

P("disconnect", function()
	return shapes(connection.Disconnect)
end)

P("disconnect nil", function()
	return shapes(connection.Disconnect, nil)
end)

P("connect", function()
	return shapes(signal.Connect)
end)

P("wait", function()
	return shapes(signal.Wait)
end)

P("isstudio", function()
	return shapes(RunService.IsStudio)
end)

P("getchildren", function()
	return shapes(game.GetChildren)
end)

P("clearall", function()
	return shapes(game.ClearAllChildren, UDim2.new(), 1)
end)

P("waitforchild", function()
	return shapes(game.WaitForChild, nil)
end)

P("setfenv", function()
	return shapes(setfenv, print, {})
end)

P("dumpheap", function()
	return shapes(debug.dumpheap)
end)

P("setcat", function()
	return shapes(debug.setmemorycategory)
end)

P("v3new", function()
	return shapes(Vector3.new, {})
end)

P("instancenew", function()
	return shapes(Instance.new, "Nope")
end)

P("getservice", function()
	return shapes(game.GetService, game, "Nope")
end)

P("namecall", function()
	local out = {}

	for _, f in
		{
			function()
				Enum.Material.Grass:IsA()
			end,
			function()
				Enum.Material:FromName()
			end,
			function()
				connection.Disconnect()
			end,
			function()
				signal.Connect()
			end,
			function()
				Random.new({})
			end,
			function()
				Enum.Material.Grass.IsA()
			end,
			function()
				RunService.IsStudio()
			end,
		}
	do
		out[#out + 1] = raw(pcall(f))
	end

	return table.concat(out, " ")
end)