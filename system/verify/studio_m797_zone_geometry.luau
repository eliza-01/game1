-- Run in Studio Play, Client Command Bar. Temporary local geometry only.
local RS=game:GetService("ReplicatedStorage")
local shared=RS:WaitForChild("Game1Shared")
local Index=require(shared.world.ZoneVolumeIndex)
local folder=Instance.new("Folder")
folder.Name="M797_GeometryQA";folder.Parent=workspace
local ok,err=xpcall(function()
    local frame=CFrame.new(0,20000,0)*CFrame.Angles(.2,.6,.35)
    local probe=Instance.new("Part")
    probe.Size=Vector3.new(.05,.05,.05);probe.Anchored=true;probe.CanCollide=false;probe.Transparency=1;probe.Parent=folder
    local params=OverlapParams.new();params.FilterType=Enum.RaycastFilterType.Include
    local points={Vector3.new(0,-3,0),Vector3.new(0,3,-4),Vector3.new(4,3,-4),Vector3.new(-4,3,4),Vector3.new(0,3,4),Vector3.new(3.9,3.9,3.9),Vector3.new(6,0,0)}
    local checks=0
    for _,shape in ipairs({"Block","Ball","Cylinder","Wedge","CornerWedge"}) do
        local target=Instance.new(shape=="Wedge" and "WedgePart" or shape=="CornerWedge" and "CornerWedgePart" or "Part")
        if target:IsA("Part") then target.Shape=Enum.PartType[shape] end
        target.Size=Vector3.new(10,10,10);target.CFrame=frame;target.Anchored=true;target.CanCollide=false;target.Transparency=1;target.Parent=folder
        params.FilterDescendantsInstances={target}
        local data={{locationId="test",placeId=game.PlaceId,parts={{shape=shape,size={10,10,10},worldCFrame={frame:GetComponents()}}}}}
        local rows=Index.Compile(data,{test={priority=0}},game.PlaceId)
        for _,point in ipairs(points) do
            local world=frame:PointToWorldSpace(point);probe.Position=world
            local physical=#workspace:GetPartsInPart(probe,params)>0
            local compiled=Index.Find(rows,world)~=nil
            assert(physical==compiled,shape.." mismatch at "..tostring(point).." native="..tostring(physical).." compiled="..tostring(compiled))
            checks+=1
        end
        target:Destroy()
    end
    print("[M797] PASS: "..checks.." native primitive geometry checks; rotated world frames")
end,debug.traceback)
folder:Destroy()
if not ok then error(err) end
