"""Transport-neutral commands for authenticated game servers."""

from services.economy_inventory import Rejected
from services.economy_purchase_quests import PurchaseQuests

PREFIX = '/api/economy/runtime/'


def dispatch(path, payload, inventory):
    if not isinstance(payload, dict):
        raise ValueError('invalid request')
    action = path.removeprefix(PREFIX)
    if action == 'inventory':
        if set(payload) != {'characterId', 'accountId'}:
            raise ValueError('invalid inventory request')
        try:
            return 200, inventory.snapshot(payload['characterId'], payload['accountId'])
        except Rejected:
            return 403, {'error': 'owner_mismatch'}
    if action == 'purchase-quest-budget':
        if set(payload) != {'owner', 'questId', 'shopId', 'targetNpcId', 'target', 'history'}:
            raise ValueError('invalid quest budget request')
        try:
            return 200, PurchaseQuests(inventory).budget(_owner(payload['owner']), payload['questId'],
                payload['shopId'], payload['targetNpcId'], _items(payload['target']), payload['history'])
        except Rejected:
            return 403, {'error': 'owner_mismatch'}
    if action in ('purchase-quest-accept', 'purchase-quest-complete'):
        accept = action.endswith('-accept')
        expected = {'owner', 'questId', 'shopId', 'targetNpcId'} | ({'materials'} if accept else set())
        if set(payload) != expected:
            raise ValueError('invalid quest request')
        try:
            return 200, PurchaseQuests(inventory).advance(
                _owner(payload['owner']), payload['questId'], payload['shopId'], payload['targetNpcId'],
                _items(payload['materials']) if accept else None)
        except Rejected:
            return 403, {'error': 'owner_mismatch'}
    common = {'operationId', 'source'}
    operation = (payload.get('operationId'), payload.get('source'))
    if action == 'adjust' and set(payload) == common | {'owner', 'take', 'give'}:
        result = inventory.adjust(*operation, *_owner(payload['owner']),
                                  _items(payload['take']), _items(payload['give']))
    elif action == 'exchange' and set(payload) == common | {'first', 'second', 'firstOffer', 'secondOffer'}:
        result = inventory.exchange(*operation, _owner(payload['first']), _owner(payload['second']),
                                    _items(payload['firstOffer']), _items(payload['secondOffer']))
    elif action == 'transfer-instance' and set(payload) == common | {'sender', 'recipient', 'instanceId'}:
        result = inventory.transfer_instance(*operation, _owner(payload['sender']),
                                             _owner(payload['recipient']), payload['instanceId'])
    else:
        return 404, {'error': 'unknown economy operation or invalid fields'}
    return 200, result


def _owner(value):
    if not isinstance(value, dict) or set(value) != {'characterId', 'accountId'}:
        raise ValueError('invalid owner')
    return value['characterId'], value['accountId']


def _items(value):
    if not isinstance(value, list) or len(value) > 100:
        raise ValueError('invalid item list')
    result = {}
    for row in value:
        if (not isinstance(row, dict) or set(row) != {'itemId', 'quantity'}
                or type(row['itemId']) is not int or row['itemId'] in result):
            raise ValueError('invalid or duplicate item')
        result[row['itemId']] = row['quantity']
    return result
