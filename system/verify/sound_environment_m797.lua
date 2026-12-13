-- Actual runtime modules with deterministic Roblox doubles.
table.freeze=function(t)return t end
typeof=type -- no fixed world points in this legacy fixture
math.clamp=function(x,a,b)return math.max(a,math.min(x,b))end
local mt={}
local function vec(x,y,z)return setmetatable({X=x,Y=y,Z=z},mt)end
mt.__index=function(v,k)if k=='Magnitude' then return math.sqrt(v.X*v.X+v.Y*v.Y+v.Z*v.Z)end end
mt.__sub=function(a,b)return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
mt.__mul=function(a,n)return vec(a.X*n,a.Y*n,a.Z*n)end
Vector3={new=vec}
CFrame={new=function(x,y,z,a,b,c,d,e,f,g,h,i)
    local origin=vec(x,y,z)
    return {Position=origin,PointToObjectSpace=function(_,p)local q=p-origin;return vec(a*q.X+d*q.Y+g*q.Z,b*q.X+e*q.Y+h*q.Z,c*q.X+f*q.Y+i*q.Z)end}
end}
Random={new=function()return {NextInteger=function(_,a)return a end,NextNumber=function(_,a,b)return (a+b)/2 end}end}
Enum={RollOffMode={Linear='Linear'}}
local now=0;os.clock=function()return now end
local made,warnings={},{};warn=function(m)warnings[#warnings+1]=m end
local loadNext=true
Instance={new=function(kind)
    assert(kind=='Sound')
    local s={IsLoaded=true,IsPlaying=false,plays=0,stops=0}
    function s:Play()self.IsLoaded=loadNext;self.IsPlaying=true;self.plays=self.plays+1 end
    function s:Stop()self.IsPlaying=false;self.stops=self.stops+1 end
    made[#made+1]=s;return s
end}
local Index=dofile('src/shared/world/ZoneVolumeIndex.luau')
local contains=Index.ContainsLocal
assert(contains('Block',.99,.99,.99) and not contains('Block',1.01,0,0))
assert(contains('Ball',.4,.4,.4) and not contains('Ball',.8,.8,0))
assert(contains('Cylinder',.99,.6,.6) and not contains('Cylinder',0,.8,.8))
assert(contains('Wedge',0,.4,.5) and not contains('Wedge',0,.6,.5))
assert(contains('CornerWedge',.8,.6,-.9) and not contains('CornerWedge',.8,.6,.9))
local function part(x,y,z,size,shape,rotation)
    local frame={x,y,z};for _,n in ipairs(rotation or {1,0,0,0,1,0,0,0,1})do frame[#frame+1]=n end
    return {worldCFrame=frame,size=size,shape=shape or 'Block'}
end
local function row(id,parts,place)return {locationId=id,placeId=place or 42,parts=parts}end
local records={row('a',{part(0,0,0,{20,10,20}),part(40,0,0,{4,4,4})}),
    row('b',{part(0,0,0,{4,10,10},'Block',{0,-1,0,1,0,0,0,0,1})}),
    row('upper',{part(0,20,0,{20,4,20})}),row('foreign',{part(0,0,0,{30,30,30})},99),row('unbound',{part(0,0,0,{30,30,30})})}
local profiles={a={priority=1},b={priority=2},upper={priority=1},foreign={priority=99}}
local rows=Index.Compile(records,profiles,42)
assert(#rows==3 and Index.Find(rows,vec(4,0,0)).id=='b')
assert(Index.Find(rows,vec(0,3,0)).id=='a','rotated narrow height must exclude b')
assert(Index.Find(rows,vec(40,0,0)).id=='a')
assert(not Index.Find(rows,vec(25,0,0)),'gap between parts')
assert(Index.Find(rows,vec(0,20,0)).id=='upper' and not Index.Find(rows,vec(0,11,0)))
assert(not Index.Find(rows,nil))
local tick,connects=nil,0
local run={Heartbeat={Connect=function(_,cb)assert(not tick);tick=cb;connects=connects+1;return {Disconnect=function()tick=nil end}end}}
local function step(dt)now=now+dt;if tick then tick(dt)end end
local service,lighting={}, {ClockTime=10}
local player={Character=nil};local root={Position=vec(0,0,0)}
local character={FindFirstChild=function(_,name)if name=='RootCollider' then return root end end}
local shared={WaitForChild=function(self,name)if name=='audio' or name=='world' then return self else return name end end}
local services={RunService=run,Workspace={},SoundService=service,Players={LocalPlayer=player},Lighting=lighting,ReplicatedStorage={WaitForChild=function()return shared end}}
game={PlaceId=42,GetService=function(_,name)return assert(services[name],name)end};script={Parent=shared}
local modules={SpatialSoundPool=dofile('src/client/audio/SpatialSoundPool.luau'),SoundMixer={Group=function(name,event)return event and name..":"..event or name end},ZoneVolumeIndex=Index,EnvironmentAudioTrack=dofile('src/client/audio/EnvironmentAudioTrack.luau')}
require=function(name)return assert(modules[name],name)end
modules.SoundContentPreloader={WarmCues=function()end,Request=function()end}
local engine=dofile('src/client/audio/SoundEngine.luau');modules.SoundEngine=engine
local function cue(name,id)return {group=name,variants={{key=name,assetId=tostring(id),volume=.8,distance=100,pitch=0,duration=2}}}end
local A,B,C=cue('a',1),cue('b',2),cue('c',3)
local track=modules.EnvironmentAudioTrack.new(engine,'Music')
local function voices()local n=0 for _,s in ipairs(made)do if s.Parent then n=n+1 end end return n end
local function near(a,b)assert(math.abs(a-b)<1e-6,tostring(a)..' ~= '..tostring(b))end
track:Set(A,2,.5);track:Update(1);near(made[1].Volume,.2);track:Update(1);near(made[1].Volume,.4)
local plays=made[1].plays;track:Set(A,2,1);track:Update(2);near(made[1].Volume,.8);assert(made[1].plays==plays)
loadNext=false;track:Set(B,2,1);track:Update(1);near(made[1].Volume,.8);assert(made[2].Volume==0 and voices()==2)
made[2].IsLoaded=true;loadNext=true;track:Update(1);near(made[1].Volume,.4);near(made[2].Volume,.4)
track:Set(A,2,1);track:Update(1);assert(made[1].plays==plays);near(made[1].Volume,.6);near(made[2].Volume,.2)
track:Set(C,2,1);track:Update(2);assert(voices()==1 and #made==2 and made[2].SoundId=='rbxassetid://3')
track:Set(nil,2);track:Update(2);assert(voices()==0)
-- Long background load timeout and retry do not kill a still-loading song at 2s.
loadNext=false;track:Set(B,2);track:Update(.1);step(3);assert(voices()==1);step(13);assert(voices()==0 and #warnings==1);track:Update(.1);assert(voices()==0);loadNext=true;track:Update(11);assert(voices()==1);track:Set(nil,0);track:Update(.1);step(.1);assert(tick==nil)
-- Actual controller: zone selection, shared group, day/night, random events, exit.
local music=cue('music',11);local day=cue('day',12);local night=cue('night',13);local randomCue=cue('random',14);local wind=cue('wind',15);local dawn=cue('dawn',16);local dusk=cue('dusk',17)
modules.SoundEnvironmentData={cues={music=music,day=day,night=night,random=randomCue,wind=wind,dawn=dawn,dusk=dusk},
    zones={a={priority=1,fade=.5,volume=1,music='music',day='day',night='night',random='random',intervalMin=3,intervalMax=3},b={priority=2,fade=.5,volume=.5,music='music',day='day',night='night',intervalMin=3,intervalMax=3}},events={wind='wind',dawn='dawn',nightfall='dusk'}}
modules.LocationRegistry={records=records}
local priorConnects=connects;local controller=dofile('src/client/audio/EnvironmentSoundController.luau');controller.Start();controller.Start();step(.25);assert(voices()==0)
local function sound(id)for _,s in ipairs(made)do if s.Parent and s.SoundId=='rbxassetid://'..id then return s end end end
player.Character=character;root.Position=vec(0,3,0);step(.25);step(.25);assert(sound(11) and sound(12));near(sound(11).Volume,.8)
local musicPlays=sound(11).plays;root.Position=vec(0,0,0);step(.25);step(.25);assert(sound(11).plays==musicPlays);near(sound(11).Volume,.4)
lighting.ClockTime=19;step(.25);assert(sound(13) and sound(17) and sound(17).SoundGroup=="Ambience:nightfall");step(.25);assert(not sound(12));near(sound(13).Volume,.4)
lighting.ClockTime=6;step(.25);assert(sound(16) and sound(16).SoundGroup=="Ambience:dawn");assert(controller.PlayEvent('wind',.5));near(sound(15).Volume,.4);assert(sound(15).SoundGroup=="Ambience:wind")
root.Position=vec(40,0,0);for _=1,13 do step(.25)end;assert(sound(14) and sound(14).SoundGroup=="Ambience:random",'random from active zone')
root.Position=vec(25,0,0);step(.25);step(.25);assert(not sound(11) and not sound(12));assert(connects==priorConnects+1,'one scheduler reused')
print('M797 actual modules: volumes, priority/height/gaps, fade/reversal/retry, day/night, random and wind PASS')
