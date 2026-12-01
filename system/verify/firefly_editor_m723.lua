-- Called from the controller doubles, using actual editor lifecycle functions
-- extracted by test_m723 (only syntax adapters and dependency stubs).
return function(editor, Orb, collection, workspace, bone, node)
    local e = editor(Orb, collection, workspace, bone, node)
    e.create()
    local first=assert(Orb.find(bone))
    assert(first:GetAttribute('Enabled')==true)
    first:SetAttribute('Radius',0.57)
    first:SetAttribute('LightEnabled',true)
    local saved=e.capture('test')
    assert(saved.orb.radius==0.57 and saved.orb.lightEnabled==true)
    -- Delete everything beneath the Bone with the tuner still bound. No reselect.
    for _, child in ipairs(bone:GetChildren()) do child:Destroy() end
    assert(e.capture('empty').orb==false)
    e.create()
    local second=assert(Orb.find(bone)); assert(second~=first)
    second:Destroy()
    e.apply(saved)
    local third=assert(Orb.find(bone)); assert(third~=second)
    assert(third:GetAttribute('Radius')==0.57 and third:GetAttribute('LightEnabled')==true)
    e.apply({orb={radius=0.31,enabled=false}})
    assert(Orb.find(bone)==third and third:GetAttribute('Enabled')==false)
    e.create(); assert(third:GetAttribute('Enabled')==true)
    e.apply({orb={radius=0.42},block={settings={}},light={class='PointLight'}})
    -- Other preset components deliberately fail in the stub. Firefly must
    -- still have been applied and not depend on texture or light creation.
    assert(third:GetAttribute('Radius')==0.42 and third:GetAttribute('LightEnabled')==false)
    e.apply({orb=false}); assert(Orb.find(bone)==nil)
    e.create(); e.apply({}); assert(Orb.find(bone)==nil)
    e.create(); local fourth=assert(Orb.find(bone)); fourth:Destroy()
    e.create(); assert(Orb.find(bone)~=fourth)
    e.remove(); assert(Orb.find(bone)==nil)
    print('M723 editor Create/Save/Apply/Remove (production handlers): PASS')
end
