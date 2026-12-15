return function(D, I, api, R)
	local f32 = D.f32
	local nodes, methods, raw, store, derive = I.nodes, I.methods, I.raw, I.store, I.derive
	local S = D.Enum.HumanoidStateType

	local function item(name)
		return S[name]
	end

	local None, Running, RunningNoPhysics, StrafingNoPhysics =
		item("None"), item("Running"), item("RunningNoPhysics"), item("StrafingNoPhysics")

	local Dead, Seated, PlatformStanding, FallingDown =
		item("Dead"), item("Seated"), item("PlatformStanding"), item("FallingDown")

	local Jumping, Freefall, Landed, GettingUp = item("Jumping"), item("Freefall"), item("Landed"), item("GettingUp")

	local humanoids = setmetatable({}, { __mode = "k" })
	local order = 0

	local function plain(message)
		error(message, 0)
	end

	local function info(self)
		local node = nodes[self]
		local st = node.hs

		if not st then
			order += 1
			st = { order = order, disabled = {} }
			node.hs = st
			humanoids[self] = st
		end

		return st
	end

	I.onCreate[#I.onCreate + 1] = function(self, class)
		if nodes[self].info.isa.Humanoid then
			info(self)
		end
	end

	local function simulated(self)
		local above = nodes[self].Parent

		while above do
			local node = nodes[above]

			if node.ClassName == "Workspace" then
				return true
			end

			if node.info.isa.WorldRoot then
				return false
			end

			above = node.Parent
		end

		return false
	end

	local function rigType(self)
		local rig = raw(self, "RigType")
		return rig and rig.Name or "R6"
	end

	local function namedPart(parent, name)
		if not parent then
			return nil
		end

		for _, child in ipairs(nodes[parent].children) do
			local node = nodes[child]

			if node.Name == name and node.info.isa.BasePart then
				return child
			end
		end

		return nil
	end

	local function rootOf(self)
		local parent = nodes[self].Parent

		return namedPart(parent, "HumanoidRootPart")
			or namedPart(parent, rigType(self) == "R15" and "UpperTorso" or "Torso")
	end

	derive("Humanoid", "RootPart", rootOf)

	local function enabled(st, state)
		return st.disabled[state] ~= true
	end

	local function grounded(part)
		return part ~= nil and methods.IsGrounded(part) == true
	end

	local function announce(self, state, on)
		local name = state.Name

		if name == "Running" or name == "RunningNoPhysics" or name == "StrafingNoPhysics" then
			I.raise(self, "Running", 0)
		elseif name == "Dead" then
			I.raise(self, "Died")
		elseif name == "Seated" then
			I.raise(self, "Seated", on, on and raw(self, "SeatPart") or nil)
		elseif name == "Physics" or name == "Ragdoll" then
			I.raise(self, "Ragdoll", on)
		elseif name == "Freefall" then
			I.raise(self, "FreeFalling", on)
		elseif name == "Climbing" or name == "Swimming" then
			I.raise(self, name, 0)
		elseif name == "FallingDown" or name == "GettingUp" or name == "Jumping" or name == "PlatformStanding" then
			I.raise(self, name, on)
		end
	end

	local lists = setmetatable({}, { __mode = "k" })
	local frameJoints

	local function jointsOf(part)
		if not frameJoints then
			return methods.GetJoints(part)
		end

		return frameJoints[part] or {}
	end

	local function drop(list, joint)
		if not list then
			return
		end

		local at = table.find(list, joint)

		if at then
			list[at] = list[#list]
			list[#list] = nil
		end
	end

	local function partsOf(model)
		local out = {}

		if not model then
			return out
		end

		for _, other in ipairs(I.walk(model, {})) do
			if nodes[other].info.isa.BasePart then
				out[#out + 1] = other
			end
		end

		return out
	end

	local function sync(parts)
		for _, part in ipairs(parts) do
			local current = jointsOf(part)
			local present = {}

			for _, joint in ipairs(current) do
				present[joint] = true
			end

			local list = lists[part] or {}
			local i = 1

			while i <= #list do
				if present[list[i]] then
					i += 1
				else
					list[i] = list[#list]
					list[#list] = nil
				end
			end

			local had = {}

			for _, joint in ipairs(list) do
				had[joint] = true
			end

			for _, joint in ipairs(current) do
				if not had[joint] then
					list[#list + 1] = joint
				end
			end

			lists[part] = list
		end
	end

	local function partOf(joint, key)
		local value = nodes[joint].props[key]
		return value ~= nodes[joint] and nodes[value] and value or nil
	end

	local function breakJoints(self)
		local parts = partsOf(nodes[self].Parent)
		sync(parts)
		frameJoints = nil

		for _, part in ipairs(parts) do
			for _, joint in ipairs(table.clone(lists[part] or {})) do
				for _, key in ipairs({ "Part0", "Part1" }) do
					local other = partOf(joint, key)

					if other then
						drop(lists[other], joint)
					end
				end

				drop(lists[part], joint)
				joint.Parent = nil
			end
		end
	end

	local function setFlag(self, key, value)
		if raw(self, key) ~= value then
			store(self, key, value)
		end
	end

	function I.walking(self)
		local st = info(self)
		local direction = raw(self, "MoveDirection")

		return st.walked == true or (direction ~= nil and direction.Magnitude > 0)
	end

	function I.holdsStill(self)
		return info(self).state == Seated
	end

	function I.supported(self, supported)
		local st = info(self)

		if supported then
			st.airborne = nil
		elseif st.supported ~= false then
			st.airborne = R.clock()
		end

		st.supported = supported
	end

	local function launch(self)
		local root = rootOf(self)

		if not root or not R.simulate then
			return
		end

		local gravity = I.service("Workspace").Gravity
		local speed

		if raw(self, "UseJumpPower") == false then
			speed = math.sqrt(2 * gravity * math.max(raw(self, "JumpHeight") or 7.2, 0))
		else
			speed = raw(self, "JumpPower") or 50
		end

		local old = nodes[root].props.AssemblyLinearVelocity or D.v3(0, 0, 0)
		nodes[root].props.AssemblyLinearVelocity = D.v3(old.X, speed, old.Z)
		info(self).supported = false
		info(self).airborne = R.clock()
	end

	local stood

	local function transition(self, st, from, to, quiet)
		if to == Dead and not quiet and st.keepJoints then
			quiet = true
		end

		st.state = to
		st.since = R.clock()

		if to == Jumping then
			launch(self)
		end

		if from == Seated then
			stood(self)
			setFlag(self, "Sit", false)
		elseif from == PlatformStanding then
			setFlag(self, "PlatformStand", false)
		end

		if to == Dead and not quiet and raw(self, "BreakJointsOnDeath") ~= false then
			breakJoints(self)
		end

		announce(self, from, false)
		announce(self, to, true)
		I.raise(self, "StateChanged", from, to)

		if to == Dead and I.onDied then
			I.onDied(self)
		end
	end

	local function stand(self)
		local st = info(self)
		local seat, weld = st.seat, st.seatWeld

		if not seat then
			return
		end

		st.seat, st.seatWeld = nil, nil

		if weld and not nodes[weld].locked then
			methods.Destroy(weld)
			local model = nodes[self].Parent

			if model and nodes[model].info.isa.Model and raw(self, "Health") > 0 then
				I.moveTogether(partsOf(model), D.CFrame.new(0, 1.5, 0))
			end
		end

		store(self, "SeatPart", nil)

		if nodes[seat] and not nodes[seat].locked then
			store(seat, "Occupant", nil)
		end
	end

	local function sit(seat, self)
		local st, root = info(self), rootOf(self)

		if
			st.seat
			or not root
			or st.state == Dead
			or raw(seat, "Disabled") == true
			or raw(seat, "Occupant")
			or not enabled(st, Seated)
		then
			return
		end

		local seatFrame = raw(seat, "CFrame") or D.CFrame.new()
		local c0 = D.CFrame.new(0, raw(seat, "Size").Y / 2, 0)
		local c1 = D.CFrame.new(0, -1.5, 0)
		local model = nodes[self].Parent

		if model and nodes[model].info.isa.Model then
			I.moveTogether(partsOf(model), seatFrame * c0 * c1:Inverse() * root.CFrame:Inverse())
		end

		local weld = I.create("Weld", "SeatWeld", nil)
		I.set(weld, { C0 = c0, C1 = c1 })
		weld.Part0 = seat
		weld.Part1 = root
		weld.Parent = seat
		st.seat, st.seatWeld, st.lastSeat = seat, weld, seat
		store(self, "SeatPart", seat)
		store(seat, "Occupant", self)
		setFlag(self, "Sit", true)
	end

	function methods.Sit(seat, self)
		if self == nil then
			plain("Argument 1 missing or nil")
		end

		if typeof(self) ~= "Instance" or not nodes[self].info.isa.Humanoid then
			plain("Unable to cast value to Object")
		end

		sit(seat, self)
	end

	function I.touchedSeat(self, part)
		local st = info(self)

		if part == st.lastSeat then
			return
		end

		st.lastSeat = part

		if part then
			local isa = nodes[part].info.isa

			if (isa.Seat or isa.VehicleSeat) and st.state ~= Jumping then
				sit(part, self)
			end
		end
	end

	stood = stand

	local function manual(self)
		return raw(self, "EvaluateStateMachine") == false
	end

	function methods.GetState(self)
		local st = info(self)

		if manual(self) then
			return st.manual or (simulated(self) and FallingDown or None)
		end

		if not simulated(self) then
			return None
		end

		return st.state or Running
	end

	methods.getState = methods.GetState

	local function castState(value, index)
		local t = typeof(value)

		if value == nil then
			plain("Argument " .. index .. " missing or nil")
		elseif t == "EnumItem" then
			if value.EnumType == S then
				return value
			end
		elseif t == "number" then
			local found = value == value and S:FromValue(value >= 0 and math.floor(value) or -math.floor(-value))

			if found then
				return found
			end
		elseif t == "string" then
			return S:FromName(value) or None
		end

		plain("Unable to cast " .. I.arguments.castName(value) .. " to HumanoidStateType")
	end

	local function castBool(value)
		if type(value) == "number" then
			return value ~= 0
		elseif type(value) == "string" then
			return value:lower() == "true"
		end

		return value == true
	end

	for _, name in ipairs({ "ChangeState", "SetStateEnabled", "GetStateEnabled" }) do
		local spec = api.signatures.Humanoid and api.signatures.Humanoid[name]

		if spec and spec.params[1] then
			spec.params[1].kind = "~state"
		end
	end

	function methods.ChangeState(self, ...)
		local want = select("#", ...) > 0 and (...) ~= nil and castState((...), 1) or None
		local st = info(self)

		if manual(self) then
			if want == None then
				return
			end

			local from = st.manual or Running

			if want ~= from then
				st.manual = want
				announce(self, from, false)
				announce(self, want, true)
				I.raise(self, "StateChanged", from, want)
			end

			return
		end

		if not simulated(self) or not rootOf(self) then
			return
		end

		st.pending = want
	end

	methods.changeState = methods.ChangeState

	function methods.SetStateEnabled(self, state, on)
		state = castState(state, 1)
		on = castBool(on)

		if state == None then
			return
		end

		local st = info(self)
		st.disabled[state] = not on or nil
		I.raise(self, "StateEnabledChanged", state, on)
	end

	function methods.GetStateEnabled(self, ...)
		local state = castState((...), 1)
		return enabled(info(self), state)
	end

	derive("Humanoid", "EvaluateStateMachine", function(self)
		return raw(self, "EvaluateStateMachine")
	end, function(self, _, value)
		if value then
			info(self).manual = nil
		end

		store(self, "EvaluateStateMachine", value)
	end)

	local function setHealth(self, health)
		local old = raw(self, "Health")

		if health == old then
			return
		end

		store(self, "Health", health)

		if health > 0 then
			info(self).alive = true
		elseif not (old <= 0) then
			info(self).dropped = true
		end

		I.raise(self, "HealthChanged", health)
	end

	function I.kill(self)
		setHealth(self, 0)
	end

	derive("Humanoid", "Health", function(self)
		return raw(self, "Health")
	end, function(self, _, value)
		local limit = raw(self, "MaxHealth")
		local health = value

		if health > limit then
			health = limit
		elseif health < 0 then
			health = 0
		end

		setHealth(self, f32(health))
	end)

	function methods.TakeDamage(self, amount)
		amount = type(amount) == "boolean" and (amount and 1 or 0) or tonumber(amount) or 0
		local above = rootOf(self)
		local workspace = I.service("Workspace")

		while above and above ~= workspace do
			for _, child in ipairs(nodes[above].children) do
				if nodes[child].ClassName == "ForceField" then
					return
				end
			end

			above = nodes[above].Parent
		end

		setHealth(self, f32(raw(self, "Health") - amount))
	end

	methods.takeDamage = methods.TakeDamage

	local function neckOf(self)
		local model = nodes[self].Parent
		local torso = namedPart(model, rigType(self) == "R15" and "UpperTorso" or "Torso")
		local head = namedPart(model, "Head")

		if not torso or not head then
			return nil
		end

		for _, joint in ipairs(jointsOf(torso)) do
			local a, b = partOf(joint, "Part0"), partOf(joint, "Part1")

			if (a == torso and b == head) or (a == head and b == torso) then
				return joint
			end
		end

		return nil
	end

	local function airtime(self)
		local gravity = I.service("Workspace").Gravity
		local speed

		if raw(self, "UseJumpPower") == false then
			speed = math.sqrt(2 * gravity * math.max(raw(self, "JumpHeight") or 7.2, 0))
		else
			speed = raw(self, "JumpPower") or 50
		end

		return gravity > 0 and 2 * speed / gravity or 1
	end

	local function shouldDie(self, st)
		if st.state == Dead or not enabled(st, Dead) then
			return false
		end

		local health = raw(self, "Health")
		return st.alive == true and health <= 0
	end

	local function fromSeatOrStand(self, st, state, pinned)
		local sit, stand = raw(self, "Sit") == true, raw(self, "PlatformStand") == true

		if
			state == Running
			or state == RunningNoPhysics
			or state == StrafingNoPhysics
			or state == FallingDown
			or state == Landed
		then
			if sit and enabled(st, Seated) then
				return Seated
			elseif stand and enabled(st, PlatformStanding) then
				return PlatformStanding
			end
		elseif state == PlatformStanding then
			if sit and enabled(st, Seated) then
				return Seated
			elseif not stand and not pinned then
				return Running
			end
		elseif state == Seated and not pinned then
			if stand and enabled(st, PlatformStanding) then
				return PlatformStanding
			elseif not sit then
				return Running
			end
		end

		return nil
	end

	local function birth(self, st, root)
		st.born = true
		st.pinned = grounded(root)
		local want = st.pending
		st.pending = nil
		st.hadNeck = neckOf(self) ~= nil

		if raw(self, "Health") > 0 then
			st.alive = true
		end

		st.dropped = nil

		if want and want ~= None and not st.pinned then
			if want == RunningNoPhysics or want == StrafingNoPhysics then
				want = Running
			end

			if want ~= Running then
				transition(self, st, Running, want)
				return
			end
		end

		if not st.pinned and shouldDie(self, st) then
			transition(self, st, Running, Dead, true)
			return
		end

		local seat = fromSeatOrStand(self, st, Running, st.pinned)

		if seat then
			transition(self, st, Running, seat)
		elseif st.pinned and enabled(st, FallingDown) then
			transition(self, st, Running, FallingDown)
		else
			transition(self, st, RunningNoPhysics, Running)
		end
	end

	local function inWorkspace(part)
		local above = part

		while above do
			if nodes[above].ClassName == "Workspace" then
				return true
			end

			above = nodes[above].Parent
		end

		return false
	end

	local function walkVelocity(self, velocity)
		local root = rootOf(self)

		if root then
			local old = nodes[root].props.AssemblyLinearVelocity
			nodes[root].props.AssemblyLinearVelocity = D.v3(velocity.X, old and old.Y or 0, velocity.Z)
		end
	end

	local function finish(self, st, reached)
		st.walk = nil

		if raw(self, "MoveDirection") ~= D.v3(0, 0, 0) and st.walked then
			store(self, "MoveDirection", D.v3(0, 0, 0))
		end

		if st.walked then
			st.walked = nil
			walkVelocity(self, D.v3(0, 0, 0))
			I.raise(self, "Running", 0)
		end

		I.raise(self, "MoveToFinished", reached)
	end

	local engineMove = false

	local function walkStep(self, st, root, dt)
		local w = st.walk

		if not w then
			local direction = raw(self, "MoveDirection")

			if
				root
				and direction
				and direction.Magnitude > 0
				and not grounded(root)
				and st.state ~= Dead
				and st.born
			then
				local speed = raw(self, "WalkSpeed") or 16
				engineMove = true
				local offset = D.v3(direction.X, 0, direction.Z) * (speed * dt)

				if I.walkOffset then
					offset = I.walkOffset(self, root, offset)
				end

				I.setFrame(root, root.CFrame + offset)
				engineMove = false
			end

			return
		end

		if not root then
			if w.root then
				finish(self, st, true)
			end

			return
		end

		w.root = root
		local goal = raw(self, "WalkToPoint")
		local part = raw(self, "WalkToPart")

		if part and nodes[part] then
			if not inWorkspace(part) then
				finish(self, st, true)
				return
			end

			goal = part.CFrame * goal
		end

		local at = root.Position
		local dx, dz = goal.X - at.X, goal.Z - at.Z
		local distance = math.sqrt(dx * dx + dz * dz)

		if distance < 1 then
			finish(self, st, true)
			return
		end

		w.time += dt

		if w.time >= 8 - 1e-9 then
			finish(self, st, false)
			return
		end

		local speed = raw(self, "WalkSpeed") or 16

		if distance == distance and speed > 0 and not grounded(root) and st.state ~= Dead then
			local stride = math.min(speed * dt, distance)
			local direction = D.v3(dx / distance, 0, dz / distance)

			if raw(self, "MoveDirection") ~= direction then
				store(self, "MoveDirection", direction)
			end

			if not st.walked then
				st.walked = true
				I.raise(self, "Running", speed)
			end

			walkVelocity(self, direction * speed)
			engineMove = true
			local offset = direction * stride

			if I.walkOffset then
				offset = I.walkOffset(self, root, offset)
			end

			I.setFrame(root, root.CFrame + offset)
			engineMove = false
		end
	end

	I.onPartMoved[#I.onPartMoved + 1] = function(part)
		if engineMove then
			return
		end

		local parent = nodes[part].Parent

		if not parent then
			return
		end

		for _, child in ipairs(nodes[parent].children) do
			local st = nodes[child].hs

			if st and st.walk and rootOf(child) == part then
				finish(child, st, false)
			end
		end
	end

	local behaviourMoveTo = methods.MoveTo

	function methods.MoveTo(self, point, part)
		if not nodes[self].info.isa.Humanoid then
			return behaviourMoveTo(self, point, part)
		end

		local base = part ~= nil and nodes[part] and nodes[part].info.isa.BasePart and part or nil
		store(self, "WalkToPart", base)
		nodes[self].props.WalkToPoint = base and base.CFrame:PointToObjectSpace(point) or point
		I.changed(self, "WalkToPoint", nodes[self].props.WalkToPoint)
		info(self).walk = { time = 0 }
	end

	methods.moveTo = methods.MoveTo

	derive("Humanoid", "WalkToPoint", function(self)
		return raw(self, "WalkToPoint")
	end, function(self, _, value)
		if raw(self, "WalkToPoint") == value then
			return
		end

		store(self, "WalkToPoint", value)
		info(self).walk = { time = 0 }
	end)

	local function stepOne(self, st, dt)
		local root = rootOf(self)
		walkStep(self, st, root, dt)

		if manual(self) or not root then
			return
		end

		if not st.born then
			birth(self, st, root)
			return
		end

		local pinned = st.pinned and grounded(root)
		local state = st.state or Running
		local want = st.pending
		st.pending = nil

		if want and not pinned and want ~= None then
			if want == RunningNoPhysics or want == StrafingNoPhysics then
				want = Running
			end

			if want ~= state then
				transition(self, st, state, want)
				return
			end
		end

		local dropped = st.dropped
		st.dropped = nil

		if not pinned then
			local neck = neckOf(self)
			local lostNeck = false

			if neck then
				st.hadNeck = true
			elseif st.hadNeck then
				st.hadNeck = false
				lostNeck = raw(self, "RequiresNeck") ~= false
			end

			if lostNeck and state ~= Dead and enabled(st, Dead) then
				transition(self, st, state, Dead)
				return
			elseif shouldDie(self, st) then
				st.keepJoints = not dropped
				transition(self, st, state, Dead)
				st.keepJoints = nil

				return
			end
		end

		if want and want ~= None then
			return
		end

		local nextState = fromSeatOrStand(self, st, state, pinned)

		if state == Seated and st.seat and raw(self, "Jump") == true and enabled(st, Jumping) then
			store(self, "Jump", false)
			nextState = Jumping
		end

		if not nextState and pinned then
			if state == Running and enabled(st, FallingDown) then
				nextState = FallingDown
			end
		elseif not nextState then
			if state == GettingUp or state == Landed then
				nextState = Running
			elseif state == Jumping then
				nextState = Freefall
			elseif state == Freefall then
				if st.supported == true then
					nextState = Landed
				elseif st.supported == nil and R.clock() - (st.since or 0) >= airtime(self) then
					nextState = Landed
				end
			elseif
				(state == Running or state == RunningNoPhysics)
				and raw(self, "Jump") == true
				and enabled(st, Jumping)
			then
				store(self, "Jump", false)
				nextState = Jumping
			elseif
				(state == Running or state == RunningNoPhysics)
				and st.supported == false
				and R.clock() - (st.airborne or R.clock()) > 0.1
				and enabled(st, Freefall)
			then
				nextState = Freefall
			end
		end

		if nextState and nextState ~= state then
			transition(self, st, state, nextState)
		end
	end

	local ANIMATIONS = {
		R15 = {
			idle = { Animation1 = 507766388, Animation2 = 507766666 },
			walk = { WalkAnim = 507777826 },
			run = { RunAnim = 507767714 },
			swim = { Swim = 507784897 },
			swimidle = { SwimIdle = 507785072 },
			jump = { JumpAnim = 507765000 },
			fall = { FallAnim = 507767968 },
			climb = { ClimbAnim = 507765644 },
			sit = { SitAnim = 2506281703 },
			toolnone = { ToolNoneAnim = 507768375 },
			toolslash = { ToolSlashAnim = 522635514 },
			toollunge = { ToolLungeAnim = 522638767 },
			wave = { WaveAnim = 507770239 },
			point = { PointAnim = 507770453 },
			dance = { Animation1 = 507771019, Animation2 = 507771955, Animation3 = 507772104 },
			dance2 = { Animation1 = 507776043, Animation2 = 507776720, Animation3 = 507776879 },
			dance3 = { Animation1 = 507777268, Animation2 = 507777451, Animation3 = 507777623 },
			laugh = { LaughAnim = 507770818 },
			cheer = { CheerAnim = 507770677 },
		},
		R6 = {
			idle = { Animation1 = 180435571, Animation2 = 180435792 },
			walk = { WalkAnim = 180426354 },
			run = { RunAnim = 180426354 },
			jump = { JumpAnim = 125750702 },
			fall = { FallAnim = 180436148 },
			climb = { ClimbAnim = 180436334 },
			sit = { SitAnim = 178130996 },
			toolnone = { ToolNoneAnim = 182393478 },
			toolslash = { ToolSlashAnim = 129967390 },
			toollunge = { ToolLungeAnim = 129967478 },
			wave = { WaveAnim = 128777973 },
			point = { PointAnim = 128853357 },
			dance = { Animation1 = 182435998, Animation2 = 182491037, Animation3 = 182491065 },
			dance2 = { Animation1 = 182436842, Animation2 = 182491248, Animation3 = 182491277 },
			dance3 = { Animation1 = 182436935, Animation2 = 182491368, Animation3 = 182491423 },
			laugh = { LaughAnim = 129423131 },
			cheer = { CheerAnim = 129423030 },
		},
	}

	local function sortedKeys(map)
		local keys = {}

		for key in pairs(map) do
			keys[#keys + 1] = key
		end

		table.sort(keys)
		return keys
	end

	function I.animateScript(rig)
		local set = ANIMATIONS[rig] or ANIMATIONS.R15
		local made = I.create("LocalScript", "Animate", nil)

		for _, key in ipairs(sortedKeys(set)) do
			local value = I.create("StringValue", key, nil)

			for _, name in ipairs(sortedKeys(set[key])) do
				local animation = I.create("Animation", name, nil)
				I.set(animation, { AnimationId = "http://www.roblox.com/asset/?id=" .. set[key][name] })
				I.setParentRaw(animation, value)
			end

			I.setParentRaw(value, made)
		end

		return made
	end

	local function childNamed(parent, name)
		for _, child in ipairs(nodes[parent].children) do
			if nodes[child].Name == name then
				return child
			end
		end

		return nil
	end

	local function wantedPoses(self, st, model)
		local state = st.state or Running

		if state == Dead or raw(self, "PlatformStand") == true then
			return {}
		end

		local poses

		if state == Jumping then
			st.jumpedUntil = R.clock() + 0.3
			poses = { "jump" }
		elseif state == Freefall then
			poses = { st.jumpedUntil and R.clock() < st.jumpedUntil and "jump" or "fall" }
		elseif state == Seated then
			return { "sit" }
		elseif state.Name == "Climbing" then
			poses = { "climb" }
		elseif state == Running or state == RunningNoPhysics or state.Name == "Landed" then
			local direction = raw(self, "MoveDirection")

			if direction and direction.Magnitude > 0 and (raw(self, "WalkSpeed") or 16) > 0 then
				poses = raw(self, "RigType").Name == "R15" and { "walk", "run" } or { "walk" }
			else
				poses = { "idle" }
			end
		else
			return {}
		end

		for _, child in ipairs(nodes[model].children) do
			if nodes[child].ClassName == "Tool" then
				poses[#poses + 1] = "toolnone"
				break
			end
		end

		return poses
	end

	local POSES = { "idle", "walk", "run", "jump", "fall", "climb", "sit", "toolnone" }

	local function animate(self, st)
		local model = nodes[self].Parent
		local players = I.service("Players")
		local player = players and raw(players, "LocalPlayer")

		if R.headless or not model or not player or raw(player, "Character") ~= model then
			return
		end

		local script = childNamed(model, "Animate")

		if not script or nodes[script].ClassName ~= "LocalScript" or raw(script, "Disabled") == true then
			return
		end

		st.playing = st.playing or {}
		local want = {}

		for _, key in ipairs(wantedPoses(self, st, model)) do
			local value = childNamed(script, key)
			local animation = value and nodes[value].children[1]

			if animation and nodes[animation].ClassName == "Animation" then
				want[key] = animation
			end
		end

		for _, key in ipairs(POSES) do
			local entry = st.playing[key]

			if entry and (want[key] ~= entry.animation or raw(entry.animation, "AnimationId") ~= entry.id) then
				st.playing[key] = nil
				I.animateStop(entry.track, 0.1)
			end
		end

		for _, key in ipairs(POSES) do
			local animation = want[key]

			if animation and not st.playing[key] then
				local id = raw(animation, "AnimationId")

				if id and id ~= "" then
					local track = I.animateTrack(self, animation, key ~= "jump")
					st.playing[key] = { animation = animation, id = id, track = track }
					I.animatePlay(track)
				end
			end
		end
	end

	R.physics[#R.physics + 1] = function(dt)
		local list = {}

		for self, st in pairs(humanoids) do
			if simulated(self) then
				list[#list + 1] = { self, st }
			end
		end

		table.sort(list, function(a, b)
			return a[2].order < b[2].order
		end)

		if #list == 0 then
			return
		end

		frameJoints = {}

		for _, link in ipairs(I.activeJoints()) do
			for _, part in ipairs({ link.a, link.b }) do
				local own = frameJoints[part] or {}
				own[#own + 1] = link.joint
				frameJoints[part] = own
			end
		end

		for _, entry in ipairs(list) do
			local model = nodes[entry[1]].Parent

			if entry[2].born and model then
				sync(partsOf(model))
			end

			if simulated(entry[1]) then
				stepOne(entry[1], entry[2], dt)

				if entry[2].born and simulated(entry[1]) then
					animate(entry[1], entry[2])
				end
			end
		end

		frameJoints = nil
	end

	I.onMoved[#I.onMoved + 1] = function(below)
		for _, self in ipairs(below) do
			local st = nodes[self].hs

			if st then
				local now = simulated(self)

				if st.world and not now then
					st.born, st.state, st.pending, st.pinned, st.supported = false, nil, nil, nil, nil
				end

				st.world = now
			end
		end
	end

	local transient = {
		WalkToPoint = true,
		WalkToPart = true,
		PlatformStand = true,
		Sit = true,
		Jump = true,
		CameraOffset = true,
		TargetPoint = true,
	}

	I.onClone[#I.onClone + 1] = function(source, made)
		if nodes[made].info.isa.Humanoid then
			for key in pairs(transient) do
				nodes[made].props[key] = nil
			end
		end
	end

	local function part(model, class, name, size, at)
		local made = I.create(class, name, nil)
		I.set(made, { Size = size, CFrame = at, CanCollide = name ~= "HumanoidRootPart", Anchored = false })

		if name == "HumanoidRootPart" then
			I.set(made, { Transparency = 1 })
		end

		I.setParentRaw(made, model)
		return made
	end

	local function attach(parent, name, offset)
		local made = I.create("Attachment", name, nil)
		I.set(made, { CFrame = D.CFrame.new(offset) })
		I.setParentRaw(made, parent)

		return made
	end

	local function motor(name, a, b, at, holder)
		local made = I.create("Motor6D", name, nil)
		I.set(made, { Part0 = a, Part1 = b, C0 = a.CFrame:ToObjectSpace(at), C1 = b.CFrame:ToObjectSpace(at) })
		I.setParentRaw(made, holder or b)

		return made
	end

	local v3 = D.v3

	function I.buildCharacter(player, rig, base)
		base = base or D.CFrame.new(0, 3, 0)
		local model = I.create("Model", nodes[player].Name, nil)
		local humanoid = I.create("Humanoid", "Humanoid", nil)

		I.set(humanoid, {
			RigType = D.enum("HumanoidRigType", rig),
			MaxHealth = 100,
			Health = 100,
			DisplayName = raw(player, "DisplayName") or nodes[player].Name,
			HipHeight = rig == "R15" and 2 or 0,
		})

		local at = function(x, y, z)
			return base * D.CFrame.new(x, y, z)
		end

		local root = part(model, "Part", "HumanoidRootPart", v3(2, 2, 1), base)
		attach(root, "RootAttachment", v3(0, 0, 0))
		local head

		if rig == "R15" then
			local p = {}

			local layout = {
				{ "LowerTorso", v3(2, 0.4, 1), 0, -0.8 },
				{ "UpperTorso", v3(2, 1.6, 1), 0, 0.2 },
				{ "Head", v3(1.2, 1.2, 1.2), 0, 1.6 },
				{ "LeftUpperArm", v3(1, 0.8, 1), -1.5, 0.6 },
				{ "LeftLowerArm", v3(1, 0.8, 1), -1.5, -0.2 },
				{ "LeftHand", v3(1, 0.4, 1), -1.5, -0.8 },
				{ "RightUpperArm", v3(1, 0.8, 1), 1.5, 0.6 },
				{ "RightLowerArm", v3(1, 0.8, 1), 1.5, -0.2 },
				{ "RightHand", v3(1, 0.4, 1), 1.5, -0.8 },
				{ "LeftUpperLeg", v3(1, 0.8, 1), -0.5, -1.4 },
				{ "LeftLowerLeg", v3(1, 0.8, 1), -0.5, -2.2 },
				{ "LeftFoot", v3(1, 0.4, 1), -0.5, -2.8 },
				{ "RightUpperLeg", v3(1, 0.8, 1), 0.5, -1.4 },
				{ "RightLowerLeg", v3(1, 0.8, 1), 0.5, -2.2 },
				{ "RightFoot", v3(1, 0.4, 1), 0.5, -2.8 },
			}

			for _, row in ipairs(layout) do
				p[row[1]] = part(model, "MeshPart", row[1], row[2], at(row[3], row[4], 0))
			end

			head = p.Head

			local function rigJoint(name, a, b, x, y)
				attach(a, name .. "RigAttachment", a.CFrame:PointToObjectSpace(at(x, y, 0).Position))
				attach(b, name .. "RigAttachment", b.CFrame:PointToObjectSpace(at(x, y, 0).Position))
				motor(name, a, b, at(x, y, 0))
			end

			rigJoint("Root", root, p.LowerTorso, 0, -0.6)
			rigJoint("Waist", p.LowerTorso, p.UpperTorso, 0, -0.6)
			rigJoint("Neck", p.UpperTorso, head, 0, 1)

			for _, side in ipairs({ "Left", "Right" }) do
				local x = side == "Left" and -1 or 1
				rigJoint(side .. "Shoulder", p.UpperTorso, p[side .. "UpperArm"], x * 1.5, 0.8)
				rigJoint(side .. "Elbow", p[side .. "UpperArm"], p[side .. "LowerArm"], x * 1.5, 0.2)
				rigJoint(side .. "Wrist", p[side .. "LowerArm"], p[side .. "Hand"], x * 1.5, -0.6)
				rigJoint(side .. "Hip", p.LowerTorso, p[side .. "UpperLeg"], x * 0.5, -1)
				rigJoint(side .. "Knee", p[side .. "UpperLeg"], p[side .. "LowerLeg"], x * 0.5, -1.8)
				rigJoint(side .. "Ankle", p[side .. "LowerLeg"], p[side .. "Foot"], x * 0.5, -2.6)
				attach(p[side .. "Hand"], side .. "GripAttachment", v3(0, -0.15, 0))
				attach(p[side .. "UpperArm"], side .. "ShoulderAttachment", v3(0, 0.4, 0))
				attach(p[side .. "Foot"], side .. "FootAttachment", v3(0, -0.2, 0))
				attach(p.UpperTorso, side .. "CollarAttachment", v3(x * 1, 0.8, 0))
			end

			for _, name in ipairs({ "BodyFrontAttachment", "BodyBackAttachment", "NeckAttachment" }) do
				attach(
					p.UpperTorso,
					name,
					v3(
						0,
						name == "NeckAttachment" and 0.8 or 0,
						name == "BodyFrontAttachment" and -0.5 or name == "BodyBackAttachment" and 0.5 or 0
					)
				)
			end

			for _, name in ipairs({ "WaistCenterAttachment", "WaistFrontAttachment", "WaistBackAttachment" }) do
				attach(
					p.LowerTorso,
					name,
					v3(0, 0, name == "WaistFrontAttachment" and -0.5 or name == "WaistBackAttachment" and 0.5 or 0)
				)
			end

			for _, scale in ipairs({
				"BodyDepthScale",
				"BodyHeightScale",
				"BodyWidthScale",
				"HeadScale",
				"BodyProportionScale",
				"BodyTypeScale",
			}) do
				local value = I.create("NumberValue", scale, nil)
				I.set(value, { Value = (scale == "BodyProportionScale" or scale == "BodyTypeScale") and 0 or 1 })
				I.setParentRaw(value, humanoid)
			end
		else
			local torso = part(model, "Part", "Torso", v3(2, 2, 1), base)
			head = part(model, "Part", "Head", v3(2, 1, 1), at(0, 1.5, 0))
			local mesh = I.create("SpecialMesh", "Mesh", nil)
			I.set(mesh, { MeshType = D.enum("MeshType", "Head"), Scale = v3(1.25, 1.25, 1.25) })
			I.setParentRaw(mesh, head)
			local limbs = {}

			for _, row in ipairs({
				{ "Left Arm", -1.5, 0 },
				{ "Right Arm", 1.5, 0 },
				{ "Left Leg", -0.5, -2 },
				{ "Right Leg", 0.5, -2 },
			}) do
				limbs[row[1]] = part(model, "Part", row[1], v3(1, 2, 1), at(row[2], row[3], 0))
			end

			motor("RootJoint", root, torso, base, root)
			motor("Neck", torso, head, at(0, 1, 0), torso)
			motor("Left Shoulder", torso, limbs["Left Arm"], at(-1, 0.5, 0), torso)
			motor("Right Shoulder", torso, limbs["Right Arm"], at(1, 0.5, 0), torso)
			motor("Left Hip", torso, limbs["Left Leg"], at(-0.5, -1, 0), torso)
			motor("Right Hip", torso, limbs["Right Leg"], at(0.5, -1, 0), torso)

			for _, name in ipairs({
				"NeckAttachment",
				"BodyFrontAttachment",
				"BodyBackAttachment",
				"LeftCollarAttachment",
				"RightCollarAttachment",
				"WaistFrontAttachment",
				"WaistCenterAttachment",
				"WaistBackAttachment",
			}) do
				attach(torso, name, v3(0, 0, 0))
			end

			attach(limbs["Left Arm"], "LeftShoulderAttachment", v3(0, 1, 0))
			attach(limbs["Left Arm"], "LeftGripAttachment", v3(0, -1, 0))
			attach(limbs["Right Arm"], "RightShoulderAttachment", v3(0, 1, 0))
			attach(limbs["Right Arm"], "RightGripAttachment", v3(0, -1, 0))
			attach(limbs["Left Leg"], "LeftFootAttachment", v3(0, -1, 0))
			attach(limbs["Right Leg"], "RightFootAttachment", v3(0, -1, 0))
		end

		for _, name in ipairs({ "FaceCenterAttachment", "FaceFrontAttachment", "HairAttachment", "HatAttachment" }) do
			attach(
				head,
				name,
				v3(
					0,
					(name == "HairAttachment" or name == "HatAttachment") and 0.6 or 0,
					name == "FaceFrontAttachment" and -0.6 or 0
				)
			)
		end

		local face = I.create("Decal", "face", nil)
		I.set(face, { Texture = "rbxasset://textures/face.png" })
		I.setParentRaw(face, head)
		I.setParentRaw(I.create("Animator", "Animator", nil), humanoid)
		I.setParentRaw(I.create("HumanoidDescription", "HumanoidDescription", nil), humanoid)

		for _, name in ipairs({
			"Climbing",
			"Died",
			"FreeFalling",
			"GettingUp",
			"Jumping",
			"Landing",
			"Running",
			"Splash",
			"Swimming",
		}) do
			I.setParentRaw(I.create("Sound", name, nil), root)
		end

		I.setParentRaw(humanoid, model)
		I.setParentRaw(I.create("BodyColors", "Body Colors", nil), model)
		I.setParentRaw(I.animateScript(rig), model)
		I.setParentRaw(I.create("Script", "Health", nil), model)
		I.set(model, { PrimaryPart = root })

		return model, humanoid
	end

	I.onDied = function(self)
		local players = I.service("Players")
		local player = players and raw(players, "LocalPlayer")

		if not player or raw(player, "Character") ~= nodes[self].Parent or nodes[self].respawning then
			return
		end

		nodes[self].respawning = true
		local old = nodes[self].Parent
		local wait = raw(players, "RespawnTime") or 5

		R.after(wait, function()
			if raw(player, "Character") ~= old then
				return
			end

			R.emit("respawn " .. nodes[player].Name)
			I.raise(player, "CharacterRemoving", old)
			old.Parent = nil
			local model, humanoid = I.buildCharacter(player, rigType(self))
			I.store(player, "Character", model)
			model.Parent = I.service("Workspace")
			local camera = raw(I.service("Workspace"), "CurrentCamera")

			if camera then
				camera.CameraSubject = humanoid
			end

			I.raise(player, "CharacterAdded", model)
			I.raise(player, "CharacterAppearanceLoaded", model)
		end)
	end
end