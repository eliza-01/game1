-- Desktop inventory layout and character projections.
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Controls = require(script.Parent.Parent:WaitForChild("HudControlView"))
local HeaderDrag = require(script.Parent.Parent:WaitForChild("WindowHeaderDrag"))
local Panel = {}
local INK = Color3.fromRGB(239,234,223)
local MUTED = Color3.fromRGB(158,174,183)
local GOLD = Color3.fromRGB(221,187,115)
local DARK = Color3.fromRGB(22,31,38)
local TILE = Color3.fromRGB(35,47,55)
local WIDTH, HEIGHT = 720, 486
local CORNER_X, CORNER_Y, CLOSE_WIDTH = 18, 15, 34
Panel.SlotSize = 66
Panel.GearIconSize = 67*.60
Panel.SlotGap = 7
Panel.MobileColumns = 5
Panel.MobileRows = 3
Panel.DesktopTogglePosition = UDim2.new(1,-16,1,-14)
function Panel.MobileSlotSize(scale)
    return Panel.GearIconSize + 4/scale
end
Panel.ActiveTabStyle = table.freeze({Background = GOLD, Text = DARK})
Panel.StatAttributes = table.freeze({"Level","HP","MaxHP","Damage","CritChance"})

local function place(item, parent, name, x, y, w, h, z)
    item.Name = name
    item.Position = UDim2.fromOffset(x,y)
    item.Size = UDim2.fromOffset(w,h)
    item.BorderSizePixel = 0
    item.ZIndex = z
    item.Parent = parent
    return item
end
local function shape(item, color, radius, border)
    item.BackgroundColor3 = color
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0,radius)
    corner.Parent = item
    if border then
        local stroke = Instance.new("UIStroke")
        stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        stroke.Color = border
        stroke.Parent = item
    end
end
local function text(item, size, color, bold)
    item:SetAttribute("Game1ManualLocale",true)
    item.AutoLocalize = false
    item.Font = if bold then Enum.Font.GothamBold else Enum.Font.GothamMedium
    item.TextColor3 = color
    item.TextSize = size
    item.TextWrapped = true
    return item
end
local function label(parent,name,x,y,w,h,size,color,bold,z)
    local item = text(place(Instance.new("TextLabel"),parent,name,x,y,w,h,z or 3),size,color,bold)
    item.BackgroundTransparency = 1
    item.TextXAlignment = Enum.TextXAlignment.Left
    return item
end
local function button(parent,name,x,y,w,h)
    local item = text(place(Instance.new("TextButton"),parent,name,x,y,w,h,4),13,INK,true)
    shape(item,TILE,8)
    return item
end
local function number(value)
    return if typeof(value) == "number" then string.format("%.0f",value) else "—"
end

function Panel.Create(gui, config)
    local root = place(Instance.new("Frame"),gui,"InventoryPanel",0,0,WIDTH,HEIGHT,2)
    shape(root,DARK,14,Color3.fromRGB(77,90,93))
    root.AnchorPoint = Vector2.new(.5,.5)
    root.Position = UDim2.fromScale(.5,.46)
    root.Active = true
    root.Visible = false
    local scale = Instance.new("UIScale")
    scale.Parent = root
    local pitch = Panel.SlotSize + Panel.SlotGap
    local grid = place(Instance.new("Frame"),root,"Inventory",267,106,
        pitch*config.InventoryColumns-Panel.SlotGap,pitch*config.InventoryRows-Panel.SlotGap,2)
    grid.BackgroundTransparency = 1
    local toggle = place(Instance.new("TextButton"),gui,"InventoryToggle",0,0,44,44,4)
    toggle.AnchorPoint = Vector2.new(1,1)
    toggle.Position = Panel.DesktopTogglePosition
    Controls.Apply(toggle,"InventoryToggle",{frame=false,iconScale=1})
    local journal = place(Instance.new("TextButton"),gui,"QuestToggle",0,0,44,44,4)
    journal.AnchorPoint = toggle.AnchorPoint
    Controls.Apply(journal,"QuestToggle",{frame=false,iconScale=1})
    local mobileJournal = place(Instance.new("TextButton"),root,"QuestToggleMobile",0,0,44,44,4)
    mobileJournal.AnchorPoint = Vector2.new(0,1)
    mobileJournal.Position = UDim2.new(0,CORNER_X,1,-CORNER_Y)
    mobileJournal.Visible = false
    Controls.Apply(mobileJournal,"QuestToggle",{frame=false,iconScale=1,touchOnly=true})
    local close = button(root,"Close",WIDTH-CORNER_X-CLOSE_WIDTH,CORNER_Y,CLOSE_WIDTH,32)
    close.Text = "×"
    close.TextSize = 23
    local title = label(root,"Title",20,13,340,36,23,INK,true)
    local status = label(root,"InventoryStatus",380,14,277,32,12,MUTED,false)
    status.TextXAlignment = Enum.TextXAlignment.Right
    local header = place(Instance.new("Frame"),root,"InventoryDragHeader",0,0,0,56,5)
    header.Size = UDim2.new(1,-57,0,56) -- Excludes the close button and everything below the header.
    header.BackgroundTransparency = 1
    local setDragBase = HeaderDrag.Bind(header,root,gui,root.Position)
    local equipment = label(root,"EquipmentHeading",20,65,240,26,15,GOLD,true)
    local gearIcons = {"GearHead","GearShoulders","GearUpper","GearGloves","GearLower","GearBoots"}
    local gearSlots = {}
    for i, key in ipairs({"head","shoulders","upper","gloves","lower","boots"}) do
        local x,y = 20 + ((i-1)%3)*75, 98 + math.floor((i-1)/3)*75
        local box = place(Instance.new("Frame"),root,"Equipment_"..key,x,y,67,67,3)
        shape(box,TILE,7,Color3.fromRGB(53,67,75))
        local _, icon = Icons.Mount(box,gearIcons[i],MUTED,.60,nil,.60)
        gearSlots[i] = {box=box, icon=icon, x=x, y=y, stroke=box:FindFirstChildOfClass("UIStroke"), corner=box:FindFirstChildOfClass("UICorner")}
    end
    local hands = place(Instance.new("Frame"),root,"WeaponHands",20,246,217,76,3)
    hands.BackgroundTransparency = 1
    local handLabels = {}
    local handX = (217 - (2 * Panel.SlotSize + 9)) / 2
    for i, hand in ipairs({"left", "right"}) do
        handLabels[hand] = label(hands,hand,handX+(i-1)*(Panel.SlotSize+9),Panel.SlotSize+1,Panel.SlotSize,16,11,MUTED,true)
        handLabels[hand].TextXAlignment = Enum.TextXAlignment.Center
    end
    local statsHeading = label(root,"StatsHeading",20,339,236,22,15,GOLD,true)
    local stats = {}
    for i, key in ipairs({"level","hp","damage","crit"}) do
        local y = 364 + (i-1)*23
        local info = label(root,"Stat_"..key,20,y,151,21,13,MUTED,false)
        local value = label(root,"Value_"..key,166,y,70,21,13,INK,true)
        value.TextXAlignment = Enum.TextXAlignment.Right
        stats[key] = {label=info,value=value}
    end
    local divider = place(Instance.new("Frame"),root,"Divider",250,64,1,400,3)
    divider.BackgroundColor3 = Color3.fromRGB(57,68,71)
    local tabs = {}
    for i,key in ipairs({"all","gear","materials","keys","social","skills"}) do
        tabs[key] = button(root,"Tab_"..key,267+(i-1)*73,64,70,32)
    end
    -- Keep the real localized tab as the input/focus target and loading fallback.
    -- The optional atlas sprite must never turn it into a blank button.
    if Icons.Has("SkillsToggle") then
        local tab = tabs.skills
        local _, canvas = Icons.Mount(tab, "SkillsToggle", nil, .88)
        local image = canvas:FindFirstChild("AtlasSprite")
        local function updateSkillTabArt()
            local loaded = image ~= nil and image.Image ~= "" and image.IsLoaded
            canvas.Visible = loaded
            tab.TextTransparency = if loaded then 1 else 0
        end
        if image then image:GetPropertyChangedSignal("IsLoaded"):Connect(updateSkillTabArt) end
        updateSkillTabArt()
    end
    local function translate()
        local function name(key) return Language.Translate("hud.inventory_"..key) end
        title.Text = name("title")
        equipment.Text = name("equipment")
        local russian = Language.Current() == "ru-ru"
        handLabels.left.Text = if russian then "Левая рука" else "Left hand"
        handLabels.right.Text = if russian then "Правая рука" else "Right hand"
        statsHeading.Text = name("stats")
        for key,stat in stats do stat.label.Text = name(key) end
        for key,item in tabs do
            item.Text = if key == "social" then (if russian then "Эмоции" else "Emotes") elseif key == "skills" then (if russian then "Умения" else "Skills") else name(key)
        end
    end
    translate()
    local locale = Language.Changed:Connect(translate)
    gui.Destroying:Connect(function() locale:Disconnect() end)
    return {
        Root=root, Grid=grid, Hands=hands, HandX=handX, Toggle=toggle, Close=close, Status=status, Tabs=tabs,
        QuestButtons={journal,mobileJournal},
        Resize=function(width,height,touch)
            local panelWidth, panelHeight = if touch then 760 else WIDTH, if touch then 390 else HEIGHT
            local gearX = 185
            local gridX, mobileGap = 190, Panel.SlotGap
            if touch then
                for _ = 1, 8 do
                    local s = math.max(.02,math.min(1,(width-24)/panelWidth,(height-24)/panelHeight))
                    local box = Panel.MobileSlotSize(s)
                    mobileGap = Panel.SlotGap+1/s
                    gridX = gearX+3*box+2*(8+1/s)+20
                    panelWidth = gridX+Panel.MobileColumns*box+(Panel.MobileColumns-1)*mobileGap+20
                    local gridBottom = 106+Panel.MobileRows*box+(Panel.MobileRows-1)*mobileGap+6+28
                    local handsBottom = 98+2*(box+8+1/s)+box+1+16
                    local statsBottom = 98+3*23+21
                    panelHeight = math.max(gridBottom,handsBottom,statsBottom)+3/s
                end
            end
            root.Size = UDim2.fromOffset(panelWidth,panelHeight)
            scale.Scale = if touch then math.max(.02,math.min(1,(width-24)/panelWidth,(height-24)/panelHeight))
                else math.max(.2,math.min(1,(width-24)/panelWidth,(height-100)/panelHeight))
            setDragBase(if touch then UDim2.new(.5,0,.5,-45) else UDim2.fromScale(.5,.46),touch)
            local smallSize = Panel.MobileSlotSize(scale.Scale)
            grid.Position = UDim2.fromOffset(if touch then gridX else 267,106)
            grid.Size = UDim2.fromOffset(if touch then Panel.MobileColumns*smallSize+(Panel.MobileColumns-1)*mobileGap else pitch*config.InventoryColumns-Panel.SlotGap,
                if touch then Panel.MobileRows*smallSize+(Panel.MobileRows-1)*mobileGap else pitch*config.InventoryRows-Panel.SlotGap)
            divider.Position = UDim2.fromOffset(if touch then gridX-10 else 250,64)
            divider.Size = UDim2.fromOffset(1,if touch then panelHeight-84 else 400)
            close.Position = UDim2.fromOffset(panelWidth-CORNER_X-CLOSE_WIDTH,CORNER_Y)
            journal.Visible,mobileJournal.Visible = not touch,touch==true
            local questSize=Controls.FramePx("QuestToggle",touch)
            if touch then
                local freeHeight=panelHeight-CORNER_Y-(98+3*23+21)-5
                local freeWidth=gearX-CORNER_X-8
                local edge=if questSize>0 then math.max(1,math.min(questSize/scale.Scale,freeWidth,freeHeight))
                    else math.clamp(40/scale.Scale,44,72)
                mobileJournal.Size=UDim2.fromOffset(edge,edge)
                mobileJournal.Position=Controls.Position("QuestToggle",UDim2.new(0,CORNER_X,1,-CORNER_Y),true,scale.Scale)
            else
                local edge=if questSize>0 then math.max(1,math.min(questSize,math.floor(width*.26),math.floor(height*.25))) else 44
                journal.Size=UDim2.fromOffset(edge,edge)
                local base=Panel.DesktopTogglePosition
                journal.Position=Controls.Position("QuestToggle",UDim2.new(base.X.Scale,base.X.Offset,
                    base.Y.Scale,base.Y.Offset-toggle.Size.Y.Offset-7),false)
            end
            status.Visible = not touch
            equipment.Position = UDim2.fromOffset(if touch then gearX else 20,65)
            equipment.Size = UDim2.fromOffset(if touch then gridX-gearX-12 else 240,26)
            for _, slot in ipairs(gearSlots) do
                local iconSize = Panel.GearIconSize
                local boxSize = if touch then smallSize else 67
                slot.box.Size = UDim2.fromOffset(boxSize,boxSize)
                local index = table.find(gearSlots,slot)-1
                slot.box.Position = if touch then UDim2.fromOffset(gearX+(index%3)*(boxSize+8+1/scale.Scale),98+math.floor(index/3)*(boxSize+8+1/scale.Scale)) else UDim2.fromOffset(slot.x,slot.y)
                slot.icon.Size = if touch then UDim2.fromOffset(iconSize,iconSize) else UDim2.fromScale(.60,.60)
                slot.stroke.Color = if touch then Color3.fromRGB(100,103,111) else Color3.fromRGB(53,67,75)
                slot.stroke.Thickness = if touch then 1/scale.Scale else 1
                slot.corner.CornerRadius = UDim.new(0,if touch then 2/scale.Scale else 7)
            end
            hands.Position = UDim2.fromOffset(if touch then gearX else 20,if touch then 98+2*(smallSize+8+1/scale.Scale) else 246)
            hands.Size = UDim2.fromOffset(if touch then gridX-gearX-20 else 217,76)
            statsHeading.Position = UDim2.fromOffset(20,if touch then 65 else 339)
            statsHeading.Size = UDim2.fromOffset(if touch then 150 else 236,22)
            for i,key in ipairs({"level","hp","damage","crit"}) do
                local y = (if touch then 98 else 364)+(i-1)*23
                stats[key].label.Position = UDim2.fromOffset(20,y)
                stats[key].label.Size = UDim2.fromOffset(if touch then 95 else 151,21)
                stats[key].value.Position = UDim2.fromOffset(if touch then 115 else 166,y)
                stats[key].value.Size = UDim2.fromOffset(if touch then 54 else 70,21)
            end
            for i,hand in ipairs({"left","right"}) do
                local size = if touch then smallSize else Panel.SlotSize
                local handGap = if touch then 8+1/scale.Scale else 9
                local start = if touch then (hands.Size.X.Offset-(2*size+handGap))/2 else handX
                handLabels[hand].Position = UDim2.fromOffset(start+(i-1)*(size+handGap),size+1)
                handLabels[hand].Size = UDim2.fromOffset(size,16)
            end
            local tabWidth = if touch then math.max(1,(grid.Size.X.Offset-9)/4) else 70
            for _,tab in pairs(tabs) do tab.Size=UDim2.fromOffset(tabWidth,32) end
            local tabPitch = tabWidth+3
            tabs.all.Position = UDim2.fromOffset(if touch then gridX else 267,64)
            tabs.keys.Position = UDim2.fromOffset(if touch then gridX+tabPitch else 486,64)
            tabs.social.Position = UDim2.fromOffset(if touch then gridX+2*tabPitch else 559,64)
            tabs.skills.Position = UDim2.fromOffset(if touch then gridX+3*tabPitch else 632,64)
            return scale.Scale
        end,
        RenderStats=function(character)
            local function attr(key) return character and character:GetAttribute(key) end
            stats.level.value.Text = number(attr("Level"))
            stats.hp.value.Text = number(attr("HP")).." / "..number(attr("MaxHP"))
            stats.damage.value.Text = number(attr("Damage"))
            stats.crit.value.Text = if typeof(attr("CritChance")) == "number" then number(attr("CritChance")).."%" else "—"
        end,
        SetTab=function(active)
            for key,item in tabs do
                item.BackgroundColor3 = if active == key then Panel.ActiveTabStyle.Background else TILE
                item.TextColor3 = if active == key then Panel.ActiveTabStyle.Text else INK
            end
        end,
        SetTouchTabs=function(touch)
            tabs.gear.Visible = not touch
            tabs.materials.Visible = not touch
        end,
    }
end

return table.freeze(Panel)
