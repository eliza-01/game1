-- Real resolver, material classification, marker sampler and run selection with
-- small Roblox doubles; no timing/physics implementation is substituted.
table.freeze=function(t)return t end
math.clamp=function(x,a,b)return math.max(a,math.min(b,x))end
local function eq(a,b)assert(a==b,tostring(a)..' != '..tostring(b))end
local function node(t) t=t or {};function t:WaitForChild(k)return assert(self[k],k)end;return t end
local modules={}
require=function(k)return assert(modules[k],tostring(k))end
local registry={aliases={old_bridge='bridge'},assets={bridge={surfaceMaterial='wood'},hill={surfaceMaterial='grass'},sand={surfaceMaterial='sand'},glass={surfaceMaterial='glass'},plain={surfaceMaterial='default'},snow={surfaceMaterial='snow'}}}
modules.registry=registry
local src=assert(io.open('src/shared/world/LocationSurfaceMaterialResolver.luau','r')):read('*a')
-- This pre-existing Luau module only needs its three annotations removed.
src=src:gsub('slug: string%?', 'slug'):gsub('part: BasePart%?', 'part'):gsub('%)%: any%?', ')'):gsub('%)%: %(any%?, boolean%)', ')'):gsub('ancestor: Instance%?', 'ancestor')
script={Parent={LocationAssetRegistry='registry'}}
modules.resolver=assert(load(src,'LocationSurfaceMaterialResolver'))()
local world=node({LocationSurfaceMaterialResolver='resolver'})
local audio=node({SoundEnvironmentData='data',SurfaceSoundMaterial='surface',SoundMarkerClock='clock'})
local shared=node({world=world,audio=audio});audio.Parent=shared
script={Parent=audio}
local surface=dofile('src/shared/audio/SurfaceSoundMaterial.luau');modules.surface=surface
local function instance(kind,attrs,parent,group)
    return {Parent=parent,CollisionGroup=group or 'Default',GetAttribute=function(_,k)return (attrs or {})[k]end,IsA=function(_,k)return kind==k end}
end
local terrain=instance('Terrain')
local bridge=instance('BasePart',{},instance('Model',{Game1DecoAssetSlug='old_bridge'}))
local grass=instance('BasePart',{},instance('Model',{LandscapeAssetSlug='hill'}))
local sand=instance('BasePart',{},instance('Model',{Game1DecoAssetSlug='sand'}))
local glass=instance('BasePart',{},instance('Model',{Game1DecoAssetSlug='glass'}))
local function classify(part,material,source,family)local a,b=surface.Classify(part,{Name=material});eq(a,source);eq(b,family)end
for mat,family in pairs({Ground='ground',Mud='ground',Grass='grass',LeafyGrass='grass',Snow='snow',Glacier='snow',Sand='sand',Rock='stone',Brick='stone',Slate='stone',Metal='metal',DiamondPlate='metal',WoodPlanks='wood'})do classify(terrain,mat,'terrain',family)end
classify(terrain,'Water','terrain',nil)
-- Complete native material families (both Terrain and hand-built Parts).
local nativeFamilies={ground={'Ground','Mud','Sandstone'},grass={'Grass','LeafyGrass'},snow={'Snow','Ice','Glacier'},sand={'Sand','Salt'},stone={'Rock','Slate','Basalt','CrackedLava','Limestone','Granite','Marble','Concrete','Brick','Cobblestone','Pavement','Pebble','Asphalt','CeramicTiles','ClayRoofTiles','RoofShingles','Plaster'},metal={'Metal','CorrodedMetal','DiamondPlate','Foil'},wood={'Wood','WoodPlanks'}}
local nativeBridge=instance('Model')
local nativeDeck=instance('BasePart',{},nativeBridge)
local nativePillar=instance('BasePart',{},nativeBridge)
for family,materials in pairs(nativeFamilies) do
    for _,material in ipairs(materials) do
        classify(terrain,material,'terrain',family)
        classify(nativeDeck,material,'assets',family)
    end
end
for _,material in ipairs({'Plastic','SmoothPlastic','Neon','Fabric','Glass','ForceField','Air','Water','Cardboard','Carpet','Leather','Rubber','FutureMaterial'}) do
    classify(terrain,material,'terrain',nil)
    classify(nativePillar,material,'assets',nil)
end
-- Managed identities and explicit semantic defaults never fall back to native.
classify(bridge,'Limestone','assets','wood')
classify(instance('BasePart',{},instance('Model',{Game1DecoAssetSlug='plain'})),'Wood','assets',nil)
classify(instance('BasePart',{},instance('Model',{Game1DecoAssetSlug='missing'})),'Wood','assets',nil)
classify(instance('BasePart',{Game1LocationSurfaceMaterial='default'}),'Metal','assets',nil)
classify(instance('BasePart',{Game1LocationCollisionOwned=true}),'Wood','assets',nil)
classify(instance('BasePart',{Game1HouseCollisionOwned=true}),'Limestone','assets',nil)
classify(instance('BasePart',{Game1DecoAssetSlug='',LandscapeAssetSlug='hill'}),'Wood','assets','grass')
classify(instance('BasePart',{Game1LocationSurfaceMaterial='wood',Game1LocationCollisionOwned=true}),'Metal','assets','wood')

classify(bridge,'SmoothPlastic','assets','wood')
classify(grass,'SmoothPlastic','assets','grass')
classify(sand,'SmoothPlastic','assets','sand')
classify(instance('BasePart',{},instance('Model',{Game1DecoAssetSlug='snow'})),'SmoothPlastic','assets','snow')
classify(glass,'Wood','assets',nil) -- explicit semantic material wins
classify(instance('BasePart',{Game1LocationSurfaceMaterial='stone'},instance('Model',{Game1DecoAssetSlug='bridge'})),'SmoothPlastic','assets','wood') -- registry beats stale attr
classify(instance('BasePart',{Game1LocationSurfaceMaterial='soil'}),'SmoothPlastic','assets','ground')
classify(instance('BasePart'),'Metal','assets','metal')
classify(instance('BasePart',{Game1HouseCollisionOwned=true}),'SmoothPlastic','assets',nil)
classify(instance('BasePart',{},nil,'Game1ActorBodies'),'Metal',nil,nil)
local function cue(group,distance)return {event='step',group=group,variants={{distance=distance,volume=.5}}}end
local tg,ag,aw,ast=cue(':terrain_grass:step',100),cue(':asset_grass:step',120),cue(':boots_wood:step',80),cue(':boots_stone:step',90)
-- Legacy decoder uses the same provisional choice as the authoring migration.
eq(surface.Bindings({terrain={grass='tg'},assets={grass='ag',wood='aw'}}).grass,'tg')
eq(surface.Bindings({terrain={grass='tg'},assets={grass='ag',wood='aw'}}).wood,'aw')
modules.data={materials={surface={grass='tg',wood='aw',stone='ast'}},cues={tg=tg,aw=aw,ast=ast}}
local rayCount,hit,expectedModel,expectedGroup=0,nil,nil,nil
local Workspace={Raycast=function(_,origin,dir,params)
    rayCount=rayCount+1;eq(params.RespectCanCollide,true);eq(params.IgnoreWater,true)
    eq(params.FilterType,'exclude');eq(params.FilterDescendantsInstances[1],expectedModel);eq(params.CollisionGroup,expectedGroup)
    assert(math.abs(dir.Y+3.45)<.00001,dir.Y);eq(origin.Y,2.8)
    return hit
end}
local function vec(x,y,z)return {X=x,Y=y,Z=z}end
Vector3={new=vec};RaycastParams={new=function()return{}end};Enum={RaycastFilterType={Exclude='exclude'}}
game={GetService=function(_,k)return ({Workspace=Workspace,ReplicatedStorage=node({Game1Shared=shared})})[k]end}
local Run=dofile('src/client/audio/RunSurfaceSound.luau')
local nav=instance('BasePart',{},nil,'Game1ActorBodies');nav.Position=vec(0,2.8,0);nav.Size=vec(2,2,1)
local root=instance('BasePart');root.Position=vec(0,1,0);root.Size=vec(2.2,2,1.4)
local player={FindFirstChild=function(_,name)return ({NavigationRoot=nav,RootCollider=root})[name]end}
local npcRoot=instance('BasePart',{},nil,'Game1NonPlayerBodies');npcRoot.Position=vec(0,2.8,0);npcRoot.Size=vec(2,2,1)
local npc={FindFirstChild=function(_,name)return name=='HumanoidRootPart' and npcRoot or nil end,FindFirstChildOfClass=function(_,class)eq(class,'Humanoid');return {HipHeight=1.8}end}
local step={event='step',time=.2,group=':default:step',surfaceGain=.4,variants={{distance=40,volume=.4}}}
local unique={event='step',time=.2,group='guardian::step',variants={{}}}
local attack={event='attack',time=.2,group=':sword:attack',variants={{}}}
local row={slot='run',markers={step,unique}}
local function setHit(part,material,normal)hit=part and {Instance=part,Material={Name=material},Normal={Y=normal or 1}} or nil end
expectedModel=player;expectedGroup=nav.CollisionGroup
setHit(terrain,'Grass')
local sample=Run.ForSample(player,row);eq(sample(unique),unique);eq(sample(attack),attack);eq(rayCount,0)
local chosen,gain=sample(step);eq(chosen,tg);eq(gain,.4);eq(sample(step),tg);eq(rayCount,1)
setHit(grass,'SmoothPlastic');eq(Run.ForSample(player,row)(step),tg);eq(rayCount,2)
setHit(bridge,'SmoothPlastic');eq(Run.ForSample(player,row)(step),aw);eq(rayCount,3)
setHit(terrain,'Sand');eq(Run.ForSample(player,row)(step),step);eq(rayCount,4)
setHit(nil);eq(Run.ForSample(player,row)(step),step);eq(rayCount,5)
setHit(terrain,'Grass',.1);eq(Run.ForSample(player,row)(step),step);eq(rayCount,6)
setHit(terrain,'Grass');local same={event='step',group=tg.group,surfaceGain=.5};eq(Run.ForSample(player,row)(same),same);eq(rayCount,7)
eq(Run.ForSample(player,{slot='walk'}),nil);eq(Run.ForSample(player,{slot='attack'}),nil)
expectedModel=npc;expectedGroup=npcRoot.CollisionGroup;eq(Run.ForSample(npc,row)(step),tg);eq(rayCount,8)
eq(Run.Radius({clipRadius=40,clips={a=row}}),100);eq(Run.Radius({clipRadius=150,clips={a=row}}),150)
eq(Run.Radius({clipRadius=40,clips={a={slot='run',markers={unique}}}}),40)
eq(Run.Radius({clipRadius=40,clips={a={slot='walk',markers={step}}}}),40)
local warm={};Run.AppendWarmCues({clips={a=row}},warm);eq(#warm,3);eq(warm[1],tg);eq(warm[2],ast);eq(warm[3],aw);eq(rayCount,8)
local none={};Run.AppendWarmCues({clips={a={slot='run',markers={unique}}}},none);eq(#none,0)
-- Actual M798b crossing is still the source of the event; surface changes
-- between the two markers of a single run cycle, without a new clock.
modules.clock=dofile('src/shared/audio/SoundMarkerClock.luau')
local Sampler=dofile('src/client/audio/TrackCueSampler.luau')
local state={};local track={IsPlaying=true,Length=1,Speed=.5,TimePosition=.1,Looped=true}
local step2={event='step',time=.7,group=step.group,variants=step.variants}
local run={slot='run',markers={step,step2}}
local heard={};local function tick(dt,fresh)
    local select=Run.ForSample(npc,run)
    Sampler.Step(state,track,run,dt,'all',fresh,false,function(m)heard[#heard+1]=select(m)end)
end
local prior=rayCount;tick(.03,true);eq(rayCount,prior);eq(#heard,0)
setHit(terrain,'Grass');track.TimePosition=.21;tick(.22,false);eq(heard[1],tg);eq(rayCount,prior+1)
setHit(bridge,'SmoothPlastic');for i=22,71 do track.TimePosition=i/100;tick(.02,false) end
eq(#heard,2);eq(heard[2],aw);eq(rayCount,prior+2)
-- Hand-built Roblox bridge, changing material per physical hit; the same
-- run selector works with no registry entry, and never needs another ray.
local count=rayCount
setHit(nativeDeck,'WoodPlanks');eq(Run.ForSample(npc,row)(step),aw);eq(rayCount,count+1)
setHit(nativePillar,'Limestone');eq(Run.ForSample(npc,row)(step),ast);eq(rayCount,count+2)
setHit(nativePillar,'Grass');eq(Run.ForSample(npc,row)(step),tg);eq(rayCount,count+3)
-- M800g: old Earth bindings are still usable, native overrides do not leak
-- into registered assets, and warm-up follows the same migrated bank.
local ground=cue(':boots_earth:step',75)
modules.data={materialCategories={Limestone='ground',WoodPlanks='stone',Grass=''},materials={surface={earth='g',stone='ast',wood='aw'}},cues={g=ground,ast=ast,aw=aw}}
local remapped=dofile('src/client/audio/RunSurfaceSound.luau')
local beforeOverrides=rayCount
setHit(terrain,'Limestone');eq(remapped.ForSample(npc,row)(step),ground)
setHit(nativePillar,'Limestone');eq(remapped.ForSample(npc,row)(step),ground)
setHit(nativeDeck,'WoodPlanks');eq(remapped.ForSample(npc,row)(step),ast)
setHit(bridge,'WoodPlanks');eq(remapped.ForSample(npc,row)(step),aw)
setHit(grass,'Limestone');eq(remapped.ForSample(npc,row)(step),step) -- authored grass stays grass
setHit(terrain,'Grass');eq(remapped.ForSample(npc,row)(step),step)
setHit(terrain,'Sandstone');eq(remapped.ForSample(npc,row)(step),ground)
eq(rayCount,beforeOverrides+7)
local prepared={};remapped.AppendWarmCues({clips={a=row}},prepared);eq(#prepared,3);eq(prepared[1],ground)
eq(surface.Bindings({terrain={earth='ground-old'},assets={ground='other'}}).ground,'ground-old')
-- M800i: independent source mapping, including explicit fallback and missing map.
local sand=cue(':boots_sand:step',75)
modules.data={materialCategories={terrain={Limestone='sand',WoodPlanks=''},parts={Limestone='stone',WoodPlanks='stone'}},materials={surface={ground='g',sand='sand',stone='ast',wood='aw'}},cues={g=ground,sand=sand,ast=ast,aw=aw}}
local split=dofile('src/client/audio/RunSurfaceSound.luau')
local splitCount=rayCount
setHit(terrain,'Limestone');eq(split.ForSample(npc,row)(step),sand)
setHit(nativePillar,'Limestone');eq(split.ForSample(npc,row)(step),ast)
setHit(terrain,'WoodPlanks');eq(split.ForSample(npc,row)(step),step)
setHit(nativeDeck,'WoodPlanks');eq(split.ForSample(npc,row)(step),ast)
setHit(bridge,'Limestone');eq(split.ForSample(npc,row)(step),aw)
eq(rayCount,splitCount+5)
modules.data.materialCategories={terrain={Limestone='ground'}}
local oneSource=dofile('src/client/audio/RunSurfaceSound.luau')
setHit(nativePillar,'Limestone');eq(oneSource.ForSample(npc,row)(step),ast)
local finalCount=rayCount
modules.data={cues={}};local disabled=dofile('src/client/audio/RunSurfaceSound.luau');eq(disabled.ForSample(player,row),nil);eq(disabled.Radius({clipRadius=40}),40);eq(rayCount,finalCount)
print('M799 real classification/physical probe/actual crossing: terrain, asset, alias, LOD-style collider, fallback, gain, radius, no extra query OK')
