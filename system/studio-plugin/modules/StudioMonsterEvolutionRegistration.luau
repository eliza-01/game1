-- M761: authoring-only recipe registration. No texture publication or runtime mutations.
local Registration = {}
local keys = {"hue","sat","val","bright","exposure","contrast","gamma","red","green","blue","black","white","opacity","gray","sepia","invert","poster","threshold"}
local processorVersion = "tint-lab-v4-exact"
local function assetId(key)
    if type(key) ~= "string" then return nil end
    return key:match("^rbxassetid://(%d+)$") or key:match("^https?://www%.roblox%.com/asset/%?id=(%d+)$")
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
    local function request(payload)
        local http = services.HttpService
        local options = {Url=services.agentBaseUrl .. "/api/monster-evolution",Method=if payload then "POST" else "GET",
            Headers={["X-Control-Token"]=services.agentToken,["Content-Type"]="application/json"}}
        if payload then options.Body=http:JSONEncode(payload) end
        local response=http:RequestAsync(options)
        local result=http:JSONDecode(response.Body)
        assert(response.Success,result.error or tostring(response.StatusCode))
        return result
    end
    local function load(tier)
        local slug,model=selectedBase()
        local catalog=request(nil)
        local base
        for _,row in ipairs(catalog.bases) do if row.baseMonsterId==slug then base=row; break end end
        assert(base and base.status=="PUBLISHED","Base monster must have published resources")
        assert(tostring(model:GetAttribute("Game1ModelAssetId"))==tostring(base.modelAssetId),"Sync base model before registering")
        assert(next(base.sources),"No published atlas slots")
        local snapshot={slug=slug,model=model,tier=tier,base=base,revision=0}
        local recipe
        for _,item in ipairs(catalog.items) do
            if item.baseMonsterId==slug and item.tier==tier then
                assert(item.appearance.processorVersion==processorVersion,"Existing draft uses an incompatible recipe; review it separately")
                assert(item.status=="DRAFT","Source atlas changed; review the existing draft separately")
                for slot,data in pairs(item.appearance.atlases) do
                    assert(base.sources[slot],"Source slot missing")
                    if recipe then assert(same(recipe,data.parameters),"This v4 editor requires one shared recipe for all selected atlas slots") end
                    recipe=data.parameters
                end
                for slot in pairs(base.sources) do assert(item.appearance.atlases[slot],"Partial draft requires separate review") end
                snapshot.revision=item.revision
                break
            end
        end
        return snapshot,recipe
    end
    local function save(snapshot,values,rendered,entries)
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
            appearance={schemaVersion=1,processorVersion=processorVersion,atlases=atlases}})
    end
    return {selectedBase=selectedBase,load=load,save=save,keys=keys}
end
return Registration
