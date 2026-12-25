
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { LuauState } from "luau-web";

const read = (path) => readFileSync(fileURLToPath(new URL("../../" + path, import.meta.url)), "utf8");
const service = process.argv.includes("--candidate")
    ? Buffer.from(readFileSync(0, "utf8").trim(), "base64").toString("utf8")
    : read("src/server/character/CharacterService.luau");
const owned = read("src/server/inventory/OwnedInventorySession.luau");
const equipment = read("src/server/character/CharacterRespawnEquipment.luau");
const profile = read("src/server/character/CharacterSpawnProfile.luau");
const between = (start, end) => {
    const a=service.indexOf(start), b=service.indexOf(end, a);
    assert(a >= 0 && b > a, start);
    return service.slice(a, b);
};
const engine = await LuauState.createAsync({ print: console.log, warn: console.warn });
try {
    for (const [source, name] of [
        [service, "CharacterService"],
        [read("src/server/character/CharacterDestination.luau"), "CharacterDestination"],
        [read("src/client/character/DeathRespawnController.luau"), "DeathRespawnController"],
    ]) engine.loadstring(source, name, true);
    const scenario = [
        String.raw`
local function signal()
    return {Connect=function(_, callback) return {Disconnect=function() end} end}
end
local Players, Workspace = {}, {}
local function model(state, id)
    local attrs = {LifeState=state,EquippedItemInstanceId=id,ReturnToTownAvailable=state=="DeathIdle"}
    return {GetAttribute=function(_, k) return attrs[k] end,
        SetAttribute=function(_, k,v) attrs[k]=v end,
        GetAttributeChangedSignal=function() return signal() end,
        Destroying=signal(),
        Destroy=function(self) self.dead=true; self.Parent=nil end}
end
local id="00000000-0000-0000-0000-000000000042"
local selected={modelSlug="axe",balanceId="tool-balance"}
local expectedEquipped, corpse
local player = setmetatable({Parent=Players, Name="owner", UserId=19,attrs={}},{
    __index=function(self,k) if k=="Character" then return rawget(self,"_actor") end end,
    __newindex=function(self,k,v)
        if k~="Character" then rawset(self,k,v);return end
        if v and v~=corpse then
            assert(v:GetAttribute("LifeState")=="Reviving")
            assert(v:GetAttribute("EquippedItemInstanceId")==expectedEquipped)
        end
        rawset(self,"_actor",v)
    end,
})
function player:GetAttribute(k) return self.attrs[k] end
function player:SetAttribute(k,v) self.attrs[k]=v end
local function reset(state, index)
    corpse=model(state,index)
    corpse.Parent=Workspace
    player.Character=corpse
end
local weapons = {
    EquipItem=function(actor,item,silent)
        assert(item==selected and silent==true)
        actor:SetAttribute("EquippedWeaponSlug", item.modelSlug)
        actor:SetAttribute("EquippedWeaponBalanceId", item.balanceId)
        return true
    end,
    Unequip=function(actor,silent) assert(silent==true);actor:SetAttribute("EquippedWeaponSlug","") end,
    Equip=function(actor,slug,_,__,silent)
        assert(silent==true)
        actor:SetAttribute("EquippedWeaponSlug",slug)
        return true
    end,
    InitializeEquipmentAudio=function() end,
    EquipStartup=function() error("should not run startup during revive") end,
}
local lastFrame, clearReason, modeSnapshotCalled
local sessionMode={Enabled=false,SessionOwned=true}
local snapshot={instances={[id]={view={equippable=true},item=selected}}}
local snapshotProbe
local function provider(mode)
    return {RespawnSnapshot=function(p, previous)
        assert(p==player and previous==corpse)
        modeSnapshotCalled=mode
        if snapshotProbe then snapshotProbe() end
        return snapshot, "economy_busy"
    end}
end
local function token(name)
    return {name=name,WaitForChild=function(_, child) return token(child) end}
end
local script=token("CharacterService")
script.Parent=token("character")
script.Parent.Parent=token("server")
local game={GetService=function() return token("Service") end}
local exports={StudioEconomyMode=sessionMode,WeaponEquipService=weapons,ItemInventoryService=provider("session"),
    StudioOwnedInventory=provider("studio"),FaceEmotionService={Bind=function() end}}
local function require(node) return exports[node.name] end
local dummy=model()
local testMode=false
local GameplayTestLoadout={Get=function() return if testMode then {} else nil end, Mark=function() end,
    Origin=function() return "arena" end, Apply=function() return true end}
local CharacterService={}
local creationSelections, spawning, deathContexts = {}, {}, {}
local createCharacter
local RunService={IsStudio=function() return true end}
local PlayerSpatialIndex={Invalidate=function() end}
local CharacterStatsService={Initialize=function(m) m:SetAttribute("LifeState","Alive") end}
local Progression={LevelForPlayer=function() return 1 end, Attach=function() end}
local EntityHitboxService={Attach=function() return {count=1} end,Detach=function() end}
local CharacterRigService={Build=function(_, frame)
    lastFrame=frame
    return {visual={},navigationRoot={SetNetworkOwner=function() end}}
end, Finish=function() end, SpawnCFrame=function() error("unqualified spawn") end}
local Instance={new=function() return model() end}
local StudioEconomyMode=sessionMode
exports.CharacterCreationProfileStore={List=function() return nil,nil,false end}
local VoidRecovery={Watch=function() end}
local SpawnAssets={
    Select=function() return {},1,"human_male","Player","human_male","human","male" end,
    TemplateFor=function() return dummy end,
}
local function destroyPreviousCharacter(p)
    assert(p==player and p.Character==corpse)
    p.Character=nil
    corpse:Destroy()
end
local Destination={Resolve=function(p, previous, mode)
    assert(p==player and previous==corpse)
    return if clearReason then nil else mode, clearReason
end}
local WeaponEquipService=weapons
local function isOk(request,r)
    local ok,reason=request()
    return ok==true and reason==nil and lastFrame==r
end
`,
        "exports.OwnedInventorySession = (function()",
        owned,
        "end)()\nlocal RespawnEquipment = (function()",
        equipment,
        "end)()\nlocal SpawnProfile = (function()",
        profile,
        "end)()",
        between("local function canReturn(", "function CharacterService.IsAvailable"),
        between("function CharacterService.ReturnToTown(", "local function finishRevive"),
        String.raw`
expectedEquipped=id
reset("Dying",id)
assert(not CharacterService.ReturnToTown(player,"home",corpse))
reset("DeathIdle",id)
local stale=model("DeathIdle",id)
assert(not CharacterService.ReturnToTown(player,"home",stale))
assert(not CharacterService.ReturnToTown(player,{},corpse))
assert(not CharacterService.ReturnToTown(player,"home"))
local function home() return CharacterService.ReturnToTown(player,"home",corpse) end
local function town() return CharacterService.ReturnToTown(player,"square",corpse) end
clearReason="destination_unavailable"
local ok,why=home()
assert(not ok and why=="destination_unavailable" and not corpse.dead)
clearReason="destination_blocked"
ok,why=home()
assert(not ok and why=="destination_blocked" and not corpse.dead)
clearReason=nil
snapshotProbe=function() assert(not town() and player.Character==corpse) end
assert(isOk(home,"home") and corpse.dead and modeSnapshotCalled=="session")
assert(player.Character:GetAttribute("EquippedWeaponBalanceId")=="tool-balance")
assert(not home()) -- duplicate/stale
snapshotProbe=nil
reset("DeathIdle",id)
assert(isOk(function() return CharacterService.ReturnToTown(player) end,"square"))
reset("DeathIdle",id)
snapshotProbe=function() clearReason="destination_unavailable" end
ok,why=home()
assert(not ok and why=="destination_unavailable" and player.Character==corpse)
clearReason=nil
snapshotProbe=nil
sessionMode.Enabled=true
sessionMode.SessionOwned=false
snapshot=nil
ok,why=town()
assert(not ok and why=="retry" and player.Character==corpse and modeSnapshotCalled=="studio")
snapshot={instances={[id]={view={equippable=true},item=selected}}}
assert(isOk(town,"square"))
reset("DeathIdle",id)
snapshotProbe=function() player.Character=nil end
ok,why=home()
assert(not ok and why=="unavailable" and not corpse.dead)
snapshotProbe=nil
sessionMode.Enabled=false
sessionMode.SessionOwned=true
expectedEquipped=nil
reset("DeathIdle",id)
snapshot={instances={}}
assert(isOk(town,"square") and player.Character:GetAttribute("EquippedWeaponSlug")=="")
reset("DeathIdle",nil)
assert(isOk(home,"home") and player.Character:GetAttribute("EquippedWeaponSlug")=="")
reset("DeathIdle",nil)
sessionMode.SessionOwned=false
corpse:SetAttribute("EquippedWeaponSlug","bow")
assert(isOk(town,"square") and player.Character:GetAttribute("EquippedWeaponSlug")=="bow")
reset("DeathIdle",nil)
testMode=true
assert(not home() and not corpse.dead)
assert(isOk(town,"arena"))
print("death respawn: exact corpse, explicit town/home, authority, equipment before publish, rejection, retry, and test isolation PASS")
`,
    ].join("\n");
    await engine.loadstring(scenario, "death-respawn", true)();
} finally { engine.destroy(); }
