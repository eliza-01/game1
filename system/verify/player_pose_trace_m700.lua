-- Real bounded trace module with mock service and one-axis rotations.
-- Engine CFrame/Animator correctness is intentionally not simulated.
local originalPrint=print
local lines, encoded, changed={}, {}, nil
print=function(line) lines[#lines+1]=line end
math.round=function(v) return math.floor(v+.5) end
local now=0;os.clock=function() return now end
local signal={Connect=function(_,fn) changed=fn end}
local attrs={}
local ws={GetAttribute=function(_,k) return attrs[k] end,
    GetAttributeChangedSignal=function() return signal end,
    SetAttribute=function(_,k,v) attrs[k]=v;if changed then changed() end end}
local run={IsStudio=function() return true end}
local json={JSONEncode=function(_,row) encoded[#encoded+1]=row;return 'frame' end}
game={GetService=function(_,n) return ({Workspace=ws,RunService=run,HttpService=json})[n] end}
local function rotation(v)
    return {ToObjectSpace=function(_,other) return rotation(other.value-v) end,
        ToAxisAngle=function() return nil,math.abs(v) end,value=v}
end
local function transform(v) return {Rotation=rotation(v)} end
local root={Parent=true,CFrame=transform(0)}
local bone={Parent=true,TransformedWorldCFrame=transform(0)}
local character={GetAttribute=function(_,n) return n=='AnimationActionEndsAt' and 1 or nil end}
local active,tracking,returning=true,true,false
local aim={GetTraceState=function() return character,root,bone,.7,.1,tracking,returning end}
local track={Animation={AnimationId='rbxassetid://1'},IsPlaying=true,WeightCurrent=.5,WeightTarget=.4,TimePosition=.2,Length=1,Speed=1}
local composer={GetTraceState=function() return active,track,track,track,.4,0,false,false,'1' end}
local trace=dofile('src/client/character/animation/PlayerAttackPoseTrace.luau')
assert(not trace.enabled);ws:SetAttribute('Game1PlayerAttackPoseTrace',true);assert(trace.enabled)
for i=1,160 do
    now=i/60
    bone.TransformedWorldCFrame=transform(.01*i)
    trace.BeforeComposition(1/60,aim,composer)
    bone.TransformedWorldCFrame=transform(.01*i+.2)
    trace.AfterComposition(composer)
    bone.TransformedWorldCFrame=transform(.01*i+.2+.3)
    trace.AfterAim(aim)
    if i==140 then active,tracking,returning=false,false,false end
    if not trace.enabled then break end
end
assert(not trace.enabled and attrs.Game1PlayerAttackPoseTrace==false)
assert(#encoded==120 and #lines==122)
assert(encoded[1].ms>0 and encoded[#encoded].active==false)
assert(encoded[1].attack.w==.5 and encoded[1].attack.target==.4)
assert(math.abs(encoded[1].correction-math.deg(.2))<.001)
assert(math.abs(encoded[1].aimRotation-math.deg(.3))<.001)
originalPrint('M700 trace: phase samples, ring cap, one-shot disable PASS')
