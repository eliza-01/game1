# Weapon authoring catalog (pending registration)

84 prepared weapons; not published or registered in Game1.

- `catalog_source.json`: model identities and relative source paths.
- `catalog_draft.json`: final reviewed display names and grades; overrides source values.
- `weapon_icon_index.json`: stable model/icon mapping; CSV is its readable companion.
- `atlas-source-manifest.json`: provenance of source atlases; `file` and `source` record original source provenance; `currentPath` is relative to Blender Export/game1.
- `archive/`: superseded historical snapshots.

Source models and images remain at `../../../../Blender Export/game1/weapon` relative to this directory. Run `python server.py` to view the local catalog; override the external model folder with `--models` if relocated. Register models/items via the existing Asset Manager and preserve stable icon keys; this catalog is not part of Runtime.
