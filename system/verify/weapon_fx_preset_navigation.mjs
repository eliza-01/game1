import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const source=readFileSync(new URL('../../src/client/dev/WeaponFxPresetPanel.luau',import.meta.url),'utf8');
const vm=await LuauState.createAsync({print:console.log});
try{
 const code=`
local buttons={}
local function signal()
 local f
 return {Connect=function(_,callback)f=callback;return {Disconnect=function()end}end,Once=function(_,callback)f=callback end,Fire=function(_,...)if f then f(...)end end}
end
local function obj()
 local fields={Activated=signal(),Destroying=signal()}
 return setmetatable({},{__index=fields,__newindex=function(_,k,v)fields[k]=v;if k=="Parent" and fields.Name then buttons[fields.Name]=fields end end})
end
local Instance={new=function()return obj()end}
local UDim2={fromOffset=function(...)return {...}end,new=function(...)return {...}end}
local UDim={new=function(...)return {...}end}
local Color3={fromRGB=function(...)return {...}end}
local Enum={Font={GothamBold=1,Gotham=2},TextTruncate={AtEnd=1},TextXAlignment={Left=1}}
local allowRequests=false;local requests={}
local remote={InvokeServer=function(_,payload)table.insert(requests,payload);return {ok=false,error="fixture"} end}
local receipt={IsA=function()return true end,OnClientEvent=signal()}
local remotes={FindFirstChild=function(_,key)return if key=="EnchantPresetRequest" then remote else receipt end}
local game={GetService=function(_,key)return {FindFirstChild=function()assert(allowRequests,"arrow navigation must not request the server");return remotes end}end}
local task={spawn=function(f)f()end,delay=function()end}
local Panel=(function()
${source}
end)()
local first={glowSpeed=.2};local second={glowSpeed=2}
local calls={}
local root=obj()
Panel.Create(root,function()error("selection must not save")end,function(settings)table.insert(calls,settings)end,
 {revision=1,presets={{id="a",name="A",settings=first},{id="b",name="B",settings=second}}},{index=1,expanded=true,name="draft"})
assert(#calls==0 and buttons.PresetName.Text=="draft" and not buttons.PresetLoad)
buttons.PresetNext.Activated:Fire()
assert(#calls==1 and calls[1]==second and buttons.PresetName.Text=="B")
buttons.PresetPrevious.Activated:Fire()
assert(#calls==2 and calls[2]==first and buttons.PresetName.Text=="A")
buttons.PresetPrevious.Activated:Fire()
assert(#calls==3 and calls[3]==second)
buttons.PresetNext.Activated:Fire()
assert(#calls==4 and calls[4]==first)
local c={rotationY=12};local d={rotationY=14};local categoryCalls={}
Panel.Create(obj(),function()return c end,function(settings)table.insert(categoryCalls,settings)end,
 {revision=2,categories={{id="fxcat_0001",name="Blue"},{id="fxcat_0002",name="Red"}},presets={{id="a",name="A",settings=first},{id="c",name="C",categoryId="fxcat_0001",settings=c},{id="b",name="B",categoryId="fxcat_0001",settings=second},{id="d",name="D",categoryId="fxcat_0002",settings=d}}},{index=1,expanded=true})
assert(buttons.PresetCategory.Text=="All (4)")
buttons.PresetCategoryNext.Activated:Fire();assert(buttons.PresetCategory.Text=="Uncategorized (1)" and categoryCalls[#categoryCalls]==first)
buttons.PresetCategoryNext.Activated:Fire();assert(buttons.PresetCategory.Text=="Blue (2)" and categoryCalls[#categoryCalls]==c)
buttons.PresetNext.Activated:Fire();assert(categoryCalls[#categoryCalls]==second)
buttons.PresetNext.Activated:Fire();assert(categoryCalls[#categoryCalls]==c)
allowRequests=true;buttons.PresetName.Text="Blue New";buttons.PresetSaveNew.Activated:Fire();assert(requests[#requests].categoryId=="fxcat_0001" and requests[#requests].id==nil)
buttons.PresetUpdate.Activated:Fire();assert(requests[#requests].categoryId=="fxcat_0001" and requests[#requests].id=="c")
allowRequests=false;buttons.PresetCategoryNext.Activated:Fire();assert(buttons.PresetCategory.Text=="Red (1)" and categoryCalls[#categoryCalls]==d)
print("PASS: immediate preset previews, wrapped category filter, authored order, save/update identity, preserved initial draft")
`;
 await vm.loadstring(code,'preset-nav',true)();
}finally{vm.destroy();}
