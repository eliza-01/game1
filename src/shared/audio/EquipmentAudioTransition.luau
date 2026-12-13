-- Pure contract shared by the authoritative producer and presentation consumer.
local Transition={}
Transition.Attribute="Game1EquipmentAudioState"
function Transition.Identity(kind,slug)
    if slug=="" or kind=="" or kind=="hands" then return "hands","" end
    assert(not kind:find("|",1,true) and not slug:find("|",1,true),"Invalid equipment identity")
    return kind,slug
end
function Transition.Decode(packet)
    if type(packet)~="string" then return nil end
    local mode,seq,oldKind,oldSlug,kind,slug=packet:match("^([sp])|(%d+)|([^|]+)|([^|]*)|([^|]+)|([^|]*)$")
    if not mode then return nil end
    return {audible=mode=="p",sequence=tonumber(seq),oldKind=oldKind,oldSlug=oldSlug,kind=kind,slug=slug}
end
function Transition.Commit(previous,kind,slug,silent)
    kind,slug=Transition.Identity(kind,slug)
    local old=Transition.Decode(previous)
    if old and old.kind==kind and old.slug==slug then return nil end
    local mode=(silent or not old) and "s" or "p"
    return table.concat({mode,tostring(old and old.sequence+1 or 1),old and old.kind or "hands",old and old.slug or "",kind,slug},"|")
end
function Transition.Emit(packet,emit)
    if not packet or not packet.audible then return end
    if packet.oldKind~="hands" and packet.oldSlug~="" then emit("unequip",packet.oldKind) end
    if packet.kind~="hands" and packet.slug~="" then emit("equip",packet.kind) end
end
return table.freeze(Transition)
