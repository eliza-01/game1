-- M762: explicit DEV/Studio acceptance probe. No automatic execution or player RPC.
-- Test objects live outside monster populations and never change the source template.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Registry = require(Shared.monster.MonsterRegistry)
local Access = require(Shared.dev.PublishedDebugAccess)
local Cache = require(script.Parent.Parent.monster.MonsterEvolutionAtlasCache)
local AssetService = game:GetService("AssetService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Probe = {}
local NAME = "Game1EvolutionAtlasProbe"
local running = false
local recipe = table.freeze({hue=120,sat=1.3,val=1.1,bright=0,exposure=0,contrast=1,gamma=1,
    red=1,green=1,blue=1,black=0,white=1,opacity=1,gray=false,sepia=false,invert=false,poster=0,threshold=-1})

local function authorized()
    assert(RunService:IsServer() and RunService:IsRunning() and Access.ServerEnabled(), "Studio Play / debug-enabled DEV only")
end
local function contentOf(instance, property, legacy)
    local ok, content = pcall(function() return instance[property] end)
    if ok and content and content.SourceType~=Enum.ContentSourceType.None then return content end
    if legacy then
        local good, uri = pcall(function() return instance[legacy] end)
        if good and type(uri)=="string" and uri~="" then return Content.fromUri(uri) end
    end
    return nil
end
local function assetId(content)
    if not content or content.SourceType~=Enum.ContentSourceType.Uri then return nil end
    local uri = content.Uri
    return uri:match("^rbxassetid://(%d+)$") or uri:match("^https?://www%.roblox%.com/asset/%?id=(%d+)$")
end
local function selectMesh(slug, slot)
    local definition = assert(Registry.monsters[slug], "Unknown base monster")
    assert(definition.status=="PUBLISHED", "Base not published")
    local source = assert(definition.textures[slot], "Unknown atlas slot")
    local path = string.split(definition.serverStoragePath,".")
    assert(path[1]=="ServerStorage", "Invalid template path")
    local template = game:GetService("ServerStorage")
    for i=2,#path do template=assert(template:FindFirstChild(path[i]), "Template missing: "..path[i]) end
    for _, mesh in ipairs(template:GetDescendants()) do
        if mesh:IsA("MeshPart") then
            local sa = mesh:FindFirstChildOfClass("SurfaceAppearance")
            local content = if sa then contentOf(sa,"ColorMapContent","ColorMap") else contentOf(mesh,"TextureContent","TextureID")
            if assetId(content)==tostring(source.assetId) then
                return mesh, sa, {assetId=tostring(source.assetId),sha256=source.sha256,revision=0}
            end
        end
    end
    error("No mesh bound to this published atlas; sync base model first")
end
local function cloneMesh(mesh, folder, name, cf)
    local copy = assert(mesh:Clone(), "Mesh cannot be cloned")
    -- Keep skinning bones only; no authoring scripts, welds or other behavior.
    for _, child in ipairs(copy:GetChildren()) do if not child:IsA("Bone") then child:Destroy() end end
    for _, child in ipairs(copy:GetDescendants()) do if not child:IsA("Bone") then child:Destroy() end end
    copy.Name=name
    copy.Anchored=true; copy.CanCollide=false; copy.CanTouch=false; copy.CanQuery=false; copy.CastShadow=false
    copy.Transparency=0; copy.Color=Color3.new(1,1,1); copy.CFrame=cf
    copy.Parent=folder
    return copy
end
local function makePBR(sourceAppearance, content)
    local maps = {ColorMap=content}
    if sourceAppearance then
        for _, map in ipairs({{"NormalMap","NormalMapContent","NormalMap"},{"RoughnessMap","RoughnessMapContent","RoughnessMap"},
            {"MetalnessMap","MetalnessMapContent","MetalnessMap"},{"EmissiveMask","EmissiveMaskContent"}}) do
            maps[map[1]]=contentOf(sourceAppearance,map[2],map[3])
        end
    end
    local appearance = assert(AssetService:CreateSurfaceAppearanceAsync(maps), "SurfaceAppearance creation returned nil")
    local ok,err = pcall(function()
        assert(appearance.ColorMapContent.SourceType==Enum.ContentSourceType.Opaque,"SurfaceAppearance did not retain Opaque ColorMap")
        if sourceAppearance then
            appearance.Color=sourceAppearance.Color; appearance.AlphaMode=sourceAppearance.AlphaMode
            appearance.EmissiveStrength=sourceAppearance.EmissiveStrength; appearance.EmissiveTint=sourceAppearance.EmissiveTint
            appearance.ResampleMode=sourceAppearance.ResampleMode
        end
    end)
    if not ok then appearance:Destroy(); error(err,0) end
    return appearance
end

function Probe.Clear()
    authorized()
    assert(not running,"Probe already running")
    local old=workspace:FindFirstChild(NAME)
    if old then
        assert(old:GetAttribute("M762Probe")==true,"Probe folder name conflict")
        old:Destroy()
    end
end

-- Origin is a CFrame facing the test row, e.g. player:GetPivot()*CFrame.new(0,0,-15).
-- Native and PBR paths are reported independently. Visual confirmation is mandatory.
function Probe.Run(slug,slot,origin)
    authorized()
    assert(typeof(origin)=="CFrame", "Pass a test row CFrame")
    Probe.Clear()
    running=true
    local folder
    local ok,result = pcall(function()
        local mesh,sa,source=selectMesh(slug,slot)
        local before=Cache.Stats()
        local started=os.clock()
        -- Two simultaneous requests exercise single-flight; errors must also release waiters.
        local results={}
        local completed=Instance.new("BindableEvent")
        for i=1,2 do
            task.spawn(function()
                results[i]=table.pack(pcall(Cache.Prepare,source,"tint-lab-v4-exact",recipe))
                completed:Fire()
            end)
        end
        while not results[1] or not results[2] do completed.Event:Wait() end
        completed:Destroy()
        local a,b=results[1],results[2]
        assert(a[1] and a[2],tostring(if a[1] then a[3] else a[2]))
        assert(b[1] and b[2],tostring(if b[1] then b[3] else b[2]))
        local content,state=a[2],a[3]
        assert(b[2]==content,"Concurrent requests returned distinct content")
        local second,state2=Cache.Prepare(source,"tint-lab-v4-exact",recipe)
        assert(second==content and state2=="HIT","Cache reuse failed")
        assert(Cache.Stats().generated-before.generated<=1,"Duplicate bake detected")
        local prepareMs=math.round((os.clock()-started)*1000)
        local spacing=math.max(mesh.Size.X,mesh.Size.Z,4)+3
        folder=Instance.new("Folder")
        folder.Name=NAME; folder:SetAttribute("M762Probe",true)
        local original=cloneMesh(mesh,folder,"A_Original",origin*CFrame.new(-spacing,0,0))
        original.TextureContent=Content.fromUri("rbxassetid://"..source.assetId)
        local native=cloneMesh(mesh,folder,"B_OpaqueTexture",origin)
        local nativeOk,nativeError=pcall(function()
            native.TextureContent=content
            assert(native.TextureContent.SourceType==Enum.ContentSourceType.Opaque,"TextureContent did not retain Opaque")
        end)
        if not nativeOk then native:Destroy() end
        local pbr=cloneMesh(mesh,folder,"C_OpaqueSurface",origin*CFrame.new(spacing,0,0))
        local pbrOk,pbrError=pcall(function()
            pbr.TextureContent=Content.none
            local appearance=makePBR(sa,content)
            appearance.Parent=pbr
        end)
        if not pbrOk then pbr:Destroy() end
        folder.Parent=workspace
        local after=Cache.Stats()
        local report={slug=slug,slot=slot,assetId=source.assetId,cache=state,concurrentCache=b[3],repeatCache=state2,prepareMs=prepareMs,
            generatedDelta=after.generated-before.generated,stats=after,native=nativeOk,pbr=pbrOk,
            nativeError=if nativeOk then "" else tostring(nativeError),pbrError=if pbrOk then "" else tostring(pbrError),
            sourceHasPBR=sa~=nil,visual="NOT_RUN"}
        print("[M762][atlas-probe] "..HttpService:JSONEncode(report))
        return report
    end)
    running=false
    if not ok then
        if folder then folder:Destroy() end
        warn("[M762][atlas-probe] "..tostring(result))
        error(result,0)
    end
    return result
end
return table.freeze(Probe)
