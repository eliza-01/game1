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
  ProgressionToastView: 'src/client/combat/ProgressionToastView.luau',
  Feedback: 'src/client/inventory/ItemInventoryFeedback.luau',
  UpgradeSound: 'src/client/audio/WeaponUpgradeSound.luau',
  RarityPalette: 'src/shared/balance/RarityPalette.luau', ItemRarity: 'src/shared/items/ItemRarity.luau',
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
local bagChild
local playerGui = {ChildAdded=signal(),ChildRemoved=signal()}
function playerGui:FindFirstChild(name) if name=="Game1DevInventory" then return bagChild end end
local function model()
    local attr={}
    return {Parent={},GetAttribute=function(_,n) return attr[n] end, SetAttribute=function(_,n,v) attr[n]=v end}
end
local character = model();character:SetAttribute("LifeState","Alive")
local player = {Character=character, Parent=Players, CharacterRemoving=signal(), GetAttribute=function() return nil end,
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
local task={delay=function(seconds,fn) assert(math.abs(seconds-2.95)<.00001);table.insert(timers,fn) end}
local UDim,UDim2,Vector2,Color3={new=function(a,b)return {a,b}end},{fromScale=function(x,y)return {x=x,y=y}end,
    fromOffset=function(x,y)return {x=x,y=y}end},{new=function(x,y)return {x=x,y=y}end},{fromRGB=function(...)return {...}end}
local Enum={Font={GothamBold="bold"},ScreenInsets={DeviceSafeInsets="safe"},TextTruncate={AtEnd="end"}}
local Instance={}
function Instance.new(class)
    local propertySignals={}
    local object={ClassName=class,Destroying=signal(),Changed=signal(),OnClientEvent=signal(),Event=signal(),
        ChildAdded=signal(),ChildRemoved=signal(),AbsoluteSize={X=1366,Y=768},AbsolutePosition={X=8,Y=20},
        IsA=function(_,check) return check==class or check=="GuiObject" and (class=="TextButton" or class=="Frame") end,
        SetAttribute=function(self,k,v) self[k]=v end,
        GetPropertyChangedSignal=function(self,key)
            if not propertySignals[key] then propertySignals[key]=signal() end
            return propertySignals[key]
        end}
    function object:Fire(...)self.Event:Fire(...)end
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
local toggle, desktopQuest
local function spawnInventoryToggle()
    local bag=Instance.new("ScreenGui");bag.Name="Game1DevInventory";bag.Enabled=true
    function bag:FindFirstChild(name) if name=="InventoryToggle" then return toggle elseif name=="QuestToggle" then return desktopQuest end end
    bagChild=bag;playerGui.ChildAdded:Fire(bag)
    toggle=Instance.new("TextButton");toggle.Name="InventoryToggle";toggle.Visible=true
    toggle.AbsolutePosition={X=1290,Y=699};toggle.AbsoluteSize={X=44,Y=44}
    bag.ChildAdded:Fire(toggle)
    desktopQuest=Instance.new("TextButton");desktopQuest.Name="QuestToggle";desktopQuest.Visible=false
    desktopQuest.AbsolutePosition={X=1290,Y=648};desktopQuest.AbsoluteSize={X=44,Y=44}
    bag.ChildAdded:Fire(desktopQuest)
    return bag
end
local language={Current=function() return locale end,Changed=signal(),
 Has=function(key) return key=="items.planks" end,Translate=function()return if locale=="ru-ru" then "Boards RU" else "Boards" end}
local played, warmCount = {}, 0
local successCue={event="upgrade_success",variants={{assetId="901"}}}
local failCue={event="upgrade_fail",variants={{assetId="902"}}}
local modules = {
    SoundEnvironmentData={progression={upgrade_success="progression|upgrade_success",upgrade_fail="progression|upgrade_fail"},
        cues={["progression|upgrade_success"]=successCue,["progression|upgrade_fail"]=failCue}},
    SoundEngine={
        Priority={Interface=3},
        WarmCues=function(cues,priority)
            assert(#cues==2 and cues[1]==successCue and cues[2]==failCue and priority==3)
            warmCount+=1
        end,
        PlayLocal=function(cue,channel,priority)
            assert(channel=="Interface" and priority==3)
            table.insert(played,cue.event)
        end,
    },
    HudIcons={Has=function(key) return key=="wood" or key=="Coins" or key=="axe" end,
        Mount=function(_,icon) table.insert(mounted,icon) end},
    LanguageState=language,
    FishSpecies={Get=function(slug) if slug=="fish_salmon" then return {rarity="uncommon"} end end},
    ItemCatalog={Get=function(id)
        return ({[1]={slug="wood",name="Wood",iconKey="wood",kind="material",maxStack=8},
            [2]={slug="planks",name="Planks",iconKey="planks",kind="material",maxStack=8},
            [39]={slug="newbie_axe",name="Axe",iconKey="axe",kind="tool",maxStack=1,balanceId="weapon_035"},
            [80]={slug="fish_salmon",name="Salmon",iconKey="",kind="material",maxStack=100}})[id]
    end},
    Balance={Weapon=function(id) if id=="weapon_035" then return {rarity="uncommon"} end end,LevelForXP=function()return 1 end,Threshold=function()return 0 end, Level=function()return {xpNext=60} end},
    DevInventoryConfig={InventorySlots=3,StarterTypes={1}}, StudioEconomyMode={Enabled=false},
    ConsumableUse={Resolve=function() return nil end}, WoodCarryService={Start=function()end,SetCount=function()end},
    ServerEventOrder={Next=function()return 1 end}, HouseKeys={Snapshot=function() return {} end},
    CombatFeedbackService={}, CharacterHealing={}, CharacterStatsService={SetProgressionLevel=function(c,l)c:SetAttribute("Level",l)end},
}
local losses, full = 0, 0
modules.FloatingResourceFeedback={Show=function(rows) losses+=#rows end,Notice=function() full+=1 end}
local function require(ref) return assert(modules[ref.Name],ref.Name) end
local mods={}
${modules}
modules.RarityPalette=mods.RarityPalette()
-- Our fixture node hierarchy stands in for the shared root used in the real module.
modules.ItemRarity=mods.ItemRarity()
local rewards=mods.Rewards()
modules.RewardReceipts=rewards
modules.ProgressionToastView=mods.ProgressionToastView()
modules.RewardReceiptView=mods.View()
rewards.Start(folder);rewards.Start(folder)
modules.OwnershipKind=mods.OwnershipKind()
modules.ItemStackInventory=mods.Stack()
local inventory=mods.Inventory();inventory.Start()
local previous=remotes.ItemInventoryChanged
modules.WeaponUpgradeSound=mods.UpgradeSound()
local controller=mods.Feedback();controller.Start();controller.Start()
assert(warmCount==1 and #played==0)
local screen,box,nameLabel,count=named("Game1RewardReceipt"),named("Receipt"),named("ItemName"),named("Quantity")
local small,tiny=named("InventoryReceipt"),named("AcquiredQuantity")
local function runTimer() local run=table.remove(timers,1);assert(run);run() end
local function changed(object,key)object:GetPropertyChangedSignal(key):Fire()end
assert(screen.DisplayOrder==${layer} and screen.DisplayOrder>1000 and screen.ScreenInsets=="safe" and screen.WorldInputPassthrough)
assert(box.AnchorPoint.x==.5 and box.AnchorPoint.y==0 and not box.Visible)
assert(not screen.Enabled and not box.Active and not box.Selectable and not nameLabel.AutoLocalize)
assert(small.BackgroundTransparency==1 and not small.Active and not tiny.Interactable and tiny.TextSize==14)
local progression=mods.Progress()
progression.Publish(character,10,25,false)
assert(not screen.Enabled and #packets==0)
-- Ordinary inventory snapshots do not duplicate receipt expenses.
previous.OnClientEvent:Fire({materials={{itemId=1,quantity=500}}})
previous.OnClientEvent:Fire({full=true})
previous.OnClientEvent:Fire({deltas={{itemId=1,amount=-1},{itemId=1,amount=1}}})
assert(not screen.Enabled and losses==0 and full==1)
local deltas=rewards.Deltas({[1]=2,[39]=1},{[1]=5,[39]=1})
assert(#deltas==1 and deltas[1].amount==3)
assert(inventory.GrantBatch(1,{[player]=3}))
assert(inventory.Snapshot(player)[1].quantity==3)
assert(screen.Enabled and small.Visible and not box.Visible and tiny.Text=="x3" and mounted[1]=="wood")
assert(packets[1].source==nil)
local fallbackX=small.Position.x
local bag=spawnInventoryToggle() -- A late HUD anchor replaces the safe fallback while the toast is visible.
assert(small.Position.x~=fallbackX and small.Position.y==699-20-20-5)
local function nearToggle()
  local ideal=toggle.AbsolutePosition.X-screen.AbsolutePosition.X+(toggle.AbsoluteSize.X-small.Size.x)/2
  assert(math.abs(small.Position.x-ideal)<1 and small.Position.y==toggle.AbsolutePosition.Y-screen.AbsolutePosition.Y-25)
end
nearToggle()
desktopQuest.Visible=true;changed(desktopQuest,"Visible")
assert(small.Position.x+small.Size.x==toggle.AbsolutePosition.X-screen.AbsolutePosition.X-6)
assert(small.Position.y==toggle.AbsolutePosition.Y-screen.AbsolutePosition.Y+12)
desktopQuest.Visible=false;changed(desktopQuest,"Visible");nearToggle()
rewards.Items(player,{{itemId=1,amount=4}})
assert(tiny.Text=="x7" and #timers==1 and #mounted==1)
-- Real viewport and two absolute origins differ when mobile uses core insets.
screen.AbsoluteSize={X=320,Y=500};screen.AbsolutePosition={X=14,Y=24}
toggle.AbsolutePosition={X=36,Y=430};toggle.AbsoluteSize={X=34,Y=34}
changed(screen,"AbsoluteSize");changed(toggle,"AbsolutePosition")
nearToggle()
toggle.AbsolutePosition={X=16,Y=42};changed(toggle,"AbsolutePosition")
assert(small.Position.x>=8 and small.Position.y==42-24+34+5)
bag.Enabled=false;changed(bag,"Enabled");assert(small.Position.y==500-20-67)
bag.Enabled=true;changed(bag,"Enabled")
assert(not inventory.GrantBatch(1,{[player]=16}))
assert(full==2 and #packets==2)
-- Same material in both routes is not merged across provenance.
assert(inventory.Grant(player,{[1]=1},false,"quest"))
assert(box.Visible and small.Visible and count.Text=="+1" and nameLabel.Text=="Wood" and tiny.Text=="x7" and packets[3].source=="quest")
assert(box.Position.x==160 and box.Position.y==10 and small.Position.y~=box.Position.y) -- XP hidden/unavailable: safe fallback only for the big toast.
locale="en-us";language.Changed:Fire()
assert(box.Size.x<=296 and box.BackgroundColor3[1]==0 and box.BackgroundTransparency==0 and not nameLabel.TextScaled and not nameLabel.TextWrapped)
assert(count.Position.x<named("RewardIcon").Position.x and named("RewardIcon").Position.x<nameLabel.Position.x)
progression.Publish(character,15,28,true)
progression.Publish(character,20,30,true)
progression.Publish(character,20,29,false)
rewards.Items(player,{{itemId=39,amount=1},{itemId=1,amount=-2}})
rewards.Gold(character,2,"quest")
assert(#packets==7 and packets[4].source==nil and packets[5].source==nil and packets[7].source=="quest")
runTimer();assert(tiny.Text=="x5")
runTimer();assert(count.Text=="-2" and nameLabel.Text=="Wood" and box.Visible and count.TextColor3[1]==255)
runTimer();assert(tiny.Text=="x1" and small.Visible)
runTimer();assert(count.Text=="+2" and nameLabel.Text=="Gold" and box.Visible)
runTimer();assert(box.Visible and not small.Visible)
runTimer();assert(not screen.Enabled and #timers==0)
assert(inventory.Convert(player,{[1]=1},{[2]=2}))
assert(screen.Enabled and small.Visible and box.Visible and tiny.Text=="x2" and named("AcquiredName").Text=="Boards" and not named("AcquiredIcon").Visible)
assert(count.Text=="-1" and nameLabel.Text=="Wood" and packets[#packets].spent[1].amount==-1)
runTimer();runTimer();assert(not screen.Enabled and #timers==0)
assert(inventory.Take(player,{[2]=1}) and screen.Enabled and count.Text=="-1" and nameLabel.Text=="Boards")
runTimer();assert(not screen.Enabled)
local beforePurchase=#packets
assert(not inventory.Convert(player,{[1]=7},{[2]=1},"purchase"))
assert(#packets==beforePurchase and not screen.Enabled)
assert(inventory.Convert(player,{[1]=1},{[2]=1},"purchase"))
assert(#packets==beforePurchase+1 and packets[#packets].source=="purchase")
assert(screen.Enabled and box.Visible and not small.Visible and count.Text=="+1" and nameLabel.Text=="Boards")
runTimer();assert(box.Visible and count.Text=="-1" and nameLabel.Text=="Wood")
runTimer();assert(not screen.Enabled and #timers==0)
-- The sign is part of the merge key: same item gain and spend never cancel.
rewards.Items(player,{{itemId=1,amount=2}},nil,"quest")
rewards.Items(player,{{itemId=1,amount=-1}})
assert(count.Text=="+2")
runTimer();assert(count.Text=="-1")
runTimer();assert(not screen.Enabled)
-- Per-shot costs still mutate inventory but emit no HUD notification.
local beforeAmmo,stockBefore=#packets,inventory.Count(player,2)
assert(inventory.Take(player,{[2]=1},"ammunition"))
assert(inventory.Count(player,2)==stockBefore-1)
assert(#packets==beforeAmmo and not screen.Enabled and #timers==0)
-- The presentation also ignores old snapshots with ammo metadata.
previous.OnClientEvent:Fire({receiptSource="ammunition",character=character,deltas={{itemId=2,amount=-2}}})
previous.OnClientEvent:Fire({receiptSource="ammunition",character=model(),deltas={{itemId=2,amount=-5}}})
assert(#packets==beforeAmmo and not screen.Enabled and #timers==0)
rewards.Items(player,{{itemId=2,amount=1}},nil,"fishing")
assert(box.Visible and not small.Visible and count.Text=="+1" and nameLabel.Text=="Boards" and nameLabel.TextColor3[1]==200 and not named("RewardIcon").Visible and packets[#packets].source=="fishing")
runTimer();assert(not screen.Enabled and #timers==0)
local beforeMiss=#packets
locale="ru-ru"
rewards.FishingMiss(player,character)
assert(#packets==beforeMiss+1 and packets[#packets].outcome=="escaped" and packets[#packets].items==nil)
assert(box.Visible and not small.Visible and not count.Visible and not named("RewardIcon").Visible and nameLabel.Text=="Рыба уплыла")
locale="en-us";language.Changed:Fire()
assert(nameLabel.Text=="The fish got away" and not count.Visible)
rewards.FishingMiss(player,character)
runTimer();assert(box.Visible and not count.Visible and nameLabel.Text=="The fish got away")
runTimer();assert(not screen.Enabled and #timers==0)
rewards.Items(player,{{itemId=80,amount=5}},nil,"fishing")
assert(box.Visible and count.Visible and count.Text=="+5" and nameLabel.Text=="Salmon" and nameLabel.TextColor3[1]==101 and nameLabel.TextColor3[2]==182)
runTimer();assert(not screen.Enabled and #timers==0)
-- Upgrade result rides the same owner-only paid scroll receipt; each
-- confirmed attempt plays once and duplicate / stale / invalid payloads are silent.
local receiptCount=#packets
rewards.Items(player,{{itemId=1,amount=-1}},character,"upgrade",{success=true,serial=10})
assert(#packets==receiptCount+1 and packets[#packets].source=="upgrade" and packets[#packets].outcome=="success")
assert(#played==1 and played[1]=="upgrade_success" and count.Text=="-1")
local first=packets[#packets]
remotes.RewardReceipt.OnClientEvent:Fire(first)
assert(#played==1 and count.Text=="-1")
runTimer();assert(not screen.Enabled and #timers==0)
rewards.Items(player,{{itemId=1,amount=-1}},character,"upgrade",{success=false,serial=11})
assert(#packets==receiptCount+2 and packets[#packets].outcome=="fail" and #played==2 and played[2]=="upgrade_fail")
remotes.RewardReceipt.OnClientEvent:Fire(first)
remotes.RewardReceipt.OnClientEvent:Fire({character=model(),source="upgrade",outcome="success",serial=999})
remotes.RewardReceipt.OnClientEvent:Fire({character=character,source="upgrade",outcome="cancel",serial=999})
remotes.RewardReceipt.OnClientEvent:Fire({character=character,source="upgrade",outcome="fail"})
assert(#played==2 and count.Text=="-1")
runTimer();assert(not screen.Enabled and #timers==0)
rewards.Items(player,{{itemId=39,amount=1}})
rewards.Items(player,{{itemId=1,amount=1}},nil,"quest")
player.CharacterRemoving:Fire(character);assert(not screen.Enabled)
player.Character=model()
runTimer();runTimer()
rewards.FishingMiss(player,character)
rewards.Items(player,{{itemId=1,amount=1}},character)
remotes.RewardReceipt.OnClientEvent:Fire({character=character, gold=200, source="quest"})
remotes.RewardReceipt.OnClientEvent:Fire({character=character, source="upgrade",outcome="success",serial=1000})
assert(not screen.Enabled and #timers==0 and #played==2)
return true
`;
const vm = await LuauState.createAsync();
try {
  try {assert.deepEqual(await vm.loadstring(code,'rewards-integration',true)(), [true]);} catch(e) {const i=Number(String(e).match(/:([0-9]+):/)?.[1]); if(i) console.error(code.split(String.fromCharCode(10)).slice(i-3,i+2).join(String.fromCharCode(10))); throw e;}
  console.log('PASS: confirmed quest/purchase announcements, compact farm/earned gold gains, late bag/desktop/touch anchors, independent queues, passthrough, capacity and respawn guards');
} finally { vm.destroy() }
