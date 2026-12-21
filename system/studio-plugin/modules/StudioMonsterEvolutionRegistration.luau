-- M761: authoring-only recipe registration. No texture publication or runtime mutations.
local Registration = {}
local keys = {"hue","sat","val","bright","exposure","contrast","gamma","red","green","blue","black","white","opacity","gray","sepia","invert","poster","threshold"}
local processorVersion = "tint-lab-v4-exact"
local function assetId(key)
    if type(key) ~= "string" then return nil end
    return key:match("^rbxassetid://(%d+)$") or key:match("^https?://www%.roblox%.com/asset/%?id=(%d+)$")
end
local function adjusted(p)
    return not (p.hue==0 and p.sat==1 and p.val==1 and p.red==1 and p.green==1 and p.blue==1 and p.black==0 and p.white==1 and p.exposure==0 and p.contrast==1 and p.bright==0 and p.gamma==1 and not p.gray and not p.sepia and not p.invert and p.threshold<0 and p.poster<2 and p.opacity==1)
end
local function same(a,b)
    for _,key in ipairs(keys) do if a[key] ~= b[key] then return false end end
    return true
end
function Registration.new(services)
    local function selectedBase()
        assert(not services.RunService:IsRunning(),"Stop Play before registering variants")
        local selection = services.Selection:Get()
        local model = selection[1]
        assert(#selection == 1 and model:IsA("Model") and model:GetAttribute("Game1MonsterRig") == true,"Select a complete registered monster model")
        local slug = model:GetAttribute("MonsterSlug")
        assert(type(slug) == "string" and slug ~= "" and not model:GetAttribute("NpcSlug"),"Missing monster identity")
        return slug,model
    end
    local function request(payload, suffix)
        local http = services.HttpService
        local options = {Url=services.agentBaseUrl .. "/api/monster-evolution" .. (suffix or ""),Method=if payload then "POST" else "GET",
            Headers={["X-Control-Token"]=services.agentToken,["Content-Type"]="application/json"}}
        if payload then options.Body=http:JSONEncode(payload) end
        local response=http:RequestAsync(options)
        local result=http:JSONDecode(response.Body)
        assert(response.Success,result.error or tostring(response.StatusCode))
        return result
    end
    local function inspect()
        local slug,model=selectedBase()
        local catalog=request(nil,"?base="..services.HttpService:UrlEncode(slug))
        assert(type(catalog.profiles)=="table" and catalog.profiles[1]=="origin","Update Control Center to load the rarity catalog")
        local base
        for _,row in ipairs(catalog.bases) do if row.baseMonsterId==slug then base=row; break end end
        assert(base,"Selected monster is not in the Asset Manager registry: "..slug)
        local items={}
        for _,item in ipairs(catalog.items) do if item.baseMonsterId==slug then items[item.tier]=item end end
        return {slug=slug,model=model,base=base,items=items,profiles=catalog.profiles}
    end
    local function load(tier,info)
        local slug,model=selectedBase()
        assert(info.model==model and info.slug==slug,"Selection changed; load again")
        assert(table.find(info.profiles,tier),"Rarity profile is no longer available")
        local base=info.base
        assert(base.status=="PUBLISHED","Base monster must have published resources")
        assert(tostring(model:GetAttribute("Game1ModelAssetId"))==tostring(base.modelAssetId),"Sync base model before registering")
        assert(next(base.sources),"No published atlas slots")
        local item=info.items[tier]
        local snapshot={slug=slug,model=model,tier=tier,base=base,revision=0,enabled=true}
        local recipe
        if item then
            assert(item.appearance.processorVersion==processorVersion,"Existing draft uses an incompatible recipe; review it separately")
            for _,data in pairs(item.appearance.atlases) do
                if recipe then assert(same(recipe,data.parameters),"This editor requires one shared recipe for all atlas slots; different saved recipes were preserved") end
                recipe=data.parameters
            end
            -- Re-preview against current published sources; old revision remains
            -- until the operator explicitly saves a successful full preview.
            snapshot.revision=item.revision
            snapshot.enabled=item.enabled ~= false
            snapshot.review=item.status~="DRAFT" or not item.canEnable
        end
        return snapshot,recipe
    end
    local function observedIds(entries)
        local observed,valid={},true
        for _,entry in ipairs(entries) do
            local id=assetId(entry.sourceKey)
            if id then observed[id]=true else valid=false end
        end
        return observed,valid
    end
    local function coverage(base,entries)
        local observed,valid=observedIds(entries)
        local expected,matched,total={},0,0
        for slot,source in pairs(base.sources) do
            local id=tostring(source.assetId)
            total+=1; expected[id]=true
            if observed[id] then matched+=1 end
        end
        for id in pairs(observed) do if not expected[id] then valid=false end end
        return matched,total,valid and total>0 and matched==total,observed
    end
    -- The exact live renderer already owns both RGBA buffers. Sample them
    -- on explicit save only, preserving aspect ratio and alpha, no second bake.
    local function previewSamples(entries)
        local sorted={}
        for _,entry in ipairs(entries) do table.insert(sorted,entry) end
        table.sort(sorted,function(a,b) return assetId(a.sourceKey)<assetId(b.sourceKey) end)
        local result={}
        for i=1,math.min(4,#sorted) do
            local entry=sorted[i]
            local size=entry.im.Size
            local scale=math.min(1,96/math.max(size.X,size.Y))
            local w,h=math.max(1,math.round(size.X*scale)),math.max(1,math.round(size.Y*scale))
            local before,after={},{}
            local function pixel(data,offset)
                return string.format("%02x%02x%02x%02x",buffer.readu8(data,offset),buffer.readu8(data,offset+1),buffer.readu8(data,offset+2),buffer.readu8(data,offset+3))
            end
            for y=0,h-1 do
                local sy=math.min(size.Y-1,math.floor((y+.5)*size.Y/h))
                for x=0,w-1 do
                    local sx=math.min(size.X-1,math.floor((x+.5)*size.X/w))
                    local offset=(sy*size.X+sx)*4
                    table.insert(before,pixel(entry.original,offset))
                    table.insert(after,pixel(entry.scratch,offset))
                end
            end
            result[assetId(entry.sourceKey)]={width=w,height=h,before=table.concat(before),after=table.concat(after)}
        end
        return result
    end
    local function save(snapshot,values,rendered,entries,enabled)
        local slug,model=selectedBase()
        assert(model==snapshot.model and slug==snapshot.slug,"Selection changed; load again")
        assert(tostring(model:GetAttribute("Game1ModelAssetId"))==tostring(snapshot.base.modelAssetId),"Model changed; load again")
        assert(same(values,rendered),"Preview parameters changed; render again")
        local observed,expected={},{}
        for _,entry in ipairs(entries) do
            local id=assetId(entry.sourceKey)
            assert(id,"Atlas preview uses an unregistered or non-URI source")
            observed[id]=true
        end
        local parameters={}
        for _,key in ipairs(keys) do parameters[key]=rendered[key] end
        local atlases={}
        for slot,source in pairs(snapshot.base.sources) do
            local id=tostring(source.assetId)
            assert(observed[id],"Published atlas slot not present in preview: "..slot)
            expected[id]=true
            atlases[slot]={source=source,parameters=parameters}
        end
        for id in pairs(observed) do assert(expected[id],"Preview contains an atlas outside the registered base: "..id) end
        return request({baseMonsterId=slug,tier=snapshot.tier,expectedRevision=snapshot.revision,baseRevision=snapshot.base.baseRevision,
            appearance={schemaVersion=1,processorVersion=processorVersion,atlases=atlases},enabled=enabled,previews=previewSamples(entries)})
    end
    local function setEnabled(item,enabled)
        return request({variantId=item.variantId,expectedRevision=item.revision,enabled=enabled},"/enabled")
    end
    return {selectedBase=selectedBase,inspect=inspect,load=load,save=save,setEnabled=setEnabled,coverage=coverage,same=same,adjusted=adjusted,keys=keys}
end
return Registration
