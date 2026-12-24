-- Pure orchestration: authoritative ownership, matching scroll, roll, atomic mutation.
local Transaction={}
function Transaction.Attempt(inventory, owner, guid, revision, catalog, balance, policy, settings, random, requestedScrollId)
    if type(guid)~="string" or #guid~=36 or type(revision)~="number" or revision~=inventory.Revision(owner) then return false,"inventory_changed" end
    local owned
    for _,row in ipairs(inventory.Snapshot(owner)) do if row.instanceId==guid then owned=row;break end end
    if not owned then return false,"item_not_owned" end
    local item=catalog.Get(owned.itemId)
    local scroll,profile=policy.ForItem(item,catalog,balance)
    if not scroll then return false,"upgrade_unavailable" end
    if requestedScrollId~=nil and requestedScrollId~=scroll.id then return false,"upgrade_scroll_mismatch" end
    local rank=owned.upgradeRank or 0
    if not policy.ValidRank(rank) or rank>=balance.Rules.maxUpgrade then return false,"upgrade_maximum" end
    if inventory.Count(owner,scroll.id)<1 then return false,"upgrade_scroll_missing" end
    local chance=policy.Chance(settings,rank)
    local failureRank=policy.FailureRank(settings,rank)
    if chance==nil or failureRank==nil then return false,"upgrade_unavailable" end
    local succeeded=chance>=100 or (chance>0 and random()<chance/100)
    local nextRank=if succeeded then rank+1 else failureRank
    local ok,reason=inventory.UpgradeWeapon(owner,guid,revision,scroll.id,nextRank)
    if not ok then return false,reason end
    return true,nil,{rank=nextRank,success=succeeded,scrollId=scroll.id,item=item,attack=balance.WeaponDamage(profile,nextRank)}
end
return table.freeze(Transaction)
