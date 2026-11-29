-- Authored identity and geometry resolution shared by client and server.
local Workspace = game:GetService("Workspace")
local Plot = require(script.Parent:WaitForChild("PlotVolumeContract"))
local Data = require(script.Parent:WaitForChild("SocketVolumeRegistry"))
local Geometry = require(script.Parent:WaitForChild("SocketVolumeGeometry"))
local Bindings = {}
local Frames = require(script.Parent:WaitForChild("SocketVolumeFrames"))
Bindings.Identity=Frames.Identity
Bindings.Owner=Frames.Owner
Bindings.Anchors=Frames.Anchors
Bindings.AnchorFrame=Frames.AnchorFrame
Bindings.World=Frames.World
Bindings.PlotGroup=Plot.Group
function Bindings.PlotFolder(owner)
    local domain=Bindings.Identity(owner)
    return Plot.OwnerFolder(owner,Workspace,domain)
end
function Bindings.Revision()
    return Data.revision or -1 -- diagnostic only; never a geometry fallback
end
function Bindings.Definition(owner)
    local domain,slug = Bindings.Identity(owner)
    return domain and Data[domain][slug]
end
function Bindings.Resolve(owner, key, anchors)
    local data = Bindings.Definition(owner)
    local socket = data and data.sockets[key]
    if not socket then return nil end
    local isPlot = socket.group == Plot.Group
    local group = not isPlot and data.groups[socket.group] or nil
    if not isPlot and not group then return nil end
    anchors = anchors or Bindings.Anchors(owner)
    local anchor = anchors[socket.anchor]
    local groupAnchor = group and anchors[group.anchor]
    local actionAnchor=anchors[key]
    if not actionAnchor or not actionAnchor:IsA("Attachment") or not anchor or not anchor:IsA("Attachment") or (not isPlot and not groupAnchor) then return nil end
    return {owner=owner,key=key,definition=socket,group=group,anchor=anchor,groupAnchor=groupAnchor,
        isPlot=isPlot,stable=Frames.Stable(key)}
end
function Bindings.Activation(record)
    if record.isPlot then
        local volume=Plot.Volume(Bindings.PlotFolder(record.owner),Workspace)
        if volume then return volume.CFrame,volume.Size end
        return nil
    end
    return Bindings.World(record.owner,record.groupAnchor,record.group.volume,false)
end
function Bindings.Use(record, position)
    local frame,size = Bindings.World(record.owner, record.anchor, record.definition.use, record.stable)
    return frame ~= nil and Geometry.Contains(frame,size,position)
end
function Bindings.Aim(record, origin, direction)
    local frame,size = Bindings.World(record.owner, record.anchor, record.definition.aim, record.stable)
    if frame then return Geometry.RayEntry(frame,size,origin,direction) end
end
function Bindings.Allows(owner,key,position,origin,direction)
    if not Geometry.Finite(position) or not Geometry.Finite(origin) or not Geometry.Finite(direction) then return false end
    local record = Bindings.Resolve(owner,key)
    if not record then return false end
    local frame,size = Bindings.Activation(record)
    return frame ~= nil and Geometry.Contains(frame,size,position) and Bindings.Use(record,position)
        and Bindings.Aim(record,origin,direction) ~= nil
end
return table.freeze(Bindings)
