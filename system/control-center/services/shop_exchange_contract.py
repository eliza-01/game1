"""NPC exchange policy; backend and authoring share this, runtime mirrors its ownership matrix."""

def ownership(item):
    if not item or item.get('retired') or item.get('retired_at') is not None:
        return None
    if item.get('market_protected') or item.get('marketProtected'):
        return None
    kind, subtype = item.get('kind'), item.get('subtype')
    if kind == 'material' and subtype in ('raw', 'processed', 'component'):
        return 'stack'
    if kind == 'currency' and subtype == 'stack':
        return 'stack'
    if kind in ('tool', 'weapon', 'armor') and subtype == 'equipment':
        return 'instance'
    return None


def quantity(value):
    return type(value) is int and 1 <= value <= 1_000_000


def issue(item):
    if item and item.get('kind') == 'currency' and item.get('subtype') == 'wallet':
        return 'currency_pending'
    return None if ownership(item) else 'shop_item_protected'
