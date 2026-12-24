// Real optional owner cue resolver: every combination of bindings, warming and routing.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const source=readFileSync(new URL('../../src/client/audio/WeaponUpgradeSound.luau',import.meta.url),'utf8');
const fixture=String.raw`
local function reference(name)
    return {Name=name,WaitForChild=function(_,key)return reference(key)end}
end
local game={GetService=function(_,name)return reference(name)end}
local script={Parent=reference("audio")}
local a,b={event="upgrade_success"},{event="upgrade_fail"}
local warmed,played={},{}
local progression,cues={},{}
if withSuccess then progression.upgrade_success="success";cues.success=a end
if withFailure then progression.upgrade_fail="failure";cues.failure=b end
local deps={
    SoundEnvironmentData={progression=if next(progression) then progression else nil,cues=cues},
    SoundEngine={
        Priority={Interface=3},
        WarmCues=function(list,priority)
            assert(priority==3)
            for _,cue in ipairs(list)do table.insert(warmed,cue.event)end
        end,
        PlayLocal=function(cue,channel,priority)
            assert(channel=="Interface" and priority==3)
            table.insert(played,cue.event)
        end
    },
}
local function require(ref)
    assert(ref.Name~="SoundEngine" or withSuccess or withFailure,"unset results must not initialize audio")
    return assert(deps[ref.Name],ref.Name)
end
`;
const exercise=String.raw`
Sound.Warm()
assert(#warmed==(if withSuccess then 1 else 0)+(if withFailure then 1 else 0))
Sound.Play("cancel");Sound.Play(nil);Sound.Play("error")
assert(#played==0)
Sound.Play("success")
assert(#played==(if withSuccess then 1 else 0))
if withSuccess then assert(played[1]=="upgrade_success")end
Sound.Play("fail")
assert(#played==(if withSuccess then 1 else 0)+(if withFailure then 1 else 0))
if withFailure then assert(played[#played]=="upgrade_fail")end
return true
`;
const vm=await LuauState.createAsync();
try {
    for(const a of [false,true])for(const b of [false,true]){
        const chunk='local withSuccess='+a+';local withFailure='+b+'\n'+fixture+
            '\nlocal Sound=(function()\n'+source+'\nend)()\n'+exercise;
        assert.deepEqual(await vm.loadstring(chunk,'upgrade-result-sound',true)(),[true]);
    }
    console.log('PASS: independently warm/play success and fail using the Interface channel; no audio initialization when both unbound.');
} finally {vm.destroy();}
