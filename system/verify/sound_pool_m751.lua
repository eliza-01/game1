-- Test the actual pool's native attenuation configuration and boundary lifecycle.
table.freeze=function(t)return t end
Random={new=function()return {NextInteger=function(_,a)return a end,NextNumber=function()return 0 end}end}
Enum={RollOffMode={Linear='Linear',InverseTapered='InverseTapered'}}
local made={}
Instance={new=function(kind)
    assert(kind=='Sound')
    local s={IsLoaded=true,IsPlaying=false,RollOffMinDistance=10,RollOffMaxDistance=10000}
    function s:Play()self.IsPlaying=true end
    function s:Stop()self.IsPlaying=false end
    made[#made+1]=s
    return s
end}
local mt={__sub=function(a,b)return {Magnitude=math.abs(a.x-b.x)}end}
local function point(x)return setmetatable({x=x},mt)end
local root={Position=point(0),IsA=function(_,kind)return kind=='BasePart'end}
local model={Parent=true,FindFirstChild=function(_,name)if name=='HumanoidRootPart'then return root end end}
local pool=dofile('src/client/audio/SpatialSoundPool.luau')
local variant={key='heavy_fall_01.wav',assetId='42',volume=1,distance=100,pitch=0,duration=2}
local cue={group='heavy_fall',variants={variant}}
pool.Play(model,cue,point(100));assert(#made==0,'silent boundary must not allocate a voice')
pool.Play(model,cue,point(50));assert(#made==1)
local sound=made[1]
assert(sound.RollOffMode=='Linear' and sound.RollOffMinDistance==0 and sound.RollOffMaxDistance==100)
assert(sound.Volume==1,'distance attenuation is native, not applied twice')
pool.Update(os.clock(),point(75));assert(sound.IsPlaying)
pool.Update(os.clock(),point(100));assert(not sound.IsPlaying and sound.Parent==nil)
variant.distance=40;variant.volume=.4
pool.Play(model,cue,point(10));assert(#made==1,'pool should reuse a voice')
assert(sound.RollOffMinDistance==0 and sound.RollOffMaxDistance==40 and sound.Volume==.4)
print('M751 native linear configuration, range cutoff, custom profile and pool reuse OK')
