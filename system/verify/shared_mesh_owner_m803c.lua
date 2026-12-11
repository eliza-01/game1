-- Execute the actual shared-owner policy and actual whole-inventory comparator
-- with Roblox instance doubles. No Luau syntax translation beyond signature.
local function source(path)
    local f=assert(io.open(path,'r')); local s=f:read('*a'); f:close(); return s
end
local base='system/studio-plugin/modules/'
local historySource=source(base..'StudioPublishedMeshHistory.luau')
local compare=assert(historySource:match('function Inventory%.MatchesInventory%b(): boolean(.-)\nend'))
local History={Describe=function(_,root) return {meshes=root.meshes} end,
    MatchesRetiredStaticInventory=function() return false end}
assert(load('return function(Inventory) function Inventory.MatchesInventory(placed,inventory)'..compare..'\nend end'))()(History)
local policy=source(base..'StudioLocationPublishedGeometry.luau')
local fn=assert(policy:match('(function Published%.ResolveSharedOwner%b().-\nend)'))
local Published={}
assert(load('return function(Published,History) '..fn..'\nend'))()(Published,History)
local function version(id, name)
    return {modelAssetId=id,meshes={{meshId='76374875430563',count=1,visualNames={name}}}}
end
local a={slug='christmas_tree_01',aliases={'christmas_tree'},models={version('134562114875868','christmas_tree_01')}}
local b={slug='christmas_tree_03',models={version('72595773338149','christmas_tree_03')}}
local function root(slug,modelId,placementId,meshes)
    local attrs={Game1DecoAssetSlug=slug,Game1DecoPublishedModelAssetId=modelId,Game1DecoInstanceId=placementId}
    return {meshes=meshes or b.models[1].meshes,GetAttribute=function(_,k) return attrs[k] end}
end
local function resolve(r,owners) return Published.ResolveSharedOwner(r,owners or {a,b}) end
assert(resolve(root(b.slug,b.models[1].modelAssetId,'id3'))==b)
assert(resolve(root(a.slug,a.models[1].modelAssetId,'id1'))==a)
assert(resolve(root(b.slug,b.models[1].modelAssetId,'id3'),{b,a})==b)
assert(resolve(root('christmas_tree',a.models[1].modelAssetId,'id1'))==a)
assert(resolve(root(a.slug,b.models[1].modelAssetId,'id3'))==nil)
assert(resolve(root(b.slug,a.models[1].modelAssetId,'id3'))==nil)
assert(resolve(root(b.slug,nil,'id3'))==nil)
assert(resolve(root(nil,b.models[1].modelAssetId,'id3'))==nil)
assert(resolve(root(b.slug,b.models[1].modelAssetId,nil))==nil)
assert(resolve(root(b.slug,b.models[1].modelAssetId,'id3',{{meshId='76374875430563',count=2}}))==nil)
assert(resolve(root(b.slug,b.models[1].modelAssetId,'id3',{{meshId='123',count=1}}))==nil)
local duplicate={slug='other',models={b.models[1]}}
assert(resolve(root(b.slug,b.models[1].modelAssetId,'id3'),{a,b,duplicate})==nil)
print('M803c: 12 shared publication identity cases PASS (Lua doubles)')
