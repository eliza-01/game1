"""Build the isolated RobloxLineage comparison catalog. Python standard library only."""
import argparse
from collections import Counter
from fractions import Fraction
from hashlib import sha256
import json
import math
from pathlib import Path
import re
import tempfile

CATALOG = Path(__file__).with_name("catalog.json")
SOURCES = {
    "weapons": ("system/combat-v2/data/normalized/weapons.json", "items"),
    "weaponClientMetadata": ("assets/reference/interlude/weapongrp-weapons.json", "records"),
    "monsters": ("assets/monster-database/interlude-monsters.json", "monsters"),
    "humanFighter": ("system/combat-v2/data/normalized/class-stats-1-80.json", "rows"),
}
CLASS_CODES = {
    "BIGBLUNT": 2, "BIGSWORD": 1, "BLUNT": 2, "BOW": 6, "DAGGER": 3,
    "DUAL": 8, "DUALFIST": 5, "ETC": 7, "POLE": 4, "SWORD": 1,
}
BODYPART_CODES = {"rhand": 7, "lrhand": 14}
GRADES = ("none", "d", "c", "b", "a", "s")
SPECIAL_WEAPON_NAME = re.compile(
    r"monster(?:s)?\s+only|\bchrono\b|\bevent\b|"
    r"\btrap\b|\bblowgun\b|^giant cannon$|^bouquet$",
    re.IGNORECASE,
)
WEAPON_FIELDS = (
    "id", "name", "weaponType", "grade", "bodypart", "pAtk", "mAtk",
    "attackSpeed", "critical", "randomDamagePercent", "weaponDelayMs",
    "weaponDelayProvenance", "sourceFile",
)
MONSTER_FIELDS = (
    "attack", "baseAttackIntervalMs", "magicAttack", "magicResistance",
    "healthRegeneration", "criticalChancePercent", "attackSpeed",
)
FIGHTER_FIELDS = ("rawHP", "attack", "magicAttack", "armor", "magicResistance")


def read_sources(root):
    datasets, provenance = {}, {}
    for key, (relative, field) in SOURCES.items():
        raw = (root / relative).read_bytes()
        src = json.loads(raw)
        rows = src[field]
        if src["schemaVersion"] != 1 or not isinstance(rows, list) or not rows:
            raise ValueError(f"{relative}: unsupported or empty source")
        datasets[key] = rows
        provenance[key] = {
            "path": relative, "sha256": sha256(raw).hexdigest(),
            "schemaVersion": src["schemaVersion"], "records": len(rows),
        }
    return datasets, provenance


def _positive(value):
    return type(value) in (int, float) and math.isfinite(value) and value > 0


def _keyed(rows, key):
    result = {}
    for row in rows:
        identity = row[key]
        if type(identity) is not int or identity <= 0 or identity in result:
            raise ValueError(f"Invalid or duplicate source {key}: {identity}")
        result[identity] = row
    return result


def weapon_exclusion(row, client):
    """Eligibility, not a reconstruction of unlocks absent from these sources."""
    cls = row["weaponType"]
    if cls not in CLASS_CODES:
        return "nonstandard_weapon_class"
    if row["bodypart"] not in BODYPART_CODES:
        return "not_a_player_hand"
    if not all(_positive(row[field]) for field in ("pAtk", "attackSpeed", "weaponDelayMs")):
        return "no_positive_attack_or_timing"
    if SPECIAL_WEAPON_NAME.search(row["name"]) or row["pAtk"] == row["mAtk"] == 1:
        return "labeled_special_or_cosmetic"
    if client is None:
        return "no_client_counterpart"
    if (client["weapon_type_code"] != CLASS_CODES[cls]
            or client["body_part"] != BODYPART_CODES[row["bodypart"]]
            or client["handness"] == 6 or not client["model_components"]):
        return "conflicting_equipment_metadata"
    if client["p_atk"] != row["pAtk"]:
        return "conflicting_physical_attack"
    if row["grade"] not in GRADES:
        return "unknown_grade"
    return None


def _weakest(current, candidates, key):
    score = (current["pAtk"], current["id"])
    if key not in candidates or score < (candidates[key]["pAtk"], candidates[key]["id"]):
        candidates[key] = {field: current[field] for field in WEAPON_FIELDS}


def select_weapons(rows, clients):
    client_by_id = _keyed(clients, "item_id")
    classes, bands, rejected = {}, {}, Counter()
    for item in _keyed(rows, "id").values():
        reason = weapon_exclusion(item, client_by_id.get(item["id"]))
        if reason is None:
            cls = item["weaponType"]
            _weakest(item, classes, cls)
            _weakest(item, bands, (cls, item["grade"]))
        else:
            rejected[reason] += 1
    return (
        [classes[name] for name in sorted(classes)],
        [bands[key] for key in sorted(bands, key=lambda x: (x[0], GRADES.index(x[1])))],
        dict(sorted(rejected.items())),
    )


def physical_dps(combat):
    # Compare exact source Decimal-spelling ratios without output-rounding ties.
    return Fraction(str(combat["attack"])) * 1000 / Fraction(str(combat["baseAttackIntervalMs"]))


def _ordinary(monster):
    return (monster["archetype"] == "Monster" and monster["bossRank"] is None
            and bool(monster["spawns"]) and _positive(monster["rewards"]["experience"]))


def _strongest(monster, candidates):
    c = monster["combat"]
    score = (c["maxHp"], physical_dps(c), -monster["npcId"])
    level = monster["level"]
    if level not in candidates or score > candidates[level][0]:
        candidates[level] = (score, monster)


def _monster_row(monster):
    c = monster["combat"]
    return {
        **{key: monster[key] for key in ("npcId", "name", "level", "archetype", "bossRank")},
        "effectiveHp": c["maxHp"],
        **{key: c[key] for key in MONSTER_FIELDS},
        "physicalDps": round(float(physical_dps(c)), 6),
        "spawnCount": len(monster["spawns"]),
        "experience": monster["rewards"]["experience"],
    }


def select_monsters(rows):
    primary, overall = {}, {}
    counts = Counter()
    source_levels = set()
    for monster in _keyed(rows, "npcId").values():
        level, c = monster["level"], monster["combat"]
        if type(level) is not int or level < 1:
            raise ValueError(f'invalid monster level at {monster["npcId"]}')
        source_levels.add(level)
        if not all(_positive(c[key]) for key in ("maxHp", "attack", "baseAttackIntervalMs")):
            continue
        _strongest(monster, overall)
        counts["usableOverallRows"] += 1
        if _ordinary(monster):
            _strongest(monster, primary)
            counts["usableOrdinaryRows"] += 1
    levels = set(range(min(source_levels), max(source_levels) + 1))
    coverage = {
        "sourceLevelRange": [min(source_levels), max(source_levels)],
        "missingOrdinaryLevels": sorted(levels - primary.keys()),
        "missingOverallLevels": sorted(levels - overall.keys()),
        **counts,
    }
    return (
        [_monster_row(primary[level][1]) for level in sorted(primary)],
        [_monster_row(overall[level][1]) for level in sorted(overall)],
        coverage,
    )


def select_human_fighter(rows):
    selected = []
    for row in rows:
        if row["classId"] == 0 and row["professionId"] == "human-fighter":
            selected.append({
                **{field: row[field] for field in ("level", "levelModifier", "isNormallyAvailable")},
                **{field: row["levelBaseStats"][field] for field in FIGHTER_FIELDS},
            })
    if not selected or len({row["level"] for row in selected}) != len(selected):
        raise ValueError("Human Fighter progression is empty or ambiguous")
    return sorted(selected, key=lambda x: x["level"])


def build(root):
    data, sources = read_sources(root)
    weapons, grade_bands, rejected = select_weapons(data["weapons"], data["weaponClientMetadata"])
    monsters, overall, coverage = select_monsters(data["monsters"])
    fighter = select_human_fighter(data["humanFighter"])
    return {
        "schemaVersion": 1,
        "purpose": "offline-test-reference-only",
        "sourceProject": "RobloxLineage",
        "sources": sources,
        "weapons": weapons,
        "weakestByClassAndGrade": grade_bands,
        "monsters": monsters,
        "strongestOverallByLevel": overall,
        "humanFighter": fighter,
        "coverage": {
            "weaponClasses": [x["weaponType"] for x in weapons],
            "missingCombatClasses": sorted(CLASS_CODES.keys() - {x["weaponType"] for x in weapons}),
            "excludedWeaponRows": rejected,
            **coverage,
        },
    }


def encode(data):
    return (json.dumps(data, ensure_ascii=False, indent=2, allow_nan=False) + "\n").encode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True, help="Local RobloxLineage project root")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--check", action="store_true", help="Compare deterministic output (default)")
    action.add_argument("--write", action="store_true", help="Replace only this offline catalog.json")
    args = parser.parse_args()
    rendered = encode(build(args.source.resolve(strict=True)))
    if args.write:
        temp = None
        try:
            with tempfile.NamedTemporaryFile(dir=CATALOG.parent, delete=False) as out:
                temp = Path(out.name)
                out.write(rendered)
            temp.replace(CATALOG)
        finally:
            if temp is not None:
                temp.unlink(missing_ok=True)
    elif not CATALOG.is_file() or CATALOG.read_bytes() != rendered:
        parser.exit(1, "catalog.json is absent or differs from the exact selected source rows\n")
    print("RobloxLineage offline catalog: " + ("written" if args.write else "source parity OK"))


if __name__ == "__main__":
    main()
