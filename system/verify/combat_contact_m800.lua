warn=function()end
-- Execute shared material/cue lookup, server transport, client playback and the
-- real bounded pool under Roblox doubles. Native audio/geometry is separate QA.
table.freeze=function(t)return t end
math.clamp=function(x,a,b)return math.max(a,math.min(x,b))end
local function eq(a,b)assert(a==b,tostring(a)..' != '..tostring(b))end
local function node(t) t=t or {};function t:WaitForChild(k)return assert(self[k],k)end;function t:FindFirstChild(k)return self[k]end;return t end
local modules={}
require=function(k)return assert(modules[k],tostring(k))end
local registry={aliases={old='bridge'},assets={bridge={surfaceMaterial='wood'},plain={surfaceMaterial='default'}}}
modules.registry=registry
local src=assert(io.open('src/shared/world/LocationSurfaceMaterialResolver.luau','r')):read('*a')
src=src:gsub('slug: string%?', 'slug'):gsub('part: BasePart%?', 'part'):gsub('%)%: any%?', ')'):gsub('%)%: %(any%?, boolean%)', ')'):gsub('ancestor: Instance%?', 'ancestor')
script={Parent={LocationAssetRegistry='registry'}}
modules.resolver=assert(load(src,'LocationSurfaceMaterialResolver'))()
local audio=node({SoundEnvironmentData='data',SurfaceSoundMaterial='surface',CombatContactCues='cues'})
local shared=node({world=node({LocationSurfaceMaterialResolver='resolver'}),audio=audio});audio.Parent=shared
script={Parent=audio};modules.surface=dofile('src/shared/audio/SurfaceSoundMaterial.luau')
local function instance(kind,attrs,parent,group)
 return {Parent=parent,CollisionGroup=group or 'Default',GetAttribute=function(_,k)return (attrs or {})[k]end,IsA=function(_,k)return kind==k end}
end
local terrain=instance('Terrain')
local bridge=instance('BasePart',{},instance('Model',{Game1DecoAssetSlug='old'}))
local actor=instance('BasePart',{},nil,'Game1ActorBodies')
local function cue(name,id,radius,volume)return {event='hit',group=name,variants={{key=name,assetId=id,volume=volume or 1,pitch=0,distance=radius,duration=.3}}}end
local wood,stone,body,arrow,muted=cue('wood','1',80),cue('stone','2',120),cue('body','3',60),cue('arrow','4',100),cue('muted','5',90,0)
local data={cues={wood=wood,stone=stone,body=body,arrow=arrow,muted=muted,other=cue('unbound','6',200)},combat={melee={surface={wood='wood',stone='stone'},actor='body'},bow={actor='arrow',surface={snow='muted'}}}}
modules.data=data
local Cues=dofile('src/shared/audio/CombatContactCues.luau');modules.cues=Cues
assert(Cues.HasMelee() and Cues.HasWorld('melee') and not Cues.HasWorld('bow'))
eq(Cues.World('melee',bridge,{Name='SmoothPlastic'}),'wood')
local native=instance('BasePart',{},instance('Model'))
eq(Cues.World('melee',native,{Name='Limestone'}),'stone')
eq(Cues.World('melee',native,{Name='WoodPlanks'}),'wood')
eq(Cues.World('melee',bridge,{Name='Limestone'}),'wood')
eq(Cues.World('melee',instance('BasePart',{},instance('Model',{Game1DecoAssetSlug='plain'})),{Name='Wood'}),nil)
eq(Cues.World('melee',instance('BasePart',{Game1HouseCollisionOwned=true}),{Name='Wood'}),nil)
eq(Cues.World('melee',terrain,{Name='Rock'}),'stone')
eq(Cues.World('melee',actor,{Name='Metal'}),nil)
eq(Cues.World('melee',terrain,{Name='Grass'}),nil)
eq(Cues.World('bow',terrain,{Name='Snow'}),nil)
eq(Cues.Actor('bow'),'arrow');eq(Cues.Radius('arrow'),100);eq(Cues.Get('other'),nil);eq(Cues.Get('muted'),nil)
-- Bow uses exactly the same classifier, but its own bank.
modules.data={cues=data.cues,combat={bow={surface={wood='wood',stone='stone'}}}}
local bowWorld=dofile('src/shared/audio/CombatContactCues.luau')
assert(bowWorld.HasWorld('bow'))
eq(bowWorld.World('bow',native,{Name='Limestone'}),'stone')
eq(bowWorld.World('bow',native,{Name='WoodPlanks'}),'wood')
eq(bowWorld.World('bow',bridge,{Name='Limestone'}),'wood')
eq(bowWorld.World('bow',instance('BasePart',{Game1LocationCollisionOwned=true}),{Name='Wood'}),nil)
-- M800g: both combat consumers read the same native remapping as run.
modules.data={materialCategories={Limestone='ground',WoodPlanks='stone',Grass=''},cues=data.cues,combat={melee={surface={earth='body',wood='wood',stone='stone'}},bow={surface={ground='arrow',wood='wood',stone='stone'}}}}
local remapped=dofile('src/shared/audio/CombatContactCues.luau')
for _,mode in ipairs({'melee','bow'}) do
    eq(remapped.World(mode,native,{Name='Limestone'}),mode=='melee' and 'body' or 'arrow')
    eq(remapped.World(mode,terrain,{Name='Sandstone'}),mode=='melee' and 'body' or 'arrow')
    eq(remapped.World(mode,native,{Name='WoodPlanks'}),'stone')
    eq(remapped.World(mode,bridge,{Name='WoodPlanks'}),'wood')
    eq(remapped.World(mode,terrain,{Name='Grass'}),nil)
end
-- M800i: both combat modes honor independent Terrain / Part mappings.
modules.data.materialCategories={terrain={Limestone='sand',Grass=''},parts={Limestone='stone',Grass='wood'}}
modules.data.combat.melee.surface.sand='body'
modules.data.combat.bow.surface.sand='arrow'
local split=dofile('src/shared/audio/CombatContactCues.luau')
for _,mode in ipairs({'melee','bow'}) do
    eq(split.World(mode,terrain,{Name='Limestone'}),mode=='melee' and 'body' or 'arrow')
    eq(split.World(mode,native,{Name='Limestone'}),'stone')
    eq(split.World(mode,terrain,{Name='Grass'}),nil)
    eq(split.World(mode,native,{Name='Grass'}),'wood')
    eq(split.World(mode,bridge,{Name='Limestone'}),'wood')
end
modules.data.materialCategories={parts={Limestone='ground'}}
local oneSource=dofile('src/shared/audio/CombatContactCues.luau')
eq(oneSource.World('melee',terrain,{Name='Limestone'}),'stone')
eq(oneSource.World('melee',native,{Name='Limestone'}),'body')
-- Disabled banks perform no material lookup and create no transport.
modules.data={cues={}};local disabled=dofile('src/shared/audio/CombatContactCues.luau');assert(not disabled.HasMelee());eq(disabled.World('melee',bridge,{Name='Wood'}),nil);modules.data=data
local mt={__sub=function(a,b)return {Magnitude=math.abs(a.x-b.x)}end}
local function point(x)return setmetatable({x=x},mt)end
typeof=function(v)return getmetatable(v)==mt and 'Vector3' or type(v)end
local remoteCalls,created,sounds,emitters={},{},{},{}
local now=0;os.clock=function()return now end
Random={new=function()return {NextInteger=function(_,a)return a end,NextNumber=function()return 0 end}end}
Enum={RollOffMode={Linear='Linear'}}
local loadReady=true
Instance={new=function(kind)
 created[#created+1]=kind
 if kind=='UnreliableRemoteEvent' then return {FireClient=function(_,...)remoteCalls[#remoteCalls+1]={...}end} end
 if kind=='Attachment' then local a=instance('Attachment');emitters[#emitters+1]=a;return a end
 assert(kind=='Sound',kind)
 local s={IsLoaded=loadReady,IsPlaying=false,plays=0}
 function s:Play()self.IsPlaying=true;self.plays=self.plays+1 end
 function s:Stop()self.IsPlaying=false end
 sounds[#sounds+1]=s;return s
end}
local folder=node();local rs=node({Game1Shared=shared,Game1Remotes=folder})
workspace={Terrain=terrain}
game={GetService=function(_,k)assert(k=='ReplicatedStorage');return rs end}
local near={Character={Position=point(10)}};local far={Character={Position=point(200)}}
local queries=0;modules.index={Query=function(position,radius)queries=queries+1;assert(radius>0);return {near,far}end}
modules.root={Get=function(model)return model end}
script={Parent={Parent={actor=node({PlayerSpatialIndex='index',ActorTargetRoot='root'})}}}
local Events=dofile('src/server/audio/CombatContactEvents.luau')
Events.Start();Events.Start();eq(#created,1);eq(created[1],'UnreliableRemoteEvent')
Events.Actor(point(0));eq(#remoteCalls,1);eq(remoteCalls[1][1],near);eq(remoteCalls[1][2],'body')
Events.World({part=bridge,material={Name='SmoothPlastic'},position=point(0)});eq(#remoteCalls,2);eq(remoteCalls[2][2],'wood')
Events.World({part=actor,material={Name='Metal'},position=point(0)});eq(queries,2)
Events.Publish('other',point(0));eq(queries,2)
local Pool=dofile('src/client/audio/SpatialSoundPool.luau');local parent={};local pool=Pool.new(parent,{Group=function(c)return c end})
modules.engine={Priority={Combat=3},PlaySpatial=function(position,c,channel,priority)return pool:Play(position,c,point(0),channel,priority)end}
script={Parent=node({SoundEngine='engine'})}
local Client=dofile('src/client/audio/CombatContactSound.luau')
assert(not Client.Play(nil,point(0)));assert(not Client.Play('other',point(0)));assert(not Client.Play('wood',point(100)));eq(#sounds,0);eq(#emitters,0)
assert(Client.Play('wood',point(5)));eq(#sounds,1);eq(#emitters,1);eq(sounds[1].Parent.WorldPosition.x,5);eq(sounds[1].SoundGroup,'Combat')
sounds[1].IsPlaying=false;now=.04;pool:Update(now,point(0));eq(sounds[1].Parent,parent)
assert(Client.Play('wood',point(20)));eq(#sounds,1);eq(#emitters,1);eq(sounds[1].Parent.WorldPosition.x,20);eq(sounds[1].plays,2)
-- Two overlapping contacts keep their own frozen points.
assert(Client.Play('stone',point(7)));eq(#sounds,2);eq(#emitters,2);eq(sounds[1].Parent.WorldPosition.x,20)
-- Cold contacts have a bounded window, then remain idle/warming without playing late.
loadReady=false;assert(Client.Play('body',point(0)));eq(sounds[3].plays,0)
now=.23;sounds[3].IsLoaded=true;pool:Update(now,point(0));eq(sounds[3].plays,0);eq(sounds[3].Parent,parent)
loadReady=true
for _,s in ipairs(sounds)do s.IsPlaying=false end;pool:Update(now,point(0))
for i=1,24 do assert(Client.Play('wood',point(i))) end
eq(#pool.banks.oneShot,24);eq(#sounds,24);eq(#emitters,24);assert(not Client.Play('wood',point(0)))
-- Accepted local step can steal lower-priority contact, but not vice versa.
local step={event='step',group='step',variants={{key='step',assetId='10',volume=1,pitch=0,distance=80,duration=.3}}}
local root=instance('BasePart',{},{});root.Position=point(0)
assert(pool:Play(root,step,point(0),'Characters',4,nil,nil,true));eq(#sounds,24);assert(not Client.Play('wood',point(0)))
-- Own warmed variants remain intact even with 8 other active contact voices.
local protected=Pool.new(parent,{Group=function(c)return c end})
local warmCues={}
for i=1,16 do warmCues[i]={variants={{assetId=tostring(100+i),volume=1}}} end
protected:WarmSteps(warmCues)
for i=1,8 do assert(protected:Play(point(i),wood,point(0),'Combat',3)) end
assert(not protected:Play(point(0),stone,point(0),'Combat',3))
for i=1,16 do eq(protected.banks.oneShot[i].sound.SoundId,'rbxassetid://'..(100+i));assert(not protected.banks.oneShot[i].busy) end
print('M800 real modules: approved contact lookup, no body material, radius-cull, fixed reusable points, cold expiry and shared 24-voice priority PASS')
