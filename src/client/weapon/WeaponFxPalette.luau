-- One palette clock and emission sequence per visible weapon, shared by both bow halves.
-- Fixed-color particle pools consume the sequence; this module owns no Instances.
local Palette={}
function Palette.SupportsMode(style)
    return style=="particle" or style=="lineage"
end
function Palette.Distinct(colors)
    local seen,result={},{}
    for _,hex in ipairs(colors)do
        if not seen[hex] then seen[hex]=true;table.insert(result,hex) end
    end
    return result
end
function Palette.Create(pulseSteps,choose)
    choose=choose or math.random
    local colors,decoded={},{}
    local mode,signature,blinkHz,blinkStart,cycle=nil,nil,nil,nil,0
    local index,target,replaceStart,lastColorTick,shown=1,1,0,0,nil
    local lastEmit,carry,lastRandom=0,0,0
    local function nextIndex(previous)
        local count=#colors
        if count<=1 then return 1 end
        if previous==0 then return choose(1,count) end
        local draw=choose(1,count-1)
        return if draw>=previous then draw+1 else draw
    end
    local function configure(s,now)
        local nextColors=Palette.Distinct(s.flamePalette)
        local wanted=if s.flame and Palette.SupportsMode(s.flameStyle) then s.flameColorMode else "basic"
        if #nextColors<=1 and (wanted=="random" or wanted=="replace") then wanted="basic" end
        local key=wanted..":"..table.concat(nextColors,",")
        if key~=signature then
            signature=key;mode=wanted;colors=nextColors;decoded={}
            for i,hex in ipairs(colors)do decoded[i]=Color3.fromHex(hex:sub(2)) end
            index=1;target=nextIndex(index);replaceStart=now;lastColorTick=now;shown=decoded[1]
            lastRandom=0;lastEmit=now;carry=0;cycle=0;blinkStart=nil;blinkHz=nil
        end
        local wantedHz=if s.flame and (s.flameBlink or mode=="queue") then s.flameBlinkHz else nil
        if wantedHz~=blinkHz then
            local phase=if blinkHz then (now-blinkStart)*blinkHz else 0
            blinkHz=wantedHz;blinkStart=if wantedHz then now-phase/wantedHz else nil
        end
        return mode,colors,shown
    end
    local function update(now,rate,replaceHz)
        local step=pulseSteps
        if blinkHz then
            local phase=(now-blinkStart)*blinkHz
            step=math.round((.5+.5*math.cos(phase*2*math.pi))*pulseSteps)
            if mode=="queue" then
                local nextCycle=math.floor(phase+.5+1e-8)
                if nextCycle~=cycle then
                    cycle=nextCycle;index=cycle%#colors+1;shown=decoded[index]
                    -- Guarantee a hidden frame even if a slow device skips
                    -- the exact mathematical zero of the sinusoid.
                    step=0
                end
            end
        end
        if mode=="replace" and now-lastColorTick>=1/30 then
            lastColorTick=now
            local t=math.clamp((now-replaceStart)*replaceHz,0,1)
            local smooth=t*t*(3-2*t)
            shown=decoded[index]:Lerp(decoded[target],smooth)
            if t>=1 then index=target;target=nextIndex(index);replaceStart=now end
        end
        local count=0
        if mode=="random" and rate>0 then
            carry=math.min(2,carry+math.max(0,now-lastEmit)*rate)
            count=math.floor(carry+1e-8);carry=math.max(0,carry-count)
        else carry=0 end
        lastEmit=now
        return step,shown,count
    end
    local function nextRandom()
        lastRandom=nextIndex(lastRandom)
        return colors[lastRandom]
    end
    return {Configure=configure,Update=update,NextRandom=nextRandom}
end
return table.freeze(Palette)
