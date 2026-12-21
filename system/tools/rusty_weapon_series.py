"""Preview/apply the reviewed presentation update for *existing* starter items.

No new item, model, approval or Roblox upload. --icons requires the actual
Atlas 4 bindings and current generated client art. --apply requires the hash
of a preview for the exact mode and current item catalog revision.
"""
import argparse
import hashlib
import json
from pathlib import Path
import sys
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from localization.postgres_catalog import LocalizationCatalog
from services import gameplay_icon_library, gameplay_icon_runtime, item_catalog
from services.economy_catalog import EconomyCatalog

ATLAS = 'interface_adventure_01_768x512_atlas'
# Stable item ID + logical slug + model identify a record; never guess by weapon class.
SERIES = (
    (5, 'weapon_stub_001', 'newbie_sword_01', 'rusty_sword', 'Rusty Sword', 'Ржавый меч', 'Newbie Sword', 'newbie_shovel'),
    (6, 'weapon_stub_002', 'newbie_dagger', 'rusty_dagger', 'Rusty Dagger', 'Ржавый кинжал', 'Оружие_002', ''),
    (7, 'weapon_stub_003', 'newbie_slayer_01', 'rusty_greatsword', 'Rusty Greatsword', 'Ржавый двуручник', 'Оружие_003', ''),
    (8, 'weapon_stub_004', 'newbie_bow', 'rusty_bow', 'Rusty Bow', 'Ржавый лук', 'Newbie Bow', ''),
)


def check_art(root):
    refs = gameplay_icon_library.assignments(root)
    for _, _, _, icon, *_ in SERIES:
        if refs.get(icon) != {'atlas': ATLAS, 'sprite': 'item.' + icon}:
            raise ValueError(f'Publish and assign Atlas 4 first: {icon}')
    # Uses the registry's real current Image IDs + file fingerprint; rejects stale Luau.
    gameplay_icon_runtime.runtime_image_id(root)


def update(catalog, locale, *, icons=False, apply=None):
    if icons:
        check_art(catalog.root)
    with catalog.lock, catalog.database.connect() as db:
        if apply is None:
            db.execute('SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY')
        else:
            db.execute('SELECT pg_advisory_xact_lock(1748022)')
        state = catalog._state(db, lock=apply is not None)
        if not state['initialized']:
            raise ValueError('Item registry is not initialized')
        before = locale._snapshot(db)['groups']['items']
        revisions, labels, changes = [], {}, []
        for item, slug, model, icon, en, ru, old_name, old_icon in SERIES:
            row = db.execute('SELECT * FROM economy_items WHERE item_id=%s', (item,)).fetchone()
            if not row or row['slug'] != slug or row['retired_at']:
                raise ValueError(f'Unknown/replaced/retired item #{item}; no writes')
            active = row['draft_revision'] or row['published_revision']
            original = catalog._definition(db, item, active)
            if (original['kind'] != 'weapon' or original['modelSlug'] != model or
                    original['name'] not in (old_name, en) or
                    (icons and original['iconKey'] not in (old_icon, icon))):
                raise ValueError(f'Item #{item} changed since review; no writes')
            new = item_catalog.normalize(dict(original, name=en, iconKey=icon if icons else original['iconKey']))
            if original != new:
                revisions.append((item, new))
            key = 'items.' + slug
            label = dict(source=en, translations={'en-us': en, 'ru-ru': ru})
            if key not in before:
                labels[key] = label
            elif (before[key]['source'] != en or any(before[key]['translations'].get(k) != v
                                                     for k,v in label['translations'].items())):
                raise ValueError(f'Existing localization differs: {key}; no writes')
            changes.append(dict(id=item, slug=slug, model=model, fromName=original['name'], toName=en,
                                fromIcon=original['iconKey'], toIcon=new['iconKey'], newLabel=key in labels))
        plan = dict(revision=state['revision'], icons=icons, changes=changes)
        fingerprint = hashlib.sha256(json.dumps(plan, sort_keys=True).encode()).hexdigest()
        if apply is None:
            return dict(plan, fingerprint=fingerprint)
        if apply != fingerprint:
            raise ValueError('Catalog changed; preview again. No writes.')
        for item, new in revisions:
            catalog._write_draft(db, item, new)
        if revisions:
            db.execute('UPDATE economy_catalog_state SET revision=revision+1 WHERE singleton')
        if labels:
            locale._insert_text(db, 'items', labels)
    # A failed export is repairable by rerunning; records and stable IDs are never replaced.
    catalog.export()
    locale.export()
    catalog.verify()
    locale.verify()
    return dict(itemsChanged=len(revisions), labelsAdded=len(labels), revision=state['revision'] + bool(revisions))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--icons', action='store_true')
    parser.add_argument('--apply', metavar='PREVIEW_FINGERPRINT')
    args = parser.parse_args()
    print(json.dumps(update(EconomyCatalog(ROOT, SimpleNamespace()), LocalizationCatalog(ROOT),
                            icons=args.icons, apply=args.apply), indent=2, ensure_ascii=False))


if __name__ == '__main__':
    main()
