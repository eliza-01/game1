-- Edit-only transport for the existing timeline pose sampler. Never writes to Place.
local RunService = game:GetService("RunService")
local Playback = {}
function Playback.new(view, editor, seek)
    local controls = Instance.new("Frame")
    controls.Name = "SoundPlayback"
    controls.BackgroundTransparency = 1
    controls.Position = UDim2.new(0, 12, 0, 486)
    controls.Size = UDim2.new(1, -24, 0, 38)
    controls.Visible = false
    controls.Parent = view.widget:FindFirstChild("Root")
    local function button(name, text, i)
        local b = view.makeButton(name, text, controls)
        b.Position = UDim2.new((i-1)/4, 0, 0, 0)
        b.Size = UDim2.new(0.25, -5, 1, 0)
        return b
    end
    local play = button("Play", "Play", 1)
    local audition = button("Audition", "Sound", 2)
    local loop = button("Loop", "Loop off", 3)
    local speedButton = button("Speed", "1x", 4)
    local sounds, connection, last = {}, nil, {}
    local looping, speed = false, 1
    local random = Random.new()
    local function stop()
        if connection then connection:Disconnect(); connection = nil end
        for _, sound in ipairs(sounds) do sound:Destroy() end
        table.clear(sounds)
        play.Text = "Play"
    end
    local function choose(definition)
        local variants = definition and definition.variants or {}
        if #variants == 0 then return nil end
        local index = random:NextInteger(1, #variants)
        if #variants > 1 and variants[index].key == last[definition.name] then index = index % #variants + 1 end
        local variant = variants[index]
        last[definition.name] = variant.key
        return variant
    end
    local function emit(definition)
        local variant = choose(definition)
        if not variant then view.status.Text = "Publish / approve sound before Studio preview"; return end
        for i = #sounds, 1, -1 do
            if not sounds[i].IsPlaying and sounds[i].IsLoaded then sounds[i]:Destroy(); table.remove(sounds, i) end
        end
        if #sounds >= 8 then sounds[1]:Destroy(); table.remove(sounds, 1) end
        local sound = Instance.new("Sound")
        sound.Name = "Game1TimelineAudition"
        sound.SoundId = "rbxassetid://" .. variant.assetId
        sound.Volume = variant.volume
        sound.PlaybackSpeed = 1 + random:NextNumber(-variant.pitch, variant.pitch)/100
        -- Parent to plugin GUI, not the authored Place; destroy on close/stop.
        sound.Parent = view.widget
        table.insert(sounds, sound)
        sound:Play()
    end
    local function crosses(lo, hi)
        local due = {}
        for _, def in ipairs(editor.eventCatalog) do
            local event = editor.events[def.name]
            local t = event and event.normalizedTime
            if t and t > lo and t <= hi then table.insert(due, {time=t,def=def}) end
        end
        table.sort(due,function(a,b) return a.time<b.time end)
        for _, row in ipairs(due) do emit(row.def) end
    end
    play.MouseButton1Click:Connect(function()
        if connection then stop(); return end
        stop()
        if editor.duration <= 0 or editor.mode ~= "sound" then return end
        if editor.normalized >= 0.999999 then seek(0) end
        local previous = editor.normalized
        if previous == 0 then crosses(-1,0) end
        play.Text = "Stop"
        connection = RunService.Heartbeat:Connect(function(dt)
            if not view.widget.Enabled or editor.mode ~= "sound" then stop(); return end
            local nextTime = previous + dt * speed / editor.duration
            if nextTime >= 1 then
                crosses(previous,1)
                if looping then
                    nextTime = nextTime % 1
                    crosses(-1,nextTime)
                else
                    seek(1)
                    -- Let the last cue finish, but end the pose transport.
                    connection:Disconnect(); connection=nil; play.Text="Play"
                    return
                end
            else crosses(previous,nextTime) end
            previous=nextTime
            seek(nextTime)
        end)
    end)
    audition.MouseButton1Click:Connect(function()
        for _, def in ipairs(editor.eventCatalog) do if def.name==editor.selectedEvent then emit(def); return end end
    end)
    loop.MouseButton1Click:Connect(function() looping=not looping; loop.Text=looping and "Loop on" or "Loop off" end)
    speedButton.MouseButton1Click:Connect(function() speed=speed==1 and 0.5 or speed==0.5 and 2 or 1; speedButton.Text=tostring(speed).."x" end)
    view.widget:GetPropertyChangedSignal("Enabled"):Connect(function() if not view.widget.Enabled then stop() end end)
    return {Stop=stop, SetMode=function(mode) stop(); controls.Visible=mode=="sound"; view.markers.Visible=mode~="sound"; table.clear(last) end}
end
return table.freeze(Playback)
