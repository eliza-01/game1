-- Manual QA inside LD. Start never closes the panel; only an active capture owns a timer.
local ReplicatedStorage=game:GetService("ReplicatedStorage")
local Http=game:GetService("HttpService")
local Workspace=game:GetService("Workspace")
local Shared=ReplicatedStorage:WaitForChild("Game1Shared")
local Protocol=require(Shared:WaitForChild("dev"):WaitForChild("RuntimeAcceptanceProtocol"))
local Capture=require(script.Parent:WaitForChild("RuntimeAcceptanceCapture"))
local Panel={}
local function make(parent,class,props)
    local obj=Instance.new(class)
    for key,value in pairs(props) do obj[key]=value end
    obj.Parent=parent
    return obj
end
function Panel.Mount(parent,playerGui)
    local remote=ReplicatedStorage:WaitForChild("Game1RuntimeAcceptance", 3)
    if not remote or not remote:IsA("RemoteFunction") then return nil end
    local view=make(parent,"Frame",{Visible=false,Position=UDim2.fromOffset(8,52),Size=UDim2.new(1,-16,1,-60),BackgroundTransparency=1})
    local timer=make(view,"TextLabel",{Size=UDim2.new(1,0,0,30),BackgroundColor3=Color3.fromRGB(32,44,56),BorderSizePixel=0,
        TextColor3=Color3.fromRGB(240,247,250),Font=Enum.Font.GothamSemibold,TextSize=14,Text="QA · подготовка"})
    local scroll=make(view,"ScrollingFrame",{Position=UDim2.fromOffset(0,35),Size=UDim2.new(1,0,1,-35),Active=true,ScrollingEnabled=true,
        CanvasSize=UDim2.fromOffset(0,0),AutomaticCanvasSize=Enum.AutomaticSize.Y,ScrollBarThickness=4,BorderSizePixel=0,BackgroundTransparency=1})
    make(scroll,"UIListLayout",{Padding=UDim.new(0,5),SortOrder=Enum.SortOrder.LayoutOrder})
    -- Optional manual LD collapse does not hide the countdown or stop recording.
    local mini=make(parent.Parent,"TextLabel",{Visible=false,AnchorPoint=Vector2.new(.5,0),Position=UDim2.new(.5,0,0,8),Size=UDim2.fromOffset(220,28),
        BackgroundColor3=Color3.fromRGB(32,44,56),BorderSizePixel=0,TextColor3=Color3.fromRGB(240,247,250),Font=Enum.Font.GothamSemibold,TextSize=13})
    local function text(class,height,order)
        return make(scroll,class,{Size=UDim2.new(1,-6,0,height),LayoutOrder=order,BackgroundColor3=Color3.fromRGB(32,44,56),
            BorderSizePixel=0,TextColor3=Color3.fromRGB(240,247,250),Font=Enum.Font.Gotham,TextSize=13,TextWrapped=true})
    end
    local instruction=text("TextLabel",0,1); instruction.AutomaticSize=Enum.AutomaticSize.Y
    local expected=text("TextLabel",0,2); expected.AutomaticSize=Enum.AutomaticSize.Y
    local status=text("TextLabel",0,3); status.AutomaticSize=Enum.AutomaticSize.Y
    local start=text("TextButton",40,4); start.Text="Начать тест"
    local pass=text("TextButton",40,5); pass.Text="Всё работает — сохранить"
    local fail=text("TextButton",40,6); fail.Text="Есть проблема — сохранить"
    local skip=text("TextButton",40,7); skip.Text="Пропустить тест"
    local retry=text("TextButton",40,8); retry.Text="Повторить сохранение"
    local note=text("TextBox",48,9); note.ClearTextOnFocus=false; note.PlaceholderText="Устройство / что пошло не так (необязательно)"; note.Text=""
    local code=text("TextBox",38,10); code.ClearTextOnFocus=false; code.TextEditable=false; code.Text="Код отчёта появится после старта"
    local index=1
    local running,busy,pending,authorized=false,false,false,false
    local generation=0
    local startedAt
    local pendingPayload
    local function invoke(...)
        local ok,result=pcall(remote.InvokeServer,remote,...)
        if not ok or type(result)~="table" then return {ok=false,error="Ошибка запроса. Повтори операцию."} end
        return result
    end
    local function elapsed()
        return startedAt and math.max(0,Workspace:GetServerTimeNow()-startedAt) or 0
    end
    local function miniVisibility()
        mini.Visible=running and not (view.Visible and parent.Visible)
    end
    view:GetPropertyChangedSignal("Visible"):Connect(miniVisibility)
    parent:GetPropertyChangedSignal("Visible"):Connect(miniVisibility)
    local function paintTimer()
        local case=Protocol.Cases[index]
        local ready=false
        if running and case then
            local remaining
            remaining,ready=Protocol.ClockState(case,elapsed())
            timer.Text=ready and "Время выполнено · оцени результат" or string.format("QA %d/%d · %02d:%02d",index,#Protocol.Cases,math.floor(remaining/60),remaining%60)
        elseif pending then timer.Text="QA · ожидает сохранения"
        elseif busy then timer.Text="QA · обработка"
        elseif case then timer.Text=string.format("QA %d/%d · %d сек",index,#Protocol.Cases,case.target)
        else timer.Text="QA · завершено" end
        mini.Text=timer.Text
        miniVisibility()
        pass.Visible=authorized and running and ready
        pass.Active=not busy and ready; pass.AutoButtonColor=pass.Active
    end
    local function render()
        local case=Protocol.Cases[index]
        instruction.Text=case and (case.title.."\n"..case.instruction) or "Все сценарии сохранены. Выгрузи отчёт на ПК по коду ниже."
        expected.Text=case and ("Норма: "..case.expected) or ""
        expected.Visible=case~=nil
        start.Visible=authorized and case~=nil and not running and not pending
        fail.Visible=authorized and running; skip.Visible=fail.Visible
        retry.Visible=authorized and pending
        note.Visible=authorized and case~=nil and not pending
        for _, b in ipairs({start,fail,skip,retry}) do b.Active=not busy; b.AutoButtonColor=not busy end
        paintTimer()
    end
    local function saved(result)
        if result.ok then
            pending=false; pendingPayload=nil; index=result.index; code.Text=result.code or code.Text
            status.Text=result.stored and "Сохранено в облаке. Следующий тест готов." or "Studio: отчёт в Output, без записи в облако."
            note.Text=""; scroll.CanvasPosition=Vector2.new(0,0)
        else
            status.Text=result.error or "Не удалось сохранить"
            if result.repeatCase then pending=false; pendingPayload=nil
            else pending=true end
        end
    end
    local function finish(verdict)
        if busy or not running then return end
        local case=Protocol.Cases[index]
        local _,ready,expired=Protocol.ClockState(case,elapsed())
        if expired then verdict="INCOMPLETE" end
        if verdict=="PASS" and not ready then return end
        busy=true; running=false; startedAt=nil; generation+=1
        status.Text="Сохраняем результат…"; render()
        local ok,report=pcall(Capture.Finish)
        if not ok or not report then
            invoke("cancel"); status.Text="Ошибка сбора. Повтори тест."; busy=false; render(); return
        end
        report.minimumSeconds=case.minimum
        report.targetSeconds=case.target
        if #note.Text<=512 then report.note=note.Text else report.note="Note too long (over 512 bytes)" end
        report.durationSufficient=report.endedAt-report.startedAt>=case.minimum
        if verdict=="PASS" and not report.durationSufficient then verdict="INCOMPLETE" end
        local encodedOk,payload=pcall(Http.JSONEncode,Http,report)
        if not encodedOk or #payload>Protocol.MaxClientBytes then
            invoke("cancel"); status.Text="Отчёт слишком большой. Повтори тест."; busy=false; render(); return
        end
        pendingPayload={case.id,verdict,payload}
        local result=invoke("finish",case.id,verdict,payload)
        saved(result)
        if result.ok and verdict=="INCOMPLETE" then status.Text="Время 120 с истекло: тест сохранён как незавершённый." end
        busy=false; render()
    end
    local function tick(token)
        if not running or generation~=token then return end
        local _,ready,expired=Protocol.ClockState(Protocol.Cases[index],elapsed())
        if expired then finish("INCOMPLETE"); return end
        if ready then status.Text="Выполни оставшиеся действия, затем выбери результат. Максимум 120 секунд." end
        paintTimer()
        task.delay(1,function() tick(token) end)
    end
    start.Activated:Connect(function()
        if busy or running or pending or not authorized or not Protocol.Cases[index] then return end
        busy=true; status.Text="Подготовка замеров…"; render()
        local case=Protocol.Cases[index]
        local result=invoke("begin",case.id)
        if not result.ok then status.Text=result.error or "Не удалось начать"; busy=false; render(); return end
        code.Text=result.code
        local ok,started,at=pcall(Capture.Start,case.id)
        if not ok or not started then
            invoke("cancel"); status.Text=type(at)=="string" and at or "Останови другой LD capture"; busy=false; render(); return
        end
        startedAt=at; running=true; busy=false; generation+=1
        status.Text="Выполняй действия. Если есть проблема, можно сохранить сразу. LD можно свернуть вручную."
        render(); tick(generation)
    end)
    pass.Activated:Connect(function() finish("PASS") end)
    fail.Activated:Connect(function() finish("FAIL") end)
    skip.Activated:Connect(function() finish("SKIP") end)
    retry.Activated:Connect(function()
        if busy or not pending then return end
        busy=true; render()
        if pendingPayload then saved(invoke("finish",table.unpack(pendingPayload)))
        else saved(invoke("retry")) end
        busy=false; render()
    end)
    local function show()
        view.Visible=true
        if running or busy or pendingPayload then return end
        busy=true; render()
        local result=invoke("status")
        authorized=result.ok==true
        if authorized then
            index=result.index; pending=result.pending==true
            if result.code then code.Text=result.code end
            status.Text=pending and "Есть несохранённый тест. Повтори сохранение." or "Подготовься, затем нажми «Начать тест»."
        else status.Text=result.error or "Доступ запрещён" end
        busy=false; render()
    end
    render()
    return {view=view,show=show,isActive=function() return running or busy end}
end
return table.freeze(Panel)
