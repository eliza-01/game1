-- Production target policy against deterministic engine doubles. No native simulation.
local mt={}
local function v(x,y,z) return setmetatable({X=x,Y=y,Z=z},mt) end
mt.__add=function(a,b) return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
mt.__sub=function(a,b) return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
mt.__mul=function(a,b) return v(a.X*b,a.Y*b,a.Z*b) end
mt.__index=function(a,k)
    local len=math.sqrt(a.X^2+a.Y^2+a.Z^2)
    if k=='Magnitude' then return len elseif k=='Unit' then return v(a.X/len,a.Y/len,a.Z/len) end
end
Vector3={new=v}; table.freeze=function(t) return t end
local attrs={MonsterCombatType='melee',MonsterAttackRadius=10,Game1MnpcKind='Monster'}
local victimAttrs={Damageable=true,LifeState='Alive'}
local root={Position=v(20,0,0)}
local target={Parent={},GetAttribute=function(_,k) return victimAttrs[k] end}
local agent={root={Position=v(0,0,0),CollisionGroup='Game1MonsterBodies'},target=target,model={GetAttribute=function(_,k) return attrs[k] end}}
local wall={CanCollide=true,CanQuery=true,IsDescendantOf=function() return false end}
local decor={CanCollide=false,CanQuery=true,IsDescendantOf=function() return false end}
local blocked,body,params=nil,false,nil
local world={Raycast=function(_,origin,delta,filter)
    params=filter
    if blocked and ((filter.RespectCanCollide and blocked.CanCollide) or (not filter.RespectCanCollide and blocked.CanQuery)) then return {Instance=blocked} end
end}
local node={}; node.Parent=node; node.WaitForChild=function(_,name) if name=='dev' or name=='actor' then return node end return name end
script={Parent=node}; game={GetService=function(_,name) if name=='Workspace' then return world end end}
Enum={RaycastFilterType={Exclude='Exclude'}}; RaycastParams={new=function() return {} end}
local modules={ActorTargetRoot={Get=function(m) if m==target then return root end end},PlayerSpatialIndex={Query=function() return {} end},GameplayTestIsolation={Allows=function() return true end},MonsterDeathChasePolicy={AllowsPosition=function() return true end},MonsterRecoveryGeometry={MeleeClear=function() return not body end},MonsterBlockedPursuit={IsWaiting=function() return false end}}
require=function(name) return assert(modules[name],name) end
local p=assert(loadfile(arg[1]))()
local function near(a,b) assert(math.abs(a-b)<1e-8,tostring(a)..' ~= '..tostring(b)) end
-- Each authored reach, not a hardcoded player reach or fixed distance.
for _,reach in ipairs({3,10,14}) do
    attrs.MonsterAttackRadius=reach
    local dest=v(20,2,0)
    local goal=p.DirectChaseGoal(agent,dest)
    near(goal.X,20-math.max(0,reach-1.25)); near(goal.Y,2); near(goal.Z,0)
end
attrs.MonsterAttackRadius=10
local diagonal=v(12,0,16); local goal=p.DirectChaseGoal(agent,diagonal)
near((diagonal-goal).Magnitude,8.75)
local close=v(9,0,0); assert(p.DirectChaseGoal(agent,close)==close,'in range but blocked: recovery can still move')
local high=v(20,6,0); assert(p.DirectChaseGoal(agent,high)==high,'height mismatch preserves approach')
local dest=v(20,0,0)
agent.returning=true; assert(p.DirectChaseGoal(agent,dest)==dest); agent.returning=false
agent.target=nil; assert(p.DirectChaseGoal(agent,dest)==dest); agent.target=target
attrs.Game1MnpcKind='NPC'; assert(p.DirectChaseGoal(agent,dest)==dest); attrs.Game1MnpcKind='Monster'
attrs.MonsterCombatType='ranged'; assert(p.DirectChaseGoal(agent,dest)==dest)
-- Query-only hitboxes and decor are not physical walls for melee.
root.Position=v(10,0,0); blocked=decor
assert(not p.CanBeginTargetedCast(agent,target) and not params.RespectCanCollide,'ranged LOS unchanged')
attrs.MonsterCombatType='melee'
assert(p.CanBeginTargetedCast(agent,target) and p.AttackStillConnects(agent,target),'attack at full configured range despite query-only decor')
assert(params.RespectCanCollide and params.CollisionGroup=='Game1MonsterBodies' and not params.IgnoreWater)
blocked=wall; assert(not p.CanBeginTargetedCast(agent,target) and not p.AttackStillConnects(agent,target),'solid wall blocks start and Hit')
blocked=nil; body=true; assert(not p.CanBeginTargetedCast(agent,target) and not p.AttackStillConnects(agent,target),'foot/body obstacle remains authoritative')
body=false; root.Position=v(10.01,0,0); assert(not p.CanBeginTargetedCast(agent,target) and not p.AttackStillConnects(agent,target),'range not enlarged')
root.Position=v(9,6,0); assert(not p.CanBeginTargetedCast(agent,target),'height limit unchanged')
root.Position=v(10,0,0); agent.recoveryNavigation={plan={}}; assert(not p.CanBeginTargetedCast(agent,target),'active recovery owns movement')
agent.recoveryNavigation=nil; victimAttrs.LifeState='Dead'; assert(not p.CanBeginTargetedCast(agent,target),'dead target rejected')
print('M784 direct reach, physical melee LOS, ranged/NPC/return isolation PASS')
