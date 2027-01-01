import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState} = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const root = new URL('../../', import.meta.url);
const file = p => readFileSync(new URL(p, root), 'utf8');
const vm = await LuauState.createAsync();
try {
  const policy=file('src/server/world/VillagePortalPolicy.luau');
  const service=file('src/server/world/VillagePortalService.luau');
  vm.loadstring(service,'portal service',true);
  assert.deepEqual(await vm.loadstring('local function loadPolicy()\n'+policy+'\nend\nlocal p=loadPolicy()\nassert(p.Contains({X=0,Y=-2.5,Z=0}))\nassert(p.Contains({X=3.75,Y=3.5,Z=2.5}))\nassert(not p.Contains({X=4,Y=0,Z=0}))\nassert(not p.Contains({X=0,Y=0,Z=3}))\nassert(not p.Contains({X=0,Y=4,Z=0}))\nassert(p.CooldownSeconds > p.SampleSeconds)\nreturn true','portal bounds',true)(),[true]);
  const catalog=file('src/server/bootstrap/ServiceCatalog.luau');
  assert.match(catalog,/name = "VillagePortalService".*dependsOn = \{"CharacterService"\}/);
  console.log('PASS: portal passage bounds, cooldown, startup wiring and Luau compilation');
} finally { vm.destroy(); }
