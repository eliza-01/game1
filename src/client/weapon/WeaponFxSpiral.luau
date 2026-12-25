-- Client-only emissive geometry; driven by WeaponFxPreview's shared clock.
-- Keep it outside the weapon model (GetBoundingBox must not include FX).
local Spiral={}
local TAU=2*math.pi
local MAX_CUBES=8
local TICK=1/30

function Spiral.Create(part)
    local folder
    local cubes={}
    local axis,side,up,origin
    local offset,distance,radius,turns,speed
    local lastTime,phase=0,0
    local active=false
    local function clear()
        if folder then folder:Destroy();folder=nil end
        table.clear(cubes);active=false
    end
    local function color(value)
        for _,cube in ipairs(cubes)do cube.Color=value end
    end
    local function update(now,force)
        if not active or not folder then return end
        local dt=math.max(0,now-lastTime)
        if not force and dt<TICK-1e-5 then return end
        phase=(phase+dt*speed)%1
        lastTime=now
        if not part.Parent then clear();return end
        local cf=part.CFrame
        local worldAxis=cf:VectorToWorldSpace(axis)
        local worldSide=cf:VectorToWorldSpace(side)
        local worldUp=cf:VectorToWorldSpace(up)
        local start=cf.Position+cf:VectorToWorldSpace(origin+axis*offset)
        for i,cube in ipairs(cubes)do
            local t=(phase+(i-1)/#cubes)%1
            local angle=t*turns*TAU
            local radial=worldSide*math.cos(angle)+worldUp*math.sin(angle)
            local pos=start+worldAxis*(t*distance)+radial*radius
            -- A cube's local up rotates along the helix, rather than facing the camera.
            cube.CFrame=CFrame.lookAt(pos,pos+worldAxis,radial)
            local alpha=math.clamp(math.min(t,1-t)/.11,0,1)
            cube.Transparency=1-alpha*alpha*(3-2*alpha)
        end
    end
    local function apply(s, count, newOrigin, direction, first, last, now, initialColor)
        if not s.spiral or count<=0 or last<=first then clear();return false end
        count=math.clamp(math.round(count),1,MAX_CUBES)
        if active then update(now,true) else lastTime=now;phase=.5/count end
        axis=direction;origin=newOrigin;offset=first;distance=last-first
        local guide=if math.abs(axis:Dot(Vector3.yAxis))>.95 then Vector3.zAxis else Vector3.yAxis
        side=axis:Cross(guide).Unit;up=axis:Cross(side).Unit
        radius=s.spiralRadius;turns=s.spiralTurns;speed=s.spiralSpeed
        if not folder then
            folder=Instance.new("Folder");folder.Name="Game1WeaponSpiral";folder.Parent=workspace
        end
        for i=#cubes,count+1,-1 do cubes[i]:Destroy();cubes[i]=nil end
        for i=1,count do
            local cube=cubes[i]
            if not cube then
                cube=Instance.new("Part");cube.Name="SpiralCube"
                cube.Material=Enum.Material.Neon;cube.Anchored=true
                cube.CanCollide=false;cube.CanTouch=false;cube.CanQuery=false;cube.CastShadow=false
                cube.Transparency=1;cube.Parent=folder;cubes[i]=cube
            end
            cube.Size=Vector3.new(s.spiralSize,s.spiralSize,s.spiralSize)
            cube.Color=initialColor
        end
        active=true;update(now,true)
        return true
    end
    return {Apply=apply,Update=update,SetColor=color,Destroy=clear}
end
return table.freeze(Spiral)
