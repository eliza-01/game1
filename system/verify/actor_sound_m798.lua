-- Run real sampler/controller with narrow Roblox doubles. No mock clock.
local function eq(a,b) assert(a==b,tostring(a).." != "..tostring(b)) end
table.freeze=function(t)return t end
table.clear=function(t)for k in pairs(t)do t[k]=nil end end
math.clamp=function(x,a,b)return math.max(a,math.min(b,x))end
local nativeRequire=require
local modules={}
local function node(t) t=t or {}; function t:WaitForChild(k) return assert(self[k],k) end; return t end
local shared=node({audio=node({SoundMarkerClock='clock',SoundCueData='data'})})
local services={ReplicatedStorage=node({Game1Shared=shared}),RunService={IsStudio=function()return false end},Workspace={}}
game={GetService=function(_,k)return assert(services[k],k)end}
require=function(k)return assert(modules[k],tostring(k))end
modules.clock=dofile('src/shared/audio/SoundMarkerClock.luau')
local Sampler=dofile('src/client/audio/TrackCueSampler.luau');modules.sampler=Sampler
local walk={slot='run',markers={{time=.2,event='step'},{time=.7,event='step'}}}
local attack={slot='attack',markers={{time=0,event='attack'},{time=.25,event='release'},{time=.99,event='attack'}}}
-- M803a: same marker/phase, different actual weapon; NPC uses Default.
attack.markers[2].group='default';attack.markers[2].weaponOverrides={dagger={event='release',group='dagger'},sword={event='release',group='sword'}};attack.hasWeaponOverrides=true
local death={slot='death',markers={{time=.98,event='death'}}}
local function track(id,phase,looped,priority)
 return {Animation={AnimationId='rbxassetid://'..id},TimePosition=phase,Length=1,Speed=1,IsPlaying=true,Looped=looped,WeightTarget=1,WeightCurrent=1,Priority=priority}
end
local a=track('300',.1,true);local state={};local out={}
local function emit(m)out[#out+1]=m.event end
local function visit(t,row,dt,fresh,started,key,terminal)Sampler.Step(state,t,row,dt,'all',fresh,started,emit,key,terminal)end
visit(a,walk,.03,true,false);eq(#out,0);a.TimePosition=.21;visit(a,walk,.11,false,false);eq(#out,1)
local next=track('300',.22,true);visit(next,walk,.01,false,true);eq(#out,1) -- native handoff, no replay
next.Speed=-1;next.TimePosition=.19;visit(next,walk,.03,false,false);eq(#out,2)
local b=track('301',.02,false);visit(b,attack,.03,false,true,1);eq(#out,3);b.TimePosition=.26;visit(b,attack,.24,false,false,1);eq(#out,4)
b.Speed=-1;b.TimePosition=.1;visit(b,attack,.16,false,false,2);eq(#out,4) -- bounce
b.Speed=1;b.TimePosition=.02;visit(b,attack,.03,false,true,3);eq(#out,5) -- new attack
b.TimePosition=.98;visit(b,attack,.96,false,false,3);eq(#out,6);b.IsPlaying=false;visit(nil,nil,.02,false,false);eq(#out,7) -- terminal .99
local d=track('302',.95,false);visit(d,death,.03,true,false);d.TimePosition=.975;d.Speed=0;visit(d,death,.03,false,false,nil,true);eq(#out,8)
visit(d,death,.03,false,false,nil,true);visit(d,death,.03,false,false,nil,true);eq(#out,8)
state={};visit(d,death,.03,true,false,nil,true);visit(d,death,.03,false,false,nil,true);eq(#out,8) -- late death observer

-- Exercise actual controller selection for local sampler, remote sampler,
-- and NPC native lower source using the same clock, root and engine double.
local idle={Value=0};local movement={Value=1};local action={Value=2};local lowerPriority={Value=4}
Enum={AnimationPriority={Core={},Idle=idle,Movement=movement,Action=action}}
local pos=setmetatable({},{__sub=function()return {Magnitude=1}end})
local function animator(tracks)
 local sig={};function sig:Connect(fn)self.fn=fn;return{Disconnect=function()sig.fn=nil end}end
 return {AnimationPlayed=sig,GetPlayingAnimationTracks=function()return tracks end}
end
local function model(attrs,tracks)
 local rig={FindFirstChildWhichIsA=function()return animator(tracks)end};local an=animator(tracks);rig.FindFirstChildWhichIsA=function()return an end
 local root={Position=pos,Parent=true,IsA=function(_,k)return k=='BasePart'end}
 local m={Parent=true,GetAttribute=function(_,k)return attrs[k]end,FindFirstChild=function(_,k)if k=='Visual' or k=='ImportedRig'then return rig elseif k=='HumanoidRootPart'then return root end end}
 root.model=m;return m,root
end
local lb=track('311',.1,true,movement);local la=track('301',.1,false,action)
local rb=track('312',.1,true,movement);local ra=track('301',.1,false,action)
local nl=track('999',.1,true,lowerPriority);local na=track('301',.1,false,action)
local lm,lr=model({AnimationProfileId='human_male',LifeState='Alive'},{lb})
local rm,rr=model({AnimationProfileId='human_male',LifeState='Alive'},{rb})
local nm,nr=model({NpcSlug='guard_01',Game1NpcRuntime=true,Game1MnpcRigReady=true,LifeState='Alive'},{na,nl})
local player={Character=lm};local other={Character=rm};services.Players={LocalPlayer=player,GetPlayers=function()return{player,other}end}
modules.data={character__human_male={subjectType='characters',clipRadius=100,runAliases={['311']='300',['312']='300',['399']='300'},clips={['300']=walk,['301']=attack}},npc__guard_01={subjectType='npcs',clipRadius=100,clips={['300']=walk,['301']=attack}}}
local slow,frame;local function cb(dt,p)slow(dt,p);frame(dt,p)end;local voices={};local warmCount=0;modules.engine={Priority={Combat=3,Character=2,OwnStep=4},WarmSteps=function(cues)warmCount=warmCount+1;eq(#cues,2)end,Subscribe=function(fn,fast)if fast then frame=fn else slow=fn end end,PlaySpatial=function(root,marker,channel,priority,position,gain,immediate)voices[#voices+1]={root,marker.event,channel,marker.group,gain,immediate,priority}end}
modules.localowner={GetSoundTracks=function()return lb,la,'attack',1,'dagger' end};modules.remote={GetSoundTracks=function()return ra,rb,true,2,'sword' end};modules.lod={Visible=function()return true end};modules.visibility={Full=function()return true end};modules.index={Query=function()return{[nm]=true}end};modules.npc={GetSoundLowerTrack=function()return nl,'300',nl end}
local client=node({character=node({animation=node({CharacterAnimationController='localowner',RemotePlayerAttackController='remote'}),RemoteCharacterLod='lod'}),actor=node({MnpcClientSpatialIndex='index',ActorLocalVisibility='visibility',NpcAttackLocomotionController='npc'})})
modules.runSurface={ForSample=function(model,row)
    if model==lm and row==walk then return function(marker)
        if marker.event=='step' then return {event='step',group=':wood:step'},.4 end
        return marker
    end end
end,AppendWarmCues=function()end,Radius=function(actor)return actor.clipRadius end}
script={Parent=node({Parent=client,RunSurfaceSound='runSurface',SoundEngine='engine',TrackCueSampler='sampler'})}
local C=dofile('src/client/audio/ActorSoundController.luau');C.Start();assert(cb);cb(.03,pos);eq(#voices,0)
lb.TimePosition=.21;rb.TimePosition=.21;nl.TimePosition=.21;la.TimePosition=.26;ra.TimePosition=.26;na.TimePosition=.26
cb(.16,pos);eq(#voices,6)
local counts={};for _,v in ipairs(voices)do counts[v[1]]=(counts[v[1]]or 0)+1;eq(v[3],v[2]=='step' and 'Characters' or 'Combat')end
eq(counts[lr],2);eq(counts[rr],2);eq(counts[nr],2)
for _,v in ipairs(voices)do if v[2]=='release' then eq(v[4],v[1]==lr and 'dagger' or v[1]==rr and 'sword' or 'default') end end
for _,v in ipairs(voices)do
    if v[1]==lr and v[2]=='step' then eq(v[4],':wood:step');eq(v[5],.4);eq(v[6],true);eq(v[7],4)
    else eq(v[5],nil) end
end
cb(.03,pos);eq(#voices,6) -- no duplicate phase
-- On the frame-only callback, only the local phase advances. No new scan.
lb.TimePosition=.69;frame(.48,pos);eq(#voices,6)
lb.TimePosition=.71;rb.TimePosition=.71;nl.TimePosition=.71;frame(.02,pos);eq(#voices,7);eq(voices[7][1],lr);eq(warmCount,1)
slow(.50,pos);eq(#voices,9)
-- A weapon/Lower handoff uses the same canonical row and real track phase.
local newBase=track('399',.72,true,lowerPriority);lb=newBase
frame(.01,pos);eq(#voices,9)
newBase.TimePosition=.21;frame(.49,pos);eq(#voices,10);eq(voices[10][1],lr)
-- M800f: swim strokes are timed one-shots, independent of water enter/exit.
local swim=track('400',.1,true,movement)
modules.data.character__human_male.clips['400']={slot='swim_move',markers={{time=.2,event='swim'},{time=.7,event='swim'}}}
modules.localowner.GetSoundTracks=function()return swim,nil,nil,nil end
frame(.03,pos);eq(#voices,10)
swim.TimePosition=.21;frame(.11,pos);eq(#voices,11);eq(voices[11][1],lr);eq(voices[11][2],'swim');eq(voices[11][3],'Characters')
frame(.03,pos);eq(#voices,11)
swim.TimePosition=.71;frame(.5,pos);eq(#voices,12);eq(voices[12][2],'swim')
swim.TimePosition=.21;frame(.5,pos);eq(#voices,13);eq(voices[13][2],'swim')
print('M798 sampler, native handoff, reverse locomotion, bounce, terminal, three actor paths and M800f swim OK')
