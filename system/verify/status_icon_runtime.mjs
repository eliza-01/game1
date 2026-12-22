import {readFileSync} from 'node:fs';
import {LuauState} from 'luau-web';
const read=p=>readFileSync(new URL('../../'+p,import.meta.url),'utf8');
const fixture=String.raw`
local function signal()
 local callbacks={}
 local s={}
 function s:Connect(f)table.insert(callbacks,f);return{Disconnect=function()end}end
 s.Once=s.Connect
 function s:Fire(...)for _,f in ipairs(callbacks) do f(...) end end
 return s
end
local objects={}
local Instance={}
local autoLoad=false
function Instance.new(class)
 local o={ClassName=class,Visible=true,IsLoaded=autoLoad,ZIndex=1,Destroying=signal(),attrs={},signals={}}
 function o:GetPropertyChangedSignal(key)self.signals[key]=self.signals[key] or signal();return self.signals[key]end
 function o:FindFirstChild(name)for _,ch in ipairs(objects)do if ch.Parent==self and ch.Name==name then return ch end end return nil end
 function o:Destroy()self.Destroying:Fire();self.Parent=nil;self.destroyed=true end
 function o:SetAttribute(k,v)self.attrs[k]=v end
 table.insert(objects,o);return o
end
local UDim2={fromOffset=function(x,y)return{x,y}end,fromScale=function(x,y)return{x,y}end}
local UDim={new=function(a,b)return{a,b}end}
local Vector2={new=function(x,y)return{x,y}end}
local Color3={fromRGB=function(a,b,c)return{a,b,c}end}
local Enum=setmetatable({},{__index=function(_,k)return setmetatable({},{__index=function(_,v)return v end})end})
local fetched={}
local ContentProvider={PreloadAsync=function(_,probes) for _,p in ipairs(probes)do fetched[p.Image]=(fetched[p.Image] or 0)+1 end end,GetAssetFetchStatus=function()return Enum.AssetFetchStatus.Success end}
local game={GetService=function()return ContentProvider end}
local task={spawn=function(f)f()end,delay=function()end}
local os={clock=function()return 0 end}
local art=(function()
`+read('src/client/HudIconArt.luau')+String.raw`
end)()
local actual=art.Bindings['status.skill_poison']
art=table.clone(art);art.Bindings=table.clone(art.Bindings)
art.Bindings['status.skill_test_unassigned']=nil
art.Bindings['status.skill_test_assigned']={Image='rbxassetid://777123',Rect={12,24,64,64}}
local root={}
function root:WaitForChild(name)return name end
local script={Parent=root}
local icons
local function require(ref)
 if ref=='HudIconArt' then return art end
 if ref=='HudIcons' then return icons end
 if ref=='HudPressFeedback' or ref=='HudButtonTheme' then return {} end
 error(ref)
end
icons=(function()
`+read('src/client/HudIcons.luau')+String.raw`
end)()
script={Parent={Parent=root}}
local view=(function()
`+read('src/client/combat/BuffIconView.luau')+String.raw`
end)()
local function children(parent,class)
 local result={}
 for _,o in ipairs(objects) do if o.Parent==parent and o.ClassName==class then table.insert(result,o) end end
 return result
end
local row={id='skill_test_unassigned',name='Test',color={},iconMask={'#........','.........','.........','.........','.........','.........','.........','.........','.........'}}
local parent={}
local no=view.Create(parent,row,32)
assert(no.attrs.Game1StatusIconSource=='Unassigned' and #children(no,'ImageLabel')==0 and #children(no,'Frame')==1)
icons.PreloadStatus()
assert(fetched['rbxassetid://777123']==1)
row.id='skill_test_assigned'
local frame=view.Create(parent,row,32)
local canvas=assert(frame:FindFirstChild('HudIcon'))
local image=assert(canvas:FindFirstChild('AtlasSprite'))
assert(frame.attrs.Game1StatusIconSource=='Atlas' and frame.attrs.Game1StatusIconKey=='status.skill_test_assigned')
assert(#children(frame,'Frame')==1 and #children(canvas,'Frame')==0)
assert(image.Image=='rbxassetid://777123' and image.ImageRectOffset[1]==12 and image.ImageRectOffset[2]==24 and image.ImageRectSize[1]==64)
assert(fetched['rbxassetid://777123']==1,'duplicate preload')
image.IsLoaded=true;image:GetPropertyChangedSignal('IsLoaded'):Fire()
assert(image.ImageTransparency==0 and not canvas:FindFirstChild('AtlasUnavailable'))
-- Current generated editor assignment, if any, must resolve exactly.
if actual then
 row.id='skill_poison';row.name='Poison'
 local tile=view.Create(parent,row,30)
 local assigned=assert(tile:FindFirstChild('HudIcon')):FindFirstChild('AtlasSprite')
 assert(assigned.Image==actual.Image and assigned.ImageRectOffset[1]==actual.Rect[1] and assigned.ImageRectOffset[2]==actual.Rect[2])
 assert(#children(tile,'Frame')==1)
 print('LIVE assigned Poison',assigned.Image,assigned.ImageRectOffset[1],assigned.ImageRectOffset[2])
end
print('PASS: assigned status uses canonical renderer; no legacy mask even while loading; unassigned fallback; prewarm dedup; exact rect')
`;
const state=await LuauState.createAsync({print:(...args)=>console.log(...args)});
try {await state.loadstring(fixture,'status-icon-runtime',true)()} finally {state.destroy()}
