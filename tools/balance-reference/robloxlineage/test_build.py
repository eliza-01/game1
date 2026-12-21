from collections import defaultdict
from copy import deepcopy
from fractions import Fraction
from hashlib import sha256
import argparse
import json
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode = True
import build


def weapon(id=1, **overrides):
    return {
        "id": id, "name": "Short Sword", "weaponType": "SWORD", "grade": "none",
        "bodypart": "rhand", "pAtk": 8, "mAtk": 6, "attackSpeed": 379,
        "critical": 8, "randomDamagePercent": 10, "weaponDelayMs": 1319.261214,
        "weaponDelayProvenance": "derived: 500000 / attackSpeed", "sourceFile": "fixture",
        **overrides,
    }


def client(row, **overrides):
    return {
        "item_id": row["id"], "body_part": 7, "weapon_type_code": 1,
        "handness": 1, "p_atk": row["pAtk"], "model_components": ["structural-match"],
        **overrides,
    }


def mob(id, *, hp=100, attack=10, delay=1000, level=1, name="Monster", **overrides):
    return {
        "npcId": id, "name": name, "archetype": "Monster", "bossRank": None, "level": level,
        "spawns": [{}], "rewards": {"experience": 1},
        "combat": {
            "maxHp": hp, "attack": attack, "baseAttackIntervalMs": delay,
            "magicAttack": 2, "magicResistance": 3, "healthRegeneration": 4,
            "criticalChancePercent": 5, "attackSpeed": 6,
        },
        **overrides,
    }


class SelectionFixture(unittest.TestCase):
    def test_select_whole_weakest_row_and_exact_grade(self):
        rows = [weapon(9, pAtk=8, critical=16), weapon(2, pAtk=8, critical=7), weapon(4, pAtk=13, grade="d")]
        clients = [client(row) for row in rows]
        primary, bands, rejects = build.select_weapons(rows, clients)
        self.assertEqual(primary, [rows[1]])
        self.assertEqual(bands, [rows[1], rows[2]])
        self.assertEqual(rejects, {})
        self.assertEqual((primary, bands, rejects), build.select_weapons(rows[::-1], clients[::-1]))

    def test_exclude_special_missing_and_source_disagreements(self):
        known = weapon(1)
        cases = [
            (weapon(2, pAtk=0), {}, "no_positive_attack_or_timing"),
            (weapon(3, weaponDelayMs=None), {}, "no_positive_attack_or_timing"),
            (weapon(4, name="For Monsters Only (Sword)"), {}, "labeled_special_or_cosmetic"),
            (weapon(5, name="Salvation Bow", pAtk=1, mAtk=1), {}, "labeled_special_or_cosmetic"),
            (weapon(6, weaponType="FISHINGROD"), {}, "nonstandard_weapon_class"),
            (weapon(7, pAtk=1), {"p_atk": 30000}, "conflicting_physical_attack"),
            (weapon(8, weaponType="BOW"), {"weapon_type_code": 3}, "conflicting_equipment_metadata"),
            (weapon(9), {"model_components": []}, "conflicting_equipment_metadata"),
        ]
        for row, changes, reason in cases:
            with self.subTest(id=row["id"]):
                self.assertEqual(build.weapon_exclusion(row, client(row, **changes)), reason)
        self.assertEqual(build.weapon_exclusion(known, None), "no_client_counterpart")
        self.assertIsNone(build.weapon_exclusion(weapon(10, pAtk=1), client(weapon(10, pAtk=1))))

    def test_monster_comparator_first_hp_then_exact_dps_then_stable_id(self):
        rows = [
            mob(1, hp=88, attack=999), mob(9, hp=99, attack=4, delay=500),
            mob(8, hp=99, attack=2, delay=250), mob(2, hp=99, attack=3, delay=1000),
            mob(100, level=3, attack=1), mob(200, level=4, hp=1250, bossRank="raid"),
            mob(300, level=4, hp=800, spawns=[]), mob(400, level=4, hp=900, rewards={"experience": 0}),
            mob(500, level=4, hp=700, archetype="FestivalMonster"),
            mob(600, level=4, hp=10000, delay=0),
        ]
        ordinary, overall, coverage = build.select_monsters(rows)
        self.assertEqual([x["npcId"] for x in ordinary], [8, 100])
        self.assertEqual([x["npcId"] for x in overall], [8, 100, 200])
        self.assertEqual(ordinary[0]["physicalDps"], 8)
        self.assertEqual(ordinary[0]["attack"], 2)
        self.assertEqual(ordinary[0]["effectiveHp"], 99)
        self.assertEqual(coverage["missingOrdinaryLevels"], [2, 4])
        self.assertEqual(coverage["missingOverallLevels"], [2])
        self.assertEqual((ordinary, overall, coverage), build.select_monsters(rows[::-1]))

    def test_dps_compares_before_rounding(self):
        rows = [mob(1, attack=1.00000001), mob(2, attack=1.00000002)]
        primary, _, _ = build.select_monsters(rows)
        self.assertEqual((primary[0]["npcId"], primary[0]["physicalDps"]), (2, 1.0))

    def test_collision_is_not_overwritten(self):
        with self.assertRaisesRegex(ValueError, "duplicate source npcId"):
            build.select_monsters([mob(1), mob(1)])
        with self.assertRaisesRegex(ValueError, "duplicate source id"):
            build.select_weapons([weapon(1), weapon(1)], [client(weapon(1))])

    def test_fighter_is_exact_class_not_all_human_profiles(self):
        base = {
            "classId": 0, "professionId": "human-fighter", "level": 1,
            "isNormallyAvailable": True, "levelModifier": .9,
            "levelBaseStats": dict(rawHP=80, attack=3.6, magicAttack=2.43, armor=64.8, magicResistance=42.3),
        }
        higher = {**deepcopy(base), "level": 2, "isNormallyAvailable": False}
        others = [{**base, "classId": 1}, {**base, "professionId": "not-human-fighter"}]
        out = build.select_human_fighter([higher, *others, base])
        self.assertEqual([r["level"] for r in out], [1, 2])
        self.assertEqual(out[0]["rawHP"], 80)
        self.assertFalse(out[1]["isNormallyAvailable"])
        self.assertNotIn("attackSpeed", out[0])


class PortableCatalog(unittest.TestCase):
    def test_offline_artifact_shape_and_baseline_consistency(self):
        raw = build.CATALOG.read_bytes()
        rows = json.loads(raw)
        self.assertEqual(raw, build.encode(rows))
        self.assertEqual(rows["purpose"], "offline-test-reference-only")
        self.assertEqual(len({x["weaponType"] for x in rows["weapons"]}), len(rows["weapons"]))
        self.assertEqual(set(rows["sources"]), set(build.SOURCES))
        for source in rows["sources"].values():
            self.assertRegex(source["sha256"], r"^[a-f0-9]{64}$")
            self.assertFalse(Path(source["path"]).is_absolute())
        for field in ("monsters", "strongestOverallByLevel", "humanFighter"):
            self.assertEqual([x["level"] for x in rows[field]], sorted({x["level"] for x in rows[field]}))
        self.assertFalse(any(x["bossRank"] is not None or not x["spawnCount"] or x["experience"] <= 0
                             for x in rows["monsters"]))
        for weapon_row in rows["weapons"]:
            self.assertIn(weapon_row, rows["weakestByClassAndGrade"])


def assert_real_source(root):
    """Independently recompute peak candidates and verify copied values directly."""
    datasets, prov = build.read_sources(root)
    out = json.loads(build.CATALOG.read_bytes())
    for key, source in out["sources"].items():
        assert source["sha256"] == sha256((root / source["path"]).read_bytes()).hexdigest() == prov[key]["sha256"]
    assert build.encode(build.build(root)) == build.CATALOG.read_bytes()
    sources = {x["id"]: x for x in datasets["weapons"]}
    clients = {x["item_id"]: x for x in datasets["weaponClientMetadata"]}
    bands = defaultdict(list)
    classes = defaultdict(list)
    for row in sources.values():
        if build.weapon_exclusion(row, clients.get(row["id"])) is None:
            bands[row["weaponType"], row["grade"]].append(row)
            classes[row["weaponType"]].append(row)
    for key, pools, field in (
        (lambda x: x["weaponType"], classes, "weapons"),
        (lambda x: (x["weaponType"], x["grade"]), bands, "weakestByClassAndGrade"),
    ):
        assert {key(x) for x in out[field]} == set(pools)
        for row in out[field]:
            winner = sorted(pools[key(row)], key=lambda x: (x["pAtk"], x["id"]))[0]
            assert row == {k: winner[k] for k in build.WEAPON_FIELDS}
    for field in ("monsters", "strongestOverallByLevel"):
        candidates = defaultdict(list)
        for row in datasets["monsters"]:
            c = row["combat"]
            if not all(c[key] and c[key] > 0 for key in ("maxHp", "attack", "baseAttackIntervalMs")):
                continue
            if field == "monsters" and (row["archetype"] != "Monster" or row["bossRank"] is not None
                                       or not row["spawns"] or not row["rewards"]["experience"] > 0):
                continue
            candidates[row["level"]].append(row)
        assert [x["level"] for x in out[field]] == sorted(candidates)
        for row in out[field]:
            winner = min(candidates[row["level"]], key=lambda x: (
                -x["combat"]["maxHp"],
                -1000 * Fraction(str(x["combat"]["attack"])) / x["combat"]["baseAttackIntervalMs"],
                x["npcId"],
            ))
            assert row["npcId"] == winner["npcId"] and row["effectiveHp"] == winner["combat"]["maxHp"]
            assert all(row[k] == winner["combat"][k] for k in build.MONSTER_FIELDS)
    by_level = {r["level"]: r for r in datasets["humanFighter"] if r["classId"] == 0}
    assert [r["level"] for r in out["humanFighter"]] == sorted(by_level)
    for row in out["humanFighter"]:
        source = by_level[row["level"]]
        assert source["professionId"] == "human-fighter"
        assert all(row[k] == source["levelBaseStats"][k] for k in build.FIGHTER_FIELDS)
    print("Source parity, eligibility and independent complete-row winners: OK")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Isolated selection regression and optional exact source parity")
    parser.add_argument("--source", type=Path)
    args = parser.parse_args()
    suite = unittest.defaultTestLoader.loadTestsFromModule(sys.modules[__name__])
    if not unittest.TextTestRunner(verbosity=2).run(suite).wasSuccessful():
        sys.exit(1)
    if args.source:
        assert_real_source(args.source.resolve(strict=True))
