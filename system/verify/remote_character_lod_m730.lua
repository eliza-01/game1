-- Actual policy, visibility owners, presentation mask and remote observer with engine doubles.
local root=arg[1] or '.'
table.freeze=function(t)return t end
math.clamp=function(v,a,b)return math.max(a,math.min(b,v))end
local function read(path)return dofile(root..'/'..path)end
local policy=read('src/shared/character/CharacterLodPolicy.luau')
local reach=read('src/shared/world/MnpcLodPolicy.luau')
local vis=read('src/client/actor/ActorLocalVisibility.luau')
local profile=policy.Defaults
assert(policy.Valid(profile))
assert(not policy.Valid({faceFull=15,faceMedium=15,faceFar=60,hide=200,hysteresis=10}))
assert(policy.Interval(profile,1000,true)==0)
assert(policy.Interval(profile,15,false)==0 and policy.Interval(profile,16,false)==1/15)
assert(policy.Interval(profile,36,false)==1/5 and policy.Interval(profile,61,false)==math.huge)
local function signal()
 local s={handlers={}}
 function s:Connect(fn)self.handlers[fn]=true;return{Disconnect=function()self.handlers[fn]=nil end}end
 function s:Fire(...)
  local copy={};for fn in pairs(self.handlers)do copy[#copy+1]=fn end
  for _,fn in ipairs(copy)do if self.handlers[fn]then fn(...)end end
 end
 return s
end
local vecmt={__sub=function(a,b)return{Magnitude=math.abs(a.x-b.x)}end}
local function vec(x)return setmetatable({x=x,Magnitude=math.abs(x)},vecmt)end
local function node(class,name)
 local i={class=class,Name=name,attrs={},children={},DescendantAdded=signal(),DescendantRemoving=signal(),props={},Position=vec(0),Size={Magnitude=4},LocalTransparencyModifier=.2,Enabled=true,CanCollide=true}
 function i:IsA(c)return self.class==c or c=='BasePart' and self.class=='MeshPart'end
 function i:GetAttribute(k)return self.attrs[k]end
 function i:SetAttribute(k,v)self.attrs[k]=v end
 function i:IsDescendantOf(p)local n=self.Parent;while n do if n==p then return true end;n=n.Parent end;return false end
 function i:GetDescendants()local out={};for _,n in pairs(self.children)do out[#out+1]=n;for _,d in ipairs(n:GetDescendants())do out[#out+1]=d end end;return out end
 function i:FindFirstChild(n)return self.children[n]end
 function i:GetPropertyChangedSignal(k)self.props[k]=self.props[k]or signal();return self.props[k]end
 function i:Clear()self.cleared=true end
 function i:add(n)n.Parent=self;self.children[n.Name]=n;self.DescendantAdded:Fire(n)end
 function i:remove(n)self.DescendantRemoving:Fire(n);self.children[n.Name]=nil;n.Parent=nil end
 return i
end
local ws=node('Workspace','Workspace');ws.CurrentCamera={CFrame={Position=vec(0)}}
local function character(n,x)
 local model=node('Model',n);model.attrs.CustomCharacter=true;model.attrs.AttackRadius=9
 local body=node('MeshPart','RootCollider');body.Position=vec(x);model:add(body);model.PrimaryPart=body;ws:add(model)
 return model,body
end
local own,ownPart=character('own',0)
local remote,body=character('remote',250)
local localPlayer={Character=own};local player={Character=remote}
local players={LocalPlayer=localPlayer,list={localPlayer,player}}
function players:GetPlayers()return self.list end
local folder={};folder.Parent=folder
function folder:WaitForChild(k)if k=='world' or k=='actor' or k=='character' or k=='combat' or k=='Game1Shared' then return self end;return k end
script={Parent=folder}
game={GetService=function(_,k)if k=='Players' then return players elseif k=='Workspace' then return ws else return folder end end}
local mask
require=function(k)return ({ActorLocalVisibility=vis,ActorPresentationMask=mask,MnpcLodPolicy=reach,AttackConfig={Range=7,MaxAimDistance=420},CharacterLodDistances={Hidden=function(...)return policy.Hidden(profile,...)end}})[k] or error(k)end
mask=read('src/client/actor/ActorPresentationMask.luau')
local lod=read('src/client/character/RemoteCharacterLod.luau')
local light=node('ParticleEmitter','particle');remote:add(light)
local otherOwner={};vis.Set(body,otherOwner,true)
lod.Observe(.25)
assert(not lod.Visible(remote) and remote.attrs.Game1PlayerLocalLod=='HIDDEN')
assert(body.LocalTransparencyModifier==1 and light.Enabled==false and light.cleared)
assert(ownPart.LocalTransparencyModifier==.2 and body.CanCollide==true and body.Parent==remote)
local streamed=node('MeshPart','streamedWeapon');remote:add(streamed)
assert(streamed.LocalTransparencyModifier==1)
remote:remove(streamed);assert(streamed.LocalTransparencyModifier==.2)
remote:add(streamed);assert(streamed.LocalTransparencyModifier==1)
vis.Set(body,otherOwner,false);assert(body.LocalTransparencyModifier==1)
body.Position=vec(195);lod.Observe(.25);assert(not lod.Visible(remote))
body.Position=vec(190);lod.Observe(.25);assert(lod.Visible(remote) and remote.attrs.Game1PlayerLocalLod==nil)
assert(body.LocalTransparencyModifier==.2 and streamed.LocalTransparencyModifier==.2 and light.Enabled==true)
body.Position=vec(209);lod.Observe(.25);assert(lod.Visible(remote))
body.Position=vec(210);lod.Observe(.25);assert(not lod.Visible(remote))
-- A longer-range weapon on either side keeps attackable targets visible.
own.attrs.AttackRadius=420;lod.Observe(.25);assert(lod.Visible(remote))
own.attrs.AttackRadius=9;remote.attrs.AttackRadius=420;lod.Observe(.25);assert(lod.Visible(remote))
remote.attrs.AttackRadius=9;lod.Observe(.25);assert(not lod.Visible(remote))
ws.CurrentCamera.CFrame.Position=vec(205);lod.Observe(.25);assert(lod.Visible(remote))
ws.CurrentCamera.CFrame.Position=vec(0);lod.Observe(.25);assert(not lod.Visible(remote))
-- Fail open on missing local root, character replacement and leave.
localPlayer.Character=nil;lod.Observe(.25);assert(lod.Visible(remote))
localPlayer.Character=own;lod.Observe(.25);assert(not lod.Visible(remote))
local replacement,newPart=character('replacement',0);player.Character=replacement;lod.Observe(.25)
assert(lod.Visible(remote) and body.LocalTransparencyModifier==.2 and newPart.LocalTransparencyModifier==.2)
player.Character=remote;lod.Observe(.25);assert(not lod.Visible(remote))
players.list={localPlayer};lod.Observe(.25);assert(lod.Visible(remote) and body.LocalTransparencyModifier==.2)
players.list={localPlayer,player};lod.Observe(.25);assert(not lod.Visible(remote));lod.Reset();assert(lod.Visible(remote))
print('M730 observer: thresholds, hysteresis, both reach pins, camera, own actor, streaming, composed visibility, replacement and leave passed')
