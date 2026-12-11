"""Authoring-only grants. A receipt is positive evidence from Open Cloud, not a live ACL read."""
from __future__ import annotations

import time
from sqlite_connection import connect
import opencloud_assets as cloud

BATCH = 50
MAX_BATCHES = 20  # bounded explicit UI action; remaining IDs stay unverified


def numeric_id(value):
    value = str(value).strip()
    if not value.isascii() or not value.isdigit() or not 0 < int(value) < 2**63:
        raise ValueError('Expected positive numeric Roblox ID')
    return str(int(value))


def collect_audio_ids(value, target):
    """Collect only exported audio variant IDs, not animation/map/owner IDs."""
    if isinstance(value, dict):
        if 'assetId' in value and 'volume' in value and 'duration' in value:
            target.add(numeric_id(value['assetId']))
        for child in value.values():
            collect_audio_ids(child, target)
    elif isinstance(value, list):
        for child in value:
            collect_audio_ids(child, target)


class AssetPermissions:
    def __init__(self, store):
        self.store = store
        with store.lock, connect(store.db) as c:
            c.executescript('''
                CREATE TABLE IF NOT EXISTS asset_permission_settings (
                    singleton INTEGER PRIMARY KEY CHECK(singleton=1), universe TEXT NOT NULL, automatic INTEGER NOT NULL);
                CREATE TABLE IF NOT EXISTS asset_permission_receipts (
                    universe TEXT NOT NULL, asset TEXT NOT NULL, state TEXT NOT NULL,
                    detail TEXT NOT NULL, updated REAL NOT NULL, PRIMARY KEY(universe,asset));
            ''')

    def settings(self):
        with connect(self.store.db) as c:
            row = c.execute('SELECT universe,automatic FROM asset_permission_settings WHERE singleton=1').fetchone()
        return {'universe': row['universe'] if row else '', 'automatic': bool(row['automatic']) if row else False}

    def save(self, data):
        if not isinstance(data, dict) or set(data) != {'universe','automatic'} or type(data['automatic']) is not bool:
            raise ValueError('Universe ID and automatic grant setting required')
        universe = numeric_id(data['universe'])
        with self.store.publication_lock, self.store.lock, connect(self.store.db) as c:
            c.execute('INSERT OR REPLACE INTO asset_permission_settings VALUES (1,?,?)',(universe,int(data['automatic'])))
        return self.settings()

    def receipts(self, universe):
        with connect(self.store.db) as c:
            return {r['asset']: {'state':r['state'],'detail':r['detail'],'updated':r['updated']}
                    for r in c.execute('SELECT * FROM asset_permission_receipts WHERE universe=?',(universe,))}

    @staticmethod
    def catalog_ids(items):
        # Includes approved fallbacks while replacements are still pending.
        from services.sound_timelines import effective_publication
        from services.sound_catalog import publication_approved
        return {numeric_id(r['asset_id']) for r in map(effective_publication, items) if publication_approved(r)}

    def snapshot(self, items):
        settings = self.settings()
        ids = self.catalog_ids(items)
        records = self.receipts(settings['universe'])
        entries = {i: records.get(i,{'state':'unverified','detail':'','updated':None}) for i in sorted(ids)}
        return {**settings, 'entries':entries, 'total':len(ids),
                'confirmed':sum(r['state']=='granted' for r in entries.values())}

    def _record(self, universe, values):
        with self.store.lock, connect(self.store.db) as c:
            c.executemany('INSERT OR REPLACE INTO asset_permission_receipts VALUES (?,?,?,?,?)',
                          [(universe, asset, state, detail, time.time()) for asset,(state,detail) in values.items()])

    def grant(self, ids, credentials, *, expected_universe, automatic=False):
        """One serialized grant sequence; partial results persisted, no inferred success."""
        with self.store.publication_lock:
            settings = self.settings(); universe = settings['universe']
            if not universe or universe != expected_universe:
                raise ValueError('Save and confirm the current target Universe ID first')
            if automatic and not settings['automatic']:
                return
            if not str(credentials.get('apiKey') or '').strip():
                raise ValueError('Configure Open Cloud with asset-permissions:write')
            known = self.receipts(universe)
            pending = sorted({numeric_id(i) for i in ids} - {i for i,r in known.items() if r['state']=='granted'},key=int)
            for start in range(0,min(len(pending), BATCH*MAX_BATCHES),BATCH):
                batch=pending[start:start+BATCH]
                try:
                    response=cloud.grant_universe_use(universe,batch,api_key=credentials['apiKey'])
                    successes_raw=response.get('successAssetIds')
                    errors_raw=response.get('errors')
                    if (successes_raw is not None and not isinstance(successes_raw,list) or
                            errors_raw is not None and not isinstance(errors_raw,list) or
                            any(not isinstance(e,dict) for e in (errors_raw or []))):
                        raise ValueError('Malformed Roblox permission response')
                    successes={numeric_id(i) for i in (successes_raw or [])}
                    errors={numeric_id(e['assetId']):str(e.get('code') or 'UnknownError') for e in (errors_raw or [])}
                    values={i: ('granted','') if i in successes and i not in errors else
                            ('failed',errors[i]) if i in errors else ('unverified','No per-asset confirmation returned') for i in batch}
                except (cloud.OpenCloudAssetError, ValueError, TypeError, KeyError) as exc:
                    self._record(universe,{i:('unverified',str(exc).replace(str(credentials['apiKey']),'[redacted]')[:500]) for i in batch})
                    break  # Transport or auth failure: do not hammer remaining batches.
                self._record(universe,values)

    def require_runtime(self, ids):
        if not ids: return {'universe':self.settings()['universe'],'confirmed':0}
        universe=self.settings()['universe']
        if not universe:
            raise ValueError('Audio permissions: set Universe ID in Sounds → Library → Experience access')
        records=self.receipts(universe)
        missing=sorted(i for i in ids if records.get(i,{}).get('state')!='granted')
        if missing:
            raise ValueError(f'Audio permissions: {len(missing)} unconfirmed Audio ID(s) for Universe {universe}. '
                             'Sounds → Library → Grant unverified access. IDs: '+', '.join(missing[:12]))
        return {'universe':universe,'confirmed':len(ids)}
