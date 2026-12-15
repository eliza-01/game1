-- Execute the actual shared profile module with small Roblox datatype doubles.
math.clamp=function(x,a,b) return math.max(a,math.min(b,x)) end
math.round=function(x) return math.floor(x+0.5) end
table.freeze=function(t) return t end
typeof=function(v) return type(v)=='table' and v.kind or type(v) end
Color3={fromRGB=function(r,g,b) return {kind='Color3',R=r/255,G=g/255,B=b/255} end}
NumberRange={new=function(a,b) return {Min=a,Max=b or a} end}
Vector3={new=function(x,y,z) return {X=x,Y=y,Z=z} end}
Vector2={new=function(x,y) return {X=x,Y=y} end}
NumberSequenceKeypoint={new=function(t,v,e) return {Time=t,Value=v,Envelope=e or 0} end}
ColorSequenceKeypoint={new=function(t,v) return {Time=t,Value=v} end}
NumberSequence={new=function(v) return v end}
ColorSequence={new=function(v) return v end}
Enum={ParticleFlipbookLayout={None='None'},NormalId={Top='Top'},ParticleOrientation={FacingCamera='FacingCamera'}}
warn=function() end
local P=dofile('src/shared/world/BlockFireProfile.luau')
local workspace={attributes={}}
function workspace:GetAttribute(k) return self.attributes[k] end
local http={}
function http:JSONDecode(raw) if raw=='invalid' then error('bad JSON') end; return self.saved end
local camp=P.load(workspace,http,'campfire')
local house=P.load(workspace,http,'fireplace')
assert(camp.Width>house.Width and camp.Height>house.Height and camp.Rate>house.Rate)
local e={attrs={}}
function e:SetAttribute(k,v) self.attrs[k]=v end
P.configure(e,P.defaultTexture)
local offset=P.apply(e,camp,false)
assert(e.Rate==20 and e.Texture==P.defaultTexture and e.Orientation=='FacingCamera')
assert(#e.Size==5 and #e.Color==5 and #e.Transparency==5)
assert(e.attrs.BlockFire_Width==nil and e.attrs.Game1BlockFire==true)
assert(offset.Y==camp.OffsetY)
P.apply(e,house,false)
assert(e.Rate==12 and e.TimeScale==0.7 and e.Speed.Max==house.SpeedMax*house.Height)
P.apply(e,camp,false); assert(e.Rate==20)
local changed=P.normalize({Width=1.6,Height=1.9,ColorCore={2,25,200},LifetimeMin=2,LifetimeMax=0.1,Rate=999,SpeedMin=0,SpeedMax=0})
assert(changed.Rate==100 and changed.LifetimeMax==2 and changed.SpeedMin==0 and changed.SpeedMax==0)
local values=P.serialize(changed)
assert(values.ColorCore[1]==2 and values.ColorCore[2]==25 and values.ColorCore[3]==200)
http.saved=values;workspace.attributes[P.key('campfire')]='saved'
local loaded=P.load(workspace,http,'campfire')
P.apply(e,loaded,true)
assert(e.Rate==100 and e.attrs.BlockFire_Width==1.6 and e.Color[1].Value.B==200/255)
assert(P.load(workspace,http,'fireplace').Rate==12)
workspace.attributes[P.key('campfire')]='invalid'
assert(P.load(workspace,http,'campfire').Rate==20)
assert(P.texture('79775950728556')==P.defaultTexture and not P.texture('rbxtemp://test'))
print('M716 actual shared profile: defaults, switching, normalized roundtrip, independent presets, native property mapping PASS')

-- M817q: runtime scale is independent of saved profile, including minimum width/height.
for _, settings in ipairs({house, changed, P.normalize({Width=0.05,Height=0.05,Acceleration=-0.5,OffsetY=-0.4})}) do
    local normal = {attrs={}}
    function normal:SetAttribute(k,v) self.attrs[k]=v end
    local baseOffset = P.apply(normal,settings,false)
    local oldSize = normal.Size
    local oldSpeed, oldAcceleration = normal.Speed, normal.Acceleration
    local oldRate, oldLifetime, oldTimeScale = normal.Rate,normal.Lifetime,normal.TimeScale
    local smallOffset = P.apply(normal,settings,false,0.5)
    assert(smallOffset.X==baseOffset.X and smallOffset.Y==baseOffset.Y and smallOffset.Z==baseOffset.Z)
    assert(normal.Speed.Min==oldSpeed.Min*0.5 and normal.Speed.Max==oldSpeed.Max*0.5)
    assert(normal.Acceleration.Y==oldAcceleration.Y*0.5)
    for i,k in ipairs(oldSize) do
        assert(normal.Size[i].Value==k.Value*0.5 and normal.Size[i].Envelope==k.Envelope*0.5)
    end
    assert(normal.Rate==oldRate and normal.Lifetime.Min==oldLifetime.Min and normal.Lifetime.Max==oldLifetime.Max and normal.TimeScale==oldTimeScale)
    assert(normal.attrs.BlockFire_Width==nil)
    -- Restore from original profile repeatedly (not cumulatively scaling).
    P.apply(normal,settings,false,0.5)
    assert(normal.Speed.Max==oldSpeed.Max*0.5)
    P.apply(normal,settings,false,1)
    assert(normal.Speed.Max==oldSpeed.Max and normal.Acceleration.Y==oldAcceleration.Y)
    for i,k in ipairs(oldSize) do assert(normal.Size[i].Value==k.Value and normal.Size[i].Envelope==k.Envelope) end
end
print('M817q exact half-scale, no offset/timing changes, repeat and restore PASS')
