"""Fishing action bindings use the shared Sound Library registry."""
from services import sound_event_bindings as bindings

SECTIONS = (
    ('cast', 'Cast & float', (
        ('fishing_cast', 'Cast · fly animation'),
        ('fishing_land', 'Bobber lands in water'),
        ('fishing_wait', 'Start waiting (one-shot)'),
        ('fishing_tug', 'Bite / tug · control animation'),
    )),
    ('result', 'Pull & result', (
        ('fishing_pull', 'Pull · pull animation'),
        ('fishing_catch', 'Fish caught (committed)'),
        ('fishing_miss', 'Fish got away'),
        ('fishing_end', 'Finish · end animation'),
        ('fishing_stop', 'Stop fishing (manual)'),
    )),
)
ACTIONS = {event: label for _, _, rows in SECTIONS for event, label in rows}


def metadata():
    return [{'id': key, 'label': label, 'actions': [
        {'id': event, 'label': name, 'loop': False} for event, name in rows
    ]} for key, label, rows in SECTIONS]


def normalize(profile):
    return bindings.normalize(profile, ACTIONS)
