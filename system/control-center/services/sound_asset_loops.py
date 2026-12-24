"""Ambient loops attached to explicitly supported environment asset families."""
import math
from services import sound_event_bindings as bindings
ACTIONS = {'torch_burn_loop': 'Torch flame'}
LOOPS = frozenset(ACTIONS)

def metadata():
    return [{'id': 'torches', 'label': 'Torches · ground_torch_XX / wall_torch_XX only',
             'actions': [{'id': event, 'label': label, 'loop': True, 'distance': True}
                         for event, label in ACTIONS.items()]}]

def normalize(profile):
    if not isinstance(profile, dict) or profile.keys() - ACTIONS.keys():
        raise ValueError('Invalid environment asset sound actions')
    result = {}
    for event, slot in profile.items():
        if not isinstance(slot, dict):
            raise ValueError('Expected environment asset loop binding')
        base = bindings.normalize({event: {k: v for k, v in slot.items() if k != 'distance'}}, ACTIONS)[event]
        if 'distance' in slot:
            distance = slot['distance']
            if type(distance) not in (int, float) or not math.isfinite(distance) or not 1 <= distance <= 300:
                raise ValueError('Torch distance must be 1..300 studs')
            base['distance'] = distance
        result[event] = base
    return result

def compile_cues(profile, groups, cues, warnings):
    resolved = bindings.compile_cues(profile, groups, cues, warnings, namespace='asset-loop', loops=LOOPS)
    for event, cue_id in resolved.items():
        if 'distance' in profile[event]:
            for variant in cues[cue_id]['variants']:
                variant['distance'] = profile[event]['distance']
    return resolved
