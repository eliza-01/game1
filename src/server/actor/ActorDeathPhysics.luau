-- Terminal physical ownership for MNPC. The death clip/hold and corpse sink
-- remain separate. No per-frame writes, no rotation forced on visual bones.
local Collision = require(script.Parent:WaitForChild("ActorCollisionPolicy"))
local Physics = {}
function Physics.Lock(model: Model, root: BasePart?)
    if root and root.Parent then
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        root.Anchored = true
    end
    Collision.MakePhantom(model)
end
return table.freeze(Physics)
