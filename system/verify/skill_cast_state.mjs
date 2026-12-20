// Execute the actual cast state in an isolated Luau VM.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState} = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const root = new URL('../../', import.meta.url);
const module = readFileSync(new URL('src/server/character/SkillCastState.luau',root),'utf8');
const test = readFileSync(new URL('system/verify/skill_cast_state.luau',root),'utf8')
  .replace('local Cast = require("../../src/server/character/SkillCastState")','local Cast = loadCast()');
const vm = await LuauState.createAsync();
try {
  for (const file of ['SkillService','SkillCastMovement','CharacterDestinationClearance','CharacterWorldTransfer']) {
    vm.loadstring(readFileSync(new URL(`src/server/character/${file}.luau`,root),'utf8'),file,true);
  }
  assert.deepEqual(await vm.loadstring(`local function loadCast()\n${module}\nend\n${test}\nreturn true`,'skill-cast',true)(),[true]);
  console.log('PASS: skill cast state');
} finally { vm.destroy(); }
