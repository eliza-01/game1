"""Place Registry use cases: catalog → Studio scan → immutable revision → explicit repair/sync.

Must not access unrelated domains or auto-run repair during inventory. Studio
mutation is always a separate operation validated against an earlier scan token.
"""
from __future__ import annotations

from .catalog import build_catalog, validate_report
from .journal import PlaceOperationJournal
from threading import RLock


class LocationPlaceRegistry:
    def __init__(self, location_assets, revisions, studio_bridge):
        self.assets = location_assets
        self.revisions = revisions
        self.studio = studio_bridge
        self._last_scan = None
        self.studio_mutation_counter = 0  # Increment on explicit Studio writes; read-only Scan does not.
        self.journal = PlaceOperationJournal(self.revisions.path)
        self._lock = RLock()

    def revisions_page(self, limit=20):
        return self.revisions.page(limit)

    def revision(self, revision_id):
        return self.revisions.get(revision_id)

    def diff(self, before, after):
        return self.revisions.diff(before, after)

    def action_journal(self, limit=40):
        return self.journal.page(limit)

    def operate(self, phase, *, scan_token='', keys=None, action_id=None, approval_token=''):
        # Serialized Studio operations prevent a second request from stealing
        # the one-shot Studio Bridge or racing a different scan token.
        with self._lock:
            return self._operate(phase, scan_token=scan_token, keys=keys, action_id=action_id, approval_token=approval_token)

    def _operate(self, phase, *, scan_token='', keys=None, action_id=None, approval_token=''):
        catalog = build_catalog(self.assets)
        if phase == 'undo':
            candidate = self.journal.undo_candidate(action_id)
            bridge = self.studio(catalog=catalog, phase='undo',
                                 undo_operation_id=candidate['operation_id'])
            result = bridge.get('result')
            if not isinstance(result, dict) or result.get('undone') is not True:
                raise ValueError('Studio did not confirm Undo; journal unchanged')
            self._last_scan = None
            self.studio_mutation_counter += 1
            self.journal.mark_undone(action_id, candidate['operation_id'])
            return {'undone': True, 'actionId': action_id,
                    'note': 'Studio Undo выполнен; ревизия будет обновлена после Scan'}
        if phase == 'scan':
            bridge = self.studio(catalog=catalog, phase='scan')
            report = bridge.get('scan')
            if not isinstance(report, dict) or bridge.get('catalogDigest') != catalog['digest']:
                raise ValueError('invalid Studio Place Registry scan')
            records = validate_report(report, catalog)
            # The inventory loaded by Studio is reusable by per-slug DecoManager.
            # A failure to persist an inventory MUST fail visibly, not be hidden.
            incomplete = bool(report.get('warnings'))
            for item in bridge.get('inventory', []):
                slug = item.get('slug', '')
                if slug not in {r['slug'] for r in catalog['items']}:
                    raise ValueError('Studio reported Mesh IDs outside Location Assets')
                expected = {m['modelAssetId'] for a in catalog['items'] if a['slug'] == slug
                            for m in a['models']}
                versions = item.get('models', [])
                if {v.get('modelAssetId') for v in versions} != expected:
                    raise ValueError('Studio changed published history for ' + slug)
                completed = [v for v in versions if v.get('meshes')]
                if len(completed) != len(versions):
                    incomplete = True
                if completed:
                    self.assets.record_mesh_id_inventory(slug, completed)
            revision = self.revisions.add(report, catalog['digest'])
            result = {'scanToken': bridge.get('scanToken'), 'revision': revision,
                      'summary': {**self._summary(records), 'protectedExternal': len(report.get('protected', []))},
                      'placements': records, 'protected': report.get('protected', []),
                      'warnings': report.get('warnings', []), 'incomplete': incomplete,
                      'placeId': report.get('placeId', 0)}
            self._last_scan = (result['scanToken'], catalog['digest'], revision['revisionId'], incomplete, result['placeId'], records, result['protected'])
            return result
        if phase not in ('repair', 'sync', 'transform-sync', 'select'):
            raise ValueError('unsupported Place Registry operation')
        if not self._last_scan or (scan_token, catalog['digest']) != self._last_scan[:2]:
            raise ValueError('Scan again: registry or Studio inventory has changed')
        if phase != 'select' and self._last_scan[3]:
            raise ValueError('Place Registry scan incomplete: some published Mesh histories are unavailable; Repair/Sync refused')
        if phase == 'transform-sync':
            eligible = {r['key'] for r in self._last_scan[5] if r.get('needsTransform') is True and r['canSync']}
            if (not isinstance(keys, list) or not keys
                    or any(not isinstance(key, str) or key not in eligible for key in keys)):
                raise ValueError('Transform Sync requires explicit verified placements from the current Scan')
        if approval_token and phase not in ('sync', 'transform-sync'):
            raise ValueError('Collision approval is valid only for Sync')
        bridge = self.studio(catalog=catalog, phase=phase, scan_token=scan_token, keys=keys,
                             **({'approval_token': approval_token} if approval_token else {}))
        result = bridge.get('result')
        if not isinstance(result, dict) or type(result.get('changed')) is not int:
            raise ValueError('invalid Studio mutation result')
        if result.get('approvalRequired') is True:
            if (phase not in ('sync', 'transform-sync') or result['changed'] != 0
                    or not isinstance(result.get('approvalToken'), str)
                    or not isinstance(result.get('warningDetails'), list) or not result['warningDetails']):
                raise ValueError('invalid Studio collision approval request')
            return result  # No mutation, journal entry or invalidation of the scan.
        if phase != 'select':
            scan = self._last_scan
            self._last_scan = None  # Even if audit persistence fails: Place may have changed.
            self.studio_mutation_counter += 1
            if not isinstance(bridge.get('operationId'), str):
                raise RuntimeError('Studio operation committed, but audit identity is missing; Scan Place before continuing')
            record_keys = set(keys or [])
            selected = [{'key': r['key'], 'slug': r['slug'], 'name': r['name']}
                        for r in scan[5] + scan[6] if r.get('key') in record_keys]
            try:
                result['journalId'] = self.journal.record(
                    revision_id=scan[2], place_id=scan[4],
                    operation_id=bridge['operationId'], action=phase,
                    selected=selected, result=result)
            except Exception as exc:
                raise RuntimeError('Studio operation may have changed Place, but journal write failed; Scan and inspect before retry: ' + str(exc)) from exc
        return result

    @staticmethod
    def _summary(rows):
        return {'placements': len(rows), 'extraPlacements': sum(r.get('appearanceOverride') is True for r in rows), 'outdatedMesh': sum(r['needsMesh'] or r.get('needsRig', False) for r in rows),
                'outdatedTexture': sum(r['needsTexture'] for r in rows),
                'outdatedMaterial': sum(bool(r.get('needsMaterial')) for r in rows),
                'outdatedAlpha': sum(bool(r.get('needsAlpha')) for r in rows),
                'outdatedCollision': sum(bool(r.get('needsCollision')) for r in rows),
                'structure': sum(r['needsStructure'] for r in rows),
                'duplicateIds': sum(r['duplicateId'] for r in rows),
                'ambiguous': sum(r['ambiguous'] for r in rows)}
