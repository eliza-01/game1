local mt={}
local function v(x,y,z)return setmetatable({X=x,Y=y or 0,Z=z or 0},mt)end
mt.__add=function(a,b)return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
mt.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
mt.__mul=function(a,n)return v(a.X*n,a.Y*n,a.Z*n)end
mt.__index=function(a,k)
    local length=math.sqrt(a.X*a.X+a.Y*a.Y+a.Z*a.Z)
    if k=="Magnitude" then return length elseif k=="Unit" then return a*(1/length)
    elseif k=="Dot" then return function(self,b)return self.X*b.X+self.Y*b.Y+self.Z*b.Z end
    elseif k=="Lerp" then return function(self,b,t) return self+(b-self)*t end end
end
local Vector3={new=v,yAxis=v(0,1,0),zAxis=v(0,0,1)}
local CFrame={lookAt=function(pos)return {Position=pos}end}
local function sig()
    local callbacks={}
    return {Connect=function(_,f)table.insert(callbacks,f);return {Disconnect=function()end} end,
        Fire=function(_,...) for _,f in ipairs(callbacks) do f(...) end end}
end
local Players={PlayerAdded=sig(),PlayerRemoving=sig()}
local allPlayers, messages, effects, damage, shotCount={}, {},0,0,0
function Players:GetPlayers()return allPlayers end
function Players:GetPlayerFromCharacter(c)
    for _,p in ipairs(allPlayers) do if p.Character==c then return p end end
end
local remotes
local function node(name,kind,parent,attrs)
    local n={Name=name,kind=kind,attrs=attrs or {},children={}}
    function n:IsA(k)return self.kind==k or (k=="BasePart" and self.kind=="MeshPart")end
    function n:GetAttribute(k)return self.attrs[k]end
    function n:SetAttribute(k,val)self.attrs[k]=val end
    function n:FindFirstChild(k)
        if self.Name=="server" or self.Name=="inventory" then return node(k,"ModuleScript") end
        return self.children[k]
    end
    function n:WaitForChild(k)return self.children[k] or node(k,"ModuleScript")end
    function n:IsDescendantOf(root)local p=self.Parent while p do if p==root then return true end p=p.Parent end return false end
    n.Parent=parent
    if parent and parent.children then parent.children[name]=n end
    return n
end
local function typeof(x)
    return if getmetatable(x)==mt then "Vector3" elseif type(x)=="table" and x.kind then "Instance" else type(x)
end
local Workspace=node("Workspace","Workspace")
local replicated=node("ReplicatedStorage","ReplicatedStorage")
local ReplicatedStorage=replicated
remotes=node("Game1Remotes","Folder",replicated)
local now, jobs, serial = 0,{},0
function Workspace:GetServerTimeNow()return now end
local os={clock=function()return now end}
local task={delay=function(delay,f)table.insert(jobs,{when=now+delay,fn=f})end}
local function advance(t)
    while true do
        local first
        for i,j in ipairs(jobs)do if j.when<=t and (not first or j.when<jobs[first].when) then first=i end end
        if not first then break end
        local job=table.remove(jobs,first);now=job.when;job.fn()
    end
    now=t
end
local testMode, canDebug, found, block = false,true,nil,nil
local rosterMode, selectedProfile = false,nil
local RunService={IsStudio=function()return false end,RenderStepped=sig()}
local storage=node("ServerStorage","ServerStorage")
local game={GetService=function(_,k)
    return ({Players=Players,ReplicatedStorage=replicated,RunService=RunService,Workspace=Workspace,
        ServerStorage=storage,HttpService={
            JSONDecode=function()return itemTemplates end,
            GenerateGUID=function()serial+=1;return string.format("00000000-0000-4000-8000-%012x",serial)end,
        }})[k]
end}
local function part(name,parent,pos)
    local n=node(name,"MeshPart",parent)
    n.Position=pos
    n.CFrame={LookVector=v(1),PointToObjectSpace=function(_,p)return p-pos end,
        PointToWorldSpace=function(_,p)return p+pos end}
    return n
end
local function actor(player,name)
    local c=node(name,"Model",Workspace,{Damageable=true,LifeState="Alive",CharacterOwnerUserId=player.UserId,
        EquippedWeaponType="bow",EquippedWeaponBalanceId="weapon_004",EquippedWeaponSlug="newbie_bow",
        AnimationWeaponSet="bow",AttackRadius=40,Damage=20})
    part("RootCollider",c,v(0))
    player.Character=c
    return c
end
local player=node("archer","Player");player.Parent=Players;player.UserId=7;Players.LocalPlayer=player;allPlayers={player}
local c=actor(player,"archer")
local enemy=node("target","Model",Workspace,{LifeState="Alive",Damageable=true,Game1MonsterRuntime=true})
local wall=part("wall",Workspace,v(9))
local RaycastParams={new=function()return {}end}
local Enum={RaycastFilterType={Exclude="exclude"}}
function Workspace:Raycast(origin,delta,_params)
    if block and block.Position.X>=origin.X and block.Position.X<=origin.X+delta.X then
        return {Position=block.Position,Instance=block,Distance=block.Position.X-origin.X,Material={}}
    end
    return nil
end
local Instance={new=function(kind)
    if kind=="BindableEvent" then return {Event=sig(),Fire=function(self,...)self.Event:Fire(...)end} end
    local n=node("",kind)
    n.OnServerEvent=sig()
    n.OnClientEvent=sig()
    function n:FireClient(p,payload)
        assert(p==player);table.insert(messages,{name=self.Name,payload=payload})
        if self.Name=="BowShotVisual" then shotCount+=1;self.OnClientEvent:Fire(payload) end
    end
    return setmetatable(n,{__newindex=function(self,key,val)
        rawset(self,key,val)
        if key=="Parent" then val.children[self.Name]=self end
    end})
end}
local modules,cache={},{}
local function require(ref)local k=ref.Name;if not cache[k] then cache[k]=assert(modules[k],k)()end;return cache[k]end
local function mod(k)return require({Name=k})end
modules.PublishedDebugAccess=function()return {ServerAllowed=function()return canDebug end,
    GameplayTestEnabled=function()return true end}end
modules.StudioEconomyMode=function()return {SessionOwned=not testMode,Enabled=testMode,SessionGoldItemId=61,RosterOwned=rosterMode}end
modules.CharacterCreationProfileStore=function()return {Get=function()return selectedProfile end,Ready=function()return true end}end
modules.StarterItems=function()return {Plan=function()return {give={}}end}end
modules.StudioOwnedInventory=function()return {Start=function()end}end
modules.WeaponEquipService=function()return {ResolveItem=function()end}end
modules.ConsumableUse=function()return {Resolve=function()end}end
modules.EnchantPresetData=function()return {presentation={progressSeconds=1}}end
modules.Balance=function()return {Weapon=function()return nil end}end
local Random={new=function()return {NextNumber=function()return .5 end}end}
modules.CharacterHealing=function()return {}end
modules.HouseKeys=function()return {Snapshot=function()return {}end}end
modules.WoodCarryService=function()return {Start=function()end,SetCount=function()end}end
modules.AttackConfig=function()return {MaxAimDistance=420,HeadshotDamageMultiplier=2,DebugLogs=false}end
modules.BowAimGeometry=function()return {Validate=function(_,origin,dir)
    if typeof(origin)=="Vector3" and typeof(dir)=="Vector3" then return origin,dir end
end,ValidateLaunch=function()end}end
local clientClones=0
modules.ArrowVisualFactory=function()return {
    ActiveDefinition=function()return "authored_arrow",nil,145 end,
    PublishActiveTemplate=function()end,
    Create=function(row,slug,frame,folder)
        assert(row and slug=="authored_arrow" and folder and typeof(frame.Position)=="Vector3")
        clientClones+=1
        return node("flying","Model",folder), nil
    end,
}end
modules.ArrowRegistry=function()return {arrows={authored_arrow={}}}end
modules.CombatContactSound=function()return {}end
modules.PerformanceProbe=function()return {Wrap=function(_,callback)return callback end}end
modules.EntityHitboxService=function()return {RaycastAimRegions=function(_,origin,_dir,_dist)
    if found then return {model=found,zone="head",distance=12,hitPosition=v(12,origin.Y)} end
end}end
modules.DamageService=function()return {Apply=function(_,target,hit)
    assert(target==enemy);damage+=hit;return hit,false,true
end}end
modules.HitEffectService=function()return {Publish=function()effects+=1 end}end
modules.CombatContactCues=function()return {World=function()return "wall"end,Actor=function()return "body"end,Radius=function()return 0 end}end
modules.ArrowSurfaceContact=function()return {ResolveEntity=function()end}end
modules.GameplayTestIsolation=function()return {Allows=function()return true end}end
modules.HostilePursuitRegistry=function()return {IsPursued=function()return false end}end
modules.AttackFeedbackPolicy=function()return {Resolve=function()return nil end}end
modules.LanguageState=function()return {
    Has=function()return true end,Current=function()return "ru-ru" end,
    Translate=function(key)return mod("LanguageContract").Translate("ru-ru",key)end,
}end
local notices={}
modules.FloatingResourceFeedback=function()return {Notice=function(message)table.insert(notices,message)end}end
-- AMMO_MODULES
local HeldEquipment=mod("HeldEquipmentPolicy")
local Inventory=mod("ItemInventoryService");Inventory.Start()
local rules=mod("WeaponAmmo")
local arrow=mod("ItemCatalog").GetBySlug("arrows")
assert(arrow.id==62 and arrow.maxStack==200 and arrow.iconKey=="arrow_quiver" and arrow.permissions.droppable and arrow.permissions.tradeable)
local BowHitscanService=mod("BowHitscanService");BowHitscanService.Start()
mod("BowShotVisualController").Start()
remotes.children.BowShotVisual.OnClientEvent:Fire({schemaVersion=1,rejected=true})
assert(clientClones==0)
local BowAmmo=mod("BowAmmoService")
local CombatFeedbackService=mod("CombatFeedbackService");CombatFeedbackService.Start()
local AttackSessionStore=mod("AttackSessionStore")
local Config, BowAimGeometry, BowProjectileConfig = mod("AttackConfig"),mod("BowAimGeometry"),mod("BowProjectileConfig")
local pendingBowReleases,lastBowIntent={},{}
local SwimmingContact={IsSwimming=function(target)return target:GetAttribute("Swimming")==true end}
local function allowedAttackDescriptor(_,clip)return if clip=="allowed" then {} else nil end
local GameplayFallback={ClipId="fake",Allowed=function()return false end}
local AttackTimelineConfig={ResolveCharacterRuntime=function()return {duration=2,events={Release={time=1},HitEnd={time=1}}} end}
local CharacterAttackHitEnd={Resolve=function(t)return t.events.HitEnd end}
local MeleeHitPlan={Resolve=function()return {{index=1,count=1,time=1}}end}
local AttackAimGeometry={Normalize=function(_,origin,dir)return origin,dir end}
local AttackPresentation={AimRemoteName="VisualAimUpdate",AimAttribute="Aim",
    SetAim=function()end,Begin=function()return true end}
local Report={Attack=function()end}
local melee=0
local function scheduleMeleeArc()melee+=1 end
local function clearAttackState()end
local function clearAttackStateLater()end
local updateMeleeAim,updateVisualAim=function()end,function()end
local AttackService=(function()
local AttackService={}
-- AMMO_ATTACK
end)()
AttackService.Start()
local attr=rules.ForWeapon("bow").pocketAttribute
local function qty(n)
    assert(Inventory.Count(player,arrow.id)==n and player:GetAttribute(attr)==n, tostring(n))
end
local function intent(id, clip)
    remotes.children.AttackIntent.OnServerEvent:Fire(player,{
        clientAttackId=id,clipId=clip or "allowed",aimOrigin=v(0),aimDirection=v(1)})
end
local function aim(id)
    remotes.children.BowAimUpdate.OnServerEvent:Fire(player,{
        clientAttackId=id,aimOrigin=v(0),aimDirection=v(1)})
end
local function last(name)
    for i=#messages,1,-1 do if messages[i].name==name then return messages[i].payload end end
end
local function grant(n)assert(Inventory.Grant(player,{[arrow.id]=n}))end
local function take(n)assert(Inventory.Take(player,{[arrow.id]=n}))end

qty(0);intent(1);advance(.9);aim(1);advance(2)
assert(not c:GetAttribute("AttackSerial") and shotCount==0 and damage==0 and last("CombatFeedback").kind==rules.Empty)
assert(Inventory.Grant(player,{[1]=7}))
assert(Inventory.Purchase(player,{[1]=2},{[arrow.id]=3}))
assert(Inventory.Count(player,1)==5)
qty(3);intent(2,"wrong_clip");assert(not c:GetAttribute("AttackSerial"));qty(3)
found=enemy;intent(3);qty(3);advance(2.5);aim(3);assert(shotCount==0);qty(3)
advance(2.9);aim(3);aim(3);qty(3)
local receiptBeforeShot=last("RewardReceipt");advance(3)
qty(2);assert(shotCount==1 and damage==40 and effects==1 and last("BowShotVisual").target==enemy)
local ammoSnapshot=last("ItemInventoryChanged")
assert(ammoSnapshot.receiptSource==nil and ammoSnapshot.deltas==nil and ammoSnapshot.character==c)
local remaining=0
for _,row in ipairs(ammoSnapshot.items)do if row.itemId==arrow.id then remaining+=row.quantity end end
assert(remaining==2 and last("RewardReceipt")==receiptBeforeShot,"shot updates inventory counts without a reward/expense toast")
aim(3);advance(4.01);intent(3);advance(4.95);aim(3);advance(5.1)
qty(2);assert(shotCount==1 and damage==40) -- replayed accepted intent outside its original cooldown
found=nil;intent(4);advance(5.95);aim(4);advance(6.11)
qty(1);assert(shotCount==2 and damage==40 and last("BowShotVisual").target==nil and not last("BowShotVisual").contactAudio)
advance(7.21);intent(5);advance(8.15);aim(5);c:SetAttribute("SkillStunEpoch",2);advance(8.30)
qty(1);assert(shotCount==2 and damage==40)
advance(9.4);intent(6);advance(10.29);aim(6);c:SetAttribute("EquippedItemInstanceId","swapped");advance(10.45)
qty(1);assert(shotCount==2)
advance(11.5);intent(7);advance(13.01);qty(1);assert(shotCount==2) -- no capture
advance(13.7);intent(8);advance(14.55);aim(8);take(1);qty(0);advance(14.72)
assert(shotCount==2 and damage==40 and last("CombatFeedback").kind==rules.Empty) -- stock drained before Release
advance(16);grant(201);qty(201)
local stacks={}
for _,row in ipairs(Inventory.Snapshot(player)) do
    if row.itemId==arrow.id then table.insert(stacks,row.quantity) end
end
assert(#stacks==2 and stacks[1]==200 and stacks[2]==1) -- independent of the wood used for purchase
block=wall;intent(9);advance(16.95);aim(9);advance(17.01)
qty(200);assert(shotCount==3 and damage==40 and last("BowShotVisual").contactAudio=="wall")
block=nil;take(200);qty(0)
local old=c;c=actor(player,"replacement")
advance(18.5);grant(1);intent(1);advance(19.45);aim(1);player.Character=old;advance(19.51);player.Character=c
qty(1);assert(shotCount==3) -- replacement invalidates pending shot, even with ammo
advance(21);c:SetAttribute("EquippedWeaponType","sword");intent(2);assert(melee==1);qty(1)
c:SetAttribute("EquippedWeaponType","bow")
advance(23.05);intent(3);advance(24.00);aim(3);advance(24.06)
qty(0);assert(shotCount==4 and damage==40,"the last arrow fires and leaves the bow empty")
grant(1)

-- Finite GP/TL budgets, synchronized separately from ordinary inventory.
local test=mod("BowTestAmmo")
local budget=test.New();assert(budget.remaining==100)
player:SetAttribute("Game1GameplayTestActive",true);c:SetAttribute("Game1GameplayTestOwner",7);c:SetAttribute("GameplayTestKind","player")
test.BindGameplay(player,c,budget)
for _=1,100 do assert(BowAmmo.Check(player,c) and BowAmmo.Spend(player,c)) end
assert(budget.remaining==0 and c:GetAttribute(rules.TestCountAttribute)==0 and not BowAmmo.Spend(player,c));qty(1)
local respawn=actor(player,"debug-respawn")
respawn:SetAttribute("Game1GameplayTestOwner",7);respawn:SetAttribute("GameplayTestKind","player")
test.BindGameplay(player,respawn,budget)
assert(not BowAmmo.Check(player,respawn) and not BowAmmo.Spend(player,c));qty(1)
player:SetAttribute("Game1GameplayTestActive",false);c=actor(player,"TL")
c:SetAttribute("WeaponLoadoutSource","studio-test");player:SetAttribute("Game1TestLoadoutActive",true)
test.BindLoadout(player,c,true)
canDebug=false;assert(not BowAmmo.Spend(player,c));canDebug=true;assert(BowAmmo.Spend(player,c))
assert(c:GetAttribute(rules.TestCountAttribute)==99);qty(1)
c=actor(player,"TL-respawn");c:SetAttribute("WeaponLoadoutSource","studio-test");test.BindLoadout(player,c,false)
assert(c:GetAttribute(rules.TestCountAttribute)==99);qty(1)
testMode=true
cache.StudioEconomyMode=nil;cache.ItemInventoryService=nil;cache.BowAmmoService=nil
mod("ItemInventoryService").Start();local pg=mod("BowAmmoService");pg.Start()
c=actor(player,"PG");local ok,why=pg.Check(player,c)
assert(not ok and why==rules.Unavailable and not pg.Spend(player,c));qty(1)

-- Actual client gating: manual held state and auto stop before action/approach.
local BowAmmo=mod("BowAmmoClient")
local cleared,actionFrames,travel=0,0,0
local automatic=true
local repeatInput={Clear=function()cleared+=1;automatic=false end,IsAutomatic=function()return automatic end,
    SetAutomatic=function(value)automatic=value end,NoteAttempt=function()end,HasHeld=function()return false end}
local movementController={CanAutomaticAttack=function()return true end}
local cameraController={AutoAimTarget=function()return enemy end,AutoAimFocus=function()error("empty inventory should not approach")end}
local AttackController={}
local Targeting={AttackAnchor=function()return enemy end}
local UiInputGuard={IsWorldSuspended=function()return false end}
local GuiService={MenuIsOpen=false}
local UserInputService={GetFocusedTextBox=function()end}
local NpcModal={IsOpen=function()return false end}
local animationController={}
local aimPoseController={GetAimRay=function()return v(0),v(1)end}
local attemptAttack
-- AMMO_CLIENT_GATE
player:SetAttribute(attr,0);advance(25)
assert(not AttackController.SetAutomaticAttack(true))
automatic=true;assert(not updateAutomatic(c,now,false) and not automatic);attemptAttack()
assert(actionFrames==0 and cleared==3 and #notices==1 and notices[1]=="Нет стрел")
advance(26.1);player:SetAttribute(attr,1);attemptAttack();assert(actionFrames==1)
assert(mod("LanguageContract").Translate("de-de","items.arrows")=="Arrows")
assert(mod("LanguageContract").Translate("de-de","hud.bow_no_arrows")=="Keine Pfeile")
assert(mod("LanguageContract").Translate("xx-xx","hud.bow_no_arrows")=="No arrows")
assert(shotCount==4 and clientClones==4,"one confirmed visual per committed shot, none on a failed or repeated Release")
-- Published roster restore: no acquisition delta is emitted for a saved bag.
testMode=false;rosterMode=true
cache.StudioEconomyMode=nil;cache.ItemInventoryService=nil;cache.BowAmmoService=nil
local durable=mod("ItemInventoryService");durable.Start()
local durableBow=mod("BowAmmoService");durableBow.Start()
local function enterProfile(id,count)
    selectedProfile={id=id,gold=0,gameplayInventory={schemaVersion=1,items=if count>0 then {{slot=1,itemId=arrow.id,quantity=count}} else {}}}
    player.Character=nil
    local nextActor=node(id,"Model",nil,{LifeState="Alive",EquippedWeaponType="bow"})
    local ready,reason,change=durable.PrepareProfile(player,nextActor,false)
    assert(ready, tostring(reason))
    nextActor.Parent=Workspace;player.Character=nextActor
    durable.Notify(player,change,"starter")
    assert(durable.Count(player,arrow.id)==count and player:GetAttribute(attr)==count,"restored bag must publish correct ammo count")
    return nextActor
end
local restored=enterProfile("saved-archer",9)
assert(BowAmmo.BlockReason(player,restored)==nil and durableBow.Check(player,restored))
assert(durableBow.Spend(player,restored) and durable.Count(player,arrow.id)==8 and player:GetAttribute(attr)==8)
local emptyActor=enterProfile("other-profile",0)
assert(BowAmmo.BlockReason(player,emptyActor)==rules.Empty and not durableBow.Check(player,emptyActor))
local back=enterProfile("saved-archer",8)
assert(durableBow.Check(player,back) and BowAmmo.BlockReason(player,back)==nil)
print("published roster: restored arrows, profile switch, client prediction and authoritative debit PASS")
print("bow ammo: actual inventory and registered remotes, debit at Release only, hit/miss/wall/cancellation, replay/no ammo, stocks, GP/TL/PG, auto/manual, one confirmed client visual per shot, fallback PASS")
