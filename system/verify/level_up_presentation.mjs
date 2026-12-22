// Real progression -> combat feedback -> local Level Up presentation.
// Only Roblox object creation, routing, tweening and time are deterministic doubles.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState} = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const source = path => readFileSync(new URL('../../'+path,import.meta.url),'utf8');
const paths = {
  Progress:'src/server/character/CharacterProgressionView.luau',
  Service:'src/server/combat/CombatFeedbackService.luau',
  Controller:'src/client/combat/CombatFeedbackController.luau',
  LevelUpPresentation:'src/client/combat/LevelUpPresentation.luau',
  LevelUpSound:'src/client/audio/LevelUpSound.luau',
  Order:'src/server/ServerEventOrder.luau',
  Ammo:'src/shared/combat/WeaponAmmo.luau',
};
assert.match(source('src/client/init.client.luau'),/CombatFeedbackController\.Start\(\)/);
const modules = Object.entries(paths).map(([name,path])=>'load.'+name+'=function()\n'+source(path)+'\nend').join('\n');

const foundation = String.raw`
local made, times, emissions, debris, tweens, packets = {}, {}, {}, {}, {}, {}
local now = 0
local function near(a,b) return math.abs(a-b) < 1e-8 end
local function advance(target)
    while true do
        table.sort(times,function(a,b)return a.when<b.when end)
        if not times[1] or times[1].when>target+1e-8 then break end
        local job=table.remove(times,1)
        now=job.when
        job.run()
    end
    now=target
end
local task={delay=function(seconds,run)table.insert(times,{when=now+seconds,run=run})end}
local function signal()
    local callbacks = {}
    return {
        Connect=function(_,fn)table.insert(callbacks,fn)end,
        Fire=function(_,...)for _,fn in ipairs(callbacks) do fn(...) end end,
    }
end
local function find(self,name)
    for _,obj in ipairs(made) do if obj.Parent==self and obj.Name==name then return obj end end
end
local function reference(name)
    return {Name=name,WaitForChild=function(_,key)return reference(key)end}
end
local function object(class,name,parent)
    local self={ClassName=class,Name=name,Parent=parent,attrs={}}
    self.IsA=function(_,check)return check==class end
    self.FindFirstChild=find
    self.WaitForChild=function(owner,key)return find(owner,key) or reference(key) end
    self.GetAttribute=function(owner,key)return owner.attrs[key] end
    self.SetAttribute=function(owner,key,value)owner.attrs[key]=value end
    self.Destroy=function(owner)
        owner.Parent=nil
        for _,child in ipairs(made) do if child.Parent==owner then child:Destroy() end end
    end
    table.insert(made,self)
    return self
end
local rs, players = object("ReplicatedStorage"), {PlayerRemoving=signal()}
local actor=object("Model","Avatar",{})
actor:SetAttribute("LifeState","Alive")
local root=object("BasePart","RootCollider",actor)
local player=object("Player","LocalPlayer")
local playerGui=object("PlayerGui","PlayerGui",player)
player.Character=actor
players.LocalPlayer=player
function players:GetPlayerFromCharacter(c) if c==player.Character then return player end end
local Instance={new=function(class)
    local obj=object(class,class)
    if class=="RemoteEvent" then
        obj.OnClientEvent=signal()
        obj.FireClient=function(self,owner,payload)
            assert(owner==player,"feedback sent to wrong player")
            table.insert(packets,payload)
            self.OnClientEvent:Fire(payload)
        end
    elseif class=="ParticleEmitter" then
        obj.Emit=function(self,count)
            assert(self.Parent.Parent==root,"nonlocal stars")
            table.insert(emissions,{emitter=self,count=count})
        end
    end
    return obj
end}
local game={GetService=function(_,name)
    return ({
        Players=players, ReplicatedStorage=rs,
        TweenService={Create=function(_,obj,spec,goal)
            return {Play=function()
                table.insert(tweens,{when=now,time=spec,object=obj,goal=goal})
                for k,v in pairs(goal) do obj[k]=v end
            end}
        end},
        Debris={AddItem=function(_,obj,seconds)
            table.insert(debris,{object=obj,seconds=seconds})
            task.delay(seconds,function()obj:Destroy()end)
        end},
    })[name]
end}
local function vec(x,y,z)return {X=x,Y=y,Z=z}end
local Vector2,Vector3={new=vec},{new=vec}
local Color3={fromRGB=vec,new=vec}
local UDim2={fromScale=vec,fromOffset=vec,new=function(...)return {...}end}
local TweenInfo={new=function(t)return t end}
local NumberRange={new=function(a,b)return {Min=a,Max=b}end}
local NumberSequence,ColorSequence={new=function(v)return v end},{new=function(v)return v end}
local NumberSequenceKeypoint={new=function(t,v)return {t,v}end}
local Enum={NormalId={Bottom="Bottom"},Font={GothamBold="GothamBold"}}
local script={Parent=reference("ModuleFolder")}
script.Parent.Parent=reference("Container")
local restores, hitLabels, soundCount, warmCount = 0, 0, 0, 0
local cue={event="level_up",group=":reward:hit",variants={{assetId="901"}}}
local deps={
    AttackFeedbackPolicy={}, HostilePursuitRegistry={},
    CombatFloatingText={ShowDamage=function()hitLabels+=1 end},
    Balance={LevelForXP=function(xp)return math.floor(xp/100)+1 end,Threshold=function(level)return (level-1)*100 end,Level=function()return {xpNext=100}end},
    CharacterStatsService={SetProgressionLevel=function(c,level)
        c:SetAttribute("Level",level); c:SetAttribute("MaxHP",80+20*level); c:SetAttribute("Damage",6+3*level)
    end},
    CharacterHealing={Restore=function(c,maxHp)c:SetAttribute("HP",maxHp); restores+=1 end},
    RewardReceipts={},
    SoundEnvironmentData={events={},progression=if useSound then {level_up="progression|level_up"} else nil,
        cues=if useSound then {["progression|level_up"]=cue} else {}},
    SoundEngine={
        Priority={Interface=3},
        WarmCues=function(cues,priority)
            assert(#cues==1 and cues[1]==cue and priority==3)
            warmCount+=1
        end,
        PlayLocal=function(resolved,channel,priority)
            assert(resolved==cue and channel=="Interface" and priority==3)
            soundCount+=1
        end,
    },
}
local function typeof(v)if v==root.Position and v~=nil then return "Vector3" end return type(v) end
local function require(ref)
    assert(ref.Name~="SoundEngine" or useSound,"unset cue must not start audio")
    return assert(deps[ref.Name],ref.Name)
end
local load={}
`;
const exercise = String.raw`
deps.ServerEventOrder=load.Order()
deps.WeaponAmmo=load.Ammo()
deps.BowAmmoClient={Notice=function() error("A level-up must not show bow feedback") end}
deps.LevelUpSound=load.LevelUpSound()
deps.LevelUpPresentation=load.LevelUpPresentation()
deps.CombatFeedbackService=load.Service()
local service,controller,progress=deps.CombatFeedbackService,load.Controller(),load.Progress()
service.Start(); controller.Start(); controller.Start()
assert(warmCount==(if useSound then 1 else 0))
local remote=assert(find(assert(find(rs,"Game1Remotes")),"CombatFeedback"))
progress.Publish(actor,100,0,false)
progress.Publish(actor,199,0,true)
assert(#packets==0 and #emissions==0,"loading/XP inside same level must not celebrate")
remote.OnClientEvent:Fire({kind="level-up",target={},level=3,serial=99999})
remote.OnClientEvent:Fire({kind="level-up",target=actor,level="bad",serial=99999})
remote.OnClientEvent:Fire({kind="level-up",target=actor,level=3})
assert(soundCount==0,"loading and invalid payloads silent")
assert(#emissions==0 and find(playerGui,"Game1LevelUp")==nil,"malformed or nonlocal notices")
progress.Publish(actor,200,0,true)
assert(restores==1 and actor:GetAttribute("HP")==140 and #packets==1,"authoritative earned upgrade")
remote.OnClientEvent:Fire(table.clone(packets[1]))
assert(soundCount==(if useSound then 1 else 0),"one sound, even with repeated server event")
local burst,starCount=#emissions,0
assert(burst==5 and #debris==burst,"original five emitters, each with a cleanup")
for i,row in ipairs(emissions) do
    local e=row.emitter
    local attachment=e.Parent
    assert(attachment.Name=="LevelUpStars" and attachment.Position.Y==7)
    assert(near(math.sqrt(attachment.Position.X^2+attachment.Position.Z^2),1.6),"original ring")
    assert(row.count==15 and e.EmissionDirection=="Bottom" and e.Rate==0 and e.LockedToPart,"one downward burst")
    assert(e.Texture=="rbxasset://textures/particles/sparkles_main.dds" and e.LightEmission==.85)
    assert(e.Speed.Min==3.5 and e.Speed.Max==6 and e.Acceleration.Y==-3,"original trajectory")
    assert(near(e.TimeScale,1/3) and near(e.Lifetime.Min/e.TimeScale,2.7) and near(e.Lifetime.Max/e.TimeScale,4.35))
    assert(debris[i].object==attachment and near(debris[i].seconds,4.8) and debris[i].seconds>e.Lifetime.Max/e.TimeScale)
    starCount+=row.count
end
assert(starCount==75)
local gui=assert(find(playerGui,"Game1LevelUp"))
local panel=assert(find(gui,"LevelUpNotice"))
local title,gains=assert(find(panel,"Level")),assert(find(panel,"Gains"))
assert(panel:GetAttribute("WorldInputPassthrough") and not panel.Active and gui.ResetOnSpawn)
assert(title.Text=="Level 3" and gains.Text=="+20 HP    +3 ATK" and title.Font=="GothamBold")
assert(#tweens==2 and near(tweens[1].time,.2),"original fade in")
advance(3.64);assert(gui.Parent and #tweens==2 and title.TextTransparency==0,"does not fade early")
advance(3.65);assert(gui.Parent and #tweens==4 and near(tweens[3].time,.35),"adds exactly 2 seconds to the hold")
advance(4.05);assert(gui.Parent==nil and debris[1].object.Parent==root,"UI and particles clean up independently")
advance(4.8);for _,job in ipairs(debris) do assert(job.object.Parent==nil) end
progress.Publish(actor,300,0,true)
local prev=assert(find(playerGui,"Game1LevelUp"))
advance(5.1);progress.Publish(actor,400,0,true)
local latest=assert(find(playerGui,"Game1LevelUp"))
assert(prev.Parent==nil and latest~=prev,"latest level replaces older UI without duplicates")
remote.OnClientEvent:Fire(table.clone(packets[2]))
assert(find(playerGui,"Game1LevelUp")==latest and soundCount==(if useSound then 3 else 0),"old replay after newer valid levels is ignored")
advance(8.7);assert(latest.Parent==playerGui,"older timer cannot close replacement")
advance(9.15);assert(latest.Parent==nil)
root.Position=vec(1,2,3)
service.PublishDamage(actor,actor,9,false)
assert(hitLabels==2,"ordinary damage routing still works in combat feedback")
return "level-up path OK"
`;
const state=await LuauState.createAsync({print:()=>{}});
try {
  for(const enabled of [false,true]){
    const chunk='local useSound='+enabled+'\n'+foundation+modules+exercise;
    assert.deepEqual(await state.loadstring(chunk,'level-up-presentation',true)(),['level-up path OK']);
  }
  console.log('PASS: earned owner level-up; unchanged stars/text and damage feedback; one local Interface cue per confirmation including replays, silence/unwarmed when unconfigured.');
} finally {state.destroy();}
