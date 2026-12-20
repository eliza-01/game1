// Production cast VFX/pose lifecycle driven by local Roblox doubles.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const source = path => readFileSync(new URL('../../'+path,import.meta.url), 'utf8');
const sigil = source('src/client/character/SweetHomeSigil.luau');
const playback = source('src/client/character/animation/SkillCastPlayback.luau');
const code = `
local function signal()
    local callbacks = {}
    return {
        Connect=function(_,fn) callbacks[fn]=true;return {Disconnect=function()callbacks[fn]=nil end} end,
        Fire=function(_,...) for fn in pairs(table.clone(callbacks)) do fn(...) end end,
        Count=function() local n=0 for _ in pairs(callbacks) do n+=1 end return n end,
    }
end
local vmt={}
local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},vmt) end
function vmt.__add(a,b) return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
function vmt.__sub(a,b) return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
function vmt.__mul(a,b) return v(a.X*b,a.Y*b,a.Z*b) end
function vmt.__index(a,key)
    if key=="Lerp" then return function(self,b,t) return self+(b-self)*t end end
    if key=="Magnitude" then return math.sqrt(a.X^2+a.Y^2+a.Z^2) end
    if key=="Unit" then return a*(1/a.Magnitude) end
end
local Vector3 = {new=v}
local function fixed(position)
    return setmetatable({Position=position,RightVector=v(1,0,0),UpVector=v(0,1,0),LookVector=v(0,0,-1)},
        {__mul=function(self,rotation) self.ZRotation=rotation.ZRotation;return self end})
end
local CFrame={new=fixed,lookAt=fixed,Angles=function(_,_,z)return {ZRotation=z} end}
local Color3={fromRGB=function(r,g,b)return {r,g,b} end}
local Enum={Material={Neon="Neon"},PartType={Ball="Ball",Cylinder="Cylinder"}}
local created=0
local function instance(kind)
    created+=1
    local props={Name=kind,Transparency=0,LocalTransparencyModifier=0,Position=v(0,0,0),Size=v(1,1,1),
        CFrame=fixed(v(0,0,0)),children={}}
    return setmetatable({},{
        __index=function(self,key)
            if key=="IsA" then return function(_,test)return kind==test or (test=="BasePart" and kind=="Part") end end
            if key=="FindFirstChild" then return function(_,name)for _,ch in ipairs(props.children) do if ch.Name==name then return ch end end end end
            if key=="GetDescendants" then return function()
                local all={}
                local function walk(node)
                    for _,ch in ipairs(node.children) do table.insert(all,ch);walk(ch) end
                end
                walk(self);return all
            end end
            if key=="Destroy" then return function()
                for _,ch in ipairs(table.clone(props.children)) do ch:Destroy() end
                self.Parent=nil; self.Destroyed=true
            end end
            return props[key]
        end,
        __newindex=function(self,key,value)
            if key=="Parent" then
                if props.Parent then table.remove(props.Parent.children,table.find(props.Parent.children,self)) end
                props.Parent=value
                if value then table.insert(value.children,self) end
            else props[key]=value end
        end,
    })
end
local Instance={new=instance}
local clock=0
local os={clock=function()return clock end}
local run={PreRender=signal()}
local function step(when) clock=when;run.PreRender:Fire() end
local workspace=instance("Workspace")
local actor=instance("Model"); actor.Parent=workspace
local player={Character=actor}
local root=instance("Part");root.Name="RootCollider";root.Position=v(0,1,0);root.Size=v(2,2,1);root.Transparency=1;root.Parent=actor
local visual=instance("Model");visual.Name="Visual";visual.Parent=actor
local body=instance("Part");body.Size=v(2,4,1);body.CFrame=fixed(v(0,3,0));body.Parent=visual
body.LocalTransparencyModifier=.42
local node={WaitForChild=function(self) return self end}
local game={GetService=function(_,key)return if key=="RunService" then run else node end}
local function require(ref) assert(ref==node);return {Get=function()return root end} end
local function sigilModule()
${sigil}
end
local S=sigilModule()
local previewColor = S.CoreColor({glowColor="#3FE4D0"})
assert(previewColor[1]==63 and previewColor[2]==228 and previewColor[3]==208)
local defaultColor = S.CoreColor(nil)
assert(defaultColor[1]==255 and defaultColor[2]==247 and defaultColor[3]==204)
local function approx(a,b,d) return math.abs(a-b)<(d or .001) end
local function visible(effect,name)
    local result={}
    for _,part in ipairs(effect.children) do
        if part.Name==name and part.Transparency<1 then table.insert(result,part) end
    end
    return result
end
assert(S.Play(player,{},3)==nil and S.Play(player,actor,0)==nil)
for _,seconds in ipairs({3,5,7}) do
    local started=clock
    local circleEnd,starEnd,columnEnd=S.PhaseTimes(seconds)
    assert(approx(starEnd-circleEnd,.6) and columnEnd<seconds)
    local before=created
    local cleanup=assert(S.Play(player,actor,seconds))
    local effect=assert(workspace:FindFirstChild("LocalSweetHomeSigil"))
    assert(run.PreRender.Count()==1 and created-before==54)
    local tracer=assert(effect:FindFirstChild("TracePoint"))
    local light=assert(tracer:FindFirstChild("GoldenCastLight"))
    assert(light.Brightness>=3 and not light.Shadows and #tracer.children==1)
    local cylinder=assert(effect:FindFirstChild("GoldenColumn"))
    assert(cylinder.Shape=="Cylinder" and cylinder.Transparency==1)
    for _,part in ipairs(effect.children) do
        assert(part.Material=="Neon" and part.Color[1]==255 and part.Color[3]<part.Color[2])
        assert(part.Anchored and not part.CanCollide and not part.CanTouch and not part.CanQuery and not part.CastShadow)
    end
    step(started+circleEnd*.47)
    assert(#visible(effect,"CircleTrace")>=8 and #visible(effect,"CircleTrace")<20)
    assert(#visible(effect,"CircleTrace")==#visible(effect,"CircleTraceHalo"))
    assert(#visible(effect,"StarTrace")==0 and cylinder.Transparency==1)
    step(started+circleEnd+.041)
    assert(#visible(effect,"CircleTrace")==20 and #visible(effect,"StarTrace")==0)
    step(started+starEnd-.05)
    local almost=visible(effect,"StarTrace")
    assert(#almost==5 and tracer.Transparency==0 and cylinder.Transparency==1)
    local lastLength=almost[5].Size.Z
    step(started+starEnd+.02)
    assert(visible(effect,"StarTrace")[5].Size.Z>lastLength and tracer.Transparency==1)
    assert(#visible(effect,"GoldenColumn")==1 and cylinder.Transparency<1)
    local firstY=cylinder.Size.X
    local line=effect:FindFirstChild("CircleTrace")
    local x=line.CFrame.Position.X
    root.Position=root.Position+v(2,0,0)
    step(started+columnEnd+.04)
    assert(cylinder.Size.X>firstY and approx(cylinder.Size.X,3.5) and approx(cylinder.Transparency,.81))
    assert(approx(cylinder.CFrame.ZRotation,math.pi/2) and approx(line.CFrame.Position.X,x+2))
    assert(created-before==54 and body.LocalTransparencyModifier==.42 and body.Transparency==0)
    cleanup();cleanup()
    assert(effect.Destroyed and run.PreRender.Count()==0)
end

local startTuned=clock
local tuned=assert(S.Play(player,actor,5,{forwardStuds=1.5,rightStuds=-2,glowColor="#34b0f2"}))
local tunedEffect=assert(workspace:FindFirstChild("LocalSweetHomeSigil"))
local tunedTracer=assert(tunedEffect:FindFirstChild("TracePoint"))
local tunedLight=assert(tunedTracer:FindFirstChild("GoldenCastLight"))
local tunedColumn=assert(tunedEffect:FindFirstChild("GoldenColumn"))
local function rgb(color,r,g,b) return color[1]==r and color[2]==g and color[3]==b end
assert(rgb(tunedTracer.Color,52,176,242) and rgb(tunedColumn.Color,52,176,242) and rgb(tunedLight.Color,45,153,211))
local tuneCircle,tuneStar,tuneColumn=S.PhaseTimes(5)
assert(approx(tunedTracer.Position.X,root.Position.X-2))
step(startTuned+tuneColumn+.06)
local circle=assert(tunedEffect:FindFirstChild("CircleTrace"))
local star=assert(tunedEffect:FindFirstChild("StarTrace"))
assert(rgb(circle.Color,52,176,242) and rgb(star.Color,52,176,242))
assert(rgb(tunedEffect:FindFirstChild("CircleTraceHalo").Color,45,153,211))
assert(approx(tunedColumn.CFrame.Position.X,root.Position.X-2) and approx(tunedColumn.CFrame.Position.Z,root.Position.Z-1.5))
local oldCircle,oldStar,oldColumn=circle.CFrame.Position,star.CFrame.Position,tunedColumn.CFrame.Position
root.CFrame.LookVector=v(1,.7,0) -- yaw shift only: pitch must not lift or skew the origin
root.CFrame.RightVector=v(0,0,1)
step(startTuned+tuneColumn+.12)
for _,change in ipairs({circle.CFrame.Position-oldCircle,star.CFrame.Position-oldStar,
    tunedColumn.CFrame.Position-oldColumn,tunedTracer.Position-oldColumn}) do
    assert(approx(change.X,3.5) and approx(change.Y,0) and approx(change.Z,-.5))
end
assert(approx(tunedColumn.Size.X,3.5) and approx(tuneStar-tuneCircle,.6))
tuned()
local clamp=assert(S.Play(player,actor,5,{forwardStuds=50,rightStuds=0/0,glowColor="invalid"}))
local clampedEffect=assert(workspace:FindFirstChild("LocalSweetHomeSigil"))
local clampedTracer=assert(clampedEffect:FindFirstChild("TracePoint"))
assert(approx(clampedTracer.Position.X,root.Position.X+10) and rgb(clampedTracer.Color,255,247,204))
assert(rgb(clampedTracer:FindFirstChild("GoldenCastLight").Color,255,205,104))
clamp()

-- Only the column's opacity changes; it still fades in on the same ramp.
for _, row in ipairs({{100,1},{0,0},{46.5,.465},{-5,.81},{0/0,.81}}) do
    local started=clock
    local finish=assert(S.Play(player,actor,5,{columnTransparencyPct=row[1]}))
    local effect=assert(workspace:FindFirstChild("LocalSweetHomeSigil"))
    local cylinder=assert(effect:FindFirstChild("GoldenColumn"))
    local light=assert(effect:FindFirstChild("TracePoint"):FindFirstChild("GoldenCastLight"))
    step(started+tuneStar-.04)
    assert(cylinder.Transparency==1 and #visible(effect,"CircleTrace")==20 and #visible(effect,"StarTrace")==5)
    step(started+tuneStar+.05)
    local rise=.05/(tuneColumn-tuneStar)
    assert(approx(cylinder.Transparency,1-(1-row[2])*math.min(1,rise*5)))
    assert(cylinder.Size.X<3.5)
    step(started+tuneColumn+.06)
    assert(approx(cylinder.Transparency,row[2]) and approx(cylinder.Size.X,3.5))
    assert(#visible(effect,"CircleTrace")==20 and #visible(effect,"StarTrace")==5 and light.Brightness==3.2)
    assert(body.LocalTransparencyModifier==.42 and body.Transparency==0)
    finish()
end

local started=clock
local quick=assert(S.Play(player,actor,.4))
local effect=workspace:FindFirstChild("LocalSweetHomeSigil")
step(started+.36)
assert(#visible(effect,"StarTrace")>0 and #visible(effect,"StarTrace")<5 and #visible(effect,"GoldenColumn")==0)
step(started+.41)
assert(effect.Destroyed and run.PreRender.Count()==0)
quick()
started=clock
local cancel=assert(S.Play(player,actor,5));effect=workspace:FindFirstChild("LocalSweetHomeSigil")
player.Character={};step(started+.01)
assert(effect.Destroyed and run.PreRender.Count()==0)
cancel()

local function playbackModule()
${playback}
end
local P=playbackModule()
local function track(length)
    local self={Length=length,TimePosition=0,Speed=0,Looped=true,IsPlaying=false,starts=0,stops=0}
    function self:Play(_,weight,speed)
        self.starts+=1;self.IsPlaying=true;self.Speed=speed;self.TimePosition=0;self.Weight=weight
    end
    function self:AdjustSpeed(value)self.Speed=value end
    function self:AdjustWeight(value)self.Weight=value end
    function self:Stop(fade)self.IsPlaying=false;self.stops+=1;self.fade=fade end
    function self:Advance(dt)
        if self.IsPlaying then
            self.TimePosition+=dt*self.Speed
            if not self.Looped and self.TimePosition>=self.Length then self.IsPlaying=false;self.TimePosition=0 end
        end
    end
    return self
end
clock=0
local real=track(2/3)
local playback=assert(P.Create(real,1,5,os.clock))
assert(playback.Step(0) and real.IsPlaying and not real.Looped and real.Speed==1)
clock=.64;real:Advance(.64);assert(playback.Step(.033) and real.Speed==0 and not real.Looped)
local terminal=real.TimePosition
assert(approx(terminal,real.Length,.0011) and terminal<real.Length and real.Weight==1)
clock=3;real:Advance(3);assert(playback.Step(.033) and real.TimePosition==terminal and real.starts==1)
playback.Stop(.06);playback.Stop(.06)
assert(not real.IsPlaying and real.stops==1 and real.fade==.06)
clock=8
local missed=track(.666)
playback=assert(P.Create(missed,1,4,os.clock));assert(playback.Step(0))
missed:Advance(.9);clock=8.9
assert(not missed.IsPlaying and playback.Step(.033))
assert(missed.IsPlaying and missed.starts==2 and missed.Speed==0 and not missed.Looped)
playback.Stop(0)

clock=15
local late=track(0)
playback=assert(P.Create(late,.85,.5,os.clock))
assert(playback.Step(.033) and late.starts==0)
clock=15.2;late.Length=2;assert(playback.Step(.033) and late.Speed==.85)
clock=15.5;assert(not playback.Step(.033))
playback.Stop(0);assert(not late.IsPlaying and late.stops==1)
return true
`;
const vm = await LuauState.createAsync();
try {
    for (const [file,text] of [['SkillCastPlayback',playback],['SweetHomeSigil',sigil]]) vm.loadstring(text,file,true);
    assert.deepEqual(await vm.loadstring(code,'sweet-home-sigil',true)(),[true]);
    console.log('PASS: Sweet Home brighter bounded glow, fixed 600ms star, smooth 70%-height cylinder, isolated opacity ramp, no actor fade, cleanup; natural animation to non-looped terminal hold and cancellation');
} finally { vm.destroy(); }
