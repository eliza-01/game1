from __future__ import annotations

from services.projection_io import atomic_text

from pathlib import Path
import json
import math
import time
import uuid

PROJECT = "game1"
SCHEMA_VERSION = 2

EVENT_CATALOGS = {
    "characters": [{"name": "HitEnd", "label": "hit end"}],
    "bows": [{"name": "Release", "label": "release arrow"}],
    "dualswords": [{"name": "HitFirst", "label": "first hit"}, {"name": "HitEnd", "label": "second hit"}],
    "monsters": [
        {"name": "Hit", "label": "hit"},
    ],
}
ALL_EVENT_NAMES = ("HitEnd", "Hit", "Release", "HitFirst")
SPLIT_FINAL_DAMAGE_CLIPS = frozenset({
    "human_male__weapon__hands__attack__01",
    "human_female__weapon__hands__attack__01",
})


def event_catalog_for_subject(subject_type: str) -> list[dict]:
    return list(EVENT_CATALOGS.get(str(subject_type or ""), []))


def catalog_subject(subject_type: str, weapon_set: str, clip_id: str = "") -> str:
    if subject_type == 'characters':
        if weapon_set == 'bow': return 'bows'
        if weapon_set == 'dualswords' or clip_id in SPLIT_FINAL_DAMAGE_CLIPS: return 'dualswords'
    return subject_type


def event_names_for_subject(subject_type: str, weapon_set: str = "", clip_id: str = "") -> set[str]:
    return {str(row["name"]) for row in event_catalog_for_subject(catalog_subject(subject_type, weapon_set, clip_id))}


class TimelineStore:
    def __init__(self, root: Path, characters, animations, monsters, monster_animations):
        self.root = root.resolve()
        self.characters = characters
        self.animations = animations
        self.monsters = monsters
        self.monster_animations = monster_animations
        self.manifest_path = self.root / "assets/manifests/attack-timelines.json"
        self.runtime_path = self.root / "src/shared/combat/AttackTimelineData.luau"
        self.sessions: dict[str, dict] = {}
        self._ensure_manifest()
        self.export_runtime()

    def _ensure_manifest(self) -> None:
        if self.manifest_path.is_file():
            return
        self._write_manifest({
            "schemaVersion": SCHEMA_VERSION,
            "project": PROJECT,
            "timelines": [
                {
                    "clipId": "human_female__weapon__1hs__attack__01",
                    "duration": 1.866666674,
                    "events": {
                        "HitEnd": {"normalizedTime": 0.50},
                    },
                },
                {
                    "clipId": "human_female__weapon__1hs__attack__02",
                    "duration": 1.866666674,
                    "events": {
                        "HitEnd": {"normalizedTime": 0.50},
                    },
                },
                {
                    "clipId": "human_female__weapon__1hs__attack__03",
                    "duration": 1.866666674,
                    "events": {
                        "HitEnd": {"normalizedTime": 0.50},
                    },
                },
                {
                    "clipId": "monster__gremlin__attack__01",
                    "duration": 1.799999952,
                    "events": {"Hit": {"normalizedTime": 0.50}},
                },
            ],
        })

    def _load(self) -> dict:
        try:
            data = json.loads(self.manifest_path.read_text(encoding="utf-8"))
        except Exception as exc:
            raise ValueError(f"attack timeline manifest is invalid: {exc}") from exc
        if int(data.get("schemaVersion") or 0) != SCHEMA_VERSION or data.get("project") != PROJECT:
            raise ValueError("attack timeline manifest identity is invalid")
        if not isinstance(data.get("timelines"), list):
            raise ValueError("attack timeline manifest timelines must be a list")
        return data

    def _write_manifest(self, data: dict) -> None:
        self.manifest_path.parent.mkdir(parents=True, exist_ok=True)
        self.manifest_path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    @staticmethod
    def _lua_string(value: str) -> str:
        return json.dumps(str(value), ensure_ascii=False)

    @staticmethod
    def _lua_number(value: float) -> str:
        text = f"{float(value):.9f}".rstrip("0").rstrip(".")
        return text if text else "0"

    def export_runtime(self) -> None:
        data = self._load()
        lines = [
            "-- generated from assets/manifests/attack-timelines.json; do not edit by hand.",
            "local BY_CLIP = {",
        ]
        for row in sorted(data.get("timelines") or [], key=lambda item: str(item.get("clipId") or "")):
            clip_id = str(row.get("clipId") or "").strip()
            duration = float(row.get("duration") or 0)
            if not clip_id or duration <= 0:
                continue
            lines.append(f"    [{self._lua_string(clip_id)}] = table.freeze({{")
            lines.append(f"        duration = {self._lua_number(duration)},")
            if clip_id in SPLIT_FINAL_DAMAGE_CLIPS:
                lines.append("        splitFinalDamage = true,")
            lines.append("        events = table.freeze({")
            events = row.get("events") if isinstance(row.get("events"), dict) else {}
            for event_name in ALL_EVENT_NAMES:
                event = events.get(event_name)
                if not isinstance(event, dict):
                    continue
                normalized = max(0.0, min(1.0, float(event.get("normalizedTime") or 0)))
                lines.append(
                    f"            {event_name} = table.freeze({{ normalizedTime = {self._lua_number(normalized)} }}),"
                )
            lines.extend(["        }),", "    }),"])
        lines.extend(["}", "", "return table.freeze(BY_CLIP)", ""])
        self.runtime_path.parent.mkdir(parents=True, exist_ok=True)
        atomic_text(self.runtime_path, "\n".join(lines))

    def _timeline_map(self) -> dict[str, dict]:
        return {str(row.get("clipId") or ""): row for row in self._load().get("timelines") or []}

    @staticmethod
    def _character_preview(character: dict) -> tuple[str, str]:
        """Use the v2 assembly's published rig for timeline pose preview.

        Assembly recipes intentionally have no whole-character Model Asset ID.
        The timeline editor only needs the Bone hierarchy for pose sampling;
        never fabricate a whole-model publication or use a legacy model.
        """
        if character.get("visual_mode") == "assembly":
            rig = (character.get("assembly_resolved") or {}).get("rig") or {}
            return str(rig.get("asset_id") or ""), "rig"
        return str(character.get("model_asset_id") or ""), "model"

    def _attack_rows(self) -> list[dict]:
        timeline_map = self._timeline_map()
        rows: list[dict] = []
        for character in self.characters.list():
            character_id = str(character.get("id") or "")
            for clip in self.animations.list_for_character(character_id):
                if str(clip.get("slot") or "") != "attack":
                    continue
                clip_id = str(clip.get("clip_id") or "")
                timeline = timeline_map.get(clip_id) or {}
                preview_id, preview_mode = self._character_preview(character)
                weapon_set = str(clip.get("weapon_set") or "")
                catalog = event_catalog_for_subject(catalog_subject("characters", weapon_set, clip_id))
                allowed_events = {row["name"] for row in catalog}
                saved_events = timeline.get("events") if isinstance(timeline.get("events"), dict) else {}
                required_events = {
                    name: event for name, event in saved_events.items() if name in allowed_events
                }
                configured = (float(timeline.get("duration") or 0) > 0
                              and all(name in required_events for name in allowed_events)
                              and ('HitFirst' not in allowed_events or required_events['HitFirst']['normalizedTime'] < required_events['HitEnd']['normalizedTime'])
                              and not bool(timeline.get("reviewRequired")))
                rows.append({
                    "subjectType": "characters",
                    "subjectId": character_id,
                    "subjectName": str(character.get("display_name") or character_id),
                    "modelAssetId": preview_id,
                    "previewMode": preview_mode,
                    "clipId": clip_id,
                    "clipName": str(clip.get("name") or clip_id),
                    "animationAssetId": str(clip.get("asset_id") or ""),
                    "weaponSet": weapon_set,
                    "eventCatalog": catalog,
                    "variant": int(clip.get("variant") or 0),
                    "duration": float(timeline.get("duration") or 0),
                    "events": required_events,
                    "configured": configured,
                    "needsReview": bool(timeline.get("reviewRequired")),
                })
        for monster in self.monsters.list():
            slug = str(monster.get("slug") or "")
            for clip in self.monster_animations.list_for_monster(slug):
                if str(clip.get("slot") or "") != "attack":
                    continue
                clip_id = str(clip.get("clip_id") or clip.get("id") or "")
                timeline = timeline_map.get(clip_id) or {}
                rows.append({
                    "subjectType": "monsters",
                    "subjectId": slug,
                    "subjectName": str(monster.get("name_en") or slug),
                    "modelAssetId": str(monster.get("model_asset_id") or ""),
                    "clipId": clip_id,
                    "clipName": str(clip.get("name") or clip_id),
                    "animationAssetId": str(clip.get("asset_id") or ""),
                    "weaponSet": "",
                    "eventCatalog": event_catalog_for_subject("monsters"),
                    "variant": int(clip.get("variant") or 0),
                    "duration": float(timeline.get("duration") or 0),
                    "events": dict(timeline.get("events") or {}),
                    "configured": bool(timeline) and not bool(timeline.get("reviewRequired")),
                    "needsReview": bool(timeline.get("reviewRequired")),
                })
        rows.sort(key=lambda row: (row["subjectType"], row["subjectName"].casefold(), row["clipName"].casefold()))
        return rows

    def snapshot(self) -> dict:
        rows = self._attack_rows()
        subjects = {"characters": [], "monsters": []}
        seen: set[tuple[str, str]] = set()
        for row in rows:
            key = (row["subjectType"], row["subjectId"])
            if key in seen:
                continue
            seen.add(key)
            subjects[row["subjectType"]].append({"id": row["subjectId"], "name": row["subjectName"]})
        return {
            "schemaVersion": SCHEMA_VERSION,
            "project": PROJECT,
            "eventCatalogs": EVENT_CATALOGS,
            "subjects": subjects,
            "items": rows,
        }

    def _find_attack(self, clip_id: str) -> dict:
        clip_id = str(clip_id or "").strip()
        row = next((item for item in self._attack_rows() if item["clipId"] == clip_id), None)
        if not row:
            raise ValueError(f"unknown registered attack animation: {clip_id}")
        if not str(row.get("modelAssetId") or "").isdigit():
            raise ValueError("publish the selected rig/model before opening the timeline editor")
        if not str(row.get("animationAssetId") or "").isdigit():
            raise ValueError("publish the selected attack animation before opening the timeline editor")
        return row

    @staticmethod
    def _validate_events(subject_type: str, raw_events: dict, weapon_set: str = "", clip_id: str = "") -> dict:
        allowed = event_names_for_subject(subject_type, weapon_set, clip_id)
        events = {}
        for event_name, raw in raw_events.items():
            if event_name not in allowed or not isinstance(raw, dict):
                continue
            events[event_name] = {
                "normalizedTime": max(0.0, min(1.0, float(raw.get("normalizedTime") or 0)))
            }
        if subject_type == "characters" and weapon_set == "bow":
            if "Release" not in events:
                raise ValueError("bow attack timeline requires Release")
        elif subject_type == "characters":
            if "HitEnd" not in events:
                raise ValueError("character attack timeline requires HitEnd")
            if 'HitFirst' in allowed and ('HitFirst' not in events or not events['HitFirst']['normalizedTime'] < events['HitEnd']['normalizedTime']):
                raise ValueError('attack timeline requires HitFirst before HitEnd')
        elif subject_type == "monsters":
            if "Hit" not in events:
                raise ValueError("monster attack timeline requires Hit")
        else:
            raise ValueError(f"unsupported timeline subject type: {subject_type}")
        return events

    def event_catalog_for_subject(self, subject_type: str, weapon_set: str = "") -> list[dict]:
        return event_catalog_for_subject(
            catalog_subject(subject_type, weapon_set))

    def begin_editor_session(self, clip_id: str) -> dict:
        row = self._find_attack(clip_id)
        session_id = uuid.uuid4().hex
        for key, old in list(self.sessions.items()):
            if old.get("mode") == "sound": self.sessions.pop(key, None)
        session = {
            "sessionId": session_id,
            "clipId": row["clipId"],
            "subjectType": row["subjectType"],
            "weaponSet": row.get("weaponSet", ""),
            "eventCatalog": row["eventCatalog"],
            "subjectId": row["subjectId"],
            "subjectName": row["subjectName"],
            "clipName": row["clipName"],
            "modelAssetId": row["modelAssetId"],
            "animationAssetId": row["animationAssetId"],
            "duration": float(row.get("duration") or 0),
            "events": json.loads(json.dumps(row.get("events") or {})),
            "revision": 0,
            "studioReady": False,
            "updatedAt": time.time(),
        }
        self.sessions[session_id] = session
        return json.loads(json.dumps(session))

    def begin_sound_session(self, row, draft, definitions):
        session_id = uuid.uuid4().hex
        session = dict(row, sessionId=session_id, mode="sound", duration=draft["duration"],
                       events={m["id"]: {"normalizedTime": m["normalizedTime"]} for m in draft["markers"]},
                       eventCatalog=definitions, revision=0, studioReady=False, updatedAt=time.time())
        # Only one sound preview can own the shared Studio editor.
        for key, old in list(self.sessions.items()):
            if old.get("mode") == "sound": self.sessions.pop(key, None)
        self.sessions[session_id] = session
        return self.editor_state(session_id)

    def editor_state(self, session_id: str) -> dict:
        session = self.sessions.get(str(session_id or ""))
        if not session:
            raise ValueError("timeline editor session expired or was not found")
        return json.loads(json.dumps(session))

    def update_editor_state(self, payload: dict) -> dict:
        session = self.sessions.get(str(payload.get("sessionId") or ""))
        if not session:
            raise ValueError("timeline editor session expired or was not found")
        duration = float(payload.get("duration") or session.get("duration") or 0)
        if session.get("mode") == "sound" and (not math.isfinite(duration) or not 0 < duration <= 600):
            raise ValueError("Invalid sound preview duration")
        if duration > 0:
            session["duration"] = duration
        action = str(payload.get("action") or "ready")
        if action == "ready":
            session["studioReady"] = True
        elif action == "set-event":
            event_name = str(payload.get("eventName") or "")
            allowed = ({d['name'] for d in session['eventCatalog']} if session.get('mode') == 'sound'
                       else event_names_for_subject(str(session.get("subjectType") or ""), str(session.get("weaponSet") or ""),
                                                    str(session.get("clipId") or "")))
            if event_name not in allowed:
                raise ValueError(f"unsupported event for this attack type: {event_name}")
            normalized = float(payload.get("normalizedTime") or 0)
            if session.get("mode") == "sound" and not math.isfinite(normalized):
                raise ValueError("Invalid sound marker time")
            session.setdefault("events", {})[event_name] = {
                "normalizedTime": max(0.0, min(0.999999 if session.get("mode") == "sound" else 1.0, normalized))
            }
            session["studioReady"] = True
        else:
            raise ValueError(f"unsupported timeline editor action: {action}")
        session["revision"] = int(session.get("revision") or 0) + 1
        session["updatedAt"] = time.time()
        return self.editor_state(session["sessionId"])

    def save(self, payload: dict) -> dict:
        clip_id = str(payload.get("clipId") or "").strip()
        attack = self._find_attack(clip_id)
        duration = float(payload.get("duration") or 0)
        if duration <= 0:
            raise ValueError("timeline duration must be greater than zero")
        raw_events = payload.get("events")
        if not isinstance(raw_events, dict):
            raise ValueError("timeline events are required")
        events = self._validate_events(str(attack.get("subjectType") or ""), raw_events,
                                       str(attack.get("weaponSet") or ""), clip_id)

        data = self._load()
        row = {"clipId": clip_id, "duration": duration, "events": events}
        for index, current in enumerate(data["timelines"]):
            if str(current.get("clipId") or "") == clip_id:
                data["timelines"][index] = row
                break
        else:
            data["timelines"].append(row)
        data["timelines"].sort(key=lambda item: str(item.get("clipId") or ""))
        self._write_manifest(data)
        self.export_runtime()
        return self.snapshot()
