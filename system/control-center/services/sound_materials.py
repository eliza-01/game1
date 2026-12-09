"""M799: two independent run-footstep binding banks, sharing Sound Library groups."""

SOURCES = ('terrain', 'assets')
FAMILIES = ('earth', 'grass', 'snow', 'stone', 'sand', 'metal', 'wood')


def normalize(raw):
    if not isinstance(raw, dict) or set(raw) - set(SOURCES):
        raise ValueError('Unknown contact surface source')
    result = {}
    for source, rows in raw.items():
        if not isinstance(rows, dict) or set(rows) - set(FAMILIES):
            raise ValueError('Unknown contact material family')
        if any(not isinstance(group, str) for group in rows.values()):
            raise ValueError('Invalid contact sound group')
        bound = {family: group for family, group in rows.items() if group}
        if bound:
            result[source] = bound
    return result


def compile_bindings(raw, cue):
    result = {}
    for source, rows in normalize(raw).items():
        for family, group in rows.items():
            ref = cue(group, 'step', f'{source} {family} run')
            if ref:
                result.setdefault(source, {})[family] = ref
    return result


def references(raw):
    return {group for rows in normalize(raw).values() for group in rows.values()}
