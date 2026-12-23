-- Use the same event-maintained authored-water index as custom swimming.
local World=script.Parent.Parent.world
local Index=require(World.WaterSwimIndex)
local Config=require(script.Parent.Parent.character.CharacterConfig)
local Swimming=require(script.Parent.Parent.character.SurfaceSwimmingContact)
local Profile=require(script.Parent.FishingProfile)
local CastPolicy=require(script.Parent.FishingCastPolicy)
local Water={}
function Water.Feet(character,root)
    local offset=if root.Name=="NavigationRoot" then tonumber(character:GetAttribute("NavigationCenterOffset")) or Config.NavigationCenterOffset else Config.RootAnchorOffset
    return root.Position-Vector3.yAxis*offset
end
function Water.Params(character)
    local params=RaycastParams.new()
    params.FilterType=Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances={character};params.RespectCanCollide=true;params.IgnoreWater=true
    return params
end
function Water.Find(character,root)
    if not character or not root or Swimming.IsSwimming(character) then return nil end
    local feet=Water.Feet(character,root)
    local forward=root.CFrame.LookVector
    forward=Vector3.new(forward.X,0,forward.Z)
    if forward.Magnitude<.01 then return nil end
    forward=forward.Unit
    local max=Profile.MaxDistanceStuds
    local params=Water.Params(character)
    -- Bounded local probes through indexed cells, no world-wide scans.
    for d=1,max do
        local probe=feet+forward*d
        local vertical=math.sqrt(max*max-d*d)
        local y=Index.HeightAt(probe,feet.Y-vertical,feet.Y+math.min(.5,vertical))
        if not y then continue end
        local point=Vector3.new(probe.X,y,probe.Z)
        local floor=workspace:Raycast(point+Vector3.yAxis, -Vector3.yAxis*1.1,params)
        if floor and floor.Position.Y>=y-.08 then continue end
        local from=feet+Vector3.yAxis*2
        if not workspace:Raycast(from,point+Vector3.yAxis*.2-from,params) then return point end
    end
    return nil
end
local function dry(point,params)
    -- Tagged water can extend under land. A solid surface at/above the water
    -- level is dry even when the spatial water index still returns a height.
    local floor=workspace:Raycast(point+Vector3.yAxis*3,-Vector3.yAxis*3.1,params)
    return floor~=nil and floor.Position.Y>=point.Y-.08
end
local function clearPath(feet,point,params)
    local from=feet+Vector3.yAxis*2
    return not workspace:Raycast(from,point+Vector3.yAxis*.2-from,params)
end
-- Find() remains a cheap near-bank eligibility check. The long scan is done
-- once on the authoritative server, never in the client prompt polling loop.
function Water.CastPoint(character,root,entry)
    if not entry then return nil end
    local feet=Water.Feet(character,root)
    local forward=root.CFrame.LookVector
    forward=Vector3.new(forward.X,0,forward.Z)
    if forward.Magnitude<.01 then return nil end
    forward=forward.Unit
    local entryDistance=(entry-feet):Dot(forward)
    local params=Water.Params(character)
    return CastPolicy.Select(entryDistance,Profile.CastDistanceStuds,entry,function(distance,previous)
        local probe=feet+forward*distance
        local y=Index.HeightAt(probe,entry.Y-1,entry.Y+1)
        if not y then return nil end
        local point=Vector3.new(probe.X,y,probe.Z)
        if dry(point,params) then return nil end
        local from=previous+Vector3.yAxis*.2
        if workspace:Raycast(from,point+Vector3.yAxis*.2-from,params) then return nil end
        return point
    end,function(point) return clearPath(feet,point,params) end)
end
function Water.CastPointValid(character,root,point)
    local height=Index.HeightAt(point,point.Y-.15,point.Y+.15)
    if not height then return false end
    local params=Water.Params(character)
    return not dry(point,params) and clearPath(Water.Feet(character,root),point,params)
end
function Water.GroundRight(character,root)
    local feet=Water.Feet(character,root)
    local right=root.CFrame.RightVector
    local flat=Vector3.new(right.X,0,right.Z)
    if flat.Magnitude<.01 then return nil end
    local params=Water.Params(character)
    for _,distance in {3,2,1,0} do
        local probe=feet+flat.Unit*distance
        local hit=workspace:Raycast(probe+Vector3.yAxis*3,-Vector3.yAxis*7,params)
        if hit and hit.Normal.Y>.5 and not Index.HeightAt(hit.Position,hit.Position.Y+.1,hit.Position.Y+3) then return hit.Position end
    end
    return nil
end
return table.freeze(Water)
