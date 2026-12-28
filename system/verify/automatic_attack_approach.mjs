// Real local attack loop + range/approach policy with deterministic engine doubles.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const root = new URL('../../', import.meta.url);
const read = file => readFileSync(new URL(file, root),'utf8');

const modules = {
  AttackRepeatInput:'src/client/combat/AttackRepeatInput.luau',
  HeldEquipmentPolicy:'src/shared/weapon/HeldEquipmentPolicy.luau',
  BowRangeGeometry:'src/shared/combat/BowRangeGeometry.luau',
  GameplayTestTargetPolicy:'src/shared/dev/GameplayTestTargetPolicy.luau',
  MobileAutoAimTargeting:'src/client/character/MobileAutoAimTargeting.luau',
  AutomaticAttackApproach:'src/client/combat/AutomaticAttackApproach.luau',
  AttackController:'src/client/combat/AttackController.luau',
};
const fixture = String.raw`
local function signal()
    local callbacks={}
    return {Connect=function(_,fn)table.insert(callbacks,fn)end,
        Fire=function(_,...) for _,fn in ipairs(callbacks) do fn(...) end end}
end
local vmt={}
local function v(x,y,z) return setmetatable({X=x,Y=y,Z=z},vmt) end
vmt.__add=function(a,b)return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
vmt.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
vmt.__mul=function(a,n)return v(a.X*n,a.Y*n,a.Z*n)end
vmt.__index=function(a,k)
    local magnitude=math.sqrt(a.X^2+a.Y^2+a.Z^2)
    if k=="Magnitude" then return magnitude end
    if k=="Unit" then return a*(1/magnitude) end
    if k=="Dot" then return function(b,c) return b.X*c.X+b.Y*c.Y+b.Z*c.Z end end
end
local Vector3={new=v}
local function typeof(x) return if getmetatable(x)==vmt then "Vector3" else type(x) end
local now=0
local os={clock=function()return now end}
local roots=0
local arms, ground, wall, lineWall = 0,true,false,false
local fired=0
local packets,delays,afterPose = {},{},nil
local task={delay=function(_,cb)table.insert(delays,cb)end}
local function token(name)
    local t={Name=name}
    function t:WaitForChild(child) return token(child) end
    function t:FireServer(...) fired+=1;packets[name]={...} end
    return t
end
local script=token("AttackController")
script.Parent=token("combat");script.Parent.Parent=token("client")
local Instance={new=function() local event=signal();return {Event=event,Fire=function(_,...)event:Fire(...)end} end}
local start=signal()
local character, target
local manual, locked, blocked, menu, textbox, npc=false,false,false,false,false,false
local modalChanged
local gui={GetAttributeChangedSignal=function() return signal() end}
local player={
    WaitForChild=function()return gui end,
    PlayerGui=gui,
    CharacterRemoving=signal(),
}
local monsters={}
local function model(parent, x,y,z, radius, kind)
    local object={Parent=parent,attrs={LifeState="Alive",Damageable=true,AttackRadius=radius,EquippedWeaponType=kind}}
    local body={Position=v(x,y,z),Size=v(2,2,2),CFrame={LookVector=v(1,0,0)},CollisionGroup="Game1ActorBodies",IsA=function(_,c)return c=="BasePart" end}
    local nav={Position=v(x,y+1.8,z),Size=v(2,2,1),CFrame={},CollisionGroup="Game1ActorBodies",IsA=body.IsA}
    function object:FindFirstChild(key)
        if key=="RootCollider" then return body elseif key=="NavigationRoot" then return nav end
    end
    function object:GetAttribute(key) return self.attrs[key] end
    function object:GetDescendants() return self.bones or {} end
    function body:IsDescendantOf(parent) return parent==object end
    return object,body,nav
end
local Workspace={
    CurrentCamera={CFrame={Position=v(0,4,-3)}},
    FindFirstChild=function(_,name) if name=="Monsters" then return monsters end end,
    Blockcast=function(_,_,_,delta,params)
        roots+=1
        assert(params.RespectCanCollide and params.CollisionGroup=="Game1ActorBodies" and delta.Magnitude<=3.001)
        assert(params.FilterDescendantsInstances[1]==character and params.FilterDescendantsInstances[2]==target)
        if wall then return {} end
    end,
    Raycast=function(_,origin,delta,params)
        if #params.FilterDescendantsInstances==2 then
            if params.RespectCanCollide==false then return nil end -- camera acquisition ray
            if ground then return {Normal=v(0,1,0),Material="ground"} end
        else
            arms+=1
            if lineWall then return {Instance={IsDescendantOf=function()return false end}} end
        end
    end,
}
local userInput={GetFocusedTextBox=function() return if textbox then {} else nil end,
    InputBegan=signal(),InputEnded=signal(),WindowFocusReleased=signal(),TextBoxFocused=signal()}
local guiService={MenuOpened=signal()}
local providers={Players={LocalPlayer=player}, ReplicatedStorage=token("RS"), RunService={RenderStepped=start},
    Workspace=Workspace,UserInputService=userInput, GuiService=guiService}
local game={GetService=function(_,key) return assert(providers[key],key) end}
local RaycastParams={new=function()return {}end}
local Enum={Material={Water="water"},RaycastFilterType={Exclude="exclude"},UserInputType={MouseButton1="mouse"}}
local registry={
    CharacterConfig={NavigationCenterOffset=2.8,NavigationHipHeight=1.8},
    AttackConfig={Range=10,MaxAimDistance=420,MeleeVerticalPadding=1.5,TorsoYawLimit=math.rad(70),MovingTorsoYawLimit=math.rad(135),VisualAimSendInterval=.12,MeleeAimCaptureLeadSeconds=.14},
    AttackPresentationPhase={AimRemoteName="VisualAim"},
    UiInputGuard={IsWorldSuspended=function()return blocked end},
    NpcModal={IsOpen=function()return npc end,OnChanged=function(fn) modalChanged=fn end},
    MnpcClientSpatialIndex={Ordered=function()error("auto approach must not rescan nearby candidates")end},
    BowAmmoClient={BlockReason=function()return nil end,Notice=function()end},
    PlayerPosePipeline={CancelAfterPose=function()afterPose=nil end,ScheduleAfterPose=function(_,_,cb)afterPose=cb end},
    BowProjectileConfig={ReleaseEvent="Release"},CharacterAttackHitEnd={Resolve=function(t)return t.events.HitEnd end},
    VisualAimReplicationPolicy={ShouldSend=function()return true end,Record=function()end},
    RigidEquipmentMount={GetBowReleaseOrigin=function()return v(0,1.4,0)end},
}
local function require(ref)
    local n=ref.Name
    return registry[n] or {}
end
local axis, facing, targetEvent = nil, nil, signal()
local Movement={
    SetAutomaticDirection=function(d)axis=d end,SetAutomaticFacing=function(d)facing=d end,
    CanAutomaticTravel=function()return not manual end,
    CanAutomaticAttack=function()return not locked end,
    BeginAimFacingCompensation=function()end,UpdateAimFacingCompensation=function()end,
    EndAimFacingCompensation=function()end,BeginAttackMovement=function()end,EndAttackMovement=function()end,
    UnlockFacing=function()end,MeleeMaxResidualYaw=function()return math.rad(70)end,
}
local Camera={
    AutoAimTarget=function()return target end,
    AutoAimFocus=function()
        local anchor=target and target:FindFirstChild("RootCollider")
        return target,anchor and (anchor.Position+v(0,1,0))
    end,
    AutoAimChanged=function(listener)targetEvent:Connect(listener)end,
}
local animationAttempts=0
local allowAction=false
local Anim={PlayAction=function(action)
    assert(action=="attack");animationAttempts+=1
    if allowAction then return {clipId="attack",durationSeconds=1,startedAt=now,endsAt=now+1,timeline={events={HitEnd={time=.5},Release={time=.5}}}} end
end}
local cameraDirection=v(0,0,-1)
local Aim={GetAimRay=function()return v(0,5,-2),cameraDirection end,BeginAttack=function()end,UpdateTarget=function()end,EndAttack=function()end}
local body
character,body=model(Workspace,0,0,0,7,"sword")
player.Character=character
local targetRoot
target,targetRoot=model(monsters,14,0,0)
__MODULES__
local Attack=registry.AttackController
Attack.Start(Movement,Anim,Aim,Camera)
local automatic=false
Attack.AutomaticAttackChanged(function(on)automatic=on end)
local function tick()
    now+=.11
    guiService.MenuIsOpen=menu
    start:Fire(.11)
end
tick()
assert(not axis and animationAttempts==0 and roots==0 and arms==0)
assert(Attack.SetAutomaticAttack(true) and automatic)
tick()
assert(axis.X==1 and animationAttempts==0 and roots==1 and arms==0)
local before=roots
now+=.01;start:Fire(.01)
assert(roots==before) -- reusable sample; no per-frame world cast

manual=true
tick()
assert(automatic and axis==nil and animationAttempts==0 and roots==before)
targetRoot.Position=v(6,0,0)
tick()
assert(automatic and axis==nil and animationAttempts==1 and roots==before and arms==1)
targetRoot.Position=v(14,0,0)
tick()
assert(axis==nil and automatic and animationAttempts==1)
Attack.SetAttackHeld("touch",true)
tick()
assert(not axis and animationAttempts==2) -- held manual hit still deliberate
Attack.SetAttackHeld("touch",false)
manual=false
tick()
assert(axis.X==1 and automatic and animationAttempts==2)
wall=true
tick();assert(axis==nil and automatic and animationAttempts==2)
wall=false;ground=false
tick();assert(axis==nil and automatic and animationAttempts==2)
ground=true
tick();assert(axis.X==1 and automatic)

targetRoot.Position=v(6,0,0)
lineWall=true
tick();assert(not axis and automatic and animationAttempts==2)
lineWall=false;ground=false;wall=true
tick();assert(not axis and animationAttempts==3) -- in range needs LOS, not a path
locked=true
tick();assert(not axis and animationAttempts==3 and automatic)
locked=false
character.attrs.SkillStunned=true
tick();assert(not axis and animationAttempts==3 and automatic)
character.attrs.SkillStunned=false
targetRoot.Position=v(0,9,0)
tick();assert(not axis and animationAttempts==3) -- upstairs is not a melee target
targetRoot.Position=v(0,-8,0)
tick();assert(not axis and animationAttempts==3)
ground=true;wall=false

character.attrs.EquippedWeaponType="bow"
character.attrs.AttackRadius=40
targetRoot.Position=v(55,0,0)
tick();assert(axis.X==1 and animationAttempts==3)
targetRoot.Position=v(38,0,0)
tick();assert(not axis and animationAttempts==4) -- does not close to melee
targetRoot.Position=v(55,0,0)
tick();assert(axis.X==1 and animationAttempts==4)
target.attrs.LifeState="Dying"
tick();assert(not axis and automatic and animationAttempts==4)
target=model(monsters,-45,0,0)
targetEvent:Fire(target)
tick();assert(axis.X==-1 and automatic)
target.Parent=nil
tick();assert(not axis and animationAttempts==4)
target=nil;targetEvent:Fire(nil)
tick();assert(not axis and not automatic)

target=model(monsters,50,0,0)
target.attrs.Game1GameplayTestOwner=777
assert(not Attack.SetAutomaticAttack(true) and not automatic) -- existing test isolation
target.attrs.Game1GameplayTestOwner=nil
assert(Attack.SetAutomaticAttack(true))
tick();assert(axis.X==1)
npc=true;modalChanged()
assert(not automatic and not axis)
npc=false
assert(Attack.SetAutomaticAttack(true))
tick();assert(axis.X==1)
blocked=true
tick();assert(not automatic and not axis)
blocked=false
assert(Attack.SetAutomaticAttack(true))
Attack.SetAutomaticAttack(false)
tick();assert(not automatic and not axis and fired==0)
-- Stable target body, including a long wolf and a skeleton with no matching names.
local targetPolicy=registry.MobileAutoAimTargeting
local frog, frogRoot=model(monsters,22,0,0)
local wolf,wolfRoot=model(monsters,55,0,0)
frog.GetDescendants=function()error("auto-target must not inspect bones")end
wolf.GetDescendants=frog.GetDescendants
registry.MnpcClientSpatialIndex.Ordered=function()return {wolf,frog} end
Workspace.CurrentCamera=nil
local selected,aim=targetPolicy.Acquire(character,100)
assert(selected==frog and aim==frogRoot and targetPolicy.Point(frog,aim,character)==frogRoot.Position)
frog.attrs.LifeState="Dead"
selected,aim=targetPolicy.Acquire(character,100);assert(selected==wolf and aim==wolfRoot)
-- Full real AttackController: initial aim, live packets, pinned target on death,
-- manual intent despite automatic mode, and actual bow socket at Release.
allowAction=true;character.attrs.EquippedWeaponType="sword";character.attrs.AttackRadius=10
local oldTarget,oldRoot=model(monsters,-6,0,0);target=oldTarget;targetEvent:Fire(target)
body.CFrame.LookVector=v(1,0,0)
assert(Attack.SetAutomaticAttack(true));local priorAttack=animationAttempts
tick();assert(facing.X<0 and animationAttempts==priorAttack,"pre-turn must not launch behind the character")
body.CFrame.LookVector=v(-1,0,0);tick()
assert(animationAttempts==priorAttack+1 and packets.AttackIntent[1].aimDirection.X<-.9 and packets.AttackIntent[1].aimOrigin.Z==0)
oldRoot.Position=v(-5,0,1);cameraDirection=v(0,0,1);tick()
assert(packets.VisualAim[3].X<-.8 and packets.MeleeAimUpdate[1].aimDirection.X<-.8)
oldTarget.attrs.LifeState="Dying";target=model(monsters,6,0,0);targetEvent:Fire(target);tick()
assert(packets.VisualAim[3].X<-.8,"in-flight hit cannot jump to the replacement or cursor")
delays[1]();table.clear(delays)
Attack.RequestAttack();assert(packets.AttackIntent[1].aimDirection.Z==1 and packets.AttackIntent[1].aimOrigin.Z==-2,"manual attack must use cursor even with auto enabled")
delays[1]();table.clear(delays)
character.attrs.EquippedWeaponType="bow";character.attrs.AttackRadius=43
body.CFrame.LookVector=v(1,0,0);local bowTarget,bowRoot=model(monsters,20,0,0);target=bowTarget;targetEvent:Fire(target)
assert(Attack.SetAutomaticAttack(true));tick()
assert(packets.AttackIntent[1].aimDirection.X>.9 and afterPose)
bowRoot.Position=v(20,0,2);cameraDirection=v(-1,0,0);afterPose()
assert(packets.BowAimUpdate[1].aimOrigin.Y==1.4 and packets.BowAimUpdate[1].aimDirection.X>.9 and packets.BowAimUpdate[1].aimDirection.Z>0,"Release must use live locked body from nock, not camera")
delays[1]();Attack.SetAutomaticAttack(false)

return true
`;
const vm = await LuauState.createAsync();
try {
  for (const file of ['src/client/character/MovementController.luau','src/client/character/CameraController.luau',
      'src/client/character/MobileInputController.luau','src/client/init.client.luau']) vm.loadstring(read(file),file,true);
  const glue = Object.entries(modules).map(([name,file]) => ('registry.'+name+'=(function()\n'+read(file)+'\nend)()')).join('\n');
  const program = fixture.replace('__MODULES__',()=>glue);
  try { assert.deepEqual(await vm.loadstring(program,'automatic-attack-approach',true)(),[true]); } catch(error) { const n=Number(String(error).match(/approach.*?:(\d+):/)?.[1]); if(n) console.error(program.split('\n').slice(n-4,n+3).map((line,i)=>`${n-3+i}: ${line}`).join('\n')); throw error; }
  console.log('PASS: automatic approach, manual priority, range and attack timing; collision, lost target, locks and disabled mode');
} finally { vm.destroy(); }
