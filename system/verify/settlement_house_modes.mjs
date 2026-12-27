import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const read=name=>readFileSync(new URL('../../'+name,import.meta.url),'utf8');
const code=read('src/server/world/ProceduralSettlement.luau');
const projection=read('src/server/world/SettlementHouseModes.luau');
const vm=await LuauState.createAsync();
const test=String.raw`
local function exercise(modes,available,expected)
  local Workspace,ServerStorage={},{}
  local function container(children)
    local t={children=children or {}}
    function t:FindFirstChild(name) for _,v in self.children do if v.Name==name then return v end end end
    function t:GetChildren() local c={} for _,v in self.children do if not v.destroyed then table.insert(c,v) end end return c end
    function t:IsA(class) return class=="Folder" end
    return t
  end
  local houses=container({});houses.Name="Houses"
  local plot=container({houses});plot.Name="01"
  local volume={Parent=plot,CFrame=1,Position={X=0,Y=0,Z=0},Size={X=10,Y=10,Z=10}}
  local root=container({plot});root.Name="Plots"
  function Workspace:FindFirstChild(name) if name=="Plots" then return root end end
  local slugs={}
  local bindings={ ["1"]={} }
  local source=container({});source.Name="real_estate"
  local function clone(slug)
    local obj={Name=slug,attrs={},destroyed=false}
    function obj:IsA(c)return c=="Model" end
    function obj:ScaleTo(v) self.scale=v end
    function obj:PivotTo(v) self.pivot=v end
    function obj:SetAttribute(k,v)self.attrs[k]=v end
    function obj:GetAttribute(k)return self.attrs[k] end
    function obj:GetDescendants()return {}end
    function obj:Destroy()self.destroyed=true end
    return setmetatable(obj,{__newindex=function(self,k,v)rawset(self,k,v);if k=="Parent" then table.insert(v.children,self)end end})
  end
  for _,slug in available do
    local template={Name=slug}
    function template:IsA(c)return c=="Model" end
    function template:GetAttribute(k)return k=="Game1RealEstateTemplate" end
    function template:Clone()return clone(slug)end
    local lodTemplate={Name=slug.."__runtime_lod"}
    function lodTemplate:IsA(c)return c=="Model" end
    function lodTemplate:Clone()local obj=clone(slug);obj.attrs.proxy=true;return obj end
    local modelFolder=container({template,lodTemplate});modelFolder.Name="model"
    local slugFolder=container({modelFolder});slugFolder.Name=slug;table.insert(source.children,slugFolder)
    bindings["1"][slug]={scale=1,frame={1}}
  end
  function ServerStorage:FindFirstChild(name)if name=="real_estate"then return source end end
  local marker={attributes={}}; function marker:SetAttribute(k,v) self.attributes[k]=v end
  local tree={};function tree:FindFirstChild(name) if name=="Game1LocationRuntimeManifest" then return marker end end;function tree:WaitForChild(name)return name=="SettlementBindings" and bindings or name=="SettlementHouseModes" and modes or self end
  local game={};function game:GetService(name)return if name=="Workspace"then Workspace elseif name=="ServerStorage"then ServerStorage else tree end
  local script={Parent=tree};local function require(v) if v==tree then return {Volume=function(p)return p and volume end} else return v end end
  local Random={new=function()return {NextInteger=function(_,lo,hi)return lo end} end}
  local CFrame={new=function(...)return 1 end};local Enum={ModelStreamingMode={Atomic="Atomic"}}
  local Instance={new=function()error("unexpected instance")end}
  local settlement=(function()
${code}
  end)()
  settlement.Start()
  for _,slug in available do assert(settlement.CanPlace(1,slug),"explicit placements must not be restricted") end
  local function check()
    local children=houses:GetChildren()
    if expected then assert(#children==1 and expected[children[1].Name] and children[1]:GetAttribute("Game1SettlementDecoration"));assert(children[1].attrs.proxy and marker.attributes.Game1SettlementHouse01==children[1].Name)
    else assert(#children==0,"all-off leaves the plot empty");assert(marker.attributes.Game1SettlementHouse01==nil) end
  end
  check()
  settlement.RemoveDecoration(1); assert(marker.attributes.Game1SettlementHouse01==nil)
  local preview=settlement.Build(1,available[1]);assert(preview and not preview.attrs.proxy, "selection preview retains FULL template")
  local owned=settlement.PlaceOwned(1,available[1]);assert(owned and owned.Name==available[1] and not owned:GetAttribute("Game1SettlementDecoration"))
  settlement.Fill(1);check() -- release destroys owned house, fills only enabled type
end
exercise({off="off",missing=nil,full="full"},{"off","missing","full"},{full=true})
exercise({off="off",lod1="lod1"},{"off","lod1"},{lod1=true})
exercise({off="off"},{"off","unknown"},nil)
local production=(function()
${projection}
end)()
local enabled={};local names={};for slug,mode in production do table.insert(names,slug); if mode=="full" or mode=="lod1" then enabled[slug]=true end end
exercise(production,names,next(enabled) and enabled or nil)
return true
`;
try{assert.deepEqual(await vm.loadstring(test,'actual-procedural-settlement',true)(),[true]);console.log('PASS: actual Start and Fill exclude Off/unknown; full/lod1 allowed; explicit owned placement preserved; all-off empty; real projection.');}finally{vm.destroy()}
