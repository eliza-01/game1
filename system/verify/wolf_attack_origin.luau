-- Executed within the same engine-double scope as authored spawns and melee target tests.
local Origin=require(path('MonsterAttackOrigin'))
local Initial=require(path('MonsterInitialAttributes'))
local Target=require(path('MonsterTargetPolicy'))
local Pursuit=require(path('ActorAttackPursuit'))
local Executor=require(path('ActorAttackExecutor'))
local Timeline=require(path('AttackTimelineConfig'))
local profile=require(path('MonsterAnimationRegistry')).profiles.wolf_01
local definition={slug='wolf_01',modelAssetId='102787795073008',stats={},behavior={}}
local template={GetScale=function() return 1 end}
local resolved={definition=definition,kind='Monster',profile=profile,template=template}
local function actor()
    local model=Instance.new('Model')
    Initial.Apply(model,definition,{balanceId='monster_0005',deathChase=false},'wolf-fixture')
    model:SetAttribute('Game1MnpcKind','Monster')
    return model
end
local before,after=actor(),actor()
assert(before:GetAttribute('MonsterAttackRadius')==10)
Origin.Apply(after,resolved)
assert(after:GetAttribute('MonsterAuthoredAttackRadius')==10 and after:GetAttribute('MonsterAttackRadius')==10.75)
assert(after:GetAttribute('HP')==before:GetAttribute('HP') and after:GetAttribute('Damage')==before:GetAttribute('Damage'))
local fallback={
    {kind='NPC',definition=definition,profile=profile},
    {kind='Monster',definition=definition,profile=profile,stub=true},
    {kind='Monster',definition={slug='wolf_01',modelAssetId='other'},profile=profile},
    {kind='Monster',definition=definition,template=template,profile={slots={attack={{assetId='other',clipId='monster__wolf_01__attack__01'}}}}},
    {kind='Monster',definition=definition,profile=profile,template={GetScale=function() return 1.3 end}},
    {kind='Monster',definition={slug='mandragora',modelAssetId='102787795073008'},profile=profile},
}
for _,row in ipairs(fallback) do
    local other=actor()
    Origin.Apply(other,row)
    assert(other:GetAttribute('MonsterAttackRadius')==10)
end
local ranged=actor()
ranged:SetAttribute('MonsterCombatType','ranged')
ranged:SetAttribute('MonsterAttackRadius',40)
Origin.Apply(ranged,resolved)
assert(ranged:GetAttribute('MonsterAttackRadius')==40)
local target=Instance.new('Model')
target.root={Position=Vector3.new(30,0,0),AssemblyLinearVelocity=Vector3.zero}
target:SetAttribute('LifeState','Alive')
target:SetAttribute('Damageable',true)
target:SetAttribute('HP',100)
local function agent(model)
    local controlled={Parent={}}
    function controlled:Move(direction) self.direction=direction end
    local root={Position=Vector3.zero,Parent={}}
    return {model=model,root=root,target=target,active=true,attackSerial=0,
        nextAttackAt=0,humanoid=controlled,attackPursuit=Pursuit.new(root,controlled),
        poseBinding={IsReady=function() return true end}}
end
local original,pinned=agent(before),agent(after)
local priorStand=30-Target.DirectChaseGoal(original,target.root.Position).X
local newStand=30-Target.DirectChaseGoal(pinned,target.root.Position).X
assert(priorStand==8.75 and newStand==9.5)
assert(priorStand-9<0 and newStand-9==.5,'Nominal strike must no longer cross the target center')
-- A one-stud short MoveTo arrival still ends within exact hit reach.
assert(newStand+1<Target.AttackRadius(pinned))
target.root.Position=Vector3.new(10.2,0,0)
assert(original.attackPursuit:Step(target.root,Target.AttackRadius(original),20))
assert(not pinned.attackPursuit:Step(target.root,Target.AttackRadius(pinned),20),'No unnecessary push-in along an already-valid bite')
target.root.Position=Vector3.new(10.5,0,0)
assert(not Target.CanBeginTargetedCast(original,target) and Target.CanBeginTargetedCast(pinned,target))
obstaclesClear=false
assert(not Target.CanBeginTargetedCast(pinned,target))
obstaclesClear=true
local attack=profile.slots.attack[1]
local timing=assert(Timeline.ResolveRuntime(attack.clipId,100))
local function begin()
    table.clear(work)
    return Executor.Begin(pinned,target,attack,100,timing,{StopNavigation=noop},
        {prefix='Monster',lastDamageAttribute='LastMonsterAttackDamage',target=Target,NormalHitConnects=Target.CommittedAttackConnects,SetState=noop,
            PlayAttack=noop,StopAttack=noop,OnFinish=noop},timing.duration,false)
end
assert(begin() and #work==2 and timing.events.Hit.time==work[1].seconds and target:GetAttribute('HP')==100)
target.root.Position=Vector3.new(10.76,0,0)
work[1].callback()
assert(target:GetAttribute('HP')==100-after:GetAttribute('Damage') and after:GetAttribute('MonsterAttackPhase')=='Hit')
assert(not Target.CanBeginTargetedCast(pinned,target),'Cannot START outside reach')
work[2].callback()
target.root.Position=Vector3.new(10.5,0,0)
pinned.nextAttackAt=0
assert(begin())
work[1].callback()
assert(target:GetAttribute('HP')==100-2*after:GetAttribute('Damage') and after:GetAttribute('MonsterAttackPhase')=='Hit')
work[2].callback()
pinned.nextAttackAt=0;assert(begin());obstaclesClear=false;target.root.Position=Vector3.new(20,0,0);work[1].callback();assert(after:GetAttribute('MonsterAttackPhase')=='Miss' and target:GetAttribute('HP')==100-2*after:GetAttribute('Damage'));obstaclesClear=true;work[2].callback()
print('PASS calibrated wolf: 8.75 → 9.50 chase separation, no inward pursuit at 10.2, committed attack outside reach hits; blocked contact misses; other actors unchanged')

