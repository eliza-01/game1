"""Published-model synchronization into Roblox Studio.

Independent of HTTP, publication, database connections and native file dialogs.
All storage and Bridge I/O arrive through constructor injection.
"""
import json
from mnpc_asset_naming import studio_template_parts
from .studio_rig_validation import validate_published_rig
from .texture_alpha import texture_binding
from .monster_mesh_appearance import active_textures


class StudioAssetSyncService:
    def __init__(self, characters, weapons, monsters, npcs, load_model, arrows=None):
        self._characters = characters
        self._weapons = weapons
        self._arrows = arrows
        self._monsters = monsters
        self._npcs = npcs
        self._load_model = load_model

    def sync_character_to_studio(self, character_id: str):
        row = self._characters.get(character_id)
        if not row:
            raise ValueError(f"unknown character archetype: {character_id}")
        asset_id = str(row.get("model_asset_id") or "").strip()
        if not asset_id:
            raise ValueError("publish the character model before syncing it to Studio")
        destination = [
            "characters",
            str(row.get("race") or ""),
            str(row.get("gender") or ""),
            str(row.get("id") or ""),
            "model",
        ]
        result = self._load_model(asset_id, destination, wrapper_name=str(row.get("id") or ""))
        validate_published_rig(result, row, kind="character")
        return {"character": row, "studio": result}


    def sync_weapon_to_studio(self, slug: str):
        row = self._weapons.get(slug)
        if not row:
            raise ValueError(f"unknown weapon: {slug}")
        asset_id = str(row.get("model_asset_id") or "").strip()
        if not asset_id:
            raise ValueError("publish the weapon model before syncing it to Studio")
        atlas = row.get('atlas_binding')
        if atlas and not atlas['current']:
            raise ValueError('selected shared weapon atlas is not currently published')
        texture_assets = [
            texture_binding(item.get("slot") or "", item.get("asset_id") or "",
                            getattr(self._weapons, "root", None), item.get("source_path") or "",
                            registered_sha256=item.get("sha256") or "",
                            published_sha256=item.get("published_sha256") or "",
                            alpha_enabled=item.get("alphaEnabled", False))
            for item in ([] if atlas else row.get("textures") or [])
            if str(item.get("asset_id") or "").isdigit()
        ]
        if atlas:
            texture_assets = [texture_binding('atlas', atlas['published_id'], self._weapons.root,
                atlas['source_path'], registered_sha256=atlas['source_sha256'],
                published_sha256=atlas['published_sha256'],
                alpha_enabled=row.get('alphaEnabled', False))]
        destination = ["weapons", str(row.get("storage_type") or row.get("weapon_type") or ""), str(row.get("slug") or ""), "model"]
        result = self._load_model(
            asset_id,
            destination,
            wrapper_name=str(row.get("slug") or ""),
            placement_mode="weapon-pivot",
            metadata={
                "weaponSlug": str(row.get("slug") or ""),
                "weaponType": str(row.get("weapon_type") or ""),
                "rarity": str(row.get("rarity") or ""),
                "textures": texture_assets,
                "meshAppearance": row.get("meshAppearance") or {},
            },
        )
        if atlas:
            applied = int(((result.get('weaponStats') or {}).get('textures') or {}).get('applied') or 0)
            if applied <= 0:
                raise ValueError('Studio loaded the weapon but no MeshPart received the selected atlas; binding remains pending')
            self._weapons.atlases.mark_synced('weapon', slug, int(atlas['revision']))
        return {"weapon": row, "studio": result}

    def sync_arrow_to_studio(self, slug: str):
        if not self._arrows:
            raise ValueError("arrow catalog is not connected")
        row = self._arrows.get(slug)
        if not row or row['status'] != 'PUBLISHED':
            raise ValueError("publish the arrow model and texture before Studio Sync")
        atlas = row.get('atlas_binding')
        if atlas and not atlas['current']:
            raise ValueError('selected shared arrow atlas is not currently published')
        textures = []
        if atlas:
            textures.append(texture_binding('arrow_atlas', atlas['published_id'], self._arrows.root,
                atlas['source_path'], registered_sha256=atlas['source_sha256'],
                published_sha256=atlas['published_sha256'],
                alpha_enabled=row.get('alphaEnabled', False)))
        elif row['texture_asset_id']:
            textures.append(texture_binding('arrow_atlas', row['texture_asset_id'],
                self._arrows.root, row['texture_path'], registered_sha256=row['texture_sha256'],
                published_sha256=row['texture_published_sha256'],
                alpha_enabled=row.get('alphaEnabled', False)))
        result = self._load_model(row['model_asset_id'], ['arrows', slug, 'model'],
            wrapper_name=slug, placement_mode='weapon-pivot',
            metadata={'arrowSlug':slug, 'textures':textures})
        if atlas:
            applied = int(((result.get('weaponStats') or {}).get('textures') or {}).get('applied') or 0)
            if applied <= 0:
                raise ValueError('Studio loaded the arrow but no MeshPart received the selected atlas; binding remains pending')
            self._arrows.atlases.mark_synced('arrow', slug, int(atlas['revision']))
        return {'arrow':row, 'studio':result}

    def sync_monster_to_studio(self, slug: str, kind: str = "monster"):
        actor_store = self._npcs if kind == "npc" else self._monsters
        row = actor_store.get(slug)
        if not row:
            raise ValueError(f"unknown {kind}: {slug}")
        asset_id = str(row.get("model_asset_id") or "").strip()
        if not asset_id:
            raise ValueError(f"publish the {kind} model before syncing it to Studio")
        atlas = row.get('atlas_binding') if kind == 'npc' else None
        if atlas and not atlas['current']:
            raise ValueError('selected shared NPC atlas is no longer current; choose a published variant')
        overrides = {name: opts for name, opts in (row.get('meshAppearance') or {}).items()
                     if opts.get('appearanceMode')} if kind == 'monster' else {}
        visual_overrides = {name: opts for name, opts in overrides.items() if opts['appearanceMode'] != 'imported'}
        sided_count = sum('doubleSided' in opts for opts in overrides.values())
        active = active_textures(row) if kind == 'monster' else row.get('textures') or []
        if kind == 'monster' and len(row.get('meshParts') or []) == 1 and not visual_overrides and len(active) > 1:
            raise ValueError('One monster mesh has multiple atlases. Select the intended atlas under Mesh Appearance before Studio Sync.')
        if kind == 'monster' and len(active) == 1 and len(row.get('textures') or []) > 1 and not visual_overrides:
            if not str(active[0].get('asset_id') or '').isdigit() or active[0].get('sha256') != active[0].get('published_sha256'):
                raise ValueError('Publish the selected monster atlas before Studio Sync')
        if overrides:
            if row.get('model_sha256') != row.get('model_published_sha256'):
                raise ValueError('Publish the changed monster FBX before applying mesh appearance')
        if visual_overrides:
            for item in active:
                if not str(item.get('asset_id') or '').isdigit() or item.get('sha256') != item.get('published_sha256'):
                    raise ValueError('Publish the selected monster textures before Studio Sync')
        texture_assets = [
            texture_binding(item.get("slot") or "", item.get("asset_id") or "",
                            getattr(actor_store, "root", None), item.get("source_path") or "",
                            registered_sha256=item.get("sha256") or "",
                            published_sha256=item.get("published_sha256") or "",
                            alpha_enabled=item.get("alphaEnabled", False))
            for item in ([] if atlas else active)
            if str(item.get("asset_id") or "").isdigit()
        ]
        # Shared slots are explicit-only; never feed them into inherited mesh matching.
        shared = {t['slot']:t for t in active if t.get('sharedAtlasVariantId')}
        for binding in texture_assets:
            if binding['slot'] in shared:
                binding['explicitOnly'] = True
        if atlas:
            texture_assets = [texture_binding('atlas', atlas['published_id'], actor_store.root,
                atlas['source_path'], registered_sha256=atlas['source_sha256'],
                published_sha256=atlas['published_sha256'],
                alpha_enabled=row.get('alphaEnabled', False))]
        rarity_alpha_ids = []
        if kind == 'monster':
            from . import monster_rarity_mesh
            with actor_store.connect() as db:
                profiles = monster_rarity_mesh.runtime(actor_store,db).get(slug,{})
                rarity_alpha_ids = sorted({opts['assetId'] for profile in profiles.values()
                    for opts in profile['meshes'].values() if opts.get('alphaEnabled') and opts.get('assetId')})
        actor_key = str(row.get("slug") or "")
        repository, species, folder, model = studio_template_parts(kind, actor_key)
        destination = [repository, species, folder]
        result = self._load_model(
            asset_id,
            destination,
            wrapper_name=model,
            placement_mode="monster-rig",
            metadata={
                "monsterSlug": actor_key,
                "speciesSlug": species,
                "modelSlug": model,
                "entityKind": kind,
                "expectedBones": [
                    str(item.get("name"))
                    for item in json.loads(str(row.get("skeleton_json") or "{}" )).get("bones", [])
                    if str(item.get("name") or "")
                ],
                "textures": texture_assets,
                "meshAppearance": row.get("meshAppearance") or {},
                "explicitMonsterAppearance": bool(overrides),
                "rarityAlphaAssetIds": rarity_alpha_ids,
            },
        )
        validate_published_rig(result, row, kind="monster")

        texture_stats = ((result.get("monsterStats") or {}).get("textures") or {})
        if rarity_alpha_ids and int(texture_stats.get('rarityAlphaDonors') or 0)!=len(rarity_alpha_ids):
            raise ValueError('Studio did not prepare rarity alpha surfaces; update Game1Bridge and Sync Studio again')
        if overrides and int(texture_stats.get('appearanceApplied') or 0) != len(overrides):
            raise ValueError('Studio did not apply every monster mesh appearance; update Game1Bridge and sync again')
        if sided_count and int(texture_stats.get('doubleSidedApplied') or 0) != sided_count:
            raise ValueError('Studio did not apply every monster DoubleSided override; update Game1Bridge and sync again')
        if not visual_overrides and texture_assets and int(texture_stats.get("applied") or 0) <= 0:
            raise ValueError(f'Studio loaded the {kind} rig but did not apply the published atlas/texture')
        if atlas:
            actor_store.atlases.mark_synced('npc',slug,int(atlas['revision']))
        for item in shared.values():
            actor_store.atlases.mark_synced('monster_texture',item['id'],int(item['revision']))
        return {"monster": row, "studio": result}
