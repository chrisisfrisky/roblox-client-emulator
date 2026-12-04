local NAME = "batch1"
local H = game:GetService("HttpService")
H.HttpEnabled = true
local base = "http://127.0.0.1:8766/"
local RS = game:GetService("ReplicatedStorage")

for _, name in { "EmuSource", "EmuResult" } do
	local old = RS:FindFirstChild(name)

	if old then
		old:Destroy()
	end
end

local event = Instance.new("RemoteEvent")
event.Name = "EmuResult"

event.OnServerEvent:Connect(function(_, text)
	H:PostAsync(base .. "result/" .. NAME, text, Enum.HttpContentType.TextPlain)
end)

event.Parent = RS
local source = Instance.new("StringValue")
source.Name = "EmuSource"
source.Value = H:GetAsync(base .. "probe/" .. NAME, true)
source.Parent = RS

return NAME .. " " .. #source.Value .. " bytes"