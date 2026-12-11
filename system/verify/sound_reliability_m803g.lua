-- Actual modules under deterministic asynchronous fetch + Sound doubles.
table.freeze=function(t)return t end
local now=0;os.clock=function()return now end
local warnings={};warn=function(s)warnings[#warnings+1]=s end
local deferred={};local tasks=0
task={defer=function(fn)deferred[#deferred+1]=fn;tasks=tasks+1 end,wait=function()end}
local function drain()while #deferred>0 do table.remove(deferred,1)() end end
local mt={__sub=function(a,b)return {Magnitude=math.abs(a.x-b.x)}end}
local function point(x)return setmetatable({x=x},mt)end
typeof=function(v)return getmetatable(v)==mt and 'Vector3' or type(v)end
workspace={Terrain={}}
Random={new=function()return {NextInteger=function(_,a)return a end,NextNumber=function()return 0 end}end}
Enum={RollOffMode={Linear='Linear'},AssetFetchStatus={Success='Success',Failure='Failure'}}
local made,live,peak,loaded={},0,0,false
Instance={new=function(kind)
    if kind=='Attachment' then return {IsA=function(_,k)return k=='Attachment'end} end
    assert(kind=='Sound')
    local s={IsLoaded=loaded,IsPlaying=false,plays=0}
    function s:Play()assert(self.IsLoaded,'cold Play');self.IsPlaying=true;self.plays=self.plays+1 end
    function s:Stop()self.IsPlaying=false end
    function s:Destroy()self.destroyed=true;live=live-1 end
    live=live+1;peak=math.max(live,peak);made[#made+1]=s;return s
end}
local requests,failed={},{}
local provider={PreloadAsync=function(_,objects,callback)
    assert(#objects==1 and not objects[1].Parent)
    local id=objects[1].SoundId;requests[#requests+1]=id
    callback(id,failed[id] and 'Failure' or 'Success')
end}
game={GetService=function(_,k)assert(k=='ContentProvider');return provider end}
local function cue(event,id)
    id=tostring(id)
    return {event=event,group=event..id,variants={{key=id,assetId=id,volume=1,pitch=0,distance=80,duration=1.5}}}
end
local Preloader=dofile('src/client/audio/SoundContentPreloader.luau')
Preloader.WarmCues({cue('death',10),cue('death',11)},3)
Preloader.WarmCues({cue('step',12),cue('step',12)},4)
Preloader.Request('rbxassetid://11',3.5)
assert(tasks==1 and #requests==0,'nonblocking single worker')
drain();assert(table.concat(requests,',')=='rbxassetid://12,rbxassetid://11,rbxassetid://10')
assert(live==0 and peak==1,'one typed probe, always destroyed')
Preloader.Request('rbxassetid://12',4);drain();assert(#requests==3)
now=11;failed['rbxassetid://12']=true;Preloader.Request('rbxassetid://12',4);drain();assert(#warnings==1)
Preloader.Request('rbxassetid://12',4);drain();assert(#requests==4)
now=22;Preloader.Request('rbxassetid://12',4);drain();assert(#requests==5 and #warnings==1)
now=33;local n=#requests
for i=100,180 do Preloader.Request('rbxassetid://'..i,1) end
Preloader.Request('rbxassetid://999',4);drain()
assert(#requests==n+64 and requests[n+1]=='rbxassetid://999' and live==0 and peak==1)
-- All 24 slots experience different cold footstep IDs, but only 16 may
-- be reserved. Original pool incorrectly marked all 24 as protected.
local Pool=dofile('src/client/audio/SpatialSoundPool.luau')
local parent={};local root={Parent=true,Position=point(0),IsA=function(_,k)return k=='BasePart'end}
local pool=Pool.new(parent,{Group=function(c)return c end})
for i=1,24 do
    local ok,reason=pool:Play(root,cue('step',1000+i),point(0),'Characters',4,nil,nil,true)
    assert(not ok and reason=='cold')
end
assert(#pool.banks.oneShot==24)
local protected=0;for _,voice in ipairs(pool.banks.oneShot)do if voice.warm then protected=protected+1 end end
assert(protected==16,'cold path cannot reserve the entire pool')
-- Slow load after a missed local contact never replays the missed contact.
for _,voice in ipairs(pool.banks.oneShot)do voice.sound.IsLoaded=true;assert(voice.sound.plays==0)end
pool:Update(now+.2,point(0));for _,voice in ipairs(pool.banks.oneShot)do assert(voice.sound.plays==0)end
assert(pool:Play(root,cue('step',1001),point(0),'Characters',4,nil,nil,true))
-- A fresh weapon switch must reuse a non-reserved idle voice even at cap.
assert(pool:Play(point(0),cue('weaponswitch',2000),point(0),'Characters',3.5))
assert(#pool.banks.oneShot==24)
-- Death/fall cues explicitly wait for a ready voice; no late burst.
local cold=Pool.new(parent,{Group=function(c)return c end});now=40
local ok,why=cold:Play(root,cue('death',3000),point(0),'Characters',2)
assert(ok and why=='pending');local death=cold.banks.oneShot[1].sound
assert(death.plays==0);death.IsLoaded=true;cold:Update(41,point(0));assert(death.plays==1)
death.IsPlaying=false;cold:Update(41.1,point(0));death.IsLoaded=false
now=42;assert(cold:Play(root,cue('fall',3001),point(0),'Characters',2));local before=#warnings
cold:Update(44.1,point(0));death.IsLoaded=true;cold:Update(44.2,point(0));assert(death.plays==1 and #warnings==before+1 and warnings[#warnings]:find('3001'))
print('M803g: bounded typed preload, priority, dedup/cooldown, reservation cap, switch reuse, death readiness, no late steps PASS')

-- M803j: water contact uses the ordinary bounded load window, not the
-- 180 ms combat-impact window. Both events and expiry run through real pool.
for i,event in ipairs({'waterenter','waterexit'}) do
    now=50+i*3
    local splash=Pool.new(parent,{Group=function(c)return c end})
    local ok,reason=splash:Play(point(0),cue(event,4000+i),point(0),'Characters',3.5)
    assert(ok and reason=='pending')
    local voice=splash.banks.oneShot[1];local sound=voice.sound
    assert(voice.pendingLoad==now+2 and not voice.pendingImpact,'water is not a weapon impact')
    splash:Update(now+.25,point(0));assert(voice.busy and sound.plays==0)
    sound.IsLoaded=true;splash:Update(now+.5,point(0));assert(sound.plays==1)
    splash:Update(now+.6,point(0));assert(sound.plays==1,'no repeat')
end
now=60
local splash=Pool.new(parent,{Group=function(c)return c end})
assert(splash:Play(point(0),cue('waterenter',4010),point(0),'Characters',3.5))
local voice=splash.banks.oneShot[1];local sound=voice.sound;local before=#warnings
splash:Update(now+2.01,point(0));sound.IsLoaded=true;splash:Update(now+2.1,point(0))
assert(not voice.busy and sound.plays==0 and #warnings==before+1,'expired splash never replays')
now=63
local impact=Pool.new(parent,{Group=function(c)return c end})
assert(impact:Play(point(0),cue('hit',4011),point(0),'Combat',3))
assert(impact.banks.oneShot[1].pendingImpact==now+.18 and not impact.banks.oneShot[1].pendingLoad)
impact:Update(now+.19,point(0));assert(not impact.banks.oneShot[1].busy,'impact freshness preserved')
print('M803j water contact: cold readiness, expiry, no replay, unchanged hit deadline PASS')
