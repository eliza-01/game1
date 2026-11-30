-- StudioBatch lifecycle double. Compiler tree correctness tested by M683.
local function run(failAt, playing, existing)
    local folder, calls, originals, derived = nil, 0, {}, {}
    local storage = {}
    function storage:FindFirstChild() return existing and {} or nil end
    local function instance(kind)
        local n = {ClassName=kind, attrs={}}
        function n:SetAttribute(k,v) self.attrs[k]=v end
        function n:IsA(k) return k==kind end
        function n:Destroy() self.destroyed=true end
        return n
    end
    local services = {
        RunService={IsStudio=function() return true end, IsRunning=function() return playing end},
        HttpService={JSONEncode=function() return '{}' end}, ServerStorage=storage,
        AnimationClipProvider={GetAnimationClipAsync=function()
            calls=calls+1
            local node=instance('KeyframeSequence'); originals[#originals+1]=node
            return node
        end},
    }
    local function candidate(id)
        return {key=string.rep(id,64), source={assetId=id,clipId='clip'..id,sha256='sha',revision='1'},
            skeletonSignature='sig',maskId='mask',maskVersion='v1',compilerSha256='compiler',consumers={}}
    end
    local env = setmetatable({
        game={GetService=function(_,key) return services[key] end},
        Instance={new=function() folder=instance('Folder');return folder end},
        plan={status='CANDIDATES_ONLY', publicationAllowed=false, candidates={candidate('1'),candidate('2')},
            targets={{},{}},masks={mask={skeletonSignature='sig',maskVersion='v1',upper={'spine'},parents={spine=''}}}},
        Compiler={UpperBody=function()
            if calls==failAt then error('fixture failure') end
            local clip=instance('KeyframeSequence');derived[#derived+1]=clip
            return clip,{frames=2,duration=1,kept=2,removed=2,structural=2}
        end}, Enum={AnimationPriority={Action2='Action2'}}, print=function() end,warn=function() end,
    }, {__index=_G})
    local chunk=assert(loadfile('system/tools/native_animation_layers/StudioBatch.luau','t',env))
    local ok=pcall(chunk)
    if playing or existing then assert(not ok and calls==0 and folder==nil); return end
    assert(ok and calls==2)
    for _,n in ipairs(originals) do assert(n.destroyed) end
    if failAt then
        assert(folder.destroyed and folder.Parent==nil)
    else
        assert(not folder.destroyed and folder.Parent==storage and #derived==2)
        for _,n in ipairs(derived) do assert(n.Parent==folder and n.attrs.NativeGate=='NOT_RUN') end
    end
end
run(nil,false,false)
run(2,false,false)
run(nil,true,false)
run(nil,false,true)
print('M684 batch staging lifecycle passed')
