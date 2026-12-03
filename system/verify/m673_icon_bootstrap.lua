local source, artSource, pressSource = assert(arg[1]), assert(arg[2]), assert(arg[3])
table.freeze = function(t) return t end
local function vec(x,y) return {x,y} end
Vector2 = {new=vec}; UDim2 = {fromScale=vec}; Color3 = {fromRGB=function(...) return {...} end}
TweenInfo = {new=function(...) return {...} end}
Enum = {AspectType={FitWithinMaxSize=1}, ScaleType={Fit=1}, Font={GothamBold=1},
    EasingStyle={Quad=1}, EasingDirection={Out=1}, UserInputType={Touch=1,MouseButton1=2,MouseButton2=3},
    UserInputState={Begin=1,End=2,Cancel=3}}
local function signal()
    local listeners = {}
    local result = {}
    function result:Connect(fn)
        local token = {}; listeners[token]=fn
        return {Disconnect=function() listeners[token]=nil end}
    end
    function result:Once(fn)
        local conn; conn=self:Connect(function(...) conn:Disconnect(); fn(...) end); return conn
    end
    function result:Fire(...)
        local copy={}; for k,v in pairs(listeners) do copy[k]=v end
        for k,v in pairs(copy) do if listeners[k] then v(...) end end
    end
    function result:Count() local n=0; for _ in pairs(listeners) do n=n+1 end; return n end
    return result
end
local objects = {}
local methods = {}
function methods:FindFirstChild(name)
    for _, child in ipairs(objects) do if child.Parent == self and child.Name == name then return child end end
end
function methods:GetPropertyChangedSignal(name)
    self.signals[name]=self.signals[name] or signal(); return self.signals[name]
end
function methods:Destroy()
    if self.destroyed then return end
    self.destroyed=true; self.Destroying:Fire()
    for _, child in ipairs(objects) do if child.Parent == self then child:Destroy() end end
    self.Parent = nil
end
local initialLoaded = false
local function make(name,parent)
    local obj = setmetatable({Name=name, Parent=parent, ZIndex=1, IsLoaded=initialLoaded,
        ImageTransparency=0, Active=true, InputBegan=signal(), Destroying=signal(), signals={}}, {__index=methods})
    table.insert(objects,obj); return obj
end
Instance = {new=function(name) return make(name) end}
local now=0
os.clock=function() return now end
local function scenario(mode)
    objects = {}; now=0
    initialLoaded = mode=='ready'
    local delayed, warnings = {}, {}
    task = {delay=function(t,fn) table.insert(delayed,{at=now+t,fn=fn}) end,
        spawn=function(fn) table.insert(delayed,{at=now,fn=fn}) end}
    local function advance(t)
        while true do
            local i,best=nil,nil
            for n,item in ipairs(delayed) do if item.at<=t and (not best or item.at<best.at) then i,best=n,item end end
            if not best then break end
            table.remove(delayed,i); now=best.at; best.fn()
        end
        now=t
    end
    warn = function(msg) table.insert(warnings,msg) end
    local statusCalls, preloadCalls = 0, 0
    local probe
    local provider = {
        GetAssetFetchStatus=function(_,id) statusCalls=statusCalls+1; assert(id:match('^rbxassetid://')); return 'Failure' end,
        PreloadAsync=function(_,items)
            preloadCalls=preloadCalls+1
            assert(#items==1 and items[1].Name=='ImageLabel' and items[1].Image:match('^rbxassetid://'))
            probe=items[1]
            if mode=='preload_error' then error('mock preload failure') end
        end,
    }
    local inputService = {WindowFocusReleased=signal()}
    local tweenService = {Create=function(_,scale,info,goal)
        return {Play=function() scale.Scale=goal.Scale end,Cancel=function() end}
    end}
    game={GetService=function(_,name) return assert(({ContentProvider=provider,UserInputService=inputService,TweenService=tweenService})[name]) end}
    local art=assert(loadfile(artSource))()
    if mode=='multi_atlas' then art.Bindings={Attack={Image='rbxassetid://987654321',Rect={64,128,64,64}},Skill1={Image='rbxassetid://987654321',Rect={0,0,64,64}}} end
    if mode=='missing' then art.Atlas=nil end
    if mode=='invalid' then art.Atlas={Image='',Sprites={}} end
    local tokens={HudIconArt={},HudPressFeedback={}}
    script={Parent={WaitForChild=function(_,name) return assert(tokens[name]) end}}
    local feedback=assert(loadfile(pressSource))()
    require=function(module) if module==tokens.HudIconArt then return art elseif module==tokens.HudPressFeedback then return feedback end; error('unexpected module') end
    local Icons=assert(loadfile(source))()
    assert(#delayed==0 and #warnings==0, 'module import must not fetch atlas')
    if mode=='multi_atlas' then
        local _,attack=Icons.Apply(make('TextButton'),'Attack')
        local _,jump=Icons.Apply(make('TextButton'),'Jump')
        local _,skill=Icons.Apply(make('TextButton'),'Skill1')
        local first=attack:FindFirstChild('AtlasSprite')
        local second=jump:FindFirstChild('AtlasSprite')
        local third=skill:FindFirstChild('AtlasSprite')
        assert(first.Image=='rbxassetid://987654321' and first.ImageRectOffset[1]==64 and first.ImageRectOffset[2]==128)
        assert(second.Image==art.Atlas.Image and third.Image==first.Image and third.ImageRectOffset[1]==0)
        assert(Icons.Has('Skill1') and not Icons.Has('Skill2'))
        advance(0); assert(preloadCalls==2 and #delayed==1)
        second.IsLoaded=true; second:GetPropertyChangedSignal('IsLoaded'):Fire()
        advance(8.5); assert(attack:FindFirstChild('AtlasUnavailable').Visible and skill:FindFirstChild('AtlasUnavailable').Visible)
        assert(not jump:FindFirstChild('AtlasUnavailable') and statusCalls==1)
        first.IsLoaded=true; third.IsLoaded=true
        advance(21); assert(not attack:FindFirstChild('AtlasUnavailable') and not skill:FindFirstChild('AtlasUnavailable'))
        assert(#delayed==0 and preloadCalls==2)
        return
    end
    local plain=make('TextButton'); local _,plainCanvas=Icons.Apply(plain,'Aim')
    assert(#delayed==0, 'independent icons must not need atlas')
    local function gesture(kind, state)
        local input=make('InputObject'); input.UserInputType=kind; input.UserInputState=state
        return input
    end
    -- Actual press module: mouse/touch, release/cancel outside the button,
    -- ignored second finger, focus loss, no duplicate hooks after remount.
    local scale=plainCanvas:FindFirstChild('PressScale')
    local touch=gesture(Enum.UserInputType.Touch,Enum.UserInputState.Begin)
    plain.InputBegan:Fire(touch); assert(scale.Scale==.90)
    local other=gesture(Enum.UserInputType.Touch,Enum.UserInputState.Begin)
    plain.InputBegan:Fire(other); assert(other:GetPropertyChangedSignal('UserInputState'):Count()==0)
    touch.UserInputState=Enum.UserInputState.Cancel; touch:GetPropertyChangedSignal('UserInputState'):Fire(); assert(scale.Scale==1)
    local mouse=gesture(Enum.UserInputType.MouseButton1,Enum.UserInputState.Begin)
    plain.InputBegan:Fire(mouse); assert(scale.Scale==.90)
    mouse.UserInputState=Enum.UserInputState.End; mouse:GetPropertyChangedSignal('UserInputState'):Fire(); assert(scale.Scale==1)
    mouse.UserInputState=Enum.UserInputState.Begin; plain.InputBegan:Fire(mouse)
    inputService.WindowFocusReleased:Fire(); assert(scale.Scale==1 and inputService.WindowFocusReleased:Count()==0)
    plain.InputBegan:Fire(mouse); Icons.Apply(plain,'Aim')
    assert(plain.InputBegan:Count()==1 and mouse:GetPropertyChangedSignal('UserInputState'):Count()==0 and inputService.WindowFocusReleased:Count()==0)
    local button=make('TextButton'); local _,canvas=Icons.Apply(button,'Attack')
    local image=canvas:FindFirstChild('AtlasSprite')
    local function label() return canvas:FindFirstChild('AtlasUnavailable') end
    assert(button.Text=='' and button.TextTransparency==1 and button.BackgroundTransparency==1 and button.AutoButtonColor==false)
    local second=make('TextButton'); local _,old=Icons.Apply(second,'Jump')
    local dead=old:FindFirstChild('AtlasSprite'); old:Destroy()
    assert(dead:GetPropertyChangedSignal('IsLoaded'):Count()==0 and second.InputBegan:Count()==0)
    if mode=='missing' or mode=='invalid' then
        assert(image.Image=='' and label().Visible and image.ImageTransparency==1 and #warnings==1 and #delayed==0)
        return
    end
    assert(image.Image==art.Atlas.Image and image.ImageRectOffset[1]==256 and image.ImageRectSize[1]==128)
    if mode=='ready' then
        assert(not label() and image:GetPropertyChangedSignal('IsLoaded'):Count()==0 and #delayed==0)
    else
        assert(label() and not label().Visible and image:GetPropertyChangedSignal('IsLoaded'):Count()==1 and #delayed==2)
        advance(0)
        assert(preloadCalls==1 and probe.destroyed, 'one independent shared preload, cleaned up')
        if mode=='failure' or mode=='silent_after_timeout' or mode=='permanent_failure' or mode=='mixed' then
            if mode=='mixed' then
                local third=make('TextButton'); local _,thirdCanvas=Icons.Apply(third,'Jump')
                local thirdImage=thirdCanvas:FindFirstChild('AtlasSprite')
                thirdImage.IsLoaded=true; thirdImage:GetPropertyChangedSignal('IsLoaded'):Fire()
                assert(not thirdCanvas:FindFirstChild('AtlasUnavailable'))
            end
            advance(8.2)
            assert(#warnings==1 and statusCalls==1 and label().Visible and image.ImageTransparency==1)
            assert(#delayed==1, 'fallback must retain one shared slow check')
            advance(20)
            assert(#delayed==1 and preloadCalls==1 and statusCalls==1, 'no repeated fetch or warnings')
            if mode=='permanent_failure' then
                canvas:Destroy(); advance(22)
                assert(#delayed==0 and image:GetPropertyChangedSignal('IsLoaded'):Count()==0, 'destroy drains queue')
                return
            end
        end
        image.IsLoaded=true
        if mode=='silent' then advance(.2)
        elseif mode=='silent_after_timeout' or mode=='mixed' then advance(21.1)
        else image:GetPropertyChangedSignal('IsLoaded'):Fire() end
        assert(not label() and image.ImageTransparency==0 and image:GetPropertyChangedSignal('IsLoaded'):Count()==0)
        advance(math.max(now+2,9))
        assert(#delayed==0 and preloadCalls==1, 'ready queue must stop')
        if mode=='late' or mode=='silent' then assert(#warnings==0 and statusCalls==0) end
        if mode=='preload_error' then assert(#warnings==1 and statusCalls==0) end
    end
    initialLoaded=true
    local _,new=Icons.Apply(second,'Jump')
    local newImage=new:FindFirstChild('AtlasSprite')
    assert(newImage.Image==art.Atlas.Image and not new:FindFirstChild('AtlasUnavailable'))
    -- M682: real renderer selects badge rectangles, not square slot art.
    for _,kind in ipairs({'dagger','sword','bigsword','bow'}) do
        local weapon=make('TextButton'); local _,weaponCanvas=Icons.Apply(weapon,kind)
        local sprite=weaponCanvas:FindFirstChild('AtlasSprite')
        local rect=art.Atlas.Sprites['badge.'..kind]
        assert(sprite.Image==art.Atlas.Image and sprite.ImageRectOffset[1]==rect[1] and sprite.ImageRectOffset[2]==rect[2])
        assert(sprite.ImageRectSize[1]==rect[3] and sprite.ImageRectSize[2]==rect[4])
        assert(weapon.BackgroundTransparency==1 and weapon.TextTransparency==1)
        local press=weaponCanvas:FindFirstChild('PressScale')
        local finger=gesture(Enum.UserInputType.Touch,Enum.UserInputState.Begin)
        weapon.InputBegan:Fire(finger); assert(press.Scale==.90)
        finger.UserInputState=Enum.UserInputState.End; finger:GetPropertyChangedSignal('UserInputState'):Fire(); assert(press.Scale==1)
        weapon:Destroy()
    end
end
for _,mode in ipairs({'ready','late','silent','failure','silent_after_timeout','permanent_failure','mixed','preload_error','missing','invalid','multi_atlas'}) do scenario(mode) end
print('M739: 11 actual renderer + press scenarios passed')
