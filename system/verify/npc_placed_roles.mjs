// Real placed-role resolver, NPC dialog binding, locale contract and pooled Roblox nameplate.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {resolve} from 'node:path';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const checkout=new URL('../../',import.meta.url);
function read(p) {
 try {return readFileSync(new URL(p,checkout),'utf8')}
 catch(e) {if(e.code!=='ENOENT'||!process.env.GAME1_QUEST_BASE_ROOT) throw e;return readFileSync(resolve(process.env.GAME1_QUEST_BASE_ROOT,p),'utf8')}
}
const lua=x=>typeof x==='string'?JSON.stringify(x):Array.isArray(x)?'{'+x.map(lua).join(',')+'}':
    x&&typeof x==='object'?'{'+Object.entries(x).map(([k,v])=>'['+lua(k)+']='+lua(v)).join(',')+'}':(x==null?'nil':String(x));
const testRoot=process.env.GAME1_NPC_ROLES_FIXTURE_ROOT;
const scenario=process.env.GAME1_NPC_ROLES_SCENARIO||'assigned';
assert.ok(['assigned','detached','recreated'].includes(scenario));
const modules={
 NpcPlacedRole:'server/npc',NpcDialogService:'server/npc',NpcInteractionPolicy:'server/npc',
 DialogService:'server/npc',NpcCapabilityRegistry:'server/npc',NpcCatalog:'server/npc',
 NpcInteractionPresentation:'shared/npc',LanguageContract:'shared/localization',
 NpcText:'client/npc',NpcPromptLocalization:'client/npc',HealthBarView:'client/combat',NpcDisplayNameFormatter:'client/combat',
};
const runtime=Object.entries(modules).map(([name,dir])=>'\nmodules.'+name+'=function()\n'+read('src/'+dir+'/'+name+'.luau')+'\nend\n').join('');
const overhead=read('system/verify/overhead_view_m646.lua').split('local View=')[0].replace(/^math[.]clamp=.*$/m,'');
const entries = {
  test_name:{source:'Gate captain 02',translations:{'en-us':'Gate captain 02','ru-ru':'\u0421\u0442\u0440\u0430\u0436 02'}},
  test_title:{source:'Captain 2',translations:{'en-us':'Captain 2','ru-ru':'\u041e\u0445\u0440\u0430\u043d\u043d\u0438\u043a 2'}},
  test_friend:{source:'Neighbor',translations:{'en-us':'Neighbor'}},
  guard_02:{source:'Guard 02',translations:{'en-us':'Guard 02','ru-ru':'\u041e\u0445\u0440\u0430\u043d\u043d\u0438\u043a 02','de-de':'Wache 2'}},
  warsmith:{source:'Smith',translations:{'en-us':'Smith','ru-ru':'\u041a\u0443\u0437\u043d\u0435\u0446'}},
};
const loc={defaultLocale:'en-us',locales:{'en-us':true,'ru-ru':true,'de-de':true},
    groups:{actors:Object.fromEntries(Object.entries(entries).map(([k,v])=>['actors.'+k,v]))}};
const oldShop={nameKey:'actors.warsmith',dialog:'forge_dialog'};
const standard={schemaVersion:2,roles:{
    north:{nameKey:'actors.test_name',titleKey:'actors.test_title'}, south:{nameKey:'actors.test_friend',titleKey:''},
    forge:oldShop,
}, assignments:{forge:'forge',deleted:'forge'},dialogs:{forge_dialog:{kind:'service',actions:[{type:'open_shop',shopId:'forge'}]}},quests:{}};
const model=(id,assetSlug,title='')=>({id,assetSlug,title});
const record=(npcDefinitionId,monsterSlug,rest={})=>({npcDefinitionId,monsterSlug,placeId:0,enabled:true,...rest});
const fakeSpawns={definitions:{a:model('a','guard_02'),b:model('b','guard_02','legacy title'),
    c:model('c','guard_02'),forge:model('forge','warsmith'),deleted:model('deleted','warsmith')},
 records:[record('a','guard_02',{roleId:'north',inheritLegacyDialog:false}),
    record('b','guard_02',{roleId:'south',inheritLegacyDialog:false}),record('c','guard_02',{roleId:false,inheritLegacyDialog:false}),
    record('forge','warsmith',{roleId:'north'}),record('forge','warsmith',{roleId:false,inheritLegacyDialog:false}),
    record('deleted','warsmith',{roleId:false,inheritLegacyDialog:false})]};
const fixture={
 roles:testRoot?JSON.parse(JSON.parse(readFileSync(resolve(testRoot,'assets/manifests/quest-dialogs.model.json'),'utf8')).properties.Value):standard,
 locale:testRoot?JSON.parse(readFileSync(resolve(testRoot,'assets/manifests/game-localization.json'),'utf8')):loc,
 spawns:testRoot?JSON.parse(readFileSync(resolve(testRoot,'src/server/npc/NpcSpawnRegistry.luau'),'utf8').match(/\[==\[(.*?)\]==\]/s)[1]):fakeSpawns,
};
const assigned=fixture.spawns.records
 .map((r,i)=>[r,i+1]).filter(([r])=>r.monsterSlug==='guard_02' && typeof r.roleId==='string' && fixture.roles.roles[r.roleId]);
if(scenario==='assigned') {
 assert.ok(assigned.length>=2,'two exact guard placements are required');
 assert.notEqual(assigned[0][0].roleId,assigned[1][0].roleId,'same asset has different authored roles');
}
const first=(scenario==='assigned'?assigned.slice(0,2):[]).map(([r,i])=>{
 const role=fixture.roles.roles[r.roleId];
 const row=fixture.locale.groups.actors[role.nameKey];
 const title=fixture.locale.groups.actors[role.titleKey];
 assert.ok(row.translations['en-us'],'authoritative name must have English');
 const languages=r=>({en:r.translations['en-us'],ru:r.translations['ru-ru']||r.translations['en-us'],
     de:r.translations['de-de']||r.translations['en-us']});
 return {index:i,name:languages(row),title:title?languages(title):null};
});
const bootstrap=String.raw`
local function tree()
    local t={}
    t.Parent=t
    function t:WaitForChild(name) if name=="QuestDialogData" then return {Value="quest-world"} end; return setmetatable({key=name},{__index=t})end
    return t
end
local t=tree()
local script={Parent=t}
local players={PlayerRemoving=signal()}
local storage={}
function storage:WaitForChild(name)
    if name=="QuestDialogData" then return {Value="quest-world"} end
    return setmetatable({key=name},{__index=t})
end
local originalGame=game
local srv={Players=players,ReplicatedStorage=storage,HttpService={JSONDecode=function(_,text)
    assert(text=="quest-world");return wireCatalog
end}}
local game={PlaceId=0,GetService=function(_,n)return srv[n] or originalGame:GetService(n) end}
local modules,cache={},{}
local function require(ref)
    local name=if type(ref)=="table" then ref.key else ref
    if cache[name]==nil then cache[name]=assert(modules[name],name)() end
    return cache[name]
end
cache.LanguageState=lang
cache.GameTextCatalog=wireLocale
cache.NpcSpawnRegistry=wireSpawns
cache.MonsterIconView=icons
  cache.MonsterDebuffCastView={Destroy=function()end,Update=function()return nil end}
cache.MonsterRarity={StarColor=function()return nil end,NormalColor="red"}
cache.NpcQuestRuntime={Start=function()end,HasNpc=function()return false end,Options=function()return {}end,Revision=function()return 0 end}
cache.QuestService={Route=function()error("not a route")end}
cache.ShopService={GetTitle=function(id)assert(id=="forge" or id=="village_blacksmith");return "Existing smith shop"end}
local prompts={}
cache.NpcInteractionService={Start=function()end,IsAllowed=function()return true end,Bind=function(npc,root,key,fn)
    prompts[npc]={callback=fn,root=root,key=key,FindFirstAncestorOfClass=function()return npc end,
        GetAttribute=function(_,n)return if n=="NpcDisplayNameKey" then key else nil end}
end}
local native=Instance.new
local events={}
Instance.new=function(class)
    local i=native(class)
    if class=="RemoteEvent" then
        i.OnServerEvent=signal()
        function i:FireClient(_,data)table.insert(events,data) end
    end
    return i
end
local function actor(rec)
    local attrs={Game1NpcRuntime=true,NpcSlug=rec.monsterSlug,NpcDefinitionId=rec.npcDefinitionId,
        NpcRoleId="ghost_role",NpcDisplayName="Ghost from template",NpcTitle="Ghost title",Level=2,HP=20,MaxHP=20}
    local m={Name=rec.monsterSlug,attrs=attrs,signals={}}
    function m:GetAttribute(k)return self.attrs[k]end
    function m:GetAttributeChangedSignal(k) self.signals[k]=self.signals[k] or signal();return self.signals[k]end
    function m:GetDescendants()return {}end
    function m:SetAttribute(k,val)self.attrs[k]=val;self:GetAttributeChangedSignal(k):Fire()end
    return m,{Parent=m,Position=Vector3.new(0,0,0),Size=Vector3.new(2,4,2)}
end
`;
const cases=String.raw`
local contract=require("LanguageContract")
lang.Translate=function(key,params)return contract.Translate(lang.locale,key,params)end
lang.Has=function(key) return lang.Translate(key)~=key end
local service=require("NpcDialogService")
local placement=require("NpcPlacedRole")
local prompt=require("NpcPromptLocalization")
local View=require("HealthBarView")
if wireScenario~="assigned" then
    local forge,north,fresh
    for _,rec in ipairs(wireSpawns.records) do
        if rec.monsterSlug=="warsmith" then forge=rec end
        if rec.monsterSlug=="guard_02" and rec.roleId==false then north=rec end
        if rec.monsterSlug=="guard_02" and rec.inheritLegacyDialog==false and rec.roleId==nil then fresh=rec end
    end
    assert(forge and north and fresh)
    for _, rec in ipairs({north,fresh}) do
        local m,root=actor(rec)
        assert(not service.Bind(m,root,rec.npcDefinitionId,rec) and not prompts[m])
        assert(m:GetAttribute("NpcRoleId")==nil and m:GetAttribute("NpcTitleKey")==nil and m:GetAttribute("NpcTitle")==nil)
        assert(m:GetAttribute("NpcActorNameKey")=="actors.guard_02" and m:GetAttribute("NpcDisplayNameKey")==nil)
    end
    local smith,root=actor(forge)
    if wireScenario=="detached" then
        assert(forge.roleId==false and forge.inheritLegacyDialog~=false)
        assert(service.Bind(smith,root,forge.npcDefinitionId,forge) and prompts[smith])
        assert(smith:GetAttribute("NpcRoleId")==wireCatalog.assignments[forge.npcDefinitionId])
        local dispatched
        require("NpcCapabilityRegistry").Register("open_shop",function(_,npc,action)
            assert(npc==smith);dispatched=action.shopId
        end)
        prompts[smith].callback({player={Character={}},npc=smith,root=root})
        assert(dispatched=="village_blacksmith")
    else
        assert(forge.inheritLegacyDialog==false)
        assert(not service.Bind(smith,root,forge.npcDefinitionId,forge) and not prompts[smith])
        assert(smith:GetAttribute("NpcRoleId")==nil)
    end
    assert(smith:GetAttribute("NpcActorNameKey")=="actors.warsmith" and smith:GetAttribute("NpcDisplayNameKey")==nil)
    return true
end
local textView=View.Create()
local parent={}
local gui, titleLine, caption
for _,i in ipairs(all) do
    if i.ClassName=="BillboardGui" then gui=i elseif i.Name=="TitleLine" then titleLine=i elseif i.Name=="Caption" then caption=i end
end
local function roleLabel()
    for _,i in ipairs(all) do if i.Name=="NpcTitle" then return i end end
end
local function curLocale(locale)
    lang.locale=locale
    lang.Changed:Fire()
end
local function style(size,width)
    local spec={enabled=true,width=width,height=12,nameSize=size,levelSize=12,border=1,offsetStuds=1,maxDistanceStuds=100}
    return {monster=spec,self=spec,colors={red="#ff0000",yellow="#ffff00",green="#00ff00"}}
end
local first,second
for n, check in ipairs(checks) do
    local rec=wireSpawns.records[check.index]
    local m,root=actor(rec)
    assert(not service.Bind(m,root,rec.npcDefinitionId,rec)) -- identity-only role is not a new conversation
    assert(not prompts[m] and m:GetAttribute("NpcRoleId")==nil)
    if n==1 then first=m else second=m end
    for _,size in ipairs({{14,82},{19,132}}) do
        textView.Unbind()
        textView.Bind(parent,m,root,style(size[1],size[2]));textView.SetSegments(true,false)
        curLocale("en-us")
        assert(gui.Enabled and titleLine.Visible)
        assert(caption.Text==check.name.en)
        local role=roleLabel()
        if check.title then
            assert(role.Visible and role.Text==check.title.en and role.TextSize<caption.TextSize)
            assert(role.TextColor3=="176,184,194" and role.TextTransparency==.12)
            assert(role.Position=="0,0" and titleLine.Position=="0,"..tostring(role.TextSize+4))
        else
            assert(not role or not role.Visible and role.Text=="" and titleLine.Position=="0,0")
        end
        curLocale("ru-ru")
        assert(caption.Text==check.name.ru)
        if check.title then assert(role.Text==check.title.ru) end
        curLocale("de-de")
        assert(caption.Text==check.name.de)
        if check.title then assert(role.Text==check.title.de) end
        curLocale("zz-ZZ")
        assert(caption.Text==check.name.en)
        if check.title then
            assert(role.Text==check.title.en)
            textView.SetSegments(false,true);assert(not role.Visible and not titleLine.Visible)
            textView.SetSegments(true,false);assert(role.Visible)
        end
    end
end
assert(first~=second and first:GetAttribute("NpcSlug")==second:GetAttribute("NpcSlug"))
assert(first:GetAttribute("NpcDisplayNameKey")~=second:GetAttribute("NpcDisplayNameKey"))
local sameBefore=caption.Text
first:SetAttribute("NpcTitleKey","actors.unrelated")
assert(caption.Text==sameBefore)
if not isRealFixture then
    -- A valid legacy shop remains on its original placement even when the visible
    -- role is different. A new clone of its old definition must never inherit it.
    local shop,root=actor(wireSpawns.records[4])
    assert(service.Bind(shop,root,"forge",wireSpawns.records[4]))
    assert(shop:GetAttribute("NpcRoleId")=="forge" and shop:GetAttribute("NpcDisplayNameKey")=="actors.test_name")
    curLocale("ru-ru")
    local _,shopName=prompt.Labels(prompts[shop]);assert(shopName==checks[1].name.ru)
    local direct=0
    require("NpcCapabilityRegistry").Register("open_shop",function(_,npc,action)
        assert(npc==shop and action.shopId=="forge");direct+=1
    end)
    local player={Character={}}
    prompts[shop].callback({player=player,npc=shop,root=root})
    assert(direct==1 and #events==0)
    local clone,cloneRoot=actor(wireSpawns.records[5])
    assert(not service.Bind(clone,cloneRoot,"forge",wireSpawns.records[5]) and not prompts[clone])
    assert(clone:GetAttribute("NpcRoleId")==nil and clone:GetAttribute("NpcTitle")==nil)
    local readded,readdRoot=actor(wireSpawns.records[6])
    assert(not service.Bind(readded,readdRoot,"deleted",wireSpawns.records[6]) and not prompts[readded])
    assert(readded:GetAttribute("NpcRoleId")==nil and readded:GetAttribute("NpcDisplayNameKey")==nil)
    assert(placement.QuestName("forge").actorKey=="actors.warsmith") -- two exact placements; no misleading personal caption
    local unnamed,ur=actor(wireSpawns.records[3])
    assert(not service.Bind(unnamed,ur,"c",wireSpawns.records[3]) and not prompts[unnamed])
    local assetPrompt={FindFirstAncestorOfClass=function()return unnamed end,GetAttribute=function(_,n)
        return if n=="NpcDisplayNameKey" then "actors.guard_02" else nil end}
    local Text=require("NpcText")
    textView.Unbind();textView.Bind(parent,unnamed,ur,style(14,82));textView.SetSegments(true,false)
    local expected={["en-us"]="Guard",["ru-ru"]=wireLocale.groups.actors["actors.guard_02"].translations["ru-ru"]:gsub(" 02$",""),
        ["de-de"]="Wache",["zz-ZZ"]="Guard"}
    for code,visible in pairs(expected) do
        curLocale(code)
        local _,p=prompt.Labels(assetPrompt)
        local ref=placement.QuestName("c")
        assert(p==visible and caption.Text==visible and Text.Name(ref.nameKey,ref.actorKey,ref.fallback)==visible)
    end
    -- Exact key remains in the replicated data and shared translation export.
    assert(unnamed:GetAttribute("NpcActorNameKey")=="actors.guard_02")
    assert(contract.Translate("en-us","actors.guard_02")=="Guard 02")
    local formatter=require("NpcDisplayNameFormatter")
    assert(formatter.Format("3rd Guard 02","actors.guard_02")=="3rd Guard")
    assert(formatter.Format("Gate 66","actors.guard_02")=="Gate 66")
    assert(formatter.Format("Guard 02","actors.guard")=="Guard 02")
    assert(Text.Name(nil,"actors.unknown_guard_03",nil)=="Unknown Guard")
    assert(Text.Name(nil,nil,"Guard 02")=="Guard 02")
    assert(Text.Name("quests.not_translated","actors.guard_02","Captain 02")=="Captain 02")
    unnamed:SetAttribute("NpcActorNameKey",nil)
    unnamed:SetAttribute("NpcDisplayName","My Gate 02")
    assert(caption.Text=="My Gate 02" and Text.ModelName(unnamed)=="My Gate 02")
    curLocale("ru-ru")
    assert(caption.Text=="My Gate 02")
    -- Old projections using a plain title still render it unless a new role explicitly clears it.
    local name=placement.QuestName("b")
    assert(name.nameKey=="actors.test_friend")
    local forced,forcedRoot=actor(wireSpawns.records[2])
    assert(not service.Bind(forced,forcedRoot,"b",wireSpawns.records[2]))
    assert(forced:GetAttribute("NpcTitle")==nil and forced:GetAttribute("NpcTitleKey")==nil)
end
textView.Unbind()
assert(not gui.Parent and not gui.Enabled and caption.Text=="")
return true
`;
const vm=await LuauState.createAsync();
try {
 const source=overhead+'\nlocal wireSpawns='+lua(fixture.spawns)+'\nlocal wireCatalog='+lua(fixture.roles)
     +'\nlocal wireLocale='+lua(fixture.locale)+'\nlocal checks='+lua(first)+'\nlocal isRealFixture='+Boolean(testRoot)
     +'\nlocal wireScenario='+lua(scenario)+'\n'+bootstrap+runtime+cases;
 try {assert.deepEqual(await vm.loadstring(source,'npc-placed-role',true)(),[true]);}
 catch(e) {
    const n=Number(String(e).match(/:(\d+):/)?.[1]);
    if(n) console.error(source.split('\n').slice(n-2,n+1));
    throw e;
 }
 console.log('PASS: '+(testRoot?'actual Control Center role projection, ':'')+(scenario==='assigned'
     ? 'same-asset placement roles, translations/English fallback, gray title/no gap, pooled billboard, original service/no cloned or recreated action.'
     : scenario+' placement role/behavior isolation, no ghost presentation or shop.'));
} finally {vm.destroy();}
