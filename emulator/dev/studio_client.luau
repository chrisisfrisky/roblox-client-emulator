local source = game:GetService("ReplicatedStorage"):WaitForChild("EmuSource", 10)
local script_ = Instance.new("LocalScript")
script_.Name = "EmuProbe"
script_.Source = source.Value
script_.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")

return "started"