-- Exercise the exact shared anchor resolution functions against imported rig doubles.
local root=assert(arg[1]);local f=assert(io.open(root..'/src/shared/world/SocketVolumeFrames.luau'));local source=f:read('*a');f:close()
local code=assert(source:match('(local Bindings = {}.-)function Bindings.AnchorFrame'))
local Frames=assert(load(code..'\nreturn Bindings'))()
typeof=type
local function node(name,kind,parent)
    local n={Name=name,kind=kind,Parent=parent,children={},attrs={}}
    if parent then parent.children[#parent.children+1]=n end
    function n:IsA(k) return self.kind==k or (self.kind=='Bone' and k=='Attachment') or ((self.kind=='MeshPart' or self.kind=='Part') and k=='BasePart') end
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
local chest=node('chest_01_socket','Bone',mesh)
-- Both meshes have hinges, but neither has any handle marker.
assert(Frames.Anchors(house).door_01_hinge_socket==hinge)
assert(Frames.Anchors(house).chest_01_socket==chest)
assert(Frames.Stable('door_01_hinge_socket') and Frames.Stable('windmill_door_handle_socket'))
-- Traverse in reverse: identity is determined by the publication owner, not order.
door.children={mesh,handles};assert(Frames.Anchors(house).door_01_hinge_socket==hinge)
local bad=node('unrelated','MeshPart',house);node('door_01_hinge_socket','Bone',bad)
assert(Frames.Anchors(house).door_01_hinge_socket==false);table.remove(house.children)
-- The invisible carrier may contain a fallback hinge, but never owns the door.
local carrier=node('rig_carrier','MeshPart',house);carrier.attrs.Game1HouseRigCarrier=true
node('door_01_hinge_socket','Bone',carrier)
assert(Frames.Anchors(house).door_01_hinge_socket==hinge)
local duplicate=node('door_01_hinge_socket','Bone',mesh);assert(Frames.Anchors(house).door_01_hinge_socket==false);table.remove(mesh.children)
-- A custom mesh name follows the publication policy's case-insensitive order.
mesh.Name='leaf';handles.Name='A_handle';assert(Frames.Anchors(house).door_01_hinge_socket==other)
mesh.Name='door';handles.Name='door_handles'
node('chest_01_socket','Bone',mesh);assert(Frames.Anchors(house).chest_01_socket==false)
-- Compiled Runtime preserves the same bones on non-rendering proxy Parts.
mesh.kind='Part';handles.kind='Part';assert(Frames.Anchors(house).door_01_hinge_socket==hinge)
-- Single actual hinge uses exactly the same contract.
door.children={mesh};assert(Frames.Anchors(house).door_01_hinge_socket==hinge)
mesh.children={};assert(Frames.Anchors(house).door_01_hinge_socket==false)
carrier.children={};assert(Frames.Anchors(house).door_01_hinge_socket==nil)
print('M817e canonical hinge: handle-free, deterministic, carrier and conflict checks passed')
