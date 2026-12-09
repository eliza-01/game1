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
local attr='Game1WeaponAudioState'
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
local plays={};local Engine={Priority={Character=2},PlaySpatial=function(position,cue,channel,priority)assert(position.x==1 and channel=='Characters' and priority==2);plays[#plays+1]=cue end}
local data={weaponSwitch={hands='h',sword='s',bow='b',dagger='d',bigsword='g',dualswords='u'},cues={h='hands',s='sword',b='bow',d='dagger',g='bigsword',u='dualswords'}}
local Shared=node{audio=node{SoundEnvironmentData=data}}
local services={Players=Players,ReplicatedStorage=node{Game1Shared=Shared}}
game={GetService=function(_,k)return assert(services[k],k)end};script={Parent=node{SoundEngine=Engine}};require=function(x)return x end
local State=dofile('src/server/weapon/WeaponSwitchAudioState.luau')
local Switch=dofile('src/client/audio/WeaponSwitchSound.luau')
State.Commit(other.Character,'bow','old') -- existing replicated baseline
Switch.Start();Switch.Start();assert(#plays==0)
local m=own.Character
State.Commit(m,'sword','s1');assert(#plays==0 and m.attrs[attr]=='s|sword|s1')
State.Commit(m,'sword','s1');assert(#plays==0)
State.Commit(m,'sword','s2');assert(#plays==1 and plays[1]=='sword')
State.Commit(m,'hands','',true);State.Commit(m,'sword','s2',true);assert(#plays==1) -- failed transaction + restore
State.Commit(m,'bow','bow1');State.Commit(m,'dagger','d1');State.Commit(m,'bigsword','g1');State.Commit(m,'dualswords','u1');State.Commit(m,'hands','');assert(table.concat(plays,',')=='sword,bow,dagger,bigsword,dualswords,hands')
State.Commit(other.Character,'sword','s3');assert(#plays==7 and plays[7]=='sword')
local stale=own.Character;own.CharacterRemoving:Fire(stale);own.Character=model();own.CharacterAdded:Fire(own.Character)
State.Commit(stale,'bow','stale');State.Commit(own.Character,'bow','spawn');assert(#plays==7 and next(stale.changed.handlers)==nil)
own.Character.attrs.LifeState='Dying';State.Commit(own.Character,'sword','dead');assert(#plays==7)
Players.PlayerRemoving:Fire(other);State.Commit(other.Character,'bow','removed');assert(#plays==7 and next(other.Character.changed.handlers)==nil)
-- Empty published bank means no listeners and no extra replicated attributes.
data.weaponSwitch={};local disabledState=dofile('src/server/weapon/WeaponSwitchAudioState.luau');local disabledSwitch=dofile('src/client/audio/WeaponSwitchSound.luau');local no=model();disabledState.Commit(no,'bow','none');assert(no.attrs[attr]==nil);local function count(s)local n=0;for _ in pairs(s.handlers)do n=n+1 end;return n end;local n=count(Players.PlayerAdded);disabledSwitch.Start();assert(count(Players.PlayerAdded)==n)
print('weapon switch actual server/client module PASS')
