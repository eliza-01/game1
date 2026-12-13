-- Actual modules under deterministic Roblox doubles (no acoustic or network claim).
table.freeze=function(t)return t end
typeof=type -- no fixed world points in this legacy fixture
table.clone=function(t)local r={} for k,v in pairs(t) do r[k]=v end return r end
Random={new=function()return {NextInteger=function(_,a)return a end,NextNumber=function()return 0 end}end}
Enum={RollOffMode={Linear='Linear'}}
local made,groups,warnings={},{},{}
warn=function(msg)warnings[#warnings+1]=msg end
local now=0;os.clock=function()return now end
Instance={new=function(kind)
    local s={IsLoaded=true,IsPlaying=false,plays=0,stops=0}
    function s:Play()self.IsPlaying=true;self.plays=self.plays+1 end
    function s:Stop()self.IsPlaying=false;self.stops=self.stops+1 end
    if kind=='Sound' then made[#made+1]=s else assert(kind=='SoundGroup');groups[#groups+1]=s end
    return s
end}
local mt={__sub=function(a,b)return {Magnitude=math.abs(a.x-b.x)}end}
local function point(x)return setmetatable({x=x},mt)end
local root={Parent=true,Position=point(0),IsA=function(_,kind)return kind=='BasePart'end}
local attachment={Parent=root,WorldPosition=point(10),IsA=function(_,kind)return kind=='Attachment'end}
local service={};local tick,connects,disconnects=nil,0,0
local run={Heartbeat={Connect=function(_,cb)
    assert(not tick,'duplicate scheduler');tick=cb;connects=connects+1
    return {Disconnect=function()tick=nil;disconnects=disconnects+1 end}
end}}
local function step(dt)now=now+dt;if tick then tick(dt) end end
local node={WaitForChild=function(_,name)return name end}
local workspace={CurrentCamera={CFrame={Position=point(5)}}}
game={GetService=function(_,name)return ({SoundService=service,Workspace=workspace,RunService=run,ReplicatedStorage={WaitForChild=function()return {WaitForChild=function()return node end}end}})[name] end}
script={Parent=node}
local modules={SoundMixerData=dofile('src/shared/audio/SoundMixerData.luau'),SpatialSoundPool=dofile('src/client/audio/SpatialSoundPool.luau')}
require=function(name)return assert(modules[name],name)end
modules.SoundMixer=dofile('src/client/audio/SoundMixer.luau')
local mixer=modules.SoundMixer
modules.SoundContentPreloader={WarmCues=function()end,Request=function()end}
local engine=dofile('src/client/audio/SoundEngine.luau')
local cue={group='test',variants={{key='a',assetId='42',volume=.5,distance=40,pitch=0,duration=2}}}
local ambient,combat=engine.Priority.Ambient,engine.Priority.Combat
assert(connects==0 and #made==0 and #groups==0)
assert(not engine.PlaySpatial(nil,cue,'Characters',2))
assert(not engine.PlaySpatial(root,cue,'Characters',2,point(40)))
assert(connects==0)
for i=1,24 do assert(engine.PlayLocal(cue,'Ambience',ambient)) end
assert(#made==24 and connects==1 and #groups==1)
assert(not engine.PlayLocal(cue,'Ambience',ambient))
assert(engine.PlaySpatial(attachment,cue,'Combat',combat))
assert(#made==24 and made[1].Parent==attachment and made[1].stops==1)
assert(made[1].Volume==.5 and made[1].SoundGroup==mixer.Group('Combat'))
mixer.SetGain('Master',.5);mixer.SetGain('Combat',.4)
assert(math.abs(made[1].SoundGroup.Volume-.2)<1e-8 and made[1].Volume==.5)
assert(mixer.Group('Ambience').Volume==.5)
assert(not pcall(mixer.SetGain,'Combat',2))
assert(not pcall(mixer.SetGain,'unknown',1))
for i=1,6 do assert(engine.StartLoop('loop'..i,nil,cue,'Ambience',ambient)) end
assert(not engine.StartLoop('extra',nil,cue,'Ambience',ambient))
for i=1,2 do assert(engine.StartLoop('music'..i,nil,cue,'Music',ambient)) end
assert(not engine.StartLoop('extraMusic',nil,cue,'Music',ambient))
assert(#made==32 and connects==1 and made[25].Looped)
local plays=made[25].plays
assert(engine.StartLoop('loop1',nil,cue,'Ambience',ambient) and made[25].plays==plays)
assert(engine.StopLoop('loop1') and not engine.StopLoop('loop1'))
assert(engine.StartLoop('spatial',root,cue,'Objects',ambient) and #made==32)
workspace.CurrentCamera.CFrame.Position=point(100)
step(.04)
assert(made[1].Parent==nil and made[25].Parent==nil)
step(6) -- one shots time out, loaded loops survive
assert(made[26].IsPlaying and made[31].IsPlaying)
for i=2,6 do assert(engine.StopLoop('loop'..i)) end
for i=1,2 do assert(engine.StopLoop('music'..i)) end
step(.04);assert(tick==nil and disconnects==1)
local calls=0;local unsub=engine.Subscribe(function(dt,pos)calls=calls+1;assert(dt>=1/30 and pos.x==100) end)
step(.01);assert(calls==0);step(.03);assert(calls==1 and connects==2)
unsub();step(.04);assert(tick==nil and disconnects==2)
assert(engine.PlayLocal(cue,'Interface',3));made[1].IsLoaded=false;step(2.1)
assert(tick==nil and #warnings==1)
assert(engine.PlayLocal(cue,'Interface',3));step(2.1);assert(#warnings==1)
made[1].IsLoaded=true
assert(engine.PlayLocal(cue,'Interface',3));made[1].IsPlaying=false;step(.04);assert(tick==nil)
-- Frame cadence is confined to the same single scheduler. No change to slow clients.
local fastCalls,slowCalls=0,0
local uf=engine.Subscribe(function(dt)fastCalls=fastCalls+1;assert(dt==.01)end,true)
local us=engine.Subscribe(function(dt)slowCalls=slowCalls+1;assert(dt>=1/30)end)
for i=1,3 do step(.01) end
assert(fastCalls==3 and slowCalls==0)
step(.01);assert(fastCalls==4 and slowCalls==1)
uf();us();step(.04);assert(tick==nil)
print('M796 actual modules: priority, 24+6+2 caps, loop identity, spatial cutoff, native gain, timeout, reuse and idle scheduler PASS')
-- M813: each event is independently routed while the old bus remains a trim.
mixer.SetGain('Master',.8);mixer.SetGain('Combat',.5);mixer.SetGain('Characters',.25)
mixer.SetGain('Event_step',.2);mixer.SetGain('Event_attack',.75);mixer.SetGain('Event_hit',.4)
local function equal(a,b)assert(math.abs(a-b)<1e-8,tostring(a)..' ~= '..tostring(b))end
local steps=mixer.Group('Characters','step');local attack=mixer.Group('Combat','attack');local hit=mixer.Group('Combat','hit')
equal(steps.Volume,.04);equal(attack.Volume,.3);equal(hit.Volume,.16)
assert(steps~=attack and attack~=hit and hit==mixer.Group('Combat','hit'))
local timelineHit=mixer.Group('Characters','hit');equal(timelineHit.Volume,.08)
mixer.SetGain('Event_hit',0);equal(hit.Volume,0);equal(timelineHit.Volume,0);equal(attack.Volume,.3);equal(steps.Volume,.04)
mixer.SetGain('Combat',.2);equal(attack.Volume,.12);equal(steps.Volume,.04)
mixer.SetGain('Event_hit',.4);equal(hit.Volume,.064)
-- A cue on an existing voice is routed on playback, not when it was warmed.
cue.event='step';assert(engine.PlayLocal(cue,'Characters',2));assert(made[1].SoundGroup==steps);equal(made[1].Volume,.5)
step(6);assert(tick==nil)
cue.event='attack';assert(engine.PlayLocal(cue,'Combat',3));assert(made[1].SoundGroup==attack);equal(made[1].Volume,.5)
step(6);assert(tick==nil)
cue.event=nil;assert(engine.PlayLocal(cue,'Ambience',1,.5,'wind'));assert(made[1].SoundGroup==mixer.Group('Ambience','wind'));equal(made[1].Volume,.25)
step(6);assert(tick==nil)
assert(engine.PlaySpatial(root,cue,'Combat',3,point(5),nil,nil,'damage'));assert(made[1].SoundGroup==mixer.Group('Combat','damage'))
mixer.SetGain('Event_damage',0);equal(made[1].SoundGroup.Volume,0);equal(attack.Volume,.12)
step(6);assert(tick==nil)
assert(mixer.Group('Combat','unknown')==mixer.Group('Combat'))
assert(#made==32)
print('M813 event mix: independent gains, cross-bus event, voice reuse, explicit events and original pool cap PASS')

-- M814: independent Equipment gains, both in existing Characters bus.
mixer.SetGain('Event_equip',.3);mixer.SetGain('Event_unequip',.7)
local eq=mixer.Group('Characters','equip');local un=mixer.Group('Characters','unequip')
equal(eq.Volume,.8*.25*.3);equal(un.Volume,.8*.25*.7)
mixer.SetGain('Event_equip',0);equal(eq.Volume,0);equal(un.Volume,.8*.25*.7)
print('M814 equip / unequip isolated gain PASS')
