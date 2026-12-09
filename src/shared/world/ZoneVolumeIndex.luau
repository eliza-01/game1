-- World-space authored primitive union. Compile only zones relevant to the caller.
-- No Workspace scans, physics parts, touch signals or per-zone connections.
local Index={}
function Index.ContainsLocal(shape,x,y,z)
    local ax,ay,az=math.abs(x),math.abs(y),math.abs(z)
    if math.max(ax,ay,az)>1.00001 then return false end
    if shape=="Block" then return true end
    if shape=="Ball" then return x*x+y*y+z*z<=1.00001 end
    if shape=="Cylinder" then return y*y+z*z<=1.00001 end -- Roblox cylinder axis = X
    if shape=="Wedge" then return y<=z+0.00001 end
    if shape=="CornerWedge" then return y<=math.min(x,-z)+0.00001 end
    return false
end
function Index.Compile(records,profiles,placeId)
    local rows={}
    for _,record in ipairs(records) do
        local profile=profiles[record.locationId]
        if profile and (record.placeId==0 or record.placeId==placeId or placeId==0) then
            local row={id=record.locationId,profile=profile,parts={},minX=math.huge,minY=math.huge,minZ=math.huge,maxX=-math.huge,maxY=-math.huge,maxZ=-math.huge}
            for _,p in ipairs(record.parts) do
                local frame=CFrame.new(table.unpack(p.worldCFrame))
                local half=Vector3.new(table.unpack(p.size))*0.5
                -- Conservative sphere is a cheap reject; final check uses exact local shape.
                local radius=half.Magnitude
                local pos=frame.Position
                row.parts[#row.parts+1]={frame=frame,half=half,radius=radius,shape=p.shape}
                row.minX=math.min(row.minX,pos.X-radius);row.maxX=math.max(row.maxX,pos.X+radius)
                row.minY=math.min(row.minY,pos.Y-radius);row.maxY=math.max(row.maxY,pos.Y+radius)
                row.minZ=math.min(row.minZ,pos.Z-radius);row.maxZ=math.max(row.maxZ,pos.Z+radius)
            end
            rows[#rows+1]=row
        end
    end
    table.sort(rows,function(a,b)
        if a.profile.priority~=b.profile.priority then return a.profile.priority>b.profile.priority end
        return a.id<b.id
    end)
    return rows
end
function Index.Find(rows,point)
    if not point then return nil end
    for _,row in ipairs(rows) do
        if point.X>=row.minX-0.001 and point.X<=row.maxX+0.001 and point.Y>=row.minY-0.001 and point.Y<=row.maxY+0.001 and point.Z>=row.minZ-0.001 and point.Z<=row.maxZ+0.001 then
            for _,part in ipairs(row.parts) do
                if (point-part.frame.Position).Magnitude<=part.radius+0.001 then
                    local p=part.frame:PointToObjectSpace(point)
                    local h=part.half
                    if Index.ContainsLocal(part.shape,p.X/h.X,p.Y/h.Y,p.Z/h.Z) then return row end
                end
            end
        end
    end
    return nil
end
return table.freeze(Index)
