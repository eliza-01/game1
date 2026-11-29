-- One local reversible appearance layer. Source-aware reads/writes are also
-- used by the few visual producers which copy live appearance into LODs.
local Layer = {}
local active = {}
local WHITE = Color3.new(1,1,1)
local WHITE_VECTOR = Vector3.new(1,1,1)
local function apply(object, property, value)
    object[property] = value
end
function Layer.Get(object, property)
    local state=active[object]
    local entry=state and state.fields[property]
    if entry then
        -- A replicated write may precede its deferred property signal.
        if object[property]~=entry.override then return object[property] end
        return entry.original
    end
    return object[property]
end
function Layer.Set(object, property, value)
    local state=active[object]
    local entry=state and state.fields[property]
    if entry then
        entry.original=value
        if object[property]~=entry.override then apply(object,property,entry.override) end
    else
        apply(object,property,value)
    end
end
function Layer.Surface(object)
    local surface=object:FindFirstChildOfClass("SurfaceAppearance")
    if surface then return surface end
    local state=active[object]
    return state and state.surface or nil
end
local function add(state, object, property, override)
    state.fields[property]={original=object[property], override=override}
end
local function suppressSurface(state, child)
    if not child:IsA("SurfaceAppearance") or child.Parent~=state.object then return end
    -- A newly installed SurfaceAppearance supersedes the old one. Never
    -- restore an obsolete atlas on top of a newer runtime appearance.
    if state.surface and state.surface~=child and state.surface.Parent==nil then
        state.surface:Destroy()
    end
    state.surface=child
    child.Parent=nil
end
function Layer.Apply(object)
    if active[object] then return end
    local state={object=object,fields={},connections={}}
    if object:IsA("BasePart") then
        -- Preserve the effective physical material parameters even if this
        -- client owns a moving assembly. Transparency/collision are untouched.
        add(state,object,"CustomPhysicalProperties",object.CurrentPhysicalProperties)
        add(state,object,"Material",Enum.Material.Plastic)
        add(state,object,"MaterialVariant","")
        add(state,object,"Color",WHITE)
        if object:IsA("MeshPart") then add(state,object,"TextureContent",Content.none) end
    elseif object:IsA("SpecialMesh") then
        add(state,object,"TextureId","")
        add(state,object,"VertexColor",WHITE_VECTOR)
    elseif object:IsA("Decal") or object:IsA("Texture") then
        -- Hide the whole decal (including PBR maps) without changing its content.
        add(state,object,"LocalTransparencyModifier",1)
    else return end
    active[object]=state
    -- Physical properties first, then change visual material.
    if state.fields.CustomPhysicalProperties then
        apply(object,"CustomPhysicalProperties",state.fields.CustomPhysicalProperties.override)
    end
    for property,entry in pairs(state.fields) do
        if property~="CustomPhysicalProperties" then apply(object,property,entry.override) end
    end
    -- Subscribe only to appearance properties, not transforms or motion.
    for property,entry in pairs(state.fields) do
        state.connections[#state.connections+1]=object:GetPropertyChangedSignal(property):Connect(function()
            if active[object]~=state then return end
            if object[property]~=entry.override then
                entry.original=object[property]
                if property=="CustomPhysicalProperties" and entry.original~=nil then entry.override=entry.original end
                apply(object,property,entry.override)
            end
        end)
    end
    if object:IsA("MeshPart") then
        state.connections[#state.connections+1]=object.ChildAdded:Connect(function(child)
            if active[object]==state then suppressSurface(state,child) end
        end)
        local surface=object:FindFirstChildOfClass("SurfaceAppearance")
        if surface then suppressSurface(state,surface) end
    end
end
-- Face presentation clones live meshes. Restore source fields on the detached
-- clone before it is published; the active session will mask it as needed.
function Layer.RestoreClone(source, clone)
    local state=active[source]
    if not state then return end
    for property in pairs(state.fields) do
        if property~="CustomPhysicalProperties" then clone[property]=Layer.Get(source,property) end
    end
    if state.fields.CustomPhysicalProperties then clone.CustomPhysicalProperties=Layer.Get(source,"CustomPhysicalProperties") end
    if state.surface and not clone:FindFirstChildOfClass("SurfaceAppearance") then
        local copy=state.surface:Clone()
        if copy then copy.Parent=clone end
    end
end
function Layer.Restore(object, destroying)
    local state=active[object]
    if not state then return end
    active[object]=nil
    for _,connection in ipairs(state.connections) do connection:Disconnect() end
    local errors={}
    local function attempt(fn)
        local ok,err=pcall(fn)
        if not ok then table.insert(errors,tostring(err)) end
        return ok
    end
    if not destroying then
        -- Preserve external writes whose deferred signals have not run yet.
        for property,entry in pairs(state.fields) do
            attempt(function()
                if object[property]~=entry.override then entry.original=object[property] end
                if property~="CustomPhysicalProperties" then apply(object,property,entry.original) end
            end)
        end
        local physical=state.fields.CustomPhysicalProperties
        if physical then attempt(function() apply(object,"CustomPhysicalProperties",physical.original) end) end
    end
    if state.surface and state.surface.Parent==nil then
        if destroying or object:FindFirstChildOfClass("SurfaceAppearance") then state.surface:Destroy()
        else
            if not attempt(function() state.surface.Parent=object end) then state.surface:Destroy() end
        end
    end
    if #errors>0 then error(table.concat(errors,"; ")) end
end
return table.freeze(Layer)
