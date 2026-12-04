local bit32 = bit32
local band, rshift = bit32.band, bit32.rshift

local LVM = {}

local show

function LVM.show(v)
	local ok, s = pcall(show, v)
	return ok and s or ("<show err " .. tostring(s) .. ">")
end

function show(v)
	local t = typeof(v)

	if t == "buffer" then
		local n = buffer.len(v)
		local hex = {}

		for i = 0, math.min(n, 24) - 1 do
			hex[#hex + 1] = string.format("%02x", buffer.readu8(v, i))
		end

		return "buf" .. n .. ":" .. table.concat(hex)
	elseif t == "string" then
		return string.format("%q", #v > 80 and (v:sub(1, 80) .. "...") or v)
	elseif t == "function" then
		local s, l = debug.info(v, "sl")
		return "fn<" .. tostring(debug.info(v, "n")) .. " " .. tostring(s) .. ":" .. tostring(l) .. ">"
	elseif t == "Instance" then
		return t .. "<" .. v.ClassName .. " " .. v:GetFullName() .. ">"
	end

	return tostring(v)
end

LVM.stop = false
LVM.ticks = 0
LVM.trace = nil
LVM.yieldEvery = 300000

local INV

for x = 1, 255, 2 do
	if (227 * x) % 256 == 1 then
		INV = x
		break
	end
end

local OPT = table.create(256)

for w = 0, 255 do
	OPT[w] = (w * INV) % 256
end

local function newReader(str)
	local b = buffer.fromstring(str)
	local r = { b = b, p = 0, len = buffer.len(b) }

	return r
end

local function u8(r)
	local v = buffer.readu8(r.b, r.p)
	r.p = r.p + 1

	return v
end

local function var(r)
	local b = r.b
	local p = r.p
	local res, sh = 0, 0

	while true do
		local x = buffer.readu8(b, p)
		p = p + 1
		res = res + band(x, 127) * (2 ^ sh)

		if x < 128 then
			break
		end

		sh = sh + 7
	end

	r.p = p
	return res
end

local function u32(r)
	local v = buffer.readu32(r.b, r.p)
	r.p = r.p + 4

	return v
end

local function f64(r)
	local v = buffer.readf64(r.b, r.p)
	r.p = r.p + 8

	return v
end

function LVM.load(binPath, metaPath)
	local str = (LVM.readfile or readfile)(binPath)
	local r = newReader(str)
	local meta = (LVM.readfile or readfile)(metaPath)
	local self = { r = r, strs = {}, protos = {} }

	u8(r)
	u8(r)
	local n = var(r)

	for i = 1, n do
		local l = var(r)
		self.strs[i] = buffer.readstring(r.b, r.p, l)
		r.p = r.p + l
	end

	while u8(r) ~= 0 do
		var(r)
	end

	local lines = {}

	for line in string.gmatch(meta, "[^\n]+") do
		lines[#lines + 1] = line
	end

	local np, main = string.match(lines[1], "(%d+) (%d+)")
	np, main = tonumber(np), tonumber(main)
	self.main = main + 1

	for i = 1, np do
		local st, en, Nb, K = string.match(lines[i + 1], "(%d+) (%d+) (%d+) (%d+)")
		st, en, Nb, K = tonumber(st), tonumber(en), tonumber(Nb), tonumber(K)
		r.p = st
		local p = { st = st, en = en }
		local h = {}

		for j = 1, Nb do
			h[j] = var(r)
		end

		if Nb == 6 and h[6] > 0 then
			r.p = r.p + h[6]
		end

		p.nparams = buffer.readu8(r.b, st + 1)
		local sc = var(r)
		p.sc = sc
		p.codepos = r.p
		r.p = r.p + 4 * sc
		local sk = var(r)
		local ks = table.create(sk)

		for j = 1, sk do
			local t = u8(r)

			if t == 0 then
				ks[j] = nil
			elseif t == 1 then
				ks[j] = u8(r) ~= 0
			elseif t == 2 then
				ks[j] = f64(r)
			elseif t == 3 then
				ks[j] = self.strs[var(r)]
			elseif t == 4 then
				ks[j] = { import = u32(r) }
			elseif t == 5 then
				local m = var(r)

				for _ = 1, m do
					var(r)
				end

				ks[j] = { tbl = true }
			elseif t == 6 then
				ks[j] = { closure = var(r) + 1 }
			elseif t == 7 then
				r.p = r.p + 16
				ks[j] = false
			else
				error("bad const type " .. t .. " proto " .. i)
			end
		end

		p.k = ks
		p.sk = sk
		local sp = var(r)
		local ch = table.create(sp)

		for j = 1, sp do
			ch[j] = var(r) + 1
		end

		p.children = ch
		var(r)
		var(r)

		if u8(r) ~= 0 then
			p.lg = u8(r)
			p.lipos = r.p
			r.p = r.p + sc
			p.abspos = r.p
		end

		self.protos[i] = p
	end

	return self
end

local function decodeCode(self, p)
	if p.code then
		return p.code
	end

	local sc = p.sc
	local code = table.create(sc)
	local b = self.r.b
	local pos = p.codepos

	for i = 1, sc do
		code[i] = buffer.readu32(b, pos)
		pos = pos + 4
	end

	p.code = code
	return code
end

local function getCell(cell)
	if cell.R then
		return cell.R[cell.i]
	end

	return cell.v
end

local function setCell(cell, v)
	if cell.R then
		cell.R[cell.i] = v
	else
		cell.v = v
	end
end

local runClosure

local function getLine(self, p, pc)
	if not p.lipos then
		return 0
	end

	local i = pc - 1
	local b = self.r.b
	local d = buffer.readi8(b, p.lipos + i)
	local base = buffer.readi32(b, p.abspos + 4 * bit32.rshift(i, p.lg))

	return base + d
end

local function rewriteErr(self, p, pc, e)
	if type(e) == "string" then
		local rest = string.match(e, "^[%w_%.]*lvm[%w_]*:%d+: (.*)$")

		if rest then
			return string.format("%s:%d: %s", self.chunk or "WalkSpeedController", getLine(self, p, pc), rest)
		end
	end

	return e
end

local function makeClosure(self, protoIndex, upcells, env)
	local cl = { vm = self, pi = protoIndex, up = upcells, env = env }

	return function(...)
		return runClosure(cl, ...)
	end
end

local function resolveImport(K, aux, env)
	local count = rshift(aux, 30)
	local id1 = band(rshift(aux, 20), 1023)
	local id2 = band(rshift(aux, 10), 1023)
	local id3 = band(aux, 1023)
	local v = env[K[id1 + 1]]

	if count >= 2 then
		v = v[K[id2 + 1]]
	end

	if count >= 3 then
		v = v[K[id3 + 1]]
	end

	return v
end

function runClosure(cl, ...)
	local self = cl.vm
	local p = self.protos[cl.pi]
	local code = decodeCode(self, p)
	local K = p.k
	local up = cl.up
	local env = cl.env
	local trace = LVM.trace
	local R = {}
	local nargs = select("#", ...)
	local nparams = p.nparams
	local varargs
	local first = code[1]

	if first and OPT[band(first, 255)] == 65 then
		nparams = band(rshift(first, 8), 255)
	end

	local top = 0

	if nparams > 0 then
		local args = { ... }

		for i = 1, nparams do
			R[i] = args[i]
		end

		if nargs > nparams then
			varargs = table.pack(select(nparams + 1, ...))
		end
	elseif nargs > 0 then
		varargs = table.pack(...)
	end

	local open
	local pc = 1
	local ticks = 0

	local function close(from)
		if open then
			for idx = #open, 1, -1 do
				local c = open[idx]

				if c.i >= from then
					c.v = c.R[c.i]
					c.R = nil
					table.remove(open, idx)
				end
			end
		end
	end

	local function loop()
		while true do
			local w = code[pc]
			local op = OPT[band(w, 255)]
			local A = band(rshift(w, 8), 255)

			ticks = ticks + 1

			local wt = LVM.watch

			if wt and cl.pi == wt.pi and wt.bp and pc == wt.bp.pc then
				wt.bp.fn(R, wt.out)
			end

			if wt and cl.pi == wt.pi then
				for _, r in ipairs(wt.regs) do
					local v = R[r + 1]

					if wt.last[r] ~= v then
						wt.last[r] = v

						if #wt.out < 400 then
							wt.out[#wt.out + 1] = string.format("watch R%d = %s  (before pc%d)", r, LVM.show(v), pc)
						end
					end
				end
			end

			if ticks >= 20000 then
				ticks = 0
				LVM.ticks = LVM.ticks + 20000
				LVM.total = (LVM.total or 0) + 20000

				if LVM.limit and LVM.total >= LVM.limit then
					if not LVM.hit then
						LVM.hit = { pi = cl.pi, pc = pc, cpi = LVM.cpi, cpc = LVM.cpc }
					end

					error("lvm limit")
				end

				if LVM.stop then
					error("lvm stopped")
				end

				if LVM.ticks >= LVM.yieldEvery then
					LVM.ticks = 0

					if coroutine.isyieldable() then
						task.wait()
					end
				end
			end

			if op == 4 then
				local D = rshift(w, 16)
				R[A + 1] = D >= 32768 and D - 65536 or D
				pc = pc + 1
			elseif op == 13 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1][R[rshift(w, 24) + 1]]
				pc = pc + 1
			elseif op == 6 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1]
				pc = pc + 1
			elseif op == 9 then
				R[A + 1] = getCell(up[band(rshift(w, 16), 255) + 1])
				pc = pc + 1
			elseif op == 5 then
				R[A + 1] = K[rshift(w, 16) + 1]
				pc = pc + 1
			elseif op == 14 then
				R[band(rshift(w, 16), 255) + 1][R[rshift(w, 24) + 1]] = R[A + 1]
				pc = pc + 1
			elseif op == 23 then
				local D = rshift(w, 16)
				pc = pc + 1 + (D >= 32768 and D - 65536 or D)
			elseif op == 33 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] + R[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 37 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] % R[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 17 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1][rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 18 then
				R[band(rshift(w, 16), 255) + 1][rshift(w, 24) + 1] = R[A + 1]
				pc = pc + 1
			elseif op == 32 then
				local aux = code[pc + 1]
				local D = rshift(w, 16)
				D = D >= 32768 and D - 65536 or D

				if not (R[A + 1] < R[aux + 1]) then
					pc = pc + 1 + D
				else
					pc = pc + 2
				end
			elseif op == 2 then
				R[A + 1] = nil
				pc = pc + 1
			elseif op == 3 then
				R[A + 1] = band(rshift(w, 16), 255) ~= 0
				local C = rshift(w, 24)

				if C ~= 0 then
					pc = pc + 1 + C
				else
					pc = pc + 1
				end
			elseif op == 21 or op == 87 then
				local B = band(rshift(w, 16), 255)
				local C = rshift(w, 24)
				local f = R[A + 1]
				local nA
				local args

				if B == 0 then
					nA = top - A - 1
				else
					nA = B - 1
				end

				local res
				LVM.cpi, LVM.cpc, LVM.cf, LVM.cA, LVM.cR, LVM.cn = cl.pi, pc, f, A, R, nA

				local rslot

				if LVM.ring then
					local ring = LVM.ring
					ring.i = ring.i % (ring.n or 60) + 1
					rslot = ring.i

					ring[rslot] = string.format(
						"p%d pc%d %s n=%d a1=%s a2=%s a3=%s",
						cl.pi,
						pc,
						(type(f) == "function" and tostring(debug.info(f, "n")) or ("<" .. typeof(f) .. ">")),
						nA,
						LVM.show(R[A + 2]),
						LVM.show(R[A + 3]),
						nA >= 3 and LVM.show(R[A + 4]) or "-"
					)
				end

				if LVM.spoof and f == LVM.isStudioFn then
					res = table.pack(false)
				elseif nA == 0 then
					res = table.pack(f())
				elseif nA == 1 then
					res = table.pack(f(R[A + 2]))
				elseif nA == 2 then
					res = table.pack(f(R[A + 2], R[A + 3]))
				elseif nA == 3 then
					res = table.pack(f(R[A + 2], R[A + 3], R[A + 4]))
				else
					args = table.create(nA)

					for i = 1, nA do
						args[i] = R[A + 1 + i]
					end

					res = table.pack(f(table.unpack(args, 1, nA)))
				end

				if LVM.pl and (f == pcall or f == xpcall) and #LVM.pl < 300 then
					LVM.pl[#LVM.pl + 1] = string.format(
						"p%d pc%d %s -> %s %s",
						cl.pi,
						pc,
						f == pcall and "pcall" or "xpcall",
						tostring(res[1]),
						tostring(res[2])
					)
				end

				if rslot then
					local ring = LVM.ring

					ring[rslot] = ring[rslot]
						.. string.format(
							"  => #%d %s %s %s",
							res.n,
							LVM.show(res[1]),
							LVM.show(res[2]),
							res.n >= 3 and LVM.show(res[3]) or ""
						)
				end

				if C == 0 then
					for i = 1, res.n do
						R[A + i] = res[i]
					end

					top = A + res.n
				else
					for i = 1, C - 1 do
						R[A + i] = res[i]
					end
				end

				pc = pc + (op == 87 and 2 or 1)
			elseif op == 22 then
				local B = band(rshift(w, 16), 255)
				close(0)

				if B == 1 then
					return
				elseif B == 2 then
					return R[A + 1]
				elseif B == 0 then
					return table.unpack(R, A + 1, top)
				else
					return table.unpack(R, A + 1, A + B - 1)
				end
			elseif op == 7 then
				R[A + 1] = env[K[code[pc + 1] + 1]]
				pc = pc + 2
			elseif op == 8 then
				env[K[code[pc + 1] + 1]] = R[A + 1]
				pc = pc + 2
			elseif op == 12 then
				local D = rshift(w, 16)
				R[A + 1] = resolveImport(K, code[pc + 1], env)
				pc = pc + 2
			elseif op == 15 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1][K[code[pc + 1] + 1]]
				pc = pc + 2
			elseif op == 16 then
				R[band(rshift(w, 16), 255) + 1][K[code[pc + 1] + 1]] = R[A + 1]
				pc = pc + 2
			elseif op == 20 then
				local obj = R[band(rshift(w, 16), 255) + 1]
				R[A + 2] = obj
				local mname = K[code[pc + 1] + 1]
				local mf = obj[mname]

				if LVM.spoof and mname == "IsStudio" and typeof(obj) == "Instance" then
					mf = function()
						return false
					end
				end

				R[A + 1] = mf
				pc = pc + 2
			elseif op == 10 then
				setCell(up[band(rshift(w, 16), 255) + 1], R[A + 1])
				pc = pc + 1
			elseif op == 11 then
				close(A + 1)
				pc = pc + 1
			elseif op == 19 or op == 64 then
				local D = rshift(w, 16)
				local childIndex

				if op == 19 then
					childIndex = p.children[D + 1]
				else
					childIndex = K[D + 1].closure
				end

				local childP = self.protos[childIndex]
				local cells = {}
				local n = 0

				while true do
					local nw = code[pc + 1 + n]

					if OPT[band(nw, 255)] ~= 70 then
						break
					end

					local ctype = band(rshift(nw, 8), 255)
					local cidx = band(rshift(nw, 16), 255)

					if ctype == 0 then
						cells[#cells + 1] = { v = R[cidx + 1] }
					elseif ctype == 1 then
						local found

						if open then
							for _, c in ipairs(open) do
								if c.i == cidx + 1 then
									found = c
									break
								end
							end
						end

						if not found then
							found = { R = R, i = cidx + 1 }
							open = open or {}
							open[#open + 1] = found
						end

						cells[#cells + 1] = found
					else
						cells[#cells + 1] = up[cidx + 1]
					end

					n = n + 1
				end

				R[A + 1] = makeClosure(self, childIndex, cells, env)
				pc = pc + 1 + n
			elseif op == 25 then
				local D = rshift(w, 16)

				if R[A + 1] then
					pc = pc + 1 + (D >= 32768 and D - 65536 or D)
				else
					pc = pc + 1
				end
			elseif op == 26 then
				local D = rshift(w, 16)

				if not R[A + 1] then
					pc = pc + 1 + (D >= 32768 and D - 65536 or D)
				else
					pc = pc + 1
				end
			elseif op == 27 or op == 30 or op == 28 or op == 29 or op == 31 then
				local aux = code[pc + 1]
				local D = rshift(w, 16)
				D = D >= 32768 and D - 65536 or D
				local a, b = R[A + 1], R[aux + 1]
				local cond

				if op == 27 then
					cond = a == b
				elseif op == 30 then
					cond = a ~= b
				elseif op == 28 then
					cond = a <= b
				elseif op == 29 then
					cond = a < b
				else
					cond = not (a <= b)
				end

				if cond then
					pc = pc + 1 + D
				else
					pc = pc + 2
				end
			elseif op == 24 then
				local D = rshift(w, 16)
				pc = pc + 1 + (D >= 32768 and D - 65536 or D)
			elseif op == 34 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] - R[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 35 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] * R[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 36 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] / R[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 38 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] ^ R[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 81 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] // R[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 39 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] + K[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 40 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] - K[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 41 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] * K[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 42 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] / K[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 43 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] % K[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 44 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] ^ K[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 82 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] // K[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 71 then
				R[A + 1] = K[band(rshift(w, 16), 255) + 1] - R[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 72 then
				R[A + 1] = K[band(rshift(w, 16), 255) + 1] / R[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 45 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] and R[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 46 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] or R[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 47 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] and K[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 48 then
				R[A + 1] = R[band(rshift(w, 16), 255) + 1] or K[rshift(w, 24) + 1]
				pc = pc + 1
			elseif op == 49 then
				local B = band(rshift(w, 16), 255)
				local C = rshift(w, 24)
				local acc = R[B + 1]

				for i = B + 2, C + 1 do
					acc = acc .. R[i]
				end

				R[A + 1] = acc
				pc = pc + 1
			elseif op == 50 then
				R[A + 1] = not R[band(rshift(w, 16), 255) + 1]
				pc = pc + 1
			elseif op == 51 then
				R[A + 1] = -R[band(rshift(w, 16), 255) + 1]
				pc = pc + 1
			elseif op == 52 then
				R[A + 1] = #R[band(rshift(w, 16), 255) + 1]
				pc = pc + 1
			elseif op == 53 then
				local n = code[pc + 1]

				if n > 0 then
					R[A + 1] = table.create(n)
				else
					R[A + 1] = {}
				end

				pc = pc + 2
			elseif op == 54 then
				R[A + 1] = {}
				pc = pc + 1
			elseif op == 55 then
				local B = band(rshift(w, 16), 255)
				local C = rshift(w, 24)
				local aux = code[pc + 1]
				local cnt

				if C == 0 then
					cnt = top - B
				else
					cnt = C - 1
				end

				local t = R[A + 1]

				for i = 0, cnt - 1 do
					t[aux + i] = R[B + 1 + i]
				end

				pc = pc + 2
			elseif op == 56 then
				local D = rshift(w, 16)
				D = D >= 32768 and D - 65536 or D
				local limit, step, init = R[A + 1], R[A + 2], R[A + 3]
				local run

				if step > 0 then
					run = init <= limit
				else
					run = limit <= init
				end

				if run then
					pc = pc + 1
				else
					pc = pc + 1 + D
				end
			elseif op == 57 then
				local D = rshift(w, 16)
				D = D >= 32768 and D - 65536 or D
				local step = R[A + 2]
				local idx = R[A + 3] + step
				R[A + 3] = idx
				local limit = R[A + 1]

				if (step > 0 and idx <= limit) or (step <= 0 and limit <= idx) then
					pc = pc + 1 + D
				else
					pc = pc + 1
				end
			elseif op == 76 or op == 59 or op == 61 then
				local D = rshift(w, 16)
				D = D >= 32768 and D - 65536 or D

				if type(R[A + 1]) ~= "function" then
					local t = R[A + 1]
					R[A + 1], R[A + 2], R[A + 3] = next, t, nil
				end

				pc = pc + 1 + D
			elseif op == 58 then
				local aux = code[pc + 1]
				local D = rshift(w, 16)
				D = D >= 32768 and D - 65536 or D
				local n = band(aux, 255)
				local res = table.pack(R[A + 1](R[A + 2], R[A + 3]))

				for i = 1, n do
					R[A + 3 + i] = res[i]
				end

				if R[A + 4] ~= nil then
					R[A + 3] = R[A + 4]
					pc = pc + 1 + D
				else
					pc = pc + 2
				end
			elseif op == 63 then
				local B = band(rshift(w, 16), 255)
				local va = varargs
				local n = va and va.n or 0

				if B == 0 then
					for i = 1, n do
						R[A + i] = va[i]
					end

					top = A + n
				else
					for i = 1, B - 1 do
						R[A + i] = va and va[i]
					end
				end

				pc = pc + 1
			elseif op == 65 then
				pc = pc + 1
			elseif op == 0 or op == 1 or op == 69 or op == 68 or op == 62 then
				if op == 68 then
					pc = pc + 1
				else
					pc = pc + 1
				end
			elseif op == 73 or op == 89 then
				pc = pc + 1
			elseif op == 74 or op == 75 or op == 60 then
				pc = pc + 2
			elseif op == 67 then
				local E = rshift(w, 8)
				E = E >= 8388608 and E - 16777216 or E
				pc = pc + 1 + E
			elseif op == 77 or op == 78 or op == 79 or op == 80 then
				local aux = code[pc + 1]
				local D = rshift(w, 16)
				D = D >= 32768 and D - 65536 or D
				local notf = rshift(aux, 31) ~= 0
				local v = R[A + 1]
				local match

				if op == 77 then
					match = v == nil
				elseif op == 78 then
					match = v == (band(aux, 1) ~= 0)
				else
					match = v == K[band(aux, 16777215) + 1]
				end

				if match ~= notf then
					pc = pc + 1 + D
				else
					pc = pc + 2
				end
			elseif op == 66 then
				R[A + 1] = K[band(code[pc + 1], 16777215) + 1]
				pc = pc + 2
			else
				error(string.format("lvm: unknown op %d (A=%d) in proto %d pc %d", op, A, cl.pi, pc))
			end
		end
	end

	local function done(ok, ...)
		if ok then
			return ...
		end

		if not LVM.errorAt then
			LVM.errorAt = { pi = cl.pi, pc = pc, op = OPT[band(code[pc], 255)], w = code[pc] }
		end

		error(rewriteErr(self, p, pc, (...)), 0)
	end

	return done(pcall(loop))
end

function LVM.closureOf(self, protoIndex, env)
	return makeClosure(self, protoIndex, {}, env)
end

return LVM