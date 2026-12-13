-- Actual modules under Lua with minimal Roblox signal/UI/remote doubles.
table.freeze = function(t) return t end
table.clone = function(t) local r = {}; for k,v in pairs(t) do r[k]=v end; return r end
table.clear = function(t) for k in pairs(t) do t[k]=nil end end
local nativeRequire = require
local config = dofile('src/shared/inventory/DevInventoryConfig.luau')
local Session = dofile('src/server/inventory/DevInventorySession.luau')
local Bindings = dofile('src/client/inventory/HotbarBindings.luau')
local function signal()
    local s={handlers={}}
    function s:Connect(fn)
        local c={}; self.handlers[c]=fn
        function c:Disconnect() s.handlers[self]=nil end
        return c
    end
    function s:Once(fn)
        local c; c=self:Connect(function(...) c:Disconnect();fn(...) end);return c
    end
    function s:Fire(...)
        local copy=table.clone(self.handlers)
        for c,fn in pairs(copy) do if self.handlers[c] then fn(...) end end
    end
    return s
end
local function attrs(t)
    t.attrs={}; t.signals={}
    function t:GetAttribute(k) return self.attrs[k] end
    function t:SetAttribute(k,v)
        if self.attrs[k]==v then return end
        self.attrs[k]=v
        if self.signals[k] then self.signals[k]:Fire() end
    end
    function t:GetAttributeChangedSignal(k)
        self.signals[k]=self.signals[k] or signal(); return self.signals[k]
    end
    return t
end
local function node(t)
    function t:WaitForChild(k) return self[k] end
    function t:FindFirstChild(k) return self[k] end
    return t
end
local function character(slug)
    local c=attrs({Parent=true}); c:SetAttribute('LifeState','Alive'); c:SetAttribute('EquippedWeaponSlug',slug or '')
    return c
end
local function player(slug, allowed)
    return attrs({Character=character(slug),CharacterAdded=signal(),CharacterRemoving=signal(),allowed=allowed})
end
local slugs={dagger='newbie_dagger',sword='newbie_sword_01',bigsword='newbie_slayer_01',bow='newbie_bow',axe='newbie_axe'}
local models={}; for kind,slug in pairs(slugs) do models[slug]={slug=slug,weaponType=kind,modelAssetId='42'} end
models.other={slug='other',weaponType='sword',modelAssetId='42'}
local equips,unequips,restores=0,0,0
local failSlug,failRestore
local weapons={
    TestModel=function(kind) return slugs[kind] end,
    GetAvailable=function(slug) return models[slug] end,
    ListAvailable=function() local rows={}; for _,row in pairs(models) do rows[#rows+1]=row end; return rows end,
    Equip=function(c,slug,_,__,silent)
        if silent then restores=restores+1 else equips=equips+1 end
        if failSlug==slug or (silent and failRestore) then c:SetAttribute('EquippedWeaponSlug',''); return false,'fail' end
        c:SetAttribute('EquippedWeaponSlug',slug); return true
    end,
    Unequip=function(c,silent) if silent then restores=restores+1 else unequips=unequips+1 end; c:SetAttribute('EquippedWeaponSlug','') end,
}
local owner=player(slugs.bow,true)
local denied=player('',false)
local late=player('',true)
local Players={LocalPlayer=owner,PlayerAdded=signal(),PlayerRemoving=signal(),GetPlayers=function()return {owner,denied}end}
local access={ServerAllowed=function(p)return p.allowed end,ServerEnabled=function()return true end,ClientAllowed=function()return true end}
local selectionConfig=dofile('src/shared/weapon/WeaponSelectionConfig.luau')
local Shared=node{inventory=node{DevInventoryConfig=config},weapon=node{WeaponSelectionConfig=selectionConfig},dev=node{PublishedDebugAccess=access}}
local remotes=node{}
local ReplicatedStorage=node{Game1Shared=Shared,Game1Remotes=remotes}
local services={Players=Players,ReplicatedStorage=ReplicatedStorage}
local warnings={}
warn=function(msg) warnings[#warnings+1]=msg end
local now=100; os.clock=function()return now end
local function advance() now=now+1 end
local function expect(condition, message) if not condition then error(message or 'expectation failed',2) end end
local root=node{inventory=node{DevInventorySession=Session}}
script={Parent=node{Parent=root,WeaponEquipService=weapons}}
game={GetService=function(_,k)return assert(services[k],k)end}
require=function(v)return v end
typeof=type
-- Only RemoteFunction creation is needed for the real server service.
Instance={new=function(class)
    return setmetatable({IsA=function(_,k)return k==class end}, {__newindex=function(t,k,v)rawset(t,k,v); if k=='Parent' then v[t.Name]=t end end})
end}
local service=dofile(assert(arg[1]))
-- A missing new directory must not prevent the original selector or later services.
local originalShared = Shared.inventory
local originalServer = root.inventory
Shared.inventory = nil; root.inventory = nil
local bootstrap=dofile(assert(arg[4]))
local later=false
local snapshot, healthy=bootstrap.StartAll({
    {name='WeaponSelectionService',critical=false,start=service.Start},
    {name='DevInventoryService',critical=false,dependsOn={'WeaponSelectionService'},start=service.StartInventory},
    {name='LaterUIService',critical=false,start=function() later=true end},
})
expect(healthy and later and snapshot.WeaponSelectionService.status=='ready' and snapshot.DevInventoryService.status=='failed' and snapshot.LaterUIService.status=='ready')
service.Start()
expect(remotes.SelectWeapon and remotes.GetWeaponSelectionCatalog and not remotes.GetDevInventory)
local ok, err = pcall(service.StartInventory)
expect(not ok and tostring(err):find('Game1Shared.inventory.DevInventoryConfig',1,true))
Shared.inventory = originalShared
ok, err = pcall(service.StartInventory)
expect(not ok and tostring(err):find('Game1Server.inventory.DevInventorySession',1,true))
root.inventory = originalServer
service.StartInventory(); service.StartInventory()
local get=assert(remotes.GetDevInventory); local use=assert(remotes.UseDevInventoryItem)
local selector=assert(remotes.SelectWeapon)
local snapshot=get.OnServerInvoke(owner)
expect(snapshot.enabled and #snapshot.items==5)
for i,kind in ipairs(config.StarterTypes) do
    expect(snapshot.items[i].slot==i and snapshot.items[i].weaponType==kind and snapshot.items[i].slug==slugs[kind])
end
snapshot.items[1].slug='other' -- returned copies must not change server ownership
expect(get.OnServerInvoke(owner).items[1].slug==slugs.dagger)
expect(not get.OnServerInvoke(denied).enabled and not use.OnServerInvoke(denied,1).ok)
for _,slot in ipairs({0,6,10,1.5,math.huge,0/0,'1','other',{},true}) do expect(not use.OnServerInvoke(owner,slot).ok) end
expect(not use.OnServerInvoke(owner,nil).ok)
expect(equips==0)
expect(use.OnServerInvoke(owner,4).ok and equips==0,'same weapon does not clone')
advance(); expect(use.OnServerInvoke(owner,1).ok and owner.Character:GetAttribute('EquippedWeaponSlug')==slugs.dagger and equips==1)
local limited=use.OnServerInvoke(owner,2);expect(not limited.ok and limited.retryAfter>0 and limited.retryAfter<=.10,'hotbar spam guard')
expect(not selector.OnServerInvoke(owner,slugs.sword,true).ok,'selector shares cooldown')
now=now+.12;expect(use.OnServerInvoke(owner,3).ok and owner.Character:GetAttribute('EquippedWeaponSlug')==slugs.bigsword,'hotbar can switch before old 350ms interval')
now=now+.12;expect(use.OnServerInvoke(owner,1).ok,'independent next switch')
advance(); owner.Character:SetAttribute('AttackEndsAt',999); expect(not use.OnServerInvoke(owner,2).ok); owner.Character:SetAttribute('AttackEndsAt',nil)
advance(); owner.Character:SetAttribute('LifeState','Dead'); expect(not use.OnServerInvoke(owner,2).ok); owner.Character:SetAttribute('LifeState','Alive')
advance(); owner:SetAttribute('Game1GameplayTestActive',true); expect(not use.OnServerInvoke(owner,2).ok); owner:SetAttribute('Game1GameplayTestActive',nil)
advance(); failSlug=slugs.sword; expect(not use.OnServerInvoke(owner,2).ok and restores==1 and owner.Character:GetAttribute('EquippedWeaponSlug')==slugs.dagger); failSlug=nil
advance(); failSlug=slugs.sword;failRestore=true
local bad=use.OnServerInvoke(owner,2);expect(not bad.ok and bad.error:find('rollback failed') and #warnings==1,'rollback failure is explicit')
failSlug=nil;failRestore=nil;table.remove(warnings)
advance(); expect(use.OnServerInvoke(owner,2).ok and owner:GetAttribute('SelectedWeaponSlug')==slugs.sword and owner:GetAttribute('Game1PlaytestWeaponChosen'))
advance(); expect(selector.OnServerInvoke(owner,'other').ok,'legacy debug selector stays usable')
expect(not use.OnServerInvoke(late,1).ok,'not granted before joining')
Players.PlayerAdded:Fire(late); expect(#get.OnServerInvoke(late).items==5)
advance(); expect(use.OnServerInvoke(late,3).ok and late.Character:GetAttribute('EquippedWeaponSlug')==slugs.bigsword)
Players.PlayerRemoving:Fire(late); expect(not use.OnServerInvoke(late,3).ok,'session is released')
local newOwner=player('',false); Players.PlayerAdded:Fire(newOwner); newOwner.allowed=true
expect(#get.OnServerInvoke(newOwner).items==5,'late debug authorization')
local missingWeapons=table.clone(weapons); missingWeapons.TestModel=function(kind) if kind~='sword' then return slugs[kind] end end
local missing=Session.Create(config,missingWeapons); missing.Grant(owner)
expect(#missing.Snapshot(owner)==4 and missing.Resolve(owner,2)==nil and missing.Resolve(owner,3).slug==slugs.bigsword,'missing slot remains empty, no index shift')
expect(#warnings==1)
print('server session + actual remote selection path PASS')

-- Local shortcut ownership and rebinding (no item consumption).
local b=Bindings.Create(config); b.SetItems(get.OnServerInvoke(owner).items)
for i=1,10 do expect(b.Bound(i)==nil) end
expect(not b.Assign(11,1) and not b.Assign(1,9))
expect(b.Assign(1,1) and b.Assign(10,4)); expect(b.Item(1).slug==slugs.dagger)
expect(b.Move(1,10) and b.Bound(1)==4 and b.Bound(10)==1)
expect(b.Assign(1,2) and b.Bound(1)==2); b.Clear(1); expect(b.Bound(1)==nil and b.Item(2)~=nil)
b.SetItems({}); expect(b.Bound(10)==nil)
print('shortcut bindings PASS')

-- Minimal actual Roblox UI properties, event routing and full-viewport geometry.
local function vector(x,y)
    local v={X=x,Y=y,Magnitude=math.sqrt(x*x+y*y)}
    return setmetatable(v,{__sub=function(a,b)return vector(a.X-b.X,a.Y-b.Y)end})
end
Vector2={new=vector}; Color3={fromRGB=function(...)return {...}end,new=function(...)return {...}end}
UDim2={new=function(sx,ox,sy,oy)return {sx=sx,ox=ox,sy=sy,oy=oy}end}
UDim2.fromOffset=function(x,y)return UDim2.new(0,x,0,y)end
UDim2.fromScale=function(x,y)return UDim2.new(x,0,y,0)end
Enum={Font={GothamBold='GothamBold'},ApplyStrokeMode={Border='Border'},ScreenInsets={None='None'},ZIndexBehavior={Global='Global'},
    UserInputType={MouseButton1='left',MouseButton2='right',MouseMovement='move'},UserInputState={Begin='begin',End='end'},
    ContextActionPriority={High={Value=3000}},ContextActionResult={Pass='pass',Sink='sink'},KeyCode={}}
for _,key in ipairs({'One','Two','Three','Four','Five','Six','Seven','Eight','Nine','Zero'}) do Enum.KeyCode[key]=key end
local atlasLoaded=true
-- Nonzero left/top safe insets: full-viewport ScreenGui has a negative
-- origin in CoreUI coordinates; raw mouse coordinates are NOT GUI coordinates.
local inset=vector(8,36)
local function guiObject(class)
    local props={Name=class,ClassName=class,Visible=true,Enabled=true,Interactable=true,AnchorPoint=vector(0,0),Position=UDim2.fromOffset(0,0),Size=UDim2.fromScale(1,1),DisplayOrder=20,ZIndex=1,
        InputBegan=signal(),Activated=signal(),Destroying=signal(),IsLoaded=class=="ImageLabel" and atlasLoaded}
    local children,changes={},{}
    local object=attrs({})
    local function getSize()
        if class=='ScreenGui' or class=='PlayerGui' then return vector(1280,720) end
        local parentSize=props.Parent and props.Parent.AbsoluteSize or vector(1280,720)
        local s=props.Size;return vector(parentSize.X*s.sx+s.ox,parentSize.Y*s.sy+s.oy)
    end
    function object:GetPropertyChangedSignal(k) changes[k]=changes[k] or signal();return changes[k] end
    function object:FindFirstChild(k) return children[k] end
    function object:WaitForChild(k) return children[k] end
    function object:IsA(k) return class==k end
    function object:Destroy() props.Destroying:Fire(); if props.Parent then props.Parent._children[props.Name]=nil end;props.Parent=nil end
    object._children=children
    return setmetatable(object,{
        __index=function(_,k)
            if k=='AbsoluteSize' then return getSize() end
            if k=='AbsolutePosition' then
                if class=='ScreenGui' then return vector(-inset.X,-inset.Y) end
                if class=='PlayerGui' then return vector(0,0) end
                local p,s=props.Parent.AbsolutePosition,props.Parent.AbsoluteSize
                local my=getSize();local v=props.Position;local a=props.AnchorPoint
                return vector(p.X+s.X*v.sx+v.ox-my.X*a.X,p.Y+s.Y*v.sy+v.oy-my.Y*a.Y)
            end
            return props[k]
        end,
        __newindex=function(_,k,v)
            if k=='Parent' then if props.Parent then props.Parent._children[props.Name]=nil end; if v then v._children[props.Name]=object end end
            props[k]=v; if changes[k] then changes[k]:Fire() end
        end,
    })
end
Instance.new=guiObject
local gui=guiObject('PlayerGui')
local wallet=guiObject('ScreenGui');wallet.Name='Game1Wallet';wallet.Parent=gui
local plate=guiObject('Frame');plate.Name='Gold';plate.AnchorPoint=vector(0,1);plate.Size=UDim2.fromOffset(116,56);plate.Position=UDim2.new(0,14,1,-14);plate.Parent=wallet
local coin=guiObject('Frame');coin.Name='Coin';coin.Active=true;coin.Interactable=true;coin.Size=UDim2.fromOffset(56,56);coin.Parent=plate
local pointer=vector(0,0)
local focused=nil
local Input={TouchEnabled=false,KeyboardEnabled=true,InputChanged=signal(),InputEnded=signal(),WindowFocusReleased=signal(),GetMouseLocation=function()return vector(pointer.X+inset.X,pointer.Y+inset.Y) end,GetFocusedTextBox=function()return focused end}
local menuChanged=signal()
local GuiService={MenuIsOpen=false,GetPropertyChangedSignal=function(_,k) expect(k=="MenuIsOpen");return menuChanged end}
local action, keyCount
local Actions={BindActionAtPriority=function(_,name,fn,touch,priority,...)expect(not touch and priority>3000);action=fn;keyCount=select('#',...) end,UnbindAction=function()action=nil end}
services.UserInputService=Input;services.GuiService=GuiService;services.ContextActionService=Actions
local getRequests,useRequests=0,0
function get:InvokeServer()getRequests=getRequests+1;return self.OnServerInvoke(owner)end
function use:InvokeServer(slot)useRequests=useRequests+1;return self.OnServerInvoke(owner,slot)end
local timers={}
local delayedSpawn=nil
local holdSpawn=false
task={spawn=function(fn) if holdSpawn then expect(not delayedSpawn);delayedSpawn=fn else fn() end end,
    delay=function(seconds,fn) timers[#timers+1]={at=now+seconds,fn=fn} end}
local function runTimers(seconds)
    now=now+seconds
    local current=timers;timers={}
    for _,timer in ipairs(current) do
        if timer.at<=now then timer.fn() else timers[#timers+1]=timer end
    end
end
local function releaseRequest()
    local fn=assert(delayedSpawn);delayedSpawn=nil;holdSpawn=false;fn()
end
Enum.TextXAlignment={Left="Left",Center="Center",Right="Right"}; Enum.TextYAlignment={Center="Center",Bottom="Bottom"}
script={Parent={Parent=node{HudIcons={Has=function() return false end}}}}
local View=dofile('src/client/inventory/DevInventoryView.luau')
script={Parent=node{HotbarBindings=Bindings,DevInventoryView=View}}
local Controller=dofile('src/client/inventory/DevInventoryController.luau')
Input.TouchEnabled=true;Input.KeyboardEnabled=false;Controller.Attach(wallet,plate,coin);expect(getRequests==0 and not gui:FindFirstChild('Game1DevInventory'))
-- Touch-capable PC must not be excluded by hardware capability.
Input.KeyboardEnabled=true;Controller.Attach(wallet,plate,coin)
expect(getRequests==1 and keyCount==10)
local ui=assert(gui:FindFirstChild('Game1DevInventory'))
local grid=assert(ui:FindFirstChild('Inventory'));local bar=assert(ui:FindFirstChild('Hotbar'))
expect(not ui:FindFirstChild('DarkOverlay'),'no fullscreen overlay')
expect(grid.BackgroundTransparency==0.36 and grid.Active and grid.BackgroundColor3[1]==0 and grid.BackgroundColor3[2]==0 and grid.BackgroundColor3[3]==0)
local ghost=assert(ui:FindFirstChild('DragGhost'));local toggle=assert(plate:FindFirstChild('Coin'))
expect(ui.Enabled and not grid.Visible and toggle.Active and toggle.Interactable and wallet.DisplayOrder==20 and wallet:GetAttribute("DevInventoryState")=="ready")
for i,letter in ipairs({'d','s','B','b','a'})do expect(grid:FindFirstChild('Item'..i).Text==letter)end
for i=6,9 do expect(grid:FindFirstChild('Item'..i).Text=='')end
for i=1,10 do expect(bar:FindFirstChild('Shortcut'..i).Text=='')end
local function key(k)
    return action('Game1DevInventoryHotbar',Enum.UserInputState.Begin,{KeyCode=k})
end
expect(key('One')=='sink' and useRequests==0)
toggle.InputBegan:Fire({UserInputType='left'});expect(grid.Visible and gui:GetAttribute('Game1InventoryInputBlocked') and wallet.DisplayOrder>ui.DisplayOrder)
local function center(obj)local p,s=obj.AbsolutePosition,obj.AbsoluteSize;return vector(p.X+s.X/2,p.Y+s.Y/2)end
local function pointerEvent(kind)
    return {UserInputType=kind,Position={X=pointer.X,Y=pointer.Y,Z=0}}
end
local function ghostCentered()
    local c=center(ghost)
    expect(math.abs(c.X-pointer.X)<0.001 and math.abs(c.Y-pointer.Y)<0.001,'ghost center must follow GUI pointer')
end
local function drop(from,to)
    pointer=center(from);from.InputBegan:Fire(pointerEvent('left'))
    pointer=center(to);Input.InputChanged:Fire(pointerEvent('move'));expect(ghost.Visible);ghostCentered()
    -- Release near the lower/right edge: raw mouse would miss the slot.
    local p,s=to.AbsolutePosition,to.AbsoluteSize
    pointer=vector(p.X+s.X-1,p.Y+s.Y-1)
    Input.InputChanged:Fire(pointerEvent('move'));ghostCentered()
    Input.InputEnded:Fire(pointerEvent('left'));expect(not ghost.Visible)
end
local one=bar:FindFirstChild('Shortcut1');local ten=bar:FindFirstChild('Shortcut10')
local dagger=grid:FindFirstChild('Item1');local bow=grid:FindFirstChild('Item4')
drop(dagger,one);drop(bow,ten);expect(one.Text=='d' and ten.Text=='b' and dagger.Text=='d' and useRequests==0)
drop(one,ten);expect(one.Text=='b' and ten.Text=='d' and useRequests==0)
-- Focus loss cancels a partially dragged item; no assignment/remote.
pointer=center(bow);bow.InputBegan:Fire(pointerEvent('left'));pointer=center(ten);Input.InputChanged:Fire(pointerEvent('move'));expect(ghost.Visible);Input.WindowFocusReleased:Fire();Input.InputEnded:Fire(pointerEvent('left'));expect(ten.Text=='d' and not ghost.Visible)
advance();expect(key('Zero')=='sink' and useRequests==1 and owner.Character:GetAttribute('EquippedWeaponSlug')==slugs.dagger)
advance();focused={};expect(key('One')=='pass' and useRequests==1);focused=nil
advance();expect(key('One')=='sink' and useRequests==2 and owner.Character:GetAttribute('EquippedWeaponSlug')==slugs.bow)
-- A second key press inside the throttle is not lost. No audio service is
-- consulted, even though a previous sound could still be playing.
now=now+.02;expect(key('Zero')=='sink' and useRequests==2)
runTimers(.11);expect(useRequests==3 and owner.Character:GetAttribute('EquippedWeaponSlug')==slugs.dagger)
-- A press while the previous RemoteFunction is pending keeps latest intent.
advance();holdSpawn=true;expect(key('One')=='sink' and delayedSpawn)
now=now+.02;expect(key('Zero')=='sink');expect(key('One')=='sink');expect(key('Zero')=='sink')
releaseRequest();expect(useRequests==4 and owner.Character:GetAttribute('EquippedWeaponSlug')==slugs.bow)
runTimers(.11);expect(useRequests==5 and owner.Character:GetAttribute('EquippedWeaponSlug')==slugs.dagger)
-- Server throttle from a separate request: bounded retry after explicit rejection.
advance();expect(selector.OnServerInvoke(owner,slugs.sword).ok)
expect(key('One')=='sink' and useRequests==6 and owner.Character:GetAttribute('EquippedWeaponSlug')==slugs.sword)
runTimers(.11);expect(useRequests==7 and owner.Character:GetAttribute('EquippedWeaponSlug')==slugs.bow)
-- A queued request must not execute while dead / attacking / after focus loss.
now=now+.02;expect(key('Zero')=='sink');owner.Character:SetAttribute('AttackEndsAt',999)
runTimers(.11);expect(useRequests==7);owner.Character:SetAttribute('AttackEndsAt',nil)
advance();expect(key('One')=='sink' and useRequests==8)
now=now+.02;expect(key('Zero')=='sink');Input.WindowFocusReleased:Fire();runTimers(.11);expect(useRequests==8)
ten.InputBegan:Fire({UserInputType='right'});expect(ten.Text=='')
toggle.InputBegan:Fire({UserInputType='left'});expect(not grid.Visible and gui:GetAttribute('Game1InventoryInputBlocked')==nil and wallet.DisplayOrder==20 and ui.Enabled)
-- Clicking an occupied hotbar slot is also a use; no dragging while closed.
advance();pointer=center(one);one.InputBegan:Fire(pointerEvent('left'));Input.InputEnded:Fire(pointerEvent('left'));expect(useRequests==9)
owner.Character:SetAttribute('LifeState','Dead');expect(not ui.Enabled and toggle.Interactable and toggle.Active and key('One')=='pass')
local old=owner.Character;owner.CharacterRemoving:Fire(old);owner.Character=character(slugs.sword);owner.CharacterAdded:Fire(owner.Character);expect(ui.Enabled and one.Text=='b' and not grid.Visible)
toggle.InputBegan:Fire({UserInputType='left'});owner:SetAttribute('Game1GameplayTestActive',true);expect(not ui.Enabled and not grid.Visible and gui:GetAttribute('Game1InventoryInputBlocked')==nil);owner:SetAttribute('Game1GameplayTestActive',nil)
expect(ui.Enabled);gui:SetAttribute('Game1SettingsInputBlocked',true);expect(not ui.Enabled and wallet:GetAttribute('DevInventoryState')=='settings');gui:SetAttribute('Game1SettingsInputBlocked',nil);expect(ui.Enabled)
GuiService.MenuIsOpen=true;menuChanged:Fire();expect(not ui.Enabled and wallet:GetAttribute('DevInventoryState')=='roblox_menu')
GuiService.MenuIsOpen=false;menuChanged:Fire();expect(ui.Enabled and toggle.Active and wallet:GetAttribute('DevInventoryState')=='ready')
expect(not wallet:FindFirstChild('DevInventoryToggle'),'no proxy hit target')
wallet:Destroy();expect(action==nil and gui:GetAttribute('Game1InventoryInputBlocked')==nil and not gui:FindFirstChild('Game1DevInventory'))
print('actual desktop UI/controller drag, input and lifecycle PASS')

-- End-to-end WalletHud construction, with native API doubles. No direct
-- controller call: the production wallet must supply the original coin Frame.
local walletPath=assert(arg[2], 'adapted WalletHud source required')
-- Execute the actual shared sprite renderer against the real generated atlas
-- data, not a fake successful Icons.Mount. Native fetch readiness is doubled.
local Art=dofile('src/client/HudIconArt.luau')
Enum.AspectType={FitWithinMaxSize='fit'};Enum.ScaleType={Fit='fit'}
services.ContentProvider={PreloadAsync=function()end,GetAssetFetchStatus=function()return 'Success'end}
task.delay=function()end -- readiness is driven by the explicit IsLoaded event below
script={Parent=node{HudIconArt=Art,HudPressFeedback={Bind=function()end}}}
local RealIcons=dofile(assert(arg[5]))
local function mountedIcon(coin)
    local canvas=assert(coin:FindFirstChild('HudIcon'))
    local sprite=assert(canvas:FindFirstChild('AtlasSprite'))
    local rect=Art.Atlas.Sprites[Art.DefaultSprites.Coins]
    expect(sprite.Image==Art.Atlas.Image and sprite.ImageRectOffset.X==rect[1] and sprite.ImageRectOffset.Y==rect[2])
    expect(sprite.ImageRectSize.X==rect[3] and sprite.ImageRectSize.Y==rect[4])
    expect(coin:IsA('Frame') and coin.BackgroundTransparency==1 and canvas:IsA('Frame'))
    local label=canvas:FindFirstChild('AtlasUnavailable')
    if label then expect(label.Text=='Coins' and label.Visible==false) end
    return canvas,sprite
end
local function mountWallet(touch,keyboard,options)
    options=options or {}
    Input.TouchEnabled=touch;Input.KeyboardEnabled=keyboard
    owner.Character:SetAttribute('Gold',0)
    if options.missingGold then owner.Character:SetAttribute('Gold',nil) end
    owner.PlayerGui=gui
    function owner:WaitForChild(k) return self[k] end
    local parent=node{character=node{mobile=node{MobileLayout={Resolve=function()return {margin=14,stick=80,gap=4}end}}},
        HudButtonTheme={Apply=function()end},HudIcons=options.artError and {Mount=function()error('art failure')end} or RealIcons,
        inventory=node{DevInventoryController=Controller}}
    if options.missingInventory then parent.inventory=nil end
    script={Parent=node{Parent=parent}}
    services.TextService={GetTextSize=function()return vector(16,16)end}
    Enum.ScreenInsets.CoreUISafeInsets='CoreUISafeInsets';Enum.TextXAlignment={Left='Left'};Enum.TextTruncate={AtEnd='AtEnd'}
    UDim={new=function(a,b)return {a,b}end}
    local module=dofile(walletPath)
    module.Start()
    local mounted=assert(gui:FindFirstChild('Game1Wallet'))
    module.Start() -- duplicate Start does not replace the wallet or inventory
    expect(gui:FindFirstChild('Game1Wallet')==mounted)
    return mounted
end
local before=getRequests
local mobileWallet=mountWallet(true,false)
local mobilePlate=assert(mobileWallet:FindFirstChild('Gold'));local mobileCoin=assert(mobilePlate:FindFirstChild('Coin'))
expect(mobileCoin:IsA('Frame') and mobileCoin.Active)
mountedIcon(mobileCoin)
expect(mobilePlate:GetAttribute('WorldInputPassthrough')==nil and getRequests==before and not gui:FindFirstChild('Game1DevInventory'))
-- The actual world input guard must reject a touch over the read-only coin,
-- not reject unrelated free movement touches.
Enum.UserInputType.Touch='touch';Enum.UserInputType.MouseButton3='middle';Enum.UserInputType.MouseWheel='wheel'
function owner:FindFirstChildOfClass(k) if k=='PlayerGui' then return gui end end
local hits={mobileCoin,mobilePlate}
function gui:GetGuiObjectsAtPosition()return hits end
local guard=dofile(assert(arg[3]))
expect(guard.BlocksWorldInput({UserInputType='touch',Position=vector(20,600)},false))
hits={};expect(not guard.BlocksWorldInput({UserInputType='touch',Position=vector(200,600)},false))
mobileWallet:Destroy()
local pcWallet=mountWallet(false,true)
local pcPlate=assert(pcWallet:FindFirstChild('Gold'));local pcCoin=assert(pcPlate:FindFirstChild('Coin'))
local pcInventory=assert(gui:FindFirstChild('Game1DevInventory'));local pcGrid=assert(pcInventory:FindFirstChild('Inventory'))
expect(pcWallet.Enabled and pcCoin:IsA('Frame') and pcCoin.Active and pcCoin.Interactable)
mountedIcon(pcCoin)
expect(pcPlate:GetAttribute('WorldInputPassthrough')==nil and getRequests==before+1 and not pcGrid.Visible)
pcCoin.InputBegan:Fire({UserInputType='right'});expect(not pcGrid.Visible)
pcCoin.InputBegan:Fire({UserInputType='touch'});expect(not pcGrid.Visible)
pcCoin.InputBegan:Fire({UserInputType='left'});expect(pcGrid.Visible and gui:GetAttribute('Game1InventoryInputBlocked'))
pcCoin.InputBegan:Fire({UserInputType='left'});expect(not pcGrid.Visible and gui:GetAttribute('Game1InventoryInputBlocked')==nil)
pcWallet:Destroy()
-- A denied/broken snapshot must not silently look like an available button.
local originalInvoke=get.InvokeServer
get.InvokeServer=function()return {enabled=false,items={}}end
local badWallet=mountWallet(false,true)
expect(badWallet:GetAttribute('DevInventoryState')=='snapshot_unavailable' and not gui:FindFirstChild('Game1DevInventory'))
expect(badWallet.Enabled and badWallet:FindFirstChild('Gold'):FindFirstChild('Coin').Active and badWallet:GetAttribute('WalletState')=='ready')
badWallet:Destroy();get.InvokeServer=originalInvoke
print('actual WalletHud desktop click, mobile input guard and failed snapshot PASS')
-- Wallet remains visible even if optional Inventory code is missing or gold
-- replication is late. Actual server value arrives later, never a fake zero.
local brokenWallet=mountWallet(false,true,{missingGold=true,missingInventory=true})
local brokenPlate=assert(brokenWallet:FindFirstChild('Gold'))
local brokenCoin=assert(brokenPlate:FindFirstChild('Coin'))
local amount=assert(brokenPlate:FindFirstChild('AmountBackground'):FindFirstChild('Amount'))
expect(brokenWallet.Enabled and brokenCoin.Active and brokenCoin.Interactable)
mountedIcon(brokenCoin)
expect(brokenWallet:GetAttribute('WalletState')=='waiting_gold' and brokenWallet:GetAttribute('DevInventoryState')=='startup_error' and amount.Text=='—')
expect(not gui:FindFirstChild('Game1DevInventory'))
owner.Character:SetAttribute('Gold',123);expect(brokenWallet.Enabled and brokenWallet:GetAttribute('WalletState')=='ready' and amount.Text=='123')
owner.Character:SetAttribute('LifeState','Dead');expect(not brokenWallet.Enabled)
owner.Character:SetAttribute('LifeState','Alive');expect(brokenWallet.Enabled and amount.Text=='123')
brokenWallet:Destroy()
-- Cold atlas: original renderer behavior, no immediate fake coin glyph.
atlasLoaded=false
local coldWallet=mountWallet(false,true)
local coldCoin=assert(coldWallet:FindFirstChild('Gold'):FindFirstChild('Coin'))
local canvas,sprite=mountedIcon(coldCoin)
local temporary=assert(canvas:FindFirstChild('AtlasUnavailable'))
expect(not temporary.Visible and temporary.Text=='Coins' and coldWallet.Enabled)
sprite.IsLoaded=true
expect(sprite.ImageTransparency==0 and not canvas:FindFirstChild('AtlasUnavailable'))
coldWallet:Destroy();atlasLoaded=true
print('wallet isolation: missing inventory, late Gold, original cold atlas, idempotent Start PASS')
