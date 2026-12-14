local root=assert(arg[1]);local f=assert(io.open(root..'/system/studio-plugin/modules/StudioHousePlantSockets.luau'));local source=f:read('*a');f:close()
table.freeze=function(t)return t end
local module=assert(load((source:gsub('local Targets = require[^\n]+','local Targets = {List=function() return {} end}'))))()
local function house(names,technical)
 local owner={nodes={}}
 function owner:GetDescendants()return self.nodes end
 function owner:GetFullName()return 'test house' end
 local carrier={Name=technical and 'rig_carrier' or 'visual'}
 function carrier:IsA(k)return k=='MeshPart'end
 function carrier:GetAttribute(k)return technical end
 for _,name in ipairs(names) do
  local bone={Name=name,Parent=carrier,Transform={1,2,3},CFrame={4,5,6}}
  function bone:IsA(k)return k=='Bone' or k=='Attachment'end
  table.insert(owner.nodes,bone)
 end
 return owner
end
local old={};for i=1,15 do old[i]='houseplant_0'..i end
local a,b=house(old,true),house(old,true)
local transforms={};for i,n in ipairs(a.nodes)do transforms[i]={n.Parent,n.Transform,n.CFrame} end
assert(#module.Plan({a,b})==30);assert(module.Apply(module.Plan({a,b}))==30)
for i,n in ipairs(a.nodes)do assert(n.Name==string.format('houseplant_%02d_socket',i));assert(n.Parent==transforms[i][1] and n.Transform==transforms[i][2] and n.CFrame==transforms[i][3])end
assert(module.Normalize(a)==0 and not module.HasLegacy(a))
local c=house({'houseplant_01','houseplant_01_socket'},true);assert(not pcall(module.Plan,{c}));assert(c.nodes[1].Name=='houseplant_01')
local d=house({'houseplant_010'},false);assert(not pcall(module.Plan,{d}));assert(d.nodes[1].Name=='houseplant_010')
local e=house({'houseplant_015'},true);local plan=module.Plan({e});e.nodes[1].Name='changed';assert(not pcall(module.Apply,plan))
assert(not module.NewName('houseplant_016') and not module.NewName('houseplant_00'))
print('M817e plant migration: 30 bones, transforms preserved, collision/stale/visual rejection PASS')
