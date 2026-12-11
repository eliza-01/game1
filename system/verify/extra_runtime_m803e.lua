-- Execute actual solid appearance and manifest validation modules on engine doubles.
table.freeze = function(t) return t end
Enum = {Material={Ice={Name='Ice'}, Wood={Name='Wood'}}}
Color3 = {new=function(r,g,b) return {R=r,G=g,B=b} end}
Content = {none={}}
local ExtraSolid=(function()
-- EXTRA_MODULE
end)()
local Policy = {ValidHysteresis=function() return true end, WithHysteresis=function(x) return x end, Valid=function() return true end}
local EffectPolicy={Valid=function() return true end}
local CharacterPolicy={Valid=function() return true end}
local Contract=(function()
-- MANIFEST_MODULE
end)()
local function style(material)
    return {material=material,color={.3,.5,.7},materialVariant='',transparency=.2,reflectance=.1,doubleSided=true,castShadow=false}
end
local profile={parts={left=style('Ice'),right=style('Wood')}}
local components={{name='left'},{name='right'}}
assert(ExtraSolid.Validate(profile,components))
assert(not ExtraSolid.Validate(profile,{{name='left'}}))
assert(not ExtraSolid.Validate({uniform=style('unknown')}))
local function mapper(mesh,names)
    local name=mesh.Name:gsub('_lod[12]$','')
    return names[name] and name or nil
end
local left={Name='left_lod1'}; local right={Name='right_lod1'}
assert(ExtraSolid.CanReduce(profile,{parts={{source=left},{source=right}}},mapper))
assert(not ExtraSolid.CanReduce(profile,{parts={{source=left}}},mapper))
assert(not ExtraSolid.CanReduce(profile,{parts={{source=left},{source=left}}},mapper))
assert(ExtraSolid.CanReduce({uniform=style('Ice')},nil,mapper))
local surface={IsA=function(_,kind) return kind=='SurfaceAppearance' end,Destroy=function(self) self.destroyed=true end}
left.GetChildren=function() return {surface} end
ExtraSolid.Apply(left,ExtraSolid.Resolve(profile,left,true,mapper))
assert(left.Material==Enum.Material.Ice and left.TextureContent==Content.none and surface.destroyed)
assert(left.Color.R==.3 and left.Transparency==.2 and left.Reflectance==.1 and left.DoubleSided and not left.CastShadow)
left.TextureID=''; left.FindFirstChildOfClass=function() return nil end
local captured=ExtraSolid.Capture({[left]=0}); assert(captured.uniform.material=='Ice')
left.TextureID='rbxassetid://123'; assert(ExtraSolid.Capture({[left]=0})==nil)
local registry={assets={fence={status='PUBLISHED',modelAssetId='1'}}}
local row={id='1',slug='fence',pivot={0,0,0,1,0,0,0,1,0,0,0,1},cframe={0,0,0,1,0,0,0,1,0,0,0,1},size={1,1,1},extraSolid={uniform=style('Ice')}}
local manifest={kind=Contract.Kind,schemaVersion=4,publishAllowed=false,placements={row},targets={'fence'},modes={fence='full'},assetDistances={fence={}},hysteresis=0,residentExtras={{id='2',slug='fence'}}}
assert(Contract.Validate(manifest,registry)); manifest.residentExtras[1].id='1'; assert(not Contract.Validate(manifest,registry))
manifest.residentExtras[1].id='2'; row.extraSolid.uniform.color[1]=2; assert(not Contract.Validate(manifest,registry))
manifest.placements={}; manifest.targets={}; manifest.modes={}; manifest.assetDistances={}; assert(Contract.Validate(manifest,registry))
print('Extra actual module: solid style, named coverage, fallback, resident manifest, identity PASS')
