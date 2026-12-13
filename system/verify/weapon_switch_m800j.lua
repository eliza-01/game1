-- Execute the actual server state and client listener with Roblox API doubles.
table.freeze=function(t)return t end
local function signal()
    local s={handlers={}}
    function s:Connect(fn)
        local c={};self.handlers[c]=fn
        function c:Disconnect()s.handlers[self]=nil end
        return c
    end
    function s:Fire(...)for _,fn in pairs(self.handlers)do fn(...)end end
    return s
end
local function node(t)function t:WaitForChild(k)return assert(self[k],k)end;return t end
local attr='Game1EquipmentAudioState'
local function model()
    local m={attrs={LifeState='Alive'},changed=signal(),Parent=true}
    local root={Position={x=1},IsA=function(_,k)return k=='BasePart'end}
    function m:GetAttribute(k)return self.attrs[k]end
    function m:SetAttribute(k,v)if self.attrs[k]~=v then self.attrs[k]=v;if k==attr then self.changed:Fire()end end end
    function m:GetAttributeChangedSignal(k)assert(k==attr);return self.changed end
    function m:FindFirstChild(k)if k=='NavigationRoot'then return root end end
    return m
end
local function player(m)return {Character=m,CharacterAdded=signal(),CharacterRemoving=signal()}end
local own=player(model());local other=player(model())
local Players={LocalPlayer=own,PlayerAdded=signal(),PlayerRemoving=signal(),GetPlayers=function()return {own,other}end}
local plays,priorities={},{};local Engine={Priority={Character=2,OwnEquipment=3.5},PlaySpatial=function(position,cue,channel,priority)assert(position.x==1 and channel=='Characters');plays[#plays+1]=cue;priorities[#priorities+1]=priority end}
local warmed=0;Engine.WarmCues=function(cues,priority)assert(#cues==4 and priority==3.5);warmed=warmed+1 end
local data={equipment={equip={sword='s',bow='b'},unequip={sword='us',bow='ub'}},cues={s='equip sword',b='equip bow',us='unequip sword',ub='unequip bow'}}
local Transition=dofile('src/shared/audio/EquipmentAudioTransition.luau')
local Shared=node{audio=node{SoundEnvironmentData=data,EquipmentAudioTransition=Transition}}
local services={Players=Players,ReplicatedStorage=node{Game1Shared=Shared}}
game={GetService=function(_,k)return assert(services[k],k)end};script={Parent=node{SoundEngine=Engine}};require=function(x)return x end
local State=dofile('src/server/weapon/EquipmentAudioState.luau')
local Equipment=dofile('src/client/audio/EquipmentSound.luau')
State.Commit(other.Character,'bow','old') -- existing replicated baseline
Equipment.Start();Equipment.Start();assert(#plays==0 and warmed==1)
local m=own.Character
State.Commit(m,'hands','',true);assert(#plays==0)
State.Commit(m,'sword','s1');assert(table.concat(plays,',')=='equip sword')
State.Commit(m,'sword','s1');assert(#plays==1)
State.Commit(m,'sword','s2');assert(table.concat(plays,',')=='equip sword,unequip sword,equip sword')
State.Commit(m,'hands','',true);State.Commit(m,'sword','s2',true);assert(#plays==3) -- failure + restore
State.Commit(m,'bow','bow1');State.Commit(m,'hands','');assert(table.concat(plays,',')=='equip sword,unequip sword,equip sword,unequip sword,equip bow,unequip bow')
State.Commit(other.Character,'sword','s3');assert(#plays==8 and plays[7]=='unequip bow' and plays[8]=='equip sword');for i=1,6 do assert(priorities[i]==3.5) end;assert(priorities[7]==2 and priorities[8]==2)
local stale=own.Character;own.CharacterRemoving:Fire(stale);own.Character=model();own.CharacterAdded:Fire(own.Character)
State.Commit(stale,'bow','stale');State.Commit(own.Character,'bow','spawn');assert(#plays==8 and next(stale.changed.handlers)==nil)
own.Character.attrs.LifeState='Dying';State.Commit(own.Character,'sword','dead');assert(#plays==8)
Players.PlayerRemoving:Fire(other);State.Commit(other.Character,'bow','removed');assert(#plays==8 and next(other.Character.changed.handlers)==nil)
-- Explicit old/new fields avoid false transition when intermediate attribute updates coalesce.
local p=Transition.Commit(nil,'sword','s1',true);p=Transition.Commit(p,'bow','b1');p=Transition.Commit(p,'sword','s1')
local observed={};Transition.Emit(Transition.Decode(p),function(e,k)observed[#observed+1]=e..' '..k end)
assert(table.concat(observed,',')=='unequip bow,equip sword')
-- Empty published bank means no listeners and no extra replicated attributes.
data.equipment={};local disabledState=dofile('src/server/weapon/EquipmentAudioState.luau');local disabledEquipment=dofile('src/client/audio/EquipmentSound.luau');local no=model();disabledState.Commit(no,'bow','none');assert(no.attrs[attr]==nil);local function count(s)local n=0;for _ in pairs(s.handlers)do n=n+1 end;return n end;local n=count(Players.PlayerAdded);disabledEquipment.Start();assert(count(Players.PlayerAdded)==n)
print('equipment actual server/client module PASS')

-- M802b: execute the real shared pool with independently overlapping switches.
local mt={__sub=function(a,b)return {Magnitude=math.abs(a.x-b.x)}end}
local function point(x)return setmetatable({x=x},mt)end
typeof=function(v)return getmetatable(v)==mt and 'Vector3' or type(v)end
warn=function()end
local now=0;os.clock=function()return now end
Random={new=function()return {NextInteger=function(_,a)return a end,NextNumber=function()return 0 end}end}
Enum={RollOffMode={Linear='Linear'}}
workspace={Terrain={}}
local loaded=true;local sounds={}
Instance={new=function(kind)
    if kind=='Attachment' then return {IsA=function(_,k)return k=='Attachment'end} end
    assert(kind=='Sound',kind)
    local s={IsLoaded=loaded,IsPlaying=false,plays=0,stops=0}
    function s:Play()self.IsPlaying=true;self.plays=self.plays+1 end
    function s:Stop()self.IsPlaying=false;self.stops=self.stops+1 end
    sounds[#sounds+1]=s;return s
end}
local Pool=dofile('src/client/audio/SpatialSoundPool.luau')
local parent={};local mixer={Group=function(c)return c end}
local function cue(event,id)
    return {event=event,group=event..id,variants={{key=id,assetId=id,volume=1,pitch=0,distance=80,duration=1.5}}}
end
local sword,bow=cue('unequip','101'),cue('equip','102')
local hit=cue('hit','103');local localStep=cue('step','104')
local function play(pool,c,priority,x)return pool:Play(point(x or 0),c,point(0),'Characters',priority or 3.5)end
local function tick(pool,t)now=t;pool:Update(now,point(0))end
local pool=Pool.new(parent,mixer)
assert(play(pool,sword));local first=pool.banks.oneShot[1].sound
now=.12;assert(play(pool,bow));local second=pool.banks.oneShot[2].sound
now=.24;assert(play(pool,sword));local third=pool.banks.oneShot[3].sound
assert(first~=third and first.IsPlaying and second.IsPlaying and third.IsPlaying)
assert(first.stops==0 and second.stops==0 and third.stops==0)
assert(not play(pool,bow,2,100)) -- distance cull preserved
-- Cold variants survive the impact freshness deadline and are not cancelled
-- by the next switch, even when both refer to the same asset ID.
loaded=false;pool=Pool.new(parent,mixer);now=1
assert(play(pool,bow));first=pool.banks.oneShot[1].sound
now=1.35;assert(play(pool,bow));second=pool.banks.oneShot[2].sound
assert(first.plays==0 and second.plays==0)
tick(pool,1.4);first.IsLoaded=true;tick(pool,1.45)
assert(first.plays==1 and first.IsPlaying and second.plays==0)
second.IsLoaded=true;tick(pool,1.7);assert(second.plays==1 and first.IsPlaying and second.IsPlaying)
now=2;assert(play(pool,sword));third=pool.banks.oneShot[3].sound
tick(pool,4.01);third.IsLoaded=true;tick(pool,4.1);assert(third.plays==0) -- bounded load timeout
-- Hit freshness is unchanged.
local contact=Pool.new(parent,mixer);now=5;assert(play(contact,hit,3));local hs=contact.banks.oneShot[1].sound
hs.IsLoaded=true;tick(contact,5.19);assert(hs.plays==0)
-- Fill only the 8 non-warm slots: new own switch takes lower priority hit
-- before dropping, and later replaces oldest switch only at saturation.
loaded=true;pool=Pool.new(parent,mixer);local warm={localStep}
for i=1,15 do warm[#warm+1]=cue('step',tostring(200+i)) end
pool:WarmSteps(warm);assert(#pool.banks.oneShot==16)
for i=1,8 do now=6+i*.01;assert(play(pool,hit,3)) end
assert(play(pool,sword));assert(#pool.banks.oneShot==24)
for i=1,7 do now=7+i*.01;assert(play(pool,bow)) end
local oldest=pool.banks.oneShot[17];assert(oldest.event=='unequip' and oldest.sound.SoundId=='rbxassetid://101')
now=8;assert(play(pool,bow));assert(oldest.sound.SoundId=='rbxassetid://102')
assert(#pool.banks.oneShot==24)
for i,c in ipairs(warm)do assert(pool.banks.oneShot[i].sound.SoundId=='rbxassetid://'..c.variants[1].assetId and not pool.banks.oneShot[i].busy) end
-- A remote switch cannot cut an own switch; an own step can still use its
-- warmed voice immediately, and is never displaced by a switch.
assert(not play(pool,sword,2))
local root={Parent=true,Position=point(0),IsA=function(_,k)return k=='BasePart'end}
assert(pool:Play(root,localStep,point(0),'Characters',4,nil,nil,true))
local stepVoice=pool.banks.oneShot[1];assert(stepVoice.busy and stepVoice.sound.IsPlaying)
now=8.4;assert(play(pool,sword));assert(stepVoice.busy and stepVoice.sound.IsPlaying and stepVoice.sound.SoundId=='rbxassetid://104')
print('M802b weapon switch layers, cold overlap, bounded saturation and protected steps PASS')
