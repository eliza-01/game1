-- Execute the actual service and shared UI binding. Roblox API doubles only;
-- native replication, input and rendering remain owner acceptance.
local function read(path)
 local f=assert(io.open(path));local s=f:read('*a');f:close();return s
end
local function signal()
 local s={handlers={}}
 function s:Connect(fn)self.handlers[#self.handlers+1]=fn;return {Disconnect=function()end} end
 function s:fire(...)for _,fn in ipairs(self.handlers)do fn(...)end end
 return s
end
local function folder(t,kind)
 t.WaitForChild=function(self,k)return assert(self[k],k)end
 t.FindFirstChild=function(self,k)return self[k]end
 t.IsA=function(_,k)return k==kind end
 return t
end
local function attributed(t)
 t.attrs={}
 function t:GetAttribute(k)return self.attrs[k]end
 function t:SetAttribute(k,v)self.attrs[k]=v end
 return t
end
local remotes=folder({},'Folder')
for _,k in ipairs({'GetTestLoadoutCatalog','ApplyTestLoadout','SetTestAttackRadius','SetTestAttackArc'})do remotes[k]=folder({},'RemoteFunction')end
local config={Range=7,MaxAimDistance=420,MeleeDefaultArcAngle=108}
local access={ServerEnabled=function()return true end,ServerAllowed=function(p)return p.allowed end}
local registry={studioAdminArchetypeId='human',defaultArchetypeId='human'}
local weapons={axe={slug='axe',nameEn='Axe',weaponType='axe',attackRadiusStuds=7,meleeArcAngleDegrees=108},sword={slug='sword',nameEn='Sword',weaponType='sword',attackRadiusStuds=6,meleeArcAngleDegrees=75},bow={slug='bow',nameEn='Bow',weaponType='bow',attackRadiusStuds=80,meleeArcAngleDegrees=108}}
local function equip(c,slug)
 local w=weapons[slug]
 c:SetAttribute('EquippedWeaponSlug',slug);c:SetAttribute('EquippedWeaponType',w and w.weaponType or 'hands')
 c:SetAttribute('AttackRadius',w and w.attackRadiusStuds or config.Range)
 c:SetAttribute('MeleeArcAngle',w and w.meleeArcAngleDegrees or config.MeleeDefaultArcAngle)
 return true
end
local weaponService={ListAvailable=function()return {weapons.axe,weapons.sword,weapons.bow}end,GetAvailable=function(slug)return weapons[slug]end,Equip=equip,Unequip=function(c)equip(c,'')end}
local function respawn(p,archetype)
 local c=attributed({});c:SetAttribute('CharacterArchetype',archetype);equip(c,'');p.Character=c
 p.CharacterAdded:fire(c);return c
end
local charService={ListAvailable=function()return {{id='human',race='human',gender='female'}}end,IsAvailable=function(id)return id=='human'end,Respawn=respawn}
local player=attributed({allowed=true,CharacterAdded=signal()})
local players={PlayerAdded=signal(),GetPlayers=function()return {player}end};player.Parent=players
local services={Players=players,RunService={IsStudio=function()return true end},ReplicatedStorage=folder{Game1Remotes=remotes,Game1Shared=folder{dev=folder{PublishedDebugAccess=access},character=folder{CharacterRegistry=registry},combat=folder{AttackConfig=config}}}}
game={GetService=function(_,k)return assert(services[k],k)end};script={Parent=folder{BowTestAmmo={BindLoadout=function()end},Parent=folder{character=folder{CharacterService=charService},weapon=folder{WeaponEquipService=weaponService},inventory=folder{StudioEconomyMode={Enabled=false,SessionOwned=false},OwnedInventorySession={}}}}}
require=function(v)return v end;table.freeze=function(t)return t end;math.clamp=function(x,a,b)return math.max(a,math.min(b,x))end
local pending={};task={defer=function(fn)pending[#pending+1]=fn end};warn=function(s)error(s)end
local function flush()local q=pending;pending={};for _,fn in ipairs(q)do fn()end end
local source=read('src/server/dev/TestLoadoutService.luau')
for _,kind in ipairs({'Folder','RemoteFunction','Instance','Player','Model','string','number','any'})do source=source:gsub(': '..kind..'%??','')end
source=source:gsub('label %.%.=','label = label ..')
source=source:gsub('%(if RunService:IsStudio%(%) then CharacterRegistry.studioAdminArchetypeId or CharacterRegistry.defaultArchetypeId else CharacterRegistry.defaultArchetypeId%)','(RunService:IsStudio() and (CharacterRegistry.studioAdminArchetypeId or CharacterRegistry.defaultArchetypeId) or CharacterRegistry.defaultArchetypeId)')
source=source:gsub('if character then%s+tostring%(character:GetAttribute%("EquippedWeaponSlug"%) or ""%)%s+else tostring%(player:GetAttribute%("SelectedWeaponSlug"%) or ""%)','character and tostring(character:GetAttribute("EquippedWeaponSlug") or "") or tostring(player:GetAttribute("SelectedWeaponSlug") or "")')
source=source:gsub('if character then tostring%(character:GetAttribute%("CharacterArchetype"%) or selectedArchetype%) else selectedArchetype','character and tostring(character:GetAttribute("CharacterArchetype") or selectedArchetype) or selectedArchetype')
assert(load(source,'TestLoadoutService'))().Start()
local catalog=remotes.GetTestLoadoutCatalog.OnServerInvoke
local apply=remotes.ApplyTestLoadout.OnServerInvoke
local setRadius=remotes.SetTestAttackRadius.OnServerInvoke
local setArc=remotes.SetTestAttackArc.OnServerInvoke
assert(catalog(player).weapons[1].meleeArcAngleDegrees==108)
assert(not setArc(player,30,nil,'').ok)
assert(apply(player,'human','axe').meleeArcAngleDegrees==108);flush()
local function arc(value)return setArc(player,value,player.Character,player.Character:GetAttribute('EquippedWeaponSlug'))end
local function actual()return player.Character:GetAttribute('MeleeArcAngle')end
assert(arc(120).meleeArcAngleDegrees==120 and actual()==120)
assert(catalog(player).actualMeleeArcAngleDegrees==120)
assert(arc(0).meleeArcAngleDegrees==1 and arc(999).meleeArcAngleDegrees==360)
for _,bad in ipairs({'foo',math.huge,-math.huge,0/0,{}})do assert(not arc(bad).ok and actual()==360)end
assert(arc('default').meleeArcAngleDegrees==108 and not arc('default').overridden)
assert(setRadius(player,9.5).attackRadiusStuds==9.5 and actual()==108)
assert(arc(45).ok and player.Character:GetAttribute('AttackRadius')==9.5)
local old=player.Character
assert(apply(player,'human','sword').meleeArcAngleDegrees==75);flush()
assert(actual()==75 and player.Character:GetAttribute('AttackRadius')==9.5)
assert(not setArc(player,20,old,'axe').ok and not setArc(player,20,player.Character,'axe').ok and actual()==75)
assert(arc(130).ok);equip(player.Character,'bow');assert(actual()==108)
assert(arc('default').meleeArcAngleDegrees==108)
player.allowed=false;assert(not arc(20).ok and actual()==108);player.allowed=true
player:SetAttribute('Game1GameplayTestActive',true);assert(not arc(20).ok and not setRadius(player,8).ok);player:SetAttribute('Game1GameplayTestActive',nil)
assert(apply(player,'human','').meleeArcAngleDegrees==108);flush()
assert(arc(60).ok);respawn(player,'human');flush();assert(actual()==108)
assert(setRadius(player,'default').attackRadiusStuds==7 and player:GetAttribute('Game1TestAttackRadiusOverride')==nil)
assert(weapons.axe.meleeArcAngleDegrees==108 and weapons.sword.meleeArcAngleDegrees==75)
-- Actual UI input binding: shared radius and arc controls, wired to the actual
-- mock server RemoteFunctions above, not a second implementation of input.
local ui=read('src/client/dev/TestLoadoutController.luau')
local binding=assert(ui:match('(local function bindGeometryInput%b()%s*.-\n        end)\n        local function currentRadius'))
binding=binding:gsub(': any','')
local statuses={};local colors={accent=1,error=2}
local env=setmetatable({player=player,COLORS=colors,setStatus=function(msg,color)statuses[#statuses+1]={msg,color}end,formatStuds=function(n)return tostring(n)end},{__index=_G})
local bind=assert(load(binding..'\nreturn bindGeometryInput','UI binding','t',env))()
local function controls()
 return {Text='',Focused=signal(),FocusLost=signal()}, {Activated=signal()}, {Activated=signal()}, {Activated=signal()}
end
local box,minus,plus,reset=controls()
local sync=bind(box,minus,plus,reset,'Arc',5,actual,function(value,char,slug)return setArc(player,value,char,slug)end,'meleeArcAngleDegrees')
sync();assert(tonumber(box.Text)==108)
plus.Activated:fire();assert(actual()==113 and tonumber(box.Text)==113)
minus.Activated:fire();assert(actual()==108)
box.Focused:fire();box.Text='143.5';box.FocusLost:fire();assert(actual()==143.5)
reset.Activated:fire();assert(actual()==108 and tonumber(box.Text)==108)
box.Focused:fire();box.Text='oops';box.FocusLost:fire();assert(actual()==108 and tonumber(box.Text)==108)
box.Focused:fire();box.Text='180';equip(player.Character,'sword');box.FocusLost:fire();assert(actual()==75 and tonumber(box.Text)==75)
local rbox,rminus,rplus,rreset=controls();local rsync=bind(rbox,rminus,rplus,rreset,'Radius',.5,function()return player.Character:GetAttribute('AttackRadius')end,function(value)return setRadius(player,value)end,'attackRadiusStuds')
rsync();rplus.Activated:fire();assert(player.Character:GetAttribute('AttackRadius')==6.5 and actual()==75);rreset.Activated:fire();assert(player.Character:GetAttribute('AttackRadius')==6)
print('M816 actual server + shared UI: catalog, apply, switch, respawn, scope, auth, finite/clamp, step, input, reset and radius independence PASS')
