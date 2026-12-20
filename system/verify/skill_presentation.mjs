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
return true
`;
  assert.deepEqual(await vm.loadstring(`local function loadPresentation()\n${module}\nend\n${spec}`,'skill-presentation',true)(),[true]);
  console.log('PASS: skill presentation start, stale/refused casts, terminal, respawn, fallback');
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
