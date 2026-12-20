// Production local copy and cast playback with asymmetric joint/pose doubles.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { LuauState } from 'luau-web';

const read = file => readFileSync(new URL('../../'+file,import.meta.url), 'utf8');
const specs = String.raw`
local function signal()
    local callbacks = {}
    return {
        Connect=function(_,fn) callbacks[fn]=true;return {Disconnect=function()callbacks[fn]=nil end} end,
        Fire=function(_,...) for fn in pairs(table.clone(callbacks)) do fn(...) end end,
        Count=function() local n=0 for _ in pairs(callbacks) do n+=1 end return n end,
    }
end

-- An independent 3D rigid frame with noncommuting rotation and translation.
local vmt={}
local function vector(x,y,z)return setmetatable({X=x,Y=y,Z=z},vmt) end
vmt.__index=function(v,key)
    if key=="Magnitude" then return math.sqrt(v.X^2+v.Y^2+v.Z^2) end
    if key=="Unit" then local n=v.Magnitude;return vector(v.X/n,v.Y/n,v.Z/n) end
end
local Vector3={new=vector,yAxis=vector(0,1,0),one=vector(1,1,1)}
local mt={}
local function frame(x,y,z,r)
    return setmetatable({x=x,y=y,z=z,r=r},mt)
end
local identity={1,0,0,0,1,0,0,0,1}
local function axisAngle(v,a)
    local x,y,z,c,s=v.X,v.Y,v.Z,math.cos(a),math.sin(a)
    local t=1-c
    return frame(0,0,0,{t*x*x+c,t*x*y-s*z,t*x*z+s*y,t*x*y+s*z,t*y*y+c,t*y*z-s*x,t*x*z-s*y,t*y*z+s*x,t*z*z+c})
end
local function pose(x,y,a)
    return frame(x,y,0,axisAngle(vector(0,0,1),a).r)
end
local CFrame={new=function(v)return frame(v.X,v.Y,v.Z,identity)end,fromAxisAngle=axisAngle,identity=frame(0,0,0,identity),
    Angles=function(x,y,z) return axisAngle(vector(1,0,0),x)*axisAngle(vector(0,1,0),y)*axisAngle(vector(0,0,1),z) end}
local function typeof(v) return if getmetatable(v)==mt then "CFrame" else type(v) end
function mt.__mul(a,b)
    local u,v=a.r,b.r
    local out={}
    for i=0,2 do
        for j=1,3 do
            out[3*i+j]=u[3*i+1]*v[j]+u[3*i+2]*v[3+j]+u[3*i+3]*v[6+j]
        end
    end
    return frame(a.x+u[1]*b.x+u[2]*b.y+u[3]*b.z,a.y+u[4]*b.x+u[5]*b.y+u[6]*b.z,
        a.z+u[7]*b.x+u[8]*b.y+u[9]*b.z,out)
end
mt.__index=function(a,key)
    local r=a.r
    if key=="Inverse" then return function(self)
        return frame(-r[1]*self.x-r[4]*self.y-r[7]*self.z,-r[2]*self.x-r[5]*self.y-r[8]*self.z,
            -r[3]*self.x-r[6]*self.y-r[9]*self.z,{r[1],r[4],r[7],r[2],r[5],r[8],r[3],r[6],r[9]})
    end end
    if key=="ToObjectSpace" then return function(self, other) return self:Inverse()*other end end
    if key=="Rotation" then return frame(0,0,0,r) end
    if key=="Position" then return vector(a.x,a.y,a.z) end
    if key=="RightVector" then return vector(r[1],r[4],r[7]) end
    if key=="LookVector" then return vector(-r[3],-r[6],-r[9]) end
    if key=="UpVector" then return vector(r[2],r[5],r[8]) end
end
local function near(a,b) return math.abs(a-b)<1e-8 end
local function samePoint(a,b) return near(a.X,b.X) and near(a.Y,b.Y) and near(a.Z,b.Z) end
local function same(a,b)
    if not samePoint(a.Position,b.Position) then return false end
    for i=1,9 do if not near(a.r[i],b.r[i]) then return false end end
    return true
end

local added=0
local function instance(kind)
    added+=1
    local props={Name=kind,ClassName=kind,attributes={},tags={},children={},LocalTransparencyModifier=0,Transparency=0,
        CFrame=pose(0,0,0),WorldPivot=pose(0,0,0),Archivable=true,Enabled=true,
        ChildAdded=signal(),ChildRemoved=signal(),DescendantAdded=signal(),DescendantRemoving=signal()}
    return setmetatable({},{
        __index=function(self,key)
            if key=="IsA" then return function(_,test)return kind==test or
                test=="BasePart" and (kind=="Part" or kind=="MeshPart") or test=="Attachment" and kind=="Bone"
                or test=="DataModelMesh" and kind=="SpecialMesh" end end
            if key=="GetPivot" then return function() return props.WorldPivot end end
            if key=="ClearAllChildren" then return function()
                for _, child in ipairs(table.clone(props.children)) do child:Destroy() end
            end end
            if key=="IsDescendantOf" then return function(_,ancestor)
                local cur=self.Parent
                while cur do if cur==ancestor then return true end;cur=cur.Parent end
                return false
            end end
            if key=="FindFirstChild" then return function(_,name,recursive)
                for _,ch in ipairs(if recursive then self:GetDescendants() else props.children) do
                    if ch.Name==name then return ch end
                end
            end end
            if key=="GetChildren" then return function()return table.clone(props.children) end end
            if key=="GetDescendants" then return function()
                local all={}
                local function walk(node)
                    for _,ch in ipairs(node:GetChildren()) do table.insert(all,ch);walk(ch) end
                end
                walk(self);return all
            end end
            if key=="GetAttribute" then return function(_,n)return props.attributes[n] end end
            if key=="GetAttributes" then return function()return table.clone(props.attributes) end end
            if key=="SetAttribute" then return function(_,n,val)props.attributes[n]=val end end
            if key=="GetTags" then return function()return table.clone(props.tags) end end
            if key=="AddTag" then return function(_,t)table.insert(props.tags,t) end end
            if key=="RemoveTag" then return function(_,t)table.remove(props.tags,table.find(props.tags,t)) end end
            if key=="Clone" then return function()
                if not props.Archivable then return nil end
                local clone=instance(kind)
                local excluded={Parent=true,attributes=true,tags=true,children=true,ChildAdded=true,ChildRemoved=true,
                    DescendantAdded=true,DescendantRemoving=true}
                for k,v in pairs(props) do if not excluded[k] then clone[k]=v end end
                for n,val in pairs(props.attributes) do clone:SetAttribute(n,val) end
                for _,tag in ipairs(props.tags) do clone:AddTag(tag) end
                for _,child in ipairs(props.children) do
                    local copied=child:Clone()
                    if copied then copied.Parent=clone end
                end
                return clone
            end end
            if key=="PivotTo" then return function(_,frame)
                local delta=frame*props.WorldPivot:Inverse()
                for _,node in ipairs(self:GetDescendants()) do
                    if node:IsA("BasePart") then node.CFrame=delta*node.CFrame end
                end
                props.WorldPivot=frame
            end end
            if key=="Destroy" then return function()
                for _,ch in ipairs(table.clone(props.children)) do ch:Destroy() end
                self.Parent=nil; self.Destroyed=true
            end end
            return props[key]
        end,
        __newindex=function(self,key,value)
            if key~="Parent" then props[key]=value;return end
            local initial=props.Parent
            if initial then
                table.remove(initial.children, table.find(initial.children,self))
                props.Parent=nil
                initial.ChildRemoved:Fire(self)
                local cur=initial
                while cur do cur.DescendantRemoving:Fire(self);cur=cur.Parent end
            end
            props.Parent=value
            if value then
                table.insert(value.children,self);value.ChildAdded:Fire(self)
                local cur=value
                while cur do cur.DescendantAdded:Fire(self);cur=cur.Parent end
            end
        end,
    })
end
local Instance={new=instance}
local run={PreRender=signal()}
local workspace=instance("Workspace")
local actor=instance("Model"); actor.Parent=workspace;actor:SetAttribute("LifeState","Alive")
local other=instance("Model"); other.Parent=workspace;other:SetAttribute("LifeState","Alive")
local player={Character=actor}
local facing=instance("Part");facing.Name="RootCollider";facing.Parent=actor
local visual=instance("Model");visual.Name="Visual";visual.Parent=actor
local carrier=instance("MeshPart");carrier.Parent=visual
local forearm=instance("Bone");forearm.Parent=carrier
local function bind(name, hand, parent, frame)
    local bone=instance("Bone");bone.Name=hand;bone.Parent=parent
    bone.CFrame=pose(.6,-1,.3);bone.Transform=pose(0,0,0);bone.TransformedWorldCFrame=frame*bone.CFrame
    local endpoint=parent
    if not parent:IsA("Bone") then
        endpoint=instance("Attachment");endpoint.Name="Game1RigidEquipmentRootSocket";endpoint.Parent=parent
        endpoint.WorldCFrame=frame
    else
        endpoint.TransformedWorldCFrame=frame
    end
    local model=instance("Model");model.Name=name;model.Parent=actor
    model:SetAttribute("Game1RigidEquipment",true);model:SetAttribute("Game1WeaponAttachment",true)
    model:SetAttribute("WeaponTargetBoneName",hand)
    local root=instance("MeshPart");root.Name="Sword";root.Parent=model;root:AddTag("WorldEquipment")
    root:SetAttribute("OriginalOnly",true);root.LocalTransparencyModifier=.3;root.Anchored=false
    local skin=instance("SurfaceAppearance");skin.Parent=root
    local script=instance("Script");script.Parent=root
    local hit=instance("Part");hit.Name="HiddenAnchor";hit.Transparency=1;hit.Parent=model
    local piece=instance("Part");piece.Name="Hilt";piece.Parent=model
    local weld=instance("WeldConstraint");weld.Parent=piece
    local grip=instance("Attachment");grip.Name="Game1RigidEquipmentGrip";grip.Parent=root
    local canonical=pose(0,0,-math.pi/2)
    local authored=pose(.5,.2,.4)
    grip.CFrame=authored*(bone.CFrame*canonical):Inverse()
    local joint=instance("RigidConstraint");joint.Name="Game1RigidEquipmentJoint";joint.Parent=root
    joint:SetAttribute("Game1EquipmentKind","weapon");joint:SetAttribute("Game1AuthoredSocketName",hand)
    joint.Attachment0=endpoint;joint.Attachment1=grip
    model.PrimaryPart=root;root.CFrame=frame*grip.CFrame:Inverse()
    local detail=pose(1,.2,-.4);piece.CFrame=root.CFrame*detail
    return {bone=bone,model=model,root=root,detail=detail,script=script,joint=joint,grip=grip,piece=piece,
        parentFrame=frame,authored=authored,canonical=canonical,rootFrame=root.CFrame}
end
local right=bind("EquippedWeapon","weapon_grip_r",forearm,pose(3,1,.6))
local left=bind("EquippedWeaponLeft","weapon_grip_l",carrier,pose(-2,1,-.8))

local function loadVisibility()
__VISIBILITY__
end
local visibility=loadVisibility()
local mountToken, visibilityToken, spatialToken={},{},{}
local actorPath={WaitForChild=function()return visibilityToken end}
local rigPath={WaitForChild=function()return mountToken end}
local spatialPath={WaitForChild=function()return spatialToken end}
local modulePath={WaitForChild=function(self,name)
    assert(name=="Game1Shared" or name=="rig" or name=="character")
    return if name=="rig" then rigPath elseif name=="character" then spatialPath else self
end}
local script={Parent={Parent={WaitForChild=function()return actorPath end}}}
local mounts={FindBone=function(model,name)
    return model:FindFirstChild("Visual"):FindFirstChild(name,true)
end,SocketFrame=function(socket,kind,animated)
    assert(kind=="weapon" and animated)
    local p=socket.Parent
    local contact=if p:IsA("Bone") then p.TransformedWorldCFrame*socket.CFrame else socket.WorldCFrame
    return contact*socket.Transform.Rotation*CFrame.Angles(-math.pi/2,0,0)
end}
local game={GetService=function(_,key)return if key=="RunService" then run else modulePath end}
local function require(ref)
    if ref==visibilityToken then return visibility end
    if ref==spatialToken then return {Get=function(owner)assert(owner==player);return actor:FindFirstChild("RootCollider")end} end
    assert(ref==mountToken);return mounts
end
local function loadGrip()
__GRIP__
end
local function loadPlayback()
__PLAYBACK__
end
local function loadSword()
__SWORD__
end
local Enum={Material={Neon="Neon"}}
local function loadSource(weapons)
    local script={Parent={Parent={WaitForChild=function() return {WaitForChild=function() end} end}}}
    local function require() return weapons end
__SOURCE__
end
local G, P, Sword=loadGrip(),loadPlayback(),loadSword()
assert(G.Play(player,other)==nil)
local clock=0
local function retry(actorArg)
    return {Length=0,IsPlaying=false,Looped=true,TimePosition=0,
        Play=function(self) self.IsPlaying=true;self.TimePosition=0 end,
        AdjustSpeed=function(self,speed) self.Speed=speed end,
        AdjustWeight=function(self,weight) self.Weight=weight end,
        Stop=function(self) self.IsPlaying=false end}
end
local t=retry()
local n=0
local playback=assert(P.Create(t,1,5,function()return clock end,function()n+=1;return G.Play(player,actor)end))
assert(playback.Step(0) and n==0 and run.PreRender.Count()==0 and right.root.LocalTransparencyModifier==.3)
t.Length=.667
assert(playback.Step(0) and n==1 and run.PreRender.Count()==1 and t.IsPlaying)
assert(not workspace:FindFirstChild("LocalCastWeaponVisuals") and right.root.LocalTransparencyModifier==.3)
run.PreRender:Fire()
local group=assert(workspace:FindFirstChild("LocalCastWeaponVisuals"))
local copies=group:GetChildren()
assert(#copies==2 and #copies[1]:GetChildren()==2 and #copies[2]:GetChildren()==2)
for i,src in ipairs({right,left}) do
    local copy=copies[i]
    local root=assert(copy:FindFirstChild("Sword"))
    local hilt=assert(copy:FindFirstChild("Hilt"))
    assert(same(root.CFrame,src.rootFrame) and same(hilt.CFrame,src.rootFrame*src.detail))
    assert(root:FindFirstChild("SurfaceAppearance") and #root:GetChildren()==1 and #hilt:GetChildren()==0)
    assert(#root:GetTags()==0 and next(root:GetAttributes())==nil and src.script.Parent==src.root)
    assert(root.Anchored and not root.CanCollide and not root.CanTouch and not root.CanQuery)
    assert(root.LocalTransparencyModifier==.3 and src.root.LocalTransparencyModifier==1)
    assert(src.joint.Parent==src.root and src.joint.Attachment1==src.grip and not src.root.Anchored)
    src.bone.Transform=pose(-.7,1.5,0) -- model is still on the bind contact despite displaced debug Bone
    src.bone.TransformedWorldCFrame=src.parentFrame*src.bone.CFrame*src.bone.Transform
    run.PreRender:Fire()
    assert(same(root.CFrame,src.rootFrame))
    local transform=pose(-.7,1.5,.9)
    local movedParent=pose(4,-2,-.4)*src.parentFrame
    local endpoint=src.joint.Attachment0
    if endpoint:IsA("Bone") then endpoint.TransformedWorldCFrame=movedParent else endpoint.WorldCFrame=movedParent end
    src.bone.Transform=transform
    src.bone.TransformedWorldCFrame=movedParent*src.bone.CFrame*transform
    local bind=movedParent*src.bone.CFrame
    local expected=bind*transform.Rotation*src.canonical*src.authored:Inverse()
    run.PreRender:Fire()
    assert(same(root.CFrame,expected) and same(hilt.CFrame,expected*src.detail))
    local gripWorld=root.CFrame*src.authored
    local nativeGrip=bind*src.canonical
    assert(math.abs(gripWorld.x-nativeGrip.x)<1e-8 and math.abs(gripWorld.y-nativeGrip.y)<1e-8)
    assert(not same(gripWorld,nativeGrip) and same(src.root.CFrame,src.rootFrame))
end
local another={}
visibility.Set(right.root,another,true)
run.PreRender:Fire();assert(copies[1]:FindFirstChild("Sword").LocalTransparencyModifier==1)
clock=.67;t.TimePosition=.665
assert(playback.Step(.033) and t.Speed==0 and t.IsPlaying)
run.PreRender:Fire();assert(group.Parent==workspace and run.PreRender.Count()==1 and n==1)
clock=5
assert(not playback.Step(.033));playback.Stop(0);playback.Stop(0)
assert(group.Destroyed and left.root.LocalTransparencyModifier==.3 and right.root.LocalTransparencyModifier==1
    and not t.IsPlaying and run.PreRender.Count()==0)
visibility.Set(right.root,another,false);assert(right.root.LocalTransparencyModifier==.3)

local default=assert(G.Play(player,actor,{pitch=0,yaw=0,roll=0}))
run.PreRender:Fire()
local baseline={}
for i,copy in ipairs(workspace:FindFirstChild("LocalCastWeaponVisuals"):GetChildren()) do
    baseline[i]=copy:FindFirstChild("Sword").CFrame
end
default()
local tilted=assert(G.Play(player,actor,{pitch=90}))
for i,yaw in ipairs({0,math.pi*.5,-math.pi*.5,math.rad(133)}) do
    local bank=if i==4 then math.pi*.5 else .3
    facing.CFrame=CFrame.fromAxisAngle(vector(0,1,0),yaw)*CFrame.fromAxisAngle(vector(0,0,1),bank)
    run.PreRender:Fire()
    assert(run.PreRender.Count()==1)
    local copies=workspace:FindFirstChild("LocalCastWeaponVisuals"):GetChildren()
    for hand, src in ipairs({right,left}) do
        local rendered=copies[hand]:FindFirstChild("Sword").CFrame
        local authored=src.authored
        local delta=rendered.Rotation*baseline[hand].Rotation:Inverse()
        local back=facing.CFrame.LookVector
        assert(samePoint(delta.UpVector,vector(-back.X,0,-back.Z)))
        assert(samePoint((rendered*authored).Position,(baseline[hand]*authored).Position))
        assert(not same(rendered,baseline[hand]) and same(src.root.CFrame,src.rootFrame))
    end
end
tilted()
assert(not workspace:FindFirstChild("LocalCastWeaponVisuals") and run.PreRender.Count()==0)
for _, value in ipairs({0,0/0,math.huge,200}) do
    local off=assert(G.Play(player,actor,{pitch=value,yaw=value,roll=value}))
    run.PreRender:Fire()
    local copies=workspace:FindFirstChild("LocalCastWeaponVisuals"):GetChildren()
    for i,copy in ipairs(copies) do assert(same(copy:FindFirstChild("Sword").CFrame,baseline[i])) end
    off()
end
-- Each axis has a direction and works on its own; composite order is fixed.
local camera=instance("Camera")
workspace.CurrentCamera=camera
local function orientation(offsets, heading, rightAxis, upAxis)
    facing.CFrame=CFrame.fromAxisAngle(Vector3.yAxis,heading)
    local release=assert(G.Play(player,actor,offsets))
    run.PreRender:Fire()
    assert(run.PreRender.Count()==1)
    local views=workspace:FindFirstChild("LocalCastWeaponVisuals"):GetChildren()
    for hand, src in ipairs({right,left}) do
        local copy=views[hand]:FindFirstChild("Sword")
        local rendered=copy.CFrame
        local delta=rendered.Rotation*baseline[hand].Rotation:Inverse()
        if rightAxis then assert(samePoint(delta.RightVector,rightAxis)) end
        assert(samePoint(delta.UpVector,upAxis))
        assert(samePoint((rendered*src.authored).Position,(baseline[hand]*src.authored).Position))
        camera.CFrame=CFrame.fromAxisAngle(vector(1,0,0),hand*.9)*CFrame.fromAxisAngle(Vector3.yAxis,heading+.3)
        run.PreRender:Fire()
        assert(same(copy.CFrame,rendered))
    end
    release()
end
orientation({yaw=90},math.rad(37),vector(0,0,-1),Vector3.yAxis)
orientation({yaw=-90},math.rad(-61),vector(0,0,1),Vector3.yAxis)
orientation({roll=90},0,nil,vector(1,0,0))
orientation({roll=-90},math.pi/2,nil,vector(0,0,1))
orientation({yaw=90,pitch=90,roll=90},0,vector(-1,0,0),vector(0,0,-1))
assert(run.PreRender.Count()==0)
local lostFacing=assert(G.Play(player,actor,{pitch=90,yaw=15,roll=23}))
run.PreRender:Fire()
facing.Parent=nil
run.PreRender:Fire()
assert(run.PreRender.Count()==0 and right.root.LocalTransparencyModifier==.3)
assert(G.Play(player,actor,{pitch=90})==nil and G.Play(player,actor,{roll=90})==nil)
facing.Parent=actor
lostFacing()

clock=0
local failed=retry()
failed.Length=.667
function failed:Play() end
playback=assert(P.Create(failed,1,5,function()return clock end,function()error("must not create a weapon visual")end))
assert(not playback.Step(0) and run.PreRender.Count()==0)
playback.Stop(0)

right.piece.Archivable=false
assert(not G.Play(player,actor) and right.root.LocalTransparencyModifier==.3 and run.PreRender.Count()==0)
right.piece.Archivable=true
local stop=assert(G.Play(player,actor))
run.PreRender:Fire()
assert(right.root.LocalTransparencyModifier==1)
local allocated=added
run.PreRender:Fire();run.PreRender:Fire()
assert(added==allocated)
left.model.Parent=nil
assert(right.root.LocalTransparencyModifier==.3 and left.root.LocalTransparencyModifier==.3 and run.PreRender.Count()==0)
stop()

stop=assert(G.Play(player,actor));run.PreRender:Fire();assert(right.root.LocalTransparencyModifier==1)
player.Character=other
run.PreRender:Fire()
assert(right.root.LocalTransparencyModifier==.3 and run.PreRender.Count()==0)
stop()
player.Character=actor
stop=assert(G.Play(player,actor));stop()
assert(right.root.LocalTransparencyModifier==.3 and run.PreRender.Count()==0)
right.model.Parent=nil
assert(not G.Play(player,actor) and run.PreRender.Count()==0)

-- An asymmetric tilted model and off-center grip catch model-pivot or
-- world-axis mistakes. The test drives the actual projection and client prop.
local sourceModel=instance("Model")
local basis=axisAngle(vector(1,0,0),.64)*pose(3,-1,.37)
sourceModel.WorldPivot=basis
local original=instance("MeshPart")
original.Name="newbie_sword_01.001";original.MeshId="rbxassetid://777";original.TextureID="rbxassetid://12345"
original.CFrame=basis*pose(1,.7,.21);original.Parent=sourceModel
original:SetAttribute("DoNotCopy",true);original:AddTag("WorldEquipment")
local skin=instance("SurfaceAppearance");skin.Parent=original
local decal=instance("Decal");decal.Parent=original
local scriptInModel=instance("Script");scriptInModel.Parent=original
local separate=instance("Part");separate.Parent=sourceModel
separate.CFrame=basis*pose(-.5,0,.2)
local mesh=instance("SpecialMesh");mesh.TextureId="rbxassetid://999";mesh.Parent=separate
local gripLocal=axisAngle(vector(0,1,0),.36)*pose(.3,.4,-.17)
local count=0
local service=loadSource({CloneCanonicalVisual=function(slug)
    count+=1;assert(slug=="newbie_sword_01");return sourceModel:Clone(),{WorldCFrame=basis*gripLocal}
end})
local replicated=instance("Folder")
service.Publish(replicated,"newbie_sword_01");service.Publish(replicated,"newbie_sword_01")
local folder=assert(replicated:FindFirstChild("Game1SkillVisuals"))
local source=assert(folder:FindFirstChild("newbie_sword_01"))
local clean=assert(source:FindFirstChild("newbie_sword_01.001"))
assert(count==1 and clean.MeshId==original.MeshId and clean.TextureID=="" and clean.Material=="Neon"
    and clean.MaterialVariant=="" and clean.Anchored and not clean.CanCollide and not clean.CanQuery and not clean.CanTouch)
assert(#clean:GetChildren()==0 and #clean:GetTags()==0 and next(clean:GetAttributes())==nil)
assert(source:FindFirstChild("Part"):FindFirstChild("SpecialMesh").TextureId=="")
assert(original.TextureID=="rbxassetid://12345" and skin.Parent==original and scriptInModel.Parent==original)
assert(Sword.Play(player,actor,nil,"gold")==nil and not workspace:FindFirstChild("LocalSweetHomeSword"))
assert(Sword.Play(player,other,source,"gold")==nil)
local rotation={rotationXDeg=180,rotationYDeg=0,rotationZDeg=0}
local endSword=assert(Sword.Play(player,actor,source,"custom-ring-color",rotation)) -- unarmed
local shown=assert(workspace:FindFirstChild("LocalSweetHomeSword"))
local blade=assert(shown:FindFirstChild("newbie_sword_01.001"))
assert(blade.Color=="custom-ring-color" and blade.TextureID=="" and blade.Material=="Neon")
local function checkContact()
    local contact=mounts.SocketFrame(right.bone,"weapon",true)
    local pos=contact.Position
    local plain=contact*gripLocal:Inverse()
    local independentlyFlipped=CFrame.new(pos)*axisAngle(plain.RightVector,math.pi)
        *CFrame.new(vector(-pos.X,-pos.Y,-pos.Z))*plain
    assert(same(shown.WorldPivot,independentlyFlipped))
    assert(samePoint((shown.WorldPivot*gripLocal).Position,contact.Position))
end
checkContact()
right.model.Parent=actor;left.model.Parent=actor
assert(right.root.LocalTransparencyModifier==1 and left.piece.LocalTransparencyModifier==1)
local persistent={}
visibility.Set(right.root,persistent,true)
forearm.TransformedWorldCFrame=axisAngle(vector(0,1,0),.9)*pose(8,3,-.13)
right.bone.Transform=axisAngle(vector(1,0,0),.47)*pose(2,1,-.38)
run.PreRender:Fire()
checkContact()
left.model.Parent=nil
assert(left.piece.LocalTransparencyModifier==0 and not shown.Destroyed)
endSword();endSword()
assert(shown.Destroyed and right.root.LocalTransparencyModifier==1 and run.PreRender.Count()==0)
visibility.Set(right.root,persistent,false);assert(right.root.LocalTransparencyModifier==.3)
assert(Sword.Play(player,actor,source,"gold",rotation))
player.Character=other
run.PreRender:Fire()
assert(right.root.LocalTransparencyModifier==.3 and run.PreRender.Count()==0)
player.Character=actor
local custom=assert(Sword.Play(player,actor,source,"gold",{rotationXDeg=0,rotationYDeg=-63,rotationZDeg=0}))
shown=assert(workspace:FindFirstChild("LocalSweetHomeSword"))
local contact=mounts.SocketFrame(right.bone,"weapon",true)
local pos=contact.Position
local plain=contact*gripLocal:Inverse()
local expected=CFrame.new(pos)*axisAngle(plain.UpVector,math.rad(-63))
    *CFrame.new(vector(-pos.X,-pos.Y,-pos.Z))*plain
assert(same(shown.WorldPivot,expected) and samePoint((shown.WorldPivot*gripLocal).Position,pos))
custom()

clock=0
local track=retry()
track.Length=1.2
local play=assert(P.Create(track,1,3,function()return clock end,nil,2))
assert(play.Step(0) and track.IsPlaying)
track.TimePosition=track.Length-.002
clock=1.2
assert(play.Step(.033) and track.Speed==0)
local held=track.TimePosition
clock=3.15 -- nominal cast expiry before resolved
assert(play.Step(.033) and track.IsPlaying)
local tBack=assert(play.Reverse())
assert(track.TimePosition==held and track.Speed==-1 and tBack>=held)
assert(play.Reverse()==nil)
clock+=tBack+.01
assert(not play.Step(.033));play.Stop(0);assert(not track.IsPlaying)

clock=0
local notLoaded=retry()
play=assert(P.Create(notLoaded,1,3,function()return clock end,nil,2))
clock=3.2;notLoaded.Length=1.1
assert(play.Step(0) and not notLoaded.IsPlaying and play.Reverse()==nil)
clock=5.1;assert(not play.Step(0))
return true
`;
const vm = await LuauState.createAsync();
try {
    const code = specs
        .replace('__VISIBILITY__',read('src/client/actor/ActorLocalVisibility.luau'))
        .replace('__GRIP__',read('src/client/character/SkillCastWeaponVisual.luau'))
        .replace('__PLAYBACK__',read('src/client/character/animation/SkillCastPlayback.luau'))
        .replace('__SWORD__',read('src/client/character/SweetHomeSwordVisual.luau'))
        .replace('__SOURCE__',read('src/server/character/SkillCastVisualSource.luau'));
    assert.deepEqual(await vm.loadstring(code,'skill-cast-weapon-visual',true)(),[true]);
    console.log('PASS: ordinary cast grip regressions; real sword projection, texture removal, precise local X about grip, unarmed/dual/replaced gear restore, held and reversed cast track');
} finally { vm.destroy(); }
