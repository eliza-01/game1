local source, artSource = assert(arg[1]), assert(arg[2])
table.freeze = function(t) return t end
local function vec(x,y) return {x,y} end
Vector2 = {new=vec}; UDim2 = {fromScale=vec}; Color3 = {fromRGB=function(...) return {...} end}
Enum = {AspectType={FitWithinMaxSize=1}, ScaleType={Fit=1}, Font={GothamBold=1}}
local objects = {}
local methods = {}
function methods:FindFirstChild(name)
    for _, child in ipairs(objects) do if child.Parent == self and child.Name == name then return child end end
end
function methods:GetPropertyChangedSignal(name)
    assert(name=='IsLoaded')
    return {Connect=function(_,fn)
        self.listener=fn
        return {Disconnect=function() self.listener=nil end}
    end}
end
function methods:Destroy()
    for _, child in ipairs(objects) do if child.Parent == self then child:Destroy() end end
    self.Parent = nil; self.destroyed = true; self.listener=nil
end
local initialLoaded = false
local function make(name,parent)
    local obj = setmetatable({Name=name, Parent=parent, ZIndex=1, IsLoaded=initialLoaded}, {__index=methods})
    table.insert(objects,obj); return obj
end
Instance = {new=function(name) return make(name) end}
local function scenario(mode)
    objects = {}
    initialLoaded = mode=='ready'
    local delayed, warnings = {}, {}
    task = {delay=function(_,fn) table.insert(delayed,fn) end}
    warn = function(msg) table.insert(warnings,msg) end
    local statusCalls=0
    local provider = {GetAssetFetchStatus=function(_,id) statusCalls=statusCalls+1; assert(id:match('^rbxassetid://')); return 'Failure' end}
    game={GetService=function(_,name) assert(name=='ContentProvider'); return provider end}
    local art=assert(loadfile(artSource))()
    if mode=='missing' then art.Atlas=nil end
    if mode=='invalid' then art.Atlas={Image='',Sprites={}} end
    local artToken={}
    script={Parent={WaitForChild=function(_,name) assert(name=='HudIconArt'); return artToken end}}
    require=function(module) assert(module==artToken, 'unexpected extra module'); return art end
    local Icons=assert(loadfile(source))()
    assert(#delayed==0 and #warnings==0, 'module import must not fetch atlas')
    local plain=make('TextButton'); Icons.Apply(plain,'Aim')
    assert(#delayed==0, 'independent icons must not need atlas')
    local button=make('TextButton'); local _,canvas=Icons.Apply(button,'Attack')
    local image=canvas:FindFirstChild('AtlasSprite')
    local second=make('TextButton'); local _,old=Icons.Apply(second,'Jump')
    local dead=old:FindFirstChild('AtlasSprite'); old:Destroy()
    assert(dead.listener==nil)
    if mode=='missing' or mode=='invalid' then
        assert(image.Image=='' and image:FindFirstChild('AtlasUnavailable') and #warnings==1 and #delayed==0)
        return
    end
    assert(image.Image==art.Atlas.Image and image.ImageRectOffset[1]==256 and image.ImageRectSize[1]==128)
    if mode=='ready' then
        assert(not image:FindFirstChild('AtlasUnavailable') and not image.listener and #delayed==0)
    else
        assert(image:FindFirstChild('AtlasUnavailable') and image.listener and #delayed==1)
        if mode=='failure' then
            for _,fn in ipairs(delayed) do fn() end
            assert(#warnings==1 and statusCalls==1 and image:FindFirstChild('AtlasUnavailable'))
        end
        -- A native image load may complete after the warning.
        image.IsLoaded=true; image.listener()
        assert(not image:FindFirstChild('AtlasUnavailable') and not image.listener)
        if mode=='late' then
            for _,fn in ipairs(delayed) do fn() end
            assert(#warnings==0 and statusCalls==0)
        end
    end
    initialLoaded=true
    local _,new=Icons.Apply(second,'Jump')
    local newImage=new:FindFirstChild('AtlasSprite')
    assert(newImage.Image==art.Atlas.Image and not newImage:FindFirstChild('AtlasUnavailable'))
end
for _,mode in ipairs({'ready','late','failure','missing','invalid'}) do scenario(mode) end
print('M679: 5 actual renderer scenarios passed')
