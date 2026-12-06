-- Actual Water Tuner handlers with a minimal Studio widget/event double.
-- Renderer is spied here; the production renderer/math is exercised by M740 tests.
local function signal()
    local s={handlers={}}
    function s:Connect(fn) self.handlers[#self.handlers+1]=fn;return {Disconnect=function() end} end
    function s:Fire(...) for _,fn in ipairs(self.handlers) do fn(...) end end
    return s
end
local function widget(class)
    local props={ClassName=class,Activated=signal(),Click=signal(),Visible=true}
    local children,signals={},{}
    local o={}
    function props:GetChildren() local out={};for _,child in ipairs(children) do out[#out+1]=child end;return out end
    function props:GetPropertyChangedSignal(key) signals[key]=signals[key] or signal();return signals[key] end
    function props:Destroy() for _,child in ipairs(self:GetChildren()) do child:Destroy() end;self.Parent=nil end
    function props:ClearAllChildren() for _,child in ipairs(self:GetChildren()) do child:Destroy() end end
    function props:SetActive(value) self.Active=value end
    return setmetatable(o,{__index=props,__newindex=function(self,key,value)
        local old=props[key]
        if key=='Parent' then
            if old then for i,child in ipairs(old._children) do if child==self then table.remove(old._children,i);break end end end
            if value then value._children[#value._children+1]=self end
        end
        props[key]=value
        if old~=value and signals[key] then signals[key]:Fire() end
    end}),children,props
end
Instance.new=function(class) local o,children,props=widget(class);props._children=children;props.FocusLost=signal();return o end
UDim={new=function(a,b) return {Scale=a,Offset=b} end}
Enum.InitialDockState={Right='Right'};Enum.SortOrder={LayoutOrder='LayoutOrder'};Enum.Font={SourceSans='SourceSans'}
Enum.TextXAlignment={Left='Left'};Enum.TextTruncate={AtEnd='AtEnd'};Enum.AutomaticSize={Y='Y'}
DockWidgetPluginGuiInfo={new=function(...) return {} end}
function table.clone(t) local r={};for k,v in pairs(t) do r[k]=v end;return r end
local dock=Instance.new('DockWidgetPluginGui');dock.Enabled=false
local toolbarButton=Instance.new('ToolbarButton')
local toolbar={CreateButton=function() return toolbarButton end}
local plugin={Unloading=signal(),CreateDockWidgetPluginGui=function() return dock end,GetSetting=function() end,SetSetting=function() end}
history.OnUndo=signal();history.OnRedo=signal()
function selection:Set(parts) self.items=parts end
local guid=0;local profiles={}
function http:GenerateGUID() guid=guid+1;return 'id'..guid end
function http:JSONEncode(p) local key='profile'..tostring(#profiles+1);profiles[#profiles+1]=table.clone(p);return key end
function http:JSONDecode(key) return table.clone(assert(profiles[tonumber(key:match('%d+$'))])) end
function services.RunService:IsRunning() return false end
-- One coroutine for the preview clock; worker calls run immediately because
-- fake Renderer.new does not yield. No simulated rasterization.
task.spawn=function(fn) local co=coroutine.create(fn);local ok,err=coroutine.resume(co);assert(ok,err);return co end
task.wait=function() coroutine.yield() end
local renderLog={}
Renderer.new=function(p)
    local r={parts={},profile=p,destroyed=false}
    function r:Add(part) self.parts[part]=true end
    function r:Remove(part) self.parts[part]=nil end
    function r:Destroy() self.destroyed=true end
    function r:Step() end
    renderLog[#renderLog+1]=r;return r
end
-- TUNER
local function find(node,caption)
    if node.Text==caption and node.ClassName=='TextButton' then return node end
    for _,child in ipairs(node:GetChildren()) do local hit=find(child,caption);if hit then return hit end end
end
local function press(caption) assert(find(dock,caption),'Missing button '..caption).Activated:Fire() end
local function hasPreview(p)
    for _,r in ipairs(renderLog) do if not r.destroyed and r.parts[p] then return true end end
    return false
end
-- Color3 HSV double for the actual shared palette handlers.
Color3.fromHSV=function(h,s,v)
    local f=function(n) local k=(n+h*6)%6;return v-v*s*math.max(0,math.min(k,4-k,1)) end
    return Color3.fromRGB(f(5)*255,f(3)*255,f(1)*255)
end
function color:ToHSV()
    local hi,lo=math.max(self.R,self.G,self.B),math.min(self.R,self.G,self.B)
    local d=hi-lo;local h=0
    if d>0 then
        if hi==self.R then h=((self.G-self.B)/d)%6
        elseif hi==self.G then h=(self.B-self.R)/d+2 else h=(self.R-self.G)/d+4 end
    end
    return h/6,hi==0 and 0 or d/hi,hi
end
local function findClass(node,cls)
    if node.ClassName==cls then return node end
    for _,child in ipairs(node:GetChildren()) do local hit=findClass(child,cls);if hit then return hit end end
end
local function findName(node,name)
    if node.Name==name then return node end
    for _,child in ipairs(node:GetChildren()) do local hit=findName(child,name);if hit then return hit end end
end
local a,b,c=part(0,0,10,14),part(10,0,14,14,1,37),part(80,0,20,20)
pitch(a,35);pitch(b,90)
a.Name='River';b.Name='Bend';c.Name='Pond'
Tuner.new(plugin,toolbar)
selection.items={a};toolbarButton.Click:Fire()
press('+  New water from selection');assert(hasPreview(a) and not a.attrs[Profile.GroupAttribute])
local colorRow=assert(findName(dock,'ColorPalette_Water color'))
local function openPalette(row)
    assert(find(row,'#2C5862  ▾') or findClass(row,'TextButton')).Activated:Fire()
end
openPalette(colorRow)
local field=assert(findClass(colorRow,'TextBox'));field.Text='#336699';field.FocusLost:Fire()
assert(renderLog[#renderLog].profile.waterColor=='2C5862')
press('Cancel');assert(renderLog[#renderLog].profile.waterColor=='2C5862')
openPalette(colorRow)
field=assert(findClass(colorRow,'TextBox'));field.Text='#336699';field.FocusLost:Fire()
press('Apply color');assert(renderLog[#renderLog].profile.waterColor=='336699')
-- M764: unrelated global Undo/Redo must not reset editor, preview or save.
assert(#history.OnUndo.handlers==0 and #history.OnRedo.handlers==0)
local historyCount=history.count
local draftButton=assert(find(dock,'Save water group *'))
local activeRenderer=renderLog[#renderLog]
local builds=#renderLog
history.OnUndo:Fire('ordinary Studio edit')
history.OnRedo:Fire('ordinary Studio edit')
assert(find(dock,'Save water group *')==draftButton and hasPreview(a))
assert(not activeRenderer.destroyed and #renderLog==builds and activeRenderer.profile.waterColor=='336699')
assert(history.count==historyCount and not a.attrs[Profile.GroupAttribute])
press('Save water group *');assert(a.attrs[Profile.GroupAttribute]=='id1')
selection.items={b};press('+  Add selected Parts');assert(hasPreview(a) and hasPreview(b) and not b.attrs[Profile.GroupAttribute])
press('Save water group *');assert(b.attrs[Profile.GroupAttribute]=='id1')
press('‹  Back to water groups');assert(hasPreview(a) and hasPreview(b))
local listButton=assert(find(dock,'+  New water from selection'))
local listBuilds=#renderLog
local listHistory=history.count
history.OnUndo:Fire('ordinary Studio edit');history.OnRedo:Fire('ordinary Studio edit')
assert(find(dock,'+  New water from selection')==listButton and #renderLog==listBuilds)
assert(hasPreview(a) and hasPreview(b) and history.count==listHistory)
selection.items={c};press('+  New water from selection');assert(hasPreview(a) and hasPreview(b) and hasPreview(c))
press('Save water group *');assert(c.attrs[Profile.GroupAttribute]=='id2')
press('‹  Back to water groups');press('River  ·  2 Parts  ›');assert(#selection.items==2)
selection.items={b};press('Remove selected Parts from group');assert(b.attrs[Profile.GroupAttribute]=='id1' and not hasPreview(b))
press('‹  Discard changes / Back');assert(b.attrs[Profile.GroupAttribute]=='id1' and hasPreview(b))
press('River  ·  2 Parts  ›');selection.items={b};press('Remove selected Parts from group');press('Save water group *')
assert(not b.attrs[Profile.GroupAttribute] and b.CanCollide and hasPreview(a) and hasPreview(c))
press('‹  Back to water groups');press('Pond  ·  1 Parts  ›');press('Delete water group…');assert(c.attrs[Profile.GroupAttribute]=='id2')
press('Confirm delete water group');assert(not c.attrs[Profile.GroupAttribute] and a.attrs[Profile.GroupAttribute]=='id1')
-- M742: take over an already decorated Part, keep non-top children, and
-- transfer a Part that already belongs to another group without duplicate views.
local function decoration(owner,class,face,adornee)
    local child={ClassName=class,Name=class,Parent=owner,Face=face,Adornee=adornee,
        Archivable=true,Enabled=true,LocalTransparencyModifier=0.25}
    function child:IsA(query) return self.ClassName==query or (self.ClassName=='Texture' and query=='Decal') end
    function child:Destroy() self.Parent=nil;self.destroyed=true end
    owner.children[#owner.children+1]=child
    return child
end
local function previewCount(p)
    local n=0
    for _,r in ipairs(renderLog) do if not r.destroyed and r.parts[p] then n=n+1 end end
    return n
end
local d,e=part(23,0,10,14,0,65),part(100,0,20,20)
d.Name='OldSurface';e.Name='FarPond'
local oldTexture=decoration(d,'Texture','Top')
local oldDecal=decoration(d,'Decal','Top')
local oldGui=decoration(d,'SurfaceGui','Top')
local side=decoration(d,'Texture','Front')
local attachment=decoration(d,'Attachment','Top')
local foreignGui=decoration(d,'SurfaceGui','Top',e)
press('River  ·  1 Parts  ›')
selection.items={d};press('+  Add selected Parts')
assert(hasPreview(d) and not d.attrs[Profile.GroupAttribute])
assert(not oldTexture.destroyed and oldTexture.LocalTransparencyModifier==0.25 and oldDecal.LocalTransparencyModifier==0.25 and oldGui.Enabled)
assert(side.LocalTransparencyModifier==0.25 and foreignGui.Enabled and not attachment.destroyed)
press('‹  Discard changes / Back')
assert(not hasPreview(d) and oldTexture.LocalTransparencyModifier==0.25 and oldDecal.LocalTransparencyModifier==0.25 and oldGui.Enabled)
press('River  ·  1 Parts  ›');selection.items={d};press('+  Add selected Parts');press('Save water group *')
assert(d.attrs[Profile.GroupAttribute]=='id1' and previewCount(d)==1)
assert(oldTexture.destroyed and oldDecal.destroyed and oldGui.destroyed)
assert(not side.destroyed and not attachment.destroyed and not foreignGui.destroyed)
assert(d.attrs.Game1WaterOriginalMaterialVariant=='OldVariant' and d.MaterialVariant=='')
press('‹  Back to water groups')
selection.items={c,e};press('+  New water from selection');press('Save water group *')
local pondId=c.attrs[Profile.GroupAttribute];assert(e.attrs[Profile.GroupAttribute]==pondId and pondId~='id1')
press('‹  Back to water groups');press('River  ·  2 Parts  ›')
selection.items={c};press('+  Add selected Parts')
assert(c.attrs[Profile.GroupAttribute]==pondId and previewCount(c)==1 and previewCount(e)==1)
press('‹  Discard changes / Back')
assert(c.attrs[Profile.GroupAttribute]==pondId and previewCount(c)==1)
press('River  ·  2 Parts  ›');selection.items={c};press('+  Add selected Parts');press('Save water group *')
assert(c.attrs[Profile.GroupAttribute]=='id1' and e.attrs[Profile.GroupAttribute]==pondId and previewCount(c)==1)
selection.items={e};press('+  Add selected Parts');press('Save water group *')
assert(e.attrs[Profile.GroupAttribute]=='id1' and previewCount(e)==1 and not savedGroups()[pondId])
press('‹  Back to water groups');selection.items={d};press('+  New water from selection')
assert(d.attrs[Profile.GroupAttribute]=='id1' and previewCount(d)==1)
press('Save water group *');assert(d.attrs[Profile.GroupAttribute]~='id1' and previewCount(d)==1)
press('Delete water group…');press('Confirm delete water group')
assert(not d.attrs[Profile.GroupAttribute] and d.MaterialVariant=='OldVariant' and not hasPreview(d))
assert(not side.destroyed and not attachment.destroyed and not foreignGui.destroyed)
toolbarButton.Click:Fire();assert(not hasPreview(a) and not hasPreview(c))
print('M742 UI handlers: existing visual replacement, draft rollback, ownership transfer, no duplicate previews, original properties, group lifecycle OK')

-- Shared control: clicking a swatch drafts only; stale target cannot commit.
local host=Instance.new('Frame');local chosen=Color3.fromRGB(100,120,140);local identity={};local commits=0
local refresh=Palette.Create(host,'Test',function() return chosen end,function(value) chosen=value;commits=commits+1 end,function() return identity end,
    {panel=chosen,text=chosen,background=chosen,accent=chosen})
local row=assert(findName(host,'ColorPalette_Test'))
findClass(row,'TextButton').Activated:Fire()
local box=assert(findClass(row,'TextBox'));box.Text='#ff0000';box.FocusLost:Fire()
assert(commits==0);identity={};find(row,'Apply color').Activated:Fire();assert(commits==0 and not find(row,'Apply color'))
findClass(row,'TextButton').Activated:Fire();box=assert(findClass(row,'TextBox'));box.Text='12,34,56';box.FocusLost:Fire()
find(row,'Apply color').Activated:Fire();assert(commits==1 and Palette.Hex(chosen)=='0C2238')
assert(not Palette.Parse('256,1,2') and not Palette.Parse('wrong'))
findClass(row,'TextButton').Activated:Fire()
findName(row,'Hue_4').Activated:Fire();findName(row,'Shade_0_5').Activated:Fire()
assert(commits==1 and Palette.Hex(chosen)=='0C2238')
find(row,'Apply color').Activated:Fire();assert(commits==2 and Palette.Hex(chosen)=='00FF00')
print('M743 mixed levels, palette cancel/apply and stale target safety OK')
