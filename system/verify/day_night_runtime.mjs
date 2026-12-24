import {readFileSync} from "node:fs";
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||"luau-web");
const root=new URL("../../",import.meta.url),read=p=>readFileSync(new URL(p,root),"utf8");
const vm=await LuauState.createAsync({print:console.log});
try{
const code=`
local schedule={enabled=true,cycleSeconds=3900,segments={
{startMinute=0,endMinute=120,seconds=300,startSeconds=0,endSeconds=300},
{startMinute=120,endMinute=360,seconds=600,startSeconds=300,endSeconds=900},
{startMinute=360,endMinute=960,seconds=1800,startSeconds=900,endSeconds=2700},
{startMinute=960,endMinute=1320,seconds=900,startSeconds=2700,endSeconds=3600},
{startMinute=1320,endMinute=1440,seconds=300,startSeconds=3600,endSeconds=3900}}}
local script={Parent={WaitForChild=function()return {}end}}
local function require(_)return schedule end
local now=0
local workspace={GetServerTimeNow=function()return now end}
local Clock=(function()\n${read("src/shared/world/DayNightClock.luau")}\nend)()
local function sample(t,expected)
 assert(math.abs(Clock.MinuteAt(schedule,t)-expected)<1e-6,tostring(t))
end
sample(0,0);sample(150,60);sample(300,120);sample(900,360);sample(1800,660);sample(2700,960);sample(3600,1320);sample(3750,1380);sample(3900,0);sample(3900*10000+1800,660)
assert(Clock.MinuteAt({enabled=false},0)==nil)
local smooth={enabled=true,cycleSeconds=600,segments={
{startMinute=0,endMinute=360,seconds=240,startSeconds=0,endSeconds=240,rampSeconds=5,startRate=1.5,midRate=(360-2.5*(1.5+2.4))/235,endRate=2.4},
{startMinute=360,endMinute=1080,seconds=120,startSeconds=240,endSeconds=360,rampSeconds=5,startRate=2.4,midRate=(720-2.5*4.8)/115,endRate=2.4},
{startMinute=1080,endMinute=1440,seconds=240,startSeconds=360,endSeconds=600,rampSeconds=5,startRate=2.4,midRate=(360-2.5*(2.4+1.5))/235,endRate=1.5}}}
for _,boundary in {240,360} do
 local center=Clock.MinuteAt(smooth,boundary)
 local left=(center-Clock.MinuteAt(smooth,boundary-.001))/.001
 local right=(Clock.MinuteAt(smooth,boundary+.001)-center)/.001
 assert(math.abs(left-right)<.001 and math.abs(left-2.4)<.001)
end
assert(Clock.MinuteAt(smooth,240)==360 and Clock.MinuteAt(smooth,360)==1080 and Clock.MinuteAt(smooth,600)==0)
assert(math.abs((1440-Clock.MinuteAt(smooth,599.999))/.001-Clock.MinuteAt(smooth,600.001)/.001)<.001)
local previous=0
for i=1,5999 do local current=Clock.MinuteAt(smooth,i*.1);assert(current>previous);previous=current end
assert(math.abs(Clock.VisualInterval()-.05)<.00001)
now=3900*10000+900;assert(Clock.Now()==360 and Clock.IsDay(360) and not Clock.IsDay(1080))
local light={ClockTime=99};local thread
local game={GetService=function(_,key)if key=="Lighting" then return light end return script.Parent end}
script.Parent.WaitForChild=function(self)return self end
local function require(_)return Clock end
local task={spawn=function(f)thread=coroutine.create(f);assert(coroutine.resume(thread))end,wait=function()coroutine.yield()end}
local Controller=(function()\n${read("src/client/world/DayNightController.luau")}\nend)()
Controller.Start();assert(light.ClockTime==6)
now+=900;assert(coroutine.resume(thread));assert(light.ClockTime==11)
Controller.Stop();now+=900;assert(coroutine.resume(thread));assert(light.ClockTime==11)
print("day/night: piecewise rates, midnight wrap, large epoch, disabled clock, local lifecycle PASS")
`;
await vm.loadstring(code,"day-night-runtime",true)();
}finally{vm.destroy()}
