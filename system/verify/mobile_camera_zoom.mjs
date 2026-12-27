// Exercise actual CameraController input handlers and authored mobile bounds.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {LuauState} from 'luau-web';
const root=new URL('../../',import.meta.url);
const read=p=>readFileSync(new URL(p,root),'utf8');
const camera=read('src/client/character/CameraController.luau').replace(/return CameraController\s*$/,'CameraController.TestDistance=function() return distance end\nreturn CameraController');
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
local touch=false;local layoutChanged=signal()
local studio=true;local modal=false;local hover=false;local lastProcessed
local inputs={InputBegan=signal(),InputEnded=signal(),InputChanged=signal(),WindowFocusReleased=signal(),GetFocusedTextBox=function() return nil end}
local guiService={MenuIsOpen=false}
local workspace={ChildAdded=signal(),ChildRemoved=signal(),FindFirstChild=function()end}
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
 CharacterConfig={CameraMinDistance=4,CameraMaxDistance=18,CameraZoomStep=1.25,InputBindings={CameraOrbit={"MouseButton2"}}},
 UiInputMode={IsTouchLayout=function()return touch end,WatchLayout=function(cb)return layoutChanged:Connect(cb)end},
 UiInputGuard={IsWorldSuspended=function()return modal end,BlocksWorldInput=function(_,processed)lastProcessed=processed;return processed==true or hover or modal end},
 PerformanceProbe={Wrap=function(_,f)return f end},CharacterCameraHeading={},PublishedDebugAccess={},MobileAutoAimTargeting={}}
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
return true
`].join('\n');
const vm=await LuauState.createAsync();
try {assert.deepEqual(await vm.loadstring(source,'mobile-camera-zoom',true)(),[true]);} catch(e) {const line=Number(String(e).match(/:(\d+):/)?.[1]);if(line)console.error(source.split('\n').slice(line-3,line+2).join('\n'));throw e;}
finally {vm.destroy();}
console.log('PASS: actual camera wheel, Studio processed-wheel exemption, pinch, viewport mode changes, UI protection and mobile bounds');
