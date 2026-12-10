-- Real M798 controller fixture includes M803a weapon-specific selection.
dofile('system/verify/actor_sound_m798.lua')
-- Old track completion uses the prior capture, never the incoming weapon.
local Sampler=dofile('src/client/audio/TrackCueSampler.luau')
local state,seen={},{}
local t={TimePosition=.98,Length=1,Speed=1,IsPlaying=true,Looped=false}
local row={slot='attack',markers={{time=.99,event='attack'}}}
local function emit(_,weapon) seen[#seen+1]=weapon end
Sampler.Step(state,t,row,.01,'all',true,false,emit,1,false,'dagger')
t.IsPlaying=false
Sampler.Step(state,nil,nil,.02,'all',false,false,emit,2,false,'sword')
assert(#seen==1 and seen[1]=='dagger')
print('M803a local, observer, NPC default and terminal captured weapon PASS')
