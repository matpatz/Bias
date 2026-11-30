local RunService = game:GetService("RunService")

local connection = RunService.Heartbeat:Connect(function(deltaTime)
	local this = deltaTime * 10
	if this < 0.5 then
		return
	end
	print(this)
end)

task.delay(5, function(...)
	connection:Disconnect()
end)