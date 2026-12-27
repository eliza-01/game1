// Drives the real MovementController, animation owner and mobile input wiring;
// engine signals/ControllerManager/animation tracks are deterministic doubles.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {resolve} from 'node:path';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const paths={
 UiInputGuard:'src/client/UiInputGuard.luau',
 MovementController:'src/client/character/MovementController.luau',
 CharacterAnimationController:'src/client/character/animation/CharacterAnimationController.luau',
 LifeAnimation:'src/client/character/animation/LifeAnimation.luau',
 SupplementalAnimation:'src/client/character/animation/SupplementalAnimation.luau',
 SkillCastPlayback:'src/client/character/animation/SkillCastPlayback.luau',
 MobileInputController:'src/client/character/MobileInputController.luau',
 MobileActionTouches:'src/client/character/mobile/MobileActionTouches.luau',
};
const read=p=>{
 try {return readFileSync(new URL('../../'+p,import.meta.url),'utf8');}
 catch(e) {if(!process.env.GAME1_QUEST_BASE_ROOT||e.code!=='ENOENT')throw e;return readFileSync(resolve(process.env.GAME1_QUEST_BASE_ROOT,p),'utf8');}
};
const fixture=String.raw` 
local function signal()
 local rows={}
 local function connect(_,fn)rows[fn]=true;return {Disconnect=function()rows[fn]=nil end}end
 return {Connect=connect,Once=connect,Fire=function(_,...)for fn in pairs(table.clone(rows)) do fn(...) end end}
end
local vmt={}
local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z or 0},vmt)end
vmt.__add=function(a,b)return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
vmt.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
vmt.__mul=function(a,n)return v(a.X*n,a.Y*n,a.Z*n)end
vmt.__div=function(a,n)return a*(1/n)end
vmt.__index=function(a,k)
 local m=math.sqrt(a.X^2+a.Y^2+a.Z^2)
 if k=="Magnitude" then return m end
 if k=="Unit" then return if m>0 then a/m else v(0,0) end
 if k=="Dot" then return function(b,c)return b.X*c.X+b.Y*c.Y+b.Z*c.Z end end
end
local Vector2={new=v,zero=v(0,0)}
local UDim2={new=function(...)return {...}end}
local Vector3={new=v,zero=v(0,0,0),yAxis=v(0,1,0)}
local function node(name)
 return {Name=name,WaitForChild=function(_,key)return node(key)end}
end
local function obj(class,parent)
 local o={ClassName=class,Parent=parent,attrs={},children={},attrsChanged={},propsChanged={}}
 function o:IsA(k)return self.ClassName==k end
 function o:WaitForChild(k)return self.children[k] end
 o.FindFirstChild=o.WaitForChild
 function o:FindFirstChildOfClass(k) for _,n in pairs(self.children) do if n:IsA(k) then return n end end end
 o.FindFirstChildWhichIsA=o.FindFirstChildOfClass
 function o:GetAttribute(k)return self.attrs[k] end
 function o:GetAttributeChangedSignal(k)
  self.attrsChanged[k]=self.attrsChanged[k] or signal();return self.attrsChanged[k]
 end
 function o:GetPropertyChangedSignal(k)
  self.propsChanged[k]=self.propsChanged[k] or signal();return self.propsChanged[k]
 end
 function o:SetAttribute(k,val)
  if self.attrs[k]==val then return end
  self.attrs[k]=val
  if self.attrsChanged[k] then self.attrsChanged[k]:Fire() end
 end
 return o
end
local workspace={Gravity=196.2,CurrentCamera={CFrame={LookVector=v(0,0,-1),RightVector=v(1,0,0)}}}
local player=obj("Player")
local pg=obj("PlayerGui",player);player.children.PlayerGui=pg
function pg:GetGuiObjectsAtPosition()return {}end
player.CharacterAdded,player.CharacterRemoving=signal(),signal()
local avatar=obj("Model",workspace);player.Character=avatar;avatar:SetAttribute("LifeState","Alive")
local function child(parent,name,class)
 local o=obj(class,parent);parent.children[name]=o;return o
end
local nav=child(avatar,"NavigationRoot","BasePart")
nav.AssemblyLinearVelocity=Vector3.zero;nav.AssemblyMass=1
nav.CFrame=workspace.CurrentCamera.CFrame
function nav:ApplyImpulse(delta)nav.AssemblyLinearVelocity+=delta end
child(avatar,"RootCollider","BasePart")
local manager=child(avatar,"ControllerManager","ControllerManager");manager.RootPart=nav
child(manager,"GroundController","GroundController")
child(manager,"AirController","AirController")
local floor=child(child(avatar,"GroundSensorPart","BasePart"),"GroundSensor","ControllerPartSensor")
floor.SensedPart={}
child(child(child(avatar,"Visual","Model"),"AnimationController","AnimationController"),"Animator","Animator")
local input={TouchEnabled=true}
for _,k in ipairs({"InputBegan","InputEnded","TouchStarted","TouchMoved","TouchEnded",
 "WindowFocusReleased","TextBoxFocused","TextBoxFocusReleased"}) do input[k]=signal() end
function input:IsKeyDown()return false end
local focused=false
function input:GetFocusedTextBox()return if focused then {} else nil end
local phys,anim=signal(),signal()
local registry={Players={LocalPlayer=player},Workspace=workspace,UserInputService=input,
 GuiService={MenuOpened=signal(),MenuClosed=signal()},
 RunService={PreSimulation=phys,PreAnimation=anim,IsStudio=function()return false end},
 ReplicatedStorage=node("ReplicatedStorage")}
local game={GetService=function(_,k)return assert(registry[k],k)end}
local script=node("Module");script.Parent=node("Parent");script.Parent.Parent=node("Parent2");script.Parent.Parent.Parent=node("Parent3")
local enum=setmetatable({},{__index=function(_,k)return k end})
local Enum=setmetatable({},{__index=function()return enum end})
local now=100;local os={clock=function()return now end}
local function warn()end
local timers={}
local task={spawn=function(fn,...)fn(...)end,defer=function(fn,...)fn(...)end,
 delay=function(after,fn)table.insert(timers,{at=now+after,callback=fn})end}
local Instance={new=function(k)return obj(k)end}
local config={InputBindings={MoveForward={"W"},MoveBackward={"S"},MoveLeft={"A"},MoveRight={"D"},
 WalkModifier={"Shift","Alt"},Jump={"Space"}},JumpGroundIgnoreTime=.2,JumpVelocity=24}
local tracks={}
local function track(id)
 local t={IsPlaying=false,Length=1,Speed=1,TimePosition=0,Stopped=signal(),Animation={AnimationId="rbxassetid://1"}}
 function t:Play(_,_,speed)self.IsPlaying=true;self.Speed=speed end
 function t:Stop()self.IsPlaying=false;self.Stopped:Fire()end
 function t:AdjustSpeed(speed)self.Speed=speed end
 function t:AdjustWeight()end
 tracks[id]=t;return t
end
local function descriptor(slot)
 return {clipId=slot,animationId="rbxassetid://1",looped=slot~="cast" and slot~="death" and slot~="attack"}
end
local water=false
local mobileGui=obj("ScreenGui",pg);mobileGui.AbsolutePosition=v(0,0);mobileGui.AbsoluteSize=v(800,450)
local activeUpper
local cache={
 PerformanceProbe={Wrap=function(_,fn)return fn end,IsCapturing=function()return false end},
 CharacterConfig=config,CharacterMovementConfig={RobloxSpeed=function()return 16 end,RobloxSpeedAtRunMultiplier=function()return 9 end,
 EquivalentRunSpeedForLocomotion=function()return 16 end,DefaultRunSpeed=16},
 AttackConfig={MovingTorsoYawLimit=2.3,BackpedalExitAngle=2.2},
 WeaponAttackMovement={Resolve=function()return {locomotionMode="Run",runSpeedMultiplier=.8}end},
 MeleeFacingPolicy={MaxResidualYaw=function()return 0 end},
 GameOptions={PlayerJumpSettings=function()return {heightMultiplier=1,descentTimeMultiplier=1}end,
  PlayerSwimmingSettings=function()return {jumpHeightMultiplier=1}end,CharacterLifePlaybackPercent=function()return 100 end},
 SurfaceSwimmingPolicy={},MonsterMovementContact={Limit=function()end},
 SurfaceSwimmingController={Reset=function()end,IsJumpSuspended=function()return false end,
  Update=function(c,_,m,_,_,direction)
    c:SetAttribute("Swimming",water)
    if water then
      m.MovingDirection=direction
      c:SetAttribute("MovementState",if direction.Magnitude>0 then "SwimMove" else "SwimIdle")
    end
    return water
  end},
 AttackTimelineConfig={ResolveCharacterRuntime=function()return {duration=1,playbackSpeed=1,animationSpeedPercent=100}end},
 GameplayAttackFallback={},MeleeHitPlan={Resolve=function()return {}end},GameplayTestAnimationPolicy={},
 WeaponBounceConfig={},AnimationSpeedScaling={ResolveForAnimation=function()return 100 end,RuleForAnimation=function()return nil,false end},
 AnimationResolver={ResolveLocomotion=function(_,slot)return descriptor(slot)end,Resolve=function(_,_,_,slot)return descriptor(slot)end,
 ListForCharacter=function()return {}end,ResolveAction=function(_,slot)return descriptor(slot)end},
 AnimationTrackCache={new=function()return {Get=function(_,d)return tracks[d.clipId] or track(d.clipId)end,
 IsLoaded=function(_,t)return t~=nil end,Prewarm=function()return {ready=0,total=0,elapsed=0}end}end},
 SocialAnimationPlayback={new=function()return {Stop=function()end}end},
 NativePlayerLowerTrack={PrewarmDescriptors=function()return {}end,Plan=function()return nil end},
 AttackUpperBodyComposer={Start=function()end,IsActive=function()return activeUpper~=nil end,
 Begin=function(_,_,_,valid) assert(valid());activeUpper=track("upper");activeUpper:Play(0,1,1);return activeUpper end,
 BeginExitBlend=function()end,Finish=function()if activeUpper then activeUpper:Stop();activeUpper=nil end;return false end,IsNative=function()return false end,GetBridgeName=function()return "fixture" end,GetExitBlendSeconds=function()return .1 end,
 End=function()if activeUpper then activeUpper:Stop();activeUpper=nil end end},
 DeathAnimationPolicy={Start=function(t)t:Play(0,1,1)end,LatchVisibleTerminalPose=function()return false end},
 MobileControlsView={Create=function()return {gui=mobileGui,radius=50,left={pad={Size={X={Offset=100}}},thumb={}},
  Layout=function()end,IsMoveZone=function(x)return x<300 end,RestStick=function()end,BeginStick=function()end,SetAim=function()end,SetAutomatic=function()end}end},
 MobileActionRegistry={SetListener=function()end,Register=function()end},
}
local factories={}
local function require(ref)
 local key=ref.Name
 if not cache[key] then cache[key]=assert(factories[key],key)() end
 return cache[key]
end
` ;
const scenarios=String.raw`
local Movement=require(node("MovementController"))
local Animation=require(node("CharacterAnimationController"))
local Mobile=require(node("MobileInputController"))
Movement.Start();Animation.Start()
local function state() return avatar:GetAttribute("MovementState"),avatar:GetAttribute("AnimationResolvedSlot") end
local function check(want,presentation)
 local got,slot=state()
 assert(got==want and slot==presentation, ("%s/%s expected; got %s/%s"):format(want,presentation,tostring(got),tostring(slot)))
end
local forward={UserInputType="Keyboard",KeyCode="W"}
local function press()input.InputBegan:Fire(forward,false);phys:Fire(.016)end
local function release()input.InputEnded:Fire(forward);phys:Fire(.016)end
local function inventory(open)pg:SetAttribute("Game1InventoryInputBlocked",if open then true else nil)end

check("Idle","idle")
press();check("Run","run")
assert(manager.MovingDirection.Magnitude==1 and tracks.run.IsPlaying)
inventory(true) -- before another physics step
check("Idle","idle")
assert(manager.MovingDirection.Magnitude==0 and not tracks.run.IsPlaying and tracks.idle.IsPlaying)
input.InputEnded:Fire(forward);press();check("Idle","idle")
inventory(false);phys:Fire(.016);check("Idle","idle")
press();check("Run","run")
-- The transient full-screen navigation chooser still publishes the world-input blocker.
-- Keep W held through open and close: cleared state cannot resume until new input.
inventory(true);check("Idle","idle")
inventory(false);phys:Fire(.016);check("Idle","idle")
release();press();check("Run","run")
focused=true;phys:Fire(.016);check("Idle","idle")
focused=false;phys:Fire(.016);check("Run","run")

avatar:SetAttribute("InCombat",true)
Movement.BeginAttackMovement("sword",1)
local attack=assert(Animation.PlayAction("attack"))
local attackEnd=avatar:GetAttribute("AnimationActionEndsAt")
local forced=v(7,3,2);nav.AssemblyLinearVelocity=forced
inventory(true);check("Idle","combat_idle");phys:Fire(.016)
assert(avatar:GetAttribute("AnimationActionSlot")=="attack" and avatar:GetAttribute("AnimationAttackLowerBodySlot")=="combat_idle")
assert(avatar:GetAttribute("AnimationActionEndsAt")==attackEnd and attack.endsAt==attackEnd)
assert(avatar:GetAttribute("AttackMovementActive") and tracks.upper.IsPlaying and nav.AssemblyLinearVelocity==forced)
now+=1.5
for _,timer in ipairs(timers) do if timer.at<=now then timer.callback() end end
Movement.EndAttackMovement()
inventory(false);avatar:SetAttribute("InCombat",false)
press()
local stopCast=assert(Animation.PlaySkillCast(avatar,{scope="base",slot="cast",variant=1},7,"town_teleport",3))
avatar:SetAttribute("SkillCastMovementSerial",7)
inventory(true);check("Idle","idle")
anim:Fire(.016)
assert(tracks.cast.IsPlaying and avatar:GetAttribute("SkillCastMovementSerial")==7)
stopCast();avatar:SetAttribute("SkillCastMovementSerial",nil)
inventory(false);release()

Mobile.Start(Movement,{AutoAimTarget=function()return nil end,AutoAimChanged=function()end},
 {AutomaticAttackChanged=function()end,SetAutomaticAttack=function()return false end,SetAttackHeld=function()end})
local function joystick()
 local finger=obj("InputObject");finger.UserInputType="Touch";finger.Position=v(100,300)
 input.TouchStarted:Fire(finger,false)
 finger.Position=v(100,260);input.TouchMoved:Fire(finger)
 phys:Fire(.016);return finger
end
local finger=joystick();check("Run","run")
inventory(true);check("Idle","idle")
assert(not mobileGui.Enabled)
finger.Position=v(100,207);input.TouchMoved:Fire(finger);phys:Fire(.016)
input.TouchEnded:Fire(finger);check("Idle","idle")
inventory(false);phys:Fire(.016);check("Idle","idle");assert(mobileGui.Enabled)
finger=joystick();check("Run","run")
input.TouchEnded:Fire(finger);phys:Fire(.016);check("Idle","idle")

water=true;press();check("SwimMove","swim_move")
inventory(true);phys:Fire(.016);check("SwimIdle","swim_idle")
water=false;phys:Fire(.016);check("Idle","idle")
inventory(false);nav.AssemblyLinearVelocity=Vector3.zero
input.InputBegan:Fire({UserInputType="Keyboard",KeyCode="Space"},false);phys:Fire(.016)
assert(avatar:GetAttribute("AnimationAirborne") and avatar:GetAttribute("AnimationResolvedSlot")=="jump_start")
local launched=nav.AssemblyLinearVelocity
floor.SensedPart=nil
inventory(true);phys:Fire(.016)
assert(avatar:GetAttribute("AnimationAirborne") and avatar:GetAttribute("AnimationResolvedSlot")=="jump_start" and nav.AssemblyLinearVelocity==launched)
avatar:SetAttribute("LifeState","Dying");anim:Fire(.016)
assert(avatar:GetAttribute("AnimationActionSlot")=="death" and tracks.death.IsPlaying)
inventory(false);inventory(true);phys:Fire(.016)
assert(avatar:GetAttribute("AnimationActionSlot")=="death" and tracks.death.IsPlaying)
return true
`;
const source=fixture+Object.entries(paths).map(([name,path])=>'factories.'+name+'=function()\n'+read(path)+'\nend\n').join('')+scenarios;
const vm=await LuauState.createAsync();
try {
 assert.deepEqual(await vm.loadstring(source,'inventory-stop-locomotion',true)(),[true]);
 console.log('PASS: intentional modal navigation input suspension, held/released W, actual joystick routing, idle/combat idle, unchanged attack/cast/death, swim/jump and carried velocity.');
} catch(e) {
 const line=Number(String(e).match(/:(\d+):/)?.[1]);
 if(line)console.error(source.split('\n').slice(line-4,line+3).join('\n'));
 throw e;
} finally {vm.destroy();}
