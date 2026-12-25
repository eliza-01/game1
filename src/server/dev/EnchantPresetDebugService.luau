-- Studio-only, explicit requests forwarded by the authenticated local Studio plugin.
local RunService=game:GetService("RunService")
local HttpService=game:GetService("HttpService")
local RS=game:GetService("ReplicatedStorage")
local Service={}
local started=false
local function validate(schema,settings)
    if type(settings)~="table" then return false end
    for key in pairs(settings)do if schema.defaults[key]==nil then return false end end
    for key in pairs(schema.defaults)do if settings[key]==nil then return false end end
    for _,field in ipairs(schema.fields)do
        local n=settings[field.key]
        if type(n)~="number" or n~=n or n<field.min or n>field.max or (field.integer and n%1~=0) then return false end
    end
    for _,key in {"flame","glow","particleSpeedAuto","flameBlink","light","lightColorAuto","spiral","spiralColorAuto"}do if type(settings[key])~="boolean" then return false end end
    for _,key in {"flameColor","glowColor","lightColor","spiralColor"}do
        if type(settings[key])~="string" or not settings[key]:match("^#%x%x%x%x%x%x$") then return false end
    end
    local palette=settings.flamePalette
    if type(palette)~="table" or #palette<1 or #palette>schema.maxPaletteColors or not table.find(schema.colorModes,settings.flameColorMode) then return false end
    for k,color in pairs(palette)do
        if type(k)~="number" or k%1~=0 or k<1 or k>#palette or type(color)~="string" or not color:match("^#%x%x%x%x%x%x$") then return false end
    end
    if palette[1]:lower()~=settings.flameColor:lower() then return false end
    return table.find(schema.styles,settings.flameStyle)~=nil
end
function Service.Start(schema)
    if started or not RunService:IsStudio() then return end
    started=true
    schema=schema or require(RS:WaitForChild("Game1Shared"):WaitForChild("weapon"):WaitForChild("EnchantFxSchema"))
    local remotes=RS:WaitForChild("Game1Remotes",20)
    if not remotes then return end
    local folder=RS:FindFirstChild("Game1EnchantPresetSync") or Instance.new("Folder")
    folder.Name="Game1EnchantPresetSync";folder.Parent=RS
    local remote=remotes:FindFirstChild("EnchantPresetRequest") or Instance.new("RemoteFunction")
    remote.Name="EnchantPresetRequest";remote.Parent=remotes
    local receipt=remotes:FindFirstChild("EnchantPresetReceipt") or Instance.new("RemoteEvent")
    receipt.Name="EnchantPresetReceipt";receipt.Parent=remotes
    local last=-math.huge
    local pending
    -- Read only from the actual simulation server. The Studio client cannot
    -- overwrite this server copy of Result or send this server-to-client event.
    local function finish(result)
        local operation=pending
        if not operation or result.nonce~=operation.nonce then return end
        pending=nil
        if operation.player.Parent then receipt:FireClient(operation.player,result) end
    end
    folder:GetAttributeChangedSignal("Result"):Connect(function()
        local raw=folder:GetAttribute("Result")
        if type(raw)~="string" or not pending then return end
        local ok,result=pcall(HttpService.JSONDecode,HttpService,raw)
        if ok and type(result)=="table" and type(result.ok)=="boolean" then finish(result) end
    end)
    remote.OnServerInvoke=function(player,request)
        if not RunService:IsStudio() or not RunService:IsServer() or type(request)~="table" or pending or os.clock()-last<.7 then return {ok=false,error="Retry in a moment"} end
        local action=request.action
        if action~="list" and action~="save" then return {ok=false,error="Invalid request"} end
        local payload={action=action,nonce=HttpService:GenerateGUID(false)}
        if action=="save" then
            local name=request.name
            if type(name)~="string" or #name<1 or #name>256 or not validate(schema,request.settings)
                or type(request.expectedRevision)~="number" or request.expectedRevision%1~=0
                or (request.id~=nil and (type(request.id)~="string" or not request.id:match("^enchant_%w+$") or #request.id>40))
                or (request.categoryId~=nil and (type(request.categoryId)~="string" or #request.categoryId>40 or (request.categoryId~="" and not request.categoryId:match("^fxcat_%w+$")))) then
                return {ok=false,error="Invalid preset"}
            end
            payload.name=name;payload.settings=request.settings;payload.id=request.id;payload.categoryId=request.categoryId;payload.expectedRevision=request.expectedRevision
        end
        local encoded=HttpService:JSONEncode(payload)
        if #encoded>8000 then return {ok=false,error="Preset too large"} end
        last=os.clock()
        local operation={nonce=payload.nonce,player=player}
        pending=operation
        folder:SetAttribute("Payload",encoded)
        task.delay(10,function()
            if pending==operation then finish({nonce=operation.nonce,ok=false,error="No server receipt. Refresh before retrying."}) end
        end)
        return {ok=true,nonce=payload.nonce}
    end
end
return table.freeze(Service)
