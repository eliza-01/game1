"""Run the production monster adapter and shared timeline resolver under Lua doubles.
Only type annotations and the retreat module's unrelated Luau syntax are excluded.
Native animation / Studio Play acceptance is separate.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[2]

class RangedAttackTiming(unittest.TestCase):
    def test_adapter_authored_and_native_timing(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua CLI unavailable')
        adapter = (ROOT/'src/server/monster/MonsterAttackExecutor.luau').read_text(encoding='utf-8')
        adapter = re.sub(r': (any|number|Model|Random)(?=[,)])', '', adapter).replace('): number', ')')
        retreat = (ROOT/'src/server/monster/MonsterRangedRetreat.luau').read_text(encoding='utf-8')
        retreat = retreat[retreat.index('local Retreat = {}'):retreat.index('-- Freeze the away direction')]
        retreat = re.sub(r': (any|number|Model)(?=[,)])', '', retreat).replace('): number', ')').replace('): boolean', ')')
        timeline = (ROOT/'src/shared/combat/AttackTimelineConfig.luau').read_text(encoding='utf-8')
        timeline = re.sub(r': (any|number)(?=[,)])', '', timeline).replace('): any?', ')').replace('): any', ')')
        fixture = r'''
        table.freeze=function(t) return t end
        math.clamp=function(x,a,b) return math.max(a,math.min(b,x)) end
        local mods={}
        local folder={WaitForChild=function(self,name) return mods[name] or self end}; folder.Parent=folder
        script={Parent=folder}; game={GetService=function() return folder end}
        local realRequire=require; require=function(m) if type(m)=='table' then return m else return realRequire(m) end end
        mods.CharacterAttackCadence={}
        mods.AttackTimelineData={authored={duration=2,events={Hit={normalizedTime=.4}}}}
        mods.AttackTimelineConfig=(function()
        -- TIMELINE
        end)()
        mods.ActorAttackTiming=dofile('src/server/actor/ActorAttackTiming.luau')
        mods.MonsterRangedRetreat=(function()
        -- RETREAT
        return Retreat end)()
        local row, result, reads
        mods.AnimationSpeedScaling={ResolveForAnimation=function() return 100 end, RuleForAnimation=function() return nil end}
        mods.MonsterCombatState={SetState=function() end}
        mods.MonsterCombatPresentation={WeightedRow=function() return row end, AttackLength=function(agent,r)
            assert(r==row); reads=reads+1; if agent.loseLength and reads>1 then return nil end; return agent.nativeLength end}
        mods.MonsterSkillCast={TryBegin=function() return false end}
        mods.ActorAttackExecutor={Begin=function(a,t,r,p,timing,m,policy,cycle,ranged)
            assert(timing and r==row); result={p=p,timing=timing,cycle=cycle,ranged=ranged}; return true end}
        local adapter=(function()
        -- ADAPTER
        end)()
        local function run(kind,visual,clip,length,loseLength)
            local attrs={MonsterCombatType=kind,Game1MnpcVisualKind=visual}
            local a={model={GetAttribute=function(_,n) return attrs[n] end},poseBinding={IsReady=function() return true end},nextAttackAt=-1,nativeLength=length,loseLength=loseLength}
            row={clipId=clip,animationId='1'};result=nil;reads=0
            adapter.Begin(a,{}, {}, {})
            return result
        end
        local function near(a,b) assert(math.abs(a-b)<1e-8, tostring(a)..' ~= '..tostring(b)) end
        local r=run('ranged','Monster','authored');assert(r.ranged);near(r.p,125);near(r.cycle,2.03);near(r.timing.duration,1.63);near(r.timing.events.Hit.time,.64)
        r=run('melee','Monster','authored');assert(not r.ranged);near(r.p,100);near(r.timing.duration,r.cycle);near(r.timing.events.Hit.time,.8)
        r=run('ranged','NPC','native',2);assert(r.ranged);near(r.p,125);near(r.cycle,2.03);near(r.timing.duration,1.63);near(r.timing.events.Hit.time,.8);assert(reads==2)
        r=run('ranged','NPC','native',2,true);assert(r.ranged);near(r.p,100);near(r.cycle,r.timing.duration);near(r.timing.events.Hit.time,1)
        assert(run('ranged','Monster','missing')==nil)
        assert(run('ranged','NPC','missing',0)==nil)
        print('M736 authored ranged, melee, NPC fallback, lost length, absent timing PASS')
        '''
        with tempfile.TemporaryDirectory() as td:
            path=Path(td)/'test.lua'
            path.write_text(fixture.replace('-- TIMELINE',timeline).replace('-- RETREAT',retreat).replace('-- ADAPTER',adapter),encoding='utf-8')
            subprocess.run([lua,str(path)],cwd=ROOT,check=True,timeout=10)

if __name__ == '__main__': unittest.main()
