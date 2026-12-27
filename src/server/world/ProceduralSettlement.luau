--!strict
local Workspace = game:GetService("Workspace")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PlotVolume = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("world"):WaitForChild("PlotVolumeContract"))
local Bindings = require(script.Parent:WaitForChild("SettlementBindings"))
local HouseModes = require(script.Parent:WaitForChild("SettlementHouseModes"))

local Settlement = {}
local random = Random.new()
local plots: {[number]: BasePart} = {}
local neighbors: {[number]: {number}} = {}
local decorations: {[number]: Model} = {}
local managed: {[number]: Model} = {}
local types: {[number]: string} = {}
local counts: {[string]: number} = {}
local templates: {[string]: Model} = {}
local lodTemplates: {[string]: Model} = {}
local runtimeMarker: Instance? = nil
local function activeHouse(index: number, slug: string?)
    if runtimeMarker then runtimeMarker:SetAttribute(string.format("Game1SettlementHouse%02d", index), slug) end
end
local started = false

local function housesAt(index: number): Folder?
    local volume = plots[index]
    local folder = volume and volume.Parent
    if not folder then return nil end
    local houses = folder:FindFirstChild("Houses")
    if houses and not houses:IsA("Folder") then return nil end
    if not houses then
        houses = Instance.new("Folder")
        houses.Name = "Houses"
        houses.Parent = folder
    end
    return houses :: Folder
end

function Settlement.CanPlace(index: number, slug: string): boolean
    local rows = Bindings[tostring(index)]
    return templates[slug] ~= nil and rows ~= nil and rows[slug] ~= nil
end

function Settlement.Build(index: number, slug: string, useRuntime: boolean?): Model?
    local rows = Bindings[tostring(index)]
    local bind = rows and rows[slug]
    local template, volume = (if useRuntime then lodTemplates[slug] or templates[slug] else templates[slug]), plots[index]
    if not bind or not template or not volume then return nil end
    local model = template:Clone()
    model.Name = slug
    model:ScaleTo(bind.scale)
    model:PivotTo(volume.CFrame * CFrame.new(table.unpack(bind.frame)))
    model:SetAttribute("Game1RealEstateTemplate", nil)
    model:SetAttribute("Game1PlotHousePreview", nil)
    model:SetAttribute("Game1RealEstateSlug", slug)
    model:SetAttribute("Game1PlotIndex", index)
    model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
    for _, part in model:GetDescendants() do
        if part:IsA("BasePart") then part.Anchored = true
        elseif part:IsA("BaseScript") then part:Destroy() end
    end
    return model
end

local function allowed(index: number, slug: string): boolean
    local seen = {[index] = true}
    local queue = {index}
    local cursor = 1
    while cursor <= #queue do
        for _, other in neighbors[queue[cursor]] do
            if not seen[other] and types[other] == slug then
                if #queue == 2 then return false end
                seen[other] = true
                table.insert(queue, other)
            end
        end
        cursor += 1
    end
    return true
end

function Settlement.RemoveDecoration(index: number)
    local model, slug = decorations[index], types[index]
    decorations[index], types[index] = nil, nil
    if model then activeHouse(index,nil); model:Destroy() end
    if slug then counts[slug] -= 1 end
end

function Settlement.PlaceOwned(index: number, slug: string): Model?
    local houses = housesAt(index)
    local model = houses and Settlement.Build(index, slug, true)
    if not houses or not model then return nil end
    managed[index] = model
    model.Parent = houses
    activeHouse(index,slug)
    return model
end

function Settlement.Fill(index: number)
    local houses = housesAt(index)
    if not houses then return end
    if managed[index] then
        activeHouse(index,nil)
        managed[index]:Destroy()
        managed[index] = nil
    end
    if #houses:GetChildren() ~= 0 then return end
    local options = {}
    local best = math.huge
    for slug in Bindings[tostring(index)] or {} do
        local count = counts[slug] or 0
        -- Streaming Off excludes only automatic decoration. Explicit owned/debug
        -- placement still uses CanPlace/Build and the complete server template.
        local mode = HouseModes[slug]
        if (mode == "full" or mode == "lod1") and templates[slug] and count <= best and allowed(index, slug) then
            if count < best then table.clear(options); best = count end
            table.insert(options, slug)
        end
    end
    if #options == 0 then return end
    local slug = options[random:NextInteger(1, #options)]
    local model = Settlement.Build(index, slug, true)
    if not model then return end
    model:SetAttribute("Game1SettlementDecoration", true)
    decorations[index], types[index] = model, slug
    counts[slug] = best + 1
    model.Parent = houses
    activeHouse(index,slug)
end

function Settlement.IsDecoration(index: number, model: Instance): boolean
    return decorations[index] == model
end

function Settlement.Start()
    if started then return end
    started = true
    runtimeMarker = ReplicatedStorage:FindFirstChild("Game1LocationRuntimeManifest")
    local source = ServerStorage:FindFirstChild("real_estate")
    if source then
        for _, folder in source:GetChildren() do
            local models = folder:FindFirstChild("model")
            local model = models and models:FindFirstChild(folder.Name)
            if model and model:IsA("Model") and model:GetAttribute("Game1RealEstateTemplate") == true then
                templates[folder.Name] = model
                local lod = runtimeMarker and models and models:FindFirstChild(folder.Name .. "__runtime_lod")
                if lod and lod:IsA("Model") then lodTemplates[folder.Name] = lod end
            end
        end
    end
    local root = Workspace:FindFirstChild("Plots")
    if not root then return end
    local order = {}
    for key in Bindings do
        local index = tonumber(key) :: number
        local volume = PlotVolume.Volume(root:FindFirstChild(string.format("%02d", index)), Workspace)
        if volume then
            plots[index], neighbors[index] = volume, {}
            table.insert(order, index)
            local houses = housesAt(index)
            if houses then
                for _, child in houses:GetChildren() do
                    if child:IsA("Model") and child:GetAttribute("Game1PlotHousePreview") == true
                        and child:GetAttribute("Game1PlotIndex") == index then child:Destroy() end
                end
            end
        end
    end
    for index, volume in plots do
        for other, candidate in plots do
            if index == other then continue end
            local delta = volume.Position - candidate.Position
            -- Neighboring lots are within two lot widths on the same elevation band.
            local width = math.max(volume.Size.X, volume.Size.Z, candidate.Size.X, candidate.Size.Z)
            if math.abs(delta.Y) <= math.min(volume.Size.Y, candidate.Size.Y)
                and Vector3.new(delta.X, 0, delta.Z).Magnitude <= width * 2 then
                table.insert(neighbors[index], other)
            end
        end
    end
    for i = #order, 2, -1 do
        local j = random:NextInteger(1, i)
        order[i], order[j] = order[j], order[i]
    end
    for _, index in order do Settlement.Fill(index) end
end

return table.freeze(Settlement)
