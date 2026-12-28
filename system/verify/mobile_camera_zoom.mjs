// Exercise actual CameraController input handlers and authored mobile bounds.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {LuauState} from 'luau-web';
const root=new URL('../../',import.meta.url);
const read=p=>readFileSync(new URL(p,root),'utf8');
let camera=read('src/client/character/CameraController.luau');
// Replace only physical CFrame orbit computation; exercise real target and input lifecycle.
const orbitStart=camera.indexOf('local function setCameraOrbit('),orbitEnd=camera.indexOf('local function updateCamera(',orbitStart);
camera=camera.slice(0,orbitStart)+'local function setCameraOrbit() orbitCalls+=1 end\n'+camera.slice(orbitEnd);
camera=camera.replace(/return CameraController\s*$/,'CameraController.TestDistance=function() return distance end\nCameraController.TestAngles=function() return targetYaw,targetPitch end\nCameraController.TestSeed=function(c,r,m,b) character,root,autoAimModel,autoAimBody=c,r,m,b end\nCameraController.TestStep=updateCamera\nreturn CameraController');
const settings=read('src/shared/GameOptions.luau');
const source=[`
local function signal()
 local f={}
 return {Connect=function(_,cb)table.insert(f,cb);return {Disconnect=function()end}end,
 Fire=function(_,...)for _,cb in ipairs(f) do cb(...) end end}
end
local enum=setmetatable({},{__index=function(_,k)return k end})
local Enum=setmetatable({RenderPriority={Input={Value=1},Camera={Value=2}}},{__index=function()return enum end})
local function node(name)return {Name=name,WaitForChild=function(_,key)return node(key)end}end
local touch=false;local layoutChanged=signal();local orbitCalls=0
local vmt={};local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},vmt)end
vmt.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
vmt.__index=function(a,k)if k=="Magnitude" then return math.sqrt(a.X^2+a.Y^2+a.Z^2) end end
local function actor(life)return {Parent={},life=life,GetAttribute=function(self)return self.life end}end
local nextTarget,nextBody=nil,nil
local studio=true;local modal=false;local hover=false;local lastProcessed
local inputs={InputBegan=signal(),InputEnded=signal(),InputChanged=signal(),WindowFocusReleased=signal(),GetFocusedTextBox=function() return nil end}
local guiService={MenuIsOpen=false}
local workspace={ChildAdded=signal(),ChildRemoved=signal(),FindFirstChild=function()end,CurrentCamera={}}
local player={CharacterAdded=signal(),CharacterRemoving=signal()}
local services={Players={LocalPlayer=player},GuiService=guiService,Workspace=workspace,UserInputService=inputs,
 RunService={IsStudio=function()return studio end,BindToRenderStep=function()end},
 ReplicatedStorage=node("ReplicatedStorage")}
local game={GetService=function(_,k)return assert(services[k],k)end}
local script={Parent={WaitForChild=function(_,k)return node(k)end,Parent=node("client")}}
local Instance={new=function()return {Event=signal(),Fire=function()end}end}
local RaycastParams={new=function()return {}end}
local task={spawn=function()end}
local registry={camera={distance=10},mobileUi={hideMoveStick=true,zoomMinStuds=6,zoomMaxStuds=28}}
local modules={GameOptionsRegistry=registry,
 CharacterConfig={CameraMinDistance=4,CameraMaxDistance=18,CameraZoomStep=1.25,CameraTouchSensitivity=.01,CameraMinPitch=-1.2,CameraMaxPitch=1.2,InputBindings={CameraOrbit={"MouseButton2"}}},
 UiInputMode={IsTouchLayout=function()return touch end,WatchLayout=function(cb)return layoutChanged:Connect(cb)end},
 UiInputGuard={IsWorldSuspended=function()return modal end,BlocksWorldInput=function(_,processed)lastProcessed=processed;return processed==true or hover or modal end},
 PerformanceProbe={Wrap=function(_,f)return f end},CharacterCameraHeading={},PublishedDebugAccess={},MobileAutoAimTargeting={Point=function(m,b)return if m.life=="Alive" then b.Position else nil end,
 Acquire=function()return nextTarget,nextBody end}}
local function require(ref)return assert(modules[ref.Name],ref.Name)end
modules.GameOptions=(function()
`,settings,`end)()
local camera=(function()
`,camera,`end)()
camera.Start()
assert(modules.GameOptions.MobilePinchZoneRightPercent()==83)
registry.mobileUi.pinchZoneRightPercent=0;assert(modules.GameOptions.MobilePinchZoneRightPercent()==0)
registry.mobileUi.pinchZoneRightPercent=100;assert(modules.GameOptions.MobilePinchZoneRightPercent()==100)
registry.mobileUi.pinchZoneRightPercent=67;assert(modules.GameOptions.MobilePinchZoneRightPercent()==67)
local function wheel(z,processed)
 inputs.InputChanged:Fire({UserInputType="MouseWheel",Position={Z=z}},processed)
end
local function key(k,processed) inputs.InputBegan:Fire({UserInputType="Keyboard",KeyCode=k},processed==true) end
assert(camera.TestDistance()==10)
key("Home");assert(camera.TestDistance()==10)
wheel(-100,true);assert(camera.TestDistance()==10)
wheel(-100,false);assert(camera.TestDistance()==18)
wheel(100,false);assert(camera.TestDistance()==4)
touch=true;layoutChanged:Fire();assert(camera.TestDistance()==6)
wheel(-100,true);assert(camera.TestDistance()==28 and lastProcessed==false)
wheel(100,true);assert(camera.TestDistance()==6)
camera.PinchZoom(100,50);assert(math.abs(camera.TestDistance()-8.4)<.001)
for _=1,20 do camera.PinchZoom(100,50) end;assert(camera.TestDistance()==28)
for _=1,20 do camera.PinchZoom(100,200) end;assert(camera.TestDistance()==6)
hover=true;wheel(-10,true);assert(camera.TestDistance()==6);hover=false
modal=true;wheel(-10,true);assert(camera.TestDistance()==6);modal=false
guiService.MenuIsOpen=true;wheel(-10,true);assert(camera.TestDistance()==6);guiService.MenuIsOpen=false
wheel(-100,true);assert(camera.TestDistance()==28)
key("Home");assert(camera.TestDistance()==6)
key("PageDown");assert(camera.TestDistance()==7.25)
key("PageUp");assert(camera.TestDistance()==6)
key("End");assert(camera.TestDistance()==28)
modal=true;key("Home");assert(camera.TestDistance()==28);modal=false
key("Home",true);assert(camera.TestDistance()==28)
touch=false;layoutChanged:Fire();assert(camera.TestDistance()==18)
key("Home");assert(camera.TestDistance()==18)
local c,m=actor("Alive"),actor("Alive");local body={Parent={},Position=v(10,0,0)};local own={Parent={},Position=v(0,0,0)}
camera.TestSeed(c,own,m,body)
local yaw,pitch=camera.TestAngles();camera.TestStep(.016);body.Position=v(-10,6,0);camera.TestStep(.016)
local newYaw,newPitch=camera.TestAngles();assert(yaw==newYaw and pitch==newPitch and orbitCalls==2 and camera.AutoAimTarget()==m)
camera.RotateTouch({X=17,Y=9});newYaw,newPitch=camera.TestAngles();assert(newYaw~=yaw and newPitch~=pitch and camera.AutoAimTarget()==m)
nextTarget,nextBody=actor("Alive"),{Position=v(12,0,0)};m.life="Dying";camera.TestStep(.016)
assert(camera.AutoAimTarget()==nextTarget and orbitCalls==3)
local lastYaw,lastPitch=camera.TestAngles();assert(lastYaw==newYaw and lastPitch==newPitch)
return true
`].join('\n');
const vm=await LuauState.createAsync();
try {assert.deepEqual(await vm.loadstring(source,'mobile-camera-zoom',true)(),[true]);} catch(e) {const line=Number(String(e).match(/:(\d+):/)?.[1]);if(line)console.error(source.split('\n').slice(line-3,line+2).join('\n'));throw e;}
finally {vm.destroy();}
console.log('PASS: actual camera wheel, Studio processed-wheel exemption, pinch, viewport mode changes, UI protection and mobile bounds');
