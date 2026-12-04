-- Appended to the existing M720 Instance/CFrame test fixture by M752.
local function new(...) return {...} end
NumberRange={new=new}; Vector2={new=new}; NumberSequence={new=new}; ColorSequence={new=new}
NumberSequenceKeypoint={new=new}; ColorSequenceKeypoint={new=new}
Enum.ParticleFlipbookLayout={None='None'}; Enum.NormalId={Top='Top'}; Enum.ParticleOrientation={FacingCamera='FacingCamera'}
Enum.FinishRecordingOperation={Commit='commit',Cancel='cancel'}
local edit=true; local recordings=0
local history={TryBeginRecording=function() recordings=recordings+1; return recordings end,
    FinishRecording=function(_,id,op) eq(op,'commit') end}
local Block=dofile(arg[1])({IsEdit=function() return edit end},workspace,history,'Game1FireWorldUp','Game1FireDirection')
local Portable=dofile(arg[2])
local part=node('Part','DecorativeFire',workspace)
part.CFrame=frame(5)
local legacy=node('Fire','Legacy',part)
local light=node('PointLight','Lamp',part)
local flame=Block.create(part,{Width=1.5,OffsetY=1.25},true)
eq(flame.Parent.Parent,part); eq(flame.Parent.CFrame.r,-5)
eq(flame.Parent:GetAttribute('Game1FireOffset').Y,1.25)
eq(flame:GetAttribute('BlockFire_Width'),1.5); eq(flame:GetAttribute('Game1BlockFire'),true)
eq(legacy.Parent,nil); eq(light.Parent,part)
eq(Block.create(part,nil,nil),flame); eq(recordings,1)
eq(Block.find(part),flame)
Block.apply(flame,part,flame.Parent,{Width=2,OffsetY=2}); eq(flame:GetAttribute('BlockFire_Width'),2)
part.CFrame=frame(3); Block.align(part,flame.Parent); eq(flame.Parent.CFrame.r,-3)
eq(Portable.IsPortable(flame.Parent),true); eq(Portable.IsPortable(flame),false)
local other=node('Attachment','Other',part); node('ParticleEmitter','Unrelated',other)
eq(Portable.IsPortable(other),false)
local scriptNode=node('Script','Unsafe',flame.Parent); eq(Portable.IsPortable(flame.Parent),false); scriptNode:Destroy()
local duplicate=node('Attachment','Game1FireDirectionBlock',part)
assert(not pcall(Block.create,part)); duplicate:Destroy()
local bone=node('Bone','TorchBone',part); bone.props.pose=frame(7)
local boneFire=Block.create(bone,nil,true); eq(boneFire.Parent.Parent,bone); eq(boneFire.Parent.CFrame.r,-7)
edit=false; assert(not pcall(Block.create,part)); eq(Block.find(part),flame)
print('M752 Part/Bone Block Fire explicit creation, reuse, rotation, profile, portability and Edit gate PASS')
