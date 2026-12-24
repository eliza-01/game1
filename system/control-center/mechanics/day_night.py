"""Canonical piecewise day clock. Gaps use the fallback rate; overlaps are invalid."""
import json, math
from pathlib import Path
from threading import RLock
from .settings import _atomic
from .enchant import _projection_atomic

ROOT=Path(__file__).resolve().parents[3]
SOURCE="config/mechanics/day-night.json"
OUTPUT="src/shared/world/DayNightData.luau"
MAX_PERIODS=48
LOCK=RLock()

def integer(value,lo,hi,label):
    if type(value) is not int or not lo<=value<=hi:
        raise ValueError(f"{label}: expected integer {lo}..{hi}")
    return value

def validate(data):
    if not isinstance(data,dict) or set(data)!={"schemaVersion","enabled","fallbackDaySeconds","periods","transitionSeconds","visualUpdateHz"} or type(data["schemaVersion"]) is not int or data["schemaVersion"]!=1 or type(data["enabled"]) is not bool:
        raise ValueError("Invalid day/night settings")
    integer(data["fallbackDaySeconds"],60,86400,"Fallback day seconds")
    transition=data["transitionSeconds"]
    if type(transition) not in (int,float) or not math.isfinite(transition) or not 0<=transition<=60:
        raise ValueError("Transition: expected 0..60 seconds")
    integer(data["visualUpdateHz"],4,30,"Lighting update Hz")
    periods=data["periods"]
    if not isinstance(periods,list) or len(periods)>MAX_PERIODS:
        raise ValueError("Maximum 48 periods")
    pieces=[]
    for i,p in enumerate(periods,1):
        if not isinstance(p,dict) or set(p)!={"startMinute","endMinute","durationSeconds"}:
            raise ValueError(f"Period {i}: invalid fields")
        begin=integer(p["startMinute"],0,1439,f"Period {i} start")
        end=integer(p["endMinute"],0,1440,f"Period {i} end")
        duration=integer(p["durationSeconds"],6,86400,f"Period {i} duration")
        span=(end-begin)%1440 if end!=1440 else end-begin
        if span<=0:raise ValueError(f"Period {i}: start and end must differ")
        end_unwrapped=begin+span
        pieces.append((begin,min(end_unwrapped,1440),duration,span,i))
        if end_unwrapped>1440:pieces.append((0,end_unwrapped-1440,duration,span,i))
    pieces.sort()
    cursor=0
    for start,end,*_ in pieces:
        if start<cursor:raise ValueError("Periods overlap")
        cursor=end
    return data

def compile_schedule(data):
    validate(data)
    rows=[]
    for i,p in enumerate(data["periods"]):
        start,end,duration=p["startMinute"],p["endMinute"],p["durationSeconds"]
        span=(end-start)%1440 if end!=1440 else end-start
        finish=start+span
        rows.append((start,min(finish,1440),duration/span,i))
        if finish>1440:rows.append((0,finish-1440,duration/span,i))
    rows.sort()
    cursor=0;elapsed=0;segments=[]
    def add(a,b,rate,period):
        nonlocal elapsed
        if b<=a:return
        seconds=(b-a)*rate
        segments.append(dict(startMinute=a,endMinute=b,seconds=seconds,startSeconds=elapsed,endSeconds=elapsed+seconds,period=period))
        elapsed+=seconds
    for start,end,rate,period in rows:
        add(cursor,start,data["fallbackDaySeconds"]/1440,-1)
        add(start,end,rate,period);cursor=end
    add(cursor,1440,data["fallbackDaySeconds"]/1440,-1)
    # Match the speed at every boundary, including the midnight wrap.
    # A short smooth velocity ramp at each edge is compensated by the
    # plateau rate, preserving the exact authored elapsed time and endpoints.
    rates=[(r["endMinute"]-r["startMinute"])/r["seconds"] for r in segments]
    def harmonic(a,b):return 2*a*b/(a+b)
    for i,r in enumerate(segments):
        rate=rates[i]
        window=min(data["transitionSeconds"],r["seconds"]*.25)
        left=harmonic(rates[i-1],rate)
        right=harmonic(rate,rates[(i+1)%len(rates)])
        mid=(rate*r["seconds"]-.5*window*(left+right))/(r["seconds"]-window)
        r.update(rampSeconds=window,startRate=left,midRate=mid,endRate=right)
    return dict(enabled=data["enabled"],cycleSeconds=elapsed,segments=segments,visualUpdateHz=data["visualUpdateHz"])

def load(root=ROOT):
    return validate(json.loads((Path(root)/SOURCE).read_text(encoding="utf-8")))

def compiled(data):
    encoded=json.dumps(compile_schedule(data),separators=(",",":"),sort_keys=True)
    return '-- Generated from '+SOURCE+'. Edit Mechanics / Day & Night.\nreturn game:GetService("HttpService"):JSONDecode([=['+encoded+']=])\n'

def export(root=ROOT):
    root=Path(root);_projection_atomic(root,OUTPUT,compiled(load(root)))

def verify(root=ROOT):
    root=Path(root)
    if (root/OUTPUT).read_text(encoding="utf-8")!=compiled(load(root)):raise ValueError("Day/night projection stale")

def snapshot(root=ROOT):
    data=load(root)
    return dict(settings=data,schedule=compile_schedule(data))

def save(values,expected,root=ROOT):
    root=Path(root)
    with LOCK:
        previous=load(root)
        if previous!=validate(expected):raise ValueError("Day/night settings changed elsewhere; refresh before saving")
        values=validate(values)
        old=(root/OUTPUT).read_text(encoding="utf-8")
        try:
            _atomic(root/SOURCE,json.dumps(values,indent=2)+"\n")
            _projection_atomic(root,OUTPUT,compiled(values))
        except BaseException:
            _atomic(root/SOURCE,json.dumps(previous,indent=2)+"\n")
            _projection_atomic(root,OUTPUT,old)
            raise
        return snapshot(root)

ITEMS=[dict(id="day-night",title="Day & Night",kind="World time",group="Day & Night",scope="shared",
    summary="Independent real-time durations for game-clock intervals, including midnight. Uncovered hours use the fallback speed.",
    sockets=[],sections=[dict(title="Clock",lines=["One epoch-based clock for all players and servers with the same schedule. No repeating network messages."])],
    sources=["day-night-settings","day-night-clock","day-night-controller"])]
