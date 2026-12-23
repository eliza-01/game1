// Run actual Luau balance, spawn and presentation modules without launching Studio.
import {readFileSync} from 'node:fs';
import {LuauState} from 'luau-web';

const read = path => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
const paths = {
    Balance: 'src/shared/balance/Balance.luau',
    BalanceRegistry: 'src/shared/balance/BalanceRegistry.luau',
    EquipmentGrade: 'src/shared/balance/EquipmentGrade.luau',
    CriticalStats: 'src/shared/balance/CriticalStats.luau',
    CharacterMovementConfig: 'src/shared/character/CharacterMovementConfig.luau',
    MonsterDeathChasePolicy: 'src/server/monster/MonsterDeathChasePolicy.luau',
    ActorHomeLeash: 'src/server/actor/ActorHomeLeash.luau',
    MonsterInitialAttributes: 'src/server/monster/MonsterInitialAttributes.luau',
    MonsterTargetPolicy: 'src/server/monster/MonsterTargetPolicy.luau',
    MonsterAttackOrigin: 'src/server/monster/MonsterAttackOrigin.luau',
    MonsterAnimationRegistry: 'src/shared/monster/MonsterAnimationRegistry.luau',
    ActorAttackPursuit: 'src/server/actor/ActorAttackPursuit.luau',
    ActorAttackExecutor: 'src/server/actor/ActorAttackExecutor.luau',
    AttackTimelineData: 'src/shared/combat/AttackTimelineData.luau',
    AttackTimelineConfig: 'src/shared/combat/AttackTimelineConfig.luau',
    CharacterAttackCadence: 'src/shared/combat/CharacterAttackCadence.luau',
    DamageService: 'src/server/combat/DamageService.luau',
    GameplayWorldHuntingPlan: 'src/server/dev/GameplayWorldHuntingPlan.luau',
    GameplayGuidedPlan: 'src/server/dev/GameplayGuidedPlan.luau',
    MonsterSpawnRegistry: 'src/server/monster/MonsterSpawnRegistry.luau',
    RarityPalette: 'src/shared/balance/RarityPalette.luau',
    MonsterRarity: 'src/shared/monster/MonsterRarity.luau',
    WeaponRegistry: 'src/shared/weapon/WeaponRegistry.luau',
};
const publishedJSON = read(paths.MonsterSpawnRegistry).match(/:JSONDecode\(\[==\[([\s\S]*?)\]==\]\)/)?.[1];
if (!publishedJSON) throw Error('Expected generated MonsterSpawnRegistry JSON payload');
const serialize = value => {
    if (value === null) return 'nil';
    if (Array.isArray(value)) return '{' + value.map(serialize).join(',') + '}';
    if (typeof value === 'object') {
        return '{' + Object.entries(value).map(([k, v]) => '[' + JSON.stringify(k) + ']=' + serialize(v)).join(',') + '}';
    }
    return JSON.stringify(value);
};

const fixture = String.raw`
local function path(name)
    local p={Name=name}
    function p:WaitForChild(child) return path(child) end
    return p
end
local folder=path('root')
local script={Parent=table.clone(folder)}
script.Parent.Parent=folder
local attrsMt={__eq=function(a,b) return a[1]==b[1] and a[2]==b[2] and a[3]==b[3] end}
local Instance={new=function(kind)
    assert(kind=='Model')
    local attrs={}
    return {Parent={}, SetAttribute=function(_,k,v) attrs[k]=v end,GetAttribute=function(_,k) return attrs[k] end,
        GetAttributes=function() return table.clone(attrs) end,Destroy=function() end}
end}
local function vector(x,y,z) return setmetatable({x,y,z,X=x,Y=y,Z=z},attrsMt) end
function attrsMt.__index(v,key)
    local length=math.sqrt(v.X*v.X+v.Y*v.Y+v.Z*v.Z)
    if key=='Magnitude' then return length end
    if key=='Unit' then return vector(v.X/length,v.Y/length,v.Z/length) end
    if key=='Dot' then return function(a,b) return a.X*b.X+a.Y*b.Y+a.Z*b.Z end end
end
attrsMt.__add=function(a,b) return vector(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
attrsMt.__sub=function(a,b) return vector(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
attrsMt.__mul=function(v,n) return vector(v.X*n,v.Y*n,v.Z*n) end
local Vector3={new=vector,zero=vector(0,0,0)}
local Vector2={new=vector}
local RaycastParams={new=function() return {} end}
local Enum={RaycastFilterType={Exclude='exclude'}}
local Color3={fromRGB=function(r,g,b) return {r,g,b} end}
local builtinTypeof=typeof
local function typeof(value) return if getmetatable(value)==attrsMt then 'Vector3' else builtinTypeof(value) end
local services={CollectionService={GetTagged=function() return {} end},Workspace={Raycast=function() return nil end}}
local game={GetService=function(_,key) return services[key] or folder end}
local function noop() end
local Random={new=function() return {NextNumber=function(_,_,upper) return upper end} end}
local work={}
local task={delay=function(seconds, callback) table.insert(work,{seconds=seconds,callback=callback}) end,spawn=noop}
local obstaclesClear=true
local factories, cache={}, {
    ActorTargetRoot={Get=function(model) return model and model.root end},
    GameplayTestIsolation={Allows=function() return true end},
    PlayerSpatialIndex={},
    MonsterRecoveryGeometry={MeleeClear=function() return obstaclesClear end},
    MonsterBlockedPursuit={},
    AttackConfig={DebugLogs=false},
    CombatContactEvents={Actor=noop},
    HitEffectService={Publish=noop},
    CombatStateService={ActivatePair=noop},
    CombatFeedbackService={PublishDamage=noop,PublishMissOverPlayer=noop},
    ActorDamageSignals={Publish=noop},
    ActorFacingTracker={Track=noop,Stop=noop},
    CharacterHealing={OnDamage=noop},
    GameplayCombatReport={Damage=noop},
}
local function require(ref)
    local name=ref.Name
    if cache[name]==nil then cache[name]=assert(factories[name],name)() end
    return cache[name]
end
` + '\nservices.HttpService={JSONDecode=function(_,source) assert(source==' + JSON.stringify(publishedJSON)
    + '); return ' + serialize(JSON.parse(publishedJSON)) + ' end}\n'
    + Object.entries(paths).map(([name, path]) => 'factories.' + name + '=function()\n' + read(path) + '\nend\n').join('')
    + String.raw`
local b=require(path('Balance'))
local trials=require(path('GameplayGuidedPlan')).Build()
assert(#trials==30)
local groups={}
for _,trial in ipairs(trials) do
    local row=assert(b.Monster(trial.monsterId))
    assert(row.level==30 and trial.level==30 and trial.distance==36 and trial.count==1)
    assert(trial.monsterType=='melee' or trial.monsterType=='ranged')
    local key=trial.weaponType..':'..trial.monsterType
    groups[key]=(groups[key] or 0)+1
end
for _,count in pairs(groups) do assert(count==3) end
assert(b.Monster('skilled_poison')==nil and b.Skill('skill_poison')~=nil)
print('PASS GP: 30 regular trials, retired profiles absent, shared skill intact')
local palette=require(path('MonsterRarity'))
local weapons=require(path('WeaponRegistry'))
local tiers={'uncommon','rare','mystic','immortal','hero'}
local labels={'Uncommon','Rare','Mystic','Immortal','Hero'}
local colors={{101,182,107},{88,155,245},{182,122,241},{230,106,96},{233,188,85}}
assert(#b.RarityTiers==5 and table.isfrozen(b.RarityTiers))
assert(b.RarityLabel('common')=='Common' and b.RarityLabel('origin')==nil)
assert(b.RarityLabel('hard')==nil and b.RarityLabel('mythical')==nil and b.RarityLabel('legendary')==nil)
assert(b.RarityLabel(false)==nil and b.RarityLabel(nil)==nil)
assert(palette.StarColor('origin')==nil and palette.StarColor('common')==nil and palette.StarColor('hard')==nil)
for i,tier in ipairs(tiers) do
    assert(b.RarityTiers[i]==tier and b.RarityLabel(tier)==labels[i])
    local color=assert(palette.StarColor(tier),tier)
    assert(color[1]==colors[i][1] and color[2]==colors[i][2] and color[3]==colors[i][3])
end
assert(b.MonsterRarityOffsets==nil)
for slug,row in pairs(weapons.weapons) do
    assert(row.rarity=='common' or table.find(tiers,row.rarity),slug..' weapon model tier')
end
for _,row in ipairs(b.Weapons) do
    assert(row.rarity=='common' or table.find(tiers,row.rarity),row.id..' weapon balance tier')
end
` + [793, 794].map((number, i) => {
    const suffix = ['runtime', 'zones'][i];
    return 'do\n' + read('system/verify/studio_m' + number + '_monster_rarity_' + suffix + '.luau') + '\nend\n';
}).join('') + ['early_melee_projection','wolf_attack_origin'].map(name=>'\ndo\n'+read('system/verify/'+name+'.luau')+'\nend\n').join('');

const tintSource = read('src/server/monster/MonsterTintRuntime.luau');
const tintLod = read('src/client/actor/MnpcLodController.luau')
    .split('local function applyTint(record)')[1].split('local function createPart')[0];
const tintFixture = read('system/verify/monster_tint_runtime_m791.lua')
    .replace(/^table\.(freeze|clear)=.*$/gm, '')
    .replace('assert(loadfile(arg[1]))()', '(function()\n' + tintSource + '\nend)()')
    .replace('assert(loadfile(arg[2]))()(RS)',
        '(function(ReplicatedStorage)\nlocal function applyTint(record)' + tintLod + '\nreturn applyTint\nend)(RS)');

const state = await LuauState.createAsync({print: (...text) => console.log(...text)});
try {
    await state.loadstring(fixture, 'shared-rarity-runtime', true)();
    for (const tier of ['common','uncommon','rare','mystic','immortal','hero']) {
        const projected=fixture.replace(/(\["rarity"\] = ")[a-z]+(",)/g, '$1'+tier+'$2');
        await state.loadstring(projected, 'rarity-'+tier, true)();
    }
    const originalRegistry=read(paths.BalanceRegistry);
    const expandedRegistry='local base=(function()\n'+originalRegistry+'\nend)()\n'+
        'local expanded=table.clone(base); expanded.monsters=table.clone(base.monsters); local custom=table.clone(base.monsters[1]); custom.id="fixture_extra"; custom.damage=999999; table.insert(expanded.monsters,table.freeze(custom)); return table.freeze(expanded)';
    const expanded=fixture.replace(originalRegistry,expandedRegistry)+
        '\nassert(#b.ReferenceMonsters==70 and b.MonsterAt(1,"melee").id=="monster_0001" and b.Monster("fixture_extra").damage==999999)\nprint("PASS: new same-level profile leaves reference lookup intact")';
    await state.loadstring(expanded,'profile-creation-runtime',true)();
    await state.loadstring(tintFixture, 'shared-rarity-tint', true)();
} finally {
    state.destroy();
}
console.log('PASS shared progression and labels, matching star colors, tint identity, actual weapon and spawn projections');

