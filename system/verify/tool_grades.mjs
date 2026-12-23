import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import('luau-web');
const model=JSON.parse(readFileSync('src/shared/balance/ToolProfileData.model.json','utf8'));
const rows=JSON.parse(model.properties.Value).profiles;
const grade=readFileSync('src/shared/balance/EquipmentGrade.luau','utf8');
const profiles=readFileSync('src/shared/balance/ToolProfiles.luau','utf8');
const balance=readFileSync('system/control-center/static/game-balance.js','utf8');
const gradeLine=balance.split('\n').filter(l=>l.includes('const gradeNames=')||l.includes('window.game1EquipmentGrade=')).join('\n');
const f=new Function('window',gradeLine+';return window.game1EquipmentGrade')({});
const vm=await LuauState.createAsync();
try{
 const expected={1:'Newbie',5:'Newbie',10:'D',15:'D',20:'C',25:'C',30:'B',35:'B',40:'A',45:'A',50:'S',55:'S+',60:'SS',65:'SS+',70:'SSS',75:'SSS+'};
 for(const [k,v] of Object.entries(expected))assert.equal(f(+k).name,v);
 const luaRows='{'+rows.map(r=>'{id='+JSON.stringify(r.id)+',type='+JSON.stringify(r.type)+',level='+r.level+'}').join(',')+'}';
 const luaExpected='{'+Object.entries(expected).map(([k,v])=>'['+k+']='+JSON.stringify(v)).join(',')+'}';
 const code='local function gradeModule()\n'+grade+'\nend\nlocal G=gradeModule();local data={schemaVersion=1,profiles='+luaRows+'};local service={JSONDecode=function()return data end};local game={GetService=function()return service end};local ref={WaitForChild=function(_,name)return {Value=""}end};local script={Parent=ref};local require=function()return G end;local function tools()\n'+profiles+'\nend\nlocal T=tools(); for level,name in '+luaExpected+' do assert(G.ForLevel(level)==name) end;for _,p in data.profiles do local r=T.Get(p.id);assert(r.type=="fishing_rod" and r.grade==G.ForLevel(p.level) and r.damage==nil) end;return true';
 assert.deepEqual(await vm.loadstring(code,'grades-tools',true)(),[true]);console.log('PASS: Luau and browser grade rules agree; 11 typed fishing tool profiles');
}finally{vm.destroy()};
