from __future__ import annotations

from pathlib import Path
import re
import time

SCHEMA_VERSION = 2
PROJECT = "game1"
MAX_SCAN_FILES = 5000
ANIMATION_EXTENSIONS = {".rbxm", ".rbxmx"}
WEAPON_SETS = ("hands", "1hs", "2hs", "bow", "dualswords")
SKILL_ID_PATTERN = r"[a-z][a-z0-9_]{0,63}"
_FISHING_FILENAME = re.compile(r"(human_(?:male|female|common))_fishing_(control|end|fly|pull|wait)_([0-9]{2,3})")
_SKILL_CAST_SLOT = re.compile(rf"({SKILL_ID_PATTERN})_cast")
_SKILL_CAST_FILENAME = re.compile(rf"(human_(?:male|female|common))_skill_(?:({SKILL_ID_PATTERN})_)?cast_([0-9]{{2,3}})")


def is_skill_cast_slot(slot: str) -> bool:
    return slot == "cast" or _SKILL_CAST_SLOT.fullmatch(slot) is not None


def skill_animation_asset_published(asset_id, looped: bool, moderation, status: str) -> bool:
    return (not looped and status == "PUBLISHED" and str(moderation).lower() == "approved"
            and isinstance(asset_id, str) and 1 <= len(asset_id) <= 24
            and asset_id.isascii() and asset_id.isdecimal() and asset_id[0] != "0")

BASE_SLOT_CATALOG = [
    {"group": "locomotion", "slot": "idle", "label": "idle", "looped": True, "priority": "Idle"},
    {"group": "locomotion", "slot": "walk", "label": "walk", "looped": True, "priority": "Movement"},
    {"group": "locomotion", "slot": "run", "label": "run", "looped": True, "priority": "Movement"},
    {"group": "airborne", "slot": "jump_start", "label": "jump start", "looped": False, "priority": "Movement"},
    {"group": "airborne", "slot": "jump_loop", "label": "jump loop", "looped": True, "priority": "Movement"},
    {"group": "airborne", "slot": "fall", "label": "fall", "looped": True, "priority": "Movement"},
    {"group": "airborne", "slot": "land", "label": "land", "looped": False, "priority": "Movement"},
    {"group": "swimming", "slot": "swim_idle", "label": "swim idle", "looped": True, "priority": "Movement"},
    {"group": "swimming", "slot": "swim_move", "label": "swim move", "looped": True, "priority": "Movement"},
    {"group": "swimming", "slot": "swim_death", "label": "swim death", "looped": False, "priority": "Action"},
    {"group": "seated", "slot": "seated.enter", "label": "sit down", "looped": False, "priority": "Action"},
    {"group": "seated", "slot": "seated.loop", "label": "sit", "looped": True, "priority": "Movement"},
    {"group": "seated", "slot": "seated.exit", "label": "sit up", "looped": False, "priority": "Action"},
    {"group": "life", "slot": "death", "label": "death", "looped": False, "priority": "Action"},
    {"group": "life", "slot": "revive", "label": "rise after death", "looped": False, "priority": "Action"},
]

WEAPON_SLOT_CATALOG = [
    {"group": "stance", "slot": "idle", "label": "idle", "looped": True, "priority": "Idle", "variants": True},
    {"group": "stance", "slot": "combat_idle", "label": "combat idle", "looped": True, "priority": "Idle", "variants": True},
    {"group": "movement", "slot": "walk", "label": "walk", "looped": True, "priority": "Movement", "variants": True},
    {"group": "movement", "slot": "run", "label": "run", "looped": True, "priority": "Movement", "variants": True},
    {"group": "combat", "slot": "attack", "label": "attack", "looped": False, "priority": "Action", "variants": True},
    {"group": "combat", "slot": "special_attack", "label": "special attack", "looped": False, "priority": "Action", "variants": True},
]

BOW_EXTRA_SLOTS = [
    {"group": "stance", "slot": "aim", "label": "aim", "looped": True, "priority": "Movement", "variants": True},
]

EMOTION_SLOT_CATALOG = [
    {"group":"emotions","slot":name,"label":name.replace('_',' '),
     "looped":name in {'idle','combat_idle','happy','happy_sharp_caret','happy_thick_caret','sad','closed'},
     "priority":"Action2","variants":True,"execution":"skeletal" if name in {"idle","combat_idle","sad","look_around","raised_eyebrow"} else "procedural"}
    for name in ('idle','combat_idle','happy','happy_sharp_caret','happy_thick_caret','sad',
                 'blink','closed','indignant_surprise','dizzy_spiral','look_around','nausea_wave','raised_eyebrow')
]
SOCIAL_SLOT_CATALOG = [
    {"group": "social", "slot": "waiting", "label": "Warm-up / разминка", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "clap", "label": "Clap / аплодисменты", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "atk", "label": "To battle / меч вперёд 45°", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "victory", "label": "Victory / меч вверх", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "yes", "label": "Yes / согласие", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "bow", "label": "Bow / поклон", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "laugh", "label": "Laugh / смех", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "hi", "label": "Hi / приветствие", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "sad", "label": "Sad / грусть", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "dance", "label": "Dance / танец", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "no", "label": "No / отказ", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "sp_wait", "label": "Special wait 01", "looped": False,
     "priority": "Action", "variants": True},
    {"group": "social", "slot": "unaware", "label": "Unaware / недоумение", "looped": False,
     "priority": "Action", "variants": True},
]
SLOT_BY_SOCIAL = {row["slot"]: row for row in SOCIAL_SLOT_CATALOG}
FISHING_SLOT_CATALOG = [
    dict(group="fishing", slot=slot, label=slot, looped=slot == "wait",
         priority="Action", variants=True)
    for slot in ("control", "end", "fly", "pull", "wait")
]
SLOT_BY_FISHING = {row["slot"]: row for row in FISHING_SLOT_CATALOG}


def social_slots_for(character_id: str = "", gender: str = "") -> list[dict]:
    """Every Social action is authorable for Male and Female, with separate clips.

    Keep the existing function signature for snapshot, filename-rule and registration
    consumers. Gender never filters semantic Social slots; published IDs still belong
    to their own character profile in AnimationRegistry.
    """
    return list(SOCIAL_SLOT_CATALOG)


SLOT_BY_EMOTION = {row['slot']:row for row in EMOTION_SLOT_CATALOG}
SLOT_BY_BASE = {row["slot"]: row for row in BASE_SLOT_CATALOG}
SLOT_BY_WEAPON = {row["slot"]: row for row in WEAPON_SLOT_CATALOG}
SLOT_BY_BOW = {**SLOT_BY_WEAPON, **{row["slot"]: row for row in BOW_EXTRA_SLOTS}}

NAMING_EXAMPLES = [
    "human_female_hands_idle_01.rbxm -> hands / idle / 01",
    "human_female_hands_attack_01.rbxm -> hands / attack / 01",
    "human_female_1hs_attack_02.rbxm -> 1hs / attack / 02",
    "human_female_bow_aim_01.rbxm -> bow / aim / 01",
    "human_female_base_idle_01.rbxm -> base / idle / 01",
    "human_common_social_no_01.rbxm -> human / common social.no / 01 (both genders)",
    "human_male_1hs_attack_02.rbxm -> 1hs / attack / 02",
    "human_common_fishing_control_01.rbxm -> fishing / control / 01 (both genders)",
]




def filename_rule_catalog(character_id: str = "") -> list[dict]:
    """Return every canonical semantic state with the filename scanner expects.

    This is the single source of truth for the Control Center filename-rules UI.
    Variant slots use variant 01 as the canonical example and expose 01..n separately.
    """
    rows: list[dict] = []
    archetype = _safe_token(str(character_id or ""))
    filename_prefix = archetype + "_" if archetype else ""

    for definition in BASE_SLOT_CATALOG:
        slot = definition["slot"]
        rows.append({
            "scope": "base",
            "context": "base",
            "group": definition.get("group", ""),
            "state": slot,
            "label": definition.get("label", slot),
            "variants": True,
            "variantPattern": "01..n",
            "canonicalFilename": filename_prefix + _canonical_file_stem("base", "", slot, 1) + ".rbxm",
        })

    for definition in EMOTION_SLOT_CATALOG:
        slot=definition['slot']
        rows.append(dict(scope='emotions',context='emotions',group='emotions',state=slot,
            label=definition['label'],variants=True,variantPattern='01..n',
            canonicalFilename=filename_prefix+_canonical_file_stem('emotions','',slot,1)+('.animation.json' if definition['execution']=='procedural' else '.rbxmx')))

    for definition in social_slots_for(archetype):
        slot = definition["slot"]
        rows.append({
            "scope": "social", "context": "social", "group": "social", "state": slot,
            "label": definition["label"], "variants": True, "variantPattern": "01..n",
            "canonicalFilename": filename_prefix + _canonical_file_stem("social", "", slot, 1) + ".rbxm",
        })

    if archetype in {"", "human_male", "human_female", "human_common"}:
        for definition in FISHING_SLOT_CATALOG:
            slot = definition["slot"]
            rows.append(dict(scope="fishing", context="fishing", group="fishing", state=slot,
                             label=slot, variants=True, variantPattern="01..n",
                             canonicalFilename=filename_prefix + _canonical_file_stem("fishing", "", slot, 1) + ".rbxm"))
    if archetype in {"", "human_male", "human_female", "human_common"}:
        rows.append(dict(scope="skill", context="skill", group="cast", state="cast",
                         label="Shared spell cast", variants=True, variantPattern="01..n", hintOnly=True,
                         canonicalFilename="human_common_skill_cast_01.rbxm"))
        rows.append(dict(scope="skill", context="skill", group="cast", state="town_teleport_cast",
                         label="Skill ID + cast", variants=True, variantPattern="01..n", hintOnly=True,
                         canonicalFilename=(archetype or "human_common") + "_skill_town_teleport_cast_01.rbxm"))

    for weapon_set in WEAPON_SETS:
        for definition in _catalog_for_weapon(weapon_set).values():
            slot = definition["slot"]
            has_variants = True
            example_variant = 1
            rows.append({
                "scope": "weapon",
                "context": weapon_set,
                "group": definition.get("group", ""),
                "state": slot,
                "label": definition.get("label", slot),
                "variants": has_variants,
                "variantPattern": "01..n",
                "canonicalFilename": filename_prefix + _canonical_file_stem("weapon", weapon_set, slot, example_variant) + ".rbxm",
            })

    return rows

def _now() -> float:
    return time.time()


def _safe_token(value: str) -> str:
    value = re.sub(r"[^a-z0-9_]+", "_", value.lower()).strip("_")
    return re.sub(r"_+", "_", value)


def _canonical_file_stem(scope: str, weapon_set: str, slot: str, variant: int) -> str:
    """Canonical filename always carries its distinct numbered version."""
    slot_token = slot.replace(".", "_")
    suffix = f"_{variant:02d}" if variant > 0 else ""  # only for pre-migration legacy rows
    if scope == "base":
        return f"base_{slot_token}{suffix}"
    if scope == "emotions":
        return f"emotions_{slot_token}{suffix}"
    if scope in {"social", "skill", "fishing"}:
        return f"{scope}_{slot_token}{suffix}"
    return f"{weapon_set}_{slot_token}{suffix}"


def _clip_id(character_id: str, scope: str, weapon_set: str, slot: str, variant: int) -> str:
    parts = [character_id, scope]
    if weapon_set:
        parts.append(weapon_set)
    parts.extend([slot.replace(".", "_"), f"{variant:02d}"])
    return "__".join(parts)


def _binding_id(character_id: str, scope: str, weapon_set: str, slot: str, variant: int) -> str:
    return "binding__" + _clip_id(character_id, scope, weapon_set, slot, variant)


def _normalize_stem(path: Path) -> str:
    stem=path.name[:-len('.animation.json')] if path.name.endswith('.animation.json') else path.stem
    return _safe_token(stem)


def _parse_variant(value: str) -> tuple[str, int]:
    match = re.match(r"^(.*?)(?:_([0-9]{1,3}))?$", value)
    if not match:
        return value, 0
    base = match.group(1)
    raw = match.group(2)
    return base, int(raw) if raw else 0


def _catalog_for_weapon(weapon_set: str) -> dict[str, dict]:
    return SLOT_BY_BOW if weapon_set == "bow" else SLOT_BY_WEAPON


def _strip_character_prefix(stem: str, character_id: str | None) -> str:
    character = _safe_token(str(character_id or ""))
    prefix = character + "_" if character else ""
    if prefix and stem.startswith(prefix):
        return stem[len(prefix):]
    return stem


def normalize_manual_binding(scope: str, weapon_set: str, slot: str, variant: int | str = 1) -> dict:
    scope = _safe_token(str(scope or ""))
    weapon_set = _safe_token(str(weapon_set or ""))
    if scope == "skill":
        cast_slot = str(slot or "")
        if weapon_set or not is_skill_cast_slot(cast_slot):
            raise ValueError("invalid skill animation slot")
        if type(variant) is not int and not (isinstance(variant, str) and re.fullmatch(r"[0-9]{1,3}", variant)):
            raise ValueError("invalid skill animation variant")
        number = int(variant)
        if not 1 <= number <= 999:
            raise ValueError("invalid skill animation variant")
        return dict(scope="skill", weaponSet="", slot=cast_slot, variant=number,
                    group="cast", label=cast_slot, looped=False, priority="Action", variants=True)
    if scope == "fishing":
        fish_slot = str(slot or "")
        if weapon_set or fish_slot not in SLOT_BY_FISHING:
            raise ValueError("invalid fishing animation slot")
        if type(variant) is not int and not (isinstance(variant, str) and re.fullmatch(r"[0-9]{1,3}", variant)):
            raise ValueError("invalid fishing animation variant")
        number = int(variant)
        if not 1 <= number <= 999:
            raise ValueError("invalid fishing animation variant")
        return dict(scope="fishing", weaponSet="", variant=number, **SLOT_BY_FISHING[fish_slot])
    slot = _safe_token(str(slot or "")).replace("seated_enter", "seated.enter").replace("seated_loop", "seated.loop").replace("seated_exit", "seated.exit")
    try:
        variant_number = max(1, int(variant or 1))
    except (TypeError, ValueError):
        variant_number = 1

    if scope == "base":
        if slot not in SLOT_BY_BASE:
            raise ValueError(f"unknown base animation slot: {slot}")
        definition = SLOT_BY_BASE[slot]
        return {"scope": "base", "weaponSet": "", "slot": slot, "variant": variant_number, **definition}

    if scope == 'emotions':
        if slot not in SLOT_BY_EMOTION:raise ValueError('unknown emotion slot: '+slot)
        return {'scope':'emotions','weaponSet':'','slot':slot,'variant':variant_number,**SLOT_BY_EMOTION[slot]}
    if scope == "social":
        if slot not in SLOT_BY_SOCIAL:
            raise ValueError(f"unknown social animation slot: {slot}")
        return {"scope": "social", "weaponSet": "", "slot": slot, "variant": variant_number, **SLOT_BY_SOCIAL[slot]}
    if scope != "weapon":
        raise ValueError("animation scope must be base, weapon, social, emotions, skill or fishing")
    if weapon_set not in WEAPON_SETS:
        raise ValueError(f"unknown weapon animation set: {weapon_set}")
    catalog = _catalog_for_weapon(weapon_set)
    if slot not in catalog:
        raise ValueError(f"slot {slot} is not available for {weapon_set}")
    definition = catalog[slot]
    variant_number = max(1, variant_number)
    return {"scope": "weapon", "weaponSet": weapon_set, "slot": slot, "variant": variant_number, **definition}


def classify_animation(path: Path, character_id: str | None = None) -> dict | None:
    """Map explicit _01/_02/... filenames to one semantic slot per version."""
    fishing = _FISHING_FILENAME.fullmatch(path.stem)
    if fishing:
        owner, slot, raw_variant = fishing.groups()
        variant = int(raw_variant)
        if (path.suffix.lower() not in ANIMATION_EXTENSIONS or not variant
                or raw_variant != f"{variant:02d}"
                or (character_id is not None and owner != character_id)):
            return None
        return normalize_manual_binding("fishing", "", slot, variant)
    match = _SKILL_CAST_FILENAME.fullmatch(path.stem)
    if match:
        owner, skill_id, raw_variant = match.groups()
        variant = int(raw_variant)
        if (path.suffix.lower() not in ANIMATION_EXTENSIONS or not variant
                or raw_variant != f"{variant:02d}" or (not skill_id and owner != "human_common")
                or (character_id is not None and owner != character_id)):
            return None
        return normalize_manual_binding("skill", "", skill_id + "_cast" if skill_id else "cast", variant)
    stem = _strip_character_prefix(_normalize_stem(path), character_id)
    if not stem:
        return None
    base, variant = _parse_variant(stem)
    if variant < 1:
        # New imports must be versioned. Historical unversioned bindings are
        # converted by the migration without touching their Roblox Asset IDs.
        # Legacy reference-form attacks are handled below.
        pass
    if variant >= 1 and base.startswith('emotions_'):
        slot = base[len('emotions_'):]
        if slot in SLOT_BY_EMOTION:
            return normalize_manual_binding('emotions', '', slot, variant)
        return None
    if variant >= 1 and base.startswith('social_'):
        slot = base[len('social_'):]
        if slot in SLOT_BY_SOCIAL:
            return normalize_manual_binding('social', '', slot, variant)
        return None

    base_aliases = {
        "idle": "idle", "base_idle": "idle", "walk": "walk", "base_walk": "walk",
        "run": "run", "base_run": "run", "jump_start": "jump_start",
        "base_jump_start": "jump_start", "jump_loop": "jump_loop",
        "base_jump_loop": "jump_loop", "fall": "fall", "falling": "fall",
        "base_fall": "fall", "land": "land", "base_land": "land",
        "sitdown": "seated.enter", "sit_down": "seated.enter",
        "seated_enter": "seated.enter", "base_seated_enter": "seated.enter",
        "sit": "seated.loop", "sitwait": "seated.loop", "sit_wait": "seated.loop",
        "seated_loop": "seated.loop", "base_seated_loop": "seated.loop",
        "situp": "seated.exit", "sit_up": "seated.exit", "stand": "seated.exit",
        "seated_exit": "seated.exit", "base_seated_exit": "seated.exit",
        "swim_idle": "swim_idle", "base_swim_idle": "swim_idle",
        "swim_move": "swim_move", "base_swim_move": "swim_move",
        "swim_death": "swim_death", "base_swim_death": "swim_death",
        "death": "death", "die": "death", "base_death": "death",
        "revive": "revive", "rise": "revive", "resurrection": "revive", "base_revive": "revive",
    }
    if variant >= 1 and base in base_aliases:
        return normalize_manual_binding('base', '', base_aliases[base], variant)

    for weapon_set in WEAPON_SETS:
        prefix = weapon_set + "_"
        if not base.startswith(prefix) or variant < 1:
            continue
        slot = {
            "idle": "idle", "combat_idle": "combat_idle", "attack_wait": "combat_idle",
            "walk": "walk", "run": "run", "attack": "attack",
            "special_attack": "special_attack", "aim": "aim",
        }.get(base[len(prefix):])
        catalog = _catalog_for_weapon(weapon_set)
        if slot in catalog:
            return normalize_manual_binding('weapon', weapon_set, slot, variant)

    return None
