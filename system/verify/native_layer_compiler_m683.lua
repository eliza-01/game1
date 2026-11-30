-- Pure Lua mock of the Instance tree. This tests authoring structure, not Animator.
local methods = {}
local function node(kind, name, weight, value, time)
    return setmetatable({ClassName=kind, Name=name, Weight=weight, CFrame=value, Time=time, children={}}, {__index=methods})
end
function methods:IsA(kind) return self.ClassName == kind end
function methods:GetChildren() local a={} for i,c in ipairs(self.children) do a[i]=c end return a end
function methods:GetKeyframes() return self:GetChildren() end
function methods:Add(child) self.children[#self.children+1]=child;child.Parent=self;return child end
function methods:Clone()
    local copy=node(self.ClassName,self.Name,self.Weight,self.CFrame,self.Time)
    copy.Priority=self.Priority;copy.Loop=self.Loop;copy.Value=self.Value
    for _,c in ipairs(self.children) do copy:Add(c:Clone()) end
    return copy
end
function methods:Destroy()
    self.destroyed=true
    if self.Parent then
        for i,c in ipairs(self.Parent.children) do if c==self then table.remove(self.Parent.children,i);break end end
        self.Parent=nil
    end
end
local function get(n,name) for _,c in ipairs(n.children) do if c.Name==name then return c end end end
CFrame={identity='identity'}
local compiler=dofile('system/tools/native_animation_layers/ClipCompiler.lua')
local parents={pelvis='',spine='pelvis',bridge='spine',arm='bridge',leg='pelvis'}
local upper={bridge=true,arm=true}
local function fixture()
    local s=node('KeyframeSequence','attack');s.Priority='Action';s.Loop=false
    for i=0,2 do
        local frame=s:Add(node('Keyframe','frame'..i,nil,nil,i/2))
        local carrier=frame:Add(node('Pose','carrier',0,'carrierFrame'))
        local pelvis=carrier:Add(node('Pose','pelvis',1,'hip'..i))
        pelvis:Add(node('Pose','leg',1,'leg'..i))
        local spine=pelvis:Add(node('Pose','spine',1,'spine'..i))
        local bridge=spine:Add(node('Pose','bridge',1,'bridge'..i))
        bridge:Add(node('Pose','arm',i==1 and 0 or 1,'arm'..i))
        local marker=frame:Add(node('KeyframeMarker','HitStart'));marker.Value='authored'
    end
    return s
end
local original=fixture()
local derived,report=compiler.UpperBody(original,parents,upper,'Action2')
assert(derived.Priority=='Action2' and original.Priority=='Action' and not derived.Loop)
assert(report.frames==3 and report.duration==1 and report.kept==5 and report.removed==9 and report.structural==9)
assert(report.active.arm and report.active.bridge and not report.active.pelvis)
for i,frame in ipairs(derived.children) do
    local marker=get(frame,'HitStart');assert(marker and marker.Value=='authored')
    assert(frame.Time==original.children[i].Time and frame.Name==original.children[i].Name)
    local carrier=get(frame,'carrier');assert(carrier.Weight==0 and carrier.CFrame=='identity')
    local pelvis=get(carrier,'pelvis');assert(pelvis.Weight==0 and pelvis.CFrame=='identity' and not get(pelvis,'leg'))
    local spine=get(pelvis,'spine');assert(spine.Weight==0)
    local bridge=get(spine,'bridge');assert(bridge.Weight==1 and bridge.CFrame=='bridge'..(i-1))
    local arm=get(bridge,'arm');assert(arm.Weight==(i==2 and 0 or 1) and arm.CFrame=='arm'..(i-1))
    assert(get(get(get(original.children[i],'carrier'),'pelvis'),'leg').Weight==1)
end
local function rejects(edit, expected)
    local source=fixture(); edit(source)
    local ok,err=pcall(compiler.UpperBody,source,parents,upper,'Action2')
    assert(not ok and tostring(err):find(expected,1,true), tostring(err))
    assert(not source.destroyed)
end
rejects(function(s) s.children[1]:Add(node('Pose','unknown',1,'pose')) end,'unknown active pose')
rejects(function(s) local carrier=get(s.children[1],'carrier'); local spine=get(get(carrier,'pelvis'),'spine'); get(get(spine,'bridge'),'arm'):Destroy(); carrier:Add(node('Pose','arm',1,'pose')) end,'pose parent mismatch')
rejects(function(s) get(get(s.children[1],'carrier'),'pelvis'):Add(node('Pose','leg',1,'pose')) end,'ambiguous pose')
rejects(function(s) get(get(s.children[1],'carrier'),'pelvis').Weight=2 end,'invalid pose weight')
local ok,err=pcall(compiler.UpperBody,fixture(),parents,{},'Action2');assert(not ok and tostring(err):find('empty or untimed',1,true))
print('M683 compiler tree contracts passed')

-- M684a: actual imported FBX armature wrappers can have active keys.
local wrapped=fixture()
for _,frame in ipairs(wrapped.children) do
    local carrier=get(frame,'carrier');carrier.Name='human_male_armature';carrier.Weight=1
end
local layer,metrics=compiler.UpperBody(wrapped,parents,upper,'Action2','human_male_armature',false)
assert(metrics.carrierKeys==3 and metrics.carrierActiveKeys==3 and metrics.carrierNonIdentityKeys==3)
for i,frame in ipairs(layer.children) do
    local carrier=get(frame,'human_male_armature');assert(carrier.Weight==0 and carrier.CFrame=='identity')
    assert(get(wrapped.children[i],'human_male_armature').Weight==1)
end
local ok,err=pcall(compiler.UpperBody,wrapped,parents,upper,'Action2','metarig',false)
assert(not ok and tostring(err):find('unknown active pose',1,true))
local bad=wrapped:Clone();get(bad.children[1],'human_male_armature'):Add(node('Pose','unexpected',1,'moving'))
ok,err=pcall(compiler.UpperBody,bad,parents,upper,'Action2','human_male_armature',false)
assert(not ok and tostring(err):find('unexpected carrier child',1,true))
local synthetic=wrapped:Clone()
for _,frame in ipairs(synthetic.children) do
    local carrier=get(frame,'human_male_armature');local pelvis=get(carrier,'pelvis')
    carrier.children={};local root=carrier:Add(node('Pose','RootBone',1,'identity'));root:Add(pelvis)
end
local staged=compiler.UpperBody(synthetic,parents,upper,'Action2','human_male_armature',true)
assert(get(get(staged.children[1],'human_male_armature'),'RootBone').Weight==0)
get(get(synthetic.children[1],'human_male_armature'),'RootBone').CFrame='moving'
ok,err=pcall(compiler.UpperBody,synthetic,parents,upper,'Action2','human_male_armature',true)
assert(not ok and tostring(err):find('moving synthetic root',1,true))
-- In the native test, the actual RootBone is a known joint, not an unknown wrapper.
local liveParents={RootBone='',pelvis='RootBone',spine='pelvis',bridge='spine',arm='bridge',leg='pelvis'}
local live=compiler.UpperBody(synthetic,liveParents,upper,'Action2','human_male_armature',false)
assert(get(get(live.children[1],'human_male_armature'),'RootBone').Weight==0)
assert(get(get(live.children[1],'human_male_armature'),'RootBone').CFrame=='identity')
assert(get(get(synthetic.children[1],'human_male_armature'),'RootBone').CFrame=='moving')
local mismatch=synthetic:Clone()
get(get(mismatch.children[1],'human_male_armature'),'RootBone').Name='UnexpectedRoot'
local accepted,reason=pcall(compiler.UpperBody,mismatch,liveParents,upper,'Action2','human_male_armature',false)
assert(not accepted and tostring(reason):find('/human_male_armature/UnexpectedRoot',1,true))
print('M684a imported carrier contracts passed')
