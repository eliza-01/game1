-- Execute the actual shared pose and editor module using a small rigid-transform
-- mock. Roblox native CFrame / Model semantics still need Studio acceptance.
local V, C = {}, {}
local function vec(x,y,z) return setmetatable({X=x,Y=y,Z=z},V) end
function V:Dot(b) return self.X*b.X+self.Y*b.Y+self.Z*b.Z end
function V:Cross(b) return vec(self.Y*b.Z-self.Z*b.Y,self.Z*b.X-self.X*b.Z,self.X*b.Y-self.Y*b.X) end
V.__index=function(a,k)
    if k=='Magnitude' then return math.sqrt(a:Dot(a)) end
    if k=='Unit' then return a*(1/a.Magnitude) end
    return V[k]
end
V.__add=function(a,b) return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
V.__sub=function(a,b) return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
V.__unm=function(a) return a*(-1) end
V.__mul=function(a,b) return vec(a.X*b,a.Y*b,a.Z*b) end
Vector3={new=vec,xAxis=vec(1,0,0),yAxis=vec(0,1,0),zAxis=vec(0,0,1)}
local function frame(p,x,y,z) return setmetatable({Position=p,XVector=x,YVector=y,ZVector=z},C) end
C.__index=C
function C:VectorToWorldSpace(v) return self.XVector*v.X+self.YVector*v.Y+self.ZVector*v.Z end
function C:PointToWorldSpace(v) return self.Position+self:VectorToWorldSpace(v) end
function C:ToObjectSpace(b)
    local function localV(v) return vec(self.XVector:Dot(v),self.YVector:Dot(v),self.ZVector:Dot(v)) end
    return frame(localV(b.Position-self.Position),localV(b.XVector),localV(b.YVector),localV(b.ZVector))
end
function C:ToAxisAngle()
    return Vector3.xAxis, math.acos(math.max(-1,math.min(1,(self.XVector.X+self.YVector.Y+self.ZVector.Z-1)/2)))
end
C.__mul=function(a,b) return frame(a:PointToWorldSpace(b.Position),a:VectorToWorldSpace(b.XVector),a:VectorToWorldSpace(b.YVector),a:VectorToWorldSpace(b.ZVector)) end
CFrame={fromMatrix=frame,new=function(p) return frame(p or vec(0,0,0),Vector3.xAxis,Vector3.yAxis,Vector3.zAxis) end}
CFrame.identity=CFrame.new()
function CFrame.fromAxisAngle(axis,angle)
    local function rot(v) return v*math.cos(angle)+axis:Cross(v)*math.sin(angle)+axis*(axis:Dot(v)*(1-math.cos(angle))) end
    return frame(vec(0,0,0),rot(Vector3.xAxis),rot(Vector3.yAxis),rot(Vector3.zAxis))
end
math.clamp=function(x,a,b) return math.max(a,math.min(b,x)) end
table.freeze=function(t) return t end
function typeof(v) if getmetatable(v)==V then return 'Vector3' end return type(v) end
local warnings=0
function warn(_) warnings=warnings+1 end
Enum={FinishRecordingOperation={Commit='commit',Cancel='cancel'}}
local pose=assert(loadfile('src/shared/world/LandscapeSuspensionPose.luau'))()
local f=assert(io.open('system/studio-plugin/fire-tuner/fire_suspension.lua')); local source=f:read('*a'); f:close()
source=source:gsub('__GAME1_SUSPENSION_POSE__','TEST_POSE')
TEST_POSE=pose
source=source:gsub("__GAME1_SYSTEM_FOLDERS__","TEST_FOLDERS")
TEST_FOLDERS=assert(loadfile("src/shared/world/WorkspaceSystemFolders.luau"))()
local sync=assert(load(source))()
local function near(a,b) assert((a-b).Magnitude<0.00001) end
local anchor=vec(10,20,30)
local function makeModel(rope, orientation, slug, sway)
    local pivot=CFrame.new(anchor+rope)*orientation
    local line={Size=vec(rope.Magnitude,.05,.07),CFrame=CFrame.new(anchor+rope*.5),IsA=function(_,c)return c=='Part' end,GetAttribute=function(_,k)return k=='Game1LandscapeAttachment' end}
    local proxy={CFrame=pivot*CFrame.new(vec(0,-2,0)),IsA=function(_,c)return c=='BasePart' end,GetAttribute=function(_,k)return k=='Game1LandscapeSwayTarget' end}
    proxy.Position=proxy.CFrame.Position
    local attrs={LandscapeAuthoringTool='Game1LandscapePainter',LandscapeAssetSlug=slug,LandscapeTetherEnabled=true,LandscapeSwayEnabled=sway,LandscapeSurfacePoint=anchor,LandscapeAnchorKind='surface'}
    local model={pivot=pivot,line=line,proxy=proxy,attrs=attrs,moves=0}
    function model:IsA(c)return c=='Model' end
    function model:GetAttribute(k)return self.attrs[k] end
    function model:GetPivot()return self.pivot end
    function model:GetFullName()return self.attrs.LandscapeAssetSlug end
    function model:FindFirstChild(k) if k=='LandscapeAttachmentLine' then return self.line elseif k=='LandscapeSwayTarget' then return self.proxy end end
    function model:PivotTo(new)
        self.line.CFrame=new*self.pivot:ToObjectSpace(self.line.CFrame)
        self.proxy.CFrame=new*self.pivot:ToObjectSpace(self.proxy.CFrame)
        self.proxy.Position=self.proxy.CFrame.Position
        self.pivot=new; self.moves=self.moves+1
    end
    return model
end
local a=makeModel(vec(3,0,0),CFrame.fromAxisAngle(Vector3.zAxis,math.pi/2),'lantern_01',true)
local b=makeModel(vec(0,3,0),CFrame.fromAxisAngle(Vector3.xAxis,math.pi),'lantern_02',true)
local c=makeModel(vec(0,-3,0),CFrame.identity,'lantern_03',false)
local d=makeModel(vec(3,0,0),CFrame.identity,'sign_01',true)
local e=makeModel(vec(0,-3,0),CFrame.identity,'lantern_04',true); e.attrs.LandscapeSurfacePoint=nil
local folder={IsA=function(_,c)return c=="Folder" end,GetDescendants=function()return {a,b,c,d,e}end}
local world={FindFirstChild=function(_,name)if name=='Game1LandscapeDecor' then return folder end end}
local history={begins=0,commits=0,cancels=0}
function history:TryBeginRecording() self.begins=self.begins+1;return 'record' end
function history:FinishRecording(_,op) if op=='commit' then self.commits=self.commits+1 else self.cancels=self.cancels+1 end end
assert(sync.Sync(world,history)=='Synced: 2 · unchanged: 0 · skipped: 1')
for _,m in ipairs({a,b}) do
    near(m.pivot.Position,anchor+vec(0,-3,0))
    near(m.proxy.Position,m.pivot.Position+vec(0,-2,0))
    near(m.line.CFrame.Position,anchor+vec(0,-1.5,0))
    near(m.line.CFrame.XVector,vec(0,-1,0))
    assert(math.abs(m.line.Size.X-3)<1e-8 and m.line.Size.Y==.05 and m.line.Size.Z==.07)
    assert(m.attrs.LandscapeSurfacePoint==anchor)
end
assert(c.moves==0 and d.moves==0 and e.moves==0)
assert(sync.Sync(world,history)=='Synced: 0 · unchanged: 2 · skipped: 1')
assert(history.begins==1 and history.commits==1 and warnings==2)
print('M719 shared gravity + editor scope + idempotence PASS')
