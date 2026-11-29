-- Exercise the exact shared anchor resolution functions against imported rig doubles.
local root=assert(arg[1]);local f=assert(io.open(root..'/src/shared/world/SocketVolumeFrames.luau'));local source=f:read('*a');f:close()
local code=assert(source:match('(local Bindings = {}.-)function Bindings.AnchorFrame'))
local Frames=assert(load(code..'\nreturn Bindings'))()
typeof=type
local function node(name,kind,parent)
    local n={Name=name,kind=kind,Parent=parent,children={},attrs={}}
    if parent then parent.children[#parent.children+1]=n end
    function n:IsA(k) return self.kind==k or (self.kind=='Bone' and k=='Attachment') end
    function n:GetAttribute(k) return self.attrs[k] end
    function n:FindFirstChild(k) for _,c in ipairs(self.children) do if c.Name==k then return c end end end
    function n:IsDescendantOf(p) local current=self.Parent;while current do if current==p then return true end;current=current.Parent end return false end
    function n:GetDescendants() local out={};local function visit(x) for _,c in ipairs(x.children) do out[#out+1]=c;visit(c) end end;visit(self);return out end
    return n
end
local house=node('house','Model');house.attrs.Game1RealEstateSlug='house_level5_01'
local door=node('DoorAssembly','Model',house);door.attrs.Game1DoorPivotMode='rigid_model'
local handles=node('door_handles','MeshPart',door);local other=node('door_01_hinge_socket','Bone',handles)
local mesh=node('door','MeshPart',door);local hinge=node('door_01_hinge_socket','Bone',mesh)
local handle=node('door_01_handle_inside_socket','Bone',hinge)
local chest=node('chest_01_socket','Bone',mesh)
assert(Frames.Anchors(house).door_01_hinge_socket==hinge)
assert(Frames.Anchors(house).chest_01_socket==chest)
-- Traverse in reverse: identity is determined by the unique action, not order.
door.children={mesh,handles};assert(Frames.Anchors(house).door_01_hinge_socket==hinge)
local bad=node('door_01_hinge_socket','Bone',house);assert(Frames.Anchors(house).door_01_hinge_socket==false);table.remove(house.children)
local dup=node('door_01_handle_inside_socket','Bone',other);assert(Frames.Anchors(house).door_01_hinge_socket==false);assert(Frames.Anchors(house).door_01_handle_inside_socket==false);table.remove(other.children)
node('chest_01_socket','Bone',mesh);assert(Frames.Anchors(house).chest_01_socket==false)
-- Single actual hinge uses exactly the same contract.
door.children={mesh};assert(Frames.Anchors(house).door_01_hinge_socket==hinge)
mesh.children={};assert(Frames.Anchors(house).door_01_hinge_socket==nil)
print('M664 canonical hinge: 8 checks passed')
