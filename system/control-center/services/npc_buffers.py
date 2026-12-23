"""NPC buffer profile authoring. Gameplay values remain in Skills."""
from .skill_balance import SHOP_BUFFS

EFFECTS = tuple(SHOP_BUFFS.values())

def validate(profile, identity):
    if not isinstance(profile, dict) or set(profile) != {'id','title','offers'} or profile['id'] != identity:
        raise ValueError('Invalid buffer profile')
    title = profile['title']
    if not isinstance(title,str) or not title.strip() or title != title.strip() or len(title)>80:
        raise ValueError('Buffer title must be 1–80 characters')
    offers=profile['offers']
    if not isinstance(offers,list) or not 1<=len(offers)<=len(EFFECTS):
        raise ValueError('Choose at least one buff')
    seen=set()
    for offer in offers:
        if not isinstance(offer,dict) or set(offer)!={'effect','price'}:
            raise ValueError('Invalid buff offer')
        effect,price=offer['effect'],offer['price']
        if effect not in EFFECTS or effect in seen or type(price) is not int or not 0<=price<=1000000:
            raise ValueError('Unique supported buff; price 0–1000000 gold')
        seen.add(effect)
    return profile
