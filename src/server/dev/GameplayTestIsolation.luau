--!strict
-- The server still enforces the same policy; the local target picker
-- uses it only to avoid offering actions the server must reject.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
return require(Shared:WaitForChild("dev"):WaitForChild("GameplayTestTargetPolicy"))
