// Exercise the real isolated presentation lifecycle and compile the Roblox adapters.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState} = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const root = new URL('../../', import.meta.url);
const read = file => readFileSync(new URL(file, root),'utf8');
const vm = await LuauState.createAsync();
try {
  for (const file of [
    'src/client/init.client.luau',
    'src/client/character/animation/CharacterAnimationController.luau',
    'src/client/character/animation/AnimationResolver.luau',
    'src/shared/character/CharacterStandAnimationCatalog.luau',
    'src/client/combat/BuffCastVisuals.luau',
  ]) vm.loadstring(read(file), file, true);
  const module = read('src/client/character/SkillPresentation.luau');
  const spec = String.raw`
local P = loadPresentation()
local first, second = {Parent=true}, {Parent=true}
local player, now = {Character=first}, 100
local opened, closed, timers = {}, {}, {}
local function adapter(kind)
    return function(actor, selection, serial, skillId)
        assert(skillId=="sweet_home")
        if kind=="animation" then assert(selection.scope=="skill" and selection.slot==skillId.."_cast") end
        table.insert(opened, kind..":"..tostring(serial))
        return function() table.insert(closed, kind..":"..tostring(serial)) end
    end
end
local selected = {vfx="cast-aura",animation={scope="skill",slot="sweet_home_cast",variant=1},sound="approved"}
local s = P.Create(player, function() return now end, function(_,fn) table.insert(timers,fn) end,
    function(id) return if id=="sweet_home" then {presentation=selected} else nil end,
    {vfx=adapter("vfx"),animation=adapter("animation"),sound=adapter("sound")})
local function frame(status, serial, actor, endsAt, id)
    return {status=status,serial=serial,character=actor,skillId=id or "sweet_home",endsAt=endsAt}
end
s.OnState(frame("failed",0,first))
s.OnState(frame("started",1,first,98)) -- expired cast
s.OnState(frame("started",2,second,103)) -- not our character
assert(#opened==0)
s.OnState(frame("started",2,first,103))
s.OnState(frame("started",2,first,103)) -- replay
assert(#opened==3 and opened[1]=="vfx:2" and opened[3]=="sound:2" and #timers==1)
s.OnState(frame("resolved",1,first))
s.OnState(frame("failed",2,second))
assert(#closed==0)
s.OnState(frame("failed",2,first))
assert(#closed==3 and closed[2]=="animation:2")
s.OnState(frame("started",3,first,103))
timers[1]() -- previous fallback timer
assert(#closed==3)
s.RemoveCharacter(first)
player.Character=second
s.OnState(frame("started",4,first,103)) -- old character delayed packet
s.OnState(frame("started",4,second,103))
timers[2]()
assert(#opened==9 and #closed==6)
timers[3]() -- missing terminal packet still cleans up
assert(#closed==9)
s.OnState(frame("started",5,second,103,"unconfigured"))
assert(#opened==9)
s.Reset()

local durations, barCloses, effectCloses, effectTimers = {}, 0, 0, {}
local p = P.Create(player, function() return now end, function(_,fn) table.insert(effectTimers,fn) end,
    function(id) return if id=="sweet_home" then {presentation={vfx="cast-aura"}} else nil end,
    {progress=function(actor, milliseconds)
        assert(actor==player.Character)
        table.insert(durations,milliseconds)
        return function() barCloses+=1 end
    end, vfx=function() return function() effectCloses+=1 end end})
local function cast(status, serial, actor, start, finish, id)
    local packet = frame(status,serial,actor,finish,id)
    packet.serverTime = start
    p.OnState(packet)
end
now=101.5 -- a delayed start still gets the full local duration
cast("started",10,second,100,103)
cast("started",10,second,100,103)
cast("started",11,first,100,103) -- not the owner, does not consume serial
assert(#durations==1 and durations[1]==3000 and #effectTimers==1)
effectTimers[1]() -- existing VFX timer must not truncate the local bar
assert(effectCloses==1 and barCloses==0)
cast("resolved",9,second)
cast("failed",10,first)
assert(barCloses==0)
cast("resolved",10,second)
assert(effectCloses==1 and barCloses==1)
now=999 -- synchronised clock not needed for the timer, even without VFX config
cast("started",11,second,100,102,"no_presentation")
assert(durations[2]==2000)
cast("failed",11,second)
assert(barCloses==2)
cast("started",12,second,100,100) -- instant cast
assert(#durations==2)
cast("started",13,second,100,103)
p.RemoveCharacter(second)
assert(#durations==3 and barCloses==3)
return true
`;
  assert.deepEqual(await vm.loadstring(`local function loadPresentation()\n${module}\nend\n${spec}`,'skill-presentation',true)(),[true]);
  console.log('PASS: skill presentation start, stale/refused casts, terminal, respawn, fallback');

  const progress = read('src/client/character/CastProgressView.luau');
  const viewSpec = String.raw`
local instances={}
local function object(class)
    local self={ClassName=class}
    function self:IsA(kind) return class==kind end
    function self:SetAttribute(key,val) self[key]=val end
    function self:Destroy() self.destroyed=true;self.Parent=nil end
    table.insert(instances,self)
    return self
end
local TweenService={}
local tween
function TweenService:Create(fill,info,goal)
    local done
    tween={fill=fill,info=info,goal=goal}
    tween.Completed={Once=function(_,fn)
        done=fn
        return {Disconnect=function()done=nil end}
    end}
    function tween:Play() self.played=true end
    function tween:Cancel() self.cancels=(self.cancels or 0)+1 end
    function tween:Complete() self.fill.Size=self.goal.Size;if done then done() end end
    return tween
end
local modulePath={}
function modulePath:WaitForChild() return self end
local game={GetService=function(_,key) if key=="TweenService" then return TweenService end return modulePath end}
local function require()
    return {IsCustom=function(player)return player.custom end,Get=function(player)return player.root end}
end
local function vec(x,y,z) return {X=x,Y=y,Z=z} end
local UDim2={fromOffset=vec,fromScale=vec}
local Vector3={new=vec}
local Vector2={zero=vec(0,0)}
local Color3={fromRGB=vec}
local TweenInfo={new=function(time,style)return {time=time,style=style} end}
local Enum={EasingStyle={Linear="Linear"}}
local Instance={new=object}
local function loadView()
__MODULE__
end
local V=loadView()
local gui=object("PlayerGui")
local head=object("BasePart");head.Size=vec(1,2,1)
local actor={FindFirstChild=function(_,key)if key=="Head" then return head end end}
local player={Character=actor,FindFirstChildOfClass=function(_,key)if key=="PlayerGui" then return gui end end}
assert(V.Play(player,{},3000)==nil and #instances==2) -- never allocate for another character
local stop=assert(V.Play(player,actor,3000))
local bar=instances[3]
assert(bar.ClassName=="BillboardGui" and bar.Parent==gui and bar.Adornee==head)
assert(bar.Active==false and bar.WorldInputPassthrough==true and bar.Size.Y==5)
assert(tween.played and tween.info.time==3 and tween.info.style=="Linear")
assert(tween.fill.AnchorPoint.X==0 and tween.fill.Position.X==0 and tween.fill.Size.X==1 and tween.goal.Size.X==0)
tween:Complete()
assert(tween.fill.Size.X==0 and bar.destroyed and bar.Parent==nil)
stop();assert(tween.cancels==1) -- terminal after natural completion is harmless
local bone=object("Bone")
local carrier={FindFirstChild=function(_,key)if key=="head" then return bone end end}
local custom={FindFirstChild=function(_,key)if key=="rig_carrier" then return carrier end end}
player.Character=custom;player.custom=true
stop=assert(V.Play(player,custom,500))
local bar2=tween.fill.Parent.Parent
assert(bar2.Adornee==bone and tween.info.time==0.5)
stop();assert(bar2.destroyed and tween.cancels==1)
local root=object("BasePart");root.Size=vec(1,4,1)
local fallback={FindFirstChild=function() return nil end}
player.Character=fallback;player.root=root
stop=assert(V.Play(player,fallback,1000));assert(tween.fill.Parent.Parent.Adornee==root)
stop()
return true
`;
  assert.deepEqual(await vm.loadstring(viewSpec.replace('__MODULE__', () => progress), 'cast-progress-view', true)(), [true]);
  console.log('PASS: local overhead cast progress, left-anchor linear tween, completion/cancel, heads and root fallback');
  if (process.argv[2]) {
    const registry = readFileSync(process.argv[2], 'utf8');
    const merge = read('src/shared/character/CharacterAnimationVariantMerge.luau');
    const resolver = read('src/client/character/animation/AnimationResolver.luau');
    const stand = read('src/shared/character/CharacterStandAnimationCatalog.luau');
    const fixture = `
local function registryModule()
${registry}
end
local function mergeModule()
${merge}
end
local registry, merge = registryModule(), mergeModule()
local nameRef = {}
function nameRef:WaitForChild(name)
    if name=="Game1Shared" or name=="character" or name=="combat" or name=="dev" then return self end
    return name
end
local game={GetService=function() return nameRef end}
local script={Parent=nameRef}
local Random={new=function() return {} end}
local function require(name)
    if name=="CharacterAnimationRegistry" then return registry end
    if name=="CharacterAnimationVariantMerge" then return merge end
    return {}
end
local function resolverModule()
${resolver}
end
local function standModule()
${stand}
end
local R, S = resolverModule(), standModule()
local soloV2={human_male="rbxassetid://777002",human_female="rbxassetid://777003"}
for gender, solo in pairs(soloV2) do
    local actor={GetAttribute=function(_, key) if key=="CharacterArchetype" then return gender end end}
    local common=R.Resolve(actor,"skill",nil,"sweet_home_cast",1)
    assert(common.animationId=="rbxassetid://777001" and not common.looped)
    assert(R.Resolve(actor,"skill",nil,"sweet_home_cast",2).animationId==solo)
    assert(R.Resolve(actor,"skill",nil,"sweet_home_cast",3)==nil)
    assert(R.Resolve(actor,"base",nil,"sweet_home_cast",1)==nil)
    assert(#R.ListForCharacter(actor)==0)
    local candidates=S.List(registry,gender)
    assert(#candidates==2 and candidates[1].animationId==common.animationId and candidates[2].animationId==solo)
end
return true
`;
    assert.deepEqual(await vm.loadstring(fixture, 'skill-animation-registry', true)(), [true]);
    console.log('PASS: generated registry resolves own/Common skill cast variants only on demand');
  }
} finally { vm.destroy(); }
