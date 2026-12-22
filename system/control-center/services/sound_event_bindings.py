"""Sparse sound bindings to existing Sound Library groups and variants."""
import math

from services.sound_timelines import runtime_variants


def normalize(profile, actions):
    if not isinstance(profile, dict) or profile.keys() - actions.keys():
        raise ValueError('Invalid sound event actions')
    bindings = {}
    for event, slot in profile.items():
        if not isinstance(slot, dict) or 'group' not in slot or slot.keys() - {'group', 'variant', 'volume'}:
            raise ValueError(f'{event}: expected a Sound Library group')
        group = slot['group']
        if not isinstance(group, str) or not group or len(group) > 256:
            raise ValueError(f'{event}: invalid Sound Library group')
        normalized = {'group': group}
        if 'variant' in slot:
            variant = slot['variant']
            if type(variant) is not int or variant <= 0 or variant >= 2**53:
                raise ValueError(f'{event}: invalid Sound Library variant')
            normalized['variant'] = variant
        if 'volume' in slot:
            volume = slot['volume']
            if type(volume) not in (int, float) or not 0 <= volume <= 1 or not math.isfinite(volume):
                raise ValueError(f'{event}: volume must be between 0 and 1')
            if volume != 1:
                normalized['volume'] = volume
        bindings[event] = normalized
    return bindings


def candidates(groups, slot):
    rows = groups.get(slot['group'], ())
    return [row for row in rows if 'variant' not in slot or row['id'] == slot['variant']]


def check_choices(bindings, previous, groups):
    for event, slot in bindings.items():
        if candidates(groups, slot):
            continue
        old = previous.get(event, {})
        if (old.get('group'), old.get('variant')) != (slot['group'], slot.get('variant')):
            raise ValueError(f'{event}: choose an existing Sound Library group and variant')


def compile_cues(bindings, groups, cues, warnings, *, namespace, loops=()):
    resolved = {}
    for event, slot in bindings.items():
        if slot.get('volume') == 0:
            continue
        selected = candidates(groups, slot)
        variants = runtime_variants(selected, gain=slot.get('volume', 1), fixed_pitch=event in loops)
        if not variants:
            reason = 'no approved sound' if selected else 'selected group or variant missing'
            warnings.append(f'{event}: {reason}')
            continue
        cue_id = f'{namespace}|{event}'
        cues[cue_id] = {'group': slot['group'], 'event': event, 'variants': variants}
        resolved[event] = cue_id
    return resolved
