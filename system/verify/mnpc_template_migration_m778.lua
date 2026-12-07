-- Run the real migration module against a minimal identity-preserving Instance tree.
local Migration = assert(loadfile(arg[1]))()
local function new(cls, name, parent)
    local state = {Name=name, Parent=nil, ClassName=cls, attrs={}, children={}, tags={}}
    local methods = {}
    function methods:GetChildren()
        local out={}; for _,c in ipairs(state.children) do out[#out+1]=c end; return out
    end
    function methods:IsA(c) return c==state.ClassName end
    function methods:GetFullName() return state.Parent and state.Parent:GetFullName()..'.'..state.Name or state.Name end
    function methods:GetAttribute(k) return state.attrs[k] end
    function methods:GetAttributes() return state.attrs end
    function methods:GetTags() return state.tags end
    function methods:Destroy() self.Parent=nil; state.destroyed=true end
    local obj = setmetatable({}, {__index=function(_,k) return methods[k] or state[k] end,
        __newindex=function(self,k,v)
            if k=='Parent' then
                if state.Parent then for i,x in ipairs(state.Parent.children) do if x==self then table.remove(state.Parent.children,i);break end end end
                state.Parent=v
                if v then v.children[#v.children+1]=self end
            else state[k]=v end
        end})
    obj.Parent=parent
    return obj
end
local function folder() return new('Folder','') end
local function find(p,n) for _,v in ipairs(p:GetChildren()) do if v.Name==n then return v end end end
local function fixture()
    local ss=new('ServerStorage','ServerStorage'); local mons=new('Folder','monsters',ss); local npcs=new('Folder','npcs',ss)
    local rows={monster={},npc={}};local refs={}
    for _,v in ipairs({{'monster','mandragora','mandragora','mandragora_01'}, {'monster','mandragora_02','mandragora','mandragora_02'}, {'npc','guard_01','guard','guard_01'}, {'npc','guard_02','guard','guard_02'}, {'npc','warsmith','warsmith','warsmith_01'}}) do
        local kind,key,species,model=table.unpack(v);local repo=kind=='npc' and npcs or mons
        local old=new('Folder',key,repo);local container=new('Folder','model',old);local wrapper=new('Model',key,container)
        wrapper.attrs.Game1ModelAssetId='123'; wrapper.attrs[kind=='npc' and 'Game1NpcRig' or 'Game1MonsterRig']=true;wrapper.attrs[kind=='npc' and 'NpcSlug' or 'MonsterSlug']=key
        local rig=new('Model','ImportedRig',wrapper);local root=new('Part','RootPart',rig);local bone=new('Bone','spine',root)
        local motor=new('Motor6D','Motor',rig);motor.Part0=root;motor.Part1=rig
        rows[kind][key]={slug=key,speciesSlug=species,modelSlug=model,modelAssetId='123',serverStoragePath='ServerStorage.'..kind..'s.'..species..'.model.'..model}
        refs[key]={wrapper=wrapper,old=old,container=container,rig=rig,root=root,bone=bone,motor=motor}
    end
    return ss,rows,refs
end
local ss,rows,refs=fixture();local counts=Migration.Execute(ss,rows,false,folder);assert(counts.move==5 and counts.current==0)
assert(refs.mandragora.wrapper.Name=='mandragora')
local protected=new('Folder','manual',refs.guard_01.old)
counts=Migration.Execute(ss,rows,true,folder);assert(counts.move==5)
for kind,data in pairs(rows) do for key,row in pairs(data) do
    local ref=refs[key];assert(ref.wrapper:GetFullName()==row.serverStoragePath)
    assert(ref.rig.Parent==ref.wrapper and ref.root.Parent==ref.rig and ref.bone.Parent==ref.root and ref.motor.Part0==ref.root and ref.motor.Part1==ref.rig)
    assert(ref.wrapper.attrs.Game1ModelAssetId=='123')
end end
assert(protected.Parent==refs.guard_01.old and refs.guard_02.old.Parent==nil)
assert(Migration.Execute(ss,rows,true,folder).current==5)
-- Conflict in one row must prevent any edits to the other four.
ss,rows,refs=fixture();new('Model','mandragora_01',refs.mandragora.container)
assert(not pcall(Migration.Execute,ss,rows,true,folder));assert(refs.guard_01.wrapper.Parent==refs.guard_01.container)
-- Failure after one move restores exact original wrappers and folders.
ss,rows,refs=fixture();local n=0
assert(not pcall(Migration.Execute,ss,rows,true,function() n=n+1;if n==2 then error('fixture failure') end;return folder() end))
for key,ref in pairs(refs) do assert(ref.wrapper.Parent==ref.container and ref.wrapper.Name==key) end
assert(not find(find(ss,'npcs'),'guard'))
-- Unmanaged or duplicate old nodes are refused, not silently replaced.
ss,rows,refs=fixture();refs.mandragora.wrapper.attrs.Game1MonsterRig=false
assert(not pcall(Migration.Execute,ss,rows,true,folder))
ss,rows,refs=fixture();new('Model','guard_01',refs.guard_01.container)
assert(not pcall(Migration.Execute,ss,rows,true,folder))
print('M778 fixture PASS')
