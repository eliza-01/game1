-- Actual appearance policy with deterministic Roblox boundary doubles.
table.freeze=function(t)return t end
table.clear=function(t)for k in pairs(t) do t[k]=nil end end
local objects={}
local methods={}
function methods:IsA(c)return self.class==c end
function methods:FindFirstChild(n)for _,x in ipairs(objects) do if x.Parent==self and x.Name==n then return x end end end
function methods:FindFirstChildOfClass(c)for _,x in ipairs(objects) do if x.Parent==self and x.class==c then return x end end end
function methods:GetDescendants()local out={} for _,x in ipairs(objects) do local p=x.Parent while p do if p==self then table.insert(out,x);break end;p=p.Parent end end return out end
function methods:SetAttribute(k,v)self.attrs[k]=v end
function methods:GetAttribute(k)return self.attrs[k] end
function methods:Destroy()for _,x in ipairs(self:GetDescendants())do x.Parent=nil end;self.Parent=nil end
Enum={ContentSourceType={None='None',Uri='Uri',Opaque='Opaque'}}
local function uri(id)return {SourceType='Uri',Uri='rbxassetid://'..id} end
Content={fromUri=function(u)return {SourceType='Uri',Uri=u} end}
Instance={new=function(c)local x=setmetatable({class=c,Name=c,attrs={},props={TextureContent={SourceType='None'}}},{__index=function(t,k)return methods[k] or t.props[k] end,__newindex=function(t,k,v)if k=='TextureContent' and t.reject and v.SourceType=='Opaque' then error('assignment rejected') end;if k=='TextureID' then t.props.TextureContent={SourceType='Uri',Uri=v} end;t.props[k]=v end});table.insert(objects,x);return x end}
local function node(c,name,parent)local x=Instance.new(c);x.Name=name;x.Parent=parent;return x end
local RS=node('Folder','RS');local world=node('Folder','World')
game={GetService=function()return RS end}; local jobs={};task={defer=function(f)table.insert(jobs,f)end}
local function drain()while #jobs>0 do table.remove(jobs,1)() end end
warn=function(...)end
local source={assetId='456',sha256='hash',revision=1}
local function recipe(adjusted,id)return {source=id and {assetId=id,sha256='hash',revision=1} or source,parameters={hue=40},adjusted=adjusted} end
local function profile(slug,tier,enabled,adjusted)return {variantId=slug..'_'..tier,revision=1,modelAssetId='123',enabled=enabled,processorVersion='tint-lab-v4-exact',atlases={body=recipe(adjusted)}} end
local Registry={profiles={}}
for _,slug in ipairs({'wolf','pbr','fail','stale','budget'})do Registry.profiles[slug]={common=profile(slug,'common',true,true)} end
Registry.profiles.wolf.rare=profile('wolf','rare',true,true)
Registry.profiles.wolf.uncommon=profile('wolf','uncommon',false,true)
Registry.profiles.wolf.mystic=profile('wolf','mystic',true,false)
Registry.profiles.budget.common.atlases.body=recipe(true,'999')
local attempts,generated=0,0;local cache={}
local Cache={Prepare=function(s,v,p)attempts=attempts+1; if s.assetId=='999' then return nil,'budget' end;local key=s.assetId..p.hue;if not cache[key] then generated=generated+1;cache[key]={SourceType='Opaque',key=key} end;return cache[key],'HIT',key end}
script={Parent={WaitForChild=function(_,n)return n end}}
require=function(n)return n=='MonsterTintRegistry' and Registry or Cache end
local R=assert(loadfile(arg[1]))()
local function definition(slug,id)return {slug=slug,status='PUBLISHED',modelAssetId='123',textures={body={assetId=id or '456',sha256='hash'}}} end
local function rig(parent,id,extra)local visual=node('Model','ImportedRig',parent);local m=node('MeshPart','Body',visual);m.TextureContent=uri(id or '456');if extra then local x=node('MeshPart','Other',visual);x.TextureContent=uri(id or '456');x.reject=true end;return visual,m end
local function template(id,pbr)local t=node('Model','Template',world);t:SetAttribute('Game1ModelAssetId','123');local _,m=rig(t,id);if pbr then local a=node('SurfaceAppearance','Surface',m);a.ColorMapContent=uri(id or '456') end;return t,m end
local function spawn(tier,slug,t,id,extra)local m=node('Model','Monster',world);local v,b=rig(m,id,extra);m:SetAttribute('MonsterRarity',tier or 'common');R.Register(m,v,definition(slug,id),t);return m,b,v end
local t,original=template();local a,ma,va=spawn(nil,'wolf',t);local b,mb=spawn(nil,'wolf',t)
assert(a:GetAttribute('MonsterTintState')=='PENDING' and #jobs==1 and attempts==0)
va:Destroy();local va2,ma2=rig(a);drain();assert(a:GetAttribute('MonsterTintState')=='READY' and b:GetAttribute('MonsterTintState')=='READY');assert(ma2.TextureContent==mb.TextureContent and ma2.TextureContent.SourceType=='Opaque');assert(original.TextureContent.SourceType=='Uri' and ma.TextureContent.SourceType=='Uri');assert(attempts==1 and generated==1)
va2:Destroy();local va3,ma3=rig(a);R.Attach(a,va3);assert(ma3.TextureContent==mb.TextureContent and attempts==1)
local shell=node('Model','Shell',world);shell:SetAttribute('MonsterRarity','common');R.Register(shell,nil,definition('wolf'),t);assert(shell:GetAttribute('MonsterTintState')=='READY');local sv,sm=rig(shell);R.Attach(shell,sv);assert(sm.TextureContent==mb.TextureContent)
local c,mc=spawn('rare','wolf',t);drain();assert(c:GetAttribute('MonsterRarity')=='rare' and mc.TextureContent==mb.TextureContent and generated==1 and attempts==2)
local root=RS:FindFirstChild('Game1MonsterTintContent');assert(root:FindFirstChild('wolf_common'):GetAttribute('A456')==root:FindFirstChild('wolf_rare'):GetAttribute('A456'))
for _,case in ipairs({{'uncommon','OFF'},{'mystic','SOURCE'},{'hero','FALLBACK'}})do local x,m=spawn(case[1],'wolf',t);assert(x:GetAttribute('MonsterTintState')==case[2] and m.TextureContent.SourceType=='Uri' and x:GetAttribute('MonsterRarity')==case[1])end;assert(attempts==2)
local pt=template(nil,true);local p,mp=spawn(nil,'pbr',pt);drain();assert(p:GetAttribute('MonsterTintState')=='FALLBACK' and mp.TextureContent.SourceType=='Uri' and attempts==2)
local f,mf=spawn(nil,'fail',t,nil,true);drain();assert(f:GetAttribute('MonsterTintState')=='FALLBACK' and mf.TextureContent.SourceType=='Uri' and generated==1)
local s,ms=spawn(nil,'stale',t,'999');assert(s:GetAttribute('MonsterTintState')=='FALLBACK' and ms.TextureContent.SourceType=='Uri')
local bt=template('999');local z,mz=spawn(nil,'budget',bt,'999');drain();assert(z:GetAttribute('MonsterTintState')=='FALLBACK' and mz.TextureContent.SourceType=='Uri')
-- Actual LOD function; same atlas only; restores source on fallback.
local lod=assert(loadfile(arg[2]))()(RS)
local lp=node('MeshPart','LOD',world);lp.TextureContent=uri('456');local rec={part=lp,asset={imageId='456'},kind='Monster',model=b};lod(rec);assert(lp.TextureContent==mb.TextureContent)
b:SetAttribute('MonsterTintState','FALLBACK');lod(rec);assert(lp.TextureContent.SourceType=='Uri')
b:SetAttribute('MonsterTintState','READY');rec.asset={imageId='999'};lp.TextureContent=uri('999');lod(rec);assert(lp.TextureContent.Uri=='rbxassetid://999')
local migrated=profile('renamed','uncommon',true,true)
migrated.variantId='renamed_hard' -- Opaque legacy identity; not a rarity lookup key.
Registry.profiles.renamed={uncommon=migrated}
local renamed,mr=spawn('uncommon','renamed',t);drain()
assert(renamed:GetAttribute('MonsterRarity')=='uncommon' and renamed:GetAttribute('MonsterTintProfile')=='renamed_hard')
assert(renamed:GetAttribute('MonsterTintState')=='READY' and mr.TextureContent==mb.TextureContent)
-- Physical rarity textures cannot touch the procedural cache in Atlas mode.
Registry.modes={wolf='atlas'}; Registry.atlasProfiles={wolf={rare=profile('wolf_atlas','rare',true,true)}}
Registry.atlasProfiles.wolf.rare.processorVersion='physical-atlas';Registry.atlasProfiles.wolf.rare.atlases.body.replacementAssetId='765'
local prior=attempts; local physical,pm=spawn('rare','wolf',t); assert(#jobs==0); drain()
assert(physical:GetAttribute('MonsterTintState')=='READY' and pm.TextureContent.Uri=='rbxassetid://765' and attempts==prior)
local spl=node('MeshPart','AtlasLOD',world);spl.TextureContent=uri('456');lod({part=spl,asset={imageId='456'},kind='Monster',model=physical});assert(spl.TextureContent.Uri=='rbxassetid://765')
local base,bm=spawn('common','wolf',t);drain();assert(base:GetAttribute('MonsterTintState')=='SOURCE' and attempts==prior and bm.TextureContent.Uri=='rbxassetid://456')
print('M791 actual policy: shared bake, repeated spawn, shell/reattach, rarity, OFF, neutral, stale, PBR, budget, rollback, LOD')

-- Explicit mixed mesh profiles work without a recipe or a new color atlas.
function methods:GetChildren()local out={} for _,x in ipairs(objects) do if x.Parent==self then table.insert(out,x) end end return out end
function methods:Clone()local x=Instance.new(self.class);x.Name=self.Name;for k,v in pairs(self.props) do x.props[k]=v end;return x end
Enum.Material={Rock='Rock',SmoothPlastic='SmoothPlastic',Plastic='Plastic'}
Enum.AlphaMode={Transparency='Transparency'}
Color3={fromHex=function(hex)return hex end}
Registry.meshProfiles={mixed={hero={modelAssetId='123',meshCount=3,meshes={
    Body={appearanceMode='material',visualMaterial='Rock',visualColor='#FFC183'},
    Leaves={appearanceMode='material_atlas',visualMaterial='SmoothPlastic',visualColor='#FF97F6',assetId='765',alphaEnabled=true,doubleSided=true}
}}}}
local mixedTemplate=template()
local donors=node('Folder','Game1RaritySurfaces',mixedTemplate)
local donor=node('SurfaceAppearance','Image765',donors);donor.ColorMapContent=uri('765');donor.AlphaMode='Transparency'
local mix=node('Model','Mixed',world);mix:SetAttribute('MonsterRarity','hero')
local vv,rootPart=rig(mix);rootPart.Material='Plastic';rootPart.Color='#FFFFFF';rootPart.TextureID='rbxassetid://456'
local leaves=node('MeshPart','Leaves',vv);local flower=node('MeshPart','Flower',vv);flower.Color='#AA00FF'
R.Register(mix,vv,definition('mixed'),mixedTemplate)
assert(mix:GetAttribute('MonsterTintState')=='MESH' and rootPart.Material=='Rock' and rootPart.Color=='#FFC183' and rootPart.TextureID=='')
assert(leaves.TextureID=='rbxassetid://765' and leaves.DoubleSided==true and leaves:FindFirstChildOfClass('SurfaceAppearance').Color=='#FF97F6')
assert(flower.Color=='#AA00FF' and donor.Parent==donors)
vv:Destroy();local v2,p2=rig(mix);local l2=node('MeshPart','Leaves',v2);R.Attach(mix,v2)
assert(p2.Material=='Rock' and l2.TextureID=='rbxassetid://765' and mix:GetAttribute('MonsterRarity')=='hero')
local source,p0=spawn('common','mixed',mixedTemplate);assert(p0.TextureContent.Uri=='rbxassetid://456')
print('Rarity mesh mixed material/atlas/alpha and rig reattach PASS')

Registry.meshProfiles.single={rare={modelAssetId='123',meshCount=1,meshes={Body={
    appearanceMode='material_atlas',visualMaterial='Rock',visualColor='#ABCDEF',assetId='765'
}}}}
local single,one=spawn('rare','single',t)
assert(single:GetAttribute('MonsterMeshLodSource')=='456' and one.TextureID=='rbxassetid://765')
local lodPart=node('MeshPart','SingleLOD',world);lodPart.TextureID='rbxassetid://456'
lod({part=lodPart,asset={imageId='456'},kind='Monster',model=single})
assert(lodPart.Material=='Rock' and lodPart.TextureID=='rbxassetid://765')
local mismatch=node('MeshPart','OtherLOD',world);mismatch.TextureID='rbxassetid://999'
lod({part=mismatch,asset={imageId='999'},kind='Monster',model=single})
assert(mismatch.TextureID=='rbxassetid://999')
print('Rarity mesh compatible single-mesh LOD PASS')
