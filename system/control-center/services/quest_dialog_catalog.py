"""Authoring access to the same role catalog mounted by Rojo."""
import json
import math
import os
from pathlib import Path
import tempfile
from threading import RLock
from localization.catalog import read_catalog
from services.mnpc_capture_bridge import request_studio


class QuestDialogCatalog:
    def __init__(self, root: Path, localization=None):
        self.root = root
        self.path = root / 'assets/manifests/quest-dialogs.model.json'
        self.lock = RLock()
        self.localization = localization or (lambda: read_catalog(root))

    def read(self):
        with self.lock:
            model = json.loads(self.path.read_text(encoding='utf-8'))
            data = json.loads(model['properties']['Value'])
            if model['className'] != 'StringValue' or data['schemaVersion'] != 2:
                raise ValueError('Unsupported quest catalog')
            return data

    def snapshot(self):
        return {**self.read(), 'texts': self.localization()['groups']['quests']}

    def save_destination(self, payload):
        return self._save(payload, 'destination', self._point(payload['destination'], optional=True))

    @staticmethod
    def _point(point, *, optional=False):
        if optional and point == []:
            return point
        if not isinstance(point, list) or len(point) != 3 or any(
            type(value) not in (int, float) or not math.isfinite(value) or abs(value) > 100_000
            for value in point
        ):
            raise ValueError('Enter three valid world coordinates.')
        return point

    def open_route(self, quest_id):
        data = self.read()
        quest = data['quests'][quest_id]
        result = request_studio(
            {'quest': quest_id, 'revision': data['revision'], 'points': (quest.get('route') or {}).get('points', [])},
            command_name='quest-route-open', result_path='/quest-route-open-result',
            identity_keys=('quest', 'revision'), result_key='opened', timeout_seconds=12)
        if result is not True:
            raise ValueError('Studio did not open the quest route editor')
        return {'opened': True}

    def save_route(self, payload):
        points, path = payload['points'], payload['path']
        if points == [] and path == []:
            return self._save(payload, 'route', None)
        for values, limit in ((points, 96), (path, 672)):
            if not isinstance(values, list) or not 2 <= len(values) <= limit:
                raise ValueError('Invalid quest route point count')
            for point in values:
                self._point(point)
            if any(math.dist(a, b) < 0.001 for a, b in zip(values, values[1:])):
                raise ValueError('Adjacent route points must be distinct')
        if any(math.dist(a, b) > 1 for a, b in ((points[0], path[0]), (points[-1], path[-1]))):
            raise ValueError('Baked route endpoints do not match the authored points')
        return self._save(payload, 'route', {'points': points, 'path': path})

    def _save(self, payload, field, value):
        with self.lock:
            data = self.read()
            if payload['revision'] != data['revision']:
                raise ValueError('Catalog changed. Reload before saving.')
            quest = data['quests'][payload['quest']]
            if quest.get(field) == value:
                return self.snapshot()
            if value is None:
                quest.pop(field, None)
            else:
                quest[field] = value
            data['revision'] += 1
            model = {'className': 'StringValue', 'properties': {
                'Value': json.dumps(data, ensure_ascii=False, separators=(',', ':'), allow_nan=False)
            }}
            with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', newline='\n',
                                             dir=self.path.parent, delete=False) as handle:
                temporary = Path(handle.name)
                try:
                    json.dump(model, handle, ensure_ascii=False, indent=2)
                    handle.write('\n')
                    handle.close()
                    os.replace(temporary, self.path)
                finally:
                    handle.close()
                    temporary.unlink(missing_ok=True)
            return self.snapshot()
