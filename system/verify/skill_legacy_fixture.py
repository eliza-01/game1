"""Create the real pre-v11 shape for explicit historical restore tests."""
from copy import deepcopy
def legacy_skills(rows):
    result=deepcopy(rows)
    for row in result:
        if row['effect'] in ('poison','bleed','slow','root','stun','silence'):
            row['cooldown']=row['duration']+2
        if row['effect'] in ('poison','bleed'):
            row['tick']=1/row.pop('ticksPerSecond')
            row.pop('damagePct')
            row['power']=15
        else:
            row['tick']=0
    return result
