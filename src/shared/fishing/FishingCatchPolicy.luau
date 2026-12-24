-- Trusted rod ownership and independent eligible rarity roll.
local parent=script.Parent.Parent
local Catalog=require(parent.items.ItemCatalog)
local Tools=require(parent.balance.ToolProfiles)
local Grade=require(parent.balance.EquipmentGrade)
local Species=require(script.Parent.FishSpecies)
local Profile=require(script.Parent.FishingProfile)
local Quality=require(script.Parent.FishQuality)
local tiers={"common","uncommon","rare","mystic","immortal","hero"}
local pools={}
for _,tier in tiers do pools[tier]={} end
for _,species in Species.GetAll() do
    local item=Catalog.GetBySlug(species.id)
    if item and not item.retired and item.kind=="material" and item.subtype=="raw" then
        table.insert(pools[species.rarity],{species=species,itemId=item.id})
    end
end
local Policy={}
function Policy.BestRod(rows,level,equippedInstance,readyOnly)
    local best,bestRow=nil,nil
    for _,row in rows or {} do
        local item=Catalog.Get(row.itemId)
        if item and not item.retired and item.kind=="tool" and row.quantity>0
            and (not readyOnly or (row.equippable==true and type(row.instanceId)=="string")) then
            local tool=Tools.Get(item.balanceId)
            if tool and tool.type=="fishing_rod" and tool.requiredLevel<=level then
                -- An intentionally equipped rod wins; otherwise the best eligible owned rod.
                if equippedInstance and row.instanceId==equippedInstance then return tool,row end
                if not best or tool.level>best.level then best,bestRow=tool,row end
            end
        end
    end
    return best,bestRow
end
function Policy.MaxTier(rod)
    return Grade.MaxFishTier(rod.level)
end
function Policy.Roll(rod,random)
    if not rod or random:NextNumber(0,100)>=Profile.CatchChancePercent then return nil end
    local maxTier=Policy.MaxTier(rod)
    local weights,total={},0
    for i=1,maxTier do
        local tier=tiers[i]
        local w=if #pools[tier]>0 then Profile[tier:sub(1,1):upper()..tier:sub(2).."Weight"] else 0
        total+=w;weights[i]=w
    end
    if total<=0 then return nil end
    local r=random:NextNumber(0,total)
    for i=1,maxTier do
        r-=weights[i]
        if r<0 then
            local pool=pools[tiers[i]];local row=pool[random:NextInteger(1,#pool)]
            return {species=row.species,itemId=row.itemId,quality=Quality.Roll(random)}
        end
    end
    return nil
end
return table.freeze(Policy)
