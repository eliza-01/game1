-- All monsters use authored combat reach, including Wolf; no model-specific correction.
local Initial=require(path('MonsterInitialAttributes'))
local Target=require(path('MonsterTargetPolicy'))
local Pursuit=require(path('ActorAttackPursuit'))
local Executor=require(path('ActorAttackExecutor'))
local Timeline=require(path('AttackTimelineConfig'))
local Balance=require(path('Balance'))
local profile=require(path('MonsterAnimationRegistry')).profiles.wolf_01
local function actor(slug, balanceId)
    local model=Instance.new('Model')
    Initial.Apply(model,{slug=slug,stats={},behavior={}}, {balanceId=balanceId,deathChase=false},'range-fixture')
    model:SetAttribute('Game1MnpcKind','Monster')
    return model
end
local after=actor('wolf_01','monster_0005')
assert(after:GetAttribute('MonsterAuthoredAttackRadius')==13 and after:GetAttribute('MonsterAttackRadius')==13)
for _,row in ipairs(Balance.Monsters) do
    local model=actor('wolf_01',row.id)
    assert(model:GetAttribute('MonsterAttackRadius')==row.attackRange)
    assert(model:GetAttribute('MonsterAuthoredAttackRadius')==row.attackRange)
end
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
local pinned=agent(after)
local separation=30-Target.DirectChaseGoal(pinned,target.root.Position).X
assert(separation==11.75 and Target.AttackRadius(pinned)==13)
assert(separation+1<Target.AttackRadius(pinned))
target.root.Position=Vector3.new(12.8,0,0)
assert(Target.CanBeginTargetedCast(pinned,target))
target.root.Position=Vector3.new(13.01,0,0)
assert(not Target.CanBeginTargetedCast(pinned,target))
target.root.Position=Vector3.new(12.5,0,0)
assert(not pinned.attackPursuit:Step(target.root,Target.AttackRadius(pinned),20),'Already inside preferred range')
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
target.root.Position=Vector3.new(13.01,0,0)
work[1].callback()
assert(target:GetAttribute('HP')==100-after:GetAttribute('Damage') and after:GetAttribute('MonsterAttackPhase')=='Hit')
assert(not Target.CanBeginTargetedCast(pinned,target),'Cannot START outside reach')
work[2].callback()
target.root.Position=Vector3.new(12.5,0,0)
pinned.nextAttackAt=0
assert(begin())
work[1].callback()
assert(target:GetAttribute('HP')==100-2*after:GetAttribute('Damage') and after:GetAttribute('MonsterAttackPhase')=='Hit')
work[2].callback()
pinned.nextAttackAt=0;assert(begin());obstaclesClear=false;target.root.Position=Vector3.new(20,0,0);work[1].callback();assert(after:GetAttribute('MonsterAttackPhase')=='Miss' and target:GetAttribute('HP')==100-2*after:GetAttribute('Damage'));obstaclesClear=true;work[2].callback()
print('PASS uniform wolf reach: 13 studs, committed attack and obstacle checks unchanged')
