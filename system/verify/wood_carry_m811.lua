table.freeze=function(t)return t end
local layout=dofile('src/shared/gathering/WoodCarryLayout.luau')
local profile=dofile('src/shared/gathering/WoodCarryProfile.luau')
local gathering=dofile('src/shared/gathering/GatheringProfile.luau')
assert(layout.Count(0,profile)==0 and layout.Count(1,profile)==1 and layout.Count(31,profile)==30)
local used={}
for i=1,30 do
    local x,y,z=layout.Offset(i,.25,.5,profile)
    local key=x..':'..y..':'..z
    assert(not used[key]);used[key]=true
    assert(x==0)
    assert(math.abs(z-(profile.BackOffset+.25+((i-1)%3)*(.5+profile.HorizontalGap)))<1e-8)
    assert(math.abs(y-(profile.HeightOffset+math.floor((i-1)/3)*(.25+profile.VerticalGap)+.125))<1e-8)
end
print('Wood carry: capped visual count, 3x10 unique positions, one column, three depth slots, stable rows PASS')
-- Run the real service with a minimal instance/CFrame double. Native Bone
-- constraint motion is not simulated; test allocation, lifetime and endpoints.
local V={};V.__index=V
local function vec(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
V.__add=function(a,b)return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
V.__sub=function(a,b)return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
local C={};C.__index=C
local function frame(x,y,z)
 local pos=type(x)=='table' and x or vec(x or 0,y or 0,z or 0)
 return setmetatable({Position=pos,RightVector=vec(1,0,0),UpVector=vec(0,1,0),LookVector=vec(0,0,-1)},C)
end
C.__mul=function(a,b)return frame(a.Position+b.Position)end
function C:Inverse()return frame(vec(0,0,0)-self.Position)end
function C:ToObjectSpace(b)return self:Inverse()*b end
CFrame={new=frame,Angles=function()return frame()end}
local function signal()
 local s={handlers={}}
 function s:Connect(fn)self.handlers[fn]=true;return {Disconnect=function()self.handlers[fn]=nil end}end
 function s:Fire(...)for fn in pairs(self.handlers)do fn(...)end end
 return s
end
local instances,clones={},0
local function obj(kind,name)
 local t={kind=kind,Name=name,attrs={},attributeSignals={}}
 function t:IsA(k)return self.kind==k end
 function t:GetAttribute(k)return self.attrs[k] end
 function t:GetAttributeChangedSignal(k)
  if not self.attributeSignals[k] then self.attributeSignals[k]=signal() end
  return self.attributeSignals[k]
 end
 function t:SetAttribute(k,v)
  if self.attrs[k]==v then return end
  self.attrs[k]=v;if self.attributeSignals[k] then self.attributeSignals[k]:Fire() end
 end
 function t:GetDescendants()
  local result={}
  for _,o in ipairs(instances)do if not o.destroyed and o.Parent==self then result[#result+1]=o;for _,d in ipairs(o:GetDescendants())do result[#result+1]=d end end end
  return result
 end
 function t:FindFirstChild(n,recursive)
  for _,o in ipairs(instances)do if not o.destroyed and o.Parent==self and o.Name==n then return o end end
  if recursive then for _,o in ipairs(self:GetDescendants())do if o.Name==n then return o end end end
 end
 function t:Destroy()if self.destroyed then return end;for _,d in ipairs(self:GetDescendants())do d:Destroy()end;self.destroyed=true;self.Parent=nil end
 function t:Clone()clones=clones+1;local copy=obj(self.kind,self.Name);copy.Size=self.Size;return copy end
 instances[#instances+1]=t;return t
end
Instance={new=function(kind)return obj(kind,kind)end}
local function folder(t)t.WaitForChild=function(self,k)return assert(self[k],k)end;return t end
local players={PlayerRemoving=signal()}
local loaded=0;local spawned={}
local assets={LoadAsset=function(_,id)assert(id==123);loaded=loaded+1;local wrapper=obj('Model','published');local mesh=obj('MeshPart','importer-renamed');mesh.Size=vec(2,.25,.5);mesh.Parent=wrapper;return wrapper end}
local registry={assets={firewood_02={modelAssetId='123',meshOptions={firewood={appearanceMode='material_atlas',visualMaterial='Plastic',visualColor='#FFFFFF',texture_asset_id='456'}}}}}
local shared=folder({world=folder({LocationAssetRegistry=registry,RuntimeVisualAppearance={Apply=function(mesh,spec)assert(spec.textureId=='456');return true end}}),gathering=folder({WoodCarryProfile=profile,WoodCarryLayout=layout,GatheringProfile=gathering})})
local services={Players=players,ReplicatedStorage=folder({Game1Shared=shared}),InsertService=assets,AssetService={}}
game={GetService=function(_,k)return assert(services[k],k)end}
require=function(v)return v end
task={spawn=function(fn)spawned[#spawned+1]=fn end}
warn=function(msg)error(msg)end
local function character()
 local c=obj('Model','character');local r=obj('Part','RootCollider');r.CFrame={Rotation=frame()};r.Parent=c;c.PrimaryPart=r
 local visual=obj('Model','Visual');visual.Parent=c;local carrier=obj('MeshPart','rig_carrier');carrier.Parent=visual
 local pelvis=obj('Bone','pelvis');pelvis.Parent=carrier;pelvis.WorldCFrame=frame();pelvis.TransformedWorldCFrame=frame(5,2,4)
 return c,pelvis
end
local service=dofile('src/server/inventory/WoodCarryService.luau')
service.Start();assert(#spawned==1)
local char,pelvis=character();local owner={Character=char,CharacterAdded=signal(),CharacterRemoving=signal()}
service.SetCount(owner,1);assert(not char:FindFirstChild('WoodCarry'))
spawned[1]();assert(loaded==1 and not char:FindFirstChild('WoodCarry'))
char:SetAttribute('EquippedWeaponType','sword');assert(not char:FindFirstChild('WoodCarry'))
char:SetAttribute('EquippedWeaponType','axe')
local carry=assert(char:FindFirstChild('WoodCarry'));local first=assert(carry:FindFirstChild('Log_1'))
assert(carry.PrimaryPart==first and first:FindFirstChild('Game1RigidEquipmentJoint').Attachment0==pelvis)
assert(first.CanQuery==false and first.CanCollide==false and first.Massless)
assert(clones==2) -- one cached prototype, one carried log
service.SetCount(owner,4);assert(clones==5 and carry:FindFirstChild('Log_1')==first)
assert(carry:FindFirstChild('Log_4'):FindFirstChild('Game1RigidEquipmentPiece').Part0==first)
service.SetCount(owner,100);assert(clones==31 and carry:FindFirstChild('Log_30') and not carry:FindFirstChild('Log_31'))
service.SetCount(owner,101);assert(clones==31)
service.SetCount(owner,3);assert(not carry:FindFirstChild('Log_4') and carry:FindFirstChild('Log_1')==first)
char:SetAttribute('EquippedWeaponType','bow');assert(carry.destroyed and not char:FindFirstChild('WoodCarry'))
service.SetCount(owner,5);assert(not char:FindFirstChild('WoodCarry'))
char:SetAttribute('EquippedWeaponType','axe');carry=assert(char:FindFirstChild('WoodCarry'))
assert(carry:FindFirstChild('Log_5') and not carry:FindFirstChild('Log_6'))
owner.CharacterRemoving:Fire(char);assert(carry.destroyed and next(char:GetAttributeChangedSignal('EquippedWeaponType').handlers)==nil)
local nextChar,nextPelvis=character();owner.Character=nextChar;owner.CharacterAdded:Fire(nextChar)
assert(not nextChar:FindFirstChild('WoodCarry'))
char:SetAttribute('EquippedWeaponType','axe');assert(not char:FindFirstChild('WoodCarry'))
nextChar:SetAttribute('EquippedWeaponType','axe');local nextCarry=assert(nextChar:FindFirstChild('WoodCarry'))
assert(nextCarry:FindFirstChild('Log_1'):FindFirstChild('Game1RigidEquipmentJoint').Attachment0==nextPelvis)
assert(nextCarry:FindFirstChild('Log_5') and not nextCarry:FindFirstChild('Log_6'))
service.SetCount(owner,0);assert(nextCarry.destroyed and next(owner.CharacterAdded.handlers)==nil and next(owner.CharacterRemoving.handlers)==nil)
service.SetCount(owner,2);nextCarry=assert(nextChar:FindFirstChild('WoodCarry'))
assert(nextCarry:FindFirstChild('Log_2') and not nextCarry:FindFirstChild('Log_3'))
players.PlayerRemoving:Fire(owner);assert(nextCarry.destroyed and next(owner.CharacterAdded.handlers)==nil and next(owner.CharacterRemoving.handlers)==nil)
assert(loaded==1)
print('M811 actual service: asynchronous template, incremental mount, 30 cap, axe/sword/bow switching, respawn, zero and departure PASS')
