-- The journal reads server state and sends explicit tracking choices.
local Players=game:GetService("Players")
local RS=game:GetService("ReplicatedStorage")
local Modal=require(script.Parent:WaitForChild("NpcModal"))
local Window=require(script.Parent:WaitForChild("QuestJournalWindow"))
local Controller={}
local position={}
local openGui
local validStatus=table.freeze({active=true,ready=true,completed=true})

local function validSnapshot(packet)
    if type(packet)~="table" or type(packet.ready)~="boolean" then return false end
    if not packet.ready then return packet.error==nil or packet.error=="journal_unavailable" end
    if type(packet.revision)~="number" or type(packet.quests)~="table" then return false end
    for _, row in ipairs(packet.quests) do
        if type(row)~="table" or type(row.id)~="string" or not validStatus[row.status] then return false end
    end
    return true
end
local function remotes()
    return RS:FindFirstChild("Game1Remotes")
end

function Controller.Open()
    if openGui then return end
    local playerGui=Players.LocalPlayer:WaitForChild("PlayerGui")
    local view
    local model={}
    local alive=true
    local snapshotPending, detailPending, detailRevision, trackPending, invalidation
    local refresh,loadDetail
    local function draw()
        if alive then view.Draw(model) end
    end
    local function invoke(operation,id,callback,expectedTrackingRevision)
        local done=false
        local function finish(result)
            if done or not alive then return end
            done=true
            callback(result)
        end
        local folder=remotes()
        local remote=folder and folder:FindFirstChild("NpcQuestJournal")
        if not remote or not remote:IsA("RemoteFunction") then finish(nil);return end
        task.delay(8,function() finish(nil) end)
        task.spawn(function()
            local ok,result=pcall(remote.InvokeServer,remote,operation,id,expectedTrackingRevision)
            finish(if ok then result else nil)
        end)
    end
    local function own(id)
        for _, row in ipairs(model.snapshot and model.snapshot.quests or {}) do
            if row.id==id then return row end
        end
    end
    loadDetail=function()
        local id=model.expanded
        if not id or not own(id) then return end
        local revision=model.snapshot.revision
        if model.detail and model.detail.id==id and detailRevision>=revision then return end
        if detailPending and detailPending.id==id then return end
        local request={id=id,revision=revision}
        detailPending=request
        invoke("detail",id,function(packet)
            if detailPending~=request then return end
            detailPending=nil
            if model.expanded~=id then return end
            local details=type(packet)=="table" and packet.ready==true and packet.quest
            if type(details)=="table" and details.id==id and type(packet.revision)=="number"
                and packet.revision>=revision then
                model.detail,detailRevision=details,packet.revision
                if model.notice=="detailFailed" then model.notice=nil end
            elseif not model.detail then model.notice="detailFailed" end
            draw()
            if model.snapshot.revision>revision then loadDetail() end
        end)
    end
    local function apply(packet)
        if not validSnapshot(packet) then return false end
        local previous=model.snapshot
        if previous and previous.ready and not packet.ready then return false end
        if packet.ready and invalidation and packet.revision<invalidation then return true end
        if previous and previous.ready and packet.revision<previous.revision then return true end
        model.snapshot=packet
        if model.expanded and not own(model.expanded) then
            model.expanded,model.detail,detailPending=nil,nil,nil
        end
        draw()
        loadDetail()
        return true
    end
    refresh=function()
        if snapshotPending then return end
        snapshotPending=true
        local wanted=invalidation or -1
        invoke("snapshot",nil,function(packet)
            snapshotPending=false
            if model.notice=="connection" then model.notice=nil end
            if not apply(packet) then model.notice="connection";draw() end
            -- Only a genuinely newer invalidation during this request asks again.
            if (invalidation or -1)>wanted and (not model.snapshot or (model.snapshot.revision or -1)<invalidation) then refresh() end
        end)
    end
    view=Window.Create(playerGui,position,{
        Toggle=function(id)
            model.expanded=if model.expanded==id then nil else id
            model.detail,detailPending=nil,nil
            if model.notice=="detailFailed" then model.notice=nil end
            draw()
            loadDetail()
        end,
        Retry=function() model.notice=nil;draw();refresh() end,
        RetryDetail=function() model.notice=nil;draw();loadDetail() end,
        ChangeTracking=function(id,wasTracked)
            local row=own(id)
            if trackPending or not row or row.status=="completed" then return end
            local tracked=model.snapshot.trackedQuestId==id
            if tracked~=wasTracked then return end -- A stale button cannot reverse a new choice.
            local operation=if tracked then "untrack" else "track"
            local expected=if tracked then model.snapshot.trackingRevision else nil
            trackPending,model.pendingTrack=true,true
            model.trackNotice=nil
            draw()
            invoke(operation,id,function(packet)
                trackPending,model.pendingTrack=nil,nil
                local before=model.snapshot
                if type(packet)~="table" or packet.ok~=true or not apply(packet) then
                    model.trackNotice=if tracked then "untrackFailed" else "trackFailed"
                    draw()
                elseif model.snapshot==before then draw() end
            end,expected)
        end,
    })
    local gui=view.Gui
    openGui=gui
    Modal.Show(gui,false)
    playerGui:SetAttribute("Game1QuestJournalOpen",true)
    local folder=remotes()
    local opened=folder and folder:FindFirstChild("NpcDialogOpened")
    local subscription=if opened and opened:IsA("RemoteEvent") then opened.OnClientEvent:Connect(function(packet)
        if type(packet)~="table" or packet.kind~="authored_quest_journal" or type(packet.revision)~="number" then return end
        if packet.revision<=(invalidation or -1) or (model.snapshot and packet.revision<=(model.snapshot.revision or -1)) then return end
        invalidation=packet.revision
        refresh()
    end) else nil
    gui.Destroying:Once(function()
        alive=false
        if subscription then subscription:Disconnect() end
        if openGui==gui then openGui=nil;playerGui:SetAttribute("Game1QuestJournalOpen",nil) end
    end)
    draw()
    refresh()
end
return table.freeze(Controller)
