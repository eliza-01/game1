"""NPC identities and reusable behavior profiles, independent of placement.

Stored beside spawn records in the same atomic authoring manifest. Asset defaults
remain the existing species/asset profile owner; named profiles never mutate it.
"""
from __future__ import annotations

import math
import re
import uuid
from copy import deepcopy

ASSET_DEFAULT = "asset_default"
STAT_DEFAULTS = {"MaxHP": 100, "Damage": 10, "Defense": 0, "AttackSpeed": 100,
                 "RunSpeed": 50, "CritChance": 0}
BEHAVIOR_DEFAULTS = {"retaliateWhenAttacked": False, "attackRadiusStuds": 3}
PRESETS = {
    "civilian": {"name": "Civilian", "stats": {**STAT_DEFAULTS, "Damage": 0},
                 "behavior": dict(BEHAVIOR_DEFAULTS)},
    "city_guard": {"name": "City Guard", "stats": {**STAT_DEFAULTS, "MaxHP": 1000, "Damage": 30,
                   "AttackSpeed": 180, "RunSpeed": 100, "CritChance": 10},
                   "behavior": {"retaliateWhenAttacked": True, "attackRadiusStuds": 10}},
    "elite_guard": {"name": "Elite Guard", "stats": {**STAT_DEFAULTS, "MaxHP": 3000, "Damage": 75,
                    "Defense": 10, "AttackSpeed": 200, "RunSpeed": 110, "CritChance": 20},
                    "behavior": {"retaliateWhenAttacked": True, "attackRadiusStuds": 10}},
}


def _text(value, label, maximum=80, *, required=False):
    if not isinstance(value, str):
        raise ValueError(f"{label} must be text")
    value = value.strip()
    if len(value) > maximum or any(ord(char) < 32 or ord(char) == 127 for char in value):
        raise ValueError(f"{label} must be single-line text up to {maximum} characters")
    if required and not value:
        raise ValueError(f"{label} is required")
    return value


def _fields(values, defaults, *, complete=False):
    if not isinstance(values, dict) or set(values) - set(defaults):
        raise ValueError("Unknown NPC profile fields")
    if complete and set(values) != set(defaults):
        raise ValueError("A shared profile must define every supported field")
    result = {}
    for key, value in values.items():
        if type(defaults[key]) is bool:
            if type(value) is not bool:
                raise ValueError(f"{key} must be boolean")
        else:
            minimum = 1 if key in {"MaxHP", "AttackSpeed"} else 0
            maximum = 100 if key == "CritChance" else 10000 if key == "attackRadiusStuds" else 1e9
            if type(value) not in (int, float) or not math.isfinite(value) or not minimum <= value <= maximum:
                raise ValueError(f"{key} must be finite and in {minimum}..{maximum}")
        result[key] = value
    return result


def default_definition(record):
    return {"id": "npc_" + record["spawnId"][6:].replace("-", "_"),
            "assetSlug": record["monsterSlug"], "name": "", "title": "",
            "profileId": ASSET_DEFAULT, "stats": {}, "behavior": {}}


def migrate(manifest):
    """One unique identity per old spawn, preserving asset name and all stats."""
    changed = False
    if "npcProfiles" not in manifest:
        manifest["npcProfiles"] = deepcopy(PRESETS)
        changed = True
    if "npcDefinitions" not in manifest:
        manifest["npcDefinitions"] = {}
        changed = True
    definitions = manifest["npcDefinitions"]
    if not isinstance(definitions, dict) or not isinstance(manifest["npcProfiles"], dict):
        raise ValueError("Invalid NPC identity catalog")
    for record in manifest["records"].values():
        if not record.get("npcDefinitionId"):
            definition = default_definition(record)
            if definition["id"] in definitions and definitions[definition["id"]] != definition:
                raise ValueError("NPC migration identity collision: " + definition["id"])
            definitions[definition["id"]] = definition
            record["npcDefinitionId"] = definition["id"]
            changed = True
    return changed


def resolve_link(manifest, record):
    definition = manifest.get("npcDefinitions", {}).get(record.get("npcDefinitionId"))
    if definition is None or definition["assetSlug"] != record["monsterSlug"]:
        raise ValueError("NPC definition missing or asset mismatch")
    if definition["profileId"] != ASSET_DEFAULT and definition["profileId"] not in manifest.get("npcProfiles", {}):
        raise ValueError("NPC profile missing")
    return definition


def asset_defaults(asset):
    return {"stats": {**STAT_DEFAULTS, **{k: v for k, v in asset.get("stats", {}).items() if k in STAT_DEFAULTS}},
            "behavior": {**BEHAVIOR_DEFAULTS, **{k: v for k, v in asset.get("behavior", {}).items() if k in BEHAVIOR_DEFAULTS}}}


def effective(manifest, definition, asset):
    base = asset_defaults(asset) if definition["profileId"] == ASSET_DEFAULT else manifest["npcProfiles"][definition["profileId"]]
    return {key: {**base[key], **definition[key]} for key in ("stats", "behavior")}


def save_definition(manifest, payload, assets):
    definitions = manifest["npcDefinitions"]
    key = payload.get("id") or "npc_" + uuid.uuid4().hex
    if not isinstance(key, str) or not re.fullmatch(r"npc_[a-z0-9_]{12,64}", key):
        raise ValueError("Invalid NPC definition ID")
    old = definitions.get(key)
    slug = payload.get("assetSlug")
    if not isinstance(slug, str) or not assets.get(slug):
        raise ValueError("Choose a registered NPC asset")
    if old and old["assetSlug"] != slug:
        raise ValueError("A registered NPC keeps its asset identity; create a new definition to change asset")
    profile = payload.get("profileId", ASSET_DEFAULT)
    if not isinstance(profile, str) or (profile != ASSET_DEFAULT and profile not in manifest["npcProfiles"]):
        raise ValueError("Choose a registered NPC profile")
    row = {"id": key, "assetSlug": slug, "name": _text(payload.get("name", ""), "Name"),
           "title": _text(payload.get("title", ""), "Title"), "profileId": profile,
           "stats": _fields(payload.get("stats", {}), STAT_DEFAULTS),
           "behavior": _fields(payload.get("behavior", {}), BEHAVIOR_DEFAULTS)}
    definitions[key] = row
    return row


def save_profile(manifest, payload):
    key = payload.get("id") or "profile_" + uuid.uuid4().hex
    if not isinstance(key, str) or not re.fullmatch(r"[a-z][a-z0-9_]{1,63}", key) or key == ASSET_DEFAULT:
        raise ValueError("Invalid NPC profile ID")
    row = {"name": _text(payload.get("name", ""), "Profile name", required=True),
           "stats": _fields(payload.get("stats", {}), STAT_DEFAULTS, complete=True),
           "behavior": _fields(payload.get("behavior", {}), BEHAVIOR_DEFAULTS, complete=True)}
    manifest["npcProfiles"][key] = row
    return {"id": key, **row}


def validate_catalog(manifest, assets):
    profiles = manifest["npcProfiles"]
    definitions = manifest["npcDefinitions"]
    # Validate in copies: never normalize or silently repair live authored data.
    checked = {"npcProfiles": {}, "npcDefinitions": {}}
    for key, row in profiles.items():
        save_profile(checked, {**row, "id": key})
    asset_rows = {row["slug"]: row for row in assets.list()} if definitions else {}
    for key, row in definitions.items():
        if key != row.get("id"):
            raise ValueError("NPC definition key mismatch: " + key)
        save_definition(checked, row, asset_rows)
    for record in manifest["records"].values():
        resolve_link(manifest, record)
