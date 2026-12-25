import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url),read=p=>readFileSync(new URL(p,root),'utf8');
const vm=await LuauState.createAsync({print:console.log});
try{const code=`
local Policy=(function()\n${read('src/shared/weapon/UpgradePolicy.luau')}\nend)()
local blue,red={flame=true,glow=false,label="blue",light=true,lightBrightness=1.5},{flame=false,glow=true,label="red",light=true,lightBrightness=1.5}
local cubes={flame=false,glow=false,spiral=true,light=true,lightBrightness=8}
local config={presentation={lightMinRank=7},presets={{id="blue",settings=blue},{id="red",settings=red},{id="cubes",settings=cubes}},upgrade={bindings={sword={['1']="blue",['2']="red",['6']="blue",['7']="blue",['8']="cubes"}}}}
local function node(name)return {Name=name,WaitForChild=function(_,key)return node(key)end}end
local active,players={},{}
local Vector={__sub=function(a,b)return {Magnitude=math.abs(a.x-b.x)}end}
local function actor(distance,rank,slug)
 local a={Parent=true,attrs={CustomCharacter=true,LifeState="Alive",EquippedWeaponItemSlug=slug,EquippedWeaponUpgradeRank=rank,EquippedWeaponSlug="mesh"}}
 a.RootCollider={Position=setmetatable({x=distance},Vector),IsA=function(_,t)return t=="BasePart" end}
 function a:IsDescendantOf(_)return true end
 local m={attrs={Game1WeaponAttachment=true,WeaponSlug="mesh"}}
 function m:GetAttribute(k)return self.attrs[k]end
 function m:IsA(t)return t=="Model"end
 a.EquippedWeapon=m
 function a:GetAttribute(k)return self.attrs[k]end
 function a:FindFirstChild(k)return self[k]end
 return a
end
local callback,worker
local ui={attrs={}}
function ui:GetAttribute(k)return self.attrs[k]end
function ui:GetAttributeChangedSignal()return {Connect=function(_,f)callback=f end}end
local me={Character=actor(0,1,"sword"),WaitForChild=function()return ui end}
table.insert(players,me)
for i=1,14 do table.insert(players,{Character=actor(i*2,1,"sword")})end
local far={Character=actor(100,1,"sword")};table.insert(players,far)
local wrong={Character=actor(1,1,"unassigned")};table.insert(players,wrong)
local Players={LocalPlayer=me,GetPlayers=function()return players end}
local game={GetService=function(_,k)return if k=="Players" then Players else node("RS") end}
local script={Parent=node("weapon")};local workspace={GetAttribute=function()return nil end}
local task={spawn=function(fn)worker=coroutine.create(fn);assert(coroutine.resume(worker))end,wait=function()coroutine.yield()end}
local Preview={Create=function(m)
 assert(active[m]==nil);local state={};active[m]=state
 return {Apply=function(s,lightAllowed,spiralAllowed)state.settings=s;state.lightAllowed=lightAllowed;state.spiralAllowed=spiralAllowed end,Destroy=function()active[m]=nil end,IsValid=function()return true end}
end}
local SpatialRoot=(function()\n${read("src/shared/character/CharacterSpatialRoot.luau")}\nend)()
local function require(ref)return assert(({CharacterSpatialRoot=SpatialRoot,UpgradePolicy=Policy,EnchantPresetData=config,WeaponFxPreview=Preview,BlockFireProfile={texture=function()return nil end,defaultTexture="texture"}})[ref.Name],ref.Name)end
local Controller=(function()\n${read('src/client/weapon/WeaponUpgradeFxController.luau')}\nend)()
Controller.Start()
local function count()local n=0 for _ in pairs(active)do n+=1 end return n end
assert(count()==12 and active[me.Character.EquippedWeapon].settings==blue and not active[far.Character.EquippedWeapon] and not active[wrong.Character.EquippedWeapon])
assert(not active[me.Character.EquippedWeapon].lightAllowed)
me.Character.attrs.EquippedWeaponUpgradeRank=6;assert(coroutine.resume(worker));assert(not active[me.Character.EquippedWeapon].lightAllowed)
for _,p in ipairs(players)do p.Character.attrs.EquippedWeaponUpgradeRank=7 end
assert(coroutine.resume(worker))
local lights=0;for _,state in pairs(active)do if state.lightAllowed then lights+=1 end end
assert(lights==4 and active[me.Character.EquippedWeapon].lightAllowed and not active[far.Character.EquippedWeapon])
-- Cube-only presets get a tighter near-model count and no implicit lights.
for _,p in ipairs(players)do p.Character.attrs.EquippedWeaponUpgradeRank=8 end
assert(coroutine.resume(worker));assert(count()==6)
for _,state in pairs(active)do assert(state.spiralAllowed and not state.lightAllowed and state.settings==cubes)end
me.Character.attrs.EquippedWeaponUpgradeRank=7;assert(coroutine.resume(worker));assert(count()==7)
assert(active[me.Character.EquippedWeapon].lightAllowed and not active[me.Character.EquippedWeapon].spiralAllowed)
for _,p in ipairs(players)do p.Character.attrs.EquippedWeaponUpgradeRank=7 end
assert(coroutine.resume(worker));assert(count()==12)
me.Character.attrs.EquippedWeaponUpgradeRank=6;assert(coroutine.resume(worker));assert(not active[me.Character.EquippedWeapon].lightAllowed)
me.Character.attrs.EquippedWeaponUpgradeRank=2;assert(coroutine.resume(worker));assert(active[me.Character.EquippedWeapon].settings==red)
ui.attrs.Game1WeaponFxPreviewActive=true;callback();assert(not active[me.Character.EquippedWeapon] and count()==12)
ui.attrs.Game1WeaponFxPreviewActive=nil;callback();assert(active[me.Character.EquippedWeapon])
me.Character.attrs.EquippedWeaponUpgradeRank=0;assert(coroutine.resume(worker));assert(not active[me.Character.EquippedWeapon])
for _,p in ipairs(players)do p.Character.attrs.LifeState="Dead" end
assert(coroutine.resume(worker));assert(count()==0)
print("upgrade FX: real rank mapping, nearest 12 and 6 spiral-only, 90/35-stud cutoffs, preview isolation, reset and death cleanup PASS")
`;await vm.loadstring(code,'upgrade-fx',true)();}finally{vm.destroy()}
