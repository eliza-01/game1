// Actual Bow release/attack entry points, shared rules and inventory, using Luau engine doubles.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url), read=p=>readFileSync(new URL(p,root),'utf8');
const inventory='src/server/inventory/', combat='src/server/combat/', shared='src/shared/combat/';
const source={
    UpgradePolicy:'src/shared/weapon/UpgradePolicy.luau',WeaponUpgradeTransaction:inventory+'WeaponUpgradeTransaction.luau',
    HeldEquipmentPolicy:'src/shared/weapon/HeldEquipmentPolicy.luau', WeaponAmmo:shared+'WeaponAmmo.luau', BowRangeGeometry:shared+'BowRangeGeometry.luau',
    BowContactPolicy:shared+'BowContactPolicy.luau', BowProjectileConfig:shared+'BowProjectileConfig.luau',
    AttackSessionStore:combat+'AttackSessionStore.luau', BowAmmoService:combat+'BowAmmoService.luau',
    BowHitscanService:combat+'BowHitscanService.luau', CombatFeedbackService:combat+'CombatFeedbackService.luau',
    ItemInventoryService:inventory+'ItemInventoryService.luau', ItemStackInventory:inventory+'ItemStackInventory.luau',
    OwnedInventorySession:inventory+'OwnedInventorySession.luau', RewardReceipts:inventory+'RewardReceipts.luau',
    ProfileInventoryState:inventory+'ProfileInventoryState.luau',
    OwnershipKind:'src/shared/items/OwnershipKind.luau', ItemCatalog:'src/shared/items/ItemCatalog.luau',
    BowTestAmmo:'src/server/dev/BowTestAmmo.luau', DevInventoryConfig:'src/shared/inventory/DevInventoryConfig.luau',
    GameOptions:'src/shared/GameOptions.luau', GameOptionsRegistry:'src/shared/GameOptionsRegistry.luau',
    ServerEventOrder:'src/server/ServerEventOrder.luau', LanguageContract:'src/shared/localization/LanguageContract.luau',
    GameTextCatalog:'src/shared/localization/GameTextCatalog.luau',
    BowAmmoClient:'src/client/combat/BowAmmoClient.luau',
    BowShotVisualController:'src/client/combat/BowShotVisualController.luau',
};
const attack=read(combat+'AttackService.luau');
const a=attack.indexOf('local function validBowRelease('), b=attack.indexOf('-- This event carries AIM ONLY',a);
const start=attack.indexOf('function AttackService.Start()');
assert.ok(a>=0&&b>a&&start>b);
const client=read('src/client/combat/AttackController.luau');
const gate=client.slice(client.indexOf('local function blockedByAmmo('),client.indexOf('function AttackController.AutomaticAttackChanged'));
assert.ok(gate.includes('repeatInput.Clear()')&&gate.includes('BowAmmo.Notice(reason)'));
const manual=client.slice(client.indexOf('    attemptAttack = function(automatic: boolean?)'),client.indexOf('local action = animationController.PlayAction("attack")'));
assert.ok(manual.includes('blockedByAmmo(character)'));
const update=client.slice(client.indexOf('local function updateAutomatic('),client.indexOf('function AttackController.Start'));
assert.ok(update.includes('blockedByAmmo(character)')&&update.indexOf('blockedByAmmo(character)')<update.indexOf('approach.Update'));
const items=JSON.parse(read('assets/manifests/items.json')).items;
const asLua=v=>v===null?'nil':typeof v==='string'?JSON.stringify(v):typeof v!=='object'?String(v):
  Array.isArray(v)?'{'+v.map(asLua).join(',')+'}':'{'+Object.entries(v).map(([k,x])=>'['+asLua(k)+']='+asLua(x)).join(',')+'}';
const fixture=read('system/verify/bow_ammo_runtime.luau');
const injected=fixture.replace('-- AMMO_MODULES',()=>Object.entries(source).map(([name,path])=>'modules.'+name+'=function()\nlocal script=node("'+name+'"); script.Parent=node("folder"); script.Parent.Parent=node("server")\n'+read(path)+'\nend').join('\n'))
    .replace('-- AMMO_ATTACK',()=>attack.slice(a,b)+'\n'+attack.slice(start))
    .replace('-- AMMO_CLIENT_GATE',()=>gate+update+'\n'+manual+'\nactionFrames += 1\nend');
const vm=await LuauState.createAsync({print:console.log,warn:console.warn});
try {
    for(const text of [attack,client,...Object.values(source).map(read)]) vm.loadstring(text,'production syntax',true);
    await vm.loadstring('local itemTemplates='+asLua(items)+'\n'+injected,'bow-ammo production routes',true)();
} finally { vm.destroy(); }
