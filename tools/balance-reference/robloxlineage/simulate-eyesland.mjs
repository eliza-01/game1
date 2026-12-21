// Read-only calibration: node tools/balance-reference/robloxlineage/simulate-eyesland.mjs [--json]
import {readFileSync} from 'node:fs';
import {LuauState} from 'luau-web';

const here = path => readFileSync(new URL(path, import.meta.url), 'utf8');
const read = path => here('../../../' + path);
const catalog = JSON.parse(here('./catalog.json'));
if (catalog.schemaVersion !== 1 || !['weapons', 'monsters', 'humanFighter'].every(k => Array.isArray(catalog[k]))) {
    throw Error('Expected the separate RobloxLineage reference catalog (schema 1)');
}
const levels = [1, 5, 10, 20, 30, 35];
const supported = {SWORD:'sword', DAGGER:'dagger', BIGSWORD:'bigsword', BOW:'bow', DUAL:'dualswords'};
const selectedWeapons = {};
const omittedTypes = [];
for (const row of catalog.weapons) {
    const sourceType = String(row.weaponType).toUpperCase();
    const gameType = supported[sourceType];
    if (!gameType) { omittedTypes.push(sourceType); continue; }
    if (!Number.isFinite(row.pAtk) || row.pAtk <= 0) continue;
    const saved = selectedWeapons[gameType];
    if (!saved || row.pAtk < saved.pAtk || (row.pAtk === saved.pAtk && row.id < saved.id)) selectedWeapons[gameType] = row;
}
const data = {levels, weapons:selectedWeapons, monsters:catalog.monsters, fighter:catalog.humanFighter};
const finiteLua = value => {
    if (value === null) return 'nil';
    if (Array.isArray(value)) return '{' + value.map(finiteLua).join(',') + '}';
    if (typeof value === 'object') {
        return '{' + Object.entries(value).map(([k,v]) => '[' + JSON.stringify(k) + ']=' + finiteLua(v)).join(',') + '}';
    }
    if (typeof value === 'number' && !Number.isFinite(value)) throw Error('Invalid reference number');
    return JSON.stringify(value);
};

const paths = {
    Balance:'src/shared/balance/Balance.luau',
    BalanceRegistry:'src/shared/balance/BalanceRegistry.luau',
    MonsterRarityBalance:'src/shared/balance/MonsterRarityBalance.luau',
    EquipmentGrade:'src/shared/balance/EquipmentGrade.luau',
    CriticalStats:'src/shared/balance/CriticalStats.luau',
    CharacterStatsConfig:'src/shared/character/CharacterStatsConfig.luau',
    CharacterStatsService:'src/server/character/CharacterStatsService.luau',
    CharacterMovementConfig:'src/shared/character/CharacterMovementConfig.luau',
    ActorHomeLeash:'src/server/actor/ActorHomeLeash.luau',
    MonsterDeathChasePolicy:'src/server/monster/MonsterDeathChasePolicy.luau',
    MonsterInitialAttributes:'src/server/monster/MonsterInitialAttributes.luau',
    AttackConfig:'src/shared/combat/AttackConfig.luau',
    DamageService:'src/server/combat/DamageService.luau',
    AttackTimelineConfig:'src/shared/combat/AttackTimelineConfig.luau',
    AttackTimelineData:'src/shared/combat/AttackTimelineData.luau',
    CharacterAttackCadence:'src/shared/combat/CharacterAttackCadence.luau',
    CharacterAttackHitEnd:'src/shared/combat/CharacterAttackHitEnd.luau',
    MeleeHitPlan:'src/shared/combat/MeleeHitPlan.luau',
    WeaponRegistry:'src/shared/weapon/WeaponRegistry.luau',
    WeaponAttackMovement:'src/shared/weapon/WeaponAttackMovement.luau',
    MonsterAnimationRegistry:'src/shared/monster/MonsterAnimationRegistry.luau',
    AnimationSpeedScaling:'src/shared/animation/AnimationSpeedScaling.luau',
    AnimationScalingFormula:'src/shared/animation/AnimationScalingFormula.luau',
    AnimationScalingPolicy:'src/shared/animation/AnimationScalingPolicy.luau',
    AnimationScalingDebugOverrides:'src/shared/animation/AnimationScalingDebugOverrides.luau',
    AnimationSpeedScalingRegistry:'src/shared/animation/AnimationSpeedScalingRegistry.luau',
    ActorAttackTiming:'src/server/actor/ActorAttackTiming.luau',
    MonsterAttackExecutor:'src/server/monster/MonsterAttackExecutor.luau',
};
const fixture = String.raw`
local function noop() end
local print=noop -- Contact trace is off only in the isolated fixture; --json remains valid.
local function path(name)
    return {Name=name, WaitForChild=function(_,key) return path(key) end}
end
local folder=path('root')
folder.Parent=folder
local script={Parent=folder}
local workspace={GetAttribute=function() return nil end}
local game={GetService=function(_,key) return if key=='Workspace' then workspace else folder end}
-- Neutral body hits, deterministic no crits. All damage still uses the real DamageService.
local Random={new=function() return {NextNumber=function(_,_,upper) return upper end} end}
local Vector3={new=function(x,y,z) return {X=x,Y=y,Z=z} end}
local function model(name)
    local attrs={}
    return {Name=name, GetAttribute=function(_,k) return attrs[k] end,
        SetAttribute=function(_,k,value) attrs[k]=value end}
end
local factories={}
local cache={
    GameplayTestIsolation={Allows=function() return true end},
    CharacterHealing={OnDamage=noop},
    GameplayCombatReport={Damage=noop},
    CombatFeedbackService={PublishDamage=noop},
    CombatStateService={ActivatePair=noop},
    ActorDamageSignals={Publish=noop},
    MonsterNavigationTrace={},
    MonsterTargetPolicy={},
    MonsterCombatState={},
    MonsterCombatPresentation={WeightedRow=function(rows) return rows[1] end},
    MonsterRangedRetreat={IsRanged=function() return false end},
    MonsterSkillCast={TryBegin=function() return false end},
    ActorAttackExecutor={Begin=function(_,_,_,_,timing,_,_,cycle,ranged)
        assert(not ranged and cycle==timing.duration and timing.events.Hit)
        return {cycle=cycle,hits={{time=timing.events.Hit.time,index=1,count=1}}}
    end},
}
local function require(ref)
    local key=ref.Name
    if not cache[key] then cache[key]=assert(factories[key],key)() end
    return cache[key]
end
` + Object.entries(paths).map(([key,path]) => 'factories.' + key + '=function()\n' + read(path) + '\nend\n').join('')
  + '\nlocal source=' + finiteLua(data) + '\n' + String.raw`
local Balance=require(path('Balance'))
local Stats=require(path('CharacterStatsService'))
local Initial=require(path('MonsterInitialAttributes'))
local Timeline=require(path('AttackTimelineConfig'))
local HitPlan=require(path('MeleeHitPlan'))
local Movement=require(path('WeaponAttackMovement'))
local MonsterAttack=require(path('MonsterAttackExecutor'))
local MonsterAnimations=require(path('MonsterAnimationRegistry'))
local Damage=require(path('DamageService'))
local stubKind,stubSlug=Balance.MonsterStub()
assert(stubKind=='Monster','This fixture requires a registered Monster template for exact timing')
local stubRows=assert(MonsterAnimations.profiles[stubSlug]).slots.attack
assert(#stubRows==1,'Use an unambiguous single attack clip for this deterministic fixture')
local monsters,fighters={},{}
for _,row in ipairs(source.monsters) do
    assert(not monsters[row.level],'Only the catalog selected ordinary monster per level belongs here')
    monsters[row.level]=row
end
for _,row in ipairs(source.fighter) do fighters[row.level]=row end

local function playerSchedule(player,kind)
    local set=Movement.AnimationSetForType(kind)
    assert(set~='unarmed','No weapon animation mapping')
    local clip='human_male__weapon__'..set..'__attack__01'
    local timing=assert(Timeline.ResolveCharacterRuntime(clip,player:GetAttribute('AttackSpeed')),clip)
    local hits=if kind=='bow'
        then {{time=assert(timing.events.Release).time,index=1,count=1}}
        else assert(HitPlan.Resolve(timing,kind=='dualswords'),clip)
    return {cycle=timing.duration,hits=hits}
end

local function duel(level,stock,base,foreignWeapon,foreignMob,fighter,armorApplied)
    local player=model('fighter')
    Stats.Initialize(player,level)
    local weapon=stock
    if foreignWeapon then
        local hp=if armorApplied then fighter.rawHP*fighter.armor/70 else fighter.rawHP
        player:SetAttribute('BaseMaxHP',hp)
        player:SetAttribute('BaseDamage',fighter.attack) -- Already level-scaled by the source.
        player:SetAttribute('BaseDefense',0)
        weapon=table.clone(stock)
        weapon.damage=foreignWeapon.pAtk*fighter.levelModifier
    end
    -- Exact current weapon modifier contract from WeaponEquipService.gameplayRow.
    Stats.ApplyModifiers(player,{Damage=Balance.WeaponDamage(weapon,0),AttackSpeed=weapon.attackSpeedDelta,
        CritChance=weapon.critChance-Balance.Rules.critChance})
    player:SetAttribute('HP',player:GetAttribute('MaxHP'))
    local mob=model('mob')
    Initial.Apply(mob,{slug=stubSlug,stats={},behavior={}}, {balanceId=base.id,deathChase=false},'reference')
    if foreignMob then
        assert(foreignMob.effectiveHp>0 and foreignMob.attack>0,'Missing positive source mob combat stats')
        mob:SetAttribute('Damage',foreignMob.attack)
        mob:SetAttribute('BaseMaxHP',foreignMob.effectiveHp)
        mob:SetAttribute('MaxHP',foreignMob.effectiveHp)
        mob:SetAttribute('HP',foreignMob.effectiveHp)
        assert(mob:GetAttribute('Defense')==0,'Effective HP cannot be combined with monster Armor')
    end
    local pSchedule=playerSchedule(player,stock.type)
    local mSchedule=assert(MonsterAttack.Begin({model=mob, attackRows=stubRows, nextAttackAt=0,
        poseBinding={IsReady=function() return true end}},player,nil,nil))
    local pHP,mHP=player:GetAttribute('HP'),mob:GetAttribute('HP')
    local pRaw,mRaw=player:GetAttribute('Damage'),mob:GetAttribute('Damage')
    local pCycle,pIndex,mCycle=0,1,0
    local hitCount,received=0,0
    local lastTime=0
    -- Player first on exact timestamp ties. Both start already in clear hit range.
    local crit={}
    for _=1,5000 do
        assert(not (pRaw<=0 and mRaw<=0),'Zero-damage fixture')
        local hit=pSchedule.hits[pIndex]
        local nextPlayer=pCycle*pSchedule.cycle+hit.time
        local nextMob=mCycle*mSchedule.cycle+mSchedule.hits[1].time
        if nextPlayer<=nextMob then
            if pIndex==1 then table.clear(crit) end
            local part=if hit.count>1 then {criticalByTarget=crit, index=hit.index,count=hit.count,distribute=HitPlan.Damage} else nil
            local _,killed,accepted=Damage.Apply(player,mob,pRaw,false,false,false,part)
            assert(accepted)
            hitCount+=1
            lastTime=nextPlayer
            if killed then break end
            pIndex+=1
            if pIndex>#pSchedule.hits then pIndex=1; pCycle+=1 end
        else
            local _,killed,accepted=Damage.Apply(mob,player,mRaw,false,false,false)
            assert(accepted)
            received+=1
            lastTime=nextMob
            if killed then break end
            mCycle+=1
        end
    end
    local finalPlayerHP=player:GetAttribute('HP')
    local finalMobHP=mob:GetAttribute('HP')
    assert(finalPlayerHP==0 or finalMobHP==0,'Contact budget exhausted before winner')
    return {winner=if finalMobHP==0 then 'player' else 'monster', seconds=lastTime,
        timeAfterFirstPlayerContact=if hitCount>0 then lastTime-pSchedule.hits[1].time else nil,
        startPlayerHP=pHP,startMonsterHP=mHP,damageTaken=pHP-finalPlayerHP,monsterHPLeft=finalMobHP,
        playerHits=hitCount,monsterHits=received,playerDamage=pRaw,monsterDamage=mRaw,
        playerFirst=pSchedule.hits[1].time,monsterFirst=mSchedule.hits[1].time,
        playerCycle=pSchedule.cycle,monsterCycle=mSchedule.cycle}
end

for _,level in ipairs(source.levels) do
    local fighter,foreignMob=fighters[level],monsters[level]
    local nativeMob=Balance.MonsterAt(level,'melee')
    assert(nativeMob and fighter and foreignMob,'Missing sample combat profile Lv.'..level)
    for _,kind in ipairs({'sword','dagger','bigsword','bow','dualswords'}) do
        local stock=nil
        for _,w in ipairs(Balance.Weapons) do
            if w.type==kind and w.level==level and (not stock or w.damage<stock.damage) then stock=w end
        end
        local weapon=source.weapons[kind]
        if stock and weapon then
            emit(level,kind,stock.id,weapon,nativeMob.id,foreignMob,fighter,
                duel(level,stock,nativeMob),
                duel(level,stock,nativeMob,weapon,foreignMob,fighter,false),
                duel(level,stock,nativeMob,weapon,foreignMob,fighter,true))
        end
    end
end
`;
const results=[];
const plain = v => typeof v?.keys === 'function'
    ? Object.fromEntries([...v.keys()].map(k=>[k,plain(v.get(k))])) : v;
const vm=await LuauState.createAsync({
    emit:(level,kind,stock,weapon,currentMonster,sourceMonster,fighter,current,isolated,withArmor) =>
        results.push({level,kind,stock,weapon:plain(weapon),currentMonster,sourceMonster:plain(sourceMonster),
            fighter:plain(fighter),current:plain(current),isolated:plain(isolated),withArmor:plain(withArmor)}),
});
try {
    await vm.loadstring(fixture,'isolated-eyesland-lineage',true)();
} finally {
    vm.destroy();
}
if (results.length<levels.length*4) throw Error('Missing comparable class/level fixtures; do not treat as PASS');
const sample={model:'native Eyesland timing, neutral clear-range body attacks; raw source HP and optional once-folded Armor',
    supported:Object.keys(selectedWeapons), unsupported:[...new Set(omittedTypes)].sort(), results};
if (process.argv.includes('--json')) {
    console.log(JSON.stringify(sample,null,2));
} else {
    const metric = r => (r.winner==='player'?'win ':'loss ') + r.seconds.toFixed(2) + 's / ' + r.damageTaken.toFixed(1) + ' HP';
    const interval = ms => Number.isFinite(ms) && ms>0 ? (ms/1000).toFixed(2) : '—';
    console.table(results.map(r=>({
        lvl:r.level, weapon:r.kind+' #'+r.weapon.id, monster:r.sourceMonster.name+' #'+r.sourceMonster.npcId,
        EHP:r.sourceMonster.effectiveHp, 'Eyesland control':metric(r.current), 'reference raw HP':metric(r.isolated),
        'reference with Armor':metric(r.withArmor),
        'source cycle weapon/mob s':interval(r.weapon.weaponDelayMs)+' / '+interval(r.sourceMonster.baseAttackIntervalMs),
    })));
    console.log('Resolved '+results.length+' matchups ('+results.length*3+' duels). No Studio Play/Published Runtime; no active balance changed.');
    console.log('Source classes without an exact Eyesland weapon mapping: '+sample.unsupported.join(', ')+'. Eyesland Axe is not treated as Lineage Blunt.');
}

