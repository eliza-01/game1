-- Pure Lua Instance-tree double: diagnostic reparenting must preserve all keys
-- and never mutate the borrowed original. Native binding remains Studio-only.
local methods = {}
local mt = {__index=function(self,k) if k=='Parent' then return rawget(self,'_parent') end; return methods[k] end,
    __newindex=function(self,k,v)
        if k~='Parent' then rawset(self,k,v); return end
        local old=rawget(self,'_parent')
        if old then for i,c in ipairs(old.children) do if c==self then table.remove(old.children,i);break end end end
        rawset(self,'_parent',v)
        if v then table.insert(v.children,self) end
    end}
local function node(kind,name,weight,cf)
    return setmetatable({ClassName=kind,Name=name,Weight=weight,CFrame=cf,children={}},mt)
end
function methods:IsA(k) return self.ClassName==k end
function methods:GetChildren() local result={} for i,c in ipairs(self.children) do result[i]=c end return result end
function methods:GetKeyframes() return self:GetChildren() end
function methods:Add(c) c.Parent=self; return c end
function methods:Clone()
    local result=node(self.ClassName,self.Name,self.Weight,self.CFrame)
    result.Time=self.Time; result.Value=self.Value; result.EasingStyle=self.EasingStyle
    for _,c in ipairs(self.children) do result:Add(c:Clone()) end
    return result
end
function methods:Destroy() self.destroyed=true; self.Parent=nil end
local function get(n,name) for _,c in ipairs(n.children) do if c.Name==name then return c end end end
CFrame={identity='identity'}
local trial=dofile('system/tools/native_animation_layers/StudioFaceTopologyTrial.lua')
local parents={face_head='head'}
for name in pairs(trial.Controls) do parents[name]='face_head' end
local function fixture()
    local s=node('KeyframeSequence','attack')
    for i=1,46 do
        local frame=s:Add(node('Keyframe','key'..i));frame.Time=(i-1)/30
        frame:Add(node('Pose','head',1,'head')):Add(node('Pose','face_head',1,'face'))
        local marker=frame:Add(node('KeyframeMarker','HitStart'));marker.Value='keep'
        for name in pairs(trial.Controls) do
            local pose=frame:Add(node('Pose',name,1,name..i));pose.EasingStyle='Linear'
        end
    end
    return s
end
local original=fixture(); local copy=trial.Normalize(original,parents)
for i,frame in ipairs(copy.children) do
    local head=get(get(frame,'head'),'face_head')
    for name in pairs(trial.Controls) do
        assert(not get(frame,name) and get(original.children[i],name))
        local pose=get(head,name);assert(pose and pose.CFrame==name..i and pose.Weight==1 and pose.EasingStyle=='Linear')
    end
    assert(frame.Time==original.children[i].Time and get(frame,'HitStart').Value=='keep')
end
local function rejects(edit)
    local bad=fixture();edit(bad)
    assert(not pcall(trial.Normalize,bad,parents) and not bad.destroyed)
end
rejects(function(s) get(s.children[1],'face_eye_l').Parent=get(get(s.children[1],'head'),'face_head') end)
rejects(function(s) get(s.children[1],'face_eye_l'):Destroy() end)
rejects(function(s) s.children[1]:Add(node('Pose','face_eye_l',1,'duplicate')) end)
rejects(function(s) get(s.children[1],'face_eye_l'):Add(node('Pose','unexpected',1,'pose')) end)
rejects(function(s) get(s.children[1],'face_eye_l').Weight=0 end)
rejects(function(s) get(s.children[1],'face_eye_l').CFrame='identity' end)
rejects(function(s) s.children[46]:Destroy() end)
local profile={identity='human_female',attack={clipId='human_female__weapon__hands__attack__01',assetId='82219458610259',sha256='a96cf157498c1356187e1495206714cb513d2e14304045fdbf6b0ca67155a10a'}}
assert(trial.IsKnownSource(profile));profile.attack.sha256='changed';assert(not trial.IsKnownSource(profile))
print('M685b face topology diagnostic copy / strict revision contracts passed')
