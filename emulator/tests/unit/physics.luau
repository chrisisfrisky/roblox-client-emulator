local player = game:GetService("Players").LocalPlayer
local c = player.Character
local h, r = c.Humanoid, c.HumanoidRootPart

local function check(name, good, ...)
	print(good and "ok" or "FAIL", name, ...)
end

local function near(a, b, slack)
	return math.abs(a - b) <= (slack or 0.1)
end

local states = {}

h.StateChanged:Connect(function(_, new)
	table.insert(states, new.Name)
end)

local function seen()
	local text = table.concat(states, " ")
	table.clear(states)

	return text
end

task.wait(1)
seen()
check("idle", near(r.Position.Y, 3) and h.FloorMaterial == Enum.Material.Grass, r.Position)
r.CFrame = CFrame.new(0, 60, 0)
task.wait(0.3)

check(
	"falling",
	h:GetState() == Enum.HumanoidStateType.Freefall
		and near(r.AssemblyLinearVelocity.Y, -59, 6)
		and h.FloorMaterial == Enum.Material.Air,
	r.AssemblyLinearVelocity
)

task.wait(1)
check("landed", near(r.Position.Y, 3) and seen():find("Freefall Landed Running") ~= nil, r.Position)
h.Jump = true
task.wait(0.25)
check("jumping", r.Position.Y > 8, r.Position)
task.wait(0.8)
check("down again", near(r.Position.Y, 3), r.Position)

local wall = Instance.new("Part")
wall.Anchored = true
wall.Size = Vector3.new(2, 20, 20)
wall.Position = Vector3.new(10, 10, 0)
wall.Parent = workspace
h:MoveTo(Vector3.new(20, 3, 0))
task.wait(2)
check("wall blocks walking", near(r.Position.X, 8), r.Position)
wall:Destroy()

local floor = Instance.new("Part")
floor.Anchored = true
floor.Size = Vector3.new(20, 2, 20)
floor.Position = Vector3.new(0, 30, 0)
floor.Material = Enum.Material.Wood
floor.Parent = workspace
c:PivotTo(CFrame.new(0, 40, 0))
task.wait(1.5)
check("stands on a platform", near(r.Position.Y, 34) and h.FloorMaterial == Enum.Material.Wood, r.Position)
h:MoveTo(Vector3.new(30, 33, 0))
task.wait(3)
check("walks off it and falls", near(r.Position.Y, 3), r.Position)
floor:Destroy()

local velocity = Instance.new("BodyVelocity", r)
velocity.MaxForce = Vector3.one * 1e6
velocity.Velocity = Vector3.new(0, 20, 0)
task.wait(1)
check("BodyVelocity flies", near(r.Position.Y, 23, 1), r.Position)
velocity:Destroy()
task.wait(1.5)

local at = Instance.new("Attachment", r)
local align = Instance.new("AlignPosition", r)
align.Mode = Enum.PositionAlignmentMode.OneAttachment
align.Attachment0 = at
align.Position = Vector3.new(0, 40, 0)
align.MaxForce = 1e6
align.Responsiveness = 50
local gyro = Instance.new("BodyGyro", r)
gyro.MaxTorque = Vector3.one * 1e6
gyro.CFrame = CFrame.Angles(0, math.rad(90), 0)
task.wait(1.5)

check(
	"AlignPosition and BodyGyro",
	near(r.Position.Y, 40, 0.5) and near(r.Orientation.Y, 90, 1) and near(c.Head.Position.Y, 41.6, 0.5),
	r.Position,
	r.Orientation
)

align:Destroy()
gyro:Destroy()
task.wait(1.5)

local force = Instance.new("VectorForce", r)
force.Attachment0 = at
force.RelativeTo = Enum.ActuatorRelativeTo.World
force.Force = Vector3.new(0, r.AssemblyMass * workspace.Gravity * 2, 0)
task.wait(1)
check("VectorForce lifts", r.Position.Y > 20, r.Position)
force:Destroy()
task.wait(3)

local under = Instance.new("Part", workspace)
under.Position = Vector3.new(50, 20, 0)
local over = Instance.new("Part", workspace)
over.Position = Vector3.new(50, 30, 0)
local ghost = Instance.new("Part", workspace)
ghost.CanCollide = false
ghost.Position = Vector3.new(80, 5, 0)
local anchored = Instance.new("Part")
anchored.Anchored = true
anchored.Position = Vector3.new(90, 30, 0)
anchored.Parent = workspace
task.wait(5)

check(
	"parts stack on the ground",
	near(under.Position.Y, 0.6) and near(over.Position.Y, 1.8),
	under.Position.Y,
	over.Position.Y
)

check("no collision falls out of the world", ghost.Parent == nil, ghost.Parent)
check("anchored stays", near(anchored.Position.Y, 30), anchored.Position)
anchored.Anchored = false
task.wait(1)
check("unanchoring drops it", near(anchored.Position.Y, 0.6), anchored.Position)

local seat = Instance.new("Seat")
seat.Anchored = true
seat.Size = Vector3.new(2, 1, 2)
seat.Position = Vector3.new(20, 2, 20)
seat.Parent = workspace
seat:Sit(h)
task.wait(0.5)

check(
	"sits",
	h.SeatPart == seat
		and seat.Occupant == h
		and h:GetState() == Enum.HumanoidStateType.Seated
		and near(r.Position.Y, 4),
	r.Position
)

h.Sit = false
task.wait(1)
check("stands up and stays up", h.SeatPart == nil and h:GetState() == Enum.HumanoidStateType.Running, h:GetState())

local first = c
r.CFrame = CFrame.new(0, -100, 0)
task.wait(4)
check("dies in the void", h:GetState() == Enum.HumanoidStateType.Dead, h:GetState())
task.wait(6)

check(
	"respawns standing",
	player.Character ~= first and near(player.Character.HumanoidRootPart.Position.Y, 3),
	player.Character.HumanoidRootPart.Position
)

print("done")