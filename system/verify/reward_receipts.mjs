import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const root = new URL('../../', import.meta.url);
const read = path => readFileSync(new URL(path, root), 'utf8');
const sources = {
  Rewards: 'src/server/inventory/RewardReceipts.luau',
  Inventory: 'src/server/inventory/ItemInventoryService.luau',
  Stack: 'src/server/inventory/ItemStackInventory.luau',
  OwnershipKind: 'src/shared/items/OwnershipKind.luau',
  Progress: 'src/server/character/CharacterProgressionView.luau',
  View: 'src/client/inventory/RewardReceiptView.luau',
  Feedback: 'src/client/inventory/ItemInventoryFeedback.luau',
};
const view = read(sources.View);
const layer = Number(view.match(/DISPLAY_ORDER = (\d+)/)[1]);
for (const name of readdirSync(new URL('src/client/', root), {recursive:true})) {
  if (!name.endsWith('.luau') || name.replaceAll('\\','/') === 'inventory/RewardReceiptView.luau') continue;
  const source = read('src/client/' + name.replaceAll('\\','/'));
  const specs = [/\bDisplayOrder\s*=\s*(\d+)/g, /FullScreenLayer\.Create\([^\n]*?,\s*(\d+)\)/g,
    /\bDisplayOrder\s*=\s*open and (\d+)/g];
  for (const spec of specs) for (const [,order] of source.matchAll(spec)) assert(layer > Number(order), name);
}
const modules = Object.entries(sources).map(([id,path]) => `mods.${id} = function()\n${read(path)}\nend`).join('\n');
const code = `
local function signal()
    local calls = {}
    local function connect(_,fn)
        calls[fn]=true
        return {Disconnect=function() calls[fn]=nil end}
    end
    return {Connect=connect,Once=connect,Fire=function(_,...) for fn in table.clone(calls) do fn(...) end end}
end
local all, timers, remotes, packets = {}, {}, {}, {}
local Players = {}
local playerGui = {}
local function model()
    local attr={}
    return {GetAttribute=function(_,n) return attr[n] end, SetAttribute=function(_,n,v) attr[n]=v end}
end
local character = model()
local player = {Character=character, Parent=Players, CharacterRemoving=signal(),
    WaitForChild=function() return playerGui end, IsA=function(_,kind) return kind=="Player" end}
Players.LocalPlayer=player
Players.PlayerRemoving=signal()
local publicTypeof=typeof
local function typeof(v) return if v==player then "Instance" else publicTypeof(v) end
function Players:GetPlayerFromCharacter(c) if c==player.Character then return player end end
local function child(_,name)
    return setmetatable({Name=name},{__index={WaitForChild=child}})
end
local folder = {ChildAdded=signal(), WaitForChild=function(_,name) return remotes[name] end,
    FindFirstChild=function(_,name) return remotes[name] end}
local RS={WaitForChild=function(_,name) return if name=="Game1Remotes" then folder else child(nil,name) end}
RS.FindFirstChild=RS.WaitForChild
local TextService={GetTextSize=function(_,text,px) return {X=math.ceil(utf8.len(text)*px*.6)} end}
local game={GetService=function(_,name) return ({Players=Players, ReplicatedStorage=RS, TextService=TextService})[name] end}
local script=child(nil,"script")
script.Parent=child(nil,"parent")
script.Parent.Parent=child(nil,"client")
local task={delay=function(seconds,fn) assert(seconds > .5 and seconds < 1.5);table.insert(timers,fn) end}
local UDim,UDim2,Vector2,Color3={new=function(a,b)return {a,b}end},{fromScale=function(x,y)return {x=x,y=y}end,
    fromOffset=function(x,y)return {x=x,y=y}end},{new=function(x,y)return {x=x,y=y}end},{fromRGB=function(...)return {...}end}
local Enum={Font={GothamBold="bold"},ScreenInsets={DeviceSafeInsets="safe"}}
local Instance={}
function Instance.new(class)
    local object={ClassName=class,Destroying=signal(),Changed=signal(),OnClientEvent=signal(),AbsoluteSize={X=1366,Y=768},
        IsA=function(_,check) return check==class end, SetAttribute=function(self,k,v) self[k]=v end,
        GetPropertyChangedSignal=function(self) return self.Changed end}
    function object:FireClient(owner,payload)
        assert(owner==player)
        if self.Name=="RewardReceipt" then table.insert(packets,payload) end
        self.OnClientEvent:Fire(payload)
    end
    setmetatable(object,{__newindex=function(self,key,value)
        rawset(self,key,value)
        if key=="Parent" and value==folder then remotes[self.Name]=self;folder.ChildAdded:Fire(self) end
    end})
    table.insert(all,object)
    return object
end
local function named(name) for _,object in all do if object.Name==name then return object end end end
local locale = "ru-ru"
local mounted = {}
local language={Current=function() return locale end,Changed=signal()}
local modules = {
    HudIcons={Has=function(key) return key=="wood" or key=="Coins" or key=="axe" end,
        Mount=function(_,icon) table.insert(mounted,icon) end},
    LanguageState=language,
    ItemCatalog={Get=function(id)
        return ({[1]={slug="wood",name="Wood",iconKey="wood",kind="material",maxStack=8},
            [2]={slug="planks",name="Planks",iconKey="planks",kind="material",maxStack=8},
            [39]={slug="newbie_axe",name="Axe",iconKey="axe",kind="tool",maxStack=1}})[id]
    end},
    Balance={LevelForXP=function()return 1 end,Threshold=function()return 0 end, Level=function()return {xpNext=60} end},
    DevInventoryConfig={InventorySlots=3,StarterTypes={1}}, StudioEconomyMode={Enabled=false},
    ConsumableUse={Resolve=function() return nil end}, WoodCarryService={Start=function()end,SetCount=function()end},
    HouseKeys={Snapshot=function() return {} end},
    CombatFeedbackService={}, CharacterHealing={}, CharacterStatsService={SetProgressionLevel=function(c,l)c:SetAttribute("Level",l)end},
}
local losses, full = 0, 0
modules.FloatingResourceFeedback={Show=function(rows) losses+=#rows end,Notice=function() full+=1 end}
local function require(ref) return assert(modules[ref.Name],ref.Name) end
local mods={}
${modules}
local rewards=mods.Rewards()
modules.RewardReceipts=rewards
modules.RewardReceiptView=mods.View()
rewards.Start(folder);rewards.Start(folder)
modules.OwnershipKind=mods.OwnershipKind()
modules.ItemStackInventory=mods.Stack()
local inventory=mods.Inventory();inventory.Start()
local previous=remotes.ItemInventoryChanged
local controller=mods.Feedback();controller.Start();controller.Start()
local screen,box,caption,count=named("Game1RewardReceipt"),named("Receipt"),named("Received"),named("Quantity")
assert(screen.DisplayOrder==${layer} and screen.ScreenInsets=="safe" and screen.WorldInputPassthrough)
assert(box.AnchorPoint.x==.5 and box.AnchorPoint.y==.5 and box.Position.x==.5 and box.Position.y==.5)
assert(not screen.Enabled and not box.Active and not box.Selectable and not caption.AutoLocalize)
local progression=mods.Progress()
progression.Publish(character,10,25,false)
assert(not screen.Enabled and #packets==0)
-- Inventory snapshots, negative deltas, and failure do not make a receipt.
previous.OnClientEvent:Fire({materials={{itemId=1,quantity=500}}})
previous.OnClientEvent:Fire({full=true})
previous.OnClientEvent:Fire({deltas={{itemId=1,amount=-1},{itemId=1,amount=1}}})
assert(not screen.Enabled and losses==1 and full==1)
local deltas=rewards.Deltas({[1]=2,[39]=1},{[1]=5,[39]=1})
assert(#deltas==1 and deltas[1].amount==3)
assert(inventory.GrantBatch(1,{[player]=3}))
assert(inventory.Snapshot(player)[1].quantity==3)
assert(screen.Enabled and caption.Text=="Получено" and count.Text=="x3" and mounted[1]=="wood")
rewards.Items(player,{{itemId=1,amount=4}})
assert(count.Text=="x7" and #timers==1 and #mounted==1)
screen.AbsoluteSize.X=300; screen.Changed:Fire()
assert(box.Size.x<=276)
assert(not inventory.GrantBatch(1,{[player]=99}))
assert(full==1 and #packets==2)
locale="en-us";language.Changed:Fire()
assert(caption.Text=="Received" and count.Text=="x7")
progression.Publish(character,15,28,true)
progression.Publish(character,20,30,true)
progression.Publish(character,20,29,false)
rewards.Items(player,{{itemId=39,amount=1},{itemId=1,amount=-2}})
assert(#packets==5 and #timers==1)
table.remove(timers,1)();assert(count.Text=="x5" and mounted[2]=="Coins")
table.remove(timers,1)();assert(count.Text=="x1" and mounted[3]=="axe")
table.remove(timers,1)();assert(not screen.Enabled and #timers==0)
assert(inventory.Convert(player,{[1]=1},{[2]=2}))
assert(screen.Enabled and count.Text=="x2" and mounted[4]=="InventoryToggle")
table.remove(timers,1)();assert(not screen.Enabled and #timers==0)
assert(inventory.Take(player,{[2]=1}) and not screen.Enabled)
rewards.Items(player,{{itemId=39,amount=1}})
player.CharacterRemoving:Fire();assert(not screen.Enabled)
player.Character=model()
table.remove(timers,1)()
rewards.Items(player,{{itemId=1,amount=1}},character)
remotes.RewardReceipt.OnClientEvent:Fire({character=character, gold=200})
assert(not screen.Enabled and #timers==0)
return true
`;
const vm = await LuauState.createAsync();
try {
  assert.deepEqual(await vm.loadstring(code,'rewards-integration',true)(), [true]);
  console.log('PASS: actual server/client receipts; earned coins, item net gains, locale, narrow layout, all known modal orders, bounded sequential queue, no snapshots/spends/errors and respawn cleanup');
} finally { vm.destroy() }
