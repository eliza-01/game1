-- One server-selected numbered clip per phase; client plays that exact variant.
local Character=script.Parent.Parent:WaitForChild("character")
local Registry=require(Character:WaitForChild("CharacterAnimationRegistry"))
local Merge=require(Character:WaitForChild("CharacterAnimationVariantMerge"))
local Plan={}
local slots={"fly","wait","control","pull","end"}
local function groups(model)
    local id=tostring(model:GetAttribute("AnimationProfileId") or model:GetAttribute("CharacterArchetype") or "")
    local profile=Registry.profiles[id]
    if not profile then return nil end
    local expected=profile.skeletonSignature or ""
    local actual=model:GetAttribute("CharacterSkeletonSignature") or ""
    if expected~="" and actual~="" and expected~=actual then return nil end
    local common=Registry.shared and Registry.shared[profile.family or ""]
    local selected={}
    for _,slot in slots do
        local rows=Merge.Rows(profile.fishing and profile.fishing[slot],common and common.fishing and common.fishing[slot])
        local valid={}
        for _,row in rows do
            if type(row.durationMs)=="number" and row.durationMs>0 and row.durationMs<=60000
                and type(row.animationId)=="string" and row.animationId:match("^rbxassetid://[1-9]%d*$")
                and row.looped==(slot=="wait") then table.insert(valid,row) end
        end
        if #valid==0 then return nil end
        selected[slot]=valid
    end
    return selected
end
function Plan.Descriptors(model)
    local grouped=groups(model)
    if not grouped then return nil end
    local rows={}
    for _,slot in slots do for _,row in grouped[slot] do table.insert(rows,row) end end
    return rows
end
function Plan.Create(model,random)
    local grouped=groups(model)
    if not grouped then return nil end
    local result={}
    for _,slot in slots do
        local rows=grouped[slot]
        local total=0
        for _,row in rows do total+=math.max(1,tonumber(row.weight) or 1) end
        local roll=random:NextNumber(0,total)
        local chosen=rows[#rows]
        for _,row in rows do
            roll-=math.max(1,tonumber(row.weight) or 1)
            if roll<=0 then chosen=row;break end
        end
        result[slot]={variant=tonumber(chosen.variant) or 1,durationMs=chosen.durationMs}
    end
    return result
end
return table.freeze(Plan)
