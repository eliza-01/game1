-- Artifact ownership / dedup / fail-closed oracle, no Studio claims.
local methods = {}
local mt = {__index = function(self,k) if k=='Parent' then return rawget(self,'_parent') end; return methods[k] end,
    __newindex = function(self,k,v)
        if k~='Parent' then rawset(self,k,v); return end
        local old=rawget(self,'_parent')
        if old then for i,c in ipairs(old.children) do if c==self then table.remove(old.children,i);break end end end
        rawset(self,'_parent',v); if v then table.insert(v.children,self) end
    end}
Instance = {new=function(kind) return setmetatable({kind=kind,children={},attrs={}},mt) end}
function methods:SetAttribute(k,v) self.attrs[k]=v end
function methods:IsA(k) return self.kind==k end
function methods:Clone() local x=Instance.new(self.kind); x.Name=self.Name;return x end
function methods:FindFirstChild(n) for _,c in ipairs(self.children) do if c.Name==n then return c end end end
function methods:Destroy() self.Parent=nil;self.destroyed=true end
local rot={GetComponents=function() return 0,0,0,1,0,0,0,1,0,0,0,1 end,ToObjectSpace=function(self) return self end,ToAxisAngle=function()return {},0 end}
local Draft=dofile('system/tools/native_animation_layers/StudioPublicationDraft.lua')
local function enc(v) return string.rep('x', v.samples and 33000 or 3) end
local store=Instance.new('Folder')
local source={clipId='attack',assetId='123',sha256='sha',revision='1'}
local run={clipId='run',assetId='456',sha256='runsha',revision='1'}
local profile={identity='human_male',kind='character',skeletonSignature='rig',attack=source,run=run,candidateKey='key',bindingId='binding',locomotionSlot='run'}
local report={identity='human_male',kind='character',status='LOCAL_PASS',localChannelsPass=true,bridgeCorrectionPass=true}
local clip=Instance.new('KeyframeSequence');clip.Name='original'
local artifact={role='player_upper',sequence=clip,mask={'spine'},roots={'spine'},curve={rot,rot},intervals=1,hz=60,duration=1}
local d=Draft.new(enc)
d:Add(profile,report,artifact);profile.locomotionSlot='walk';d:Add(profile,report,artifact)
assert(d.layerCount==1 and d.caseCount==2 and #d.entries.key.meta.consumers==2)
assert(clip.Name=='original' and not clip.Parent and not d.root.Parent)
local entry=d.layers.children[1]; assert(entry.children[1]~=clip and entry:FindFirstChild('Curve').attrs.Chunks==2)
local wrong={role='player_upper',sequence=clip,mask={'leg'},roots={'spine'},curve={rot,rot},intervals=1,hz=60,duration=1}
assert(not pcall(d.Add,d,profile,report,wrong))
local blocked={identity='human_female',kind='character',status='BLOCKED',localChannelsPass=true,bridgeCorrectionPass=true,faceTopology={pass=true},candidateKey='repair'}
local repair={identity='human_female',kind='character',skeletonSignature='f',attack={clipId='human_female__weapon__hands__attack__01',assetId='82219458610259',sha256='s',revision='1'},candidateKey='repair'}
d:Add(repair,blocked,{role='source_repair',sequence=clip})
assert(d.repairCount==1 and d.layerCount==1)
assert(not pcall(d.Finish,d,{report,blocked},store) and not d.root.Parent)
local result=d:Finish({report,report,blocked,{status='MISSING_LOCOMOTION'}},store)
assert(result.layers==1 and result.passedPairs==2 and result.sourceRepairs==1 and result.missingPairs==1 and result.migrationApproved==false)
assert(d.root.Parent==store and entry:FindFirstChild('Manifest'))
local second=Draft.new(enc);second:Add(profile,report,artifact)
assert(not pcall(second.Finish,second,{report},store) and not second.root.Parent)
local actor=Draft.new(enc)
local p={identity='guard_01',kind='npc',skeletonSignature='rig1',attack=source,run=run,bindingId='b',locomotionSlot='run'}
local r={identity='guard_01',kind='npc',status='LOCAL_PASS',localChannelsPass=true,actorParity={pass=true}}
local a={role='actor_lower',sequence=clip,mask={'leg'},roots={'leg'},curve={{leg=rot},{leg=rot}},intervals=1,hz=120,duration=1}
actor:Add(p,r,a);p.identity='guard_02';p.skeletonSignature='rig2';actor:Add(p,r,a)
assert(actor.layerCount==2)
assert(not pcall(actor.Add,actor,p,{status='LOCAL_PASS',localChannelsPass=true,actorParity={pass=false}},a))
print('M686 draft ownership / dedup / repair isolation / fail-closed staging passed')
