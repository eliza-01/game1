-- Extensible client window registry. Each domain owns its renderer.
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Router = {}
local handlers: {[string]: (any) -> ()} = {}
local started = false

function Router.Register(windowType: string, handler: (any) -> ())
    assert(type(windowType) == "string" and windowType ~= "", "window type is required")
    assert(handlers[windowType] == nil, "duplicate interaction window: " .. windowType)
    handlers[windowType] = handler
end

function Router.Start()
    if started then return end
    started = true
    local remotes = ReplicatedStorage:WaitForChild("Game1Remotes", 15)
    local remote = remotes and remotes:WaitForChild("NpcInteractionOpened", 15)
    if not remote or not remote:IsA("RemoteEvent") then return end
    remote.OnClientEvent:Connect(function(envelope)
        if type(envelope) ~= "table" or type(envelope.windowType) ~= "string" then return end
        local handler = handlers[envelope.windowType]
        if not handler then
            warn("[game1][interaction] no window renderer: " .. envelope.windowType)
            return
        end
        handler(envelope)
    end)
end

return Router
