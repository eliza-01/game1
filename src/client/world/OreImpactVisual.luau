-- Local-only crystal shards; bounded reusable parts, no collisions, physics or loop.
local RS=game:GetService("ReplicatedStorage")
local TweenService=game:GetService("TweenService")
local Profile=require(RS:WaitForChild("Game1Shared"):WaitForChild("gathering"):WaitForChild("OreProfile"))
local Visual={}
local free={}
local allocated=0
local MAX=36
local random=Random.new()
local function acquire()
    local p=table.remove(free)
    if p then return p end
    if allocated>=MAX then return nil end
    allocated+=1
    p=Instance.new("WedgePart");p.Name="LocalOreShard";p.Anchored=true;p.CanCollide=false;p.CanTouch=false;p.CanQuery=false;p.CastShadow=false;p.Material=Enum.Material.Neon
    return p
end
function Visual.Impact(position,color,direction,low)
    if typeof(direction)~="Vector3" then direction=Vector3.new(0,0,1) end
    local back=Vector3.new(direction.X,0,direction.Z)
    if back.Magnitude<.01 then back=Vector3.new(0,0,1) else back=back.Unit end
    local side=Vector3.new(back.Z,0,-back.X)
    local tint=if color=="Violet" then Color3.fromRGB(180,88,255) else Color3.fromRGB(56,242,219)
    local n=if low then math.min(Profile.ShardsPerHit,3) else Profile.ShardsPerHit
    for i=1,n do
        local p=acquire();if not p then return end
        local size=random:NextNumber(.34,.55);p.Size=Vector3.new(size,size*1.9,size*.75);p.Color=tint;p.Transparency=0
        -- Stratified backward fan: left, center and right even on the low tier.
        local weight=if n==1 then 0 else (i-1)/(n-1)*2-1
        local angle=math.rad(weight*65+random:NextNumber(-7,7))
        local ray=back*math.cos(angle)+side*math.sin(angle)
        local horizontal=ray*random:NextNumber(4,6.5)
        local spin=CFrame.Angles(random:NextNumber(-3,3),random:NextNumber(-3,3),random:NextNumber(-3,3))
        local start=position+ray*.18+Vector3.new(0,.35,0)
        p.CFrame=CFrame.new(start)*spin;p.Parent=workspace
        local peak=CFrame.new(start+horizontal*.55+Vector3.new(0,random:NextNumber(2.2,3.5),0))*spin*CFrame.Angles(.8,1,1.8)
        local t=TweenService:Create(p,TweenInfo.new(.25,Enum.EasingStyle.Quad,Enum.EasingDirection.Out),{CFrame=peak})
        t.Completed:Once(function()
            t:Destroy()
            local finish=CFrame.new(start+horizontal+Vector3.new(0,random:NextNumber(.9,1.4),0))*spin*CFrame.Angles(1.5,2,2.8)
            local fall=TweenService:Create(p,TweenInfo.new(.45,Enum.EasingStyle.Quad,Enum.EasingDirection.In),{CFrame=finish,Transparency=1})
            fall.Completed:Once(function()fall:Destroy();p.Parent=nil;table.insert(free,p) end)
            fall:Play()
        end)
        t:Play()
    end
end
return table.freeze(Visual)
