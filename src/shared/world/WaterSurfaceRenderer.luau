-- Shared Edit/Play renderer. One pool of ripple states per water group; each
-- surface only projects the states intersecting its rectangular top face.
local Profile = require(script.Parent.WaterProfile)
local Textures = require(script.Parent.WaterTextures)
local Renderer = {}
Renderer.__index = Renderer
local function localObject(class, name, parent)
    local obj = Instance.new(class)
    obj.Name = name
    obj.Archivable = false -- never serialize session-only EditableImage references
    obj.Parent = parent
    return obj
end
local function labelFor(view, index, image, color)
    local label = view.labels[index]
    if label then return label end
    label = localObject("ImageLabel", "Ripple_"..index, view.gui)
    label.BackgroundTransparency = 1
    label.ZIndex = 2
    label.Rotation = view.bounds.rotation
    label.AnchorPoint = Vector2.new(0.5,0.5)
    label.ImageContent = Content.fromObject(image)
    label.ImageColor3 = color
    label.ImageRectSize = Vector2.new(128,128)
    label.Visible = false
    view.labels[index] = label
    return label
end
function Renderer.new(p)
    local self = setmetatable({profile=p,views={},ripples={},rng=Random.new(),nextSpawn=0,nextTick=0,destroyed=false},Renderer)
    self.images = Textures.Acquire(p)
    self.rippleColor = Profile.Color(p.rippleColor)
    self.flowU,self.flowV = Profile.Direction(p)
    return self
end
-- Native repeating Texture never depends on a finite GUI rectangle, a
-- rotated ImageLabel or GUI clipping for full surface coverage.
local function nativeLayer(part,name,image,transform,zindex,transparency)
    local layer=localObject("Texture",name,nil)
    layer.Face=Enum.NormalId.Top
    layer.ColorMapContent=Content.fromObject(image)
    layer.StudsPerTileU=transform.tile
    layer.StudsPerTileV=transform.tile
    layer.Rotation=transform.rotation
    layer.ZIndex=zindex
    layer.Transparency=transparency
    layer.Parent=part
    return layer
end
local function moveLayers(view,p,now)
    local u,v=Profile.NativePhase(view.baseTransform,now,p.speed,p.speed*0.04/1.10)
    view.texture.OffsetStudsU=u
    view.texture.OffsetStudsV=v
    if view.pattern then
        u,v=Profile.NativePhase(view.patternTransform,now,p.patternSpeed,-p.patternSpeed*0.07/0.62)
        view.pattern.OffsetStudsU=u
        view.pattern.OffsetStudsV=v
    end
end
function Renderer:Add(part, now)
    if self.views[part] or self.destroyed then return end
    local p=self.profile
    local view={bounds=Profile.Bounds(part),labels={},extraFull=Profile.ExtraAnimationDistance(part,p)}
    self.views[part]=view
    self.nextVisibility=nil
    local b=view.bounds
    view.baseTransform=Profile.NativeTransform(b,p,p.tileU)
    view.texture=nativeLayer(part,"Game1WaterLiveBase",self.images.base,view.baseTransform,0,0)
    if self.images.pattern then
        view.patternTransform=Profile.NativeTransform(b,p,p.patternTile)
        view.pattern=nativeLayer(part,"Game1WaterLivePattern",self.images.pattern,view.patternTransform,1,0.18)
    end
    moveLayers(view,p,self.lastPhase or now or os.clock())
    if view.extraFull then
        view.texture.LocalTransparencyModifier=1
        if view.pattern then view.pattern.LocalTransparencyModifier=1 end
    end
    if not self.images.ripple then return end
    -- Only sparse transient rings use UI; the two water layers never do.
    local scale=math.min(16,1024/math.max(b.width,b.length))
    local gui=localObject("SurfaceGui","Game1WaterLiveRipples",nil)
    view.gui=gui
    gui.Face=Enum.NormalId.Top
    gui.Enabled=not view.extraFull
    gui.AlwaysOnTop=false
    gui.LightInfluence=1
    gui.ClipsDescendants = true
    gui.SizingMode=Enum.SurfaceGuiSizingMode.PixelsPerStud
    gui.PixelsPerStud=scale
    gui.MaxDistance=0
    gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
    gui.Parent=part
end
function Renderer:Remove(part)
    local view = self.views[part]
    if not view then return end
    self.views[part] = nil
    self.nextVisibility=nil
    if view.texture then view.texture:Destroy() end
    if view.pattern then view.pattern:Destroy() end
    if view.gui then view.gui:Destroy() end
end
function Renderer:Destroy()
    if self.destroyed then return end
    self.destroyed = true
    for part in pairs(self.views) do self:Remove(part) end
    table.clear(self.ripples)
    self.images.release()
end
function Renderer:Spawn(now, candidates, point)
    local p = self.profile
    local slot
    for i=1,p.maxRipples do
        if not self.ripples[i] then slot=i; break end
    end
    if not slot or #candidates==0 then return end
    local rng = self.rng
    local chosen = candidates[rng:NextInteger(1,#candidates)]
    local b = chosen.view.bounds
    local x,z=rng:NextNumber(-b.width/2,b.width/2),rng:NextNumber(-b.length/2,b.length/2)
    if point then
        local cx,cz=Profile.ToLocal(b,Profile.Project(b,point))
        local reach=math.min(p.distance*0.55,70)
        x=math.clamp(cx+rng:NextNumber(-reach,reach),-b.width/2,b.width/2)
        z=math.clamp(cz+rng:NextNumber(-reach,reach),-b.length/2,b.length/2)
    end
    local u,v=Profile.ToWorld(b,x,z)
    self.ripples[slot] = {u=u,v=v,plane=b,start=now,life=p.life*rng:NextNumber(0.75,1.25),
        diameter=p.diameter*rng:NextNumber(0.65,1.35),circle=rng:NextNumber()<p.circleChance,
        opacity=p.opacity*rng:NextNumber(0.7,1)}
end
function Renderer:Step(now, point)
    if self.destroyed or now<self.nextTick then return end
    local p = self.profile
    self.nextTick = now+1/p.frequency
    -- Refresh activation at 4 Hz. Keep native texture phases coherent for
    -- the whole active group; only the sparse ripple GUIs are updated per
    -- nearby face. Otherwise a near/far boundary can itself create a seam.
    if not self.nextVisibility or now>=self.nextVisibility then
        self.nextVisibility=now+0.25
        local candidates={}
        for part,view in pairs(self.views) do
            if part.Parent then
                local hadExtra=view.extraFull~=nil
                view.extraFull=Profile.ExtraAnimationDistance(part,p)
                view.near=Profile.Near(part,point,(view.extraFull or p.distance)+(view.near and 12 or 0))
                if view.extraFull then
                    -- Hide generated layers (not the native authored base Part)
                    -- beyond FULL. Explicit layer visibility also covers the
                    -- client's part distance gate, without changing its state.
                    local visible=view.near and part.LocalTransparencyModifier~=1
                    local mask=visible and 0 or 1
                    if view.texture.LocalTransparencyModifier~=mask then view.texture.LocalTransparencyModifier=mask end
                    if view.pattern and view.pattern.LocalTransparencyModifier~=mask then view.pattern.LocalTransparencyModifier=mask end
                    if view.gui and view.gui.Enabled~=visible then view.gui.Enabled=visible end
                    view.near=visible
                elseif hadExtra then
                    view.texture.LocalTransparencyModifier=0
                    if view.pattern then view.pattern.LocalTransparencyModifier=0 end
                    if view.gui then view.gui.Enabled=true end
                end
                if view.near then candidates[#candidates+1]={part=part,view=view}
                else for _,label in pairs(view.labels) do if label.Visible then label.Visible=false end end end
            else
                self:Remove(part)
            end
        end
        self.candidates=candidates
    end
    local candidates=self.candidates or {}
    if #candidates==0 then
        if not self.sleeping then
            self.sleeping=true
            table.clear(self.ripples)
            for _,view in pairs(self.views) do
                for _,label in pairs(view.labels) do label.Visible=false end
            end
        end
        return
    end
    self.sleeping=false
    self.lastPhase=now
    for _,view in pairs(self.views) do
        if not view.extraFull or view.near then moveLayers(view,p,now) end
    end
    for i,r in pairs(self.ripples) do if now-r.start>=r.life then self.ripples[i]=nil end end
    if now>=self.nextSpawn and p.maxRipples>0 then
        self:Spawn(now,candidates,point)
        self.nextSpawn=now+p.spawnInterval*self.rng:NextNumber(0.65,1.35)
    end
    local rendered={}
    for i,r in pairs(self.ripples) do
        local age=now-r.start
        local t=math.clamp(age/r.life,0,1)
        local diameter=r.diameter*(0.2+0.8*(1-(1-t)^2))
        local opacity=r.opacity*Profile.Smooth(0,0.15,t)*(1-Profile.Smooth(0.35,1,t))
        local drift=age*p.speed*p.drift
        rendered[i]={u=r.u+self.flowU*drift,v=r.v+self.flowV*drift,plane=r.plane,diameter=diameter,opacity=opacity,circle=r.circle}
    end
    for _,candidate in ipairs(candidates) do
        local view=candidate.view
        local b=view.bounds
        if view.gui then
            -- Project one shared ripple state into each intersected Part. The
            -- GUI clips at the edge; no random restart or duplicated wave.
            for i=1,p.maxRipples do
                local r=rendered[i]
                local label=view.labels[i]
                if r and Profile.SamePlane(b,r.plane) and Profile.Intersects(b,r.u,r.v,r.diameter/2) then
                    label=labelFor(view,i,self.images.ripple,self.rippleColor)
                    if label.ImageRectOffset.X~=(r.circle and 128 or 0) then
                        label.ImageRectOffset=Vector2.new(r.circle and 128 or 0,0)
                    end
                    local lx,lz=Profile.ToLocal(b,r.u,r.v)
                    label.Position=UDim2.fromScale(0.5+lx/b.width,0.5+lz/b.length)
                    label.Size=UDim2.fromScale(r.diameter/b.width,r.diameter/b.length)
                    label.ImageTransparency=1-r.opacity
                    label.Visible=true
                elseif label and label.Visible then label.Visible=false end
            end
        end
    end
end
return Renderer
