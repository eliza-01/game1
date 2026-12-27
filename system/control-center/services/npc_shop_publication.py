"""One release contract for authored multisell recipes and published item templates."""
import json

from .shop_exchange_contract import issue, ownership, quantity
from .registered_item_projection import REGISTERED_SCHEMA


def _assigned_bindings(data, reachable_roles=None):
    shops = data.get('shops') or {}
    active, missing = set(), []
    roles = set(data.get('roles', {})) if reachable_roles is None else reachable_roles
    for role_id in sorted(roles):
        role = data.get('roles', {}).get(role_id, {})
        shop_id = role.get('shopId')
        if not shop_id: continue
        if isinstance(shop_id, str) and shop_id in shops:
            active.add(shop_id)
        else:
            missing.append({'roleId': role_id, 'shopId': shop_id if isinstance(shop_id, str) else '',
                            'code': 'missing_shop'})
    return active, missing


def _recipe_issues(shop_id, shop, active_items, retired, missing_code):
    issues = []
    for page in shop.get('pages', []):
        for recipe in page.get('recipes', []):
            ingredients = recipe.get('ingredients')
            refs = [('product', recipe.get('product'))]
            if isinstance(ingredients, list) and ingredients:
                refs.extend((f'ingredients[{index}]', item) for index, item in enumerate(ingredients, 1))
            else:
                refs.append(('ingredients', None))
            totals = {}
            for field, item in refs:
                slug = item.get('slug') if isinstance(item, dict) else None
                if isinstance(slug, str) and slug in active_items:
                    code = issue(active_items[slug])
                    if not code and not quantity(item.get('count')):
                        code = 'invalid_quantity'
                    if not code and field.startswith('ingredients['):
                        totals[slug] = totals.get(slug, 0) + item['count']
                        if not quantity(totals[slug]):
                            code = 'invalid_quantity'
                    if not code:
                        continue
                elif isinstance(slug, str) and slug:
                    code = 'retired' if slug in retired else missing_code
                else:
                    code = 'missing_reference'
                issues.append({'shopId': shop_id, 'pageId': page['id'], 'recipeId': recipe['id'],
                               'field': field, 'slug': slug if isinstance(slug, str) else '', 'code': code})
            if recipe.get('stock') is not None:
                issues.append({'shopId': shop_id, 'pageId': page['id'], 'recipeId': recipe['id'],
                               'field': 'stock', 'slug': '', 'code': 'stock_unsupported'})
    return issues


def publication_view(data, item_snapshot, *, reachable_roles=None):
    active_items = {item['slug']: item for item in item_snapshot['items'] if not item.get('retired')}
    registered = item_snapshot.get('schemaVersion') == REGISTERED_SCHEMA
    retired = {item['slug'] for item in item_snapshot['items'] if item.get('retired')}
    active, missing = _assigned_bindings(data, reachable_roles)
    return {
        'available': True,
        'itemRevision': item_snapshot['revision'],
        'catalogMode': 'registered' if registered else 'legacy_published',
        'items': [{'slug': slug, 'name': item['name'], 'kind': item.get('kind'), 'subtype': item.get('subtype'),
                   'ownership': ownership(item), 'iconKey': item.get('iconKey','')}
                  for slug, item in active_items.items()],
        'retiredSlugs': sorted(retired),
        'bindingIssues': missing,
        'shops': {key: {'active': key in active, 'issues': _recipe_issues(key, shop, active_items, retired,
                                                               'not_registered' if registered else 'not_published')}
                  for key, shop in (data.get('shops') or {}).items()},
    }


def catalog_wire_json(catalog):
    """ASCII JSON survives Roblox XML byte escaping and Python XML round trips."""
    return json.dumps(catalog, ensure_ascii=True, separators=(',', ':'), allow_nan=False)


def _saved_catalog_value(tree):
    node = tree.getroot()
    for name in ('ServerScriptService', 'Game1Server', 'QuestDialogData'):
        children = [item for item in node.findall('Item')
                    if (item.findtext('./Properties/string[@name="Name"]') or item.get('class')) == name]
        if len(children) != 1:
            raise ValueError(f'Runtime NPC catalog: missing or duplicate {name}; sync Rojo and save the authoring Place XML')
        node = children[0]
    values = node.findall('./Properties/string[@name="Value"]')
    if node.get('class') != 'StringValue' or len(values) != 1:
        raise ValueError('Runtime NPC catalog: QuestDialogData must be a StringValue; sync Rojo and save the authoring Place XML')
    return values[0]


def _verify_saved_catalog(tree, authored):
    value = _saved_catalog_value(tree)
    raw = value.text or ''
    try:
        saved = json.loads(raw)
    except ValueError as exc:
        raise ValueError('Runtime NPC catalog: invalid QuestDialogData; sync Rojo and save the authoring Place XML') from exc
    if saved != authored:
        # Studio's legacy XML string writer can escape each UTF-8 byte as a
        # separate numeric entity. ElementTree then exposes Latin-1 codepoints.
        # Decode the *entire* wire value and require exact catalog equality;
        # never ignore text fields, revisions, or genuinely different data.
        try:
            decoded = json.loads(raw.encode('latin-1').decode('utf-8'))
        except (UnicodeError, ValueError):
            decoded = None
        if decoded != authored:
            raise ValueError('Runtime NPC catalog is stale (QuestDialogData); sync Rojo and save the authoring Place XML')
    # The compiler serializes this detached tree with ElementTree. Write an
    # unambiguous ASCII wire value so a legacy byte-escaped source cannot
    # become mojibake in the compiled Runtime. The authoring XML is untouched.
    value.text = catalog_wire_json(authored)


def validate_runtime(tree, authored, items, *, reachable_roles=None):
    """Only player-reachable shops gate Runtime Build, never editor saves."""
    view = publication_view(authored, items, reachable_roles=reachable_roles)
    blockers = [f"role {issue['roleId']}: shop {issue['shopId'] or '(none)'} missing"
                for issue in view['bindingIssues']]
    for shop in view['shops'].values():
        if not shop['active']:
            continue
        for issue in shop['issues']:
            path = '/'.join(issue[key] for key in ('shopId', 'pageId', 'recipeId', 'field'))
            reason = {'retired': 'retired', 'not_published': 'not published', 'not_registered': 'not a registered inventory item', 'missing_reference': 'missing item',
                      'shop_item_protected': 'item is not ordinary inventory stock',
                      'invalid_quantity': 'quantity must be 1..1000000, including combined ingredients',
                      'stock_unsupported': 'limited stock is not supported',
                      'currency_pending': 'wallet references cannot enter inventory exchanges'}[issue['code']]
            blockers.append(f"{path}: {issue['slug'] or '(none)'} ({reason})")
    if blockers:
        summary = '; '.join(blockers[:8])
        if len(blockers) > 8:
            summary += f'; +{len(blockers) - 8} more'
        raise ValueError('Runtime NPC shops blocked: ' + summary
                         + '. Register the item in Items or fix the recipe in NPC Interactions → Shop.')
    _verify_saved_catalog(tree, authored)
