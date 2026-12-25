-- Local prototype. Only authored geometry and GPU effects; no physics or remotes.
local Preview={}
local GLOW_TEXTURE="rbxasset://textures/gradient.png"
local AXIAL_TEXTURE="rbxasset://textures/glow.png"
local FIRE_TEXTURE="rbxasset://textures/particles/fire_main.dds"
local WISP_TEXTURE="rbxasset://textures/particles/smoke_main.dds"
local Schema=require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("weapon"):WaitForChild("EnchantFxSchema"))
local SpatialRoot=require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local Palette=require(script.Parent:WaitForChild("WeaponFxPalette"))
local Spiral=require(script.Parent:WaitForChild("WeaponFxSpiral"))
local defaults=table.clone(Schema.defaults)
for _,key in {"glowColor","flameColor","lightColor","spiralColor"}do defaults[key]=Color3.fromHex(defaults[key]:sub(2)) end
defaults.flamePalette=table.freeze(table.clone(defaults.flamePalette))
Preview.Defaults=table.freeze(defaults)
Preview.ColorModes=table.freeze(table.clone(Schema.colorModes))
Preview.MaxPaletteColors=Schema.maxPaletteColors
Preview.SupportsColorMode=Palette.SupportsMode
local fields={}
for _,field in ipairs(Schema.fields)do table.insert(fields,{field.key,field.label,field.min,field.max,field.step}) end
Preview.Fields=table.freeze(fields)

local function number(value,fallback,lo,hi)
    return if type(value)=="number" and value==value and math.abs(value)<math.huge then math.clamp(value,lo,hi) else fallback
end
function Preview.Normalize(raw)
    local s=table.clone(Preview.Defaults)
    s.flamePalette=table.clone(s.flamePalette)
    if type(raw)~="table" then return s end
    for _,field in ipairs(Preview.Fields) do
        s[field[1]]=number(raw[field[1]],s[field[1]],field[3],field[4])
        if field[1]=="spiralCount" then s[field[1]]=math.round(s[field[1]]) end
    end
    for _,key in {"glow","flame","particleSpeedAuto","flameBlink","light","lightColorAuto","spiral","spiralColorAuto"} do if type(raw[key])=="boolean" then s[key]=raw[key] end end
    if raw.flameStyle=="flow" or raw.flameStyle=="ribbon" or raw.flameStyle=="particle" or raw.flameStyle=="lineage" then s.flameStyle=raw.flameStyle end
    for _,key in {"glowColor","flameColor","lightColor","spiralColor"} do
        if typeof(raw[key])=="Color3" then s[key]=raw[key]
        elseif type(raw[key])=="string" and raw[key]:match("^#%x%x%x%x%x%x$") then s[key]=Color3.fromHex(raw[key]:sub(2)) end
    end
    local rawPalette=raw.flamePalette
    if type(rawPalette)=="string" then
        local ok,decoded=pcall(function()return game:GetService("HttpService"):JSONDecode(rawPalette)end)
        rawPalette=if ok then decoded else nil
    end
    local colors={}
    if type(rawPalette)=="table" then
        for _,hex in ipairs(rawPalette)do
            if type(hex)=="string" and hex:match("^#%x%x%x%x%x%x$") then table.insert(colors,hex:lower()) end
            if #colors>=Preview.MaxPaletteColors then break end
        end
    end
    if #colors==0 then colors={"#"..s.flameColor:ToHex():lower()} end
    s.flamePalette=colors;s.flameColor=Color3.fromHex(colors[1]:sub(2))
    if table.find(Preview.ColorModes,raw.flameColorMode) then s.flameColorMode=raw.flameColorMode end
    return s
end
function Preview.LightColor(settings)
    if not settings.lightColorAuto then return settings.lightColor end
    return if settings.glow and settings.glowBrightness>0 then settings.glowColor else settings.flameColor
end
function Preview.Encode(raw)
    local s=Preview.Normalize(raw)
    for _,key in {"glowColor","flameColor","lightColor","spiralColor"}do s[key]="#"..s[key]:ToHex() end
    return s
end

-- Each flame style has an authored default and its own editable draft.
-- Glow is deliberately excluded from the flame style keys.
Preview.Styles=table.freeze(table.clone(Schema.styles))
local overrides=Schema.styleOverrides
Preview.FlameKeys=table.freeze({"flame","start","length","flameWidth","flameBrightness","flameBaseGlow",
    "flameSpeed","flameRate","particleRate","particleSpeed","particleSpeedAuto","flameBlink","flameBlinkHz","particleStretch","particleSize","flameColor","flamePalette","flameColorMode"})
Preview.GlowKeys=table.freeze({"glow","glowStart","glowLength","glowWidth","glowBrightness","glowSoftness","glowSpeed","glowColor"})
Preview.SpiralKeys=table.freeze({"spiral","spiralCount","spiralRadius","spiralTurns","spiralSpeed","spiralSize","spiralColor","spiralColorAuto"})
local function copyKeys(target,source,keys)
    for _,key in ipairs(keys)do target[key]=if key=="flamePalette" and type(source[key])=="table" then table.clone(source[key]) else source[key] end
end
function Preview.StylePreset(style)
    local preset=table.clone(Preview.Defaults)
    preset.flamePalette=table.clone(preset.flamePalette)
    preset.flameStyle=if overrides[style] then style else "lineage"
    for key,value in pairs(overrides[preset.flameStyle])do preset[key]=value end
    return preset
end
function Preview.RememberStyle(drafts,settings)
    local style=settings.flameStyle
    local draft=drafts[style] or Preview.StylePreset(style)
    copyKeys(draft,settings,Preview.FlameKeys)
    drafts[style]=draft
end
function Preview.NewStyleDrafts(settings,previous)
    local drafts={}
    for _,style in ipairs(Preview.Styles)do
        local draft=Preview.StylePreset(style)
        if previous and type(previous[style])=="table" then
            local raw=table.clone(draft)
            for _,key in ipairs(Preview.FlameKeys)do
                if previous[style][key]~=nil then raw[key]=previous[style][key] end
            end
            if previous[style].flamePalette==nil then raw.flamePalette=nil end
            copyKeys(draft,Preview.Normalize(raw),Preview.FlameKeys)
        end
        drafts[style]=draft
    end
    Preview.RememberStyle(drafts,settings)
    return drafts
end
function Preview.SwitchStyle(drafts,current,nextStyle)
    Preview.RememberStyle(drafts,current)
    local next=table.clone(current)
    next.flameStyle=nextStyle
    copyKeys(next,drafts[nextStyle] or Preview.StylePreset(nextStyle),Preview.FlameKeys)
    return Preview.Normalize(next)
end
function Preview.ResetSection(drafts,current,section)
    local next=table.clone(current)
    if section=="glow" then copyKeys(next,Preview.Defaults,Preview.GlowKeys)
    elseif section=="spiral" then copyKeys(next,Preview.Defaults,Preview.SpiralKeys)
    else
        local preset=Preview.StylePreset(current.flameStyle)
        copyKeys(next,preset,Preview.FlameKeys)
        Preview.RememberStyle(drafts,next)
    end
    return next
end

-- Cache a blade segment relative to the real grip's rigid MeshPart.
-- The side extending farther from the pivot is the blade, not the hilt.
function Preview.Geometry(weapon)
    local grip=weapon:FindFirstChild("Game1WeaponGrip",true)
    local part=grip and grip.Parent
    if not grip or not grip:IsA("Attachment") or not part or not part:IsA("BasePart") then return nil end
    local pivotFrame=weapon:GetPivot()
    local pivot=pivotFrame.Position
    local box,size=weapon:GetBoundingBox()
    local axis, span=box.RightVector,size.X
    if size.Y>span then axis,span=box.UpVector,size.Y end
    if size.Z>span then axis,span=box.LookVector,size.Z end
    local center=(box.Position-pivot):Dot(axis)
    if center<0 then axis=-axis;center=-center end
    local length=span*.5+center
    if length<.1 then return nil end
    local weaponType=weapon:GetAttribute("WeaponType")
    return {part=part,grip=grip,pivot=part.CFrame:ToObjectSpace(pivotFrame),
        origin=part.CFrame:PointToObjectSpace(pivot),direction=part.CFrame:VectorToObjectSpace(axis).Unit,
        length=length,reverseLength=if weaponType=="bow" then math.max(0,span*.5-center) else 0,
        weaponType=weaponType}
end

local function attach(parent,name)
    local a=Instance.new("Attachment");a.Name=name;a.Parent=parent;return a
end
local function beam(parent,name,a,b,texture)
    local fx=Instance.new("Beam")
    fx.Name=name;fx.Attachment0=a;fx.Attachment1=b
    fx.FaceCamera=true;fx.Segments=8;fx.Texture=texture
    fx.LightEmission=1;fx.LightInfluence=0;fx.Enabled=false
    fx.Parent=parent
    return fx
end
local function sequence(a,b,c,d)
    return NumberSequence.new({
        NumberSequenceKeypoint.new(0,a),NumberSequenceKeypoint.new(.08,b),
        NumberSequenceKeypoint.new(.88,c),NumberSequenceKeypoint.new(1,d),
    })
end
-- One client heartbeat for all visible weapons; no work when idle.
-- Opacity is sampled from a cosine and cached as NumberSequences, because
-- TweenService cannot interpolate a NumberSequence property directly.
local pulseSteps=64
local effectCallbacks={}
local effectConnection
local function setEffectUpdate(callback,enabled)
    effectCallbacks[callback]=if enabled then true else nil
    if next(effectCallbacks) then
        if not effectConnection then
            effectConnection=game:GetService("RunService").Heartbeat:Connect(function()
                local now=os.clock()
                for update in pairs(effectCallbacks)do update(now) end
            end)
        end
    elseif effectConnection then
        effectConnection:Disconnect();effectConnection=nil
    end
end
local function alphaProfile(base)
    return {base=base,frames={[0]=NumberSequence.new(1),[pulseSteps]=base}}
end
local function pulseAlpha(profile,step)
    local cached=profile.frames[step]
    if cached then return cached end
    local points={}
    local opacity=step/pulseSteps
    for i,k in ipairs(profile.base.Keypoints)do
        points[i]=NumberSequenceKeypoint.new(k.Time,1-(1-k.Value)*opacity,k.Envelope*opacity)
    end
    cached=NumberSequence.new(points)
    profile.frames[step]=cached
    return cached
end
local flowAlpha=alphaProfile(sequence(1,.22,.38,1))
local ribbonAlpha=alphaProfile(NumberSequence.new({
    NumberSequenceKeypoint.new(0,1),NumberSequenceKeypoint.new(.33,.40),
    NumberSequenceKeypoint.new(.67,.46),NumberSequenceKeypoint.new(1,1)}))
local lineageAlpha=alphaProfile(NumberSequence.new({
    NumberSequenceKeypoint.new(0,1),NumberSequenceKeypoint.new(.20,.5),
    NumberSequenceKeypoint.new(.68,.5),NumberSequenceKeypoint.new(1,1)}))
local particleAlpha=alphaProfile(sequence(.82,.5,.60,1))
local wispAlpha=alphaProfile(NumberSequence.new({
    NumberSequenceKeypoint.new(0,1),NumberSequenceKeypoint.new(.15,.16),
    NumberSequenceKeypoint.new(.65,.48),NumberSequenceKeypoint.new(1,1)}))
-- A camera-facing longitudinal beam degenerates when viewed along its axis.
-- Crossfade to three overlapping transverse radial quads along each layer.
-- Full side-on appearance stays unchanged. No extra particles or lights.
function Preview.AxialWeight(dot)
    -- Leave the original effect untouched until within ~18 degrees of the axis.
    local x=math.clamp((math.abs(dot)-.95)/.048,0,1)
    return x*x*(3-2*x)
end
local axialAlpha=alphaProfile(NumberSequence.new(.42))
local function axialQuad(parent,name)
    local left,right=attach(parent,name.."A"),attach(parent,name.."B")
    local fx=beam(left,name,left,right,AXIAL_TEXTURE)
    fx.TextureMode=Enum.TextureMode.Stretch
    fx.Segments=1;fx.TextureSpeed=0
    return {a=left,b=right,fx=fx}
end
-- Each branch is the same GPU effect implementation. Bow halves share the
-- original rate, axial-quads, wisp and animated-beam segment budgets.
local function createBranch(geometry,fireTexture,budget,quadCount,wispCount,suffix)
    local part=geometry.part
    local originalDirection=geometry.direction
    local direction=originalDirection
    local a,b=attach(part,"Game1FxBladeStart"..suffix),attach(part,"Game1FxBladeEnd"..suffix)
    local ga,gb=attach(part,"Game1FxGlowStart"..suffix),attach(part,"Game1FxGlowEnd"..suffix)
    local glow=beam(ga,"GlowHalo",ga,gb,GLOW_TEXTURE)
    local core=beam(ga,"GlowCore",ga,gb,GLOW_TEXTURE)
    local fire=beam(a,"FlameFlow",a,b,FIRE_TEXTURE)
    glow.TextureMode=Enum.TextureMode.Stretch
    core.TextureMode=Enum.TextureMode.Stretch
    glow.Segments=math.max(3,math.round(8*budget));core.Segments=glow.Segments
    fire.TextureMode=Enum.TextureMode.Wrap;fire.TextureLength=1.4
    glow.ZOffset=.015;core.ZOffset=.025;fire.ZOffset=.035
    glow.Transparency=sequence(1,.32,.38,1)
    core.Transparency=sequence(1,.38,.48,1)
    fire.Transparency=sequence(1,.22,.38,1)
    local sockets={}
    local flameEnd,glowEnd
    local glowAlpha,coreAlpha
    local glowActive,flameActive=false,false
    local axialGlowStep,axialFlameStep=0,0
    local lastView=0
    local side=direction:Cross(if math.abs(direction:Dot(Vector3.yAxis))>.95 then Vector3.zAxis else Vector3.yAxis).Unit
    local function prepareEnd(caps,name,first,last,size,color,brightness)
        caps=caps or {}
        local distance=last-first
        -- Keep a diffuse cross-section at the beginning, middle and end.
        -- The broad, overlapping sprites avoid a single bright dot at the tip.
        local width=math.max(.01,size*1.25,math.min(distance*.40,size*1.65))
        for i=1,quadCount do
            local fraction=if quadCount==3 then ({.15,.50,.85})[i] else (i-.5)/quadCount
            local cap=caps[i] or axialQuad(part,name..suffix..i)
            caps[i]=cap
            local center=geometry.origin+direction*(first+distance*fraction)
            local diameter=width*(if i==2 then 1 else .9)
            cap.a.Position=center-side*diameter*.5
            cap.b.Position=center+side*diameter*.5
            cap.fx.Width0=diameter;cap.fx.Width1=diameter
            cap.fx.Color=ColorSequence.new(color)
            cap.fx.Brightness=brightness*.48
        end
        return caps
    end
    local function removeEnd(caps)
        if caps then for _,cap in ipairs(caps)do cap.a:Destroy();cap.b:Destroy() end end
    end
    local function showEnd(caps,step)
        if not caps then return end
        local alpha=if step>0 then pulseAlpha(axialAlpha,step) else nil
        for _,cap in ipairs(caps)do
            cap.fx.Enabled=step>0
            if alpha then cap.fx.Transparency=alpha end
        end
    end
    local function angleStep(camera,first,last)
        if not camera then return 0 end
        local toward=camera.CFrame.Position-(first.WorldPosition+last.WorldPosition)*.5
        if toward.Magnitude<.001 then return pulseSteps end
        return math.round(Preview.AxialWeight(toward.Unit:Dot(part.CFrame:VectorToWorldSpace(direction)))*pulseSteps)
    end
    local function createFlicker()
        if #sockets>0 then return end
        for i=1,wispCount do
        local socket=attach(part,"Game1FxFlame"..suffix..i)
        local wisps=Instance.new("ParticleEmitter")
        wisps.Name="FlameWisps";wisps.Texture=WISP_TEXTURE
        wisps.Enabled=false;wisps.LightEmission=1;wisps.LightInfluence=0
        wisps.LockedToPart=true;wisps.EmissionDirection=Enum.NormalId.Front
        wisps.Orientation=Enum.ParticleOrientation.FacingCamera
        wisps.Lifetime=NumberRange.new(.32,.68);wisps.SpreadAngle=Vector2.new(24,24)
        wisps.Rotation=NumberRange.new(-45,45);wisps.RotSpeed=NumberRange.new(-35,35)
        wisps.Transparency=wispAlpha.base
        wisps.Parent=socket
            sockets[i]={socket=socket,emitter=wisps}
        end
    end
    local function clearFlicker()
        for _,row in ipairs(sockets)do row.socket:Destroy()end
        table.clear(sockets)
    end
    local trailPool={}
    local trailStyle,trailAlpha,trailRate,randomTrail=nil,nil,0,false
    local function clearTrail()
        for _,trail in pairs(trailPool)do trail:Destroy() end
        table.clear(trailPool);trailStyle=nil;trailAlpha=nil;trailRate=0;randomTrail=false
    end
    local function newTrail(lineage)
        local trail=Instance.new("ParticleEmitter")
        trail.Name="BladeFireParticles";trail.Enabled=false
        trail.Texture=if lineage then FIRE_TEXTURE else (fireTexture or FIRE_TEXTURE)
        trail.LightEmission=1;trail.LightInfluence=0
        trail.LockedToPart=true;trail.EmissionDirection=Enum.NormalId.Front
        trail.Orientation=Enum.ParticleOrientation.VelocityParallel
        trail.Rotation=NumberRange.new(0);trail.RotSpeed=NumberRange.new(0)
        trail.SpreadAngle=Vector2.new(0,0);trail.Parent=a
        return trail
    end
    local function trailColor(color)
        return ColorSequence.new(color:Lerp(Color3.new(1,1,1),.18),color)
    end
    local function configureTrail(s,distance,colorMode,colors)
        local lineage=s.flameStyle=="lineage"
        local random=colorMode=="random"
        if trailStyle~=s.flameStyle or randomTrail~=random then clearTrail() end
        randomTrail=random;trailStyle=s.flameStyle
        local keys=if random then colors else {"single"}
        local wanted={}
        for _,key in ipairs(keys)do wanted[key]=true end
        for key,trail in pairs(trailPool)do if not wanted[key] then trail:Destroy();trailPool[key]=nil end end
        local speed=if s.particleSpeedAuto then distance/2 else s.particleSpeed
        local lifespan=if s.particleSpeedAuto or speed==0 then 2 else math.clamp(distance/speed,.000001,2)
        local rate=if lineage then math.min(s.particleRate,4,8/lifespan) else math.min(s.particleRate,24/lifespan)
        trailRate=if s.flameBrightness>0 then rate*budget else 0
        local velocity=if lineage then NumberRange.new(speed*.75,speed) else NumberRange.new(speed)
        local lifetime=NumberRange.new(lifespan)
        local squash=NumberSequence.new(-s.particleStretch)
        local tongueSize=s.flameWidth*s.particleSize/100
        local size
        if lineage then
            size=NumberSequence.new({NumberSequenceKeypoint.new(0,tongueSize*.85),NumberSequenceKeypoint.new(1,tongueSize*.425)})
            trailAlpha=lineageAlpha
        else
            size=NumberSequence.new({NumberSequenceKeypoint.new(0,tongueSize*.38),NumberSequenceKeypoint.new(.22,tongueSize*.67),
                NumberSequenceKeypoint.new(.80,tongueSize*.50),NumberSequenceKeypoint.new(1,tongueSize*.12)})
            trailAlpha=particleAlpha
        end
        for _,key in ipairs(keys)do
            local trail=trailPool[key]
            if not trail then trail=newTrail(lineage);trailPool[key]=trail end
            trail.Speed=velocity;trail.Lifetime=lifetime;trail.Squash=squash;trail.Size=size
            trail.Brightness=s.flameBrightness*(if lineage then .26 else .13)
            -- Random never recolors live particles: each pool member retains
            -- its own fixed Color and emits only from the shared scheduler.
            trail.Color=trailColor(if random then Color3.fromHex(key:sub(2)) else s.flameColor)
            trail.Transparency=trailAlpha.base
            trail.Rate=if random then 0 else trailRate
            trail.Enabled=not random and trailRate>0
        end
    end
    local function emitColor(hex)
        local trail=trailPool[hex]
        if randomTrail and trailRate>0 and trail then trail:Emit(1) end
    end
    local closed=false
    local spiral,spiralActive
    local spiralAuto=false
    local currentStep,currentFlameAxial,currentGlowAxial
    local fireAlpha=flowAlpha
    local baseFireEnabled=false
    local function flameVisibility(step)
        local sideStep=math.round(step*(1-axialFlameStep/pulseSteps))
        fire.Transparency=pulseAlpha(fireAlpha,sideStep)
        for _,trail in pairs(trailPool)do trail.Transparency=pulseAlpha(trailAlpha,sideStep) end
        for _,row in ipairs(sockets)do row.emitter.Transparency=pulseAlpha(wispAlpha,sideStep) end
        showEnd(flameEnd,math.round(step*axialFlameStep/pulseSteps))
    end
    local function updateEffects(now,force,step)
        if closed then return end
        if spiralActive then spiral.Update(now,force) end
        if not (glowActive or flameActive) and not force then return end
        if force or now-lastView>=1/30 then
            lastView=now
            local camera=workspace.CurrentCamera
            axialFlameStep=if flameActive then angleStep(camera,a,b) else 0
            axialGlowStep=if glowActive then angleStep(camera,ga,gb) else 0
        end
        if force or step~=currentStep or axialFlameStep~=currentFlameAxial then
            currentStep=step;currentFlameAxial=axialFlameStep
            flameVisibility(step)
        end
        if force or axialGlowStep~=currentGlowAxial then
            currentGlowAxial=axialGlowStep
            if glowAlpha then glow.Transparency=pulseAlpha(glowAlpha,pulseSteps-axialGlowStep) end
            if coreAlpha then core.Transparency=pulseAlpha(coreAlpha,pulseSteps-axialGlowStep) end
            showEnd(glowEnd,axialGlowStep)
        end
    end
    local function updateFlameColor(color)
        if spiralActive and spiralAuto then spiral.SetColor(color) end
        fire.Color=if fire.TextureMode==Enum.TextureMode.Stretch then ColorSequence.new({
            ColorSequenceKeypoint.new(0,color),ColorSequenceKeypoint.new(.33,color:Lerp(Color3.new(1,1,1),.3)),
            ColorSequenceKeypoint.new(.67,color),ColorSequenceKeypoint.new(1,color)}) else ColorSequence.new(color)
        if not randomTrail and trailPool.single then trailPool.single.Color=trailColor(color) end
        if flameEnd then local seq=ColorSequence.new(color);for _,cap in ipairs(flameEnd)do cap.fx.Color=seq end end
        if #sockets>0 then local seq=ColorSequence.new(color:Lerp(Color3.new(1,1,1),.35),color);for _,row in ipairs(sockets)do row.emitter.Color=seq end end
    end
    local function onAxis(distance)
        local origin=geometry.origin+direction*distance
        local up=if math.abs(direction:Dot(Vector3.yAxis))>.95 then Vector3.zAxis else Vector3.yAxis
        return CFrame.lookAt(origin,origin+direction,up)
    end
    local function apply(s,colorMode,colors,step,now,cubeCount)
        if closed then return false end
        -- Rotate the authored axis in the model pivot's local coordinates;
        -- the rig, grip and world-light socket never move with this adjustment.
        local tilt=CFrame.Angles(math.rad(s.rotationX),math.rad(s.rotationY),math.rad(s.rotationZ))
        local axis=geometry.mirrorAxis or originalDirection
        local tilted=geometry.pivot:VectorToWorldSpace(tilt:VectorToWorldSpace(geometry.pivot:VectorToObjectSpace(axis))).Unit
        -- The other half of a bow mirrors the longitudinal component across
        -- the plane through its pivot. Preserve the transverse bend so the
        -- two halves follow a curved bow instead of a tilted straight line.
        direction=if geometry.mirrorAxis then (tilted-axis*(2*tilted:Dot(axis))).Unit else tilted
        side=direction:Cross(if math.abs(direction:Dot(Vector3.yAxis))>.95 then Vector3.zAxis else Vector3.yAxis).Unit
        local offset=math.min(s.start,math.max(0,geometry.length-.05))
        local finish=offset+(geometry.length-offset)*s.length/100
        a.CFrame=onAxis(offset);b.CFrame=onAxis(finish)
        if s.spiral and cubeCount>0 then
            spiral=spiral or Spiral.Create(part)
            spiralAuto=s.spiralColorAuto
            spiralActive=spiral.Apply(s,cubeCount,geometry.origin,direction,offset,finish,now,if spiralAuto then s.flameColor else s.spiralColor)
        elseif spiral then spiral.Destroy();spiral=nil;spiralActive=false end
        local glowOffset=math.min(s.glowStart,math.max(0,geometry.length-.05))
        local glowFinish=glowOffset+(geometry.length-glowOffset)*s.glowLength/100
        ga.CFrame=onAxis(glowOffset);gb.CFrame=onAxis(glowFinish)
        -- Softness 0 preserves the original narrow, bright variant.
        -- The softer profile spreads the same gradient across a wider halo,
        -- avoids a saturated white core and feathers both ends.
        local softness=s.glowSoftness/100
        glow.Width0=s.glowWidth*(1+.75*softness)
        glow.Width1=s.glowWidth*(.57+.48*softness)
        core.Width0=s.glowWidth*(.40+.25*softness)
        core.Width1=s.glowWidth*(.24+.20*softness)
        glow.Brightness=s.glowBrightness*(1-.65*softness)
        core.Brightness=s.glowBrightness*(1.25-1.10*softness)
        glowAlpha=alphaProfile(sequence(1,.32+.33*softness,.38+.38*softness,1))
        coreAlpha=alphaProfile(sequence(1,.38+.45*softness,.48+.40*softness,1))
        glow.TextureSpeed=s.glowSpeed;core.TextureSpeed=s.glowSpeed
        glow.Color=ColorSequence.new(s.glowColor)
        core.Color=ColorSequence.new(s.glowColor:Lerp(Color3.new(1,1,1),.55))
        local particle=s.flameStyle=="particle" or s.flameStyle=="lineage"
        local ribbon=s.flameStyle~="flow"
        -- One beam in either mode, never stack a filler beam over the flame.
        -- The native gradient has a continuous opaque center across the entire
        -- horizontal texture, unlike the tiled fire sprite. Three segments
        -- suffice for the four transparency and color stops (six triangles).
        fire.Texture=if ribbon then GLOW_TEXTURE else FIRE_TEXTURE
        fire.TextureMode=if ribbon then Enum.TextureMode.Stretch else Enum.TextureMode.Wrap
        fire.Segments=if ribbon then 3 else math.max(3,math.round(8*budget))
        fire.Width0=s.flameWidth*(if ribbon then .75 else 1)
        fire.Width1=s.flameWidth*(if ribbon then .50 else .68)
        fire.Brightness=s.flameBrightness*(if particle then .13*s.flameBaseGlow/100 elseif ribbon then .22 else 1)
        fire.Color=if ribbon then ColorSequence.new({
            ColorSequenceKeypoint.new(0,s.flameColor),
            ColorSequenceKeypoint.new(.33,s.flameColor:Lerp(Color3.new(1,1,1),.3)),
            ColorSequenceKeypoint.new(.67,s.flameColor),
            ColorSequenceKeypoint.new(1,s.flameColor)})
            else ColorSequence.new(s.flameColor)
        fireAlpha=if ribbon then ribbonAlpha else flowAlpha
        fire.TextureSpeed=if ribbon then 0 else s.flameSpeed
        glow.Enabled=s.glow;core.Enabled=s.glow;baseFireEnabled=s.flame and (not particle or s.flameBaseGlow>0)
        if particle and s.flame then configureTrail(s,finish-offset,colorMode,colors) else clearTrail() end
        local showFlicker=not ribbon and s.flame and s.flameRate>0
        if showFlicker then createFlicker() else clearFlicker() end
        for i,row in ipairs(sockets) do
            row.socket.CFrame=onAxis(offset+(finish-offset)*(i-.5)/#sockets)
            local e=row.emitter
            e.Rate=s.flameRate*budget/#sockets;e.Brightness=s.flameBrightness*.65
            e.Speed=NumberRange.new(s.flameSpeed*.35,s.flameSpeed*1.6)
            e.Size=NumberSequence.new({NumberSequenceKeypoint.new(0,s.flameWidth*.24),
                NumberSequenceKeypoint.new(.3,s.flameWidth*.6),NumberSequenceKeypoint.new(1,s.flameWidth*.18)})
            e.Color=ColorSequence.new(s.flameColor:Lerp(Color3.new(1,1,1),.35),s.flameColor)
            e.Enabled=true
        end
        glowActive=s.glow and s.glowBrightness>0 and glowFinish>glowOffset
        flameActive=s.flame and s.flameBrightness>0 and finish>offset and (baseFireEnabled or (particle and s.particleRate>0) or showFlicker)
        if glowActive then
            glowEnd=prepareEnd(glowEnd,"Game1FxGlowAxial",glowOffset,glowFinish,
                math.max(.01,glow.Width0),s.glowColor,glow.Brightness+core.Brightness*.25)
        else removeEnd(glowEnd);glowEnd=nil end
        if flameActive then
            local size=s.flameWidth*(if particle then s.particleSize/100*.65 else .85)
            local brightness=s.flameBrightness*(if particle then .22 elseif ribbon then .22 else .55)
            flameEnd=prepareEnd(flameEnd,"Game1FxFlameAxial",offset,finish,
                math.max(.01,size),s.flameColor,brightness)
        else removeEnd(flameEnd);flameEnd=nil end
        fire.Enabled=baseFireEnabled
        updateEffects(now,true,step)
        return glowActive or flameActive,spiralActive==true
    end
    local function destroy()
        if closed then return end;closed=true
        if spiral then spiral.Destroy();spiral=nil;spiralActive=false end
        clearTrail();removeEnd(flameEnd);removeEnd(glowEnd)
        a:Destroy();b:Destroy();ga:Destroy();gb:Destroy()
        clearFlicker()
    end
    return {Apply=apply,Destroy=destroy,Update=updateEffects,SetColor=updateFlameColor,Emit=emitColor,Rate=function()return trailRate end}
end

function Preview.Create(weapon,fireTexture)
    local geometry=Preview.Geometry(weapon)
    if not geometry then return nil end
    local bidirectional=geometry.reverseLength>=.1
    local branches={createBranch(geometry,fireTexture,if bidirectional then .5 else 1,if bidirectional then 2 else 3,if bidirectional then 2 else 3,"")}
    if bidirectional then
        local reverse=table.clone(geometry)
        reverse.direction=-geometry.direction;reverse.mirrorAxis=geometry.direction;reverse.length=geometry.reverseLength
        table.insert(branches,createBranch(reverse,fireTexture,.5,1,1,"Reverse"))
    end
    local closed=false
    local lightSocket,worldLight
    local function clearLight()
        if lightSocket then lightSocket:Destroy();lightSocket=nil;worldLight=nil end
    end
    local palette=Palette.Create(pulseSteps)
    local currentColor,liveSettings
    local rateTotal,branchRate,branchDebt=0,{},{}
    local function updateEffects(now)
        local step,color,count=palette.Update(now,rateTotal,liveSettings.flameBlinkHz)
        if color~=currentColor then
            currentColor=color
            for _,branch in ipairs(branches)do branch.SetColor(color) end
            if worldLight and liveSettings.lightColorAuto and not (liveSettings.glow and liveSettings.glowBrightness>0) then worldLight.Color=color end
        end
        for _,branch in ipairs(branches)do branch.Update(now,false,step) end
        for _=1,count do
            local chosen,best=1,-math.huge
            for i,rate in ipairs(branchRate)do
                branchDebt[i]=(branchDebt[i] or 0)+rate/rateTotal
                if rate>0 and branchDebt[i]>best then chosen,best=i,branchDebt[i] end
            end
            branchDebt[chosen]-=1
            branches[chosen].Emit(palette.NextRandom())
        end
    end
    local function apply(raw,allowLight,allowSpiral)
        if closed then return end
        local s=Preview.Normalize(raw)
        liveSettings=s
        local now=os.clock()
        local colorMode,colors,color=palette.Configure(s,now)
        local step,shown=palette.Update(now,0,s.flameBlinkHz)
        currentColor=shown or color;s.flameColor=currentColor
        local active,spiralActive=false,false;rateTotal=0
        for i,branch in ipairs(branches)do
            local count=if not s.spiral or allowSpiral==false then 0 elseif not bidirectional then s.spiralCount elseif i==1 then math.ceil(s.spiralCount/2) else math.floor(s.spiralCount/2)
            local base,cubes=branch.Apply(s,colorMode,colors,step,now,count)
            active=active or base;spiralActive=spiralActive or cubes
            local rate=branch.Rate();branchRate[i]=rate;rateTotal+=rate
        end
        if colorMode~="random" then rateTotal=0 end
        setEffectUpdate(updateEffects,active or spiralActive)
        -- One non-shadow-casting point light; production grants permission
        -- only to nearby equipped weapons at or above the authored rank.
        local actor=weapon.Parent
        local lightRoot=SpatialRoot.ForCharacter(actor)
        if allowLight~=false and s.light and s.lightBrightness>0 and active
            and lightRoot and lightRoot:IsA("BasePart") then
            if lightSocket and lightSocket.Parent~=lightRoot then clearLight() end
            if not worldLight then
                -- Root-relative fixed offset toward the right hand. Idle and
                -- attack animations move only the blade FX, not world lighting.
                lightSocket=attach(lightRoot,"Game1FxLight")
                lightSocket.Position=Vector3.new(1,0,0)
                worldLight=Instance.new("PointLight")
                worldLight.Name="UpgradeLight";worldLight.Shadows=false;worldLight.Parent=lightSocket
            end
            worldLight.Color=Preview.LightColor(s)
            worldLight.Brightness=s.lightBrightness
            worldLight.Range=s.lightRange
            worldLight.Enabled=true
        else clearLight() end
    end
    local function destroy()
        if closed then return end;closed=true
        setEffectUpdate(updateEffects,false)
        for _,branch in ipairs(branches)do branch.Destroy() end
        clearLight()
    end
    apply(Preview.Defaults,false)
    return {Apply=apply,Destroy=destroy,Length=geometry.length+geometry.reverseLength,Bidirectional=bidirectional,
        IsValid=function()
            if closed or geometry.grip.Parent~=geometry.part or not geometry.part:IsDescendantOf(weapon) or weapon:GetAttribute("WeaponType")~=geometry.weaponType then return false end
            return not lightSocket or (weapon.Parent~=nil and lightSocket.Parent==SpatialRoot.ForCharacter(weapon.Parent))
        end}
end
return table.freeze(Preview)
