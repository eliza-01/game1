"""Typed world action bindings to existing Sound Library groups."""
from services import sound_event_bindings as bindings


SECTIONS = (
    ('doors-locks', 'Двери и замки', (
        ('door_open', 'Открыть дверь'), ('door_close', 'Закрыть дверь'),
        ('lock', 'Закрыть замок'), ('unlock', 'Открыть замок'),
    )),
    ('shutters', 'Ставни', (
        ('shutter_open', 'Открыть ставню'), ('shutter_close', 'Закрыть ставню'),
    )),
    ('chests', 'Сундуки', (
        ('chest_open', 'Открыть сундук'), ('chest_close', 'Закрыть сундук'),
    )),
    ('fires-cooking', 'Огонь и готовка', (
        ('fire_ignite', 'Разжечь огонь'), ('fire_extinguish', 'Огонь погас'),
        ('fire_crackle_loop', 'Треск огня'),
        ('pot_place', 'Поставить котёл'), ('pot_remove', 'Убрать котёл'),
        ('cook_start', 'Начать готовку'), ('cook_boil_loop', 'Кипение'),
        ('cook_ready', 'Блюдо готово'), ('meal_collect', 'Забрать блюдо'),
    )),
)
LOOPS = frozenset(('fire_crackle_loop', 'cook_boil_loop'))
ACTIONS = {event: label for _, _, rows in SECTIONS for event, label in rows}


def metadata():
    return [{'id': key, 'label': label, 'actions': [
        {'id': event, 'label': name, 'loop': event in LOOPS} for event, name in rows
    ]} for key, label, rows in SECTIONS]


def normalize(profile):
    return bindings.normalize(profile, ACTIONS)
