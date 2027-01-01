import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url),file=p=>readFileSync(new URL(p,root),'utf8');
const policy=file('src/server/world/EntrancePolicy.luau'),service=file('src/server/world/EntranceService.luau');
const vm=await LuauState.createAsync({print:console.log,warn:console.warn});
try {
  vm.loadstring(service,'EntranceService',true);
  const script=`
local P=(function() POLICY end)()
local function p(x,y,z)return {X=x,Y=y,Z=z}end
assert(P.Eligible(10,10) and not P.Eligible(9,10) and not P.Eligible(nil,1))
assert(P.CanEnter(p(0,0,2),10,10) and not P.CanEnter(p(0,0,2),9,10))
assert(P.CanEnter(p(0,0,-2),1,10),'outward travel unrestricted')
assert(P.CanEnter(p(0,0,1.1),1,10,true,2),'outbound body is not trapped as its center exits')
assert(not P.CanEnter(p(0,0,3),1,10,true,2),'pass expires beyond full-body clearance')
assert(P.CrossesInward(p(0,0,8),p(0,0,-9),10,8))
assert(not P.CrossesInward(p(0,0,-8),p(0,0,9),10,8))
assert(not P.CrossesInward(p(14,0,8),p(14,0,-8),10,8))
assert(not P.CrossesInward(p(0,11,8),p(0,11,-8),10,8))
assert(P.CrossesInward(p(15,0,15),p(-15,0,-15),10,8))
assert(math.abs(P.Duration(0,1,20,15)-20/15)<1e-8)
assert(math.abs(P.Duration(.5,0,20,15)-10/15)<1e-8)
return true
`.replace('POLICY',policy);
  assert.deepEqual(await vm.loadstring(script,'Entrance policy cases',true)(),[true]);
  const startup=file('src/server/bootstrap/ServiceCatalog.luau');
  assert.match(startup,/name = "EntranceService".*dependsOn = \{"CharacterService"\}/);
  const registry=file('src/shared/world/EntranceRegistry.luau');vm.loadstring(registry,'EntranceRegistry',true);
  console.log('PASS Entrances: Luau compile; level, directional crossing, exit clearance, speed and bootstrap');
}finally{vm.destroy()}
