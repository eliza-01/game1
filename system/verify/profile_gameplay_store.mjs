// Actual roster CAS and profile checkpoint fields, with a deterministic DataStore substitute.
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url), read=p=>readFileSync(new URL(p,root),'utf8');
const vm=await LuauState.createAsync({print:console.log,warn:console.warn});
try {
 const source=`
local function copy(t) if type(t)~="table" then return t end local o={} for k,v in pairs(t) do o[k]=copy(v) end return o end
local Players={};local serial=0;local values={}
local function CFrameValue(...) local v={...};return {kind="CFrame",components=v,GetComponents=function(self)return table.unpack(self.components)end}end
local CFrame={new=CFrameValue}
local function typeof(v)return if type(v)=="table" and v.kind then v.kind else type(v) end
local function node(name)return {Name=name,WaitForChild=function(_,n)return node(n)end}end
local db={GetAsync=function(_,key)return copy(values[key])end,UpdateAsync=function(_,key,fn)local nextValue=fn(copy(values[key]));if nextValue then values[key]=copy(nextValue)end;return copy(nextValue)end}
local game={GetService=function(_,n)return ({Players=Players,DataStoreService={GetDataStore=function()return db end},RunService={IsStudio=function()return false end},HttpService={GenerateGUID=function()serial+=1;return "rev"..serial end},ReplicatedStorage=node("RS")})[n]end}
local script={Parent=node("character")}
local Roster=(function()\n${read('src/server/character/CharacterProfileRoster.luau')}\nend)()
local function require(ref) if ref.Name=="CharacterProfileRoster" then return Roster end assert(ref.Name=="Balance");return {NormalizeGold=function(v)return v or 0 end,NormalizeXP=function(v)return v or 0 end,LevelForXP=function()return 1 end} end
local Store=(function()\n${read('src/server/character/CharacterCreationProfileStore.luau')}\nend)()
local player={UserId=1,Parent=Players}
values.player_1={schemaVersion=2,revision="seed",selectedId="a",characters={{id="a",archetype="human_male",appearance={},xp=10,gold=7},{id="b",archetype="human_female",appearance={},xp=0,gold=0}}}
local a,persisted,usable=Store.Load(player);assert(a.id=="a" and persisted and usable)
a.gameplayInventory={schemaVersion=1,items={{slot=1,itemId=61,quantity=5},{slot=2,itemId=76,quantity=1,quality=3},{slot=3,itemId=5,quantity=1,upgradeRank=4,instanceId="00000000-0000-4000-8000-000000000001"}},equippedInstanceId="00000000-0000-4000-8000-000000000001"};a.gold=5
a.gameplayQuests={schemaVersion=1,rows={{id="quest_2",version=1,status="active",stage=1,stageId="step_1",count=1,itemCounts={},journalOrder=1}},order={"quest_2"}}
local position=CFrameValue(-5300,8,1800,1,0,0,0,1,0,0,0,1)
local root={CFrame=position,IsA=function(_,kind)return kind=="BasePart"end}
local actor={GetAttribute=function(_,n)return if n=="LifeState" then "Alive" elseif n=="Game1GameplayProfileId" then "a" else nil end,
 FindFirstChild=function(_,n)return if n=="RootCollider" then root else nil end}
assert(Store.CapturePosition(player,actor));assert(a.lastWorldCFrame[1]==-5300)
assert(Store.Flush(player,actor));local expected=copy(a)
local sameRevision=values.player_1.revision;assert(Store.Save(player));assert(values.player_1.revision==sameRevision)
Store.ForgetSession(player);local again=Store.Load(player);assert(Roster.Equal(again,expected));assert(Roster.Equal(Store.SpawnFrame(player).components,position.components))
assert(Store.Select(player,"b"));local b=Store.Get(player);assert(b.gold==0 and b.gameplayInventory==nil and b.gameplayQuests==nil)
b.gameplayInventory={schemaVersion=1,items={}};b.gameplayQuests={schemaVersion=1,rows={},order={}};assert(Store.Save(player))
Store.ForgetSession(player);assert(Store.Load(player).id=="b");assert(Store.Select(player,"a"));assert(Roster.Equal(Store.Get(player),expected))
print("profile storage: existing DataStore CAS round trip preserves per-character inventory, gold mirror, quest progress, GUID, quality, upgrade rank and biome spawn CFrame PASS")
`;
 await vm.loadstring(source,'profile store actual modules',true)();
} finally {vm.destroy();}
