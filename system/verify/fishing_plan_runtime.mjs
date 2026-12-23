import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {LuauState} from "luau-web";
const read=path=>readFileSync(new URL("../../"+path,import.meta.url),"utf8");
const vm=await LuauState.createAsync();
const registry=read("src/shared/character/CharacterAnimationRegistry.luau"),merge=read("src/shared/character/CharacterAnimationVariantMerge.luau"),plan=read("src/shared/fishing/FishingAnimationPlan.luau"),resolver=read("src/client/character/animation/AnimationResolver.luau");
try {
 const code=["local function reg()",registry,"end","local function merger()",merge,"end",String.raw`
local registry,merge=reg(),merger()
local ref={};function ref:WaitForChild(name) if name=="Game1Shared" or name=="character" or name=="dev" or name=="combat" then return self end;return name end
local script={Parent={Parent=ref}}
local game={GetService=function()return ref end}
local Random={new=function()return {NextNumber=function(_,a,b)return a end} end}
local function require(name)if name=="CharacterAnimationRegistry" then return registry elseif name=="CharacterAnimationVariantMerge" then return merge else return {} end end
local function planModule()`,plan,"end","local function resolverModule()",resolver,"end",String.raw`
local P,R=planModule(),resolverModule()
for _,gender in {"human_male","human_female"} do
 local actor={GetAttribute=function(_,key) if key=="CharacterArchetype" then return gender end end}
 local picked=assert(P.Create(actor,Random.new()))
 local descriptors=assert(P.Descriptors(actor));assert(#descriptors>=5)
 for _,slot in {"fly","wait","control","pull","end"} do
  local row=picked[slot];local client=assert(R.Resolve(actor,"fishing",nil,slot,row.variant))
  assert(row.durationMs==client.durationMs and row.durationMs>0 and client.looped==(slot=="wait"))
 end
end
assert(not P.Create({GetAttribute=function() return "unknown_rig" end},Random.new()))
return true`].join("\n");
 assert.deepEqual(await vm.loadstring(code,"live fishing animation plan",true)(),[true]);
 console.log("PASS: real published fishing timing and same server/client variant for both human profiles");
} finally {vm.destroy();}
