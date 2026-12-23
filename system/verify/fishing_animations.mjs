import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url), read=f=>readFileSync(new URL(f,root),'utf8');
const registry=readFileSync(process.argv[2],'utf8');
const merge=read('src/shared/character/CharacterAnimationVariantMerge.luau');
const resolver=read('src/client/character/animation/AnimationResolver.luau');
const stand=read('src/shared/character/CharacterStandAnimationCatalog.luau');
const vm=await LuauState.createAsync();
try{
 const code = [
 'local function registryModule()',registry,'end',
 'local function mergeModule()',merge,'end',
 'local registry,merge=registryModule(),mergeModule()',
 'local ref={} function ref:WaitForChild(name) if name=="Game1Shared" or name=="character" or name=="combat" or name=="dev" then return self end return name end',
 'local game={GetService=function() return ref end};local script={Parent=ref};local Random={new=function()return {}end}',
 'local function require(name) if name=="CharacterAnimationRegistry" then return registry elseif name=="CharacterAnimationVariantMerge" then return merge else return {} end end',
 'local function resolverModule()',resolver,'end',
 'local function standModule()',stand,'end',
 'local R,S=resolverModule(),standModule()',
 'for _,gender in {"human_male","human_female"} do',
 'local actor={GetAttribute=function(_,key) if key=="CharacterArchetype" then return gender end end}',
 'for _,slot in {"control","end","fly","pull","wait"} do',
 'local clip=R.Resolve(actor,"fishing",nil,slot,1);assert(clip and clip.clipId=="human_common__fishing__"..slot.."__01" and clip.looped==(slot=="wait"));assert(R.Resolve(actor,"base",nil,slot,1)==nil)',
 'end',
 'local candidates=S.List(registry,gender);assert(#candidates==5);for _,c in candidates do assert(c.label:match("^fishing/")) end',
 'assert(#R.ListForCharacter(actor)==0) -- Fishing is on-demand, not global locomotion prewarm.',
 'end return true'].join('\n');
 assert.deepEqual(await vm.loadstring(code,'fishing-registry',true)(),[true]);console.log('PASS: Fishing registry, Common priority, on-demand lookup and stand preview for both genders');
}finally{vm.destroy()}
