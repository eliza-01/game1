-- Appended to the shared runtime fixture; engine geometry boundaries are deterministic.
local Balance = require(path('Balance'))
local Initial = require(path('MonsterInitialAttributes'))
local Target = require(path('MonsterTargetPolicy'))
local Plan = require(path('GameplayWorldHuntingPlan'))
local function actor(row, mode, meleeOnly)
    local model = Instance.new('Model')
    local record = {balanceId=row.id, deathChase=false}
    if mode then
        record.testOwner=12
        record.testKind=mode
        record.testZone=if meleeOnly and mode=='zone' then 1 else 2
        record.testMeleeOnly=meleeOnly
        record.testBalanceId=row.id
    end
    if mode=='zone' then
        cache.GameplayAggroOverrides={Get=function() return nil end}
    end
    Initial.Apply(model,{slug='mandragora',stats={},behavior={}},record,'fixture')
    model:SetAttribute('Game1MnpcKind','Monster')
    return model
end
local targets=Instance.new('Model')
targets:SetAttribute('Damageable',true)
targets:SetAttribute('LifeState','Alive')
targets.root={Position=Vector3.new(30,0,0)}
local seen={}
for level=1,4 do
    assert(Plan.MeleeOnly(1) and not Plan.MeleeOnly(2))
    local native=assert(Balance.MonsterAt(level,'melee'))
    local row=assert(Balance.MonsterAt(level,'ranged'))
    assert(row.id==('monster_%03d'):format(level+35) and row.type=='ranged')
    for _,profile in ipairs({native,row}) do
        local point=assert(Plan.Point(1,1,profile))
        local key=point.X..':'..point.Y
        assert(not seen[key],'Different profiles share a first-zone point')
        seen[key]=true
        local model=actor(profile,'zone',Plan.MeleeOnly(1))
        assert(model:GetAttribute('MonsterCombatType')=='melee' and model:GetAttribute('MonsterAttackRadius')==native.attackRange)
        assert(model:GetAttribute('HP')==profile.hp and model:GetAttribute('Damage')==profile.damage)
    end
    local world=actor(row)
    assert(world:GetAttribute('RewardXP')==row.xp and world:GetAttribute('RewardGold')==row.gold)
    assert(world:GetAttribute('AttackSpeed')==row.attackSpeed and world:GetAttribute('HP')==row.hp)
    local agent={model=world,target=targets,root={Position=Vector3.new(0,0,0)}}
    if level<=2 then
        assert(world:GetAttribute('MonsterCombatType')=='melee' and Target.AttackRadius(agent)==10)
        assert(not Target.CanBeginTargetedCast(agent,targets) and not Target.AttackStillConnects(agent,targets))
        local approach=Target.DirectChaseGoal(agent,targets.root.Position)
        assert(math.abs(approach.X-21.25)<.001,'Melee must move into reach from 30 studs')
        agent.root.Position=approach
        assert(Target.CanBeginTargetedCast(agent,targets) and Target.AttackStillConnects(agent,targets))
        obstaclesClear=false
        assert(not Target.AttackStillConnects(agent,targets),'Melee contact must respect the obstacle policy')
        obstaclesClear=true
    else
        assert(world:GetAttribute('MonsterCombatType')=='ranged' and Target.AttackRadius(agent)==40)
        assert(Target.DirectChaseGoal(agent,targets.root.Position).X==30 and Target.AttackStillConnects(agent,targets))
        assert(actor(row,'zone',false):GetAttribute('MonsterCombatType')=='ranged')
        assert(actor(row,'group',true):GetAttribute('MonsterCombatType')=='ranged','Zone policy must not change grouped tests')
    end
end
local zones=require(path('MonsterSpawnRegistry'))
local total,ranged,early=0,0,0
for _,record in ipairs(zones.records) do
    if record.enabled then
        local row=Balance.Monster(record.balanceId)
        if row then
            local model=Instance.new('Model')
            Initial.Apply(model,{slug=record.monsterSlug or '',stats={},behavior={}},record,'saved-zone')
            total+=1
            if model:GetAttribute('MonsterCombatType')=='ranged' then ranged+=1 end
            if record.balanceId=='monster_036' or record.balanceId=='monster_037' then
                early+=1
                assert(model:GetAttribute('MonsterRarity')==(record.rarity or 'origin'))
                assert(model:GetAttribute('MonsterCombatType')=='melee' and model:GetAttribute('MonsterAttackRadius')==10)
            end
        end
    end
end
print(('PASS early melee: approach + hit + obstacles; 8 distinct Valley pockets; %d enabled saved spawns, %d early Mandragora, %d ranged'):format(total,early,ranged))

