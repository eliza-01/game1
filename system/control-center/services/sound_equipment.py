"""Equipment cue binding contract; hands is absence of equipment."""
from weapon_store import WEAPON_TYPES

EVENTS = ("equip", "unequip")
TYPES = tuple(WEAPON_TYPES)


def normalize(raw):
    if not isinstance(raw, dict) or set(raw) - set(EVENTS):
        raise ValueError("Invalid equipment event bindings")
    result = {}
    for event, rows in raw.items():
        if not isinstance(rows, dict) or set(rows) - set(TYPES) or any(not isinstance(v, str) for v in rows.values()):
            raise ValueError("Invalid equipment weapon bindings: " + event)
        bound = {kind: group for kind, group in rows.items() if group}
        if bound: result[event] = bound
    return result


def entries(raw):
    for event, rows in normalize(raw).items():
        for kind, group in rows.items():
            yield event, kind, group


def compile_bindings(raw, cue):
    result = {}
    for event, kind, group in entries(raw):
        ref = cue(group, event, event.title() + " " + kind)
        if ref: result.setdefault(event, {})[kind] = ref
    return result
