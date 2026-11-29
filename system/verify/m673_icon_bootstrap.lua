local source = assert(arg[1])
table.freeze = function(t) return t end
local function vec(x,y) return {x,y} end
Vector2 = {new=vec}; UDim2 = {fromScale=vec}; Color3 = {fromRGB=function(...) return {...} end}
Enum = {AspectType={FitWithinMaxSize=1}, ScaleType={Fit=1}, Font={GothamBold=1}}
local objects = {}
local methods = {}
function methods:FindFirstChild(name)
    for _, child in ipairs(objects) do if child.Parent == self and child.Name == name then return child end end
end
function methods:WaitForChild(name) error('Unexpected yield: '..name) end
function methods:Destroy()
    for _, child in ipairs(objects) do if child.Parent == self then child:Destroy() end end
    self.Parent = nil; self.destroyed = true
end
local function make(name,parent)
    local obj = setmetatable({Name=name, Parent=parent, ZIndex=1}, {__index=methods})
    table.insert(objects,obj); return obj
end
Instance = {new=function(name) return make(name) end}
local function scenario(mode)
    objects = {}
    local queued, delayed, warnings, listeners, requireCount = {}, {}, {}, {}, 0
    task = {defer=function(fn) table.insert(queued,fn) end, delay=function(_,fn) table.insert(delayed,fn) end}
    warn = function(msg) table.insert(warnings,msg) end
    local function flush() while #queued > 0 do table.remove(queued,1)() end end
    local rs = make('ReplicatedStorage')
    rs.DescendantAdded = {Connect=function(_,fn)
        local entry={fn=fn,active=true}; table.insert(listeners,entry)
        return {Disconnect=function() entry.active=false end}
    end}
    game={GetService=function(_,name) assert(name=='ReplicatedStorage'); return rs end}
    local shared=make('Game1Shared',rs); local folder=make('interface',shared)
    local art={Aim={{1,1,2,2}}}; local artToken={}
    script={Parent={WaitForChild=function(_,name) assert(name=='HudIconArt'); return artToken end}}
    local registry={Image='rbxassetid://123',Sprites={['badge.sword']={256,0,128,128},['badge.run']={0,0,128,128}}}
    require=function(module)
        if module==artToken then return art end
        requireCount=requireCount+1
        if module.bad then error('broken module') end
        return module.data
    end
    local function add(data,bad)
        local m=make('GameplayIconRegistry',folder); m.data=data; m.bad=bad
        for _,entry in ipairs(listeners) do if entry.active then entry.fn(m) end end
        return m
    end
    local bad
    if mode=='ready' then add(registry) end
    if mode=='invalid' then bad=add({Image='',Sprites={}}) end
    if mode=='error' then bad=add(nil,true) end
    local Icons=assert(loadfile(source))()
    assert(requireCount==0 and #listeners==0, 'module import must not fetch atlas')
    local plain=make('TextButton'); Icons.Apply(plain,'Aim')
    assert(#listeners==0, 'independent icons must not need atlas')
    local button=make('TextButton'); local _,canvas=Icons.Apply(button,'Attack')
    local image=canvas:FindFirstChild('AtlasSprite')
    assert(image:FindFirstChild('AtlasUnavailable') and requireCount==0, 'mount must not yield')
    local second=make('TextButton'); local _,old=Icons.Apply(second,'Jump')
    local dead=old:FindFirstChild('AtlasSprite'); old:Destroy()
    flush()
    if mode~='ready' then
        for _,fn in ipairs(delayed) do fn() end
        assert(#warnings==1 and image:FindFirstChild('AtlasUnavailable'))
        if bad then bad:Destroy() end
        add(registry); flush()
    end
    assert(image.Image==registry.Image and image.ImageRectOffset[1]==256 and image.ImageRectSize[1]==128)
    assert(not image:FindFirstChild('AtlasUnavailable') and dead.Image=='')
    assert(#listeners==1 and not listeners[1].active)
    local count=requireCount; local _,new=Icons.Apply(second,'Jump')
    local newImage=new:FindFirstChild('AtlasSprite')
    assert(newImage.Image==registry.Image and not newImage:FindFirstChild('AtlasUnavailable'))
    assert(requireCount==count and #queued==0)
end
for _,mode in ipairs({'ready','missing','invalid','error'}) do scenario(mode) end
print('M673: 4 bootstrap and late-registry scenarios passed')
