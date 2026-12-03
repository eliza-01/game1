-- Procedural assets, shared by matching profiles and released with the last consumer.
local Profile = require(script.Parent.WaterProfile)
local AssetService = game:GetService("AssetService")
local Textures = {}
local cache = {}
local BASE_KEYS = {"contrast","highlight","deepColor","waterColor","flowColor"}
local PATTERN_KEYS = {"patternStrength","patternCount","arcAngle","circleChance","thickness","rippleColor"}
local RIPPLE_KEYS = {"angle","arcAngle","thickness"}
local function imageFromBuffer(size, pixels)
    local image = assert(AssetService:CreateEditableImage({Size = size}), "EditableImage allocation failed")
    local ok, err = pcall(image.WritePixelsBuffer, image, Vector2.zero, size, pixels)
    if not ok then image:Destroy(); error(err) end
    return image
end
local function base(p)
    local n = 256
    local pixels = buffer.create(n*n*4)
    local rng = Random.new(41027)
    local waves = {}
    local tau = 2*math.pi
    local deep,water,light = Profile.Color(p.deepColor),Profile.Color(p.waterColor),Profile.Color(p.flowColor)
    for i=1,18 do
        local x,y = rng:NextInteger(-3,3),rng:NextInteger(5,18)
        -- Integer wave vectors preserve seamless wrapping at both tile borders.
        waves[i] = {x=x,y=math.clamp(math.round(y*p.tileU/p.tileV),1,64),phase=rng:NextNumber(0,tau),amp=rng:NextNumber(0.35,1)}
    end
    -- Exact Preview 03 broad shading away from the border. Crossfade only
    -- the final eighth of the tile to its periodic copy: the original demo
    -- used fractional frequencies, which would otherwise leave tile seams.
    local function broadAt(u,v)
        return 0.5*math.sin(v*1.3+u*0.7)+0.5*math.cos(v*2.1-u*0.4)
    end
    local function broad(u,v)
        local a,b=Profile.Smooth(0.875,1,u/tau),Profile.Smooth(0.875,1,v/tau)
        return (broadAt(u,v)*(1-a)+broadAt(u-tau,v)*a)*(1-b)
            +(broadAt(u,v-tau)*(1-a)+broadAt(u-tau,v-tau)*a)*b
    end
    for y=0,n-1 do
        local v = y/n*tau
        for x=0,n-1 do
            local u,h,slope = x/n*tau,0,0
            for _,w in ipairs(waves) do
                local phase = u*w.x+v*w.y+w.phase
                h += math.sin(phase)*w.amp
                slope += math.cos(phase)*w.amp
            end
            local broad = broad(u,v)
            local shade = math.clamp(0.48+h*0.06*p.contrast+broad*0.10,0,1)
            local color = deep:Lerp(water,shade):Lerp(light,Profile.Smooth(0.45,0.95,slope*0.12+broad*0.2)*p.highlight)
            local i=(y*n+x)*4
            buffer.writeu8(pixels,i,math.floor(color.R*255))
            buffer.writeu8(pixels,i+1,math.floor(color.G*255))
            buffer.writeu8(pixels,i+2,math.floor(color.B*255))
            buffer.writeu8(pixels,i+3,255)
        end
        if y%32==31 then task.wait() end -- bounded generation slices, never per frame after creation
    end
    return imageFromBuffer(Vector2.new(n,n),pixels)
end
-- Preview 03 second layer: the same seed, radius/width/amplitude ranges,
-- dual Gaussian bands, colour and alpha curve. Updated only to honour the
-- later request: arcs are symmetric downstream, circles fully closed.
local function pattern(p)
    local n=256
    local pixels=buffer.create(n*n*4)
    local rng=Random.new(9193)
    local sources={}
    for i=1,p.patternCount do
        sources[i]={x=rng:NextNumber(),y=rng:NextNumber(),radius=rng:NextNumber(0.06,0.16),
            width=rng:NextNumber(0.010,0.022)*p.thickness/0.018,amp=rng:NextNumber(0.65,1),
            circle=rng:NextNumber()<p.circleChance,stretch=rng:NextNumber(0.65,1.2)}
    end
    local color=Profile.Color(p.rippleColor)
    local half=math.rad(p.arcAngle/2)
    for y=0,n-1 do
        for x=0,n-1 do
            local alpha=0
            for _,r in ipairs(sources) do
                local dx=(x/n-r.x+0.5)%1-0.5
                local dy=((y/n-r.y+0.5)%1-0.5)*(r.circle and 1 or r.stretch)
                local d=math.sqrt(dx*dx+dy*dy)
                local band=math.exp(-((d-r.radius)/r.width)^2)
                    +0.45*math.exp(-((d-r.radius-r.width*2.3)/(r.width*1.35))^2)
                if not r.circle and d>0.00001 then
                    local angle=math.acos(math.clamp(dy/d,-1,1))
                    band = band*(1-Profile.Smooth(half*0.72,half,angle))
                end
                alpha += band*r.amp
            end
            alpha=math.clamp(alpha*p.patternStrength,0,0.72)
            alpha *= Profile.Smooth(0.018,0.72,alpha)
            local i=(y*n+x)*4
            buffer.writeu8(pixels,i,math.floor(color.R*255))
            buffer.writeu8(pixels,i+1,math.floor(color.G*255))
            buffer.writeu8(pixels,i+2,math.floor(color.B*255))
            buffer.writeu8(pixels,i+3,math.floor(alpha*255))
        end
        if y%32==31 then task.wait() end
    end
    return imageFromBuffer(Vector2.new(n,n),pixels)
end
local function ripples(p)
    local n = 128
    local pixels = buffer.create(n*n*2*4)
    for y=0,n-1 do
        for x=0,2*n-1 do
            local alpha = Profile.RippleAlpha(((x%n)+0.5)/n-0.5,(y+0.5)/n-0.5,p,x>=n)
            local i=(y*2*n+x)*4
            buffer.writeu8(pixels,i,255)
            buffer.writeu8(pixels,i+1,255)
            buffer.writeu8(pixels,i+2,255)
            buffer.writeu8(pixels,i+3,math.floor(alpha*255))
        end
    end
    return imageFromBuffer(Vector2.new(n*2,n),pixels)
end
local function acquire(key, factory, p)
    local entry = cache[key]
    if not entry then
        entry = {refs=1, creating=true}
        cache[key] = entry
        local ok, value = pcall(factory,p)
        entry.creating = false
        if ok then entry.image = value else entry.error = value end
    else
        entry.refs += 1
        while entry.creating do task.wait() end
    end
    if not entry.image then
        if cache[key] == entry then cache[key] = nil end
        error(entry.error or "Water texture unavailable")
    end
    return {key=key,entry=entry,image=entry.image}
end
local function release(lease)
    if not lease then return end
    local entry = lease.entry
    entry.refs -= 1
    if entry.refs == 0 then
        if cache[lease.key] == entry then cache[lease.key] = nil end
        entry.image:Destroy()
    end
end
function Textures.Acquire(p)
    local a=acquire("base|"..Profile.Key(p,BASE_KEYS).."|"..tostring(p.tileU/p.tileV),base,p)
    local b,c
    local ok,err=pcall(function()
        if p.patternStrength>0 then b=acquire("pattern|"..Profile.Key(p,PATTERN_KEYS),pattern,p) end
        if p.maxRipples>0 then c=acquire("ripple|"..Profile.Key(p,RIPPLE_KEYS),ripples,p) end
    end)
    if not ok then release(c);release(b);release(a);error(err) end
    return {base=a.image,pattern=b and b.image or nil,ripple=c and c.image or nil,
        release=function() release(c);release(b);release(a) end}
end
return Textures
