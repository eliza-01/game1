-- Deterministic engine doubles: geometry intersections on a single X axis.
table.freeze=function(t)return t end
table.clone=function(t)local c={} for k,v in pairs(t) do c[k]=v end return c end
math.clamp=function(x,a,b)return math.max(a,math.min(x,b))end
local mt={}
local function v(x,y,z)return setmetatable({X=x,Y=y or 0,Z=z or 0},mt)end
mt.__add=function(a,b)return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
mt.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
mt.__mul=function(a,n)return v(a.X*n,a.Y*n,a.Z*n)end
mt.__index=function(a,k)
    local mag=math.sqrt(a.X*a.X+a.Y*a.Y+a.Z*a.Z)
    if k=='Magnitude' then return mag end
    if k=='Unit' then return v(a.X/mag,a.Y/mag,a.Z/mag) end
    if k=='Dot' then return function(self,b)return self.X*b.X+self.Y*b.Y+self.Z*b.Z end end
end
local function typeof(x)return getmetatable(x)==mt and 'Vector3' or type(x)end
local Vector3={yAxis=v(0,1,0),new=v}
local function node(name,kind,parent,attrs)
    local n={Name=name,kind=kind,Parent=parent,attrs=attrs or {},children={}}
    function n:IsA(k)return self.kind==k or (k=='BasePart' and self.kind=='MeshPart')end
    function n:GetAttribute(k)return self.attrs[k]end
    function n:SetAttribute(k,val)self.attrs[k]=val end
    function n:FindFirstChild(k)return self.children[k]end
    function n:IsDescendantOf(root)local p=self.Parent while p do if p==root then return true end p=p.Parent end return false end
    function n:GetFullName()return self.Name end
    if parent and parent.children then parent.children[name]=n end
    return n
end
local function part(name,parent,x)
    local n=node(name,'MeshPart',parent);n.Position=v(x,0,0)
    n.CFrame={LookVector=v(1,0,0),PointToObjectSpace=function(_,p)return p-n.Position end,PointToWorldSpace=function(_,p)return p+n.Position end}
    return n
end
local Workspace=node('Workspace','Workspace',nil)
function Workspace:GetServerTimeNow()return 1 end
local character=node('shooter','Model',Workspace,{Damageable=true,LifeState='Alive',CharacterOwnerUserId=7,EquippedWeaponType='bow',AttackRadius=40,Damage=20})
local root=part('RootCollider',character,0)
local player={Character=character,UserId=7}
local Players={GetPlayers=function()return {player}end,GetPlayerFromCharacter=function(_,c)if c==character then return player end end}
local function actor(name,x,attrs)
    local a=node(name,'Model',Workspace,attrs or {Damageable=true,LifeState='Alive',Game1MonsterRuntime=true,HP=100,Defense=0})
    local p=part('HumanoidRootPart',a,x);local vis=node('Visual','Model',a);a.mesh=part('body',vis,x)
    return a,p,a.mesh
end
local a,ap,am=actor('monster',20)
local b,bp,bm=actor('other',25)
local dead,dp,dm=actor('corpse',10,{Damageable=false,LifeState='Dying',Game1MonsterRuntime=true})
local npc,np,nm=actor('npc',12,{Damageable=false,LifeState='Alive',Game1NpcRuntime=true})
local wall=part('wall',Workspace,30)
local terrain=node('Terrain','Terrain',Workspace);terrain.Position=v(30,0,0)
local surfaces, regions={},{}
local rays,queries=0,0
local querySpans={}
local Enum={RaycastFilterType={Exclude='exclude'}}
local RaycastParams={new=function()return {}end}
function Workspace:Raycast(origin,delta,params)
    rays=rays+1
    local best=nil
    for _,p in ipairs(surfaces) do
        local x=p.Position.X;local dx=x-origin.X
        local excluded=false
        for _,ex in ipairs(params.FilterDescendantsInstances or {}) do
            if ex==p or p:IsDescendantOf(ex) then excluded=true;break end
        end
        if not excluded and dx>=0 and dx<=delta.X and (not p.onlyNock or origin.Y>1)
            and (not best or dx<best.Distance) then
            best={Instance=p,Position=v(x,origin.Y,0),Distance=dx,Material={Name="Rock"}}
        end
    end
    return best
end
local EntityHitboxService={RaycastAimRegions=function(_,origin,dir,dist,precision)
    queries=queries+1;querySpans[#querySpans+1]={origin.X,dist};assert(precision==true)
    local best=nil
    for _,e in ipairs(regions) do
        local model,x,zone=e[1],e[2],e[3] or 'body'
        local d=x-origin.X
        if d>=0 and d<=dist and model:GetAttribute('Damageable')==true and (not best or d<best.distance) then
            best={model=model,distance=d,hitPosition=v(x,origin.Y,0),zone=zone,boneName=''}
        end
    end
    return best
end}
local Policy={MaxDistance=420,OcclusionTolerance=.08,VisualSurfaceSearchAhead=.85,MaxLaunchSocketError=4,MinSpawnDistance=1,VisualReplicationRadius=220}
local Range={Within=function(r,p,range)return math.abs(p.X-r.X)<=range+.15 and math.abs(p.Y-r.Y)<=range+.15 end,
 CastDistance=function(r,p,range,maximum)return math.min(maximum,range+(r-p).Magnitude+2)end}
local Geometry={Validate=function(_,o,d)return o,d end,ValidateLaunch=function(_,p)return p end}
local AttackConfig={DebugLogs=false,HeadshotDamageMultiplier=2,MaxAimDistance=420}
local Factory={ActiveDefinition=function()return 'arrow',nil,145 end}
local Surface={ResolveEntity=function(model,origin,dir,distance)return {Instance=model.mesh,Position=origin+dir*distance,Distance=distance}end,
 Resolve=function()return nil end}
local ContactCues={World=function(mode,p,m)assert(mode=='pierce' and m.Name=='Rock');return p==terrain and 'terrain_stone' or p==wall and 'asset_stone' or nil end,
 Actor=function(mode)assert(mode=='pierce');return 'arrow_body' end,Radius=function(ref)return ref and 100 or 0 end}
local TestIsolation={Allows=function(_,t)return not t.attrs.isolated end}
local Isolation=TestIsolation
local RunService={IsStudio=function()return false end}
local LandscapeSwayService=nil
local task={delay=function()end}
local feedbacks,visuals,outcomes,fx={},{},{},0
local visualRemote={FireClient=function(_,p,payload)assert(p==player);visuals[#visuals+1]=payload end}
local feedbackRemote={FireClient=function(_,p,payload)assert(p==player);feedbacks[#feedbacks+1]=payload end}
local CombatFeedbackService={PublishAttackOutcome=function(_,state,isBow)assert(isBow);outcomes[#outcomes+1]=state or 'none'end}
-- Load actual feedback publisher with its own remote upvalues.
do
local started=true;local remote=feedbackRemote
-- FEEDBACK
end
local DamageService={}
local criticalRandom={NextNumber=function()return 100 end}
local Critical={Chance=function()return 0 end,Multiplier=function()return 2 end}
local CRITICAL_DAMAGE_MULTIPLIER=2
local Report={Damage=function()end}
local Healing={OnDamage=function()end}
local ActorDamageSignals={Publish=function()end}
local CombatStateService={ActivatePair=function()end}
local HitEffectService={Publish=function()fx=fx+1 end}
-- CONTACT
-- DAMAGE
-- HITSCAN
local function reset(s,r)
    surfaces=s or {};regions=r or {};rays=0;queries=0;querySpans={};feedbacks={};visuals={};outcomes={};fx=0
    for _,m in ipairs({a,b})do m.attrs.Damageable=true;m.attrs.LifeState='Alive';m.attrs.HP=100;m.attrs.Defense=0;m.attrs.isolated=nil end
end
local function capture()return Service.Capture(character,v(0,0,0),v(1,0,0),v(1,1.3,0))end
local function release(snapshot)
    local ok,damage=Service.Release(player,character,snapshot,1);assert(ok);assert(#visuals==1);return visuals[1],damage
end
-- Proxy-only miss: no false actor attachment; real wall is the visual contact.
reset({ap,am,wall},{})
local snap=capture();assert(snap.target==nil and snap.contactPart==wall and snap.aimedState=='in_range')
local shot,damage=release(snap);assert(damage==0 and shot.hitPart==wall and shot.contactAudio=="asset_stone" and #feedbacks==0 and outcomes[1]=='in_range')
assert(queries==1,'wall should prevent far query')
-- Terrain has a real contact but no embeddable BasePart in this fixture.
reset({terrain},{});shot,damage=release(capture());assert(damage==0 and not shot.hitPart and shot.contactAudio=='terrain_stone')
-- Confirmed actor still damages/embeds, uses exactly one hitbox query.
reset({ap,am,wall},{{a,20,'head'}})
snap=capture();assert(snap.target==a and snap.zone=='head' and snap.contactPart==am)
shot,damage=release(snap);assert(damage==40 and shot.target==a and shot.hitPart==am and shot.contactAudio=="arrow_body" and a.attrs.HP==60 and queries==1 and #feedbacks==1 and feedbacks[1].headshot and #outcomes==0)
-- A lethal accepted hit retains the original contact even after Damageable=false.
reset({ap},{{a,20}});a.attrs.HP=10
shot,damage=release(capture());assert(damage==20 and a.attrs.LifeState=='Dying' and not a.attrs.Damageable and shot.target==a and shot.hitPart==am and #feedbacks==1)
-- Actual hitbox contact without a valid visual surface still damages; no fake embed.
reset({ap},{{a,20}});local originalMesh=a.mesh;a.mesh=nil
shot,damage=release(capture());assert(damage==20 and shot.target==a and not shot.hitPart and shot.contactAudio=="arrow_body" and #feedbacks==1);a.mesh=originalMesh
-- An accepted 0 hit is not a rejection or Miss; display zero, not fake critical/headshot.
reset({ap},{{a,20,'head'}});a.attrs.Defense=100
shot,damage=release(capture());assert(damage==0 and a.attrs.HP==100 and shot.target==a and shot.hitPart==am and shot.contactAudio=="arrow_body")
assert(#feedbacks==1 and feedbacks[1].damage==0 and not feedbacks[1].headshot and not feedbacks[1].critical and #outcomes==0)
-- Target dies between capture and release: no embed, no damage, one outcome.
reset({ap},{{a,20}});snap=capture();a.attrs.LifeState='Dying';a.attrs.Damageable=false
shot,damage=release(snap);assert(not shot.target and not shot.hitPart and not shot.contactAudio and damage==0 and #feedbacks==0 and outcomes[1]=='in_range')
-- Dead / noncombat NPC shells and another actor's proxy cannot mask a valid target.
reset({dp,np,ap,bp},{{b,25}});shot,damage=release(capture());assert(shot.target==b and shot.hitPart==bm and damage==20 and a.attrs.HP==100)
-- Real wall between camera and hitbox prevents damage. Nock-only wall does too.
wall.Position=v(15,0,0);reset({ap,wall},{{a,20}});shot,damage=release(capture());assert(not shot.target and shot.hitPart==wall and shot.contactAudio=="asset_stone" and damage==0)
wall.onlyNock=true;reset({ap,wall},{{a,20}});snap=capture();assert(snap.target==a);shot,damage=release(snap);assert(not shot.target and shot.hitPart==wall and shot.contactAudio=="asset_stone" and damage==0 and outcomes[1]=='in_range');wall.onlyNock=nil
-- Far uses only untested remainder and no damage. Wall in that remainder suppresses Far.
wall.Position=v(70,0,0);reset({},{{a,80}});snap=capture();assert(snap.aimedState=='out_of_range_monster' and snap.target==nil and queries==2 and querySpans[2][1]==querySpans[1][2]);shot,damage=release(snap);assert(not shot.hitPart and not shot.contactAudio and damage==0 and outcomes[1]=='out_of_range_monster')
reset({wall},{{a,80}});snap=capture();assert(snap.aimedState==nil and not snap.target)
-- Isolation denies damage and attachment even on a previously valid snapshot.
reset({ap},{{a,20}});snap=capture();a.attrs.isolated=true;shot,damage=release(snap);assert(not shot.target and not shot.hitPart and not shot.contactAudio and damage==0 and #feedbacks==0)
-- A different actor's shell must never authorize an isolated hitbox candidate.
reset({bp},{{a,20}});a.attrs.isolated=true
snap=capture();assert(not snap.target and snap.aimedState=='in_range')
-- Reject at the damage boundary (separate from an accepted zero).
reset({ap},{{a,20}});snap=capture();local apply=DamageService.Apply
DamageService.Apply=function(...)return 0,false,false end
shot,damage=release(snap);assert(not shot.target and not shot.hitPart and not shot.hitBone and not shot.zone and not shot.contactAudio and #feedbacks==0 and fx==0);DamageService.Apply=apply
-- A malformed world snapshot can never embed into an actor, even its corpse.
reset({},{});snap={point=v(20,0,0),worldHit=true,contactPart=dp,contactLocal=v(0,0,0)}
shot,damage=release(snap);assert(not shot.hitPart and damage==0)
-- Exhausted world filter fails closed instead of shooting through an unexamined wall.
local dense={};for i=1,12 do local _,p=actor('shell'..i,i,{Damageable=false,LifeState='Dying',Game1MonsterRuntime=true});dense[#dense+1]=p end
reset(dense,{{a,20}});assert(capture()==nil and rays==12 and queries==0)
-- Empty space remains silent outside pursuit; no extra world query for Far.
reset({},{});snap=capture();assert(not snap.aimedState and not snap.contactPart and queries==2 and rays==1)
shot,damage=release(snap);assert(not shot.hitPart and not shot.contactAudio and damage==0 and outcomes[1]=='none')
-- Contact policy works on streamed nested visual identity and non-actor props.
assert(Contact.CanEmbed(am,a));assert(not Contact.CanEmbed(am,nil));assert(not Contact.CanEmbed(am,b));assert(not Contact.CanEmbed(dp,nil));assert(Contact.CanEmbed(wall,nil))
-- Other weapon families remain silent for zero damage unless explicitly opted in.
reset({},{});a.attrs.Defense=100;local value,killed,accepted=DamageService.Apply(character,a,20,false);assert(value==0 and accepted and not killed and #feedbacks==0)
-- Run the real slab/ellipsoid AimContact at a body edge that was shrunk by M335.
local HitboxSpatialQueries={}
local HitboxRuntimeFrames={Refresh=function()end}
local SAT_EPSILON=1e-5
-- HITBOX
local function frame(center)
    return {Position=center,PointToObjectSpace=function(_,p)return p-center end,VectorToObjectSpace=function(_,d)return d end}
end
local binding={root={Position=v(20,0,0)},definition={broadRadius=5},bodyBoxes={{size=v(2,2,2),anchor=am}},worldBodyCFrames={frame(v(20,0,0))}}
local aim=HitboxSpatialQueries.AimContact
local hit=aim(binding,v(0,.95,0),v(1,0,0),40,1,true)
assert(hit and hit.zone=='body' and hit.distance==19,'authored outer body edge must hit')
assert(not aim(binding,v(0,1.05,0),v(1,0,0),40,1,true),'outside authored box must miss')
binding.headBox={size=v(2,2,2)};binding.worldHeadCFrame=frame(v(20,3,0))
hit=aim(binding,v(0,3,0),v(1,0,0),40,1,true);assert(hit and hit.zone=='head')
assert(not aim(binding,v(0,3.8,0),v(1,0,0),40,1,true),'head ellipsoid precision unchanged')
assert(aim(binding,v(0,3.8,0),v(1,0,0),40,1,false).zone=='head','melee reticle head box unchanged')
print('M737 actor contact, zero feedback, LOS, far, isolation, rejection, bounded filter and authored hitbox edge PASS')
