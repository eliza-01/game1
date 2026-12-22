from __future__ import annotations

from services.projection_io import atomic_text

from pathlib import Path
import hashlib
import json
import math
import re
import uuid
import threading
from services import game_balance, monster_models, monster_rarity_balance, rarity_contract
import npc_definitions
from services.npc_roles import placement_revision, valid_role_id
from datetime import datetime, timezone

SCHEMA_VERSION = 1
PROJECT = "game1"
REQUIRED_ANIMATION_SLOTS = ("walk", "run", "combat_idle", "attack", "death")
MONSTER_SPAWN_DEFAULTS = {"mapKey": "main", "spawnRadius": 15, "maxAlive": 3,
                          "homeRadiusStuds": 150, "respawnSeconds": 10, "enabled": True}


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


def _finite(value, label: str) -> float:
    try:
        number = float(value)
    except (TypeError, ValueError) as exc:
        raise ValueError(f"{label} must be a number") from exc
    if not math.isfinite(number):
        raise ValueError(f"{label} must be finite")
    return number


class MonsterSpawnStore:
    def __init__(self, root: Path, monsters, animations, bridge, kind: str = "monster"):
        if kind not in {"monster", "npc"}:
            raise ValueError("unsupported spawn kind")
        self.kind = kind
        self.root = root.resolve()
        self.monsters = monsters
        self.animations = animations
        self.visual_stores = {kind: self}
        self.bridge = bridge
        self._lock = threading.RLock()
        self.manifest_path = self.root / f"assets/manifests/{self.kind}-spawns.json"
        self.registry_path = self.root / ("src/server/npc/NpcSpawnRegistry.luau" if self.kind == "npc" else "src/server/monster/MonsterSpawnRegistry.luau")
        self._ensure()

    @staticmethod
    def _empty() -> dict:
        return {"schemaVersion": SCHEMA_VERSION, "project": PROJECT, "records": {}}

    def _ensure(self):
        self.manifest_path.parent.mkdir(parents=True, exist_ok=True)
        if not self.manifest_path.is_file():
            self.manifest_path.write_text(json.dumps(self._empty(), indent=2) + "\n", encoding="utf-8")
        manifest = self._load()
        # Idempotent upgrade: leash is per spawn for both NPCs and monsters.
        # Preserve the authored markers and keep a recoverable pre-upgrade file.
        changed = False
        removed_aggro = renamed_rarity = False
        for record in manifest["records"].values():
            if self.kind == "monster" and "rarity" in record:
                tier = rarity_contract.canonical(record["rarity"], rarity_contract.MONSTER_PROFILES,
                                                 rarity_contract.LEGACY_MONSTER)
                if tier != record["rarity"]:
                    record["rarity"] = tier
                    changed = renamed_rarity = True
            # M732: species owns aggro radius; retire old per-zone overrides.
            if self.kind == "monster" and "aggroRadiusStuds" in record:
                del record["aggroRadiusStuds"]
                removed_aggro = True
                changed = True
            if "homeRadiusStuds" not in record:
                default = 16.0 if self.kind == "npc" else 150.0
                if self.monsters is not None:
                    default = self.monsters.former_spawn_leash_for_migration(str(record.get("monsterSlug") or ""))
                record["homeRadiusStuds"] = default
                changed = True
        identity_upgrade = self.kind == "npc" and npc_definitions.migrate(manifest)
        if identity_upgrade and manifest["records"]:
            backup = self.manifest_path.with_suffix(".m803.backup.json")
            if not backup.exists():
                backup.write_bytes(self.manifest_path.read_bytes())
        if changed:
            suffix = ".rarity.backup.json" if renamed_rarity else ".m732.backup.json" if removed_aggro else ".m396.backup.json"
            backup = self.manifest_path.with_suffix(suffix)
            if not backup.exists():
                backup.write_bytes(self.manifest_path.read_bytes())
        if changed or identity_upgrade:
            self._commit(manifest)
        else:
            self._write_registry(manifest)

    def _load(self) -> dict:
        value = json.loads(self.manifest_path.read_text(encoding="utf-8"))
        if value.get("schemaVersion") != SCHEMA_VERSION or value.get("project") != PROJECT:
            raise ValueError("invalid monster-spawns.json schema/project")
        if not isinstance(value.get("records"), dict):
            raise ValueError("invalid monster-spawns.json records")
        return value

    @staticmethod
    def _core(record: dict, *, npc: bool = False) -> dict:
        position = record.get("position") or {}
        result = {
            "spawnId": str(record.get("spawnId") or ""),
            "monsterSlug": str(record.get("monsterSlug") or ""),
            "mapKey": str(record.get("mapKey") or ""),
            "placeId": int(record.get("placeId") or 0),
            "position": {
                "x": float(position.get("x") or 0),
                "y": float(position.get("y") or 0),
                "z": float(position.get("z") or 0),
            },
            "yawDegrees": float(record.get("yawDegrees") or 0),
            "respawnSeconds": float(record.get("respawnSeconds") or 0),
            "enabled": record.get("enabled") is not False,
        }
        result["homeRadiusStuds"] = float(record.get("homeRadiusStuds", 16 if npc else 150))
        if npc and record.get("npcDefinitionId"):
            result["npcDefinitionId"] = record["npcDefinitionId"]
        if not npc:
            result["spawnRadius"] = float(record.get("spawnRadius") or 0)
            result["maxAlive"] = int(record.get("maxAlive") or 1)
            # Old records without an override inherit the current Database row.
            if record.get("balanceId"):
                result["balanceId"] = record["balanceId"]
            if record.get("rarity", "origin") != "origin":
                result["rarity"] = record["rarity"]
            if "deathChase" in record:
                result["deathChase"] = record["deathChase"]
            if "aggressive" in record:
                result["aggressive"] = record["aggressive"]
        return result

    def _fingerprint(self, record: dict) -> str:
        marker = self._core(record, npc=self.kind == "npc")
        marker.pop("npcDefinitionId", None)  # identity edits do not move a Studio marker
        marker.pop("homeRadiusStuds", None)
        marker.pop("aggressive", None)
        marker.pop("rarity", None)  # gameplay setting, not marker geometry
        source = json.dumps(marker, sort_keys=True, separators=(",", ":"))
        return hashlib.sha256(source.encode("utf-8")).hexdigest()

    def _monster(self, slug: str) -> dict:
        row = self.monsters.get(str(slug or "").strip().lower())
        if not row:
            raise ValueError(f"unknown monster: {slug}")
        return row

    def _behavior_defaults(self, monster: dict, data=None) -> dict:
        if data is None and (self.root / 'config/balance/gameplay.json').is_file():
            data = game_balance.load(self.root)
        return game_balance.monster_spawn_defaults(data, monster)

    def _spawn_behavior(self, monster: dict, payload: dict) -> dict:
        defaults = self._behavior_defaults(monster)
        aggressive = payload.get('aggressive', defaults['aggressive'])
        if type(aggressive) is not bool:
            raise ValueError('Aggressive must be a boolean')
        return {'aggressive': aggressive}

    def readiness(self, slug: str) -> dict:
        monster = self._monster(slug)
        reasons = []
        if str(monster.get("status") or "") != "PUBLISHED":
            reasons.append(f"{self.kind.title()} model/textures are not published/current.")
        if not str(monster.get("model_asset_id") or "").isdigit():
            reasons.append(f"{self.kind.title()} model has no Roblox asset id.")
        rows = self.animations.list_for_monster(str(monster["slug"]))
        published_slots = {str(row.get("slot") or "") for row in rows if str(row.get("status") or "") == "PUBLISHED"}
        needed = ("idle", "death") if self.kind == "npc" else REQUIRED_ANIMATION_SLOTS
        coverage = {}
        if self.kind == "npc":
            from npc_animation_taxonomy import SLOTS
            coverage = {slot: {"published": 0, "registered": 0, "namingWarnings": 0} for slot in SLOTS}
            for row in rows:
                slot = row.get("slot")
                if slot in coverage:
                    coverage[slot]["registered"] += 1
                    coverage[slot]["published"] += int(row.get("status") == "PUBLISHED")
                    coverage[slot]["namingWarnings"] += int(bool(row.get("namingWarning")))
        missing = [slot for slot in needed if slot not in published_slots]
        # NPC presentation is optional: a published rig can stand in its bind pose,
        # and the death lifecycle can complete without an animation track. Monsters
        # retain their existing animation requirements.
        if missing and self.kind == "monster":
            reasons.append("Required published animations are missing: " + ", ".join(missing) + ".")
        return {
            "ready": not reasons,
            "reasons": reasons,
            "animationReady": not missing,
            "missingAnimationSlots": missing,
            "monsterSlug": str(monster["slug"]),
            "name": str(monster.get("name_en") or monster["slug"]),
            "status": str(monster.get("status") or ""),
            "modelAssetId": str(monster.get("model_asset_id") or ""),
            "publishedAnimationSlots": sorted(published_slots),
            **({"animationCoverage": coverage} if self.kind == "npc" else {}),
        }

    def _validate(self, payload: dict) -> dict:
        spawn_id = str(payload.get("spawnId") or "").strip().lower()
        if not re.fullmatch(r"spawn-[a-z0-9-]{12,64}", spawn_id):
            raise ValueError("Spawn ID is invalid")
        balance_row = None
        if self.kind == "monster" and payload.get("balanceId"):
            balance_row = self._balance_row(payload["balanceId"])
            # A Database row is the authored identity, not a temporary model slug.
            monster = {"slug": ""}
        else:
            monster = self._monster(payload.get("monsterSlug"))
        map_key = str(payload.get("mapKey") or "main").strip().lower()
        if not re.fullmatch(r"[a-z0-9][a-z0-9._-]{0,63}", map_key):
            raise ValueError("Map key must contain only a-z, 0-9, dot, underscore or dash")
        place_id = _finite(payload.get("placeId", 0), "Place ID")
        if place_id < 0 or not place_id.is_integer():
            raise ValueError("Place ID must be a non-negative integer")
        source_position = payload.get("position") or {}
        if not isinstance(source_position, dict):
            raise ValueError("Spawn position is missing")
        position = {axis: _finite(source_position.get(axis), axis.upper()) for axis in ("x", "y", "z")}
        yaw = _finite(payload.get("yawDegrees", 0), "Yaw") % 360
        home_radius = _finite(payload.get("homeRadiusStuds", 16 if self.kind == "npc" else 150), "Home Leash")
        if not 1 <= home_radius <= 10000:
            raise ValueError("Home Leash must be 1..10000 studs")
        respawn = _finite(payload.get("respawnSeconds", 10), "Respawn Seconds")
        if respawn < 0 or respawn > 86400:
            raise ValueError("Respawn Seconds must be 0..86400")
        if self.kind == "monster":
            radius = _finite(payload.get("spawnRadius", 0), "Spawn Radius")
            max_alive = _finite(payload.get("maxAlive", 1), "Max Alive")
            if radius < 0 or radius > 10000:
                raise ValueError("Spawn Radius must be 0..10000 studs")
            if not max_alive.is_integer() or max_alive < 1 or max_alive > 1000:
                raise ValueError("Max Alive must be an integer 1..1000")
        now = utc_now()
        result = {
            "spawnId": spawn_id,
            "monsterSlug": str(monster["slug"]),
            "mapKey": map_key,
            "placeId": int(place_id),
            "position": position,
            "yawDegrees": yaw,
            "respawnSeconds": respawn,
            "homeRadiusStuds": home_radius,
            "enabled": payload.get("enabled") is not False,
            "createdAtUtc": str(payload.get("createdAtUtc") or now),
            "updatedAtUtc": now,
        }
        if self.kind == "npc":
            # Studio placement is distinct from model publication and registration.
            # Legacy records have only createdAtUtc: retain that historical date.
            placed = str(payload.get("placedAtUtc") or payload.get("createdAtUtc") or now)
            try:
                parsed = datetime.fromisoformat(placed.replace("Z", "+00:00"))
                if parsed.tzinfo is None:
                    raise ValueError("timestamp lacks timezone")
            except ValueError as exc:
                raise ValueError("NPC placedAtUtc must be an ISO-8601 UTC timestamp") from exc
            result["placedAtUtc"] = parsed.astimezone(timezone.utc).isoformat().replace("+00:00", "Z")
            if payload.get("npcDefinitionId"):
                result["npcDefinitionId"] = payload["npcDefinitionId"]
        else:
            result["spawnRadius"] = radius
            result["maxAlive"] = int(max_alive)
            if "rarity" in payload:
                rarity = payload["rarity"]
                if rarity not in monster_rarity_balance.PROFILES:
                    raise ValueError("Invalid monster rarity")
                # Legacy slug zones can only scale when the runtime has the same
                # explicitly assigned primary Database row. No inferred level.
                if rarity != "origin" and balance_row is None:
                    data = game_balance.load(self.root)
                    if monster_models.primary(data, monster["slug"]) is None:
                        raise ValueError("Non-Origin spawn requires a Database balance row")
                result["rarity"] = rarity
            if balance_row is not None:
                result["balanceId"] = balance_row["id"]
                for key in ("aggressive", "deathChase"):
                    value = payload.get(key, balance_row[key])
                    if type(value) is not bool:
                        raise ValueError(f"{key} must be a boolean")
                    result[key] = value
            else:
                result.update(self._spawn_behavior(monster, payload))
                if "deathChase" in payload:
                    if type(payload["deathChase"]) is not bool:
                        raise ValueError("Death Chase must be a boolean")
                    result["deathChase"] = payload["deathChase"]
        return result

    def _record_view(self, record: dict, data=None, resolver=None, manifest=None) -> dict:
        value = json.loads(json.dumps(record))
        value.pop("aggroRadiusStuds", None)
        if self.kind == "npc":
            value.pop("spawnRadius", None)
            value.pop("maxAlive", None)
            value["placedAtUtc"] = value.get("placedAtUtc") or value.get("createdAtUtc")
        if self.kind == "monster" and record.get("balanceId"):
            data = data if data is not None else game_balance.load(self.root)
            row = self._balance_row(record["balanceId"], data)
            resolver = resolver or monster_models.Resolver(data, self.visual_stores)
            model, kind, stub, ready = resolver.resolve(row)
            value.setdefault("deathChase", row["deathChase"])
            name = row["nameEn"] or row["id"]
            value["monsterName"] = name
            value["level"] = row["level"]
            value["monster"] = {"slug": model["slug"] if model else "", "name": name,
                                "nameRu": row["nameRu"], "status": model["status"] if model else "UNREGISTERED"}
            value["readiness"] = ready
            value["stub"] = stub
            value["modelKind"] = kind
            value["syncState"] = "saved"
            return value
        monster = self._monster(record.get("monsterSlug"))
        if self.kind == "monster":
            value.setdefault("aggressive", self._behavior_defaults(monster, data)["aggressive"])
        value["monster"] = {
            "slug": str(monster["slug"]),
            "name": str(monster.get("name_en") or monster["slug"]),
            "nameRu": str(monster.get("name_ru") or ""),
            "status": str(monster.get("status") or ""),
        }
        if self.kind == "npc" and record.get("npcDefinitionId"):
            identity = npc_definitions.resolve_link(manifest if manifest is not None else self._load(), record)
            value["npcDefinition"] = identity
            value["effectiveProfile"] = npc_definitions.effective(manifest if manifest is not None else self._load(), identity, monster)
            if identity["name"]:
                value["monster"]["name"] = identity["name"]
        value["readiness"] = self.readiness(str(monster["slug"]))
        if self.kind == "monster":
            if data is None and (self.root / "config/balance/gameplay.json").is_file():
                data = game_balance.load(self.root)
            row = monster_models.primary(data, monster["slug"]) if data else None
            binding = row["id"] if row else None
            value["legacyBalanceId"] = binding
            value["level"] = row["level"] if row else None
            value["monsterName"] = value["monster"]["name"]
            value.setdefault("deathChase", bool(row and row["deathChase"]))
        studio_sync = record.get("studioSync") or {}
        synced = studio_sync.get("status") == "synced" and studio_sync.get("recordFingerprint") == self._fingerprint(record)
        value["syncState"] = "synced" if synced else "stale"
        return value

    def _balance_row(self, balance_id, data=None):
        data = data if data is not None else game_balance.load(self.root)
        row = next((r for r in data["monsters"] if r["id"] == balance_id), None)
        if row is None:
            raise ValueError("Unknown monster Database ID: " + str(balance_id))
        return row

    def _model_for_row(self, row, data, models=None):
        return monster_models.direct(data, row, models if models is not None else self.monsters.list())

    def studio_catalog(self):
        if self.kind != "monster":
            raise ValueError("Monster authoring only")
        with self._lock:
            data = game_balance.load(self.root)
            groups = {}
            resolver = monster_models.Resolver(data, self.visual_stores)
            for row in data["monsters"]:
                key = row["nameEn"] or row["id"]
                group = groups.setdefault(key, {"nameEn": row["nameEn"], "nameRu": row["nameRu"],
                                                "key": key, "levels": []})
                model = resolver.direct(row)
                effective, kind, stub, ready = resolver.resolve(row)
                group["levels"].append({**row, "type": row.get("combatType", row["type"]),
                                        "modelSlug": model["slug"] if model else "",
                                        "effectiveModelSlug": effective["slug"] if effective else "",
                                        "modelKind": kind, "stub": stub, "ready": ready["ready"]})
            catalog = sorted(groups.values(), key=lambda g: (not bool(g["nameEn"]), g["key"].lower()))
            for group in catalog:
                group["levels"].sort(key=lambda r: (r["level"], r["type"], r["id"]))
            records = [self._record_view(r, data, resolver) for r in self._load()["records"].values()]
            return {"species": catalog, "records": records,
                    "monsterRarityLimits": monster_rarity_balance.limits(),
                    "monsterRarityOffsets": data["monsterRarityOffsets"],
                    "defaults": dict(MONSTER_SPAWN_DEFAULTS)}

    def studio_apply(self, payload):
        if self.kind != "monster" or not isinstance(payload, dict):
            raise ValueError("Monster Studio authoring only")
        with self._lock:
            manifest = self._load()
            spawn_id = str(payload.get("spawnId") or "").strip().lower()
            existing = manifest["records"].get(spawn_id)
            if existing and payload.get("expectedUpdatedAtUtc") != existing.get("updatedAtUtc"):
                raise ValueError("Spawn changed elsewhere; refresh in Studio")
            if not existing and payload.get("expectedUpdatedAtUtc"):
                raise ValueError("Spawn was deleted; refresh in Studio")
            if existing and int(payload.get("placeId", -1)) != int(existing["placeId"]):
                raise ValueError("Spawn belongs to another Place")
            if payload.get("action") == "delete":
                if not existing:
                    raise ValueError("Spawn does not exist")
                del manifest["records"][spawn_id]
                self._commit(manifest)
                return {"ok": True, "spawnId": spawn_id}
            if payload.get("action") != "apply":
                raise ValueError("Unknown Studio spawn action")
            if not payload.get("balanceId"):
                raise ValueError("Select a Database monster and level")
            merged = {**MONSTER_SPAWN_DEFAULTS, **(existing or {}), **payload}
            if type(merged["enabled"]) is not bool:
                raise ValueError("Enabled must be a boolean")
            # Fixed rarity belongs to the zone, not the chosen visual/base row.
            record = self._validate(merged)
            view = self._record_view(record)
            # Only a successful HTTP save projects the record; no reverse bridge
            # callback into the very plugin that is waiting for this request.
            self._commit({**manifest, "records": {**manifest["records"], record["spawnId"]: record}})
            return {"ok": True, "record": view}

    def database_delete(self, payload):
        """Commit only against a live, validated Studio deletion acknowledgement."""
        if self.kind != "monster" or not isinstance(payload, dict) or set(payload) != {"spawnId", "expectedUpdatedAtUtc"}:
            raise ValueError("Invalid Database zone deletion")
        with self._lock:
            manifest = self._load()
            spawn_id = payload["spawnId"]
            record = manifest["records"].get(spawn_id) if isinstance(spawn_id, str) else None
            if not record or payload["expectedUpdatedAtUtc"] != record.get("updatedAtUtc"):
                raise ValueError("Zone missing or changed; refresh Database")
            operation_id = str(uuid.uuid4())
            committed = False

            def commit(result):
                nonlocal committed
                if (result.get("operationId") != operation_id or result.get("action") != "database-delete"
                        or result.get("entityKind") != self.kind
                        or result.get("spawnId") != spawn_id or result.get("placeId") != record["placeId"]
                        or result.get("mapKey") != record["mapKey"] or result.get("staged") is not True
                        or type(result.get("markerCount")) is not int or result["markerCount"] < 1):
                    raise ValueError("Studio did not confirm the requested zone; nothing deleted")
                self._commit({**manifest, "records": {k: v for k, v in manifest["records"].items() if k != spawn_id}})
                committed = True

            self.bridge("database-delete", operation_id=operation_id, spawn_id=spawn_id,
                        place_id=record["placeId"], map_key=record["mapKey"], timeout_seconds=20,
                        commit_result=commit)
            if not committed:
                raise RuntimeError("Studio did not confirm deletion; nothing deleted")
            return {"ok": True, "spawnId": spawn_id}

    def database_update(self, payload):
        """Edit existing zone parameters only; Studio owns identity and placement."""
        if self.kind != "monster" or not isinstance(payload, dict):
            raise ValueError("Monster Database authoring only")
        updates = payload.get("updates")
        if not isinstance(updates, list) or not updates:
            raise ValueError("No zone changes")
        editable = {"balanceId", "spawnRadius", "maxAlive", "aggressive",
                    "deathChase", "homeRadiusStuds", "respawnSeconds", "enabled", "rarity"}
        with self._lock:
            manifest = self._load()
            records = dict(manifest["records"])
            seen = set()
            views = []
            for update in updates:
                if not isinstance(update, dict) or set(update) != {"spawnId", "expectedUpdatedAtUtc", "changes"}:
                    raise ValueError("Invalid zone update")
                spawn_id = update["spawnId"]
                if not isinstance(spawn_id, str) or spawn_id in seen or spawn_id not in records:
                    raise ValueError("Zone missing or duplicated; refresh Database")
                seen.add(spawn_id)
                existing = records[spawn_id]
                if update["expectedUpdatedAtUtc"] != existing.get("updatedAtUtc"):
                    raise ValueError("Zone changed in Studio or Database; refresh before editing")
                changes = update["changes"]
                if not isinstance(changes, dict) or not changes or set(changes) - editable:
                    raise ValueError("Only existing zone parameters can be edited in Database")
                for key, value in changes.items():
                    if key in {"aggressive", "deathChase", "enabled"}:
                        if type(value) is not bool:
                            raise ValueError(f"{key} must be a boolean")
                    elif key == "rarity":
                        if value not in monster_rarity_balance.PROFILES:
                            raise ValueError("Invalid monster rarity")
                    elif key == "balanceId":
                        if not isinstance(value, str) or not value:
                            raise ValueError("Select a Database monster and level")
                    elif type(value) not in (int, float):
                        raise ValueError(f"{key} must be a number")
                merged = {**existing, **changes}
                validated = self._validate(merged)
                record = {**existing, **validated}
                record.pop("aggroRadiusStuds", None)
                records[spawn_id] = record
                views.append(self._record_view(record))
            self._commit({**manifest, "records": records})
            return {"ok": True, "records": views}

    def snapshot(self) -> dict:
        manifest = self._load()
        monster_rows = []
        data = game_balance.load(self.root) if self.kind == "monster" and (self.root / 'config/balance/gameplay.json').is_file() else None
        for row in self.monsters.list():
            ready = self.readiness(str(row["slug"]))
            monster_rows.append({
                "slug": str(row["slug"]),
                "modelSlug": row.get("modelSlug", row["slug"]),
                "speciesSlug": row.get("speciesSlug", row["slug"]),
                "name": str(row.get("name_en") or row["slug"]),
                "nameRu": str(row.get("name_ru") or ""),
                "status": str(row.get("status") or ""),
                "ready": bool(ready["ready"]),
                "reasons": ready["reasons"],
                "animationReady": bool(ready["animationReady"]),
                "missingAnimationSlots": ready["missingAnimationSlots"],
                **({"profileDefaults": npc_definitions.asset_defaults(row), "animationCoverage": ready["animationCoverage"]} if self.kind == "npc" else {}),
                **(game_balance.monster_spawn_defaults(data, row) if self.kind == "monster" else {}),
            })
        resolver = monster_models.Resolver(data, self.visual_stores) if data else None
        records = [self._record_view(row, data, resolver, manifest) for _, row in sorted(manifest["records"].items())]
        if self.kind == "npc":
            records.sort(key=lambda row: (row.get("placedAtUtc") or "", row["spawnId"]), reverse=True)
        return {
            "schemaVersion": SCHEMA_VERSION,
            "project": PROJECT,
            "records": records,
            "recordCount": len(records),
            **({"npcDefinitions": list(manifest["npcDefinitions"].values()),
                "npcProfiles": [{"id": key, **row} for key, row in manifest["npcProfiles"].items()]}
               if self.kind == "npc" else {}),
            "monsters": monster_rows,
            "defaults": ({"mapKey": "main", "respawnSeconds": 10, "homeRadiusStuds": 16} if self.kind == "npc"
                         else {"mapKey": "main", "respawnSeconds": 10, "homeRadiusStuds": 150, "spawnRadius": 15, "maxAlive": 3}),
            "manifestPath": self.manifest_path.relative_to(self.root).as_posix(),
            "registryPath": self.registry_path.relative_to(self.root).as_posix(),
        }

    def place(self, payload: dict) -> dict:
        monster = self._monster(payload.get("monsterSlug"))
        ready = self.readiness(str(monster["slug"]))
        if not ready["ready"]:
            raise ValueError("Monster Spawn is blocked: " + " ".join(ready["reasons"]))
        spawn_id = str(payload.get("spawnId") or "").strip().lower() or f"spawn-{uuid.uuid4().hex}"
        manifest = self._load()
        existing = manifest["records"].get(spawn_id) or {}
        identity_id = payload.get("npcDefinitionId", existing.get("npcDefinitionId"))
        if self.kind == "npc" and identity_id:
            npc_definitions.resolve_link(manifest, {"npcDefinitionId": identity_id, "monsterSlug": monster["slug"]})
        behavior = self._spawn_behavior(monster, {**existing, **payload}) if self.kind == "monster" else {}
        result = self.bridge(
            "place",
            operation_id=str(uuid.uuid4()),
            spawn_id=spawn_id,
            monster_slug=str(monster["slug"]),
            monster_name=str(monster.get("name_en") or monster["slug"]),
            map_key=str(payload.get("mapKey") or existing.get("mapKey") or "main"),
            place_id=int(payload.get("placeId") or existing.get("placeId") or 0),
            position=payload.get("position") if isinstance(payload.get("position"), dict) else existing.get("position"),
            yaw_degrees=payload.get("yawDegrees", existing.get("yawDegrees", 0)),
            spawn_radius=(payload.get("spawnRadius", existing.get("spawnRadius", 0)) if self.kind == "monster" else 0),
            max_alive=(payload.get("maxAlive", existing.get("maxAlive", 1)) if self.kind == "monster" else 1),
            enabled=payload.get("enabled", existing.get("enabled", True)),
            timeout_seconds=300,
        )
        draft = {
            **existing,
            "spawnId": spawn_id,
            "monsterSlug": str(monster["slug"]),
            "mapKey": str(result.get("mapKey") or payload.get("mapKey") or "main"),
            "placeId": int(result.get("placeId") or 0),
            "position": result.get("position") or {},
            "yawDegrees": float(result.get("yawDegrees") or 0),
            "respawnSeconds": float(payload.get("respawnSeconds", existing.get("respawnSeconds", 10))),
            "enabled": payload.get("enabled", existing.get("enabled", True)) is not False,
        }
        draft["homeRadiusStuds"] = float(payload.get("homeRadiusStuds", existing.get("homeRadiusStuds", 16 if self.kind == "npc" else 150)))
        if self.kind == "npc":
            draft.pop("spawnRadius", None)
            draft.pop("maxAlive", None)
            draft["placedAtUtc"] = utc_now()
            if identity_id:
                draft["npcDefinitionId"] = identity_id
        else:
            draft["spawnRadius"] = float(payload.get("spawnRadius", existing.get("spawnRadius", 0)))
            draft["maxAlive"] = int(payload.get("maxAlive", existing.get("maxAlive", 1)))
            draft.update(behavior)
            draft.pop("aggroRadiusStuds", None)
        return {"ok": True, "draft": draft, "studio": result, "readiness": ready}

    def register(self, payload: dict) -> dict:
        with self._lock:
            return self._register_locked(payload)

    def _register_locked(self, payload: dict) -> dict:
        manifest = self._load()
        spawn_id = str(payload.get("spawnId") or "").strip().lower()
        existing = manifest["records"].get(spawn_id) or {}
        record = self._validate({**existing, **payload})
        if self.kind == "npc":
            # Never take role authority from the placement/Studio input payload.
            if "roleId" in existing:
                record["roleId"] = existing["roleId"]
            if (not existing or existing.get("inheritLegacyDialog") is False
                    or record.get("npcDefinitionId") != existing.get("npcDefinitionId")):
                record["inheritLegacyDialog"] = False
        ready = self.readiness(record["monsterSlug"])
        if not ready["ready"]:
            raise ValueError("Monster Spawn is blocked: " + " ".join(ready["reasons"]))
        if self.kind == "npc":
            if not record.get("npcDefinitionId"):
                identity = npc_definitions.default_definition(record)
                manifest["npcDefinitions"].setdefault(identity["id"], identity)
                record["npcDefinitionId"] = identity["id"]
            npc_definitions.resolve_link(manifest, record)
        manifest["records"][record["spawnId"]] = record
        self._commit(manifest)
        try:
            monster = self._monster(record["monsterSlug"])
            studio = self.bridge(
                "upsert", operation_id=str(uuid.uuid4()), spawn_id=record["spawnId"],
                monster_slug=record["monsterSlug"], monster_name=str(monster.get("name_en") or record["monsterSlug"]),
                map_key=record["mapKey"], place_id=record["placeId"], position=record["position"],
                yaw_degrees=record["yawDegrees"],
                spawn_radius=record.get("spawnRadius", 0), max_alive=record.get("maxAlive", 1),
                enabled=record["enabled"], timeout_seconds=30,
            )
            record["studioSync"] = {
                "status": "synced", "recordFingerprint": self._fingerprint(record),
                "placeId": int(studio.get("placeId") or record["placeId"]),
                "markerPath": str(studio.get("markerPath") or ""), "syncedAtUtc": utc_now(),
            }
        except Exception as exc:
            studio = {"ok": False, "error": str(exc)}
            record["studioSync"] = {
                "status": "error", "recordFingerprint": self._fingerprint(record),
                "error": str(exc), "attemptedAtUtc": utc_now(),
            }
        manifest["records"][record["spawnId"]] = record
        self._commit(manifest)
        return {"ok": True, "record": self._record_view(record, manifest=manifest), "studio": studio}

    def set_npc_role(self, spawn_id, expected_revision, role_id):
        if self.kind != "npc" or (role_id is not False and not valid_role_id(role_id)):
            raise ValueError("Invalid NPC role")
        with self._lock:
            manifest = self._load()
            record = manifest["records"].get(spawn_id)
            if record is None or expected_revision != placement_revision(record):
                raise ValueError("Точка NPC изменилась или удалена. Обновите список.")
            if record.get("roleId") != role_id:
                record["roleId"] = role_id
                self._commit(manifest)

    def select(self, payload: dict) -> dict:
        spawn_id = str(payload.get("spawnId") or "").strip().lower()
        with self._lock:
            record = self._load()["records"].get(spawn_id)
            if not record:
                raise ValueError("Spawn is not registered; refresh the list")
            operation_id = str(uuid.uuid4())
            if self.kind == "npc":
                return self.bridge("select", operation_id=operation_id, spawn_id=spawn_id, timeout_seconds=30)
            result = self.bridge("select", operation_id=operation_id, spawn_id=spawn_id,
                                 place_id=record["placeId"], map_key=record["mapKey"], timeout_seconds=20)
            if (result.get("operationId") != operation_id or result.get("action") != "select"
                    or result.get("entityKind") != self.kind or result.get("spawnId") != spawn_id
                    or result.get("placeId") != record["placeId"] or result.get("mapKey") != record["mapKey"]
                    or result.get("selected") is not True or not result.get("markerPath")):
                raise RuntimeError("Studio did not confirm the requested zone selection")
            return {"ok": True, **result}

    def delete(self, payload: dict) -> dict:
        with self._lock:
            return self._delete_locked(payload)

    def _delete_locked(self, payload: dict) -> dict:
        manifest = self._load()
        spawn_id = str(payload.get("spawnId") or "").strip().lower()
        removed = manifest["records"].pop(spawn_id, None)
        if not removed:
            raise ValueError("Monster Spawn is not registered")
        self._commit(manifest)
        try:
            studio = self.bridge("delete", operation_id=str(uuid.uuid4()), spawn_id=spawn_id, timeout_seconds=30)
        except Exception as exc:
            studio = {"ok": False, "error": str(exc)}
        return {"ok": True, "spawnId": spawn_id, "studio": studio}

    def restore(self) -> dict:
        with self._lock:
            return self._restore_locked()

    def _restore_locked(self) -> dict:
        manifest = self._load()
        records = []
        for record in manifest["records"].values():
            monster = self._monster(record["monsterSlug"])
            records.append({**self._core(record, npc=self.kind == "npc"), "monsterName": str(monster.get("name_en") or record["monsterSlug"])})
        result = self.bridge("sync", operation_id=str(uuid.uuid4()), records=records, timeout_seconds=45)
        synced = {str(value) for value in result.get("syncedSpawnIds") or []}
        now = utc_now()
        for record in manifest["records"].values():
            if record["spawnId"] in synced:
                record["studioSync"] = {"status": "synced", "recordFingerprint": self._fingerprint(record), "syncedAtUtc": now}
        self._commit(manifest)
        return {"ok": True, "studio": result, "recordCount": len(synced), "totalRecordCount": len(records)}

    def validate(self) -> dict:
        manifest = self._load()
        errors = []
        if self.kind == "npc":
            npc_definitions.validate_catalog(manifest, self.monsters)
        for key, source in manifest["records"].items():
            try:
                row = self._validate(source)
                if key != row["spawnId"]:
                    errors.append(f"record key mismatch: {key}")
                if row.get("balanceId"):
                    continue  # planned species can exist before publication
                ready = self.readiness(row["monsterSlug"])
                if not ready["ready"]:
                    errors.append(f"{key}: {' '.join(ready['reasons'])}")
            except Exception as exc:
                errors.append(f"{key}: {exc}")
        if errors:
            raise ValueError("Monster Spawn validation failed: " + " | ".join(errors))
        return {"ok": True, "recordCount": len(manifest["records"]), "registryCurrent": True}

    def monster_usage(self, slug: str) -> list[str]:
        slug = str(slug or "").strip().lower()
        result = []
        manifest = self._load()
        for row in manifest["records"].values():
            if str(row.get("monsterSlug") or "") == slug:
                result.append(row["spawnId"])
            elif self.kind == "monster" and row.get("balanceId"):
                data = game_balance.load(self.root)
                model = self._model_for_row(self._balance_row(row["balanceId"], data), data)
                if model and model["slug"] == slug:
                    result.append(row["spawnId"])
        if self.kind == "npc":
            placed = {row.get("npcDefinitionId") for row in manifest["records"].values()}
            result.extend(row["id"] for row in manifest.get("npcDefinitions", {}).values()
                          if row["assetSlug"] == slug and row["id"] not in placed)
        return result

    def save_npc_identity(self, payload: dict):
        if self.kind != "npc" or not isinstance(payload, dict):
            raise ValueError("NPC authoring only")
        with self._lock:
            manifest = self._load()
            action = payload.get("action")
            if action == "definition":
                row = npc_definitions.save_definition(manifest, payload, self.monsters)
            elif action == "profile":
                row = npc_definitions.save_profile(manifest, payload)
            elif action == "delete-definition":
                key = payload.get("id")
                if any(record.get("npcDefinitionId") == key for record in manifest["records"].values()):
                    raise ValueError("Remove NPC placements before deleting its definition")
                row = manifest["npcDefinitions"].pop(key, None)
                if not row:
                    raise ValueError("Unknown NPC definition")
            elif action == "delete-profile":
                key = payload.get("id")
                if any(row["profileId"] == key for row in manifest["npcDefinitions"].values()):
                    raise ValueError("Profile is used by NPC definitions")
                row = manifest["npcProfiles"].pop(key, None)
                if not row:
                    raise ValueError("Unknown NPC profile")
            else:
                raise ValueError("Unknown NPC identity action")
            npc_definitions.validate_catalog(manifest, self.monsters)
            self._commit(manifest)
            return {"ok": True, "item": row}

    def _write_registry(self, manifest: dict):
        records = []
        for _, row in sorted(manifest["records"].items()):
            projected = self._core(row, npc=self.kind == "npc")
            if self.kind == "npc":
                if "roleId" in row:
                    role_id = row["roleId"]
                    if role_id is not False and not valid_role_id(role_id):
                        raise ValueError("Invalid placed NPC role")
                    projected["roleId"] = role_id
                if row.get("inheritLegacyDialog") is False:
                    projected["inheritLegacyDialog"] = False
            records.append(projected)
        identities = ({"definitions": manifest["npcDefinitions"], "profiles": manifest["npcProfiles"]}
                      if self.kind == "npc" else {})
        digest_source = {"records": records, **identities} if identities else records
        digest = hashlib.sha256(json.dumps(digest_source, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
        payload = {"schemaVersion": 1, "project": PROJECT, "sourceDigest": digest, "records": records, **identities}
        encoded = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        # Authored names/titles cannot close the Luau long-string delimiter.
        encoded = encoded.replace("]==]", r"\u005d==]")
        self.registry_path.parent.mkdir(parents=True, exist_ok=True)
        atomic_text(self.registry_path,
            "-- generated. do not edit by hand.\n"
            "local HttpService = game:GetService(\"HttpService\")\n"
            f"local data = HttpService:JSONDecode([==[{encoded}]==])\n"
            "return table.freeze(data)\n",
            newline="\n",
        )

    def _commit(self, manifest: dict):
        if self.kind == "monster":
            for record in manifest["records"].values():
                record.pop("aggroRadiusStuds", None)
        previous = self.manifest_path.read_text(encoding="utf-8")
        game_balance.atomic(self.manifest_path, json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
        try:
            self._write_registry(manifest)
        except Exception:
            game_balance.atomic(self.manifest_path, previous)
            raise
