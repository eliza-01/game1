"""HTTP GET dispatch. Does not know HTTP transports or persistence implementations."""
from . import read_catalog, read_world, real_estate, kanban, mechanics, balance, sounds, items, quest_dialogs, skills


def dispatch(parsed, sources, info):
    response = skills.read(parsed, sources)
    if response is not None:
        return response
    response = quest_dialogs.read(parsed.path, sources)
    if response is not None:
        return response
    response = items.read(parsed, sources)
    if response is not None:
        return response
    response = sounds.read(parsed, sources)
    if response is not None:
        return response
    response = balance.read(parsed.path, sources)
    if response is not None:
        return response
    response = mechanics.route(parsed)
    if response is not None:
        return response
    response = kanban.read(parsed.path, sources)
    if response is not None:
        return response
    response = real_estate.read(parsed, sources)
    if response is not None:
        return response
    response = read_world.route(parsed, sources, info)
    if response is not None:
        return response
    response = read_catalog.route(parsed, sources, sources["publication_config"])
    if response is not None:
        return response
    return 404, {"error": "not found"}
