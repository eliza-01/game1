-- Execute the actual melee arc body (Luau signature only translated), with Roblox API doubles.
local function read(path)
    local f=assert(io.open(path,'r'));local s=f:read('*a');f:close();return s
end
local source=read('src/server/combat/AttackService.luau')
local body=assert(source:match('local function applyMeleeArc%b(): boolean\r?\n(.-)\r?\nend\r?\n\r?\nlocal function scheduleMeleeArc'))
local fnSource='return function(player, character, root, serial, clientAttackId, clipId, elapsed, baseDamage)\n'..body..'\nend'
local configSource=read('src/shared/combat/WeaponBounceConfig.luau')
local accessor=assert(read('src/shared/GameOptions.luau'):match('function GameOptions%.WeaponBounceEnabled%(%): boolean(.-)\r?\nend'))
local function scenario(enabled, audio, hitCount, gathering, combat, contact, expected, weaponType, alreadyGathered)
    local calls={}
    weaponType=weaponType or 'axe'
    local function record(name) calls[#calls+1]=name end
    local options={}
    local registry={combat={weaponBounceEnabled=enabled}}
    assert(load('function GameOptions.WeaponBounceEnabled()'..accessor..'\nend','option','t',{GameOptions=options,Registry=registry}))()
    local config=assert(load(configSource,'config','t',{script={Parent={Parent={WaitForChild=function()return 'GameOptions'end}}},require=function()return options end,table={freeze=function(x)return x end}}))()
    local character={GetAttribute=function(_,k)
        return ({LifeState='Alive',EquippedWeaponType=weaponType,InCombat=combat,AttackRadius=4,MeleeArcAngle=90})[k]
    end}
    local player={Character=character}
    local session={serial=1,character=character,clientAttackId=1,weaponType=weaponType,gatheringContact=alreadyGathered}
    local env=setmetatable({
        math=setmetatable({clamp=function(x,a,b)return math.max(a,math.min(x,b))end},{__index=math}),
        Config={Range=4,MaxAimDistance=50,MeleeDefaultArcAngle=90,MeleeVerticalPadding=1},
        WeaponBounceConfig=config, AttackSessionStore={Get=function()return session end,MarkDamage=function()record('mark')end},
        SwimmingContact={IsSwimming=function()return false end},
        MeleeMovingFacing={Resolve=function()return 'facing'end},
        HostilePursuitRegistry={Count=function()record('pursuit');return 0 end},
        ContactAudio={HasWorld=function()return audio end,World=function(c)assert(c==contact);record('audio')end},
        MeleeEnvironmentContact={Query=function()record('query');return contact,contact end},
        AttackDamageResolver={Apply=function()record('damage');return hitCount,nil,hitCount end},
        GatheringService={TryHit=function(p,c,r,reach,arc,padding,facing)
            assert(p==player and c==character and reach==4 and arc==90 and padding==1 and facing=='facing')
            record('gather');return gathering end},
        triggerWeaponBounce=function()record('bounce');return true end,
    },{__index=_G})
    local arc=assert(load(fnSource,'arc','t',env))()
    local bounced=arc(player,character,{CFrame={LookVector='direction'}},1,1,'clip',0.2,1)
    assert(bounced==(expected:find('bounce',1,true)~=nil))
    assert(table.concat(calls,',')==expected,table.concat(calls,',')..' ~= '..expected)
end
local surface={}
scenario(nil,false,0,true,false,surface,'damage,gather') -- legacy missing flag is OFF
scenario(false,false,1,false,false,surface,'damage,mark,gather') -- no pre-damage rays or pursuit lookup
scenario(false,true,1,false,false,surface,'damage,mark,gather') -- actor hit needs no generic world audio ray
scenario(false,true,0,true,false,surface,'damage,gather') -- gathering owns sound
scenario(false,true,0,false,false,surface,'damage,gather,query,audio') -- sound-only world miss
scenario(true,false,0,false,false,surface,'pursuit,query,bounce') -- legacy enabled path
scenario(true,true,0,false,true,surface,'damage,gather,query,audio') -- combat suppresses bounce as before
scenario(true,false,1,false,false,nil,'pursuit,query,damage,mark,gather')
scenario(false,true,1,true,false,surface,'damage,mark,gather') -- both real contacts
scenario(false,true,1,true,false,surface,'damage,mark','axe',true) -- one gathering per session
scenario(false,true,1,true,false,surface,'damage,mark','sword') -- non-tool still fights
scenario(false,false,1,true,false,surface,'damage,mark,gather') -- gathering independent of sound configuration
print('M815: 12 actual melee arc scenarios PASS')
