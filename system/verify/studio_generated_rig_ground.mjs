// Run actual authoring modules against deterministic BasePart geometry; no Studio process.
import { readFileSync } from 'node:fs';
import { LuauState } from 'luau-web';

const read = file => readFileSync(new URL('../studio-plugin/modules/' + file + '.luau', import.meta.url), 'utf8');
const prelude = String.raw`
local mat = {}
local function vec(x, y, z) return setmetatable({ X = x, Y = y, Z = z }, mat) end
mat.__add = function(a,b) return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
mat.__sub = function(a,b) return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
mat.__mul = function(a,b) return vec(a.X*b,a.Y*b,a.Z*b) end
local Vector3 = { new = vec }
local function frame(position, right, up, look)
    return {
        Position = position,
        RightVector = right or vec(1,0,0),
        UpVector = up or vec(0,1,0),
        LookVector = look or vec(0,0,-1),
    }
end
local CFrame = { new = function(x, y, z) return frame(if type(x) == 'table' then x else vec(x,y,z)) end }
local function instance(kind)
    local self = { Name = kind, attrs = {}, Transparency = 0 }
    self.IsA = function(_, class)
        return class == kind or (class == 'BasePart' and (kind == 'Part' or kind == 'MeshPart'))
    end
    self.FindFirstChildWhichIsA = function(_, class) return if class == 'Bone' then self.bone else nil end
    self.SetAttribute = function(_, key, value) self.attrs[key] = value end
    return self
end
local Instance = { new = instance }
local function model(parts)
    local self = instance('Model')
    self.GetDescendants = function() return parts end
    self.FindFirstChild = function(_, name)
        for _, part in parts do if part.Name == name then return part end end
        return nil
    end
    self.GetBoundingBox = function() error('generated roots must not use pivot-relative GetBoundingBox') end
    return self
end
local function part(kind, name, size, cf)
    local out = instance(kind)
    out.Name, out.Size, out.CFrame = name, size, cf
    return out
end
`;

const fixture = String.raw`
local function near(a,b) assert(math.abs(a-b) < 1e-5, tostring(a) .. ' != ' .. tostring(b)) end
local function checkVec(a,b) near(a.X,b.X) near(a.Y,b.Y) near(a.Z,b.Z) end
local function boundsOfCorners(parts)
    local low = vec(math.huge,math.huge,math.huge)
    local high = vec(-math.huge,-math.huge,-math.huge)
    for _, p in parts do
        local c, half = p.CFrame, p.Size*.5
        for x=-1,1,2 do for y=-1,1,2 do for z=-1,1,2 do
            local q = c.Position + c.RightVector*(x*half.X) + c.UpVector*(y*half.Y) + c.LookVector*(z*half.Z)
            low = vec(math.min(low.X,q.X),math.min(low.Y,q.Y),math.min(low.Z,q.Z))
            high = vec(math.max(high.X,q.X),math.max(high.Y,q.Y),math.max(high.Z,q.Z))
        end end end
    end
    return (low+high)*.5,high-low
end

-- Wolflike saved Place: model's authored pivot is tipped 90° X while
-- CFrame of its mesh is upright. These are world dimensions/positions.
local wolf = part('MeshPart','wolf_01',vec(6.08315754,6.25073242,11.39446068),CFrame.new(0,2.37057328,0))
wolf.PivotOffset = frame(vec(0,0,0),vec(1,0,0),vec(0,0,1),vec(0,1,0))
wolf.bone = instance('Bone')
local collider = part('Part','RootCollider',vec(100,100,100),CFrame.new(0,-50,0))
local marker = part('Part','Marker',vec(1,1,1),CFrame.new(10,-25,0))
marker.Transparency = 1
local wrapper,rig = model({}),model({collider,marker,wolf})
rig.PrimaryPart = wolf
local meshFrame, meshSize, bone = wolf.CFrame, wolf.Size, wolf.bone
local root, info = CharacterTemplate.EnsureCanonicalRoot(wrapper,rig)
near(root.CFrame.Position.Y,-0.75479293)
near(root.CFrame.Position.Y - (2.37057328 - 11.39446068*.5),2.57186413)
assert(root.attrs.Game1GeneratedCharacterRoot and info.basisMode == 'authored')
assert(wrapper.PrimaryPart == root and rig.PrimaryPart == root and root.Parent == rig)
assert(not root.CanCollide and not root.CanTouch and not root.CanQuery and root.Massless)
assert(wolf.CFrame == meshFrame and wolf.Size == meshSize and wolf.bone == bone)
-- Fresh helper on a transparent-only rig still uses real non-collider geometry.
local hidden = CharacterTemplate.EnsureCanonicalRoot(model({}), model({collider,marker}))
checkVec(hidden.CFrame.Position,vec(10,-25.5,0))

local sqrt = math.sqrt(.5)
local rotated = part('MeshPart','body',vec(3,5,7),frame(vec(-3,4,8),vec(sqrt,sqrt,0),vec(-sqrt,sqrt,0),vec(0,0,-1)))
local hoof = part('MeshPart','hoof',vec(1,.75,2),CFrame.new(-9,0,4))
local midpoint, size = boundsOfCorners({rotated,hoof})
local common, extent = StudioRigBounds.World(model({rotated,hoof,collider}))
checkVec(common.Position,midpoint); checkVec(extent,size)
local mixed = CharacterTemplate.EnsureCanonicalRoot(model({}),model({rotated,hoof,collider}))
near(mixed.CFrame.Position.Y,midpoint.Y-size.Y*.5)
local missing, missingSize=StudioRigBounds.World(model({collider}))
assert(missing == nil and missingSize == nil)

-- An authored RootPart, its bones and welds take existing path with no reposition.
local authored = part('Part','RootPart',vec(.35,.03,.35),CFrame.new(34,-3,20))
authored.PivotOffset = CFrame.new(0,1,0)
local oldFrame, oldPivot = authored.CFrame, authored.PivotOffset
local authoredRig,authoredWrapper = model({authored,wolf}),model({})
local retained = CharacterTemplate.EnsureCanonicalRoot(authoredWrapper,authoredRig)
assert(retained==authored and authoredRig.PrimaryPart==authored and authoredWrapper.PrimaryPart==authored)
assert(authored.CFrame==oldFrame and authored.PivotOffset==oldPivot)
assert(authoredWrapper.attrs.Game1CharacterRootSource == 'asset')
return true
`;

const sandbox = await LuauState.createAsync();
try {
    const compile = [
        prelude,
        'local StudioRigBounds=(function()\n' + read('StudioRigBounds') + '\nend)()',
        "local script={Parent={StudioRigBounds={}}}\nlocal function require(ref) assert(ref==script.Parent.StudioRigBounds) return StudioRigBounds end",
        'local CharacterTemplate=(function()\n' + read('CharacterTemplate') + '\nend)()',
        fixture,
    ].join('\n');
    const [ok] = await sandbox.loadstring(compile, 'studio-generated-rig-ground', true)();
    if (ok !== true) throw new Error('fixture did not complete');
    console.log('PASS actual generated Studio root: rotated pivot, multipart projections, helper exclusion, and unchanged authored root');
} finally {
    sandbox.destroy();
}
