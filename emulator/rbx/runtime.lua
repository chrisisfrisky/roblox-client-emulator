return function(
	config,
	D,
	buildInstances,
	enums,
	path2d,
	api,
	signatures,
	U,
	oracle,
	moreTypes,
	behaviour,
	argumentsModule,
	cameraModule,
	jointsModule,
	textModule,
	localizationModule,
	humanoidModule,
	inputModule,
	layoutModule,
	physicsModule,
	reflectionModule,
	reflectionDb,
	collectionsModule,
	membersModule,
	editableModule,
	editableMeshModule
)
	local LOCKED = "The metatable is locked"

	local R = {
		bound = {},
		verbose = config.verbose,
		writes = true,
		physics = {},
		afterSimulation = {},
		afterPreSimulation = {},
		logQueue = {},
	}

	local time = 1000
	local start = time

	function R.clock()
		return time - start
	end

	local processor = os.clock()
	local absorbed, lag, frameStart, gameNow = 0, 0, nil, 0

	local function late()
		local spent = frameStart and os.clock() - frameStart or 0

		return spent > 0.1 and spent or 0
	end

	function R.wall()
		return time - start + os.clock() - processor - absorbed
	end

	D.wall = R.wall
	R.epoch = os.time()
	D.epoch = R.epoch

	local eventMark = config.events and ("\30" .. config.events)
	local eventCount, EVENT_LIMIT = 0, 20000
	local threadIds, threadCount = setmetatable({}, { __mode = "k" }), 0

	local function json(v)
		local t = type(v)

		if t == "string" then
			return '"' .. v:gsub('[%c"\\]', function(ch)
				return string.format("\\u%04x", ch:byte())
			end) .. '"'
		elseif t == "number" then
			if v ~= v or v == math.huge or v == -math.huge then
				return "null"
			end

			local text = string.format("%.10g", v)
			return tonumber(text) == v and text or string.format("%.17g", v)
		elseif t == "boolean" then
			return v and "true" or "false"
		elseif t == "table" then
			local out = {}

			if v[1] ~= nil then
				for i = 1, #v do
					out[i] = json(v[i])
				end

				return "[" .. table.concat(out, ",") .. "]"
			end

			for key, value in pairs(v) do
				out[#out + 1] = json(tostring(key)) .. ":" .. json(value)
			end

			return "{" .. table.concat(out, ",") .. "}"
		end

		return "null"
	end

	function R.event(kind, fields, always)
		if not eventMark then
			return
		end

		if not always then
			eventCount += 1

			if eventCount > EVENT_LIMIT then
				if eventCount == EVENT_LIMIT + 1 then
					host.write(eventMark .. '{"k":"capped"}')
				end

				return
			end
		end

		local co = coroutine.running()

		if not threadIds[co] then
			threadCount += 1
			threadIds[co] = threadCount
		end

		fields.k, fields.t, fields.th = kind, time - start, threadIds[co]

		if fields.site == nil then
			fields.site, fields.ln = host.site()
		end

		host.write(eventMark .. json(fields))
	end

	local instanceIds, instanceCount = setmetatable({}, { __mode = "k" }), 0

	local hexOf = function(text)
		return (text:gsub(".", function(ch)
			return string.format("%02x", ch:byte())
		end))
	end

	function R.value(v)
		local t = typeof(v)

		if t == "string" then
			return { type = t, v = #v > 300 and v:sub(1, 300) or v, n = #v }
		elseif t == "number" or t == "boolean" then
			return { type = t, v = v }
		elseif t == "nil" then
			return { type = t }
		elseif t == "buffer" then
			return { type = t, n = buffer.len(v), hex = hexOf(buffer.readstring(v, 0, math.min(32, buffer.len(v)))) }
		elseif type(v) == "vector" then
			return { type = t, v = tostring(v) }
		elseif type(v) == "userdata" then
			local I = R.I

			if I and I.nodes[v] then
				if not instanceIds[v] then
					instanceCount += 1
					instanceIds[v] = instanceCount
				end

				return { type = "Instance", id = instanceIds[v], class = I.nodes[v].ClassName, path = I.fullName(v) }
			elseif D.data[v] ~= nil then
				local tracing = D.tracer
				D.tracer = nil
				local ok, text = pcall(tostring, v)
				D.tracer = tracing

				return { type = t, v = ok and text or nil }
			end
		end

		return { type = t }
	end

	R.readEvents = (config.events and config.trace) and true or nil

	if config.inspect and eventMark then
		host.inspectat(eventMark, config.inspect, function(v)
			local d = R.value(v)
			return d.path or (d.v ~= nil and tostring(d.v)) or nil
		end)
	end

	function R.readEvent(instance, key, value)
		if type(value) == "function" then
			return
		end

		local site, ln = host.site(2)

		if site then
			R.event("read", {
				api = "read",
				target = R.value(instance),
				args = { R.value(key) },
				ret = { R.value(value) },
				site = site,
				ln = ln,
			})
		end
	end

	local counts, order, sent, lastAt = {}, {}, {}, {}
	local repeats, REPEAT_LIMIT = 0, 300000

	function R.emit(line, subject)
		lastAt[line] = time - start
		local n = (counts[line] or 0) + 1
		counts[line] = n

		if n == 1 then
			order[#order + 1] = { t = time - start, line = line }

			if config.live then
				host.write("+ " .. line)
			end

			R.event("touch", {
				line = line,
				rep = eventMark and n or nil,
				target = eventMark and subject ~= nil and R.value(subject) or nil,
			})

			return
		end

		if not eventMark or repeats >= REPEAT_LIMIT then
			return
		end

		repeats += 1
		R.event("touch", { line = line, rep = n, target = subject ~= nil and R.value(subject) or nil }, true)
	end

	local function show(v, depth)
		depth = depth or 0
		local t = typeof(v)

		if t == "string" then
			if v:find("[%z\1-\8\14-\31\127-\255]") then
				return "bin["
					.. #v
					.. "]"
					.. v:sub(1, 64):gsub(".", function(ch)
						return string.format("%02x", ch:byte())
					end)
			end

			return string.format("%q", v:sub(1, 120))
		elseif t == "buffer" then
			return "buffer["
				.. buffer.len(v)
				.. "]"
				.. buffer.tostring(v):sub(1, 64):gsub(".", function(ch)
					return string.format("%02x", ch:byte())
				end)
		elseif t == "table" then
			if depth > 2 then
				return "{..}"
			end

			local out, n = {}, 0

			for key, value in pairs(v) do
				n += 1

				if n > 24 then
					out[#out + 1] = ".."
					break
				end

				out[#out + 1] = (type(key) == "string" and key or "[" .. show(key, depth + 1) .. "]")
					.. "="
					.. show(value, depth + 1)
			end

			return "{" .. table.concat(out, ", ") .. "}"
		elseif t == "Instance" then
			return "<" .. R.fullName(v) .. ">"
		end

		return tostring(v)
	end

	R.show = show

	local history = {}

	function R.logged(kind, message, context)
		local entry =
			{ message = message, messageType = D.enum("MessageType", kind), timestamp = R.epoch + (time - start) }

		history[#history + 1] = entry
		local I = R.I
		local service = I and I.service("LogService")
		local signal = service and I.nodes[service].signals.MessageOut

		if signal and not R.delivering then
			R.logQueue[#R.logQueue + 1] = { signal, message, entry.messageType, context or {} }
		end
	end

	R.history = history

	local internal = {
		runtime = true,
		instances = true,
		behaviour = true,
		camera = true,
		arguments = true,
		datatypes = true,
		moretypes = true,
		signatures = true,
		enums = true,
		oracle = true,
		path2d = true,
	}

	function R.engineWarn(message, kind)
		local frames = {}

		for level = 2, 40 do
			local source, line, name = debug.info(level, "sln")

			if not source then
				break
			end

			if source ~= "[C]" and not internal[source] and line and line > 0 then
				frames[#frames + 1] = "Script '"
					.. source
					.. "', Line "
					.. line
					.. (name and name ~= "" and " - function " .. name or "")
			end
		end

		kind = kind or "MessageWarning"
		R.send("engine", "", message)

		if #frames > 0 then
			local indent = message:find("expects a string", 1, true) and "\n    " or "\n"
			message = table.concat({ message, "Stack Begin", table.concat(frames, indent), "Stack End" }, indent)
		end

		R.logged(kind, message)
	end

	function R.send(kind, target, ...)
		if kind == "warn" or kind == "print" then
			local parts = {}

			for i = 1, select("#", ...) do
				parts[i] = tostring((select(i, ...)))
			end

			R.logged(kind == "warn" and "MessageWarning" or "MessageOutput", table.concat(parts, " "))
		end

		local args = {}

		for i = 1, select("#", ...) do
			args[i] = show((select(i, ...)))
		end

		if eventMark then
			if kind == "print" or kind == "warn" or kind == "engine" then
				local parts = {}

				for i = 1, select("#", ...) do
					parts[i] = tostring((select(i, ...))):sub(1, 2000)
				end

				R.event(kind, { text = table.concat(parts, " ") })
			else
				local sentArgs = {}

				for i = 1, select("#", ...) do
					local value = (select(i, ...))
					local type_ = typeof(value)
					local typed = R.value(value)
					typed.type, typed.text = type_, args[i]
					typed.size = type_ == "string" and #value or type_ == "buffer" and buffer.len(value) or nil
					sentArgs[i] = typed
				end

				R.event("send", { method = kind, target = target, args = sentArgs })
			end
		end

		local line = string.format("%8.2f %s %s (%s)", time - start, kind, target, table.concat(args, ", "))
		sent[#sent + 1] = line

		if config.live then
			host.write("> " .. line)
		end
	end

	local builtins = {}

	for _, library in ipairs({ math, string, table, coroutine, bit32, utf8, buffer, os, debug }) do
		for name, value in pairs(library) do
			if type(value) == "function" then
				builtins[name] = true
			end
		end
	end

	for _, name in ipairs({
		"error",
		"assert",
		"getfenv",
		"setfenv",
		"ipairs",
		"pairs",
		"next",
		"select",
		"tonumber",
		"tostring",
		"type",
		"unpack",
		"rawset",
		"rawget",
		"rawlen",
		"rawequal",
		"setmetatable",
		"getmetatable",
		"newproxy",
		"pcall",
		"xpcall",
		"Error",
		"Log",
	}) do
		builtins[name] = true
	end

	local errored = setmetatable({}, { __mode = "k" })

	R.aliases = setmetatable({}, { __mode = "k" })

	function R.scriptOf(co)
		for level = 0, 40 do
			local ok, f = pcall(debug.info, co, level, "f")

			if not ok or not f then
				return nil
			end

			if debug.info(f, "s") ~= "[C]" then
				local caller = getfenv(f).script

				if caller then
					return R.aliases[caller] or caller
				end
			end
		end

		return nil
	end

	local function failed(co, err, trace)
		errored[co] = true
		local logged = R.thrown and err ~= nil and R.thrown[err]

		if type(err) ~= "string" and type(err) ~= "number" then
			err = "Error occurred, no output from Luau."
		end

		R.emit("THREAD ERROR " .. tostring(err))
		local context = R.I and R.I.service("ScriptContext")
		local signal = context and R.I.nodes[context].signals.Error

		if signal then
			local told = {}

			for line in tostring(trace or ""):gmatch("[^\n]+") do
				local source, number, name = line:match("^(.-):(%d+)(.*)$")

				if source and source ~= "[C]" and not internal[source] and tonumber(number) > 0 then
					name = name:match("function (.+)$")
					told[#told + 1] = source .. ", line " .. number .. (name and " - function " .. name or "") .. "\n"
				end
			end

			R.I.fire(signal, tostring(err), table.concat(told), not R.headless and R.scriptOf(co) or nil)
		end

		local raiser = tostring(trace or ""):match("^%[C%] function ([%w_]+)")
		local joined = R.headless and not logged or raiser ~= nil and not builtins[raiser]

		if not joined then
			R.logged("MessageError", tostring(err))
		end

		local frames = {}

		for line in tostring(trace or ""):gmatch("[^\n]+") do
			local source, number, name = line:match("^(.-):(%d+)(.*)$")

			if source and source ~= "[C]" and not internal[source] and tonumber(number) > 0 then
				name = name:match("function (.+)$")

				frames[#frames + 1] = "Script '"
					.. source
					.. "', Line "
					.. number
					.. (name and " - function " .. name or "")
			end
		end

		if joined then
			local text = tostring(err)

			if #frames > 0 then
				text = table.concat({ text, "Stack Begin", table.concat(frames, "\n    "), "Stack End" }, "\n    ")
			elseif R.headless then
				text = table.concat({ text, "Stack Begin", "Stack End" }, "\n    ")
			end

			R.logged("MessageError", text)
		elseif #frames > 0 then
			R.logged("MessageInfo", "Stack Begin")

			for _, frame in ipairs(frames) do
				R.logged("MessageInfo", frame)
			end

			R.logged("MessageInfo", "Stack End")
		end
	end

	function R.nonSuspended(co)
		local me = coroutine.running()
		local was = errored[me]
		local dead = co and coroutine.status(co) == "dead" and debug.traceback(co) or ""
		failed(me, "cannot resume non-suspended coroutine", dead ~= "" and dead or debug.traceback("", 2))
		errored[me] = was
	end

	function R.stack()
		local frames = {}

		for level = 2, 40 do
			local source, line, name = debug.info(level, "sln")

			if not source then
				break
			end

			if source ~= "[C]" and not internal[source] and line and line > 0 then
				frames[#frames + 1] = "Script '"
					.. source
					.. "', Line "
					.. line
					.. (name and name ~= "" and " - function " .. name or "")
			end
		end

		return frames
	end

	function R.run(co, ...)
		local ok, err, trace = host.schedule(co, ...)

		if not ok then
			failed(co, err, trace)
		end

		return ok, err, trace
	end

	local function brief(v)
		local t = typeof(v)

		if t == "number" then
			return string.format("%.17g", v)
		elseif t == "string" then
			return string.format("%q", v:sub(1, 80))
		elseif t == "function" then
			local name = debug.info(v, "s") == "[C]" and debug.info(v, "n")
			return name and name ~= "" and "fn " .. name or "luafunc"
		elseif t == "table" then
			return "table#" .. #v
		elseif t == "buffer" then
			return "buffer[" .. buffer.len(v) .. "]"
		end

		return (tostring(v):gsub("0x%x+", ""))
	end

	local replay

	if config.trace or config.oracle then
		D.tracer = function(name, f, ...)
			local args = table.pack(...)
			local results = table.pack(host.capture(f, ...))

			if replay and results[1] then
				replay.apply(name, args, results)
			end

			if not config.trace then
				if not results[1] then
					error(results[2], 0)
				end

				return table.unpack(results, 2, results.n)
			end

			local a, r = {}, {}

			for i = 1, math.min(args.n, 6) do
				a[i] = brief(args[i])
			end

			for i = 2, math.min(results.n, 4) do
				r[#r + 1] = brief(results[i])
			end

			local call = (
				(
					"call "
					.. (R.logSteps and ("@" .. tostring(host.steps()) .. " ") or "")
					.. name
					.. " 0 ("
					.. table.concat(a, ", ")
					.. ") -> "
					.. (results[1] and "" or "ERR ")
					.. table.concat(r, ", ")
				):gsub("%c", " ")
			)

			host.write(call)

			if R.event and config.events then
				local typedArgs, typedResults = {}, {}

				for i = 1, math.min(args.n, 6) do
					typedArgs[i] = R.value(args[i])
				end

				if results[1] then
					for i = 2, math.min(results.n, 4) do
						typedResults[#typedResults + 1] = R.value(results[i])
					end
				else
					typedResults[1] = R.value(results[2])
				end

				R.event("call", {
					line = call:sub(6),
					api = name,
					args = typedArgs,
					ret = typedResults,
					ok = results[1],
				})
			end

			if not results[1] then
				error(results[2], 0)
			end

			return table.unpack(results, 2, results.n)
		end
	end

	local c = D.c
	local tracer = D.tracer
	D.tracer = nil

	enums(D, api)
	moreTypes(D)
	D.applySignatures()
	local P = path2d(D)
	local I = buildInstances(D, api, P, R)
	R.fullName = I.fullName
	I.arguments = argumentsModule(D, I, api, R)
	behaviour(D, I, api, R)
	cameraModule(D, I, api, R)
	jointsModule(D, I, api, R)
	humanoidModule(D, I, api, R)
	inputModule(D, I, api, R)
	textModule(D, I, api, R)
	layoutModule(D, I, api, R)

	if config.physics ~= false then
		physicsModule(D, I, api, R, config)
	end

	localizationModule(D, I, api, R)
	reflectionModule(D, I, api, R, reflectionDb)
	collectionsModule(D, I, api, R)
	membersModule(D, I, api, R)
	editableModule(D, I, api, R)
	editableMeshModule(D, I, api, R)

	if config.oracle then
		replay = oracle(D, I)
	end

	local sleeping, deferred = {}, {}
	local renderBound, renderOrder = {}, 0
	R.stepping = {}
	R.invent = config.invent

	local depth, states = 0, setmetatable({}, { __mode = "k" })
	local beats = 0

	local function queue(item, how)
		item.depth = depth + 1

		if item.depth > 80 then
			local message = "Maximum re-entrancy depth (80) exceeded"

			if how == "task" then
				message = message .. " calling task.defer"
			elseif item.entry and item.entry.fn then
				local name, line, source = debug.info(item.entry.fn, "nls")

				message = "Maximum event re-entrancy depth exceeded for "
					.. tostring(item.signal)
					.. " when calling "
					.. (name ~= "" and name or "anonymous function")
					.. " on line "
					.. line
					.. " in "
					.. source

				deferred[#deferred + 1] = {
					depth = 1,
					args = table.pack(),
					co = coroutine.create(function()
						R.logged("MessageError", message)
					end),
				}

				return
			end

			R.logged("MessageError", message)

			return
		end

		deferred[#deferred + 1] = item
	end

	local engineEvent = false

	function R.deliver(co, entry, signal, ...)
		if config.deferred and not engineEvent then
			queue({ co = co, entry = entry, signal = signal, args = table.pack(...) }, "event")
		else
			local was = engineEvent
			engineEvent = false
			R.run(co, ...)
			engineEvent = was
		end
	end

	function R.later(fn)
		queue({ co = coroutine.create(fn), args = table.pack() }, "event")
	end

	function R.resume(co, ...)
		if coroutine.status(co) == "suspended" then
			R.run(co, ...)
		end
	end

	function R.after(seconds, callback)
		sleeping[#sleeping + 1] =
			{ co = coroutine.create(callback), at = time + late() + math.max(seconds, 1 / 60), args = table.pack() }
	end

	function R.bindRender(name, priority, fn)
		renderOrder += 1
		renderBound[renderOrder] = { name = name, fn = fn, priority = priority, order = renderOrder }
	end

	function R.unbindRender(name)
		local removed = 0

		for order, item in pairs(table.clone(renderBound)) do
			if item.name == name then
				renderBound[order] = nil
				removed += 1
			end
		end

		if removed > 1 then
			R.logged(
				"MessageWarning",
				"RunService:UnbindFromRenderStep removed different functions with same reference name "
					.. tostring(name)
					.. " "
					.. removed
					.. " times."
			)
		end
	end

	local function thread(f, name)
		if type(f) == "thread" then
			return f
		end

		if type(f) ~= "function" then
			error("invalid argument #1 to '" .. name .. "' (function or thread expected)", 0)
		end

		return coroutine.create(f)
	end

	local task = {}

	local function free(co, call)
		if states[co] then
			error(
				"Cannot call task." .. call .. " on a thread that is already '" .. states[co] .. "' in the task library",
				0
			)
		end
	end

	task.spawn = c(function(f, ...)
		local co = thread(f, "spawn")
		free(co, "spawn")

		if R.categories then
			R.categories[co] = R.categories[co] or R.categories[coroutine.running()]
		end

		local status = coroutine.status(co)

		if status == "suspended" then
			R.run(co, ...)
		elseif select("#", ...) > 0 then
			error("cannot spawn non-suspended coroutine with arguments", 0)
		elseif status == "running" or status == "normal" or errored[co] or host.died(co) then
			R.nonSuspended(co)
		end

		return co
	end, "spawn")

	task.defer = c(function(f, ...)
		local co = thread(f, "defer")
		free(co, "defer")
		states[co] = "deferred"
		queue({ co = co, args = table.pack(...) }, "task")

		return co
	end, "defer")

	task.delay = c(function(seconds, f, ...)
		local co = thread(f, "delay")
		free(co, "delay")
		states[co] = "delayed"
		R.emit("task.delay " .. tostring(seconds))
		seconds = tonumber(seconds) or 0

		if seconds ~= seconds or seconds == math.huge then
			R.engineWarn("Calling task.wait(t) where t is either NaN or infinite will cause t to default to 0.")
		end

		if not (seconds > 0) or seconds == math.huge then
			seconds = 0
		end

		sleeping[#sleeping + 1] = {
			co = co,
			at = time + late() + (seconds or 0) + (R.lead or 0),
			key = time + math.max(seconds or 0, 1 / 60) + (R.lead or 0),
			args = table.pack(...),
		}

		return co
	end, "delay")

	task.wait = c(function(seconds)
		if not coroutine.isyieldable() then
			error("thread is not yieldable", 0)
		end

		seconds = tonumber(seconds) or 0

		if not (seconds > 0) then
			seconds = 0
		end

		R.emit("task.wait " .. string.format("%.3g", seconds))

		if states[coroutine.running()] == "deferred" then
			free(coroutine.running(), "wait")
		end

		states[coroutine.running()] = "waiting"

		sleeping[#sleeping + 1] = {
			co = coroutine.running(),
			at = time + late() + math.max(seconds, 1 / 60) + (R.lead or 0),
			since = time + late(),
		}

		return coroutine.yield()
	end, "wait")

	R.sleep = task.wait

	task.cancel = c(function(co)
		for _, list in ipairs({ sleeping, deferred }) do
			for i = #list, 1, -1 do
				if list[i].co == co then
					table.remove(list, i)
				end
			end
		end

		states[co] = nil

		if co == coroutine.running() or coroutine.status(co) == "normal" then
			error("\1cannot cancel thread", 0)
		end

		if coroutine.status(co) == "suspended" then
			coroutine.close(co)
		end
	end, "cancel")

	task.desynchronize = c(function() end, "desynchronize")
	task.synchronize = c(function() end, "synchronize")

	local function anything(path)
		local proxy = newproxy(true)
		local meta = getmetatable(proxy)
		local cache = {}

		meta.__index = function(_, k)
			if cache[k] == nil then
				R.emit("read " .. path .. "." .. tostring(k))
				cache[k] = anything(path .. "." .. tostring(k))
			end

			return cache[k]
		end

		meta.__newindex = function(_, k, v)
			R.emit("write " .. path .. "." .. tostring(k) .. " = " .. show(v))
			cache[k] = v
		end

		meta.__call = function(_, ...)
			local args = {}

			for i = 1, select("#", ...) do
				args[i] = show((select(i, ...)))
			end

			R.emit("call " .. path .. "(" .. table.concat(args, ", ") .. ")")
			return anything(path .. "()")
		end

		meta.__tostring = function()
			return path
		end

		meta.__len = function()
			return 0
		end

		return proxy
	end

	local function library(source, extra, remove)
		local out = table.clone(source)

		for k, v in pairs(extra or {}) do
			out[k] = v
		end

		for _, k in ipairs(remove or {}) do
			out[k] = nil
		end

		return table.freeze(out)
	end

	local function ordered(source, order)
		local out = {}

		for key in string.gmatch(order, "%S+") do
			out[key] = source[key]
		end

		for key, value in source do
			out[key] = value
		end

		return out
	end

	local base = {}

	for _, name in ipairs({
		"assert",
		"error",
		"getfenv",
		"getmetatable",
		"setfenv",
		"setmetatable",
		"ipairs",
		"pairs",
		"next",
		"pcall",
		"xpcall",
		"rawequal",
		"rawget",
		"rawset",
		"rawlen",
		"select",
		"tonumber",
		"tostring",
		"type",
		"typeof",
		"unpack",
		"newproxy",
		"gcinfo",
		"math",
		"string",
		"table",
		"coroutine",
		"bit32",
		"vector",
	}) do
		base[name] = getfenv()[name]
	end

	base.buffer = table.freeze(ordered(
		library(buffer, nil, { "readinteger", "writeinteger" }),
		"readu32 readi8 writeu16 tostring readi16 readu16 len readbits writef64 readi32 create writeu8 readstring readu8 readf32 writei32 writei8 readf64 fromstring writei16 writestring writeu32 fill writef32 copy writebits"
	))
	local profile = c(function() end, "profilebegin")
	local traced = host.debuglib()
	local categories = setmetatable({}, { __mode = "k" })
	R.categories = categories

	local function category()
		local own = categories[coroutine.running()]

		if own then
			return own
		end

		if config.executor then
			return ""
		end

		local caller = not R.headless and R.callerScript and R.callerScript()

		if caller then
			return caller.Name
		end

		for level = 2, 20 do
			local chunk = debug.info(level, "s")

			if chunk and chunk ~= "[C]" and chunk ~= "runtime" and chunk ~= "behaviour" and chunk ~= "datatypes" then
				return "=" .. chunk
			end
		end

		return "default"
	end

	base.debug = library(debug, {
		info = traced.info,
		traceback = traced.traceback,
		profilebegin = profile,
		profileend = c(function() end, "profileend"),
		setmemorycategory = c(function(...)
			local name = ...

			if type(name) == "number" then
				name = tostring(name)
			elseif type(name) ~= "string" then
				if select("#", ...) == 0 then
					error("\1missing argument #1 to 'setmemorycategory' (string expected)", 0)
				end

				error("\1invalid argument #1 to 'setmemorycategory' (string expected, got " .. typeof(name) .. ")", 0)
			end

			local previous = category()
			categories[coroutine.running()] = name

			return previous
		end, "setmemorycategory"),
		getmemorycategory = c(function()
			return category()
		end, "getmemorycategory"),
		resetmemorycategory = c(function()
			if not R.headless then
				categories[coroutine.running()] = nil
			end
		end, "resetmemorycategory"),
		dumpheap = c(function()
			error("debug.dumpheap is not enabled.", 0)
		end, "dumpheap"),
		dumprefs = c(function()
			error("debug.dumprefs is not enabled.", 0)
		end, "dumprefs"),
		loadmodule = c(function()
			error("debug.loadmodule is not enabled.", 0)
		end, "loadmodule"),
		tracerefs = c(function()
			error("debug.tracerefs is not enabled.", 0)
		end, "tracerefs"),
		dumpcodesize = c(function()
			error("dumpcodesize can only be called from CommandBar", 0)
		end, "dumpcodesize"),
	})

	base.utf8 = library(utf8, {
		graphemes = c(function(s, i, j)
			for index = 2, 3 do
				local bound = index == 2 and i or j

				if tonumber(bound) == nil and bound ~= nil then
					error(
						"\1invalid argument #"
							.. index
							.. " to 'graphemes' (number expected, got "
							.. typeof(bound)
							.. ")",
						0
					)
				end
			end

			return host.cfunction(U.graphemes(tostring(s), tonumber(i), tonumber(j)), "")
		end, "graphemes"),
		nfcnormalize = c(function(s)
			return U.nfc(tostring(s))
		end, "nfcnormalize"),
		nfdnormalize = c(function(s)
			return U.nfd(tostring(s))
		end, "nfdnormalize"),
	})
	base.utf8 = table.freeze(ordered(
		base.utf8,
		"charpattern codepoint nfcnormalize nfdnormalize offset len codes char graphemes"
	))

	local cpu = os.clock()

	base.os = library({
		clock = c(function()
			return os.clock() - cpu - absorbed + R.clock()
		end, "clock"),
		time = c(function(t)
			if t then
				local ok, result = pcall(os.time, t)

				if not ok then
					error((result:gsub("^.-:%d+: ", "")), 0)
				end

				return result
			end

			return math.floor(R.epoch + R.wall())
		end, "time"),
		date = os.date,
		difftime = os.difftime,
	})

	base.task = table.freeze(task)

	for name, value in pairs(D) do
		if type(value) == "table" and name:match("^%u") then
			base[name] = table.freeze(table.clone(value))
		end
	end

	local refusedNew = {
		AnimationPlayer = "The current thread cannot create 'AnimationPlayer' (lacking capability RobloxScript)",
		AuroraScript = "This type can not be instantiated",
		AvatarAbilityRules = "The current thread cannot create 'AvatarAbilityRules' (lacking capability RobloxScript)",
		Breakpoint = "The current thread cannot create 'Breakpoint' (lacking capability RobloxScript)",
		CSGDictionaryService = "The current thread cannot create 'CSGDictionaryService' (lacking capability RobloxEngine)",
		CustomLog = "The current thread cannot create 'CustomLog' (lacking capability InternalTest)",
		DebuggerWatch = "The current thread cannot create 'DebuggerWatch' (lacking capability LocalUser)",
		ExplorerFilter = "The current thread cannot create 'ExplorerFilter' (lacking capability RobloxScript)",
		FlyweightService = "The current thread cannot create 'FlyweightService' (lacking capability RobloxEngine)",
		FollowRotationBoneBehavior = "The current thread cannot create 'FollowRotationBoneBehavior' (lacking capability InternalTest)",
		FollowTwistBoneBehavior = "The current thread cannot create 'FollowTwistBoneBehavior' (lacking capability InternalTest)",
		InternalSyncItem = "Internal Permission is required for this feature.",
		Noise = "The current thread cannot create 'Noise' (lacking capability RobloxScript)",
		NonReplicatedCSGDictionaryService = "The current thread cannot create 'NonReplicatedCSGDictionaryService' (lacking capability RobloxEngine)",
		ParabolaAdornment = "ParabolaAdornment may only be instantiated by CoreScripts at this time",
		Player = "The current thread cannot create 'Player' (lacking capability WritePlayer)",
		PluginAction = "The current thread cannot create 'PluginAction' (lacking capability Plugin)",
		PluginCapabilities = "The current thread cannot create 'PluginCapabilities' (lacking capability Plugin)",
		RTAnimationTracker = "The current thread cannot create 'RTAnimationTracker' (lacking capability RobloxScript)",
		RealtimeMedia = "The current thread cannot create 'RealtimeMedia' (lacking capability InternalTest)",
		RelativeGui = "The current thread cannot create 'RelativeGui' (lacking capability RobloxScript)",
		StandalonePluginScripts = "The current thread cannot create 'StandalonePluginScripts' (lacking capability Plugin)",
		StateMachineDefinition = "The current thread cannot create 'StateMachineDefinition' (lacking capability RobloxScript)",
		StudioAttachment = "The current thread cannot create 'StudioAttachment' (lacking capability RobloxScript)",
		StudioCallout = "The current thread cannot create 'StudioCallout' (lacking capability RobloxScript)",
		TrackerStreamAnimation = "The current thread cannot create 'TrackerStreamAnimation' (lacking capability RobloxScript)",
		VideoDeviceInput = "The current thread cannot create 'VideoDeviceInput' (lacking capability RobloxScript)",
	}

	local alsoNew = {
		HeightmapImporterService = true,
		MemoryStoreService = true,
		ProximityPromptService = true,
		TestService = true,
		VirtualInputManager = true,
	}

	base.Instance = table.freeze({
		new = c(function(class, parent)
			if type(class) == "number" then
				class = tostring(class)
			end

			if type(class) ~= "string" then
				if class == nil then
					error("missing argument #1 to 'new' (string expected)", 0)
				end

				error("invalid argument #1 to 'new' (string expected, got " .. typeof(class) .. ")", 0)
			end

			local info = api.classes[class]

			if refusedNew[class] then
				error(refusedNew[class], 0)
			end

			if not info or info.creatable ~= "new" and not alsoNew[class] then
				error('Unable to create an Instance of type "' .. class .. '"', 0)
			end

			if parent ~= nil and typeof(parent) ~= "Instance" then
				error("invalid argument #2 to 'new' (Instance expected, got " .. typeof(parent) .. ")", 0)
			end

			R.emit("Instance.new " .. class)

			if parent then
				I.parentRule(class, parent)
			end

			return I.create(class, nil, parent)
		end, "new"),
		fromExisting = c(function(other)
			local node = typeof(other) == "Instance" and I.nodes[other]

			if node then
				local class = node.ClassName

				if class == "Player" then
					error("The current thread cannot create 'Player' (lacking capability WritePlayer)", 0)
				end

				if
					class ~= "Folder"
					and node.info.creatable ~= "new"
					and not alsoNew[class]
					and class ~= "VirtualInputManager"
				then
					error('Unable to create an Instance of type "' .. class .. '"', 0)
				end
			end

			return other:Clone()
		end, "fromExisting"),
	})

	base.Enum = D.Enum
	base.game = I.game
	base.Game = I.game
	base._VERSION = "Luau"
	base.shared = {}
	base._G = {}

	base.print = c(function(...)
		if config.live then
			local parts = {}

			for i = 1, select("#", ...) do
				parts[i] = tostring((select(i, ...)))
			end

			host.write("print: " .. table.concat(parts, " "))
			R.event("print", { text = table.concat(parts, " "):sub(1, 2000) })
			R.logged("MessageOutput", table.concat(parts, " "))
		else
			R.send("print", "", ...)
		end
	end, "print")

	base.warn = c(function(...)
		local parts = {}

		for i = 1, select("#", ...) do
			parts[i] = tostring((select(i, ...)))
		end

		R.send("warn", "", ...)
	end, "warn")

	base.loadstring = c(function()
		R.emit("loadstring called")
		error("loadstring() is not available", 0)
	end, "loadstring")

	function R.callerScript()
		for level = 2, 40 do
			local f = debug.info(level, "f")

			if not f then
				break
			end

			if debug.info(level, "s") ~= "[C]" then
				local caller = getfenv(f).script

				if caller then
					return R.aliases[caller] or caller
				end
			end
		end

		return nil
	end

	base.require = c(function(module)
		R.emit("require " .. show(module))

		if type(module) == "number" then
			error("require(assetId) cannot be called from a client.  assetId = " .. module, 0)
		end

		if type(module) == "string" then
			local node, rest = I.game, module:match("^@game/(.*)$")

			if not rest then
				local caller = R.callerScript()

				if caller and module:match("^@self/") then
					node, rest = caller, module:sub(7)
				elseif caller and (module:match("^%./") or module:match("^%.%./")) then
					node, rest = I.nodes[caller].Parent or I.game, module:gsub("^%./", "")
				elseif module:match("^@[^/]+") then
					error(
						'error requiring "' .. module .. '": ' .. module:match("^@[^/]+") .. " is not a valid alias",
						0
					)
				else
					error(
						'error requiring "' .. module .. '": require path must start with a valid prefix: ./, ../, or @',
						0
					)
				end
			end

			for part in rest:gmatch("[^/]+") do
				local found

				if part == ".." then
					found = I.nodes[node].Parent
				elseif node == I.game then
					found = I.service(part)
				else
					found = I.find(node, function(n)
						return n.Name == part
					end)
				end

				if not found then
					error('error requiring "' .. module .. '": could not resolve child component "' .. part .. '"', 0)
				end

				node = found
			end

			module = node
		end

		if typeof(module) ~= "Instance" or not module:IsA("ModuleScript") then
			error("Attempted to call require with invalid argument(s).", 0)
		end

		local node = I.nodes[module]

		if node.code then
			return R.load(module, node)
		end

		return anything("module:" .. tostring(module))
	end, "require")

	base.collectgarbage = c(function(option)
		if option ~= "count" then
			error("collectgarbage must be called with 'count'; use gcinfo() instead", 0)
		end

		return gcinfo()
	end, "collectgarbage")

	local zone = os.time(os.date("*t")) - os.time()

	base.tick = c(function()
		return R.epoch + zone + R.wall()
	end, "tick")

	base.time = c(function()
		return gameNow
	end, "time")

	for _, name in ipairs({ "elapsedTime", "ElapsedTime" }) do
		base[name] = c(function()
			return R.wall() + 30
		end, name)
	end

	for _, name in ipairs({ "version", "Version" }) do
		base[name] = c(function()
			return "0.750.0.7502041"
		end, name)
	end

	for _, name in ipairs({ "stats", "Stats" }) do
		base[name] = c(function()
			return R.I.service("Stats")
		end, name)
	end

	base.printidentity = c(function(prefix)
		R.send("print", "", (prefix ~= nil and tostring(prefix) or "Current identity is") .. " 2")
	end, "printidentity")

	local function legacyWait(seconds)
		if not coroutine.isyieldable() then
			error("thread is not yieldable", 0)
		end

		seconds = math.max(type(seconds) == "number" and seconds or 0, 1 / 30)
		R.emit("wait " .. string.format("%.3g", seconds))
		local co = coroutine.running()

		sleeping[#sleeping + 1] = {
			co = co,
			at = time + late() + seconds,
			beat = late() == 0 and beats + math.max(2, math.ceil(seconds * 60 - 1e-6)) or nil,
			since = time + late(),
			legacy = true,
			wait = true,
		}

		local waited = coroutine.yield()

		return waited, R.clock()
	end

	base.wait = c(legacyWait, "wait")
	base.Wait = c(legacyWait, "Wait")

	local function legacy(f)
		if type(f) == "function" then
			return coroutine.create(f)
		end

		local meta = type(f) == "table" and getmetatable(f)

		if type(meta) == "table" and type(meta.__call) == "function" then
			return coroutine.create(function(...)
				return f(...)
			end)
		end

		return coroutine.create(function()
			local message = "attempt to call a " .. typeof(f) .. " value"
			local signal = R.I.nodes[R.I.service("ScriptContext")].signals.Error

			if signal then
				R.I.fire(signal, message, "", nil)
			end

			R.logged("MessageError", message .. "\n    ")
		end)
	end

	local function legacySpawn(...)
		if select("#", ...) == 0 then
			error("Spawn function requires 1 argument", 0)
		end

		sleeping[#sleeping + 1] = {
			co = legacy((...)),
			at = time + late() + 1 / 30,
			key = time + late() + 1 / 29,
			since = time + late(),
			beat = late() == 0 and beats + 2 or nil,
			legacy = true,
		}
	end

	base.spawn = c(legacySpawn, "spawn")
	base.Spawn = c(legacySpawn, "Spawn")

	local function legacyDelay(...)
		if select("#", ...) < 2 then
			error("delay function requires 2 arguments", 0)
		end

		local seconds, f = ...
		seconds = tonumber(seconds) or 0

		sleeping[#sleeping + 1] = {
			co = legacy(f),
			at = time + late() + math.max(seconds, 1 / 30),
			since = time + late(),
			legacy = true,
		}
	end

	base.delay = c(legacyDelay, "delay")
	base.Delay = c(legacyDelay, "Delay")
	base.ypcall = base.pcall
	local userSettings

	base.UserSettings = c(function()
		if not userSettings then
			userSettings = I.create("ServiceProvider", "Instance")
			local game = I.create("UserGameSettings", "GameSettings")
			local node = I.nodes[userSettings]
			node.ClassName, node.lenient, node.services = "UserSettings", true, { UserGameSettings = game }
			node.Name = "GlobalBasicSettings"
			I.setParentRaw(game, userSettings)
			I.nodes[game].lenient = true
			I.nodes[game].ClassName = "UserGameSettings"

			I.set(game, {
				MasterVolume = 1,
				MouseSensitivity = 1,
				GamepadCameraSensitivity = 1,
				GraphicsQualityLevel = 0,
				Fullscreen = false,
				VignetteEnabled = true,
				SavedQualityLevel = D.enum("SavedQualitySetting", "Automatic"),
				RotationType = D.enum("RotationType", "MovementRelative"),
				ControlMode = D.enum("ControlMode", "Classic"),
				ComputerMovementMode = D.enum("ComputerMovementMode", "Default"),
				ComputerCameraMovementMode = D.enum("ComputerCameraMovementMode", "Default"),
				TouchMovementMode = D.enum("TouchMovementMode", "Default"),
				TouchCameraMovementMode = D.enum("TouchCameraMovementMode", "Default"),
			})

			I.set(userSettings, { GameSettings = game })
		end

		return userSettings
	end, "UserSettings")

	base.settings = c(function()
		error("The current thread cannot call 'settings' (lacking capability Plugin)", 0)
	end, "settings")

	base.PluginManager = c(function()
		error("The current thread cannot call 'PluginManager' (lacking capability Plugin)", 0)
	end, "PluginManager")

	local workspace = I.service("Workspace")

	local function stats(parent, names)
		for _, entry in ipairs(names) do
			local name, children = entry, nil

			if type(entry) == "table" then
				name, children = entry[1], entry[2]
			end

			local made = I.create("StatsItem", name, parent)

			if children then
				stats(made, children)
			end
		end
	end

	for _, name in ipairs(api.starting) do
		I.service(name)
	end
	do
		local held = {}

		for name, access in pairs(api.access) do
			if access.start then
				table.insert(held, name)
			end
		end

		table.sort(held)

		for _, name in ipairs(held) do
			I.service(name)
		end
	end
	do
		local made = { Stats = I.service("Stats") }

		for _, row in ipairs(api.stats) do
			local parent = made[row[1]]

			if parent then
				made[row[1] .. "/" .. row[3]] = I.create(row[2], row[3], parent)
			end
		end
	end
	do
		local gui = I.service("GuiService")

		if gui then
			I.create("ScreenshotHud", "ScreenshotHud", gui)
		end
	end

	base.workspace = workspace
	base.Workspace = workspace
	signatures(D, I, base)

	R.I = I
	R.D = D
	R.anything = anything

	local network = I.service("NetworkClient")

	if network then
		I.create("ClientReplicator", "ClientReplicator", network)
	end

	local players = I.service("Players")

	for _, name in ipairs({
		"ReplicatedStorage",
		"ReplicatedFirst",
		"RunService",
		"UserInputService",
		"ContextActionService",
		"CollectionService",
		"TweenService",
		"HttpService",
		"StarterGui",
		"GuiService",
		"Lighting",
		"SoundService",
		"Stats",
		"LogService",
		"ScriptContext",
		"ContentProvider",
		"TextChatService",
		"StarterPlayer",
		"StarterPack",
		"Teams",
		"Chat",
		"MarketplaceService",
	}) do
		I.service(name)
	end

	I.set(I.service("LocalizationService"), { RobloxLocaleId = "en-us", SystemLocaleId = "en-us" })
	local player = I.create("Player", config.player, players)
	I.localPlayer = player

	I.set(player, {
		UserId = 111111111,
		DisplayName = config.player,
		AccountAge = 400,
		Neutral = true,
		TeamColor = D.BrickColor.White(),
	})

	I.set(players, { LocalPlayer = player })

	table.insert(I.onCreate, function(made)
		if I.nodes[made].ClassName == "GeneratedFolder" then
			I.nodes[made].Name = "Folder"
		end
	end)

	for _, class in ipairs({ "StarterPlayerScripts", "StarterCharacterScripts" }) do
		I.create(class, class, I.service("StarterPlayer"))
	end

	local playerScripts = I.create("PlayerScripts", "PlayerScripts", player)
	I.create("PlayerGui", "PlayerGui", player)
	I.create("StarterGear", "StarterGear", player)
	I.create("Backpack", "Backpack", player)
	local character, humanoid = I.buildCharacter(player, config.rig or "R15")
	I.set(humanoid, { FloorMaterial = D.enum("Material", "Grass") })
	I.set(player, { Character = character })
	I.setParentRaw(character, workspace)
	I.set(I.service("UserInputService"), { MouseIconEnabled = true, KeyboardEnabled = true, MouseEnabled = true })
	local terrain = I.create("Terrain", "Terrain", workspace)
	I.set(terrain, { Anchored = true, Size = D.v3(2044, 252, 2044), CFrame = D.cframe(D.v3(0, 0, 0)) })

	I.set(terrain, {
		WaterColor = D.Color3.fromRGB(12, 84, 91),
		WaterReflectance = 1,
		WaterTransparency = D.f32(0.3),
		WaterWaveSize = D.f32(0.15),
		WaterWaveSpeed = 10,
		Decoration = false,
	})

	I.set(terrain, {
		GrassLength = D.f32(0.7),
		IsSmooth = true,
		ResizeableFaces = D.Faces.new(),
		MaxExtents = D.Region3int16.new(
			D.Vector3int16.new(-32000, -32000, -32000),
			D.Vector3int16.new(32000, 32000, 32000)
		),
	})

	I.set(I.service("Players"), { NumPlayers = 1, PreferredPlayers = 1 })
	I.set(I.service("TestService"), { Enabled = true })
	local camera = I.create("Camera", "Camera", workspace)
	I.set(workspace, { CurrentCamera = camera, Gravity = D.f32(196.2), Terrain = terrain })

	I.set(camera, {
		CFrame = D.cframe(D.v3(0, 8, 10)),
		FieldOfView = 70,
		ViewportSize = D.vec2(1920, 1080),
		CameraType = D.enum("CameraType", "Custom"),
		CameraSubject = humanoid,
	})

	I.nodes[I.game].Name = "Ugc"

	I.set(I.game, {
		ServerRegion = "",
		CreatorType = D.enum("CreatorType", "User"),
		PlaceVersion = 1,
		PlaceId = config.placeId,
		GameId = config.gameId,
		JobId = "3f1c8b2e-64d1-4a97-bc3e-7d21a9f05e48",
		CreatorId = 1,
	})

	function R.find(full)
		local node

		for i, part in ipairs(full:split(".")) do
			if i == 1 then
				node = I.service(part)
			else
				local found

				for _, child in ipairs(I.nodes[node].children) do
					if I.nodes[child].Name == part then
						found = child
					end
				end

				node = found
			end

			if not node then
				return nil
			end
		end

		return node
	end

	R.serverReplies = {}
	R.pendingInvokes = {}

	function R.serverFire(full, ...)
		local remote = R.find(full)

		if not remote then
			R.emit("scenario: no remote at " .. full)
			return
		end

		local signal = I.nodes[remote].signals.OnClientEvent
		local args = table.pack(...)
		local shown = {}

		for i = 1, args.n do
			shown[i] = R.value(args[i])
		end

		R.event("server", { api = "OnClientEvent", target = R.value(remote), args = shown }, true)

		if signal then
			I.fire(signal, table.unpack(args, 1, args.n))
		end
	end

	function R.serverInvoke(full, ...)
		local remote = R.find(full)

		if not remote then
			R.emit("scenario: no remote at " .. full)
			return
		end

		local callback = I.nodes[remote].props.OnClientInvoke

		if type(callback) ~= "function" then
			R.emit("scenario: no OnClientInvoke callback set on " .. full)
			return
		end

		local args = table.pack(...)
		local shown = {}

		for i = 1, args.n do
			shown[i] = R.value(args[i])
		end

		R.event("server", { api = "OnClientInvoke", target = R.value(remote), args = shown }, true)

		R.later(function()
			local results = table.pack(pcall(callback, table.unpack(args, 1, args.n)))

			if results[1] then
				local ret = {}

				for i = 2, results.n do
					ret[i - 1] = R.value(results[i])
				end

				R.event("server", {
					api = "OnClientInvoke reply",
					target = R.value(remote),
					ok = true,
					ret = ret,
				}, true)
			else
				R.event("server", {
					api = "OnClientInvoke reply",
					target = R.value(remote),
					ok = false,
					error = tostring(results[2]),
				}, true)
			end
		end)
	end

	function R.serverReply(full, reply)
		R.serverReplies[full] = reply
		local pending = R.pendingInvokes[full]
		R.pendingInvokes[full] = nil

		for _, entry in ipairs(pending or {}) do
			R.later(function()
				local results = table.pack(reply(table.unpack(entry.args, 1, entry.args.n)))
				R.resume(entry.co, table.unpack(results, 1, results.n))
			end)
		end
	end

	function R.add(class, full)
		local node = I.game
		local parts = full:split(".")

		for i, part in ipairs(parts) do
			if i == 1 then
				node = I.service(part)
			else
				local found

				if not node then
					return nil
				end

				for _, child in ipairs(I.nodes[node].children) do
					if I.nodes[child].Name == part then
						found = child
					end
				end

				if not found then
					found = I.create(i == #parts and class or "Folder", part, node)

					if I.nodes[found].info.isa.BasePart then
						I.set(found, { Anchored = true })
					end
				end

				node = found
			end
		end

		return node
	end

	R.base = base

	function R.module(class, full, path)
		local made = R.add(class, full)

		if made then
			I.nodes[made].code = path
		end

		return made
	end

	local loaded, loading = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })

	function R.load(module, node)
		local done = loaded[module]

		if not done then
			if loading[module] then
				error("Requested module was required recursively", 0)
			end

			local env = setmetatable(
				{ script = R.scriptFor and R.scriptFor[module] or module, _G = base._G, shared = base.shared },
				{ __index = base, __metatable = LOCKED }
			)

			local main, problem = host.load(host.read(node.code), "=" .. I.fullName(module), env)

			if not main then
				host.write("LOAD ERROR " .. tostring(problem))

				if eventMark then
					R.event("touch", {
						line = "MODULE ERROR " .. I.fullName(module) .. " did not compile: " .. tostring(problem):sub(
							1,
							1500
						),
						rep = 1,
					})
				end

				error("Requested module experienced an error while loading", 0)
			end

			loading[module] = true
			local result = R.loadHook and table.pack(xpcall(main, R.loadHook)) or table.pack(pcall(main))
			loading[module] = nil

			if not result[1] then
				host.write("+ MODULE ERROR " .. tostring(result[2]))

				if eventMark then
					R.event("touch", {
						line = "MODULE ERROR " .. I.fullName(module) .. ": " .. tostring(result[2]):sub(1, 1500),
						rep = 1,
					})
				end

				done = { failed = true }
			elseif result.n ~= 2 then
				done = { failed = true, message = "Module code did not return exactly one value" }
			else
				done = { value = result[2] }
			end

			loaded[module] = done
		end

		if done.failed then
			error(done.message or "Requested module experienced an error while loading", 0)
		end

		return done.value
	end

	local function chatDefaults()
		local chat = I.service("TextChatService")

		local function ensure(class, name, parent)
			for _, other in ipairs(I.nodes[parent].children) do
				if I.nodes[other].Name == name then
					return other
				end
			end

			return I.create(class, name, parent)
		end

		for _, class in ipairs({
			"ChatWindowConfiguration",
			"ChatInputBarConfiguration",
			"BubbleChatConfiguration",
			"ChannelTabsConfiguration",
		}) do
			ensure(class, class, chat)
		end

		local channels = ensure("Folder", "TextChannels", chat)
		local general = ensure("TextChannel", "RBXGeneral", channels)
		ensure("TextChannel", "RBXSystem", channels)

		I.set(ensure("ChatInputBarConfiguration", "ChatInputBarConfiguration", chat), {
			TargetTextChannel = general,
			Enabled = true,
			IsFocused = false,
			AutocompleteEnabled = true,
			KeyboardKeyCode = D.enum("KeyCode", "Slash"),
		})

		I.set(ensure("ChatWindowConfiguration", "ChatWindowConfiguration", chat), { Enabled = true })
		I.set(ensure("BubbleChatConfiguration", "BubbleChatConfiguration", chat), { Enabled = true })
		I.set(ensure("ChannelTabsConfiguration", "ChannelTabsConfiguration", chat), { Enabled = false })
	end

	local function playerDefaults()
		local function find(parent, name)
			for _, other in ipairs(I.nodes[parent].children) do
				if I.nodes[other].Name == name then
					return other
				end
			end

			return nil
		end

		for _, name in ipairs({ "PlayerScriptsLoader", "RbxCharacterSounds" }) do
			if not find(playerScripts, name) then
				I.create("LocalScript", name, playerScripts)
			end
		end

		if find(playerScripts, "PlayerModule") then
			return
		end

		local function module(name, parent, value)
			local made = I.create("ModuleScript", name, parent)
			I.nodes[made].code = true
			loaded[made] = { value = value }

			return made
		end

		local controller = {}

		function controller.GetMoveVector()
			return I.moveVector()
		end

		function controller.IsMoveVectorCameraRelative()
			return true
		end

		function controller.GetIsJumping()
			return false
		end

		local controls = { controlsEnabled = true, activeController = controller }

		function controls.GetMoveVector()
			return I.moveVector()
		end

		function controls.GetActiveController()
			return controller
		end

		function controls.Enable(self, enable)
			local on = enable == nil or enable == true
			self.controlsEnabled = on

			if not on then
				local character = I.raw(I.localPlayer, "Character")
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")

				if humanoid and not I.controlsOff then
					humanoid:Move(D.v3(0, 0, 0))
				end
			end

			I.controlsOff = not on
		end

		function controls.Disable(self)
			controls.Enable(self, false)
		end

		local cameras = { activeCameraController = {}, activeOcclusionModule = {} }
		local player = {}
		player.__index = player

		function player.GetCameras()
			return cameras
		end

		function player.GetControls()
			return controls
		end

		function player.GetClickToMoveController()
			return {}
		end

		local main =
			module("PlayerModule", playerScripts, setmetatable({ cameras = cameras, controls = controls }, player))

		module("CameraModule", main, cameras)
		module("ControlModule", main, controls)
	end

	function R.scriptEnv(class, location)
		return setmetatable(
			{ script = R.add(class or "LocalScript", location), _G = base._G, shared = base.shared },
			{ __index = base, __metatable = LOCKED }
		)
	end

	local executorScripts = setmetatable({}, { __mode = "k" })

	local records = 0

	local function record(kind, fields, line)
		if not eventMark then
			R.emit(line)
			return
		end

		records += 1

		if records <= 5000 then
			R.event(kind, fields, true)
		end
	end

	local function perform(method, url, headers, body)
		local listed, plain = {}, {}

		for key, value in pairs(headers) do
			listed[tostring(key)] = tostring(value)
			table.insert(plain, tostring(key) .. ": " .. tostring(value))
		end

		table.sort(plain)

		local request = json({ m = method, u = url, h = next(listed) and listed or nil, b = hexOf(body) })
		local status, reply, source, received = host.netrequest(config.control .. " " .. request)

		record(
			"http",
			{
				api = method,
				target = url,
				status = status,
				source = source,
				size = #reply,
				body = reply:sub(1, 4096),
				headers = table.concat(plain, ", "):sub(1, 4096),
				request = body:sub(1, 4096),
			},
			string.format(
				"executor request %s %s -> %d (%s) headers {%s}%s",
				method,
				url,
				status,
				source,
				table.concat(plain, ", "),
				body ~= "" and " body " .. body:sub(1, 4096) or ""
			)
		)

		local answered = {}

		for key, value in string.gmatch(received or "", "([^:\n]+): ([^\n]*)") do
			answered[key] = value
		end

		return status, reply, source, answered
	end

	local JOB = "3f1c8b2e-64d1-4a97-bc3e-7d21a9f05e48"
	local SESSION = '{"GameId":"' .. JOB .. '"}'

	local function withHeaders(kind, headers)
		for _, group in { "all", kind } do
			for key, value in (config.headers or {})[group] or {} do
				headers[key] = value
			end
		end

		return headers
	end

	local function executorHttpGet(_, url)
		if type(url) ~= "string" then
			error("missing argument #2 to 'HttpGet' (string expected)", 2)
		end
		local _, body = perform("GET", tostring(url), withHeaders("HttpGet", {
			["User-Agent"] = "Roblox/WinInet",
			["Accept"] = "*/*",
			["Roblox-Game-Id"] = JOB,
			["Roblox-Session-Id"] = SESSION,
		}), "")
		return body
	end

	local shared_fs, hooked

	local function clean(path)
		return tostring(path):gsub("\\", "/"):gsub("/+$", ""):lower()
	end

	local function filesystem()
		if shared_fs then
			return shared_fs
		end

		shared_fs = { files = {}, folders = {}, hidden = I.create("Folder", "HiddenUI", nil) }

		for path, from in pairs(config.files or {}) do
			local name = clean(path)
			shared_fs.files[name] = host.read(from)

			local folder = name:match("^(.*)/[^/]*$")

			while folder and folder ~= "" do
				shared_fs.folders[folder] = true
				folder = folder:match("^(.*)/[^/]*$")
			end
		end

		return shared_fs
	end

	function R.executorEnv(class, location)
		R.elevated = true

		R.executorThread = true

		local renv = {}

		for _, name in string.split(
			"DockWidgetPluginGuiInfo warn tostring gcinfo InstanceHandle os tick task getfenv debug NumberSequence assert rawlen tonumber Color3 Enum Delay OverlapParams Path2DControlPoint SecurityCapabilities CFrame AdReward Workspace ypcall vector RotationCurveKey loadstring version coroutine Stats NumberRange buffer PhysicalProperties stats PluginManager UserSettings settings Ray NumberSequenceKeypoint Version Vector2 printidentity Game Content spawn FloatCurveKey string xpcall WebViewParams delay Wait print wait ElapsedTime elapsedTime RaycastParams unpack TweenInfo time require Vector3 UDim2 Vector3int16 setmetatable next ValueCurveKey User Font ipairs CatalogSearchParams DateTime rawequal Region3int16 collectgarbage game getmetatable Spawn PluginDrag Region3 utf8 Random CellId rawset PathWaypoint _VERSION UDim workspace table math bit32 pcall pairs ColorSequenceKeypoint type typeof SharedTable select Vector2int16 ColorSequence rawget newproxy Rect BrickColor setfenv Instance Axes error Faces",
			" "
		) do
			renv[name] = base[name]
		end

		local genv = setmetatable({ _G = {}, shared = {}, script = {} }, table.freeze({ __index = renv }))
		local env = setmetatable({}, table.freeze({ __index = genv }))
		local script = I.create(class or "LocalScript", "LocalScript", nil)
		R.aliases[genv.script] = script

		local extended = table.clone(base.debug)

		local function reject(message)
			error("\1" .. message, 0)
		end

		local function checked(name, expected, accepts)
			return D.c(function(...)
				local value = ...

				if select("#", ...) == 0 then
					reject("missing argument #1 to '" .. name .. "' (" .. expected .. " expected)")
				end

				if not accepts[type(value)] then
					reject("invalid argument #1 to '" .. name .. "' (" .. expected .. " expected, got " .. typeof(value) .. ")")
				end
			end, name)
		end

		local level = { number = true }
		local routine = { ["function"] = true }
		local target = { ["function"] = true, number = true }

		for _, name in ipairs({ "getstack", "isvalidlevel", "setstack", "validlevel" }) do
			extended[name] = checked(name, "number", level)
		end

		for _, name in ipairs({ "setinfo", "setname" }) do
			extended[name] = checked(name, "function", routine)
		end

		for _, name in ipairs({ "getproto", "getprotos", "getupvalue", "getupvalues", "setupvalue" }) do
			extended[name] = checked(name, "function or level", target)
		end

		for name, expected in pairs({ getconstant = "function/number/ProtoProxy", getconstants = "function or number" }) do
			extended[name] = D.c(function(value)
				if not target[type(value)] then
					reject("invalid argument #1 to '" .. name .. "' (" .. expected .. " expected)")
				end
			end, name)
		end

		extended.getcallstack = D.c(function(...)
			local value = ...

			if select("#", ...) > 0 and type(value) ~= "number" then
				reject("invalid argument #1 to 'getcallstack' (number expected, got " .. typeof(value) .. ")")
			end

			return {}
		end, "getcallstack")

		extended.getregistry = D.c(function()
			return {}
		end, "getregistry")

		extended.getsafeenv = D.c(function(...)
			local value = ...

			if select("#", ...) > 0 and type(value) ~= "function" and type(value) ~= "table" then
				reject("failed to get environment")
			end

			return true
		end, "getsafeenv")

		for _, name in ipairs({ "isuntouched", "setsafeenv", "setuntouched" }) do
			extended[name] = D.c(function(value)
				if type(value) ~= "function" and type(value) ~= "table" and type(value) ~= "boolean" then
					reject("failed to get environment")
				end

				return false
			end, name)
		end

		extended.getmetatable = D.c(function(...)
			if select("#", ...) == 0 then
				reject("missing argument #1")
			end
		end, "getmetatable")

		extended.setmetatable = D.c(function(...)
			local count = select("#", ...)

			if count < 2 then
				reject("missing argument #" .. (count + 1))
			end
		end, "setmetatable")

		extended.setconstant = D.c(function(...)
			if select("#", ...) < 3 then
				reject("missing argument #3")
			end
		end, "setconstant")

		extended.getinfo = D.c(function(...)
			local target = ...

			if select("#", ...) == 0 then
				reject("missing argument #1 to 'getinfo' (function or level expected)")
			end

			if type(target) ~= "number" and type(target) ~= "function" then
				reject("invalid argument #1 to 'getinfo' (function or level expected, got " .. typeof(target) .. ")")
			end

			if type(target) == "number" then
				target = debug.info(target + 3, "f")
			end

			local source, line, name, count, vararg = debug.info(target, "slna")
			local native = source == "[C]"

			return {
				source = native and "=[C]" or source,
				short_src = native and "[C]" or string.format('[string "%s"]', source),
				what = native and "C" or "Lua",
				currentline = line,
				name = name,
				numparams = count,
				is_vararg = vararg and 1 or 0,
				nups = 0,
				func = target,
			}
		end, "getinfo")

		rawset(genv, "debug", ordered(extended, "getconstant isuntouched profileend getupvalues profilebegin dumpcodesize dumprefs setupvalue getregistry getcallstack getstack setstack setsafeenv setconstant getmetatable setinfo loadmodule tracerefs traceback getproto resetmemorycategory dumpheap setname setmemorycategory getinfo isvalidlevel info getconstants validlevel setuntouched getprotos setmetatable getmemorycategory getupvalue getsafeenv"))

		local fs = filesystem()
		local files, folders, hidden = fs.files, fs.folders, fs.hidden
		I.hiddenGui = hidden

		if I.service("CoreGui") then
			local core = I.service("CoreGui")
			local prompt = I.create("ScreenGui", "RobloxPromptGui", core)
			I.create("Frame", "promptOverlay", prompt)
			I.create("ScreenGui", "RobloxGui", core)
		end

		local function logged(name, fn)
			rawset(
				genv,
				name,
				D.c(function(...)
					if name ~= "writefile" then
						R.emit("executor " .. name .. " " .. tostring((...)))
					end

					return fn(...)
				end, name)
			)
		end

		logged("getgenv", function()
			return genv
		end)

		logged("identifyexecutor", function()
			return config.executor_name or "emulator", config.executor_name == "Potassium" and "v2.7.2" or "1"
		end)

		logged("getexecutorname", function()
			return config.executor_name or "emulator", config.executor_name == "Potassium" and "v2.7.2" or "1"
		end)

		logged("iscclosure", function(f)
			return debug.info(f, "s") == "[C]"
		end)

		logged("islclosure", function(f)
			return debug.info(f, "s") ~= "[C]"
		end)

		logged("isreadonly", function(t)
			return table.isfrozen(t)
		end)

		logged("gethwid", function()
			return config.hwid or "emulator"
		end)

		logged("gethui", function()
			return hidden
		end)

		logged("writefile", function(path, data)
			local name, content = clean(path), tostring(data)
			files[name] = content

			record(
				"file",
				{ api = "writefile", target = name, size = #content, body = content:sub(1, 4096) },
				"executor writefile " .. tostring(path)
			)

			if config.persist then
				host.write("@@F " .. config.control .. " " .. hexOf(name) .. " " .. hexOf(content))
			end
		end)

		logged("readfile", function(path)
			local data = files[clean(path)]

			if data == nil then
				error("file does not exist", 2)
			end

			return data
		end)

		logged("isfile", function(path)
			return files[clean(path)] ~= nil
		end)

		logged("makefolder", function(path)
			folders[clean(path)] = true
		end)

		logged("isfolder", function(path)
			return folders[clean(path)] == true
		end)

		logged("getcustomasset", function(path)
			path = clean(path)

			if files[path] == nil then
				error("file does not exist", 2)
			end

			R.customContent[path] = true
			return "rbxasset://" .. path
		end)

		local function extra(name, fn)
			rawset(genv, name, D.c(fn, name))
		end

		extra("cloneref", function(value)
			return value
		end)
		extra("newcclosure", function(f)
			return D.cclosure(f)
		end)
		extra("clonefunction", function(f)
			return debug.info(f, "s") == "[C]" and f or function(...)
				return f(...)
			end
		end)
		extra("hookfunction", function(f)
			return f
		end)
		extra("restorefunction", function() end)
		extra("checkcaller", function()
			return true
		end)
		extra("isrbxactive", function()
			return true
		end)
		extra("getnamecallmethod", function()
			return nil
		end)
		extra("setreadonly", function() end)
		extra("setclipboard", function() end)
		extra("queue_on_teleport", function() end)
		extra("messagebox", function()
			return 1
		end)
		extra("getrawmetatable", function(value)
			return getmetatable(value)
		end)
		extra("getscriptbytecode", function()
			return ""
		end)
		extra("lz4compress", function(data)
			return data
		end)
		extra("listfiles", function()
			return {}
		end)
		extra("delfile", function(path)
			files[clean(path)] = nil
		end)
		extra("appendfile", function(path, data)
			path = clean(path)
			files[path] = (files[path] or "") .. tostring(data)
		end)
		extra("loadfile", function(path)
			return rawget(genv, "loadstring")(files[clean(path)] or "")
		end)
		extra("dofile", function(path)
			return rawget(genv, "loadstring")(files[clean(path)] or "")()
		end)

		rawset(
			genv,
			"loadstring",
			D.c(function(source, chunkName)
				if type(source) ~= "string" then
					error("invalid argument #1 to 'loadstring' (string expected, got " .. typeof(source) .. ")", 2)
				end

				local name = type(chunkName) == "string" and chunkName or ""

				record(
					"chunk",
					{ api = "loadstring", target = name, size = #source, body = source:sub(1, 500) },
					"executor loadstring " .. name .. " " .. #source .. " bytes"
				)

				local chunk, problem = host.load(host.compile(source, 1), string.find(name, "^[=@]") and name or "=" .. name, env)

				if not chunk then
					return nil, problem
				end

				return chunk
			end, "loadstring")
		)

		local request = D.c(function(options)
			local headers = {}

			if config.executor_name == "Potassium" then
				headers = {
					["User-Agent"] = "Potassium/v2.7.2",
					["Accept"] = "*/*",
					["Potassium-Fingerprint"] = string.rep("9c41e7b2", 16),
					["Potassium-User-Identifier"] = string.rep("5ad3f086", 16),
					["Roblox-Game-Id"] = JOB,
					["Roblox-Session-Id"] = SESSION,
				}
			end

			headers = withHeaders("request", headers)

			for key, value in type(options.Headers) == "table" and options.Headers or {} do
				headers[key] = value
			end

			options = table.clone(options)
			options.Headers = headers

			local status, body, source, answered = perform(
				tostring(options.Method or "GET"),
				tostring(options.Url or ""),
				type(options.Headers) == "table" and options.Headers or {},
				tostring(options.Body or "")
			)

			local ok = status >= 200 and status < 300

			return {
				Success = ok,
				StatusCode = status,
				StatusMessage = ok and "OK" or (source == "offline" and "offline" or "Error"),
				Body = body,
				Headers = answered,
			}
		end, "request")

		rawset(genv, "request", request)
		rawset(genv, "http_request", D.c(function(...)
			return request(...)
		end, "http_request"))

		local function bridge(method, target, payload, headers)
			local request = json({ m = method, u = target, h = headers, b = hexOf(payload) })

			return host.netrequest(config.control .. " " .. request)
		end

		local function connectSocket(url)
			local status, id = bridge("WSOPEN", tostring(url), "", config.executor_name == "Potassium" and { ["User-Agent"] = "Potassium/v2.7.2" } or nil)
			record("websocket", { api = "connect", target = tostring(url), status = status }, "executor websocket connect " .. tostring(url) .. " -> " .. status)

			if status ~= 200 then
				error("WebSocket connection failed", 0)
			end

			local message, closed = I.create("BindableEvent"), I.create("BindableEvent")
			local open = true

			local function shut()
				if open then
					open = false
					bridge("WSCLOSE", id, "")
					closed:Fire()
				end
			end

			local members = {
				OnMessage = message.Event,
				OnClose = closed.Event,
				Send = D.c(function(_, data)
					data = tostring(data)
					record("websocket", { api = "send", target = tostring(url), body = data:sub(1, 4096) }, "executor websocket send " .. data:sub(1, 200))
					bridge("WSSEND", id, data)
				end, "Send"),
				Close = D.c(shut, "Close"),
			}

			local meta = { __type = "WebSocket", __metatable = "The metatable is locked" }
			local object = host.userdata(meta)
			local shown = string.format("WebSocket: 0x%016x", tonumber(id) + 0x1d0c3a5f10)
			meta.__index = members
			meta.__tostring = function()
				return shown
			end

			task.spawn(function()
				while open do
					local state, data = bridge("WSPOLL", id, "")

					if state == 200 then
						record("websocket", { api = "message", target = tostring(url), body = data:sub(1, 4096) }, "executor websocket message " .. data:sub(1, 200))
						message:Fire(data)
					elseif state == 204 then
						task.wait()
					else
						shut()
					end
				end
			end)

			return object
		end

		for _, name in { "getthreadidentity", "getidentity", "getthreadcontext", "get_thread_identity", "getthreadcaps" } do
			rawset(genv, name, D.c(function()
				return 8
			end, name))
		end

		local libraries = {
			oth = { false, "hook get_original_thread unhook is_hook_thread get_root_callback" },
			DrawingImmediate = { false, "Circle Triangle Quad Rectangle GetPaint Line OutlinedText Text FilledTriangle FilledRectangle FilledQuad FilledCircle" },
			raknet = { true, "remove_receive_hook add_receive_hook send add_send_hook remove_send_hook" },
			Signal = { false, "new" },
			PsmSignal = { false, "new" },
			http = { true, "request" },
			websocket = { false, "Connect connect new New" },
			WebSocket = { false, "Connect connect new New" },
			Regex = { false, "Escape new" },
			crypt = { true, "encrypt lz4compress base64= hmac random lz4decompress base64decode hash base64encode generatebytes decrypt base64_decode base64_encode generatekey" },
			base64 = { true, "encode decode" },
			cache = { true, "replace iscached invalidate" },
			Drawing = { true, "clear Fonts= new" },
			psm = { false, "get_comm_channel getallthreads getdeletedactors getfastflag isparallel run_on_thread getfflag getactorthreads getfflagtype get_actors get_deleted_actors get_actor_threads is_parallel getactors run_on_actor getfastflagtype create_comm_channel setfastflag setfflag" },
		}

		for name, spec in libraries do
			local members = {}

			for key in string.gmatch(spec[2], "%S+") do
				if string.sub(key, -1) == "=" then
					members[string.sub(key, 1, -2)] = {}
				else
					members[key] = D.c(function() end, key)
				end
			end

			if name == "http" then
				members.request = request
			end

			if name == "websocket" or name == "WebSocket" then
				for key in members do
					members[key] = D.c(connectSocket, key)
				end
			end

			rawset(genv, name, if spec[1] then table.freeze(members) else members)
		end

		for _, name in string.split(
			"firesignal makefolder rconsolehide getbspval getsenv setrawmetatable cansignalreplicate isscriptable getfenv hookmetamethod consolecreate isnewcclosure getexecutorname gethwid getrawmetatable isgameactive get_comm_channel gethiddenprop getsignalarguments getcallingscript setthreadcontext getallthreads getrenv get_hwid base64encode consolewarn toclipboard newcclosure consoleprint gethiddenproperties request getactorthreads getthreadcontext isfunctionhooked consoleinput consoledestroy rconsoleclear cloneref setproximitypromptduration setscriptable rconsoleerr loadstring getproximitypromptduration rconsoleerror mousemoverel getprotos rconsoleinfo setfastflag rconsoleprint replicatesignal rconsolename getrendersteppedlist isfile getproto rconsolesettitle print get_thread_identity isrbxactive getdeletedactors cleardrawcache getstack getrunningscripts rconsoleshow isuntouched getupvalue is_readonly dumpbytecode decompile consolesettitle setidentity get_actor_threads httpget run_on_thread mouse1click isparallel setupvalue isfolder getregistry is_parallel gethiddenproperty identifyexecutor setrbxclipboard getactors getscripts get_actors getidentity getnilinstances dumpstring run_on_actor gettenv keypress getproperties create_comm_channel getupvalues get_hidden_gui set_readonly http_request makewriteable getfastflagtype hookfunction set_thread_identity isreadonly isexecutorclosure mouse2click getinfo sethiddenproperty writefile base64_encode loadfile getfflag getconstant setfflag filtergc restorefunction getcallbackmember createrenderobject setclipboard isrenderobj getscriptclosure base64decode getobjects set_namecall_method checkcaller getthreadcaps rconsoledestroy warn setthreadcaps setreadonly lz4decompress getscriptfromthread setsimulationradius get_deleted_actors base64_decode setrenderproperty info consoleerror setconstant get_user_identifier saveinstance getinstances getconstants firetouchinterest iscclosure getsignalwhitelist isnetworkowner compareinstances getsignalargumentsinfo setsafeenv setfpscap getrenderproperty readfile getsynasset gethui setnamecallmethod HttpGet createrenderobj clearqueueonteleport clearteleportqueue getscriptthread clear_teleport_queue queueonteleport queue_on_teleport getcustomasset newlclosure getnamecallmethod setuntouched getsafeenv isourthread messagebox getthreadidentity delfolder getgenv keyrelease isourclosure checkclosure makewritable getscripthash getfastflag getfunctionhash getcallstack mousescroll require restorefunc getfpscap hookfunc getpcd replaceclosure fireproximityprompt getfflagtype clonefunction getscriptfunction islclosure rconsolewarn mousemoveabs mouse2press mouse2release mouse1release mouse1press keyclick keytap lz4compress isvalidlevel appendfile getscriptbytecode consoleclear getloadedmodules sethiddenprop getgc delfile getsimulationradius setthreadidentity clonereference setstackhidden getpcdprop validlevel get_namecall_method listfiles setstack fireclickdetector getcallbackvalue rconsoleinput rconsolecreate getreg makereadonly getconnections messageboxasync dofile iswindowactive setname setinfo getconnection",
			" "
		) do
			if rawget(genv, name) == nil then
				rawset(genv, name, renv[name] or D.c(function() end, name))
			end
		end

		for _, name in { "AdReward", "CellId", "PluginDrag", "WebViewParams" } do
			renv[name] = renv[name] or table.freeze({ new = D.c(function() end, "new") })
		end

		local outer = table.clone(renv)

		rawset(genv, "getrenv", D.c(function()
			return outer
		end, "getrenv"))
		rawset(genv, "getrawmetatable", D.c(function(value)
			return getmetatable(value)
		end, "get\u{200B}rawmetatable"))

		executorScripts[script] = true

		I.executorIndex = function()
			local caller = R.scriptOf(coroutine.running())

			if caller and executorScripts[caller] then
				hooked = hooked or D.c(executorHttpGet, "HttpGet")
				return hooked
			end
		end

		return env
	end

	function R.env(scriptName, location)
		local script = location and R.add("LocalScript", location) or I.create("LocalScript", scriptName, playerScripts)
		D.tracer = tracer

		if R.hook then
			R.hook(base)
		end

		if not R.headless then
			chatDefaults()
			playerDefaults()
		end

		if config.executor then
			return R.executorEnv()
		end

		local env = setmetatable(
			{ script = script, _G = base._G, shared = base.shared },
			{ __index = base, __metatable = LOCKED }
		)

		return env
	end

	local function runDeferred(item)
		states[item.co] = nil

		if coroutine.status(item.co) == "suspended" and not (item.entry and item.entry.dead) then
			depth = item.depth or 1
			R.run(item.co, table.unpack(item.args, 1, item.args.n))
			depth = 0
		elseif errored[item.co] or host.died(item.co) then
			R.nonSuspended(item.co)
		end
	end

	local function flush()
		local ran = 0

		while deferred[1] and ran < 10000 do
			ran += 1
			runDeferred(table.remove(deferred, 1))
		end
	end

	local function deliverLogs()
		local logs = R.logQueue

		if #logs == 0 then
			return
		end

		R.logQueue = {}
		R.delivering, engineEvent = true, true

		for _, line in ipairs(logs) do
			R.I.fire(line[1], line[2], line[3], line[4])
		end

		R.delivering, engineEvent = false, false
		flush()
	end

	local function pass()
		for _ = 1, #deferred do
			local item = table.remove(deferred, 1)

			if not item then
				break
			end

			runDeferred(item)
		end
	end

	local function wake(upTo, old)
		local due, waiting = {}, {}

		for i, item in ipairs(sleeping) do
			local ready = item.beat and beats >= item.beat or not item.beat and item.at <= upTo

			if ready and (item.legacy or false) == old then
				item.order = i
				due[#due + 1] = item
			else
				waiting[#waiting + 1] = item
			end
		end

		sleeping = waiting

		table.sort(due, function(a, b)
			local first, second = a.key or a.at, b.key or b.at

			if first ~= second then
				return first < second
			end

			return a.order < b.order
		end)

		for _, item in ipairs(due) do
			states[item.co] = nil

			if coroutine.status(item.co) == "suspended" then
				if item.args then
					R.run(item.co, table.unpack(item.args, 1, item.args.n))
				elseif item.legacy and not item.wait then
					R.run(item.co, upTo - item.since, R.clock())
				else
					R.run(item.co, upTo - item.since)
				end
			elseif (errored[item.co] or host.died(item.co)) and (item.args or item.legacy) then
				R.nonSuspended(item.co)
			end
		end

		return #due > 0
	end

	R.flush = flush

	function R.finish(grace)
		R.stopAt = time + grace
	end

	function R.frames(seconds)
		local step = 1 / 60
		local target = time + seconds
		local runService = I.service("RunService")
		local mark = math.clamp(seconds / 100, 0.5, 10)
		local nextMark = time + mark

		while time < target and not (R.stopAt and time >= R.stopAt) do
			if time >= nextMark then
				nextMark += mark
				R.event("time", {}, true)
			end

			local now = os.clock()
			local spent = frameStart and now - frameStart or 0
			local delta = spent > 0.1 and spent or step
			local sim = math.min(delta, 1 / 15)
			frameStart = now

			if delta > step then
				absorbed += delta
			end

			time += delta

			if wake(time, true) then
				flush()
			end

			lag += delta - sim
			gameNow = R.clock() - lag

			local function signalled(name, ...)
				local signal = I.nodes[runService].signals[name]

				if signal then
					engineEvent = true
					I.fire(signal, ...)
					engineEvent = false
				end
			end

			flush()
			signalled("PreAnimation", sim)
			flush()

			for _, simulate in ipairs(R.physics) do
				simulate(sim)
			end

			flush()
			signalled("Stepped", R.clock() - lag, sim)
			signalled("PreSimulation", sim)

			for _, after in ipairs(R.afterPreSimulation) do
				after(sim)
			end

			flush()
			R.gameTime = gameNow

			if R.simulate then
				R.simulate(sim)
			end

			if R.touch() then
				flush()
			end

			signalled("PostSimulation", sim)
			flush()

			for _, after in ipairs(R.afterSimulation) do
				after(sim)
			end

			flush()
			wake(time, false)

			if R.layout() then
				flush()
			end

			pass()
			signalled("Heartbeat", delta)
			beats += 1
			flush()
			deliverLogs()
			local tracing = D.tracer
			D.tracer = nil
			R.followCamera()
			D.tracer = tracing
			local bound = {}

			for _, item in pairs(renderBound) do
				bound[#bound + 1] = item
			end

			table.sort(bound, function(a, b)
				if a.priority ~= b.priority then
					return a.priority < b.priority
				end

				return a.order < b.order
			end)

			R.lead = step

			for _, item in ipairs(bound) do
				R.run(coroutine.create(item.fn), step)
			end

			signalled("RenderStepped", step)
			signalled("PreRender", step)
			flush()
			R.lead = nil

			if R.layout() then
				flush()
				R.layout()
			end

			local tweens = {}

			for tween, advance in pairs(R.stepping) do
				tweens[#tweens + 1] = { tween, advance }
			end

			for _, item in ipairs(tweens) do
				item[2](item[1], step)
			end

			flush()
		end
	end

	function R.report()
		for _, item in ipairs(order) do
			if counts[item.line] > 1 then
				R.event(
					"count",
					{ line = item.line, n = counts[item.line], first = item.t, last = lastAt[item.line] },
					true
				)
			end
		end

		R.event("report", { sent = #sent, distinct = #order }, true)
		host.write("=== SENT (" .. #sent .. ")")

		for i = 1, math.min(#sent, 300) do
			host.write(sent[i])
		end

		host.write("=== TOUCHED (" .. #order .. " distinct)")

		for i = 1, math.min(#order, 1500) do
			local item = order[i]

			host.write(
				string.format(
					"%8.2f %s%s",
					item.t,
					item.line,
					counts[item.line] > 1 and "  x" .. counts[item.line] or ""
				)
			)
		end
	end

	return R
end