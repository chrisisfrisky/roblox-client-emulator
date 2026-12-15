return function(D, I, api, R)
	local nodes, methods = I.nodes, I.methods
	local f32 = D.f32
	local floor, sqrt, abs, max, min = math.floor, math.sqrt, math.abs, math.max, math.min
	local WORD = 4294967296
	local VERTEX, NORMAL, COLOR, UV, FACE, BONE = 1, 2, 3, 4, 5, 6
	local KIND = { "Vertex", "Normal", "Color", "UV", "Face", "Bone" }
	local FIELD = { [NORMAL] = "n", [COLOR] = "c", [UV] = "u" }
	local ATTRIBUTES = { NORMAL, UV, COLOR }
	local BY_NAME = { Vertex = VERTEX, Normal = NORMAL, Color = COLOR, UV = UV, Face = FACE }
	local FIXED = "EditableMesh is fixed-size, adding or removing elements is not allowed in-experience"
	local NOT_ID = "value that doesn't appear to be an id"

	local meshes = setmetatable({}, { __mode = "k" })
	local meta = { __type = "Object", __metatable = "The metatable is locked", __namecall = host.namecall }

	local function plain(message)
		error(message, 0)
	end

	local function castName(v)
		return I.arguments.castName(v)
	end

	local function vec(x, y, z)
		return D.Vector3.new(x, y, z)
	end

	local function newStore()
		return { map = {}, generation = {}, free = {}, top = 0, list = {}, quads = {} }
	end

	local function listFor(store, element)
		return element.sides == 4 and store.quads or store.list
	end

	local function everyFace(mesh)
		local store = mesh.stores[FACE]
		local out = table.clone(store.quads)

		return table.move(store.list, 1, #store.list, #out + 1, out)
	end

	local function reserve(mesh, kind)
		local store = mesh.stores[kind]
		local slot = table.remove(store.free)

		if not slot then
			store.top += 1
			slot = store.top
		end

		return ((store.generation[slot] or 0) * 8 + kind) * WORD + slot, slot
	end

	local function insert(mesh, kind, element)
		local store = mesh.stores[kind]
		store.map[element.id % WORD] = element
		table.insert(listFor(store, element), element)

		return element
	end

	local function make(mesh, kind, element)
		element.id = reserve(mesh, kind)
		return insert(mesh, kind, element)
	end

	local function unlist(list, element)
		local index = table.find(list, element)
		local last = table.remove(list)

		if index <= #list then
			list[index] = last
		end
	end

	local function release(mesh, kind, element)
		local store = mesh.stores[kind]
		unlist(listFor(store, element), element)
		local slot = element.id % WORD
		store.map[slot] = nil
		store.generation[slot] = (store.generation[slot] or 0) + 1

		return slot
	end

	local function find(mesh, id)
		local kind = floor(id / WORD) % 8
		local store = mesh.stores[kind]
		local element = store and store.map[id % WORD]

		return element and element.id == id and element or nil
	end

	local function get(mesh, id)
		return find(mesh, id)
	end

	local function listIds(list)
		local out = {}

		for i, element in ipairs(list) do
			out[i] = element.id
		end

		return out
	end

	local function round(n)
		if n ~= n or abs(n) >= 2 ^ 63 then
			return n
		end

		return n < 0 and math.ceil(n - 0.5) or floor(n + 0.5)
	end

	local function wrongKind(wanted, received)
		plain("Unexpected EditableMesh id type. Expected " .. KIND[wanted] .. " id, received " .. received)
	end

	local function element(mesh, value, wanted)
		if value ~= value then
			wrongKind(wanted, NOT_ID)
		end

		local id = round(value)

		if id == 0 then
			plain("Invalid id")
		end

		local kind = floor(id / WORD) % 8

		if kind == 0 then
			wrongKind(wanted, NOT_ID)
		elseif kind ~= wanted then
			wrongKind(wanted, (KIND[kind] or "Unknown") .. " id")
		end

		return find(mesh, id) or plain("Invalid id")
	end

	local function missing(index)
		plain("Argument " .. index .. " missing or nil")
	end

	local function int64(value, index)
		if value == nil then
			missing(index)
		end

		local t = type(value)

		if t == "number" then
			return round(value)
		elseif t == "boolean" then
			return value and 1 or 0
		elseif t == "string" then
			local n = value:match("^%s*%-?%d+%s*$") and tonumber(value)

			if n then
				return n
			end
		end

		plain("Unable to cast " .. castName(value) .. " to int64")
	end

	local function typed(value, index, kind, name)
		if value == nil then
			missing(index)
		end

		if typeof(value) ~= kind then
			plain("Unable to cast " .. castName(value) .. " to " .. (name or kind))
		end

		return value
	end

	local function float(value, index)
		if value == nil then
			missing(index)
		end

		local n = tonumber(value)

		if type(value) == "boolean" then
			n = value and 1 or 0
		end

		if not n then
			plain("Unable to cast " .. castName(value) .. " to float")
		end

		return n
	end

	local function boolean(value, index)
		if value == nil then
			missing(index)
		end

		if type(value) == "boolean" then
			return value
		elseif type(value) == "number" then
			return value ~= 0
		elseif type(value) == "string" and (value:lower() == "true" or value:lower() == "false") then
			return value:lower() == "true"
		end

		plain("Unable to cast " .. castName(value) .. " to bool")
	end

	local function text(value, index)
		if value == nil then
			missing(index)
		end

		return type(value) == "string" and value or I.arguments.asText(value)
	end

	local function attributeEnum(value)
		if typeof(value) == "EnumItem" then
			if tostring(value.EnumType) == "MeshAttribute" then
				return BY_NAME[value.Name], value.Name
			end

			plain("Invalid type '" .. tostring(value.EnumType) .. "' for enum 'MeshAttribute'")
		end

		plain("Invalid value for enum 'MeshAttribute'")
	end

	local function growable(mesh)
		if mesh.fixed then
			plain(FIXED)
		end
	end

	local function sub(a, b)
		return { f32(a[1] - b[1]), f32(a[2] - b[2]), f32(a[3] - b[3]) }
	end

	local function dot(a, b)
		return f32(f32(f32(a[1] * b[1]) + f32(a[2] * b[2])) + f32(a[3] * b[3]))
	end

	local function cross(a, b)
		return {
			f32(f32(a[2] * b[3]) - f32(a[3] * b[2])),
			f32(f32(a[3] * b[1]) - f32(a[1] * b[3])),
			f32(f32(a[1] * b[2]) - f32(a[2] * b[1])),
		}
	end

	local function unit(a)
		local length = f32(sqrt(dot(a, a)))

		if length == 0 then
			return a
		end

		local inverse = f32(1 / length)
		return { f32(a[1] * inverse), f32(a[2] * inverse), f32(a[3] * inverse) }
	end

	local function parts(v)
		return { v.X, v.Y, v.Z }
	end

	local function point(mesh, vertexId)
		return parts(get(mesh, vertexId).position)
	end

	local function autoNormal(mesh, normal)
		local sum = { 0, 0, 0 }

		for _, corner in ipairs(normal.corners) do
			local face, ci = corner.face, corner.ci
			local n = #face.v
			local here = point(mesh, face.v[ci])
			local ahead = sub(point(mesh, face.v[ci % n + 1]), here)
			local behind = sub(point(mesh, face.v[(ci - 2) % n + 1]), here)
			local across

			if n == 3 then
				across = unit(cross(ahead, behind))
			else
				across = unit(
					cross(
						sub(point(mesh, face.v[3]), point(mesh, face.v[1])),
						sub(point(mesh, face.v[4]), point(mesh, face.v[2]))
					)
				)
			end

			local c = dot(unit(ahead), unit(behind))
			local weight = f32(1 - f32(c * c))

			sum = {
				f32(sum[1] + f32(across[1] * weight)),
				f32(sum[2] + f32(across[2] * weight)),
				f32(sum[3] + f32(across[3] * weight)),
			}
		end

		local out = unit(sum)
		return vec(out[1], out[2], out[3])
	end

	local function detach(list, face, ci)
		for index, corner in ipairs(list) do
			if corner.face == face and corner.ci == ci then
				table.remove(list, index)
				return
			end
		end
	end

	local function attach(list, face, ci)
		table.insert(list, 1, { face = face, ci = ci })
	end

	local function newAttribute(mesh, kind)
		if kind == NORMAL then
			return make(mesh, NORMAL, { corners = {} })
		elseif kind == UV then
			return make(mesh, UV, { corners = {}, value = D.Vector2.new(0, 0) })
		end

		return make(mesh, COLOR, { corners = {}, value = D.Color3.new(1, 1, 1), alpha = 1 })
	end

	local function openCorner(mesh, face, ci, vertex)
		local front = vertex.corners[1]

		for _, kind in ipairs(ATTRIBUTES) do
			local field = FIELD[kind]
			local id = front and front.face[field][front.ci] or newAttribute(mesh, kind).id
			face[field][ci] = id
			attach(get(mesh, id).corners, face, ci)
		end
	end

	local function setFaceVertices(mesh, face, vertices)
		local before = #face.v

		for ci = 1, before do
			detach(get(mesh, face.v[ci]).corners, face, ci)
		end

		for ci = #vertices + 1, before do
			for _, kind in ipairs(ATTRIBUTES) do
				local field = FIELD[kind]
				detach(get(mesh, face[field][ci]).corners, face, ci)
				face[field][ci] = nil
			end

			face.v[ci] = nil
		end

		for ci, vertex in ipairs(vertices) do
			if ci > before then
				openCorner(mesh, face, ci, vertex)
			else
				for _, kind in ipairs(ATTRIBUTES) do
					local list = get(mesh, face[FIELD[kind]][ci]).corners
					detach(list, face, ci)
					attach(list, face, ci)
				end
			end

			face.v[ci] = vertex.id
			attach(vertex.corners, face, ci)
		end

		if face.sides ~= #vertices then
			local store = mesh.stores[FACE]
			unlist(listFor(store, face), face)
			face.sides = #vertices
			table.insert(listFor(store, face), face)
		end
	end

	local function setCorner(mesh, face, ci, kind, id)
		local field = FIELD[kind]
		local old = face[field][ci]

		if old == id then
			return
		end

		detach(get(mesh, old).corners, face, ci)
		face[field][ci] = id
		attach(get(mesh, id).corners, face, ci)

		for _, other in ipairs(ATTRIBUTES) do
			if other ~= kind then
				local list = get(mesh, face[FIELD[other]][ci]).corners
				detach(list, face, ci)
				attach(list, face, ci)
			end
		end

		local vertex = get(mesh, face.v[ci])
		detach(vertex.corners, face, ci)
		attach(vertex.corners, face, ci)
	end

	local function newFace(id, sides)
		return { id = id, sides = sides, v = {}, n = {}, u = {}, c = {} }
	end

	local function openFace(mesh, face, vertices)
		for ci, vertex in ipairs(vertices) do
			openCorner(mesh, face, ci, vertex)
			face.v[ci] = vertex.id
			attach(vertex.corners, face, ci)
		end

		return face
	end

	local function addFace(mesh, vertices)
		return openFace(mesh, insert(mesh, FACE, newFace((reserve(mesh, FACE)), #vertices)), vertices)
	end

	local function reserveFaces(mesh, count)
		local ids = {}

		for i = count, 1, -1 do
			ids[i] = reserve(mesh, FACE)
		end

		return ids
	end

	local function removeFace(mesh, face)
		for ci = 1, #face.v do
			detach(get(mesh, face.v[ci]).corners, face, ci)

			for _, kind in ipairs(ATTRIBUTES) do
				local field = FIELD[kind]
				detach(get(mesh, face[field][ci]).corners, face, ci)
			end
		end

		local slot = release(mesh, FACE, face)
		table.insert(mesh.stores[FACE].free, slot)
	end

	local function halves(mesh, face)
		local function span(a, b)
			local d = get(mesh, face.v[a]).position - get(mesh, face.v[b]).position
			return d.X * d.X + d.Y * d.Y + d.Z * d.Z
		end

		if span(2, 4) < span(1, 3) then
			return { { 2, 3, 4 }, { 4, 1, 2 } }
		end

		return { { 1, 2, 3 }, { 3, 4, 1 } }
	end

	local function triangulate(mesh)
		local pieces = {}

		for _, face in ipairs(table.clone(mesh.stores[FACE].quads)) do
			for _, corners in ipairs(halves(mesh, face)) do
				local piece = {}

				for i, ci in ipairs(corners) do
					piece[i] = { v = face.v[ci], n = face.n[ci], u = face.u[ci], c = face.c[ci] }
				end

				table.insert(pieces, piece)
			end

			removeFace(mesh, face)
		end

		local ids = reserveFaces(mesh, #pieces)

		for i, piece in ipairs(pieces) do
			local face = insert(mesh, FACE, newFace(ids[i], 3))

			for ci, corner in ipairs(piece) do
				face.v[ci] = corner.v
				attach(get(mesh, corner.v).corners, face, ci)

				for _, kind in ipairs(ATTRIBUTES) do
					local field = FIELD[kind]
					face[field][ci] = corner[field]
					attach(get(mesh, corner[field]).corners, face, ci)
				end
			end
		end
	end

	local function cornerOf(face, vertexId)
		return table.find(face.v, vertexId)
	end

	local function newMesh(fixed)
		local mesh = { fixed = fixed, stores = {}, poses = {}, correctives = {} }

		for kind = 1, 6 do
			mesh.stores[kind] = newStore()
		end

		local made = host.userdata(meta)
		meshes[made] = mesh
		mesh.object = made

		return mesh
	end

	local function copy(source, fixed)
		local mesh = newMesh(fixed)
		local clones = {}

		local function clone(value)
			if type(value) ~= "table" then
				return value
			end

			if clones[value] then
				return clones[value]
			end

			local out = {}
			clones[value] = out

			for k, v in pairs(value) do
				out[clone(k)] = clone(v)
			end

			return out
		end

		mesh.stores = clone(source.stores)
		mesh.poses = clone(source.poses)
		mesh.correctives = clone(source.correctives)

		return mesh
	end

	local function snapshot(source)
		local from = copy(source, false)
		triangulate(from)
		local mesh = newMesh(false)
		local renamed = {}

		for _, kind in ipairs({ VERTEX, NORMAL, COLOR, UV }) do
			for _, old in ipairs(from.stores[kind].list) do
				if #old.corners > 0 then
					local made = table.clone(old)
					made.corners = {}
					renamed[old.id] = make(mesh, kind, made).id
				end
			end
		end

		for _, old in ipairs(from.stores[FACE].list) do
			local face = insert(mesh, FACE, newFace((reserve(mesh, FACE)), 3))

			for ci = 1, #old.v do
				face.v[ci] = renamed[old.v[ci]]
				attach(get(mesh, face.v[ci]).corners, face, ci)

				for _, kind in ipairs(ATTRIBUTES) do
					local field = FIELD[kind]
					face[field][ci] = renamed[old[field][ci]]
					attach(get(mesh, face[field][ci]).corners, face, ci)
				end
			end
		end

		for _, old in ipairs(from.stores[BONE].list) do
			local made = table.clone(old)
			make(mesh, BONE, made)
		end

		return mesh
	end

	local function bounds(mesh)
		local low, high

		for _, vertex in ipairs(mesh.stores[VERTEX].list) do
			local p = vertex.position
			low = low and vec(min(low.X, p.X), min(low.Y, p.Y), min(low.Z, p.Z)) or p
			high = high and vec(max(high.X, p.X), max(high.Y, p.Y), max(high.Z, p.Z)) or p
		end

		return low or vec(0, 0, 0), high or vec(0, 0, 0)
	end

	local bound = {}

	local function define(name, fn)
		local wrapped

		wrapped = host.cfunction(function(self, ...)
			local colon = host.namecalled(wrapped)
			local mesh = self ~= nil and meshes[self]

			if not mesh then
				plain("Expected ':' not '.' calling member function " .. name)
			end

			return fn(mesh, colon, ...)
		end, name)

		bound[name] = wrapped
	end

	local function method(name, fn)
		define(name, function(mesh, _, ...)
			return fn(mesh, ...)
		end)
	end

	local function luaInt(name, colon, value, index, n)
		local number = (type(value) == "number" or type(value) == "string") and tonumber(value)

		if number then
			return number
		end

		local to = colon and "" or " to '" .. name .. "'"

		if index - 1 > n then
			error("\1missing argument #" .. index .. to .. " (int64 expected)", 0)
		end

		error("\1invalid argument #" .. index .. to .. " (int64 expected, got " .. typeof(value) .. ")", 0)
	end

	local function checked(name, kind, fn)
		define(name, function(mesh, colon, ...)
			local value = ...
			local id = luaInt(name, colon, value, 2, select("#", ...))

			return fn(mesh, element(mesh, id, kind), select(2, ...))
		end)
	end

	local function reflected(name, kind, fn)
		method(name, function(mesh, value, ...)
			return fn(mesh, element(mesh, int64(value, 1), kind), ...)
		end)
	end

	local function byte(value)
		value = value ~= value and 0 or max(0, min(1, value))
		return f32(floor(value * 255 + 0.5) / 255)
	end

	local function rounded(color)
		return D.Color3.new(byte(color.R), byte(color.G), byte(color.B))
	end

	local function newVertex(mesh, position)
		return make(mesh, VERTEX, { corners = {}, position = position, bones = {}, weights = {} })
	end

	method("AddVertex", function(mesh, position)
		growable(mesh)
		return newVertex(mesh, typed(position, 1, "Vector3")).id
	end)

	method("AddNormal", function(mesh, value)
		growable(mesh)

		if value ~= nil then
			typed(value, 1, "Vector3")
		end

		local normal = newAttribute(mesh, NORMAL)
		normal.value = value

		return normal.id
	end)

	method("AddUV", function(mesh, value)
		growable(mesh)
		typed(value, 1, "Vector2")
		local uv = newAttribute(mesh, UV)
		uv.value = value

		return uv.id
	end)

	method("AddColor", function(mesh, color, alpha)
		growable(mesh)
		alpha = float(alpha, 2)
		typed(color, 1, "Color3")
		local made = newAttribute(mesh, COLOR)
		made.value, made.alpha = rounded(color), byte(alpha)

		return made.id
	end)

	local function triangleVertex(mesh, id)
		local kind = floor(id / WORD) % 8

		if id == id and id ~= 0 then
			if kind == 7 then
				plain("Unexpected Attribute Type")
			end

			if kind == VERTEX then
				local vertex = find(mesh, id)

				if vertex then
					return vertex
				end
			elseif kind == NORMAL and find(mesh, id) then
				local vertex = mesh.stores[VERTEX].map[id % WORD]

				if vertex then
					return vertex
				end
			end
		end

		plain(string.format("Unable to add new triangle, vertex id %.0f is invalid", id))
	end

	method("AddTriangle", function(mesh, a, b, c)
		growable(mesh)
		local given = { a, b, c }

		for i = 3, 1, -1 do
			given[i] = int64(given[i], i)
		end

		local vertices = {}

		for i = 1, 3 do
			vertices[i] = triangleVertex(mesh, given[i])
		end

		return addFace(mesh, vertices).id
	end)

	define("AddFace", function(mesh, colon, ...)
		growable(mesh)
		local n = select("#", ...)
		local given = { ... }

		if type(given[1]) == "table" then
			plain("AddFace takes vertex IDs as separate arguments, e.g. AddFace(v0, v1, v2).")
		end

		if n < 3 or n > 4 then
			plain("AddFace called with " .. n .. " vertices, currently only supports 3 or 4 vertices")
		end

		for i = 1, n do
			if type(given[i]) ~= "number" then
				error(
					"\1invalid argument #"
						.. (i + 1)
						.. (colon and "" or " to 'AddFace'")
						.. " (int64 expected, got "
						.. typeof(given[i])
						.. ")",
					0
				)
			end
		end

		local vertices = {}

		for i = 1, n do
			vertices[i] = triangleVertex(mesh, round(given[i]))
		end

		return addFace(mesh, vertices).id
	end)

	reflected("GetPosition", VERTEX, function(_, vertex)
		return vertex.position
	end)

	method("SetPosition", function(mesh, id, position)
		position = typed(position, 2, "Vector3")
		element(mesh, int64(id, 1), VERTEX).position = position
	end)

	reflected("GetNormal", NORMAL, function(mesh, normal)
		return normal.value or autoNormal(mesh, normal)
	end)

	method("SetNormal", function(mesh, id, value)
		value = typed(value, 2, "Vector3")
		element(mesh, int64(id, 1), NORMAL).value = value
	end)

	reflected("ResetNormal", NORMAL, function(_, normal)
		normal.value = nil
	end)

	reflected("GetUV", UV, function(_, uv)
		return uv.value
	end)

	method("SetUV", function(mesh, id, value)
		value = typed(value, 2, "Vector2")
		element(mesh, int64(id, 1), UV).value = value
	end)

	reflected("GetColor", COLOR, function(_, color)
		return color.value
	end)

	reflected("GetColorAlpha", COLOR, function(_, color)
		return color.alpha
	end)

	method("SetColor", function(mesh, id, value)
		value = typed(value, 2, "Color3")
		element(mesh, int64(id, 1), COLOR).value = rounded(value)
	end)

	method("SetColorAlpha", function(mesh, id, value)
		value = float(value, 2)
		element(mesh, int64(id, 1), COLOR).alpha = byte(value)
	end)

	for name, kind in pairs({
		GetVertices = VERTEX,
		GetNormals = NORMAL,
		GetUVs = UV,
		GetColors = COLOR,
		GetFaces = FACE,
		GetBones = BONE,
	}) do
		method(name, function(mesh)
			return listIds(kind == FACE and everyFace(mesh) or mesh.stores[kind].list)
		end)
	end

	local FACE_PARTS =
		{ { "Vertices", "v", VERTEX }, { "Normals", "n", NORMAL }, { "UVs", "u", UV }, { "Colors", "c", COLOR } }

	for _, row in ipairs(FACE_PARTS) do
		local label, field = row[1], row[2]

		checked("GetFace" .. label, FACE, function(_, face)
			return table.clone(face[field])
		end)
	end

	checked("SetFaceVertices", FACE, function(mesh, face, ids)
		if type(ids) ~= "table" then
			plain("SetFaceVertices: second argument should be an array")
		end

		if #ids ~= 3 and #ids ~= 4 then
			plain("SetFaceVertices: only 3 or 4 vertices supported")
		end

		local vertices = {}

		for i, id in ipairs(ids) do
			vertices[i] = element(mesh, tonumber(id) or plain("Invalid id"), VERTEX)
		end

		setFaceVertices(mesh, face, vertices)
	end)

	for i = 2, 4 do
		local label, kind = FACE_PARTS[i][1], FACE_PARTS[i][3]

		checked("SetFace" .. label, FACE, function(mesh, face, ids)
			if type(ids) ~= "table" then
				plain("EditableMesh function: second argument should be a table")
			end

			if #ids ~= #face.v then
				plain("Number of attributes provided does not match face")
			end

			for ci, id in ipairs(ids) do
				setCorner(mesh, face, ci, kind, element(mesh, tonumber(id) or plain("Invalid id"), kind).id)
			end
		end)
	end

	local function cornerList(corners, field)
		local out = {}

		for i, corner in ipairs(corners) do
			out[i] = field and corner.face[field][corner.ci] or corner.face.id
		end

		return out
	end

	local VERTEX_PARTS = { { "Faces", nil }, { "Normals", "n" }, { "UVs", "u" }, { "Colors", "c" } }

	for _, row in ipairs(VERTEX_PARTS) do
		checked("GetVertex" .. row[1], VERTEX, function(_, vertex)
			return cornerList(vertex.corners, row[2])
		end)
	end

	reflected("GetAdjacentVertices", VERTEX, function(_, vertex)
		local out, open = {}, {}

		local function add(id, outgoing)
			for index, entry in ipairs(open) do
				if entry.id == id and entry.outgoing ~= outgoing then
					table.remove(open, index)
					return
				end
			end

			table.insert(open, { id = id, outgoing = outgoing })
			table.insert(out, id)
		end

		for _, corner in ipairs(vertex.corners) do
			local face, ci = corner.face, corner.ci
			local n = #face.v
			add(face.v[(ci - 2) % n + 1], false)
			add(face.v[ci % n + 1], true)
		end

		return out
	end)

	reflected("GetAdjacentFaces", FACE, function(mesh, face)
		local out, seen = {}, { [face] = true }
		local n = #face.v

		for ci = 1, n do
			local a, b = face.v[ci], face.v[ci % n + 1]

			for _, corner in ipairs(get(mesh, a).corners) do
				local other, at = corner.face, corner.ci
				local m = #other.v

				if not seen[other] and (other.v[at % m + 1] == b or other.v[(at - 2) % m + 1] == b) then
					seen[other] = true
					table.insert(out, other.id)
				end
			end
		end

		return out
	end)

	for i, label in ipairs({ "Normal", "UV", "Color" }) do
		local kind = ATTRIBUTES[i]
		local field = FIELD[kind]

		local function corner(mesh, vertexValue, faceValue)
			faceValue = int64(faceValue, 2)
			local vertexId = int64(vertexValue, 1)
			local face = element(mesh, faceValue, FACE)

			return face, cornerOf(face, vertexId) or plain("vertexId not found on requested face")
		end

		method("GetVertexFace" .. label, function(mesh, vertexId, faceId)
			local face, ci = corner(mesh, vertexId, faceId)
			return face[field][ci]
		end)

		method("SetVertexFace" .. label, function(mesh, vertexId, faceId, id)
			id = int64(id, 3)
			local face, ci = corner(mesh, vertexId, faceId)
			setCorner(mesh, face, ci, kind, element(mesh, id, kind).id)
		end)

		checked("GetFacesWith" .. label, kind, function(_, attribute)
			return cornerList(attribute.corners)
		end)

		checked("GetVerticesWith" .. label, kind, function(_, attribute)
			local out = {}

			for index, entry in ipairs(attribute.corners) do
				out[index] = entry.face.v[entry.ci]
			end

			return out
		end)
	end

	local function anyAttribute(mesh, value)
		local id = int64(value, 1)
		local kind = floor(id / WORD) % 8

		if id == 0 or kind == 0 or kind > FACE then
			plain("Invalid attribute type index used")
		end

		return kind, element(mesh, id, kind)
	end

	method("GetFacesWithAttribute", function(mesh, value)
		local kind, item = anyAttribute(mesh, value)

		if kind == FACE then
			plain("Invalid attribute type index used")
		elseif kind == VERTEX then
			return cornerList(item.corners)
		end

		local newest = item.corners[1]

		if not newest then
			return {}
		end

		local out = { newest.face.id }

		for _, entry in ipairs(get(mesh, newest.face.v[newest.ci]).corners) do
			if entry.face ~= newest.face then
				table.insert(out, entry.face.id)
			end
		end

		return out
	end)

	method("GetVerticesWithAttribute", function(mesh, value)
		local kind, item = anyAttribute(mesh, value)

		if kind == FACE then
			return table.clone(item.v)
		elseif kind == VERTEX then
			return #item.corners > 0 and { item.id } or {}
		end

		local out, seen = {}, {}

		for _, entry in ipairs(item.corners) do
			local id = entry.face.v[entry.ci]

			if not seen[id] then
				seen[id] = true
				table.insert(out, id)
			end
		end

		table.sort(out)
		return out
	end)

	method("RemoveFace", function(mesh, value)
		growable(mesh)
		local id = int64(value, 1)
		local kind = floor(id / WORD) % 8

		if id == 0 or kind == 0 then
			wrongKind(FACE, NOT_ID)
		elseif kind ~= FACE then
			wrongKind(FACE, (KIND[kind] or "Unknown") .. " id")
		end

		removeFace(mesh, find(mesh, id) or plain("Invalid faceId"))
	end)

	method("RemoveUnused", function(mesh)
		growable(mesh)
		local removed = {}

		for _, kind in ipairs({ VERTEX, NORMAL, COLOR, UV }) do
			local store = mesh.stores[kind]
			local unused = {}

			for _, item in ipairs(store.list) do
				if #item.corners == 0 then
					table.insert(unused, item)
					table.insert(removed, item.id)
				end
			end

			local slots = {}

			for i = #unused, 1, -1 do
				slots[i] = release(mesh, kind, unused[i])
			end

			for _, slot in ipairs(slots) do
				table.insert(store.free, slot)
			end
		end

		return removed
	end)

	method("Triangulate", triangulate)

	method("MergeVertices", function(mesh, tolerance)
		tolerance = float(tolerance, 1)
		local list = table.clone(mesh.stores[VERTEX].list)

		table.sort(list, function(a, b)
			return a.id % WORD < b.id % WORD
		end)

		local target, merged = {}, {}

		if tolerance >= 0 then
			local limit = f32(tolerance * tolerance)

			for i = 2, #list do
				local p = list[i].position

				for j = 1, i - 1 do
					local d = p - list[j].position

					if d.X * d.X + d.Y * d.Y + d.Z * d.Z <= limit then
						target[i] = list[j]
						merged[list[j]] = (merged[list[j]] or 0) + 1

						break
					end
				end
			end
		end

		local map = {}

		for i = 2, #list do
			local into = target[i]

			if into then
				local from = list[i]

				if merged[into] > 1 then
					map[string.format("%.0f", from.id)] = into.id
				end

				local corners = table.clone(from.corners)

				for _, entry in ipairs(corners) do
					detach(from.corners, entry.face, entry.ci)
					entry.face.v[entry.ci] = into.id
					attach(into.corners, entry.face, entry.ci)
				end
			end
		end

		return map
	end)

	method("FindClosestVertex", function(mesh, position)
		position = typed(position, 1, "Vector3")
		local best, bestDistance = 0, math.huge
		local store = mesh.stores[VERTEX]

		for slot = 1, store.top do
			local vertex = store.map[slot]

			if vertex then
				local d = vertex.position - position
				local distance = f32(d.X * d.X + d.Y * d.Y + d.Z * d.Z)

				if distance < bestDistance then
					best, bestDistance = vertex.id, distance
				end
			end
		end

		return best
	end)

	method("FindVerticesWithinSphere", function(mesh, center, radius)
		radius = float(radius, 2)
		center = typed(center, 1, "Vector3")
		local out = {}
		local limit = f32(radius * radius)

		for _, vertex in ipairs(mesh.stores[VERTEX].list) do
			local d = vertex.position - center

			if f32(d.X * d.X + d.Y * d.Y + d.Z * d.Z) <= limit then
				table.insert(out, vertex.id)
			end
		end

		return out
	end)

	local function triangles(mesh, fn)
		local store = mesh.stores[FACE]

		for slot = 1, store.top do
			local face = store.map[slot]

			if not face then
				continue
			end

			local split = { { 1, 2, 3 } }

			if #face.v == 4 then
				local pair = halves(mesh, face)
				split = pair[1][1] == 2 and { { 2, 3, 4 }, { 2, 4, 1 } } or { { 1, 2, 3 }, { 1, 3, 4 } }
			end

			for _, corners in ipairs(split) do
				local a, b, c = face.v[corners[1]], face.v[corners[2]], face.v[corners[3]]
				fn(face, a, b, c, get(mesh, a).position, get(mesh, b).position, get(mesh, c).position)
			end
		end
	end

	local function vdot(a, b)
		return a.X * b.X + a.Y * b.Y + a.Z * b.Z
	end

	local function closest(p, a, b, c)
		local ab, ac, ap = b - a, c - a, p - a
		local d1, d2 = vdot(ab, ap), vdot(ac, ap)

		if d1 <= 0 and d2 <= 0 then
			return 1, 0, 0
		end

		local bp = p - b
		local d3, d4 = vdot(ab, bp), vdot(ac, bp)

		if d3 >= 0 and d4 <= d3 then
			return 0, 1, 0
		end

		local vc = d1 * d4 - d3 * d2

		if vc <= 0 and d1 >= 0 and d3 <= 0 then
			local v = d1 / (d1 - d3)
			return 1 - v, v, 0
		end

		local cp = p - c
		local d5, d6 = vdot(ab, cp), vdot(ac, cp)

		if d6 >= 0 and d5 <= d6 then
			return 0, 0, 1
		end

		local vb = d5 * d2 - d1 * d6

		if vb <= 0 and d2 >= 0 and d6 <= 0 then
			local w = d2 / (d2 - d6)
			return 1 - w, 0, w
		end

		local va = d3 * d6 - d5 * d4

		if va <= 0 and d4 - d3 >= 0 and d5 - d6 >= 0 then
			local w = (d4 - d3) / ((d4 - d3) + (d5 - d6))
			return 0, 1 - w, w
		end

		local total = va + vb + vc

		if total == 0 then
			return 1, 0, 0
		end

		local v, w = vb / total, vc / total
		return 1 - v - w, v, w
	end

	method("FindClosestPointOnSurface", function(mesh, position)
		position = typed(position, 1, "Vector3")
		local best, bestDistance = nil, math.huge

		triangles(mesh, function(face, ia, ib, ic, a, b, c)
			local u, v, w = closest(position, a, b, c)
			local at = a * u + b * v + c * w
			local d = at - position
			local distance = vdot(d, d)

			if distance < bestDistance - 1e-7 then
				best, bestDistance = { face.id, at, vec(u, v, w), ia, ib, ic }, distance
			end
		end)

		if not best then
			plain("EditableMesh Error: Empty Result")
		end

		return table.unpack(best)
	end)

	method("RaycastLocal", function(mesh, origin, direction)
		direction = typed(direction, 2, "Vector3")
		origin = typed(origin, 1, "Vector3")
		local best, bestT = nil, 1

		triangles(mesh, function(face, ia, ib, ic, a, b, c)
			local e1, e2 = b - a, c - a

			local p = vec(
				direction.Y * e2.Z - direction.Z * e2.Y,
				direction.Z * e2.X - direction.X * e2.Z,
				direction.X * e2.Y - direction.Y * e2.X
			)

			local det = vdot(e1, p)

			if abs(det) < 1e-12 then
				return
			end

			local s = origin - a
			local u = vdot(s, p) / det
			local q = vec(s.Y * e1.Z - s.Z * e1.Y, s.Z * e1.X - s.X * e1.Z, s.X * e1.Y - s.Y * e1.X)
			local v = vdot(direction, q) / det
			local t = vdot(e2, q) / det

			if u >= -1e-6 and v >= -1e-6 and u + v <= 1 + 1e-6 and t >= 0 and t < bestT then
				best, bestT = { face.id, origin + direction * t, vec(1 - u - v, u, v), ia, ib, ic }, t
			end
		end)

		if best then
			return table.unpack(best)
		end

		return
	end)

	method("GetSize", function(mesh)
		local low, high = bounds(mesh)
		return high - low
	end)

	method("GetCenter", function(mesh)
		local low, high = bounds(mesh)
		return (low + high) * 0.5
	end)

	local PREFIX = { [0] = "?", "v", "n", "c", "u", "f", "b", "" }

	method("IdDebugString", function(_, value)
		local id = int64(value, 1)

		if id == 0 then
			return "Invalid"
		end

		local low = id % WORD
		local high = floor(id / WORD)
		high = high % WORD

		if high >= WORD / 2 then
			high -= WORD
		end

		local generation = floor(high / 8)

		return PREFIX[high % 8]
			.. string.format("%.0f", low)
			.. (generation ~= 0 and "," .. string.format("%.0f", generation + 1) or "")
	end)

	method("Destroy", function() end)

	method("Clear", function(mesh)
		growable(mesh)

		for kind = 1, 6 do
			mesh.stores[kind] = newStore()
		end

		table.clear(mesh.poses)
		table.clear(mesh.correctives)
	end)

	local function arity(name, n, wanted, signature)
		if n ~= wanted then
			plain(
				name .. ": expects " .. wanted .. (wanted == 1 and " argument (" or " arguments (") .. signature .. ")"
			)
		end
	end

	local function array(value, message)
		if type(value) ~= "table" then
			plain(message)
		end

		return value
	end

	local function numberAt(value, message)
		local n = (type(value) == "number" or type(value) == "string") and tonumber(value) or plain(message)
		return n == n and floor(n) or n
	end

	local function unsupported(name, enumName)
		plain(name .. ": Enum.MeshAttribute." .. enumName .. " is not supported")
	end

	local BATCH = { { "positions" }, { "normals" }, { "colors", "alphas" }, { "uvs" }, { "vertexIds" } }

	define("BatchAdd", function(mesh, colon, ...)
		local n = select("#", ...)

		if n < 2 then
			plain("BatchAdd: expects at least 2 arguments (attr, data)")
		end

		local attribute, data, extra = ...
		local kind, enumName = attributeEnum(attribute)
		growable(mesh)
		local prefix = "BatchAdd(Enum.MeshAttribute." .. enumName .. ", ...): "
		local names = BATCH[kind]

		if n ~= #names + 1 then
			plain(
				prefix
					.. "expects "
					.. #names
					.. (#names == 1 and " argument (" or " arguments (")
					.. table.concat(names, ", ")
					.. ")"
			)
		end

		array(data, prefix .. names[1] .. (kind == FACE and " must be a 2D array" or " must be an array"))
		local count = #data
		local ids = {}

		local function bad(index, wanted, value)
			error("\1invalid argument #" .. index .. " (" .. wanted .. " expected, got " .. typeof(value) .. ")", 0)
		end

		if kind == FACE then
			local all = {}

			for i = 1, count do
				local item = data[i]

				if type(item) ~= "table" then
					plain(prefix .. "element " .. i .. " must be an array of 3 or 4 vertex ids")
				end

				if #item ~= 3 and #item ~= 4 then
					plain(prefix .. "element " .. i .. " must have 3 or 4 vertex ids, got " .. #item)
				end

				all[i] = {}

				for j, id in ipairs(item) do
					all[i][j] = element(mesh, numberAt(id, "Invalid id"), VERTEX)
				end
			end

			ids = reserveFaces(mesh, count)
			local made = {}

			for i = 1, count do
				made[i] = insert(mesh, FACE, newFace(ids[i], #all[i]))
			end

			for sides = 3, 4 do
				for i = 1, count do
					if #all[i] == sides then
						openFace(mesh, made[i], all[i])
					end
				end
			end
		elseif kind == VERTEX then
			local made = {}

			for i = 1, count do
				made[i] = newVertex(mesh, vec(0, 0, 0))
				ids[i] = made[i].id
			end

			for i = 1, count do
				if typeof(data[i]) ~= "Vector3" then
					bad(-1, "Vector3", data[i])
				end

				made[i].position = data[i]
			end
		elseif kind == NORMAL or kind == UV then
			local made = {}

			for i = 1, count do
				made[i] = newAttribute(mesh, kind)
				ids[i] = made[i].id
			end

			local wanted = kind == NORMAL and "Vector3" or "Vector2"

			for i = 1, count do
				local value = data[i]

				if value ~= nil or kind == UV then
					if typeof(value) ~= wanted then
						bad(kind == NORMAL and -1 or 4, wanted, value)
					end

					made[i].value = value
				end
			end
		else
			array(extra, prefix .. "alphas must be an array")

			if #extra ~= count then
				plain(prefix .. "colors and alphas arrays must be the same length")
			end

			local made = {}

			for i = 1, count do
				made[i] = newAttribute(mesh, COLOR)
				ids[i] = made[i].id
			end

			for i = 1, count do
				if typeof(data[i]) ~= "Color3" then
					bad(5, "Color3", data[i])
				end

				made[i].value, made[i].alpha = rounded(data[i]), byte(tonumber(extra[i]) or 1)
			end
		end

		return ids
	end)

	method("BatchGetFaceAttributes", function(mesh, ...)
		local name = "BatchGetFaceAttributes"
		arity(name, select("#", ...), 2, "attr, faceIds")
		local attribute, ids = ...
		local kind, enumName = attributeEnum(attribute)

		if kind == FACE then
			unsupported(name, enumName)
		end

		array(ids, name .. ": ids must be an array")
		local field = kind == VERTEX and "v" or FIELD[kind]
		local out = {}

		for i = 1, #ids do
			local face = element(mesh, numberAt(ids[i], name .. ": id at index " .. i .. " is not a number"), FACE)
			out[i] = table.clone(face[field])
		end

		return out
	end)

	method("BatchGetVertexAttributes", function(mesh, ...)
		local name = "BatchGetVertexAttributes"
		arity(name, select("#", ...), 2, "attr, vertexIds")
		local attribute, ids = ...
		local kind, enumName = attributeEnum(attribute)

		if kind == VERTEX then
			unsupported(name, enumName)
		end

		array(ids, name .. ": ids must be an array")
		local out = {}

		for i = 1, #ids do
			local vertex = element(mesh, numberAt(ids[i], name .. ": id at index " .. i .. " is not a number"), VERTEX)
			out[i] = cornerList(vertex.corners, FIELD[kind])
		end

		return out
	end)

	method("BatchGetVertexFaceAttributes", function(mesh, ...)
		local name = "BatchGetVertexFaceAttributes"
		arity(name, select("#", ...), 3, "attr, vertexIds, faceIds")
		local attribute, vertexIds, faceIds = ...
		local kind, enumName = attributeEnum(attribute)

		if kind == VERTEX or kind == FACE then
			unsupported(name, enumName)
		end

		array(vertexIds, name .. ": vertexIds must be an array")
		array(faceIds, name .. ": faceIds must be an array")

		if #vertexIds ~= #faceIds then
			plain(name .. ": vertexIds and faceIds arrays must be the same length")
		end

		local out = {}

		for i = 1, #vertexIds do
			local v = numberAt(vertexIds[i], name .. ": vertexId at index " .. i .. " is not a number")
			local f = numberAt(faceIds[i], name .. ": faceId at index " .. i .. " is not a number")
			local vertex = element(mesh, v, VERTEX)
			local face = element(mesh, f, FACE)

			local ci = cornerOf(face, vertex.id)
				or plain(name .. ": vertexId not found on requested face at index " .. i)

			out[i] = face[FIELD[kind]][ci]
		end

		return out
	end)

	local function kindOfFirst(name, value, label, allowVertex)
		local number = numberAt(value, name .. ": " .. label .. " is not a number")
		local kind = floor(number / WORD) % 8

		if not (FIELD[kind] or (allowVertex and kind == VERTEX)) then
			plain(name .. ": unsupported attribute ID type" .. (allowVertex and "" or " " .. kind))
		end

		return kind
	end

	method("BatchSetVertexFaceAttributes", function(mesh, ...)
		local name = "BatchSetVertexFaceAttributes"
		arity(name, select("#", ...), 3, "vertexIds, faceIds, attributeIds")
		local vertexIds, faceIds, attributeIds = ...
		array(vertexIds, name .. ": vertexIds must be an array")

		if type(faceIds) ~= "table" or #faceIds ~= #vertexIds then
			plain(name .. ": faceIds must be an array the same size as vertexIds")
		end

		if type(attributeIds) ~= "table" or #attributeIds ~= #vertexIds then
			plain(name .. ": attributeIds must be an array the same size as vertexIds")
		end

		local kind

		for i = 1, #vertexIds do
			if i == 1 then
				kind = kindOfFirst(name, attributeIds[1], "attributeId at index 1")
			end

			local v = numberAt(vertexIds[i], name .. ": vertexId at index " .. i .. " is not a number")
			local f = numberAt(faceIds[i], name .. ": faceId at index " .. i .. " is not a number")
			local a = numberAt(attributeIds[i], name .. ": attributeId at index " .. i .. " is not a number")
			local vertex = element(mesh, v, VERTEX)
			local face = element(mesh, f, FACE)

			local ci = cornerOf(face, vertex.id)
				or plain(name .. ": vertexId not found on requested face at index " .. i)

			setCorner(mesh, face, ci, kind, element(mesh, a, kind).id)
		end
	end)

	method("BatchSetFaceAttributes", function(mesh, ...)
		local name = "BatchSetFaceAttributes"
		arity(name, select("#", ...), 2, "faceIds, attributeIdArrays")
		local faceIds, arrays = ...
		array(faceIds, name .. ": faceIds must be an array")
		array(arrays, name .. ": attributeIdArrays must be an array of arrays")

		if #faceIds ~= #arrays then
			plain(name .. ": faceIds and attributeIdArrays must be the same length")
		end

		local kind

		for i = 1, #faceIds do
			local face =
				element(mesh, numberAt(faceIds[i], name .. ": faceId at index " .. i .. " is not a number"), FACE)

			local ids = arrays[i]

			if type(ids) ~= "table" then
				plain(name .. ": element " .. i .. " of attributeIdArrays is not an array")
			end

			if #ids ~= #face.v then
				plain(
					name
						.. ": inner array at index "
						.. i
						.. " has "
						.. #ids
						.. " elements but face has "
						.. #face.v
						.. " corners"
				)
			end

			local vertices = {}

			for ci = 1, #ids do
				local label = "attributeId at face " .. i .. " corner " .. ci

				if not kind then
					kind = kindOfFirst(name, ids[ci], label, true)
				end

				local number = numberAt(ids[ci], name .. ": " .. label .. " is not a number")

				if kind == VERTEX then
					vertices[ci] = element(mesh, number, VERTEX)
				else
					setCorner(mesh, face, ci, kind, element(mesh, number, kind).id)
				end
			end

			if kind == VERTEX then
				setFaceVertices(mesh, face, vertices)
			end
		end
	end)

	method("BatchRemove", function(mesh, ...)
		growable(mesh)
		local name = "BatchRemove"
		arity(name, select("#", ...), 1, "faceIds")
		local ids = array((...), name .. ": faceIds must be an array")
		local doomed, seen = {}, {}

		for i = 1, #ids do
			local number = (type(ids[i]) == "number" or type(ids[i]) == "string") and tonumber(ids[i])

			if not number then
				wrongKind(FACE, NOT_ID)
			end

			local id = round(number)
			local kind = floor(id / WORD) % 8

			if id == 0 or kind == 0 then
				wrongKind(FACE, NOT_ID)
			elseif kind ~= FACE then
				wrongKind(FACE, (KIND[kind] or "Unknown") .. " id")
			end

			local face = find(mesh, id) or plain("Invalid faceId")

			if not seen[face] then
				seen[face] = true
				table.insert(doomed, face)
			end
		end

		local list = everyFace(mesh)
		local at = {}

		for _, face in ipairs(doomed) do
			at[face] = table.find(list, face)
		end

		table.sort(doomed, function(a, b)
			return at[a] > at[b]
		end)

		for _, face in ipairs(doomed) do
			removeFace(mesh, face)
		end
	end)

	local function boneName(mesh, value, own)
		value = value:match("^[^%z]*")

		if value == "" then
			plain("EditableMesh Error: Bone name missing")
		end

		if #value > 100 then
			plain("EditableMesh Error: Bone name too long")
		end

		for _, bone in ipairs(mesh.stores[BONE].list) do
			if bone ~= own and bone.name == value then
				plain("EditableMesh Error: Bone name already exists in the mesh")
			end
		end

		return value
	end

	method("AddBone", function(mesh, properties)
		growable(mesh)

		if properties == nil then
			missing(1)
		end

		if type(properties) ~= "table" or #properties > 0 then
			plain("Unable to cast " .. castName(properties) .. " to Dictionary")
		end

		for key in pairs(properties) do
			if key ~= "Name" and key ~= "CFrame" and key ~= "Virtual" then
				plain("Unexpected entry in table: " .. tostring(key))
			end
		end

		for _, key in ipairs({ "Name", "Virtual", "CFrame" }) do
			if properties[key] == nil then
				plain("Missing bone " .. key .. " value")
			end
		end

		if
			type(properties.Name) ~= "string"
			or type(properties.Virtual) ~= "boolean"
			or typeof(properties.CFrame) ~= "CFrame"
		then
			plain("Variant cast failed")
		end

		local name = boneName(mesh, properties.Name)
		return make(mesh, BONE, { name = name, cframe = properties.CFrame, virtual = properties.Virtual, parent = 0 }).id
	end)

	local function dropFromPoses(mesh, id)
		for _, pose in pairs(mesh.poses) do
			pose[id] = nil
		end

		for _, entry in ipairs(mesh.correctives) do
			entry.pose[id] = nil
		end
	end

	method("RemoveBone", function(mesh, value)
		growable(mesh)
		local bone = element(mesh, int64(value, 1), BONE)
		local id = bone.id
		local slot = release(mesh, BONE, bone)
		table.insert(mesh.stores[BONE].free, slot)

		for _, other in ipairs(mesh.stores[BONE].list) do
			if other.parent == id then
				other.parent = 0
			end
		end

		for _, vertex in ipairs(mesh.stores[VERTEX].list) do
			local index = table.find(vertex.bones, id)

			if index then
				table.remove(vertex.bones, index)
				table.remove(vertex.weights, index)
			end
		end

		dropFromPoses(mesh, id)
	end)

	method("GetBoneByName", function(mesh, name)
		name = text(name, 1)

		for _, bone in ipairs(mesh.stores[BONE].list) do
			if bone.name == name then
				return bone.id
			end
		end

		plain('No bone named "' .. name .. '"')
	end)

	for name, field in pairs({
		GetBoneName = "name",
		GetBoneIsVirtual = "virtual",
		GetBoneParent = "parent",
		GetBoneCFrame = "cframe",
	}) do
		reflected(name, BONE, function(_, bone)
			return bone[field]
		end)
	end

	method("SetBoneName", function(mesh, id, name)
		name = text(name, 2)
		local bone = element(mesh, int64(id, 1), BONE)
		bone.name = boneName(mesh, name, bone)
	end)

	method("SetBoneIsVirtual", function(mesh, id, value)
		value = boolean(value, 2)
		local bone = element(mesh, int64(id, 1), BONE)
		bone.virtual = value

		if not value then
			dropFromPoses(mesh, bone.id)
		end
	end)

	method("SetBoneCFrame", function(mesh, id, value)
		value = typed(value, 2, "CFrame", "CoordinateFrame")
		element(mesh, int64(id, 1), BONE).cframe = value
	end)

	method("SetBoneParent", function(mesh, id, parentValue)
		parentValue = int64(parentValue, 2)
		local bone = element(mesh, int64(id, 1), BONE)

		if parentValue == 0 then
			bone.parent = 0
			return
		end

		local parent = element(mesh, parentValue, BONE)
		local walk = parent

		while walk do
			if walk == bone then
				plain("EditableMesh Error: Invalid bone parent")
			end

			walk = walk.parent ~= 0 and find(mesh, walk.parent) or nil
		end

		bone.parent = parent.id
	end)

	reflected("GetVertexBones", VERTEX, function(_, vertex)
		return table.clone(vertex.bones)
	end)

	reflected("GetVertexBoneWeights", VERTEX, function(_, vertex)
		return table.clone(vertex.weights)
	end)

	reflected("SetVertexBones", VERTEX, function(mesh, vertex, ids)
		array(ids, "Unable to cast " .. castName(ids) .. " to Array")
		local out = {}

		for i, id in ipairs(ids) do
			out[i] = element(mesh, tonumber(id) or plain("Variant cast failed"), BONE).id
		end

		vertex.bones = out

		for i = 1, #out do
			vertex.weights[i] = vertex.weights[i] or 0
		end

		for i = #vertex.weights, #out + 1, -1 do
			vertex.weights[i] = nil
		end
	end)

	reflected("SetVertexBoneWeights", VERTEX, function(_, vertex, weights)
		array(weights, "Unable to cast " .. castName(weights) .. " to Array")
		local out = {}

		for i, weight in ipairs(weights) do
			out[i] = byte(tonumber(weight) or plain("Variant cast failed"))
		end

		vertex.weights = out
	end)

	local function facs(value, index)
		if value == nil then
			missing(index)
		end

		local items = D.Enum.FacsActionUnit
		local found

		if typeof(value) == "EnumItem" then
			found = tostring(value.EnumType) == "FacsActionUnit" and value
		elseif type(value) == "string" then
			found = items:FromName(value)
		elseif type(value) == "number" then
			found = items:FromValue(value)
		end

		return found or plain("Unable to cast " .. castName(value) .. " to FacsActionUnit")
	end

	local function boneIds(ids)
		if ids == nil then
			missing(2)
		end

		if type(ids) ~= "table" then
			plain("Unable to cast " .. castName(ids) .. " to Array")
		end

		return ids
	end

	local function poseOf(mesh, ids, frames)
		boneIds(ids)
		boneIds(frames)

		if #ids ~= #frames then
			plain("boneIds and cframes size mismatch (" .. #ids .. " and " .. #frames .. ")")
		end

		local bones = {}

		for i, id in ipairs(ids) do
			if type(id) ~= "number" then
				plain("Variant cast failed")
			end

			bones[i] = element(mesh, id, BONE)
		end

		for _, bone in ipairs(bones) do
			if not bone.virtual then
				plain(
					string.format(
						'Only virtual bones can be used in Facs Poses, unable to use bone "%s", id %.0f',
						bone.name,
						bone.id
					)
				)
			end
		end

		local pose = {}

		for i, bone in ipairs(bones) do
			if typeof(frames[i]) ~= "CFrame" then
				plain("Variant cast failed")
			end

			pose[bone.id] = pose[bone.id] and pose[bone.id] * frames[i] or frames[i]
		end

		for id, frame in pairs(pose) do
			if frame == D.CFrame.identity then
				pose[id] = nil
			end
		end

		return pose
	end

	local function answer(pose)
		local ids, frames = {}, {}

		for id in pairs(pose or {}) do
			table.insert(ids, id)
		end

		table.sort(ids)

		for i, id in ipairs(ids) do
			frames[i] = pose[id]
		end

		return ids, frames
	end

	method("SetFacsPose", function(mesh, unitValue, ids, frames)
		growable(mesh)
		local action = facs(unitValue, 1)
		mesh.poses[action.Value] = poseOf(mesh, ids, frames)
	end)

	method("SetFacsBonePose", function(mesh, unitValue, id, frame)
		growable(mesh)
		frame = typed(frame, 3, "CFrame", "CoordinateFrame")
		id = int64(id, 2)
		local action = facs(unitValue, 1)
		local given = poseOf(mesh, { id }, { frame })
		local pose = mesh.poses[action.Value] or {}
		pose[id] = given[id]
		mesh.poses[action.Value] = pose
	end)

	method("GetFacsPose", function(mesh, unitValue)
		return answer(mesh.poses[facs(unitValue, 1).Value])
	end)

	method("GetFacsPoses", function(mesh)
		local values = {}

		for value, pose in pairs(mesh.poses) do
			if next(pose) then
				table.insert(values, value)
			end
		end

		table.sort(values)
		local out = {}

		for i, value in ipairs(values) do
			out[i] = D.Enum.FacsActionUnit:FromValue(value)
		end

		return out
	end)

	local function corrective(list)
		if list == nil then
			missing(1)
		end

		boneIds(list)

		if #list < 2 or #list > 3 then
			plain("Correctives must have 2 or 3 FACS controls")
		end

		local values, seen = {}, {}

		for i, item in ipairs(list) do
			local value = facs(item, 1).Value

			if seen[value] then
				plain("Unable to use actions together in a corrective")
			end

			seen[value] = true
			values[i] = value
		end

		table.sort(values)
		return values, table.concat(values, ",")
	end

	method("SetFacsCorrectivePose", function(mesh, actions, ids, frames)
		growable(mesh)
		local values, key = corrective(actions)
		local pose = poseOf(mesh, ids, frames)

		for _, entry in ipairs(mesh.correctives) do
			if entry.key == key then
				entry.pose = pose
				return
			end
		end

		table.insert(mesh.correctives, { key = key, values = values, pose = pose })
	end)

	method("GetFacsCorrectivePose", function(mesh, actions)
		local _, key = corrective(actions)

		for _, entry in ipairs(mesh.correctives) do
			if entry.key == key then
				return answer(entry.pose)
			end
		end

		return {}, {}
	end)

	method("GetFacsCorrectivePoses", function(mesh)
		local out = {}

		for _, entry in ipairs(mesh.correctives) do
			if next(entry.pose) then
				local units = {}

				for i, value in ipairs(entry.values) do
					units[i] = D.Enum.FacsActionUnit:FromValue(value)
				end

				table.insert(out, units)
			end
		end

		return out
	end)

	define("IsA", function(_, _, class)
		return class == "EditableMesh" or class == "Object"
	end)

	meta.__index = function(self, key)
		local mesh = meshes[self]

		if key == "FixedSize" then
			return mesh.fixed
		elseif key == "ClassName" or key == "Name" then
			return "EditableMesh"
		elseif bound[key] then
			return bound[key]
		end

		return plain(tostring(key) .. " is not a valid member of EditableMesh")
	end

	meta.__newindex = function(_, key)
		if key == "FixedSize" then
			plain("The current thread cannot write 'FixedSize' (lacking capability RobloxEngine)")
		end

		plain(tostring(key) .. " is not a valid member of EditableMesh")
	end

	meta.__tostring = function()
		return "EditableMesh"
	end

	D.seal(meta)

	table.insert(I.onCreate, function(instance)
		if nodes[instance].ClassName == "MeshPart" then
			nodes[instance].props.MeshSize = D.Vector3.zero
		end
	end)

	local function meshOf(content)
		local object = typeof(content) == "Content" and (content.Object or D.contentPayload(content))
		return object and meshes[object] or nil
	end

	local function wait()
		if not coroutine.isyieldable() then
			error("thread is not yieldable", 0)
		end

		local thread = coroutine.running()

		R.after(0, function()
			R.resume(thread)
		end)

		coroutine.yield()
	end

	api.security.MeshPart = api.security.MeshPart or {}

	for _, name in ipairs({ "MeshId", "MeshContent", "JointOffset", "HasJointOffset", "HasSkinnedMesh" }) do
		api.security.MeshPart[name] = { read = "", write = "NotAccessible" }
	end

	function methods.CreateEditableMesh()
		return newMesh(false).object
	end

	function methods.CreateEditableMeshAsync(_, content, options)
		if content == nil then
			plain("Argument 1 missing or nil")
		elseif type(content) ~= "string" and typeof(content) ~= "Content" then
			plain("Unable to cast " .. I.arguments.castName(content) .. " to Content")
		end

		local fixed = true

		if type(options) == "table" and options.FixedSize ~= nil then
			fixed = options.FixedSize and true or false
		end

		local source = meshOf(content)

		if source then
			return copy(source, fixed).object
		end

		local uri = type(content) == "string" and content or content.Uri or ""

		if not uri:match("^%l+://") then
			plain("Failed to load mesh " .. uri)
		end

		R.emit("unimplemented mesh asset " .. uri)
		return newMesh(fixed).object
	end

	local function meshSize(mesh)
		local low, high = bounds(mesh)
		local size = high - low

		return vec(max(size.X, 0.001), max(size.Y, 0.001), max(size.Z, 0.001))
	end

	function methods.CreateMeshPartAsync(_, content)
		local made = meshOf(content)

		if made then
			local low, high = bounds(made)
			local size = high - low

			if size.X > 2048 or size.Y > 2048 or size.Z > 2048 then
				plain("Mesh extents size too large. Maximum is (2048, 2048, 2048).")
			end
		end

		local uri = type(content) == "string" and content or typeof(content) == "Content" and content.Uri or nil

		if not made and uri and uri ~= "" and not uri:match("^%l+://") then
			plain("Failed to load mesh asset.")
		end

		wait()
		local part = I.create("MeshPart", "MeshPart")
		local source = meshOf(content)

		if source then
			local size = meshSize(source)
			part.Size = size
			I.store(part, "MeshSize", size)
			I.store(part, "HasSkinnedMesh", #source.stores[BONE].list > 0)
		end

		I.store(part, "MeshContent", type(content) == "string" and D.Content.fromUri(content) or content)
		return part
	end

	function methods.CreateDataModelContentAsync(_, content)
		local object = typeof(content) == "Content" and content.Object

		if not object then
			plain("The input content type is not supported by AssetService::CreateDataModelContentAsync yet!")
		end

		local source = meshes[object]

		if source then
			if source.stores[FACE].top == 0 then
				plain("Error creating FileMeshData: Empty Result")
			end

			object = snapshot(source).object
		end

		wait()
		return D.enum("CreateContentResult", "Success"), D.opaqueContent(object)
	end

	function methods.ApplyMesh(self, other)
		if other == nil or typeof(other) ~= "Instance" or nodes[other].ClassName ~= "MeshPart" then
			plain("ApplyMesh requires an MeshPart object")
		end

		for _, key in ipairs({ "MeshSize", "HasSkinnedMesh", "MeshContent" }) do
			local value = (other :: any)[key]
			I.store(self, key, value)
		end
	end
end