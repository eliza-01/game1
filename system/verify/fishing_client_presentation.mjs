
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {LuauState} from 'luau-web';
const source=readFileSync(new URL('../../src/client/character/FishingController.luau',import.meta.url),'utf8');
const pre=String.raw`
local function sig()
 local callbacks={}
 return {Connect=function(_,f)table.insert(callbacks,f);return {Disconnect=function()end} end,Fire=function(_,...)for _,f in callbacks do f(...) end end}
end
local actor={attrs={CustomCharacter=true,Level=1},changed=sig()}
function actor:GetAttribute(k)return self.attrs[k]end
function actor:GetAttributeChangedSignal()return self.changed end
local player={Character=actor,CharacterAdded=sig(),CharacterRemoving=sig(),WaitForChild=function()return {}end}
local remote={OnClientEvent=sig(),calls={},IsA=function()return true end}
function remote:FireServer(action,owner)assert(owner==actor);table.insert(self.calls,action)end
local inventory={InvokeServer=function()return {items={1}}end}
local changes={OnClientEvent=sig()}
local folder={WaitForChild=function()return remote end,FindFirstChild=function(_,key)return if key=="GetItemInventory" then inventory else changes end}
local function node(name)return setmetatable({Name=name,WaitForChild=function(_,key)return node(key) end},{__index=function(_,key)return node(key)end}) end
local RS={WaitForChild=function(_,key) if key=="Game1Remotes" then return folder end;return node(key) end}
local keys={}
local CAS={UnbindAction=function(_,k)keys[k]=nil end,BindActionAtPriority=function(_,k,f)keys[k]=f end}
local UIS={GetFocusedTextBox=function()return nil end}
local game={GetService=function(_,key)return ({Players={LocalPlayer=player},ReplicatedStorage=RS,ContextActionService=CAS,UserInputService=UIS})[key]end}
local script={Parent={Parent={UiInputGuard="Guard",UiInputMode="Mode",npc={NpcModal="Modal"},world={FloatingResourceFeedback="Feedback"}},animation={CharacterAnimationController="Animation"}}}
local paused,root,water,touch=false,{Position={0},AssemblyLinearVelocity={Magnitude=0}},true,false
local notices,prepares,played=0,0,0
local ready=true
local cache={FishingWater={Find=function()return if water then {} else nil end},FishingCatchPolicy={BestRod=function()return true end},CharacterSpatialRoot={Get=function()return root end},Guard={IsWorldSuspended=function()return paused end},Mode={IsTouchLayout=function()return touch end},Modal={IsOpen=function()return false end},Feedback={Notice=function()notices+=1 end},Animation={PrepareFishing=function()prepares+=1;coroutine.yield();return ready end,PlayFishing=function()played+=1 end}}
local function require(ref)return assert(cache[if type(ref)=="table" then ref.Name else ref])end
local jobs={}
local task={spawn=function(f)local co=coroutine.create(f);table.insert(jobs,co);assert(coroutine.resume(co))end,wait=function()coroutine.yield()end}
local function resume(i)local co=jobs[i];if coroutine.status(co)~="dead" then local ok,err=coroutine.resume(co);assert(ok,err)end end
local button,gui
local Instance={new=function(kind)local obj={Activated=sig()};if kind=="ScreenGui" then gui=obj elseif kind=="TextButton" then button=obj end;return obj end}
local Vector2={new=function(...)return {...}end}
local UDim2={fromScale=Vector2.new,fromOffset=Vector2.new}
local UDim={new=Vector2.new}
local Color3={fromRGB=Vector2.new}
local Enum=setmetatable({ContextActionPriority={High={Value=20}}},{__index=function(_,k)return setmetatable({},{__index=function(_,v)return v end})end})
`;
const post=String.raw`
water=false;Controller.Start()
assert(not button.Visible and prepares==0)
water=true;resume(1)
assert(button.Text=="E  Fish" and button.Visible and prepares==1 and #remote.calls==0)
button.Activated:Fire();button.Activated:Fire()
assert(button.Text=="E  Fish" and prepares==1 and #remote.calls==0)
resume(2);assert(#remote.calls==1 and remote.calls[1]=="start")
actor.attrs.Game1FishingPhase="fly";actor.attrs.Game1FishingPresentation="fly|1";actor.changed:Fire()
-- The real position math is unnecessary for this UI check; no motion.
root=nil;resume(1);root={Position=setmetatable({},{__sub=function()return {Magnitude=0}end}),AssemblyLinearVelocity={Magnitude=0}}
resume(1);assert(button.Text=="F  Stop fishing" and played==1)
touch=true;resume(1);assert(button.Text=="Stop fishing")
button.Activated:Fire();assert(remote.calls[2]=="stop")
actor.attrs.Game1FishingPhase=nil;actor.attrs.Game1FishingPresentation=nil;actor.changed:Fire()
resume(1);assert(button.Text=="Fish" and prepares==1)
local function replaceActor()
 local previous=actor
 actor={attrs={CustomCharacter=true,Level=1},changed=sig(),GetAttribute=previous.GetAttribute,GetAttributeChangedSignal=previous.GetAttributeChangedSignal}
 player.Character=actor;player.CharacterAdded:Fire(actor)
end
-- A pending input is cancelled on leaving the valid area during prewarm.
replaceActor();resume(1);assert(prepares==2)
button.Activated:Fire();water=false;resume(1);resume(3)
assert(#remote.calls==2 and not button.Visible)
water=true;resume(1);button.Activated:Fire();assert(#remote.calls==3)
-- A failed opportunistic preload is not retried on every poll; explicit input can retry.
replaceActor();ready=false;resume(1);resume(4);resume(1);resume(1)
assert(prepares==3 and notices==0 and button.Text=="Fish")
button.Activated:Fire();resume(5);assert(prepares==4 and notices==1 and #remote.calls==3)
ready=true;button.Activated:Fire();resume(6);assert(prepares==5 and #remote.calls==4)
return true
`;
const vm=await LuauState.createAsync();
try {
 const result=await vm.loadstring([pre,'local Controller=(function()',source,'end)()',post].join(String.fromCharCode(10)),'fishing-client-presentation',true)();
 assert.deepEqual(result,[true]);console.log('PASS fishing prewarm and stable action labels, one queued start, PC/touch stop');
} finally {vm.destroy();}
