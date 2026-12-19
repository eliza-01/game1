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
 NpcDialogController:'client/npc',AuthoredQuestCard:'client/npc',NpcText:'client/npc',ShopUi:'client/npc',NpcModal:'client/npc',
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
const bootstrap=[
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
local function obj(kind)
    local p={Name=kind,Activated=signal(),Destroying=signal(),ZIndex=1,Visible=true,Interactable=true,Text="",
        IsLoaded=true,AbsoluteContentSize=vec(0,0)}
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
player.Character=obj("Model");player.CharacterRemoving=signal()
local opened=obj("RemoteEvent");opened.Name="NpcDialogOpened";opened.OnClientEvent=signal()
local selected=obj("RemoteEvent");selected.Name="NpcInteractionSelect"
local function node(n)return {Name=n,WaitForChild=function(_,key)return node(key)end}end
local rs={WaitForChild=function(_,n)
    if n=="Game1Remotes" then return {WaitForChild=function(_,s)return if s==opened.Name then opened else selected end} end
    return node(n)
end}
local game={GetService=function(_,n)
    return ({Players={LocalPlayer=player},ReplicatedStorage=rs,HttpService={JSONDecode=function()return itemRows end},ContentProvider={}})[n]
end}
local script={Parent=node("Npc")};script.Parent.Parent=node("Client")
local task={delay=function()end}
local modules={}
local current="ru-ru"
local starts,stops={},0
local cache={LanguageState={Changed=signal(),Current=function()return current end,Has=function(key)return locale[key]~=nil end,
    Translate=function(key)return locale[key][current] end},NpcPromptController={Start=function() end},
    QuestDirectionGuide={Start=function(p,points,npc,legacy)table.insert(starts,{p=p,points=points,npc=npc,legacy=legacy})end,
        Stop=function()stops+=1 end},Balance={Monster=function()return nil end},HudPressFeedback={}}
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
    objectives={{id="fight",type="kill",targetId="monster_001",count=2}},rewards={items={{itemId=2,count=1}}},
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
    local heading=content:WaitForChild("QuestTitle")
    local neutral=if current=="ru-ru" then "Диалог с выдачей" else "Reward dialogue"
    assert(heading.Text==(expected or neutral) and heading.LayoutOrder<reply.LayoutOrder)
    assert(heading.TextWrapped and heading.AutomaticSize==Enum.AutomaticSize.Y and heading.TextTruncate==Enum.TextTruncate.None)
    assert(not content:FindFirstChild("Dialogue") and not content:FindFirstChild("QuestDescription"))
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
local expected=fixtureCaptions[contentDefinition.id] and fixtureCaptions[contentDefinition.id].title
local card,content=verifyReply(contentDefinition,expected)
local function verifyRewards()
    for i,grant in ipairs(contentDefinition.rewards.items) do
        local item=Items.Get(grant.itemId)
        local row=content:WaitForChild("QuestReward_"..i)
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
assert(content:WaitForChild("QuestRewards").Text=="Reward")
local function claim()
    local _,content=surfaces()
    local button=content:WaitForChild("Options"):WaitForChild("Option_1")
    assert(button.Text=="Take" and button.Size.Y.Offset==40)
    button.Activated:Fire()
end
assert(grants==0 and inventory.Count(player,61)==0)
assert(inventory.Apply({[player]={take={},give={[1]=1}}}))
claim();assert(grants==0 and pg:FindFirstChild("Game1NpcDialog"))
_,content=surfaces()
assert(content:WaitForChild("QuestStatus").Text=="Free some bag space and try again.")
assert(inventory.Count(player,2)==0 and inventory.Count(player,61)==0)
assert(inventory.Apply({[player]={take={[1]=1},give={}}}))
claim();assert(pg:FindFirstChild("Game1NpcDialog")==nil and sent==2 and grants==1)
assert(inventory.Count(player,2)==2 and inventory.Count(player,3)==2 and inventory.Count(player,4)==2 and inventory.Count(player,61)==2)
assert(not flow.Perform(player,contentDefinition.giverNpcId,contentDefinition.id,"claim_instant",10) and grants==1)
show(contentDefinition)
_,content=verifyReply(contentDefinition,expected,true)
assert(content:WaitForChild("QuestPhase").Text=="Quest completed")
assert(not content:FindFirstChild("QuestRewards") and not content:FindFirstChild("QuestReward_1"))
assert(content:WaitForChild("Options"):FindFirstChild("Option_1")==nil)
show(legacy)
local _,legacyOnly=verifyReply(legacy)
assert(legacyOnly:WaitForChild("QuestTitle").Text=="Reward dialogue" and countText(legacyOnly,"stale shortened title")==0)
show(long)
local legacyCard,legacyContent=verifyReply(long,longCaption)
assert(legacyCard.Size.X.Offset==-28 and legacyCard.Size.Y.Scale==.90)
assert(legacyContent.Size.X.Offset==-36)
-- The controller grows the cap from content regardless of viewport; the actual
-- card size stays at 90% height and the remainder is reachable by scrolling.
local stack=legacyContent:FindFirstChildOfClass("UIListLayout")
stack.AbsoluteContentSize=vec(500,640)
local constraint=legacyCard:FindFirstChildOfClass("UISizeConstraint")
assert(constraint.MaxSize.Y==709 and constraint.MaxSize.X==540)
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
_,content=surfaces()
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
local missing=content:WaitForChild("QuestReward_1")
assert(missing:WaitForChild("UnillustratedItem").BackgroundColor3=="000000")
assert(missing:WaitForChild("RewardName").Text=="Resource missing art "..utf8.char(215).."1")
show(plain)
_,content=surfaces()
assert(content:WaitForChild("QuestTitle").Text==plain.title)
assert(content:WaitForChild("Dialogue").Text==plain.dialogs.offer)
assert(content:WaitForChild("QuestDescription").Text==plain.description)
assert(content:WaitForChild("QuestObjective_1").Text:find("0/2",1,true))
assert(content:WaitForChild("QuestReward_1"):IsA("TextLabel"))
local normalTarget=flow.View(player,plain.giverNpcId,plain.id)
normalTarget.status="ready"
normalTarget.turnInNpc={actorKey="actors.guard_02"}
normalTarget.objectives={{type="talk",npc={actorKey="actors.guard_02"},current=0,count=1}}
opened.OnClientEvent:Fire({character=player.Character,actorKey="actors.guard_02",authoredQuest=normalTarget,
    interactionId="localized-goals",npcDefinitionId=plain.giverNpcId})
_,content=surfaces()
assert(content:WaitForChild("QuestPhase").Text=="Turn in to: Guard")
assert(content:WaitForChild("QuestObjective_1").Text=="1. Talk to: Guard (0/1)")
opened.OnClientEvent:Fire({character=player.Character,actorKey="actors.guard_02",textKey="actors.guard_02",
    options={{id="shop",type="open_shop",label="Existing shop"}}})
_,content=surfaces()
assert(content:WaitForChild("Dialogue").Text=="Guard 02" and not content:FindFirstChild("QuestInstantReply"))
assert(content:WaitForChild("Options"):WaitForChild("Option_1").Text=="Existing shop")
local old,new=vector(20,0),vector(0,20)
local legacySent
function selected:FireServer(value)legacySent=value end
local function arriveLegacy(token)
    opened.OnClientEvent:Fire({character=player.Character,npcDefinitionId="giver",targetNpcId="legacy_target",questId="older",
        interactionId=token,options={{id=token,type="quest_continue"}}})
    local _,content=surfaces()
    content:WaitForChild("Options"):WaitForChild("Option_1").Activated:Fire()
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
        local _,visible=surfaces()
        local option=visible:WaitForChild("Options"):WaitForChild("Option_1")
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
    assert(content:WaitForChild("QuestExchangeGive").Text=="You receive")
    verifiedClick("Accept quest")
    _,content=surfaces()
    assert(content:WaitForChild("Dialogue").Text==terminal.objectives[1].dialogText)
    assert(countText(content,terminal.objectives[1].dialogText)==1)
    assert(not content:WaitForChild("QuestObjectives").Visible and not content:WaitForChild("QuestRewards").Visible)
    assert(content:WaitForChild("QuestExchangeTake").Text=="You give")
    assert(content:WaitForChild("QuestExchangeGive").Text=="You receive")
    for i,row in ipairs(terminal.objectives[1].itemActions.give) do
        local received=content:WaitForChild("QuestExchangeGive_"..i)
        assert(received:WaitForChild("ItemIcon"):WaitForChild("HudIcon"):FindFirstChild("AtlasSprite"))
        local label=received:WaitForChild("RewardName")
        assert(label.Text:find(" "..utf8.char(215)..row.count,1,true) and label.TextWrapped)
    end
    assert(not content:FindFirstChild("QuestExchangeGive_3"))
    verifiedClick("Finish quest")
    assert(not pg:FindFirstChild("Game1NpcDialog"))
    assert(flow.View(player,terminal.turnInNpcId,terminal.id).status=="completed")

    local standard=exchangeCases.fixture_start_finish
    prepare(standard)
    assert(inventory.Apply({[player]={take={},give={[3]=1,[4]=1}}}))
    _,content=surfaces()
    assert(content:WaitForChild("QuestExchangeTake").Text=="You give" and content:WaitForChild("QuestExchangeGive").Text=="You receive")
    verifiedClick("Accept quest")
    _,content=surfaces()
    assert(not content:WaitForChild("QuestRewards").Visible and not content:WaitForChild("QuestObjectives").Visible)
    assert(content:WaitForChild("QuestExchangeTake").Text=="You give" and content:WaitForChild("QuestExchangeGive").Text=="You receive")
    verifiedClick("Finish quest")
    assert(flow.View(player,standard.turnInNpcId,standard.id).status=="completed")
    assert(inventory.Count(player,39)==1 and inventory.Count(player,41)==1)

    local instantTrade=exchangeCases.fixture_instant_trade
    prepare(instantTrade)
    assert(inventory.Apply({[player]={take={},give={[3]=2}}}))
    _,content=surfaces()
    assert(content:WaitForChild("QuestInstantReply").Text==instantTrade.dialogs.offer)
    assert(countText(content,instantTrade.dialogs.offer)==1)
    assert(content:WaitForChild("QuestExchangeTake").Text=="You give" and content:WaitForChild("QuestExchangeGive").Text=="You receive")
    verifiedClick("Confirm")
    assert(not pg:FindFirstChild("Game1NpcDialog") and inventory.Count(player,3)==0 and inventory.Count(player,39)==1)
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
