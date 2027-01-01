import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const file=p=>readFileSync(new URL('../../'+p,import.meta.url),'utf8');
const source=file('src/client/audio/PortalSound.luau');
const fixture=String.raw`
local hero={}
local other={}
local callback,warmed,played=nil,0,0
local player={Character=hero}
local event={IsA=function(_,kind) return kind=="RemoteEvent" end,
  OnClientEvent={Connect=function(_,fn) assert(not callback);callback=fn end}}
local function reference(name)
    return {Name=name,WaitForChild=function(_,key) if key=="CharacterCameraAlignV1" then return event end;return reference(key) end}
end
local game={GetService=function(_,key) if key=="Players" then return {LocalPlayer=player} end;return reference(key) end}
local script={Parent=reference("audio")}
local task={spawn=function(fn) fn() end}
local cue={event="portal"}
local deps={SoundEnvironmentData={cues=if bound then {portal=cue} else {},progression=if bound then {portal="portal"} else nil},
 CharacterCameraHeading={RemoteName="CharacterCameraAlignV1"},
 SoundEngine={Priority={Interface=3},WarmCues=function(cues,priority) assert(cues[1]==cue and priority==3);warmed+=1 end,
 PlayLocal=function(c,channel,priority) assert(c==cue and channel=="Interface" and priority==3);played+=1 end}}
local function require(ref) assert(ref.Name~="SoundEngine" or bound);return assert(deps[ref.Name],ref.Name) end
`;
const exercise=String.raw`
Sound.Start();Sound.Start()
if bound then
 assert(warmed==1 and callback)
 callback(other,nil,"portal");callback(hero,nil,nil);callback(hero,nil,"home");callback(hero,nil,"");assert(played==0)
 callback(hero,nil,"portal");assert(played==1)
 player.Character=other;callback(hero,nil,"portal");assert(played==1)
 callback(other,nil,"portal");assert(played==2)
else assert(warmed==0 and not callback and played==0) end
return true
`;
const vm=await LuauState.createAsync();
try{
 for(const bound of [false,true])assert.deepEqual(await vm.loadstring('local bound='+bound+'\n'+fixture+'\nlocal Sound=(function()\n'+source+'\nend)()\n'+exercise,'portal sound',true)(),[true]);
 for(const p of ['src/server/world/VillagePortalService.luau','src/server/character/CharacterWorldTransfer.luau','src/server/character/CharacterCameraSync.luau','src/shared/character/CharacterCameraHeading.luau','src/client/init.client.luau'])vm.loadstring(file(p),p,true);
 const server=file('src/server/world/VillagePortalService.luau');
 assert.match(server,/if frame then[\s\S]*?Transfer\.Apply\(player, character, root, frame, "portal"\)/);
 assert.match(file('src/server/character/CharacterWorldTransfer.luau'),/character:PivotTo\(targetFrame\)[\s\S]*?CameraSync\.Align\(player, character, targetFrame, reason\)/);
 assert.match(file('src/server/character/CharacterCameraSync.luau'),/event:FireClient\(player, character, targetFrame\.LookVector, reason\)/);
 console.log('PASS: portal cue warm once, committed owner traversal only, unbound silent, no extra remote');
}finally{vm.destroy()}
