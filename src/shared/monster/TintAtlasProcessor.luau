-- Exact Tint Lab v4 pixel transform; cancellation is supplied by the caller.
local function pixelTransform(entry,p,abortIfNeeded)
    local im,size,data=entry.im,entry.im.Size,entry.scratch
    buffer.copy(data,0,entry.original)
    local sliceStart=os.clock()
    if p.hue==0 and p.sat==1 and p.val==1 and p.red==1 and p.green==1 and p.blue==1 and p.black==0 and p.white==1 and p.exposure==0 and p.contrast==1 and p.bright==0 and p.gamma==1 and not p.gray and not p.sepia and not p.invert and p.threshold<0 and p.poster<2 and p.opacity==1 then
        abortIfNeeded(); im:WritePixelsBuffer(Vector2.zero,size,data); return size.X*size.Y*4
    end
    local count=size.X*size.Y; local clamp=math.clamp
    local span=math.max(.001,p.white-p.black); local exp=2^p.exposure; local invGamma=1/p.gamma
    local hsv=p.hue~=0 or p.sat~=1 or p.val~=1
    local poster=p.poster>=2 and p.poster-1 or nil
    for i=0,count-1 do
        local j=i*4
        local r,g,b=buffer.readu8(data,j)/255,buffer.readu8(data,j+1)/255,buffer.readu8(data,j+2)/255
        if hsv then
            local h,s,v=Color3.new(r,g,b):ToHSV()
            local c=Color3.fromHSV((h+p.hue/360)%1,clamp(s*p.sat,0,1),clamp(v*p.val,0,1))
            r,g,b=c.R,c.G,c.B
        end
        r,g,b=r*p.red,g*p.green,b*p.blue
        r,g,b=clamp((r-p.black)/span,0,1),clamp((g-p.black)/span,0,1),clamp((b-p.black)/span,0,1)
        r,g,b=clamp((r*exp-.5)*p.contrast+.5+p.bright,0,1)^invGamma,clamp((g*exp-.5)*p.contrast+.5+p.bright,0,1)^invGamma,clamp((b*exp-.5)*p.contrast+.5+p.bright,0,1)^invGamma
        if p.gray then local l=.2126*r+.7152*g+.0722*b; r,g,b=l,l,l end
        if p.sepia then r,g,b=.393*r+.769*g+.189*b,.349*r+.686*g+.168*b,.272*r+.534*g+.131*b end
        if p.invert then r,g,b=1-r,1-g,1-b end
        if p.threshold>=0 then local l=(.2126*r+.7152*g+.0722*b)>=p.threshold and 1 or 0; r,g,b=l,l,l end
        if poster then r,g,b=math.round(r*poster)/poster,math.round(g*poster)/poster,math.round(b*poster)/poster end
        buffer.writeu8(data,j,math.round(clamp(r,0,1)*255)); buffer.writeu8(data,j+1,math.round(clamp(g,0,1)*255)); buffer.writeu8(data,j+2,math.round(clamp(b,0,1)*255))
        if p.opacity~=1 then buffer.writeu8(data,j+3,math.round(buffer.readu8(data,j+3)*p.opacity)) end
        if i%4096==4095 and os.clock()-sliceStart>=0.008 then task.wait(); abortIfNeeded(); sliceStart=os.clock() end
    end
    abortIfNeeded(); im:WritePixelsBuffer(Vector2.zero,size,data)
    return count*4
end
return pixelTransform
