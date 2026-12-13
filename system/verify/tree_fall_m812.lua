-- Real presentation code; mocked native CFrame/Tween/Model, not native playback.
table.freeze=function(t)return t end
local V={};V.__index=function(t,k)
 if k=='Unit' then return t*(1/math.sqrt(t.X*t.X+t.Y*t.Y+t.Z*t.Z)) end
 return V[k]
end
local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
V.__add=function(a,b)return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
V.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
V.__mul=function(a,b)return v(a.X*b,a.Y*b,a.Z*b)end
function V:Dot(b)return self.X*b.X+self.Y*b.Y+self.Z*b.Z end
function V:Cross(b)return v(self.Y*b.Z-self.Z*b.Y,self.Z*b.X-self.X*b.Z,self.X*b.Y-self.Y*b.X)end
Vector3={new=v}
local C={};C.__index=C
local function cf(p,r,u,z)return setmetatable({Position=p,RightVector=r or v(1,0,0),UpVector=u or v(0,1,0),LookVector=(z or v(0,0,1))*-1},C)end
function C:rotate(a)return self.RightVector*a.X+self.UpVector*a.Y+self.LookVector*(-a.Z)end
C.__mul=function(a,b)return cf(a.Position+a:rotate(b.Position),a:rotate(b.RightVector),a:rotate(b.UpVector),a:rotate(b.LookVector)*-1)end
C.__add=function(a,b)return cf(a.Position+b,a.RightVector,a.UpVector,a.LookVector*-1)end
CFrame={new=function(a)return cf(a)end,fromAxisAngle=function(axis,angle)
 local function rot(p)return p*math.cos(angle)+axis:Cross(p)*math.sin(angle)+axis*(axis:Dot(p)*(1-math.cos(angle)))end
 return cf(v(0,0,0),rot(v(1,0,0)),rot(v(0,1,0)),rot(v(0,0,1)))
end}
local function signal()
 local s={handlers={}}
 function s:Connect(fn)self.handlers[fn]=true;return {Disconnect=function()self.handlers[fn]=nil end}end
 function s:Fire(...)
  local pending={};for fn in pairs(self.handlers)do pending[#pending+1]=fn end
  for _,fn in ipairs(pending)do if self.handlers[fn]then fn(...)end end
 end
 return s
end
local values,tweens,timers={},{},{}
local now=0
task={delay=function(seconds,fn)
 local t={at=now+seconds,fn=fn};timers[#timers+1]=t;return t
end,cancel=function(t)t.cancelled=true end}
local function advanceTime(seconds)
 now=now+seconds
 for _,t in ipairs(timers)do
  if not t.cancelled and not t.done and t.at<=now then t.done=true;t.fn() end
 end
end
Instance={new=function(kind)
 assert(kind=='NumberValue');local o={Value=0,changed=signal()};values[#values+1]=o
 function o:GetPropertyChangedSignal(k)assert(k=='Value');return self.changed end
 function o:Destroy()self.destroyed=true end
 return o
end}
Enum={EasingStyle={Quad='Quad',Sine='Sine'},EasingDirection={In='In',InOut='InOut'},PlaybackState={Completed='completed'}}
TweenInfo={new=function(seconds,style,direction)return {seconds=seconds,style=style,direction=direction}end}
local TS={}
function TS:Create(value,info,goal)
 assert(goal.Value==1);local t={value=value,info=info,Completed=signal()};tweens[#tweens+1]=t
 function t:Play()self.playing=true end
 function t:Cancel()self.cancelled=true;self.Completed:Fire('cancelled')end
 function t:Destroy()self.destroyed=true end
 function t:advance(alpha)assert(self.playing and not self.destroyed);self.value.Value=alpha;self.value.changed:Fire();if alpha==1 then self.Completed:Fire('completed') end end
 return t
end
local function folder(t)t.WaitForChild=function(self,k)return assert(self[k],k)end;return t end
local config=dofile('src/shared/combat/EntityLifecycleConfig.luau')
local RS=folder{Game1Shared=folder{combat=folder{EntityLifecycleConfig=config}}}
game={GetService=function(_,k)return ({TweenService=TS,ReplicatedStorage=RS})[k] end};require=function(t)return t end
local P=dofile('src/server/gathering/TreeFallPresentation.luau')
local function modelAt()
 local model={Parent=true,pivot=cf(v(1,3,4))}
 local mesh={CFrame=cf(v(2,5,4)),Position=v(2,5,4),Size=v(2,10,4)}
 local offset=cf(v(1,2,0))
 function model:GetPivot()return self.pivot end
 function model:PivotTo(p)self.pivot=p;mesh.CFrame=p*offset;mesh.Position=mesh.CFrame.Position end
 return model,mesh
end
local function near(a,b)assert(math.abs(a-b)<1e-7,tostring(a)..' ~= '..tostring(b))end
for _,direction in ipairs({v(1,0,0),v(-1,0,0),v(0,0,1),v(0,0,-1),v(1,0,1).Unit})do
 local model,mesh=modelAt();local done=0;local n=#tweens
 local cancel=P.Begin(model,mesh,direction,function()done=done+1 end)
 assert(#tweens==n+1 and tweens[n+1].info.seconds==1.2)
 tweens[n+1]:advance(.5)
 near(mesh.Position.Y,5*math.sqrt(.5));near((mesh.Position-v(2,0,4)):Dot(direction),5*math.sqrt(.5))
 tweens[n+1]:advance(1)
 near(mesh.Position.Y,0);near((mesh.Position-v(2,0,4)):Dot(direction),5)
 near(mesh.CFrame.UpVector:Dot(direction),1)
 assert(done==0 and #tweens==n+1)
 local fallen=model:GetPivot()
 advanceTime(1);assert(done==0 and #tweens==n+1 and model:GetPivot()==fallen)
 advanceTime(.99);assert(done==0 and #tweens==n+1 and model:GetPivot()==fallen)
 advanceTime(.02)
 assert(done==0 and #tweens==n+2 and tweens[n+2].info.seconds==config.DeathIdleSinkSeconds)
 local sunk=tweens[n+2];sunk:advance(.5);assert(mesh.Position.Y<0 and done==0)
 sunk:advance(1)
 local halfY=(math.abs(mesh.CFrame.RightVector.Y)*2+math.abs(mesh.CFrame.UpVector.Y)*10+math.abs(mesh.CFrame.LookVector.Y)*4)/2
 assert(mesh.Position.Y+halfY<=-config.CorpseSinkPaddingStuds+1e-7 and done==1)
 assert(values[#values].destroyed and sunk.destroyed and tweens[n+1].destroyed)
 cancel();assert(done==1)
end
local model,mesh=modelAt();local done=0
local cancel=P.Begin(model,mesh,v(1,0,0),function()done=done+1 end)
local t=tweens[#tweens];t:advance(.3);cancel();cancel()
assert(t.cancelled and t.destroyed and values[#values].destroyed and done==0)
model,mesh=modelAt();cancel=P.Begin(model,mesh,v(1,0,0),function()done=done+1 end)
tweens[#tweens]:advance(1);local pending=timers[#timers];local count=#tweens;cancel();advanceTime(3)
assert(pending.cancelled and #tweens==count and done==0 and values[#values].destroyed)
model,mesh=modelAt();cancel=P.Begin(model,mesh,v(1,0,0),function()done=done+1 end)
tweens[#tweens]:advance(1);advanceTime(2);t=tweens[#tweens];cancel()
assert(t.cancelled and t.destroyed and done==0)
model,mesh=modelAt();cancel=P.Begin(model,mesh,v(1,0,0),function()done=done+1 end)
tweens[#tweens]:advance(1);model.Parent=nil;count=#tweens;advanceTime(2)
assert(#tweens==count and done==0 and values[#values].destroyed)
print('M815 real fall presentation: five directions, 2 s grounded hold, full burial, cancel all stages PASS')
