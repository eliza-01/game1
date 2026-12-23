// Drives the actual dialogue controller, quest card and atlas with simulated Roblox GUI/Remotes.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {resolve} from 'node:path';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const checkout=new URL('../../',import.meta.url);
function read(p) {
 try {return readFileSync(new URL(p,checkout),'utf8')}
 catch(e) {if(e.code!=='ENOENT'||!process.env.GAME1_QUEST_BASE_ROOT) throw e;return readFileSync(resolve(process.env.GAME1_QUEST_BASE_ROOT,p),'utf8')}
}
const files={
 QuestDialogueFooter:'client/npc',QuestJournalController:'client/npc',QuestJournalWindow:'client/npc',QuestJournalCopy:'client/npc',WindowHeaderDrag:'client',NpcDialogController:'client/npc',AuthoredQuestCard:'client/npc',NpcText:'client/npc',ShopUi:'client/npc',NpcModal:'client/npc',
 NpcDisplayNameFormatter:'client/combat',HudIcons:'client',HudIconArt:'client',ItemCatalog:'shared/items',OwnershipKind:'shared/items',ItemStackInventory:'server/inventory',
 NpcQuestFlow:'server/npc',NpcInteractionPresentation:'shared/npc',
};
const modules=Object.fromEntries(Object.entries(files).map(([m,p])=>[m,read('src/'+p+'/'+m+'.luau')]));
const lua=x=>typeof x==='string'?JSON.stringify(x):Array.isArray(x)?'{'+x.map(lua).join(',')+'}':
    x&&typeof x==='object'?'{'+Object.entries(x).map(([k,v])=>'['+lua(k)+']='+lua(v)).join(',')+'}':(x==null?'nil':String(x));
const rows=JSON.parse(modules.ItemCatalog.match(/\[=\[(.*?)\]=\]/s)[1]);
const groups=JSON.parse(read('assets/manifests/game-localization.json')).groups;
const locale=Object.fromEntries([groups.items,groups.actors].flatMap(o=>Object.entries(o).map(([k,v])=>[k,v.translations])));
const sample={id:'instant_fixture',version:1,completionMode:'instant',giverNpcId:'guard',turnInNpcId:'guard',
  objectives:[],dialogs:{offer:'\u041f\u0440\u0438\u0432\u0435\u0442 \u0441\u0430\u043b\u0430\u0433\u0430. \u0411\u043e\u0433 \u0442\u0435\u0431\u0435 \u0432 \u043f\u043e\u043c\u043e\u0449\u044c. \u041d\u0443 \u0438 \u0432\u043e\u0442 \u043f\u0430\u0440\u0430 \u043c\u043e\u043d\u0435\u0442, \u0442\u0430\u043a \u0438 \u0431\u044b\u0442\u044c. \u041a\u0443\u043f\u0438 \u0438\u043d\u0441\u0442\u0440\u0443\u043c\u0435\u043d\u0442\u044b!'},
  rewards:{items:[2,3,4,61].map(itemId=>({itemId,count:2}))}};
const fixtureFile=process.env.GAME1_QUEST_INSTANT_MANIFEST;
const snapshot=fixtureFile ? JSON.parse(JSON.parse(readFileSync(fixtureFile,'utf8')).properties.Value) : null;
const suitable=snapshot ? Object.values(snapshot.questDefinitions).filter(q=>q.completionMode==='instant'
    && q.rewards.items.some(item=>item.itemId===2) && q.rewards.items.length===4) : [sample];
const fixtureId=process.env.GAME1_QUEST_INSTANT_ID;
const fresh=suitable.filter(q=>!('title' in q));
const fixture=fixtureId ? suitable.find(q=>q.id===fixtureId)
    : fresh.find(q=>snapshot?.questPresentation?.[q.id]?.title)||fresh[0];
const captions=snapshot?.questPresentation||(!fixtureFile?{[sample.id]:{title:'Tools for the road'}}:{});
assert.ok(fixture,'expected a matching instant reward fixture');
assert.deepEqual(fixture.rewards.items.map(x=>[x.itemId,x.count]),[[2,2],[3,2],[4,2],[61,2]]);
const exchangeFile=process.env.GAME1_QUEST_EXCHANGE_MANIFEST;
const exchangeCatalog=exchangeFile?JSON.parse(JSON.parse(readFileSync(exchangeFile,'utf8')).properties.Value):null;
const exchangeCases=exchangeCatalog?Object.fromEntries(['fixture_terminal_jimm','fixture_start_finish','fixture_instant_trade']
    .map(id=>[id,exchangeCatalog.questDefinitions[id]])):{};
const journalWireFile=process.env.GAME1_QUEST_JOURNAL_WIRE
const journalWire=journalWireFile?JSON.parse(readFileSync(journalWireFile,'utf8').replace(/^\uFEFF/,'')):null;
const routeFile=process.env.GAME1_QUEST_WINDOW_UX_WIRE;
const routeWire=routeFile?JSON.parse(readFileSync(routeFile,'utf8').replace(/^\uFEFF/,'')):null;
const payoutFile=process.env.GAME1_QUEST_PAYOUT_WIRE;
const payoutWire=payoutFile?JSON.parse(readFileSync(payoutFile,'utf8').replace(/^\uFEFF/,'')):null;
const eyeFile=process.env.GAME1_QUEST_EYE_WIRE;
const eyeWire=eyeFile?JSON.parse(readFileSync(eyeFile,'utf8').replace(/^\uFEFF/,'')):null;
const bootstrap=[
 'local eyeWire='+lua(eyeWire),
 'local payoutWire='+lua(payoutWire),
 'local routeWire='+lua(routeWire),
 'local journalWire='+lua(journalWire),
 'local itemRows='+lua(rows), 'local locale='+lua(locale), 'local contentDefinition='+lua(fixture), 'local fixtureCaptions='+lua({...captions,...exchangeCatalog?.questPresentation}),
 'local exchangeCases='+lua(exchangeCases),
 String.raw`
local function signal()
    local callbacks={}
    local function connect(_,f) callbacks[f]=true;return {Disconnect=function()callbacks[f]=nil end}end
    return {Connect=connect,Once=function(self,f)local c;c=connect(self,function(...)c.Disconnect();f(...)end);return c end,
        Fire=function(_,...) for fn in pairs(table.clone(callbacks)) do fn(...) end end}
end
local function vec(x,y) return {X=x,Y=y} end
local function vector(x,z)return {X=x,Y=0,Z=z,isTestVector=true}end
local nativeTypeof=typeof
local function typeof(value)
    return if type(value)=="table" and value.isTestVector then "Vector3" else nativeTypeof(value)
end
local Vector2={new=vec}
local UDim={new=function(a,b)return {Scale=a,Offset=b}end}
local UDim2={new=function(sx,ox,sy,oy)return {X=UDim.new(sx,ox),Y=UDim.new(sy,oy)}end}
UDim2.fromScale=function(x,y)return UDim2.new(x,0,y,0)end
UDim2.fromOffset=function(x,y)return UDim2.new(0,x,0,y)end
local Color3={fromRGB=function(r,g,b)return string.format("%02x%02x%02x",r,g,b)end}
Color3.new=function(r,g,b)return Color3.fromRGB(255*r,255*g,255*b)end
local function enum() return setmetatable({},{__index=function(_,k)return k end}) end
local Enum=setmetatable({},{__index=enum})
local inputService={InputChanged=signal(),InputEnded=signal(),WindowFocusReleased=signal()}
local size=vec(1366,800)
local portable=false
local layoutChanged=signal()
local safe,origin={Min=vec(0,0),Max=size},vec(0,0)
local guiService={GetPropertyChangedSignal=function()return signal()end,GetInsetArea=function()return safe end}
local function obj(kind)
    local p={Name=kind,Activated=signal(),InputBegan=signal(),InputEnded=signal(),MouseEnter=signal(),MouseLeave=signal(),SelectionGained=signal(),SelectionLost=signal(),Destroying=signal(),ZIndex=1,Enabled=true,Visible=true,Interactable=true,Text="",
        AbsoluteSize=if kind=="ScreenGui" then size else vec(300,360),
        IsLoaded=true,AbsoluteContentSize=vec(0,0),AbsolutePosition=vec(0,0)}
    local children,signals,attrs={}, {},{}
    local o={}
    function o:IsA(k)return kind==k end
    function o:GetChildren()return table.clone(children)end
    function o:FindFirstChild(n)
        for _,child in ipairs(children)do if child.Name==n then return child end end
    end
    function o:FindFirstChildOfClass(k)
        for _,child in ipairs(children)do if child:IsA(k) then return child end end
    end
    function o:WaitForChild(n)return assert(self:FindFirstChild(n),n)end
    function o:ClearAllChildren()for _,child in ipairs(self:GetChildren())do child:Destroy()end end
    function o:GetPropertyChangedSignal(n) if not signals[n] then signals[n]=signal() end;return signals[n] end
    function o:GetAttribute(k)return attrs[k]end
    function o:SetAttribute(k,v)attrs[k]=v end
    function o:_drop(ch)local at=table.find(children,ch);if at then table.remove(children,at)end end
    function o:_add(ch)table.insert(children,ch)end
    function o:Destroy()
        p.Destroying:Fire()
        for _,ch in table.clone(children) do ch:Destroy() end
        o.Parent=nil
    end
    return setmetatable(o,{__index=p,__newindex=function(_,k,value)
        if k=="Parent" then
            if p.Parent then p.Parent:_drop(o) end
            p.Parent=value;if value then value:_add(o) end
        else
            local prior=p[k];p[k]=value
            if signals[k] and prior~=value then signals[k]:Fire() end
        end
    end})
end
local Instance={new=obj}
local player=obj("Player")
local pg=obj("PlayerGui");pg.Parent=player
local hits={}
function pg:GetGuiObjectsAtPosition()return hits end
player.Character=obj("Model");player.CharacterRemoving=signal()
local opened=obj("RemoteEvent");opened.Name="NpcDialogOpened";opened.OnClientEvent=signal()
local selected=obj("RemoteEvent");selected.Name="NpcInteractionSelect"
local function node(n)return {Name=n,WaitForChild=function(_,key)return node(key)end}end
local journalRemote={IsA=function(_,kind)return kind=="RemoteFunction"end}
function opened:IsA(kind)return kind=="RemoteEvent"end
local remotes={FindFirstChild=function(_,name)
    if name=="NpcQuestJournal" then return journalRemote end
    return if name==opened.Name then opened else selected
end}
remotes.WaitForChild=remotes.FindFirstChild
local rs={WaitForChild=function(_,n)if n=="Game1Remotes" then return remotes end;return node(n)end}
rs.FindFirstChild=rs.WaitForChild
local game={GetService=function(_,n)
    return ({Players={LocalPlayer=player},ReplicatedStorage=rs,UserInputService=inputService,GuiService=guiService,TextService={GetTextSize=function(_,text,px,font,bounds)
        local width=math.max(1,bounds.X)
        local lengths=math.max(1,utf8.len(text) or #text)
        return vec(width,math.ceil(lengths*px*.57/width)*(px+4))
    end},HttpService={JSONDecode=function()return itemRows end},ContentProvider={}})[n]
end}
local script={Parent=node("Npc")};script.Parent.Parent=node("Client")
local scheduled={}
local task={delay=function()end,spawn=function(fn)table.insert(scheduled,fn)end}
local function flushJobs()
    while #scheduled>0 do table.remove(scheduled,1)() end
end
local modules={}
local current="ru-ru"
local starts,stops={},0
local cache={UiInputMode={IsTouchLayout=function()return portable end,WatchLayout=function(cb)return layoutChanged:Connect(cb) end},LanguageState={Changed=signal(),Current=function()return current end,Has=function(key)return locale[key]~=nil end,
    Translate=function(key)return locale[key][current] end},NpcPromptController={Start=function() end},
    QuestDirectionGuide={Start=function(p,points,npc,legacy)table.insert(starts,{p=p,points=points,npc=npc,legacy=legacy})end,
        Stop=function()stops+=1 end},Balance={Monster=function()return nil end},HudPressFeedback={Bind=function()end}}
local function require(ref)local name=ref.Name;if not cache[name] then cache[name]=assert(modules[name],name)()end;return cache[name]end
local function mod(name)return require({Name=name})end
`,
].join('\n');
const test=String.raw`
local kind=mod("OwnershipKind")
local legacy=table.clone(contentDefinition)
legacy.id="legacy"
legacy.giverNpcId,legacy.turnInNpcId="legacy_npc","legacy_npc"
legacy.title="stale shortened title"
legacy.description="do not show this stale generated text"
legacy.dialogs={offer=string.rep(contentDefinition.dialogs.offer.." ",8)}
local plain={version=1,id="plain",title="Different quest name",description="Author's other details",giverNpcId="plain_npc",
    objectives={{id="fight",type="kill",targetId="monster_0001",count=2}},rewards={items={{itemId=2,count=1}}},
    dialogs={offer="Separate NPC greeting."}}
local unsupported=table.clone(contentDefinition);unsupported.id="blank";unsupported.giverNpcId="blank_npc"
unsupported.dialogs={offer="   "};unsupported.title="old name can't rescue an empty replica"
local noIconItems={[62]={id=62,slug="no_art",kind="material",maxStack=30,iconKey="",name="Resource missing art",permissions={}}}
local fallback=table.clone(contentDefinition);fallback.id="fallback"
fallback.giverNpcId,fallback.turnInNpcId="fallback_npc","fallback_npc"
fallback.rewards={items={{itemId=62,count=1}}}
-- Only the absent-art record is synthetic, appended before ItemCatalog constructs its indexes.
table.insert(itemRows,noIconItems[62])
local Items=mod("ItemCatalog")
local inventory=mod("ItemStackInventory").Create(Items,4,function()return "test"end,kind)
local function get(id)return Items.Get(id)end
local grants=0
-- A metadata entry that repeats the authored sentence should fall back just
-- like a definition with no independent title at all.
local long=table.clone(contentDefinition);long.id="long_caption"
long.giverNpcId,long.turnInNpcId="long_npc","long_npc"
local longCaption=string.rep("Equipment for your next expedition. ",10).."Ready to start?"
fixtureCaptions.legacy={title=legacy.dialogs.offer}
fixtureCaptions.long_caption={title=longCaption}
fixtureCaptions.fallback={title="  "..fallback.dialogs.offer.."  "}
local allDefinitions={[contentDefinition.id]=contentDefinition,legacy=legacy,plain=plain,blank=unsupported,fallback=fallback,long_caption=long}
for id,def in pairs(exchangeCases) do allDefinitions[id]=def end
local flow=mod("NpcQuestFlow").Create(allDefinitions,
    get,function(id)return kind.IsStack(get(id))end,function(owner,give)
        local ok,_,reason=inventory.Apply({[owner]={take={},give=give}})
        if ok then grants+=1 end
        return ok,reason
    end,function()return 100 end,fixtureCaptions,function(owner,take,give)
        local ok,_,reason=inventory.QuestExchange(owner,take,give)
        return ok,reason
    end)
assert(not flow.HasNpc("blank_npc"))
local correlation=0
local token, liveNpc, liveId
local function input(npc,id,currentToken)
    local view=assert(flow.View(player,npc,id))
    return {character=player.Character,npcDefinitionId=npc,interactionId="interaction"..correlation,
        actorKey="actors.guard_02",authoredQuest=view,
        options=if view.action then {{id=currentToken,type="authored_quest_act",questIntent=view.action,questHasExchange=view.exchange~=nil}} else {}}
end
local function show(def)
    correlation+=1;token="token"..correlation;liveNpc,liveId=def.giverNpcId,def.id
    local payload=input(liveNpc,liveId,token);opened.OnClientEvent:Fire(payload)
    return payload
end
local sent=0
function selected:FireServer(value)
    sent+=1
    assert(value==token)
    local success,failure=flow.Perform(player,liveNpc,liveId,"claim_instant",correlation+1)
    if success then
        opened.OnClientEvent:Fire({kind="authored_quest_reply",id=value,close=true})
    else
        correlation+=1;token="token"..correlation
        local payload=input(liveNpc,liveId,token);payload.questFailure=failure
        opened.OnClientEvent:Fire({kind="authored_quest_reply",id=value,view=payload,reason=failure})
    end
end
mod("NpcDialogController").Start()
local function surfaces()
    local gui=pg:WaitForChild("Game1NpcDialog")
    local card=gui:WaitForChild("DialogueCard")
    return card,card:WaitForChild("DialogueContent")
end
local function optionsAt(card,content)
    local f=card:FindFirstChild("QuestFooter")
    return (f or content):WaitForChild("Options")
end
local function countText(parent,text)
    local total=0
    for _,ch in ipairs(parent:GetChildren()) do
        if ch.Visible and ch:IsA("TextLabel") and ch.Text==text then total+=1 end
        total+=countText(ch,text)
    end
    return total
end
local function verifyReply(def, expected, completed)
    local card,content=surfaces()
    local expectedNpc=locale["actors.guard_02"][current]:gsub("%s+02$","")
    assert(card:WaitForChild("NpcName").Text==expectedNpc)
    assert(card:WaitForChild("DialogueIcon"):WaitForChild("HudIcon"):WaitForChild("AtlasSprite").Image~="")
    local reply=content:WaitForChild("QuestInstantReply")
    if completed then
        assert(not reply.Visible and countText(content,def.dialogs.offer)==0)
    else
        assert(reply.Text==def.dialogs.offer and reply.Visible and countText(content,def.dialogs.offer)==1)
    end
    local heading=card:WaitForChild("QuestTitle")
    local neutral=if current=="ru-ru" then "Диалог с выдачей" else "Reward dialogue"
    local prefix=if current=="ru-ru" then "Задание: " else "Quest: "
    assert(heading.Text==prefix..(expected or neutral))
    assert(heading.Parent==card and heading.Position.Y.Offset>=card:WaitForChild("NpcName").Position.Y.Offset+32)
    assert(content.Position.Y.Offset>heading.Position.Y.Offset+heading.Size.Y.Offset)
    assert(not content:FindFirstChild("QuestTitle") and countText(content,heading.Text)==0)
    assert(heading.TextWrapped and heading.TextTruncate==Enum.TextTruncate.None and not heading.RichText)
    assert(not content:FindFirstChild("Dialogue") and not content:WaitForChild("QuestDescription").Visible)
    assert(not content:WaitForChild("QuestNextObjective").Visible)
    assert(reply.TextWrapped and reply.TextTruncate==Enum.TextTruncate.None and reply.AutomaticSize==Enum.AutomaticSize.Y)
    assert(not reply.RichText)
    assert(content.AutomaticCanvasSize==Enum.AutomaticSize.Y and content.ScrollingDirection==Enum.ScrollingDirection.Y)
    assert(content.Size.X.Scale==1 and reply.Size.X.Scale==1)
    return card,content
end
local art=mod("HudIconArt")
local payload=show(contentDefinition)
opened.OnClientEvent:Fire(payload) -- duplicate server prompt notification doesn't mount a second GUI
assert(#pg:GetChildren()==1)
local currentNpcGui=pg:FindFirstChild("Game1NpcDialog")
opened.OnClientEvent:Fire({kind="authored_quest_journal",revision=1})
assert(pg:FindFirstChild("Game1NpcDialog")==currentNpcGui)
local expected=fixtureCaptions[contentDefinition.id] and fixtureCaptions[contentDefinition.id].title
local card,content=verifyReply(contentDefinition,expected)
local handle=assert(card:FindFirstChild("QuestDragHeader"))
assert(handle.Size.X.Offset==-50 and handle.Size.Y.Offset==content.Position.Y.Offset-1)
local function point(kind,x,y)return {UserInputType=kind,Position=vec(x,y),UserInputState="Change"}end
local press=point("Touch",220,170)
hits={handle};handle.InputBegan:Fire(press)
inputService.InputChanged:Fire(point("Touch",900,450)) -- Another finger / joystick is not the held input.
assert(card.Position.X.Offset==0 and card.Position.Y.Offset==0)
press.Position=vec(224,175);inputService.InputChanged:Fire(press) -- Ordinary tap jitter.
assert(card.Position.X.Offset==0 and card.Position.Y.Offset==0)
press.Position=vec(290,200);inputService.InputChanged:Fire(press)
assert(card.Position.X.Offset==70 and card.Position.Y.Offset==30)
inputService.InputEnded:Fire(press)
press.Position=vec(990,690);inputService.InputChanged:Fire(press)
assert(card.Position.X.Offset==70 and card.Position.Y.Offset==30)
local moved=card
local function verifyRewards()
    for i,grant in ipairs(contentDefinition.rewards.items) do
        local item=Items.Get(grant.itemId)
        local row=content:WaitForChild("QuestExchangeGive_"..i)
        local icon=row:WaitForChild("ItemIcon"):WaitForChild("HudIcon"):WaitForChild("AtlasSprite")
        local name=row:WaitForChild("RewardName")
        local key=item.iconKey
        local bind=art.Bindings[key]
        local rect=if bind then bind.Rect else art.Atlas.Sprites[art.DefaultSprites[key]]
        assert(icon.Image==(if bind then bind.Image else art.Atlas.Image))
        assert(icon.ImageRectOffset.X==rect[1] and icon.ImageRectOffset.Y==rect[2])
        assert(icon.ImageRectSize.X==rect[3] and icon.ImageRectSize.Y==rect[4])
        assert(name.Text==locale["items."..item.slug][current].." "..utf8.char(215)..grant.count)
        assert(name.TextColor3==mod("ShopUi").Accent and name.Font==Enum.Font.GothamBold)
        assert(name.TextWrapped and name.AutomaticSize==Enum.AutomaticSize.Y and name.TextTruncate==Enum.TextTruncate.None)
        assert(row.Size.X.Scale==1 and row.AutomaticSize==Enum.AutomaticSize.Y and name.Position.X.Offset==37)
        assert(name.Position.X.Offset>row:WaitForChild("ItemIcon").Size.X.Offset)
    end
end
verifyRewards()
current="en-us";cache.LanguageState.Changed:Fire();verifyReply(contentDefinition,expected);verifyRewards()
assert(content:WaitForChild("QuestExchangeGive").Text=="You'll receive now" and not content:FindFirstChild("QuestRewards"))
local function claim()
    local card,content=surfaces()
    local options=optionsAt(card,content)
    local button=options:WaitForChild("Option_1")
    assert(button.Text=="Take" and options.Size.Y.Offset==44)
    button.Activated:Fire()
end
assert(grants==0 and inventory.Count(player,61)==0)
assert(inventory.Apply({[player]={take={},give={[1]=1}}}))
claim();assert(grants==0 and pg:FindFirstChild("Game1NpcDialog"))
card,content=surfaces()
assert(card~=moved and card.Position.X.Offset==70 and card.Position.Y.Offset==30)
assert(card:WaitForChild("QuestFooter"):WaitForChild("QuestStatus").Text=="Free some bag space and try again.")
assert(inventory.Count(player,2)==0 and inventory.Count(player,61)==0)
assert(inventory.Apply({[player]={take={[1]=1},give={}}}))
claim();assert(pg:FindFirstChild("Game1NpcDialog")==nil and sent==2 and grants==1)
assert(inventory.Count(player,2)==2 and inventory.Count(player,3)==2 and inventory.Count(player,4)==2 and inventory.Count(player,61)==2)
assert(not flow.Perform(player,contentDefinition.giverNpcId,contentDefinition.id,"claim_instant",10) and grants==1)
show(contentDefinition)
card,content=verifyReply(contentDefinition,expected,true)
assert(content:WaitForChild("QuestPhase").Text=="Quest completed")
assert(not content:FindFirstChild("QuestRewards") and not content:FindFirstChild("QuestExchangeGive_1"))
assert(optionsAt(card,content):FindFirstChild("Option_1")==nil)
show(legacy)
local legacyHost,legacyOnly=verifyReply(legacy)
assert(legacyHost:WaitForChild("QuestTitle").Text=="Quest: Reward dialogue" and countText(legacyOnly,"stale shortened title")==0)
show(long)
local legacyCard,legacyContent=verifyReply(long,longCaption)
assert(legacyCard.Size.X.Offset==-28 and legacyCard.Size.Y.Scale==.90)
assert(legacyContent.Size.X.Offset==-36)
-- The controller grows the cap from content regardless of viewport; the actual
-- card size stays at 90% height and the remainder is reachable by scrolling.
local stack=legacyContent:FindFirstChildOfClass("UIListLayout")
stack.AbsoluteContentSize=vec(500,640)
local constraint=legacyCard:FindFirstChildOfClass("UISizeConstraint")
assert(constraint.MaxSize.Y==640+legacyContent.Position.Y.Offset+20+legacyCard:WaitForChild("QuestFooter").Size.Y.Offset and constraint.MaxSize.X==540)
local function span(udim,dimension)return udim.Scale*dimension+udim.Offset end
for _,size in ipairs({vec(320,480),vec(480,320),vec(1366,800)}) do
    local maxWidth=math.min(span(legacyCard.Size.X,size.X),constraint.MaxSize.X)
    local height=math.min(span(legacyCard.Size.Y,size.Y),constraint.MaxSize.Y)
    local bodyWidth=span(legacyContent.Size.X,maxWidth)
    local bodyHeight=span(legacyContent.Size.Y,height)
    local reply=legacyContent:WaitForChild("QuestInstantReply")
    assert(span(reply.Size.X,bodyWidth)>0 and bodyHeight>40)
    assert(height<size.Y); if size.Y < 500 then assert(bodyHeight<stack.AbsoluteContentSize.Y) end
end
opened.OnClientEvent:Fire({character=player.Character,npcDefinitionId="menu",interactionId="menu-1",actorKey="actors.guard_02",
    options={{id="one",type="authored_quest_view",questCompletionMode="instant",label=longCaption},
        {id="two",type="authored_quest_view",questCompletionMode="instant"}}})
card,content=surfaces()
assert(card:FindFirstChild("QuestDragHeader"))
local choices=content:WaitForChild("Options")
local named,neutral=choices:WaitForChild("Option_1"),choices:WaitForChild("Option_2")
assert(named.Text==longCaption and neutral.Text=="Reward dialogue")
assert(named.TextWrapped and named.TextTruncate==Enum.TextTruncate.None and named.AutomaticSize==Enum.AutomaticSize.Y)
assert(not content:FindFirstChild("QuestInstantReply"))
current="ru-ru";cache.LanguageState.Changed:Fire()
assert(named.Text==longCaption and neutral.Text=="Диалог с выдачей")
current="en-us";cache.LanguageState.Changed:Fire()
show(fallback)
_,content=verifyReply(fallback)
local missing=content:WaitForChild("QuestExchangeGive_1")
assert(missing:WaitForChild("UnillustratedItem").BackgroundColor3=="000000")
assert(missing:WaitForChild("RewardName").Text=="Resource missing art "..utf8.char(215).."1")
show(plain)
card,content=surfaces()
assert(card:WaitForChild("QuestTitle").Text=="Quest: "..plain.title)
assert(not content:FindFirstChild("QuestTitle"))
assert(content:WaitForChild("Dialogue").Text==plain.dialogs.offer)
assert(content:WaitForChild("QuestDescription").Text==plain.description)
assert(content:WaitForChild("QuestNextObjective").Text:find("×2",1,true))
assert(content:WaitForChild("QuestReward_1"):WaitForChild("RewardName"))
local normalTarget=flow.View(player,plain.giverNpcId,plain.id)
normalTarget.status="ready"
normalTarget.turnInNpc={actorKey="actors.guard_02"}
normalTarget.objectives={{type="talk",npc={actorKey="actors.guard_02"},current=0,count=1}}
opened.OnClientEvent:Fire({character=player.Character,actorKey="actors.guard_02",authoredQuest=normalTarget,
    interactionId="localized-goals",npcDefinitionId=plain.giverNpcId})
_,content=surfaces()
assert(content:WaitForChild("QuestNextObjective").Text=="Do: Turn in to: Guard")
assert(not content:FindFirstChild("QuestObjective_1"))
opened.OnClientEvent:Fire({character=player.Character,actorKey="actors.guard_02",textKey="actors.guard_02",
    options={{id="shop",type="open_shop",label="Existing shop"}}})
card,content=surfaces()
assert(not card:FindFirstChild("QuestDragHeader") and card.Position.X.Offset==0 and card.Position.Y.Offset==0)
assert(content:WaitForChild("Dialogue").Text=="Guard 02" and not content:FindFirstChild("QuestInstantReply"))
assert(content:WaitForChild("Options"):WaitForChild("Option_1").Text=="Existing shop")
-- The same quest client can drag at all edges without losing its safe recovery grip.
local function mobileViewport(active,w,h,ww,hh,ox,oy)
    local screen=pg:WaitForChild("Game1NpcDialog")
    origin=vec(ox,oy)
    portable=true;layoutChanged:Fire()
    screen.AbsolutePosition=origin
    safe={Min=vec(0,0),Max=vec(w-34,h-58)}
    screen.AbsoluteSize=vec(w,h)
    active.AbsoluteSize=vec(ww,hh)
    local handle=active:WaitForChild("QuestDragHeader");handle.AbsoluteSize=vec(ww-50,handle.Size.Y.Offset)
    local close=active:WaitForChild("Close")
    close.AbsolutePosition=vec(ww-48,5);close.AbsoluteSize=vec(42,42)
    assert(not screen.ClipToDeviceSafeArea)
    return screen
end
local function questGesture(grip,dx,dy,mouse)
    hits={grip}
    local p=point(if mouse then "MouseButton1" else "Touch",100,170)
    grip.InputBegan:Fire(p)
    p.Position=vec(100+dx,170+dy)
    inputService.InputChanged:Fire(if mouse then point("MouseMovement",p.Position.X,p.Position.Y) else p)
    inputService.InputEnded:Fire(p)
end
show(contentDefinition)
local mobileCard=surfaces()
local screen=mobileViewport(mobileCard,390,725,362,288,-17,-48)
local function questRect()
    local x=origin.X+screen.AbsoluteSize.X*mobileCard.Position.X.Scale+mobileCard.Position.X.Offset-mobileCard.AbsoluteSize.X/2
    local y=origin.Y+screen.AbsoluteSize.Y*mobileCard.Position.Y.Scale+mobileCard.Position.Y.Offset-mobileCard.AbsoluteSize.Y/2
    return x,y,x+mobileCard.AbsoluteSize.X,y+mobileCard.AbsoluteSize.Y
end
local questHeader=mobileCard:WaitForChild("QuestDragHeader")
local function questGrip()
    local edge=screen:FindFirstChild("WindowEdgeGrip")
    if not edge or not edge.Visible then return questHeader end
    local x,y=origin.X+edge.Position.X.Offset,origin.Y+edge.Position.Y.Offset
    assert(x>=safe.Min.X and y>=safe.Min.Y and x+edge.Size.X.Offset<=safe.Max.X and y+edge.Size.Y.Offset<=safe.Max.Y)
    return edge
end
for _,orient in ipairs({{390,725,362,288,-17,-48},{780,340,540,290,-36,-52}})do
    screen=mobileViewport(mobileCard,table.unpack(orient))
    for _,d in ipairs({{-1,0},{1,0},{0,-1},{0,1},{-1,-1},{1,-1},{-1,1},{1,1}}) do
        questGesture(questGrip(),d[1]*2200,d[2]*2200,orient[1]>500)
        local l,t,r,b=questRect()
        if d[1]<0 then assert(l<origin.X and r==50) elseif d[1]>0 then assert(r>origin.X+orient[1] and l==safe.Max.X-50) end
        if d[2]<0 then assert(t<origin.Y and b==30 and questGrip()~=questHeader)
        elseif d[2]>0 then assert(b>origin.Y+orient[2] and t==safe.Max.Y-30) end
        questGesture(questGrip(),-d[1]*80,-d[2]*80,orient[1]>500)
        local nl,nt=questRect()
        if d[1]~=0 then assert(nl==l-d[1]*80) end
        if d[2]~=0 then assert(nt==t-d[2]*80) end
    end
end
questGesture(questGrip(),-2000,-2000,true)
local orphan=questGrip()
assert(orphan~=questHeader)
screen=mobileViewport(mobileCard,390,725,362,288,-17,-48)
local l,t,r,b=questRect()
assert(l<origin.X and t<origin.Y and r>=50 and b>=30)
questGesture(questGrip(),160,200,false)
local _,returned=questRect();assert(returned>origin.Y)
mobileCard:WaitForChild("Close").Activated:Fire()
assert(not pg:FindFirstChild("Game1NpcDialog") and not orphan.Parent)
portable=false
local old,new=vector(20,0),vector(0,20)
local legacySent
function selected:FireServer(value)legacySent=value end
local function arriveLegacy(token)
    opened.OnClientEvent:Fire({character=player.Character,npcDefinitionId="giver",targetNpcId="legacy_target",questId="older",
        interactionId=token,options={{id=token,type="quest_continue"}}})
    local card,content=surfaces()
    optionsAt(card,content):WaitForChild("Option_1").Activated:Fire()
    assert(legacySent==token)
end
local function guide(revision, tracking, target)
    opened.OnClientEvent:Fire({kind="authored_quest_guide",revision=revision,tracking=tracking,target=target})
end
arriveLegacy("late")
guide(10,true,new)
assert(#starts==1 and starts[1].p==new and starts[1].npc and not starts[1].legacy)
opened.OnClientEvent:Fire({kind="quest_result",id="late",status="navigation",target=old})
guide(9,true,old) -- stale authoritative revision
assert(#starts==1)
opened.OnClientEvent:Fire({kind="quest_route_reached",character=player.Character,targetNpcId="legacy_target"})
assert(stops==0)
player.CharacterRemoving:Fire();player.Character=obj("Model")
assert(stops==0) -- PreRender hides/reuses the one authored arrow through respawn
guide(11,true,nil) -- a locationless objective suppresses old guidance
assert(stops==1)
arriveLegacy("still_late")
guide(12,false,nil) -- finishing a tracked quest cannot resurrect a pending legacy route
opened.OnClientEvent:Fire({kind="quest_result",id="still_late",status="navigation",target=old})
assert(#starts==1 and stops==2)
arriveLegacy("fresh")
opened.OnClientEvent:Fire({kind="quest_result",id="fresh",status="navigation",target=old})
assert(#starts==2 and starts[2].p==old and starts[2].legacy)
opened.OnClientEvent:Fire({kind="quest_route_reached",character=player.Character,targetNpcId="legacy_target"})
assert(stops==3)
if next(exchangeCases) then
    local function prepare(def)
        flow.Remove(player);inventory.Remove(player)
        return show(def)
    end
    local function verifiedClick(buttonText)
        local card,visible=surfaces()
        local option=optionsAt(card,visible):WaitForChild("Option_1")
        assert(option.Text==buttonText)
        option.Activated:Fire()
    end
    function selected:FireServer(value)
        assert(value==token)
        local view=flow.View(player,liveNpc,liveId)
        local ok=flow.Perform(player,liveNpc,liveId,view.action,correlation+1,view.actionStageId)
        assert(ok)
        if view.action=="claim_instant" or view.action=="finish_talk" then
            opened.OnClientEvent:Fire({kind="authored_quest_reply",id=value,close=true})
        else
            correlation+=1;token="token"..correlation
            opened.OnClientEvent:Fire({kind="authored_quest_reply",id=value,view=input(liveNpc,liveId,token)})
        end
    end
    local terminal=exchangeCases.fixture_terminal_jimm
    prepare(terminal)
    _,content=surfaces()
    assert(content:WaitForChild("QuestExchangeGive").Text=="You'll receive now")
    verifiedClick("Accept quest")
    card,content=surfaces()
    assert(content:WaitForChild("QuestAccepted").Text=="Quest accepted")
    optionsAt(card,content):WaitForChild("QuestOkay").Activated:Fire()
    assert(not pg:FindFirstChild("Game1NpcDialog"))
    show(terminal)
    _,content=surfaces()
    assert(content:WaitForChild("Dialogue").Text==terminal.objectives[1].dialogText)
    assert(countText(content,terminal.objectives[1].dialogText)==1)
    assert(not content:FindFirstChild("QuestObjectives") and not content:FindFirstChild("QuestRewards"))
    assert(content:WaitForChild("QuestExchangeTake").Text=="You'll hand over")
    assert(content:WaitForChild("QuestExchangeGive").Text=="You'll receive now")
    for i,row in ipairs(terminal.objectives[1].itemActions.give) do
        local received=content:WaitForChild("QuestExchangeGive_"..i)
        assert(received:WaitForChild("ItemIcon"):WaitForChild("HudIcon"):FindFirstChild("AtlasSprite"))
        local label=received:WaitForChild("RewardName")
        assert(label.Text:find(" "..utf8.char(215)..row.count,1,true) and label.TextWrapped)
    end
    assert(not content:FindFirstChild("QuestExchangeGive_3"))
    verifiedClick("Exchange and finish")
    assert(not pg:FindFirstChild("Game1NpcDialog"))
    assert(flow.View(player,terminal.turnInNpcId,terminal.id).status=="completed")

    local standard=exchangeCases.fixture_start_finish
    prepare(standard)
    assert(inventory.Apply({[player]={take={},give={[3]=1,[4]=1}}}))
    _,content=surfaces()
    assert(content:WaitForChild("QuestExchangeTake").Text=="You'll hand over" and content:WaitForChild("QuestExchangeGive").Text=="You'll receive now")
    verifiedClick("Accept quest")
    card,content=surfaces()
    assert(content:WaitForChild("QuestNextObjective").Text=="Do: Ready to turn in")
    optionsAt(card,content):WaitForChild("QuestOkay").Activated:Fire()
    show(standard)
    _,content=surfaces()
    assert(not content:FindFirstChild("QuestRewards") and not content:FindFirstChild("QuestObjectives"))
    assert(content:WaitForChild("QuestExchangeTake").Text=="You'll hand over" and content:WaitForChild("QuestExchangeGive").Text=="You'll receive now")
    verifiedClick("Finish quest")
    assert(flow.View(player,standard.turnInNpcId,standard.id).status=="completed")
    assert(inventory.Count(player,39)==1 and inventory.Count(player,41)==1)

    local instantTrade=exchangeCases.fixture_instant_trade
    prepare(instantTrade)
    assert(inventory.Apply({[player]={take={},give={[3]=2}}}))
    _,content=surfaces()
    assert(content:WaitForChild("QuestInstantReply").Text==instantTrade.dialogs.offer)
    assert(countText(content,instantTrade.dialogs.offer)==1)
    assert(content:WaitForChild("QuestExchangeTake").Text=="You'll hand over" and content:WaitForChild("QuestExchangeGive").Text=="You'll receive now")
    verifiedClick("Confirm")
    assert(not pg:FindFirstChild("Game1NpcDialog") and inventory.Count(player,3)==0 and inventory.Count(player,39)==1)
end
if routeWire then
    local W=routeWire
    current="en-us"
    local function presentWire(packet) opened.OnClientEvent:Fire(packet) end
    local function clickOption(key)
        local win,scroll=surfaces()
        optionsAt(win,scroll):WaitForChild(key).Activated:Fire()
    end
    local actionCalls=0
    local mode="choose"
    function selected:FireServer(value)
        actionCalls+=1
        if mode=="choose" then
            assert(value==W.ronMenu.options[2].id)
            presentWire({kind="authored_quest_reply",id=value,view=W.offered})
        elseif mode=="book" then
            assert(value==W.offered.options[2].id)
            local menu=table.clone(W.ronMenu);menu.interactionId=menu.interactionId..":again"
            presentWire({kind="authored_quest_reply",id=value,view=menu})
        elseif mode=="failAccept" then
            assert(value==W.offered.options[1].id)
            local rejected=table.clone(W.offered);rejected.interactionId=rejected.interactionId..":rejected"
            rejected.questFailure="inventory_full"
            presentWire({kind="authored_quest_reply",id=value,view=rejected,reason="inventory_full"})
        elseif mode=="accept" then
            assert(value==W.offered.options[1].id)
            local target=W.acceptGuide.target
            guide(150,true,vector(target.X,target.Z))
            presentWire(W.accepted)
        elseif mode=="jimm" then
            assert(value==W.jimmMenu.options[1].id)
            presentWire({kind="authored_quest_reply",id=value,view=W.terminal})
        elseif mode=="failTrade" then
            assert(value==W.terminal.options[1].id)
            presentWire(W.failed)
        else error("unexpected mutation from local acknowledgement") end
    end
    presentWire(W.ronMenu);clickOption("Option_2")
    mode="book";clickOption("Option_2")
    mode="choose";clickOption("Option_2")
    mode="failAccept";clickOption("Option_1")
    local win,scroll=surfaces()
    assert(not scroll:FindFirstChild("QuestAccepted"))
    assert(win:WaitForChild("QuestFooter"):WaitForChild("QuestStatus").Visible)
    mode="accept";clickOption("Option_1")
    win,scroll=surfaces()
    assert(scroll:WaitForChild("QuestAccepted").Text=="Quest accepted")
    local goal=scroll:WaitForChild("QuestNextObjective").Text
    assert(goal:find("Jimm",1,true) and not goal:find("0/1",1,true) and not goal:find("1/1",1,true))
    assert(not optionsAt(win,scroll):FindFirstChild("Option_2") and not scroll:WaitForChild("Dialogue").Visible)
    local sending,stopCount=actionCalls,stops
    clickOption("QuestOkay")
    assert(actionCalls==sending and not pg:FindFirstChild("Game1NpcDialog") and stops==stopCount)
    mode="jimm";presentWire(W.jimmMenu)
    win,scroll=surfaces()
    local chooser=optionsAt(win,scroll)
    assert(chooser:WaitForChild("Option_2").Text==W.jimmMenu.options[2].label)
    assert(chooser:WaitForChild("Option_1").BackgroundColor3~=chooser:WaitForChild("Option_2").BackgroundColor3)
    clickOption("Option_1")
    win,scroll=surfaces()
    assert(scroll:WaitForChild("QuestExchangeTake_4") and scroll:WaitForChild("QuestExchangeGive_2"))
    local function checkFixed()
        local footer=win:WaitForChild("QuestFooter")
        local options=optionsAt(win,scroll)
        assert(options:WaitForChild("Option_1").Text=="Exchange and finish")
        assert(options.Parent==footer and not scroll:FindFirstChild("Option_1"))
        local cue=footer:WaitForChild("QuestScrollCue")
        local errorText=footer:WaitForChild("QuestStatus")
        errorText.AbsoluteSize=vec(260,30)
        for _, h in ipairs({320,390,520,740}) do
            local cardH=h*.90
            local scrollH=span(scroll.Size.Y,cardH)
            assert(scrollH>100 and scroll.Position.Y.Offset+scrollH <= cardH+footer.Position.Y.Offset-footer.Size.Y.Offset)
            scroll.AbsoluteWindowSize=vec(260,scrollH)
            scroll.AbsoluteCanvasSize=vec(260,640)
            scroll.CanvasPosition=vec(0,0)
            assert(cue.Visible)
            scroll.CanvasPosition=vec(0,640-scrollH)
            assert(not cue.Visible)
            scroll.AbsoluteCanvasSize=vec(260,scrollH)
            scroll.CanvasPosition=vec(0,0)
            assert(not cue.Visible)
        end
        assert(options.Parent==footer and errorText.Parent==footer)
    end
    checkFixed()
    mode="failTrade";clickOption("Option_1")
    win,scroll=surfaces()
    local errorText=win:WaitForChild("QuestFooter"):WaitForChild("QuestStatus")
    assert(errorText.Visible and errorText.Text:find("required items",1,true))
    checkFixed()
    win:WaitForChild("Close").Activated:Fire()
end
if payoutWire then
    local W=payoutWire
    local function presentPayout(wrapped,lang,n)
        current=lang
        local packet=table.clone(wrapped.view or wrapped)
        packet.interactionId=packet.interactionId..":"..tostring(n)
        packet.character=player.Character
        opened.OnClientEvent:Fire(packet)
        local win,scroll=surfaces()
        local q=packet.authoredQuest
        local prefix=if lang=="ru-ru" then "Задание: " else "Quest: "
        assert(win:WaitForChild("QuestTitle").Text==prefix..q.title)
        assert(not scroll:FindFirstChild("QuestTitle"))
        if q.text:find("%S") then assert(countText(scroll,q.text)==1) end
        local goal=scroll:WaitForChild("QuestNextObjective")
        assert(goal.Visible and goal.Font==Enum.Font.GothamBold and goal.TextColor3==mod("ShopUi").Accent)
        assert(goal.Text:find(if lang=="ru-ru" then "Выполни:" else "Do:",1,true)==1)
        return win,scroll
    end
    local function checkItems(scroll,base,rows)
        for i,row in ipairs(rows) do
            local item=scroll:WaitForChild(base.."_"..i)
            local name=item:WaitForChild("RewardName")
            local display=mod("QuestJournalCopy").Item(row.itemId)
            assert(name.Text==display.." "..utf8.char(215)..row.count)
            assert(item:FindFirstChild("ItemIcon") or item:FindFirstChild("UnillustratedItem"))
        end
        assert(not scroll:FindFirstChild(base.."_"..(#rows+1)))
    end
    for _,lang in ipairs({"ru-ru","en-us"}) do
        local win,scroll=presentPayout(W.offered,lang,1)
        assert(scroll:WaitForChild("QuestRewards").Text=="Reward" or scroll:WaitForChild("QuestRewards").Text=="Награда")
        assert(scroll:WaitForChild("QuestExchangeGive").Text=="You'll receive now" or scroll:WaitForChild("QuestExchangeGive").Text=="Сейчас выдадут")
        assert(not scroll:FindFirstChild("QuestExchangeTake"))
        checkItems(scroll,"QuestReward",W.offered.authoredQuest.finalRewards)
        checkItems(scroll,"QuestExchangeGive",W.offered.authoredQuest.actionPayout)
        if lang=="ru-ru" then assert(win:WaitForChild("NpcName").Text=="Рон") end
        win,scroll=presentPayout(W.accepted,lang,2)
        assert(not scroll:FindFirstChild("QuestExchangeGive") and not scroll:FindFirstChild("QuestExchangeTake"))
        checkItems(scroll,"QuestReward",W.accepted.view.authoredQuest.finalRewards)
        win,scroll=presentPayout(W.terminal,lang,3)
        if lang=="ru-ru" then assert(win:WaitForChild("NpcName").Text=="Джимм") end
        assert(not scroll:FindFirstChild("QuestRewards") and not scroll:FindFirstChild("QuestReward_1"))
        checkItems(scroll,"QuestExchangeTake",W.terminal.authoredQuest.exchange.take)
        checkItems(scroll,"QuestExchangeGive",W.terminal.authoredQuest.actionPayout)
        assert(scroll:WaitForChild("QuestExchangeTake").Text==(if lang=="ru-ru" then "Заберут" else "You'll hand over"))
        win,scroll=presentPayout(W.failed,lang,4)
        assert(win:WaitForChild("QuestFooter"):WaitForChild("QuestStatus").Visible)
        checkItems(scroll,"QuestExchangeGive",W.failed.view.authoredQuest.actionPayout)
        assert(not scroll:FindFirstChild("QuestRewards"))
        win,scroll=presentPayout(W.killOffer,lang,5)
        checkItems(scroll,"QuestReward",W.killOffer.authoredQuest.finalRewards)
        checkItems(scroll,"QuestExchangeGive",W.killOffer.authoredQuest.actionPayout)
        assert(scroll:WaitForChild("QuestNextObjective").Text:find("×3",1,true))
        win,scroll=presentPayout(W.killAccepted,lang,6)
        checkItems(scroll,"QuestReward",W.killAccepted.authoredQuest.finalRewards)
        assert(not scroll:FindFirstChild("QuestExchangeGive") and scroll:WaitForChild("QuestNextObjective").Text:find("0/3",1,true))
    end
    local packet=table.clone(W.terminal)
    packet.authoredQuest=table.clone(packet.authoredQuest)
    packet.authoredQuest.title=string.rep("道具の名前じゅんび / ",10)
    local win,scroll=presentPayout(packet,"en-us",7)
    local title=win:WaitForChild("QuestTitle")
    local dialogue=win.Parent
    local widthModels={{320,520},{568,320},{1366,800}}
    for _, dims in ipairs(widthModels) do
        dialogue.AbsoluteSize=vec(dims[1],dims[2])
        local footer=win:WaitForChild("QuestFooter")
        local minimumCardHeight=dims[2]*.9
        local viewHeight=span(scroll.Size.Y,minimumCardHeight)
        assert(title.Text=="Quest: "..packet.authoredQuest.title and title.Size.Y.Offset>19)
        assert(title.Position.Y.Offset+title.Size.Y.Offset<scroll.Position.Y.Offset)
        assert(win:WaitForChild("QuestDragHeader").Size.Y.Offset==scroll.Position.Y.Offset-1)
        assert(viewHeight>65 and scroll.Position.Y.Offset+viewHeight==minimumCardHeight+footer.Position.Y.Offset-footer.Size.Y.Offset)
        assert(optionsAt(win,scroll):WaitForChild("Option_1").Text=="Exchange and finish")
    end
    win:WaitForChild("Close").Activated:Fire()
    current="en-us"
end
local journal=mod("QuestJournalController")
local reads={snapshot=0,detail=0,track=0}
local a={id="quest_2",title="Test chain",status="active",objectiveIndex=1,objectiveTotal=3,currentCount=0,currentGoal=1}
local part={id=a.id,title=a.title,status="active",description="Walk to the guard.",turnInNpc={actorKey="actors.guard_02"},
    objectives={{type="kill",status="active",targetId="monster_0001",current=0,count=1},
    {type="obtain",status="pending",itemId=2,current=0,count=2},
    {type="talk",status="pending",npc={actorKey="actors.guard_02"},current=0,count=1}},rewards={{itemId=61,count=1}}}
local function preset(status,rev)
    local summary,detail=table.clone(a),table.clone(part)
    summary.status,detail.status=status,status
    if status~="active" then summary.objectiveIndex,summary.currentCount,summary.currentGoal=nil,nil,nil end
    return {snapshot={ready=true,revision=rev,trackedQuestId=if status~="completed" then a.id else nil,quests={summary},completedTotal=if status=="completed" then 1 else 0},
        detail={ready=true,revision=rev,quest=detail}}
end
local wire=journalWire or {active=preset("active",1),ready=preset("ready",4),completed=preset("completed",5)}
local state=wire.active
local extra={id="another",title="Second quest",status="active",objectiveIndex=1,objectiveTotal=1,currentCount=0,currentGoal=4}
local tracked
local function packet()
    local snapshot=table.clone(state.snapshot)
    snapshot.quests=table.clone(state.snapshot.quests)
    table.insert(snapshot.quests,extra)
    snapshot.trackedQuestId=tracked or state.snapshot.trackedQuestId
    return snapshot
end
function journalRemote:InvokeServer(action,id)
    reads[action]+=1
    if action=="snapshot" then return packet() end
    if action=="detail" then
        local response=table.clone(state.detail)
        if id==extra.id then
            response.quest=table.clone(response.quest)
            response.quest.id,response.quest.title,response.quest.status=extra.id,extra.title,"active"
        else assert(id==state.detail.quest.id) end
        return response
    end
    assert(action=="track" and id==extra.id)
    tracked=id
    local response=packet()
    response.ok=true
    return response
end
current="en-us"
journal.Open()
local journalGui=assert(pg:FindFirstChild("Game1QuestJournal"))
local panel=journalGui:WaitForChild("JournalWindow")
local journalScroll=panel:WaitForChild("JournalScroll")
local rows=journalScroll:WaitForChild("JournalEntries")
assert(rows:WaitForChild("JournalStatus").Text=="Loading quests…")
assert(panel:FindFirstChild("JournalDragHeader") and journalScroll.AutomaticCanvasSize==Enum.AutomaticSize.Y)
assert(pg:GetAttribute("Game1QuestJournalOpen")==true)
flushJobs()
local id=state.detail.quest.id
local function entry()
    return rows:WaitForChild("Quest_"..id)
end
local function rowHeading(row) return row:WaitForChild("QuestRowHeading") end
local function title() return rowHeading(entry()):WaitForChild("QuestTitle") end
assert(title():WaitForChild("Name").Text:find(state.detail.quest.title,1,true))
assert(not title():WaitForChild("Progress").Text:find("Step",1,true))
assert(not entry():FindFirstChild("Detail") and reads.detail==0)
title().Activated:Fire()
assert(entry():WaitForChild("Detail"):WaitForChild("DetailStatus").Text=="Loading details…")
flushJobs()
local function body()
    return entry():WaitForChild("Detail")
end
assert(body():WaitForChild("Objective_1").Text:find("0/1",1,true))
assert(body():WaitForChild("Objective_2").Text:find("0/2",1,true))
assert(body():WaitForChild("Objective_3").Text:find("Guard",1,true))
local reward=body():WaitForChild("Reward_1")
assert(reward:FindFirstChild("ItemIcon") and reward:WaitForChild("Name").Text:find("×",1,true))
assert(rowHeading(entry()):WaitForChild("TrackingEye"):GetAttribute("QuestTrackingOpen") and not body():FindFirstChild("Track"))
title().Activated:Fire()
assert(not entry():FindFirstChild("Detail"))
title().Activated:Fire();flushJobs()
state=wire.ready
opened.OnClientEvent:Fire({kind="authored_quest_journal",revision=state.snapshot.revision})
flushJobs()
assert(title():WaitForChild("Progress").Text:find("Ready to turn in",1,true))
assert(body():WaitForChild("TurnIn").Text:find("Turn in to:",1,true))
assert(body():WaitForChild("Objective_1").Text:find("1/1",1,true))
local before=reads.snapshot
opened.OnClientEvent:Fire({kind="authored_quest_journal",revision=state.snapshot.revision-1})
flushJobs();assert(reads.snapshot==before)
state=wire.completed
opened.OnClientEvent:Fire({kind="authored_quest_journal",revision=state.snapshot.revision})
flushJobs()
assert(title():WaitForChild("Progress").Text=="Completed" and not rowHeading(entry()):FindFirstChild("TrackingEye"))
local function otherRow()return rows:WaitForChild("Quest_another")end
local track=rowHeading(otherRow()):WaitForChild("TrackingEye")
assert(not track:GetAttribute("QuestTrackingOpen") and track.Text=="Track")
track.Activated:Fire();track.Activated:Fire();flushJobs()
assert(reads.track==1 and rowHeading(otherRow()):WaitForChild("TrackingEye"):GetAttribute("QuestTrackingOpen"))
assert(not otherRow():FindFirstChild("Detail"))
-- Modal ownership and the same desktop/moving-header behavior used by other windows.
local grab=panel:WaitForChild("JournalDragHeader")
hits={grab};local press=point("MouseButton1",280,170);grab.InputBegan:Fire(press)
inputService.InputChanged:Fire(point("MouseMovement",322,205))
inputService.InputEnded:Fire(press)
assert(panel.Position.X.Offset==42 and panel.Position.Y.Offset==35)
panel:WaitForChild("Close").Activated:Fire()
assert(not pg:FindFirstChild("Game1QuestJournal") and pg:GetAttribute("Game1QuestJournalOpen")==nil)
function journalRemote:InvokeServer(action)
    assert(action=="snapshot");return {ready=false,error="journal_unavailable",revision=0,quests={}}
end
journal.Open();flushJobs()
journalGui=assert(pg:FindFirstChild("Game1QuestJournal"))
assert(journalGui:WaitForChild("JournalWindow"):WaitForChild("JournalScroll"):WaitForChild("JournalEntries"):WaitForChild("JournalStatus").Text==
    "The quest log isn't available in this mode.")
player.CharacterRemoving:Fire(player.Character)
assert(not pg:FindFirstChild("Game1QuestJournal"))
if routeWire then
    local W=routeWire
    local summary=W.ackJournal
    function journalRemote:InvokeServer(action,id)
        if action=="snapshot" then return summary end
        assert(action=="detail" and id=="quest_3")
        return W.detail
    end
    current="en-us"
    journal.Open();flushJobs()
    local g=pg:WaitForChild("Game1QuestJournal")
    local win=g:WaitForChild("JournalWindow")
    local journalRows=win:WaitForChild("JournalScroll"):WaitForChild("JournalEntries")
    local houseRow=journalRows:WaitForChild("Quest_quest_3")
    local houseTitle=rowHeading(houseRow):WaitForChild("QuestTitle")
    local currentTask=houseTitle:WaitForChild("CurrentObjective").Text
    assert(currentTask:find("Jimm",1,true) and not currentTask:find("0/1",1,true))
    houseTitle.Activated:Fire();flushJobs()
    houseRow=journalRows:WaitForChild("Quest_quest_3")
    assert(not rowHeading(houseRow):WaitForChild("QuestTitle"):FindFirstChild("CurrentObjective"))
    local d=houseRow:WaitForChild("Detail")
    assert(not d:FindFirstChild("TurnIn"))
    assert(d:WaitForChild("Objective_1").Text:find("Jimm",1,true))
    assert(not d:WaitForChild("Objective_1").Text:find("0/1",1,true))
    assert(d:WaitForChild("Cost_4") and d:WaitForChild("Reward_2"))
    summary=W.kill
    opened.OnClientEvent:Fire({kind="authored_quest_journal",revision=summary.revision})
    flushJobs()
    local kill=rowHeading(journalRows:WaitForChild("Quest_quest_2")):WaitForChild("QuestTitle"):WaitForChild("CurrentObjective")
    assert(kill.Text:find("0/3",1,true))
    local copy=mod("QuestJournalCopy")
    assert(copy.Goal({type="obtain",itemId=2,current=1,count=4}):find("1/4",1,true))
    assert(copy.Goal({type="obtain",grouped=true,current=1,count=2}):find("Item types collected: 1/2",1,true))
    win:WaitForChild("Close").Activated:Fire()
end
if eyeWire then
    local W=eyeWire
    local state, mode=W.tracked,"reject"
    local requests=0
    local function nav(packet)
        local event=table.clone(packet)
        event.revision+=500
        local target=packet.target
        if target then event.target=vector(target.X,target.Z) end
        opened.OnClientEvent:Fire(event)
    end
    local function invalidate(next)
        state=next
        opened.OnClientEvent:Fire({kind="authored_quest_journal",revision=next.revision})
    end
    function journalRemote:InvokeServer(action,id,rev)
        if action=="snapshot" then return state end
        requests+=1
        if action=="untrack" then
            assert(id=="quest_3" and rev==W.tracked.trackingRevision)
            if mode=="reject" then return {ready=true,ok=false,error="quest_unavailable",revision=state.revision,quests=state.quests} end
            nav(W.stopGuide)
            invalidate(W.off)
            return state
        end
        assert(action=="track" and id=="quest_2")
        nav(W.restartGuide)
        invalidate(W.resumed)
        return state
    end
    nav(W.startedGuide)
    local prior, priorStops=#starts,stops
    journal.Open();flushJobs()
    local function surface(id)
        local gui=pg:WaitForChild("Game1QuestJournal")
        local win=gui:WaitForChild("JournalWindow")
        local scroll=win:WaitForChild("JournalScroll")
        local entries=scroll:WaitForChild("JournalEntries")
        local row=entries:WaitForChild("Quest_"..id)
        return win,scroll,row,rowHeading(row):FindFirstChild("TrackingEye")
    end
    local win,jscroll,row,eye=surface("quest_3")
    assert(eye:GetAttribute("QuestTrackingOpen") and eye.Text=="Untrack")
    assert(rowHeading(row):WaitForChild("QuestTitle").Size.X.Offset==-49 and eye.Size.X.Offset==44 and eye.Size.Y.Offset==44)
    eye.AbsoluteSize=vec(44,44);eye.AbsolutePosition=vec(225,79)
    jscroll.AbsolutePosition=vec(0,52);jscroll.AbsoluteSize=vec(320,400)
    win.AbsoluteSize=vec(320,480)
    eye.MouseEnter:Fire();assert(win:WaitForChild("TrackingTooltip").Visible and win:WaitForChild("TrackingTooltip").Text=="Untrack")
    eye.MouseLeave:Fire();assert(not win:WaitForChild("TrackingTooltip").Visible)
    local finger=point("Touch",228,82)
    eye.InputBegan:Fire(finger)
    assert(win:WaitForChild("TrackingTooltip").Visible)
    finger.Position=vec(228,105);eye.InputEnded:Fire(finger);eye.Activated:Fire(finger);flushJobs()
    assert(requests==0 and not win:WaitForChild("TrackingTooltip").Visible)
    eye.Activated:Fire();flushJobs()
    win,jscroll,row,eye=surface("quest_3")
    assert(eye:GetAttribute("QuestTrackingOpen") and not row:FindFirstChild("Detail") and requests==1 and stops==priorStops)
    assert(jscroll:WaitForChild("JournalEntries"):WaitForChild("TrackStatus").Text=="Couldn't stop tracking the quest.")
    mode="allow"
    local obsolete=eye
    eye.Activated:Fire()
    win,jscroll,row,eye=surface("quest_3")
    assert(eye:GetAttribute("QuestTrackingOpen") and not eye.Interactable and not row:FindFirstChild("Detail"))
    flushJobs()
    win,jscroll,row,eye=surface("quest_3")
    assert(not eye:GetAttribute("QuestTrackingOpen") and eye.Text=="Track" and requests==2 and #starts==prior and stops==priorStops+1)
    obsolete.Activated:Fire();flushJobs();assert(requests==2)
    win:WaitForChild("Close").Activated:Fire()
    opened.OnClientEvent:Fire({npcDefinitionId="late-guide",interactionId="muted-guide",questId="older",target=old})
    local legacyCard,legacyScroll=surfaces()
    optionsAt(legacyCard,legacyScroll):WaitForChild("Continue").Activated:Fire()
    assert(#starts==prior and stops==priorStops+1 and not pg:FindFirstChild("Game1NpcDialog"))
    nav(W.startedGuide);assert(#starts==prior) -- A stale guide cannot reactivate it.
    state=W.both
    current="ru-ru"
    portable=true;layoutChanged:Fire()
    journal.Open();flushJobs()
    win,jscroll,row,eye=surface("quest_2")
    assert(not eye:GetAttribute("QuestTrackingOpen") and eye.Text=="Отслеживать")
    for _, dimensions in ipairs({vec(320,520),vec(568,320),vec(1366,800)}) do
        win.Parent.AbsoluteSize=dimensions
        local w=math.min(570,dimensions.X-24)-24
        assert(span(rowHeading(row):WaitForChild("QuestTitle").Size.X,w)+eye.Size.X.Offset+3<=w)
    end
    invalidate(W.finishedMuted);flushJobs()
    local _,_,_,doneEye=surface("quest_3");assert(not doneEye)
    win,jscroll,row,eye=surface("quest_2")
    assert(not eye:GetAttribute("QuestTrackingOpen") and #starts==prior)
    eye.Activated:Fire();flushJobs()
    win,jscroll,row,eye=surface("quest_2")
    assert(eye:GetAttribute("QuestTrackingOpen") and eye.Text=="Не отслеживать")
    assert(requests==3 and #starts==prior+1 and not row:FindFirstChild("Detail") and starts[#starts].npc)
    local journalHeader=win:WaitForChild("JournalDragHeader")
    questGesture(journalHeader,35,28,false)
    assert(win.Position.Y.Offset~=0)
    win:WaitForChild("Close").Activated:Fire()
    portable=false;current="en-us"
end
return true
`;
const vm=await LuauState.createAsync();
try {
 const source=bootstrap+Object.entries(modules).map(([name,value])=>'\nmodules.'+name+'=function()\n'+value+'\nend\n').join('')+test;
 try {assert.deepEqual(await vm.loadstring(source,'instant-reward-dialogue',true)(),[true]);}
 catch(e) {
    const n=Number(String(e).match(/:(\d+):/)?.[1]);
    if(n) console.error(source.split('\n').slice(n-2,n+1));
    throw e;
 }
 console.log('PASS: '+(fixtureFile?'exact Control Center export, ':'')+'distinct heading and one full reply, NPC and four atlas sprites, localized bold gold counts, scroll/fallback, claim/capacity/retry, ordinary quest and shop.');
} finally {vm.destroy();}
