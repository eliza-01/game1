// Real shared info dock with deterministic Roblox GUI bounds, lifecycle and restore input.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {resolve} from 'node:path';
const read=path=>{try{return readFileSync(new URL('../../'+path,import.meta.url),'utf8')}catch(error){
 if(!process.env.GAME1_QUEST_BASE_ROOT||error.code!=='ENOENT')throw error;
 return readFileSync(resolve(process.env.GAME1_QUEST_BASE_ROOT,path),'utf8');
}};
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const source=read('src/client/world/InformativeWindowDock.luau');
const bounds=read('src/client/HudHotbarBounds.luau');
const firePresenter=read('src/client/world/HouseFireplaceController.luau');
const fireState=read('src/client/world/FireplaceInfoState.luau');
const guard=read('src/client/UiInputGuard.luau');
const modal=read('src/client/npc/NpcModal.luau');

const pre=String.raw`
local function signal()
    local callbacks={}
    local function connect(_,f) callbacks[f]=true;return {Disconnect=function() callbacks[f]=nil end} end
    return {Connect=connect,Once=connect,Fire=function(_,...) for f in table.clone(callbacks) do f(...) end end}
end
local v=setmetatable({},{__index=function(_,k)return k end})
local Enum=setmetatable({},{__index=function()return v end})
local Vector2={new=function(x,y)return {X=x,Y=y}end}
local UDim={new=function(s,o)return {Scale=s,Offset=o}end}
local UDim2={new=function(sx,ox,sy,oy)return {X=UDim.new(sx,ox),Y=UDim.new(sy,oy)}end}
UDim2.fromOffset=function(x,y)return UDim2.new(0,x,0,y)end
UDim2.fromScale=function(x,y)return UDim2.new(x,0,y,0)end
local Color3={fromRGB=function(...)return {...}end}
local width,height=1280,900
local function new(kind)
    local kids,signals,attributes,attributeSignals={},{},{},{}
    local props={Name=kind,ClassName=kind,Enabled=true,Visible=true,AbsoluteSize=Vector2.new(0,0),AbsolutePosition=Vector2.new(0,0),Activated=signal(),ChildAdded=signal(),ChildRemoved=signal(),Destroying=signal()}
    if kind=="ScreenGui" then props.AbsoluteSize=Vector2.new(width,height) end
    local object={}
    function object:FindFirstChild(name) for _,child in kids do if child.Name==name then return child end end end
    function object:WaitForChild(name) return self:FindFirstChild(name) end
    function object:FindFirstChildOfClass(class) for _,child in kids do if child:IsA(class) then return child end end end
    function object:IsDescendantOf(root)
        local cursor=self.Parent
        while cursor do if cursor==root then return true end;cursor=cursor.Parent end
        return false
    end
    function object:GetAttribute(key) return attributes[key] end
    function object:SetAttribute(key,value)
        local old=attributes[key];attributes[key]=value
        if old~=value and attributeSignals[key] then attributeSignals[key]:Fire() end
    end
    function object:GetAttributeChangedSignal(key) attributeSignals[key]=attributeSignals[key] or signal();return attributeSignals[key] end
    function object:IsA(class) return class==kind or class=="GuiObject" and (kind=="Frame" or kind=="TextButton") end
    function object:GetPropertyChangedSignal(key) signals[key]=signals[key] or signal();return signals[key] end
    function object:Clone() return new(kind) end
    function object:Destroy() props.Destroying:Fire();for _,child in table.clone(kids) do child:Destroy() end; self.Parent=nil end
    function object:_Add(child) table.insert(kids,child);props.ChildAdded:Fire(child) end
    function object:_Remove(child) local i=table.find(kids,child);if i then table.remove(kids,i) end;props.ChildRemoved:Fire(child) end
    return setmetatable(object,{
        __index=function(_,key) if props[key]~=nil then return props[key] end; return object:FindFirstChild(key) end,
        __newindex=function(_,key,value)
            local old=props[key];props[key]=value
            if key=="Parent" then if old then old:_Remove(object) end;if value then value:_Add(object) end end
            if old~=value and signals[key] then signals[key]:Fire() end
        end,
    })
end
local Instance={new=new}
local player=new("Player");player.CharacterRemoving=signal()
player.Character=new("Model");player.Character:SetAttribute("LifeState","Alive")
local playerGui=new("PlayerGui");playerGui.Parent=player
local inset=signal()
local Gui={GetInsetArea=function(_,mode)
    assert(mode==Enum.ScreenInsets.CoreUISafeInsets)
    return {Min=Vector2.new(0,0),Max=Vector2.new(width,height)}
end,GetPropertyChangedSignal=function(_,prop)assert(prop=="TopbarInset");return inset end}
local game={GetService=function(_,key)return if key=="GuiService" then Gui else {LocalPlayer=player} end}
local device="desktop"
local cfg={status={titleFontPx=13,labelFontPx=12,timerFontPx=11,offsetXPx=0,offsetYPx=0}}
local settings={Changed=signal(),ActiveDevice=function()return device end,Current=function()return cfg end}
local layout={Resolve=function()return {jump={x=10,size=30},attack={y=12},gap=5}end,
    Context=function(w,h,panelHeight,preferred)
        assert(w==width and h==height)
        return {width=preferred,x=24,y=if panelHeight==40 then 78 else 159}
    end}
local script={Parent={WaitForChild=function(_,key)return key end,Parent={WaitForChild=function(self,key)return if key=="MobileHudLayout" or key=="HudHotbarBounds" or key=="UiInputGuard" or key=="NpcModal" then key else self end}}}
local function require(ref)
    return if ref=="UiPresentationSettings" then settings elseif ref=="HudHotbarBounds" then realBounds
        elseif ref=="UiInputGuard" then realGuard elseif ref=="NpcModal" then realModal else layout
end
local function module()
`;
const firePre=String.raw`
local heartbeat=signal()
local nearby
local longCaption=string.rep("Localized status ",40)
local fireDock
local camera={ViewportSize=Vector2.new(1024,768),ViewportPointToRay=function()return {Origin=1,Direction=2} end}
local timeNow=100
local openedFuels={}
local viewSource
local ws=new("Workspace")
ws.CurrentCamera=camera
function ws:GetServerTimeNow() return timeNow end
local function branch(_,key)
    if key=="Game1Shared" or key=="world" or key=="character" or key=="localization" then
        return {WaitForChild=branch}
    end
    return key
end
local world={
    Parent={WaitForChild=branch},
    WaitForChild=branch,
}
local function presenterModule()
local script={Parent=world}
local game={GetService=function(_,key)
    if key=="Workspace" then return ws end
    if key=="RunService" then return {Heartbeat=heartbeat} end
    if key=="ReplicatedStorage" then return {WaitForChild=branch} end
    return {LocalPlayer=player}
end}
local function require(ref)
    if ref=="UiPresentationSettings" then return settings end
    if ref=="InformativeWindowDock" then return fireDock end
    if ref=="FireplaceInfoState" then return realFireState end
    if ref=="CharacterSpatialRoot" then return {Get=function() return {Position="root"} end} end
    if ref=="PerformanceProbe" then return {Wrap=function(_,f)return f end} end
    if ref=="CameraController" then return {CursorPoint=function()return {X=.5,Y=.5} end} end
    if ref=="LanguageState" then return {Has=function()return false end,Current=function()return "en-us" end,Translate=function(key)
        if key=="hud.campfire" or key=="feedback.ready" or key=="hud.embers" then return longCaption end
        if key=="hud.seconds" then return "s" end
        return key
    end} end
    if ref=="FireplaceFuelPanel" then return {Create=function(parent,canUse)
        local form=new("Frame");form.Name="FuelDetails";form.Visible=false;form.Parent=parent
        local function hide() viewSource=nil;form.Visible=false end
        return {
            Height=144,
            Open=function(socket)
                if not canUse(socket) then return false end
                viewSource=socket;form.Visible=true;table.insert(openedFuels,socket);return true
            end,
            Step=function(socket)
                if viewSource==socket and canUse(socket) then return true end
                hide();return false
            end,
            Close=hide,
        }
    end} end
    if ref=="SocketSpatialRegistry" then return {
        Get=function(socket) return socket==nearby and {socket=socket} or nil end,
        Query=function(_,kind) assert(kind=="fireplace");return if nearby then {{socket=nearby}} else {} end,
        Use=function()return true end,Aim=function()return 4 end,
    } end
    return {}
end
`;
const post=String.raw`
end
fireDock=module()
local host=fireDock.Get()
local gui=assert(playerGui:FindFirstChild("Game1InformativeWindow"))
local panel,restore=gui:FindFirstChild("Panel"),gui:FindFirstChild("Restore")
local source,other=new("Attachment"),new("Attachment")
local function bottom() return gui.AbsoluteSize.Y*panel.Position.Y.Scale+panel.Position.Y.Offset end
host:Present("generic",source,"Fire",true)
assert(panel.Visible and bottom()==876) -- Inventory may attach after the status UI.
local inv=new("ScreenGui");inv.Name="Game1DevInventory";inv.Enabled=false;inv.Parent=playerGui
local bar=new("Frame");bar.Name="Hotbar";bar.AbsolutePosition=Vector2.new(408,800);bar.AbsoluteSize=Vector2.new(464,48);bar.Parent=inv
assert(bottom()==876)
inv.Enabled=true
assert(bottom()==792) -- Fixed 8px gap to actual quickbar top, not its bottom.
bar.AbsolutePosition=Vector2.new(408,720);bar.AbsoluteSize=Vector2.new(464,96)
assert(bottom()==712) -- Wrapped and repositioned bank moves a visible status panel.
cfg.status.offsetXPx,cfg.status.offsetYPx=10,-9;settings.Changed:Fire()
assert(bottom()==703 and panel.Position.X.Offset==10)
host:Fit(87);assert(panel.Size.Y.Offset==123 and bottom()==703)
cfg.status.offsetYPx=60;settings.Changed:Fire()
assert(bottom()==712) -- Downward customization cannot overlay controls.
bar.Visible=false;assert(bottom()==936)
bar.Visible=true;assert(bottom()==712)
bar.Parent=nil;assert(bottom()==936)
bar.Parent=inv;assert(bottom()==712)
do
    local changes=0
    local stop=realBounds.Watch(playerGui,function() changes+=1 end)
    local quest=new("TextButton");quest.Name="QuestToggle"
    quest.AbsolutePosition=Vector2.new(1200,681);quest.AbsoluteSize=Vector2.new(44,44);quest.Parent=inv
    local old=changes
    quest.AbsolutePosition=Vector2.new(1160,619);quest.Visible=false
    assert(changes==old) -- Right launchers no longer participate in the world-row anchor or the status.
    bar.AbsolutePosition=Vector2.new(408,710);assert(changes==old+1)
    stop();old=changes
    bar.AbsolutePosition=Vector2.new(408,720);assert(changes==old and bottom()==712)
end
cfg.status.offsetXPx,cfg.status.offsetYPx=-9,3;device="mobile";settings.Changed:Fire()
assert(panel.AnchorPoint.X==1 and panel.Position.X.Offset==-33 and panel.Position.Y.Offset==-156)
bar.AbsolutePosition=Vector2.new(420,583) -- No desktop constraint leaks onto touch.
assert(panel.Position.Y.Offset==-156)

local collapse=panel:FindFirstChild("Collapse")
assert(host:ActiveSource("generic")==source and collapse.Visible and not restore.Visible)
assert(not host:Toggle("generic",other))
host:SetToggleRouted("generic",source,true);assert(panel.Visible and not collapse.Visible and not restore.Visible)
collapse.Activated:Fire();assert(panel.Visible) -- An already hidden fallback is inert.
assert(host:Toggle("generic",source) and not panel.Visible and not restore.Visible)
assert(host:ActiveSource("generic")==source)
restore.Activated:Fire();assert(not panel.Visible)
assert(host:Toggle("generic",source) and panel.Visible and not collapse.Visible and not restore.Visible)
host:SetToggleRouted("generic",source,false);assert(collapse.Visible)
collapse.Activated:Fire();assert(not panel.Visible and restore.Visible)
restore.Activated:Fire();assert(panel.Visible and not restore.Visible)
host:SetToggleRouted("generic",source,true)
host:Forget(source);assert(not host:ActiveSource("generic") and not panel.Visible and not restore.Visible)
-- Exercise the real Fireplace presenter and Dock, not a copied typography factory.
local title=panel:FindFirstChild("SourceTitle")
local border=assert(panel:FindFirstChild("UIStroke"))
nearby=new("Attachment");nearby.Name="fire_socket";nearby.Parent=ws
nearby:SetAttribute("Game1FireplaceFuelState","embers")
nearby:SetAttribute("Game1FireplaceFuelEndsAt",108)
nearby:SetAttribute("Game1FireplaceFuelDuration",16)
nearby:SetAttribute("Game1FireplacePotPresent",true)
nearby:SetAttribute("Game1FireplaceQueueTotalSeconds",50)
nearby:SetAttribute("Game1FireplaceQueueRemainingSeconds",0)
nearby:SetAttribute("Game1FireplaceQueueSyncedAt",100)
nearby:SetAttribute("Game1FireplaceQueueActive",false)
presenterModule().Start()
local contents=assert(panel:FindFirstChild("Contents"))
local pane=assert(contents:FindFirstChild("fireplaceContents"))
for _, profile in ipairs({"desktop","mobile"}) do
    device=profile
    width,height=if profile=="mobile" then 270 else 1280, if profile=="mobile" then 380 else 900
    cfg.status.titleFontPx,cfg.status.labelFontPx,cfg.status.timerFontPx=36,36,36
    gui.AbsoluteSize=Vector2.new(width,height)
    settings.Changed:Fire()
    heartbeat:Fire(.11)
    assert(panel.Visible and pane.Visible and title.Text==longCaption)
    assert(title.Font==Enum.Font.GothamBold and title.TextTruncate==Enum.TextTruncate.AtEnd)
    assert(title.TextSize==36 and title.Size.X.Offset==-62 and not title:FindFirstChild("CaptionOutline"))
    assert(table.concat(title.TextColor3,",")=="255,227,155")
    assert(collapse.Size.X.Offset==44 and collapse.Size.Y.Offset==22 and not collapse:FindFirstChild("CheckMark"))
    assert(collapse.Position.X.Scale==1 and collapse.Position.X.Offset+collapse.Size.X.Offset==-6
        and collapse.Position.Y.Offset+collapse.Size.Y.Offset/2==27)
    local left,right=collapse:FindFirstChild("ChevronLeft"),collapse:FindFirstChild("ChevronRight")
    assert(left.Visible and right.Visible and left.Rotation==42 and right.Rotation==-42)
    assert(left.Size.X.Offset==5 and left.Size.Y.Offset==1 and right.Size.X.Offset==5 and right.Size.Y.Offset==1)
    assert(left.Position.X.Scale==.5 and right.Position.X.Scale==.5 and left.Position.X.Offset==-1.75 and right.Position.X.Offset==1.75)
    host:SetToggleRouted("fireplace",nearby,true)
    assert(host:Toggle("fireplace",nearby) and not panel.Visible and not restore.Visible) -- F/Fire action
    playerGui:SetAttribute("Game1InventoryInputBlocked",true)
    host:SetToggleRouted("fireplace",nearby,false) -- World row was removed while inventory is open.
    heartbeat:Fire(.11)
    assert(not panel.Visible and not restore.Visible and not collapse.Visible)
    restore.Activated:Fire();collapse.Activated:Fire()
    assert(not host:Toggle("fireplace",nearby))
    playerGui:SetAttribute("Game1InventoryInputBlocked",nil)
    assert(not panel.Visible and not restore.Visible)
    host:SetToggleRouted("fireplace",nearby,true)
    assert(host:Toggle("fireplace",nearby) and panel.Visible and collapse.Visible)
    playerGui:SetAttribute("Game1InventoryInputBlocked",true)
    assert(not panel.Visible and not restore.Visible and not host:IsExpanded("fireplace",nearby))
    collapse.Activated:Fire()
    playerGui:SetAttribute("Game1InventoryInputBlocked",nil)
    assert(panel.Visible and collapse.Visible and not restore.Visible)
    local questModal=new("ScreenGui")
    realModal.Show(questModal)
    assert(not panel.Visible and not restore.Visible and not host:Toggle("fireplace",nearby))
    questModal:Destroy()
    assert(panel.Visible and collapse.Visible)
    host:SetToggleRouted("fireplace",nearby,false)
    collapse.Activated:Fire()
    assert(not panel.Visible and not restore.Visible) -- No legacy fallback even outside inventory.
    restore.Activated:Fire();assert(not panel.Visible)
    assert(host:Toggle("fireplace",nearby) and panel.Visible and collapse.Visible)
    assert(table.concat(left.BackgroundColor3,",")=="255,227,155")
    assert(panel:FindFirstChild("UIStroke")==border and restore.Font==Enum.Font.GothamSemibold)
    for _, name in ipairs({"FuelRow","CookRow"}) do
        local row=assert(pane:FindFirstChild(name))
        local label,bg=assert(row.Label),assert(row.Bar)
        local text=assert(bg.Remaining)
        assert(row.Visible and label.Font==Enum.Font.GothamBold and text.Font==Enum.Font.GothamBold)
        assert(label.TextSize==36 and text.TextSize==36 and label.Size.X.Offset==65 and bg.Position.X.Offset==68)
        assert(table.concat(label.TextColor3,",")=="255,227,155" and table.concat(text.TextColor3,",")=="249,249,249")
        assert(label.TextTruncate==Enum.TextTruncate.AtEnd and text.TextTruncate==Enum.TextTruncate.AtEnd)
        assert(string.find(text.Text,longCaption,1,true)==1 and bg.ClipsDescendants)
        assert(text.Position.X.Offset==1 and text.Size.X.Scale==1 and text.Size.X.Offset==-2)
        assert(not label:FindFirstChild("CaptionOutline") and not bg:FindFirstChild("CaptionOutline"))
        local stroke=assert(text:FindFirstChild("CaptionOutline"))
        assert(stroke:IsA("UIStroke") and stroke.ApplyStrokeMode==Enum.ApplyStrokeMode.Contextual)
        assert(stroke.Thickness==1 and stroke.Transparency==0 and table.concat(stroke.Color,",")=="0,0,0")
        assert(bg.Fill.Size.X.Scale==(if name=="FuelRow" then .5 else 1))
    end
end
local cookRow=assert(pane:FindFirstChild("CookRow"))
host:SetToggleRouted("fireplace",nearby,true)
assert(collapse.Visible)
collapse.Activated:Fire()
assert(not panel.Visible and not restore.Visible and not host:IsExpanded("fireplace",nearby))
assert(host:Toggle("fireplace",nearby) and host:IsExpanded("fireplace",nearby))
host:SetToggleRouted("fireplace",nearby,false)
width,height=270,180
gui.AbsoluteSize=Vector2.new(width,height)
host:Fit(144,true)
assert(panel.Size.X.Offset>=240 and panel.Size.Y.Offset+math.abs(panel.Position.Y.Offset)<=height)
assert(contents.Size.Y.Offset<144 and collapse.Visible)
width,height=270,380
gui.AbsoluteSize=Vector2.new(width,height)
heartbeat:Fire(.11)
assert(not pane:FindFirstChild("CookingBook")) -- the unbound pot now lives in the world row.
nearby:SetAttribute("Game1FireplaceQueueRemainingSeconds",40)
nearby:SetAttribute("Game1FireplaceQueueActive",true)
timeNow=105;heartbeat:Fire(.11)
assert(cookRow.Bar.Remaining.Text=="35s" and math.abs(cookRow.Bar.Fill.Size.X.Scale-.3)<.001)
nearby:SetAttribute("Game1FireplaceQueueRemainingSeconds",31)
nearby:SetAttribute("Game1FireplaceQueueSyncedAt",109)
nearby:SetAttribute("Game1FireplaceQueueActive",false)
timeNow=140;heartbeat:Fire(.11)
assert(cookRow.Bar.Remaining.Text=="Paused · 31s" and math.abs(cookRow.Bar.Fill.Size.X.Scale-.38)<.001)
nearby:SetAttribute("Game1FireplaceFuelState","fire");heartbeat:Fire(.11)
-- Exact entry point: only the fuel stripe has a clickable target and opens its
-- own source within the same pane. F/checkmark closes that detail with the dock.
local fuelRow=assert(pane:FindFirstChild("FuelRow"))
local trigger=assert(fuelRow:FindFirstChild("FuelOptions"))
assert(trigger:IsA("TextButton") and not cookRow:FindFirstChild("FuelOptions"))
trigger.Activated:Fire()
local details=assert(pane:FindFirstChild("FuelDetails"))
assert(#openedFuels==1 and openedFuels[1]==nearby and details.Visible)
assert(not fuelRow.Visible and not cookRow.Visible)
assert(contents.Size.Y.Offset==144)
collapse.Activated:Fire();heartbeat:Fire(.11)
assert(not panel.Visible and not details.Visible and fuelRow.Visible)
trigger.Activated:Fire();assert(#openedFuels==1)
assert(host:Toggle("fireplace",nearby));heartbeat:Fire(.11)
trigger.Activated:Fire();assert(#openedFuels==2 and details.Visible)
nearby:SetAttribute("Game1FireplacePotPresent",false)
nearby:SetAttribute("Game1FireplaceFuelState","empty");heartbeat:Fire(.11)
assert(not panel.Visible and not details.Visible and not host:ActiveSource("fireplace"))
host:Present("another-provider",other,longCaption,true)
assert(title.Font==Enum.Font.GothamSemibold and title.TextTruncate==Enum.TextTruncate.None)
assert(not pane.Visible and restore.Font==Enum.Font.GothamSemibold)
assert(not collapse:FindFirstChild("CheckMark") and collapse:FindFirstChild("ChevronLeft").Visible
    and collapse:FindFirstChild("ChevronLeft").Position.X.Offset==9
    and collapse:FindFirstChild("ChevronLeft").Size.X.Offset==10)
assert(collapse.Size.X.Offset==26 and collapse.Size.Y.Offset==24 and collapse.Position.Y.Offset==5)
gui:Destroy()
return true
`;
const vm=await LuauState.createAsync();
try{
    const fixture=pre.replace("local function require(ref)", [ ["realBounds", bounds], ["realGuard", guard], ["realModal", modal] ]
      .map(([name,chunk])=>"local "+name+"=(function()\n"+chunk+"\nend)()").join("\n")+"\nlocal function require(ref)");
    const actual=fixture+source+'\nend\nlocal realFireState=(function()\n'+fireState+'\nend)()\n'+firePre+firePresenter+post;
    assert.deepEqual(await vm.loadstring(actual,'informative-dock-actual',true)(),[true]);
    console.log("PASS: actual dock late desktop hotbar, wrapping, visibility, height/offsets, mobile baseline, exclusive dock controls, exact 44×22 fireplace hitbox and half-size gold glyph on both profiles, fire typography, aggregate countdown/paused time, no redundant Cooking button, and fire strip embeds exact-source fuel options.");
}finally{vm.destroy();}

