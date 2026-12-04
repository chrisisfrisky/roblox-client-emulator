local player = game:GetService("Players").LocalPlayer
local c = player.Character
local h, r = c.Humanoid, c.HumanoidRootPart

local function check(name, good, ...)
	print(good and "ok" or "FAIL", name, ...)
end

local function part(position, size)
	local made = Instance.new("Part")
	made.Anchored = true
	made.Size = size
	made.Position = position
	made.Parent = workspace

	return made
end

local path = game:GetService("PathfindingService"):CreatePath({ AgentRadius = 2, AgentCanJump = true })
task.wait(0.5)
path:ComputeAsync(r.Position, Vector3.new(20, 3, 0))
check("straight when clear", path.Status == Enum.PathStatus.Success and #path:GetWaypoints() == 6, #path:GetWaypoints())

part(Vector3.new(15, 8, 0), Vector3.new(2, 16, 30))
part(Vector3.new(30, 2, 0), Vector3.new(2, 4, 60))
task.wait(0.2)
path:ComputeAsync(r.Position, Vector3.new(45, 3, 0))
local points = path:GetWaypoints()
local jumps, widest = 0, 0

for _, point in points do
	if point.Action == Enum.PathWaypointAction.Jump then
		jumps += 1
	end

	widest = math.max(widest, math.abs(point.Position.Z))
end

check("goes round the tall wall", path.Status == Enum.PathStatus.Success and widest >= 16, widest)
check("jumps the low one", jumps >= 1, jumps)

for _, point in points do
	if point.Action == Enum.PathWaypointAction.Jump then
		h.Jump = true
	end

	h:MoveTo(point.Position)
	h.MoveToFinished:Wait()
end

task.wait(1)
check("the character gets there", (r.Position - Vector3.new(45, 3, 0)).Magnitude < 3, r.Position)

part(Vector3.new(90, 10, 0), Vector3.new(2, 20, 22))
part(Vector3.new(110, 10, 0), Vector3.new(2, 20, 22))
part(Vector3.new(100, 10, 10), Vector3.new(22, 20, 2))
part(Vector3.new(100, 10, -10), Vector3.new(22, 20, 2))
task.wait(0.2)
path:ComputeAsync(r.Position, Vector3.new(100, 3, 0))
check("boxed in goal", path.Status == Enum.PathStatus.NoPath and #path:GetWaypoints() == 0, path.Status)
print("done")