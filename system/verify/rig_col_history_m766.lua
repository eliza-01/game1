-- Production loader method with mocked Roblox objects. A retired COL can be
-- the only graph path between the visual and carrier in the old publication.
local DecoAssetLoader = {}
local allModels, loads, compares = {}, 0, 0
local function part(name)
    return {Name=name, IsA=function(_, c) return c=="MeshPart" end}
end
local function model(withCol, bridge)
    local m={parts={part("rig_carrier"),part("torch")}, edges={}, destroyed=false}
    if withCol then m.parts[3]=part("col_mesh") end
    if withCol and bridge then m.edges={{"rig_carrier","col_mesh"},{"col_mesh","torch"}} end
    function m:GetDescendants() return self.parts end
    function m:FindFirstChild(name)
        for _,p in ipairs(self.parts) do if p.Name==name then return p end end
    end
    function m:Clone()
        local n=model(false,false); n.parts={}; n.edges={}
        for _,p in ipairs(self.parts) do table.insert(n.parts,part(p.Name)) end
        for _,e in ipairs(self.edges) do table.insert(n.edges,{e[1],e[2]}) end
        return n
    end
    function m:Destroy() self.destroyed=true end
    table.insert(allModels,m)
    return m
end
local Carrier={HasAuthoredManifest=function(m) return type(m)=="table" and m.schemaVersion==2 end,
    Validate=function(m) assert(not m:FindFirstChild("col_mesh"));return m:FindFirstChild("rig_carrier") end,
    Prepare=function() end}
local RetiredCleanup={IsRetiredName=function(n) return n=="col_mesh" end}
function RetiredCleanup.CleanLocation(m)
    for i=#m.parts,1,-1 do if m.parts[i].Name=="col_mesh" then table.remove(m.parts,i) end end
    for i=#m.edges,1,-1 do local e=m.edges[i];if e[1]=="col_mesh" or e[2]=="col_mesh" then table.remove(m.edges,i) end end
end
local SkinConnection={}
function SkinConnection.Connect(m,carrier,p)
    local seen={[carrier.Name]=true}
    for _=1,#m.parts do for _,e in ipairs(m.edges) do
        if seen[e[1]] or seen[e[2]] then seen[e[1]],seen[e[2]]=true,true end
    end end
    if not seen[p.Name] then table.insert(m.edges,{carrier.Name,p.Name}) end
end
local PublishedRigNormalize={Apply=function() end}
local function sanitize() end
-- MODULE
local manifest={schemaVersion=2,rigKind="skinned",parts={{name="col_mesh",role="collider"}}}
local noCol={schemaVersion=2,rigKind="skinned",parts={}}
local loader=setmetatable({},{__index=DecoAssetLoader})
function loader:loadForMeshInventory(id)
    loads=loads+1
    assert(id=="old")
    return model(true,true)
end
local function run(m, edges, reject)
    allModels,loads,compares={},0,0
    local ok,result=pcall(function()
        return loader:loadHistoricalRigForComparison("old","torch",m,"rig",function(candidate)
            compares=compares+1
            assert(not candidate:FindFirstChild("col_mesh"))
            if reject or #candidate.edges~=edges then error("strict hierarchy mismatch") end
        end)
    end)
    assert(loads==1,"only one historical cloud load")
    for _,candidate in ipairs(allModels) do
        if not ok or candidate~=result then assert(candidate.destroyed,"unused clone leaked") end
    end
    if ok then result:Destroy() end
    return ok,compares,result
end
local ok,n=run(manifest,1,false);assert(ok and n==1,"normal history")
ok,n=run(manifest,0,false);assert(ok and n==2,"pre-COL history must match after retirement")
ok,n=run(manifest,0,true);assert(not ok and n==2,"unrelated mismatch must fail both comparisons")
ok,n=run(noCol,0,false);assert(not ok and n==1,"no fallback without historical COL evidence")
print("M766 historical graph fixtures: 4 passed")
