-- Local lighting presentation; all clients derive the same time from the server clock.
-- Server gameplay can query DayNightClock.Now() without a replicated time ticker.
local Lighting=game:GetService("Lighting")
local Clock=require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("world"):WaitForChild("DayNightClock"))
local Controller={}
local running=false
local generation=0
function Controller.Start()
    if running or not Clock.Enabled() then return end
    running=true;generation+=1
    local current=generation
    local function update()
        local minute=Clock.Now()
        if minute~=nil then Lighting.ClockTime=minute/60 end
    end
    update()
    task.spawn(function()
        local interval=Clock.VisualInterval()
        while running and generation==current do
            task.wait(interval)
            if running and generation==current then update() end
        end
    end)
end
function Controller.Stop() running=false;generation+=1 end
return table.freeze(Controller)
