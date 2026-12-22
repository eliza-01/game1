-- Local cast indicator. Leased by the existing nearby-monster overhead pool;
-- no extra world scan, replicated frame updates, or permanent per-actor UI.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Balance = require(Shared:WaitForChild("balance"):WaitForChild("Balance"))
local Icon = require(script.Parent:WaitForChild("BuffIconView"))
local View = {}
local SIZE, TILE, THICKNESS, INSET = 36, 30, 2, 2
local EDGE = SIZE-2*INSET
local BLUE = Color3.fromRGB(100,200,255)
local DARK = Color3.fromRGB(34,43,57)
-- Shared atlas assignment takes precedence. Distinct simple masks keep
-- unassigned status art legible; assigned status art uses only HudIcons.
local fallback = {
    poison={Color3.fromRGB(150,224,91),{"....#....","...###...","..#####..",".#######.",".##...##.",".#######.","..#.#.#..","..#####..","........."}},
    bleed={Color3.fromRGB(245,78,88),{"....#....","...###...","...###...","..#####..","..#####..",".#######.",".#######.","..#####..","...###..."}},
    slow={Color3.fromRGB(104,190,255),{"..#####..","..#...#..","...#.#...","....#....","...#.#...","..#...#..","..#####..",".........","........."}},
    root={Color3.fromRGB(195,150,87),{"....#....","....#....","..#.#.#..","...###...","....#....","...###...","..#.#.#..",".#..#..#.","#...#...#"}},
    stun={Color3.fromRGB(255,215,92),{".....##..","....##...","...##....","..####...","...##....","..##.....",".##......",".........","........."}},
    silence={Color3.fromRGB(204,145,250),{"..#####..",".#.....#.","#......##","#.....#.#","#....#..#","#...#...#","##.#....#",".#.....#.","..#####.."}},
}
function View.Read(model,now)
    local raw = model:GetAttribute("MonsterDebuffCast")
    if type(raw) ~= "string" or model:GetAttribute("LifeState") ~= "Alive" then return nil end
    local id, deadline, duration = string.match(raw,"^([%w_]+)|([%d%.]+)|([%d%.]+)$")
    deadline, duration = tonumber(deadline), tonumber(duration)
    if not id or not deadline or not duration or duration <= 0 or deadline <= now then return nil end
    local skill = Balance.Skill(id)
    local art = skill and fallback[skill.effect]
    if not art then return nil end
    return {id=id,skill=skill,art=art,fraction=math.clamp((deadline-now)/duration,0,1)}
end
function View.Destroy(state)
    if state then state.gui:Destroy() end
end
-- Four sides, traversed clockwise from the top-left. Each side is one
-- rectangle; fractional progress extends/shrinks only the affected side.
local function edgeFrame(parent,name,color,layer)
    local f=Instance.new("Frame");f.Name=name;f.BorderSizePixel=0;f.Active=false
    f.BackgroundColor3=color;f.ZIndex=layer;f.Parent=parent;return f
end
local function setEdge(frame,index,span)
    frame.Visible=span>0
    if index==1 then -- left to right
        frame.Position=UDim2.fromOffset(INSET,INSET)
        frame.Size=UDim2.fromOffset(span,THICKNESS)
    elseif index==2 then -- top to bottom
        frame.Position=UDim2.fromOffset(SIZE-INSET-THICKNESS,INSET)
        frame.Size=UDim2.fromOffset(THICKNESS,span)
    elseif index==3 then -- right to left
        frame.Position=UDim2.fromOffset(SIZE-INSET-span,SIZE-INSET-THICKNESS)
        frame.Size=UDim2.fromOffset(span,THICKNESS)
    else -- bottom to top
        frame.Position=UDim2.fromOffset(INSET,SIZE-INSET-span)
        frame.Size=UDim2.fromOffset(THICKNESS,span)
    end
end
function View.Update(state, cast, overhead)
    if not cast then View.Destroy(state); return nil end
    if not state or state.id ~= cast.id then
        View.Destroy(state)
        local gui=Instance.new("BillboardGui")
        gui.Name="Game1MonsterDebuffCast"; gui.Size=UDim2.fromOffset(SIZE,SIZE)
        gui.AlwaysOnTop=true; gui.LightInfluence=0; gui.Active=false
        gui:SetAttribute("WorldInputPassthrough",true)
        gui:SetAttribute("Game1DebuffSkillId",cast.id)
        gui.Adornee=overhead.Adornee; gui.Parent=overhead.Parent
        local row=table.clone(cast.skill); row.color=cast.art[1];row.iconMask=cast.art[2]
        local tile=Icon.Create(gui,row,TILE,1,true)
        tile.AnchorPoint=Vector2.new(.5,.5);tile.Position=UDim2.fromScale(.5,.5)
        local edges={}
        for i=1,4 do
            local track=edgeFrame(gui,"CastEdgeTrack",DARK,3)
            setEdge(track,i,EDGE)
            local fill=edgeFrame(gui,"CastEdgeFill",BLUE,4)
            edges[i]={frame=fill,span=-1}
        end
        state={id=cast.id,gui=gui,edges=edges}
    end
    local gui=state.gui
    local offset=Vector2.new(0,(overhead.Size.Y.Offset/2+SIZE/2+3)/SIZE)
    if gui.SizeOffset~=offset then gui.SizeOffset=offset end
    if gui.StudsOffsetWorldSpace~=overhead.StudsOffsetWorldSpace then gui.StudsOffsetWorldSpace=overhead.StudsOffsetWorldSpace end
    if gui.MaxDistance~=overhead.MaxDistance then gui.MaxDistance=overhead.MaxDistance end
    for i,edge in ipairs(state.edges) do
        local span=math.clamp(cast.fraction*4-(i-1),0,1)*EDGE
        if edge.span~=span then setEdge(edge.frame,i,span);edge.span=span end
    end
    return state
end
return table.freeze(View)
