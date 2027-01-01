-- Shared Edit/Play renderer. One repeating base texture per water surface.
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
function Renderer.new(p)
    local self = setmetatable({profile=p,views={},nextTick=0,destroyed=false},Renderer)
    self.images = Textures.Acquire(p)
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
end
function Renderer:Add(part, now)
    if self.views[part] or self.destroyed then return end
    local p=self.profile
    local view={bounds=Profile.Bounds(part),extraFull=Profile.ExtraAnimationDistance(part,p)}
    self.views[part]=view
    self.nextVisibility=nil
    local b=view.bounds
    view.baseTransform=Profile.NativeTransform(b,p,p.tileU)
    view.texture=nativeLayer(part,"Game1WaterLiveBase",self.images.base,view.baseTransform,0,0)
    moveLayers(view,p,self.lastPhase or now or os.clock())
    if view.extraFull then
        view.texture.LocalTransparencyModifier=1
    end
end
function Renderer:Remove(part)
    local view = self.views[part]
    if not view then return end
    self.views[part] = nil
    self.nextVisibility=nil
    if view.texture then view.texture:Destroy() end
end
function Renderer:Destroy()
    if self.destroyed then return end
    self.destroyed = true
    for part in pairs(self.views) do self:Remove(part) end
    self.images.release()
end
function Renderer:Step(now, point)
    if self.destroyed or now<self.nextTick then return end
    local p = self.profile
    self.nextTick = now+1/p.frequency
    -- Refresh activation at 4 Hz. Keep native texture phases coherent for
    -- the whole active group. A near/far boundary must not create a seam.
    if not self.nextVisibility or now>=self.nextVisibility then
        self.nextVisibility=now+0.25
        local active=false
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
                    view.near=visible
                elseif hadExtra then
                    view.texture.LocalTransparencyModifier=0
                end
                if view.near then active=true end
            else
                self:Remove(part)
            end
        end
        self.active=active
    end
    if not self.active then self.sleeping=true;return end
    self.sleeping=false
    self.lastPhase=now
    for _,view in pairs(self.views) do
        if not view.extraFull or view.near then moveLayers(view,p,now) end
    end
end
return Renderer
