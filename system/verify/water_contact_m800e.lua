-- Real client water observer and shared geometry under deterministic Roblox doubles.
table.freeze=function(t)return t end
table.clear=function(t)for k in pairs(t) do t[k]=nil end end
local function eq(a,b)assert(a==b,tostring(a)..' != '..tostring(b))end
local function node(t) t=t or {};function t:WaitForChild(k)return assert(self[k],k)end;return t end
local mt={__sub=function(a,b)return {Magnitude=math.sqrt((a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2)}end}
local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},mt)end
Vector3={new=v}
local function model(name,x,player,wet)
    local root={Name=player and 'NavigationRoot' or 'HumanoidRootPart',Position=v(x,3,0),Size=v(2,2,2),CollisionGroup='Default',IsA=function(_,k)return k=='BasePart'end}
    local m={Name=name,Parent=true,root=root,attrs={LifeState='Alive',Swimming=wet},wet=wet}
    function m:FindFirstChild(k)if k==self.root.Name then return self.root end end
    function m:FindFirstChildOfClass(k)if not player and k=='Humanoid' then return {HipHeight=2} end end
    function m:GetAttribute(k)return self.attrs[k]end
    return m
end
local own=model('own',0,true,false)
local remote=model('remote',2,true,false)
local npc=model('npc',3,false,false)
local monster=model('monster',4,false,false)
local p={LocalPlayer={Character=own}}
function p:GetPlayers()return {self.LocalPlayer,{Character=remote}}end
local candidates={[npc]=true,[monster]=true}
local queries=0
local spatial={Query=function(_,_)queries=queries+1;return candidates end}
local calls=0
local contact={AudioSurface=function(m,r)calls=calls+1;eq(r,m.root);if m.wet then return 1 end end}
local heard={};local callback;local subscribes=0;local warmed={}
local engine={Priority={Character=2,OwnWater=3.5},WarmCues=function(cues,priority)eq(priority,3.5);warmed[#warmed+1]=cues end,Subscribe=function(fn)callback=fn;subscribes=subscribes+1 end,PlaySpatial=function(pos,cue,channel,priority,listener)eq(channel,'Characters');eq(priority,pos.X==0 and 3.5 or 2);heard[#heard+1]={cue=cue.group,pos=pos};return true end}
local data={cues={a={group='enter',variants={{volume=1,distance=100}}},b={group='exit',variants={{volume=1,distance=100}}}},events={waterenter='a',waterexit='b'}}
local modules={data=data,contact=contact,spatial=spatial,engine=engine}
require=function(k)return assert(modules[k],tostring(k))end
local shared=node({audio=node({SoundEnvironmentData='data'}),character=node({SurfaceSwimmingContact='contact'})})
game={GetService=function(_,k)return ({Players=p,ReplicatedStorage=node({Game1Shared=shared})})[k]end}
script={Parent=node({SoundEngine='engine',Parent=node({actor=node({MnpcClientSpatialIndex='spatial'})})})}
local W=dofile('src/client/audio/WaterContactSound.luau')
W.Start();W.Start();eq(subscribes,1);eq(#warmed,1);eq(#warmed[1],2);eq(warmed[1][1],data.cues.a);eq(warmed[1][2],data.cues.b)
local function tick(n,dt)for _=1,n do callback(dt or 1/30,v(0,0,0)) end end
tick(12);eq(#heard,0);eq(calls,6)
-- Local owner does not query geometry, and short state chatter is ignored.
own.attrs.Swimming=true;tick(1);own.attrs.Swimming=false;tick(1);eq(#heard,0)
own.attrs.Swimming=true;tick(2);eq(#heard,1);eq(heard[1].cue,'enter');eq(heard[1].pos.X,0)
tick(10);eq(#heard,1)
own.attrs.Swimming=false;tick(2);eq(#heard,2);eq(heard[2].cue,'exit')
-- All nearby actor categories use identical groups, independent of clip data.
remote.wet=true;npc.wet=true;monster.wet=true;tick(16);eq(#heard,5)
for i=3,5 do eq(heard[i].cue,'enter') end
npc.wet=false;tick(16);eq(#heard,6);eq(heard[6].cue,'exit');eq(heard[6].pos.X,3)
-- Despawn, death and teleport reset instead of emitting a fake exit.
candidates[monster]=nil;remote.attrs.LifeState='Dying';own.root.Position=v(80,3,0);own.attrs.Swimming=true;tick(20);eq(#heard,6)
-- Bounded observations, independent of cue/animation ownership.
for i=1,50 do local m=model('extra'..i,5+i/10,false,false);candidates[m]=true end
local before=calls;tick(1,.25);eq(calls-before,32)
-- No events / no audible variants: no scheduler. Only exit configured: no
-- accidental exit sound on entry (Lua truthiness edge case).
modules.data={events={},cues={}};dofile('src/client/audio/WaterContactSound.luau').Start();eq(subscribes,1);eq(#warmed,1)
modules.data={events={waterexit='b'},cues={b=data.cues.b}};candidates={};remote.attrs.LifeState='Dying';own.root.Position=v(0,3,0);own.attrs.Swimming=false
local one=dofile('src/client/audio/WaterContactSound.luau');one.Start();eq(subscribes,2);eq(#warmed,2);eq(#warmed[2],1);eq(warmed[2][1],data.cues.b)
tick(8);own.attrs.Swimming=true;tick(3);eq(#heard,6);own.attrs.Swimming=false;tick(3);eq(#heard,7);eq(heard[7].cue,'exit')
-- Execute the actual shared geometry. The only Luau syntax adaptation is
-- its pre-existing inline if expression; geometry itself is not substituted.
local policy=dofile('src/shared/character/SurfaceSwimmingPolicy.luau')
local height, floor, rays, allocations=nil,nil,0,0
local waterIndex={HeightAt=function(pos,lo,hi)if height and height>=lo and height<=hi then return height end end}
modules.options={PlayerSwimmingSettings=function()return {enabled=true,idleImmersionStuds=1,moveImmersionStuds=1}end}
modules.waterIndex=waterIndex;modules.config={NavigationCenterOffset=3};modules.policy=policy
RaycastParams={new=function()allocations=allocations+1;return{}end};Enum={RaycastFilterType={Exclude='exclude'}}
local ws={Raycast=function(_,origin,dir,params)rays=rays+1;eq(params.IgnoreWater,true);eq(params.RespectCanCollide,true);eq(params.FilterType,'exclude');if floor then return {Normal={Y=1},Position=v(0,floor,0)}end end}
game={GetService=function(_,k)eq(k,'Workspace');return ws end}
script={Parent=node({CharacterConfig='config',SurfaceSwimmingPolicy='policy',Parent=node({GameOptions='options',world=node({WaterSwimIndex='waterIndex'})})})}
local f=assert(io.open('src/shared/character/SurfaceSwimmingContact.luau','r'));local source=f:read('*a');f:close()
source=source:gsub('if lowDepth < 0 then lowDepth%-Policy.EntryDepthSlack else Policy.EntryTolerance','(lowDepth < 0 and lowDepth-Policy.EntryDepthSlack or Policy.EntryTolerance)')
local C=assert(load(source))();own.root.Position=v(0,3,0)
eq(C.IsSwimming(own),false);eq(rays,0)
height=1;eq(C.IsSwimming(own),true);eq(C.AudioSurface(npc,npc.root),1);eq(rays,2);eq(allocations,1)
floor=.8;eq(C.IsSwimming(own),false);eq(C.AudioSurface(monster,monster.root),nil);eq(rays,4)
height=8;eq(C.AudioSurface(npc,npc.root),nil);eq(rays,4)
print('M800e water observer, local state, shared geometry, all actors, edge stability, cap and disabled paths PASS')
