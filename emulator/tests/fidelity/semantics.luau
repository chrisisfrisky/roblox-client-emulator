local out = {}

local function put(...)
	local t = {}

	for i = 1, select("#", ...) do
		t[#t + 1] = tostring((select(i, ...)))
	end

	out[#out + 1] = table.concat(t, ",")
end

local function multi()
	return 1, 2, 3
end

local function va(...)
	local a, b = ...
	return select("#", ...), a, b, { ... }, ...
end

local t = { multi() }
put(#t, unpack(t))
local u = { 9, multi() }
put(#u, unpack(u))
put(va(4, nil, 6))
put(#{ va(multi()) }, va(multi()))
local fs = {}

for i = 1, 3 do
	fs[i] = function()
		return i
	end
end

put(fs[1](), fs[2](), fs[3]())
local gs = {}
local k = 0

while k < 3 do
	k += 1
	local v = k * 10

	gs[k] = function()
		v += 1
		return v
	end
end

put(gs[1](), gs[2](), gs[3](), gs[1]())

local function make()
	local c = 0

	return function()
		c += 1
		return c
	end, function()
		return c
	end
end

local inc, get = make()
inc()
inc()
put(get())

local function fact(n)
	if n <= 1 then
		return 1
	end

	return n * fact(n - 1)
end

put(fact(6))
local self

self = function(n)
	if n == 0 then
		return "z"
	end

	return self(n - 1)
end

put(self(3))

for i = 10, 1, -3 do
	put(i)
end

for i = 0, 1, 0.5 do
	put(i)
end

for _, v in ipairs({ 5, 6, 7 }) do
	put(v)
end

for k2, v in { a = 1 } do
	put(k2, v)
end

local x = nil
put(x == nil, x ~= nil, 1 < 2, 2 <= 2, 3 > 4, not (1 < 2))
local n = 17
put(n // 5, n % 5, -n % 5, 2 ^ 10, 100 - n, 7 / 2, 1 .. 2 .. 3, #"abc", -n)
put(n == 17 and "yes" or "no", false or nil, nil and 1)
local obj = { val = 3 }

function obj:get(a)
	return self.val + a
end

put(obj:get(4))
put(("abc"):upper(), bit32.band(0xff00ff, 0xffff), bit32.bxor(4294967295, 1))
local tt = { [1] = "a", b = "c", d = 2 }
put(tt[1], tt.b, tt.d)
local big = {}

for i = 1, 40 do
	big[i] = i
end

put(select("#", unpack(big)))
local z = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 }
put(#z, z[20])

put(pcall(function()
	return multi()
end))

put(table.concat({ select(2, multi()) }, "-"))

local co = coroutine.wrap(function(a)
	local b = coroutine.yield(a + 1)
	put("got", b)

	return 5
end)

put(co(1))
put(co("q"))
print(table.concat(out, "\n"))