from __future__ import annotations

from services.projection_io import atomic_text

from pathlib import Path
from datetime import datetime, timezone
import hashlib
import json
import math
import re
import uuid

SCHEMA_VERSION = 2
RUNTIME_SCHEMA_VERSION = 2
PROJECT = "game1"
MAX_PARTS = 256
SHAPES = {"Block", "Ball", "Cylinder", "Wedge", "CornerWedge"}


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


def _finite(value: object, label: str) -> float:
    try:
        number = float(value)
    except (TypeError, ValueError) as exc:
        raise ValueError(f"{label} must be a number") from exc
    if not math.isfinite(number):
        raise ValueError(f"{label} must be finite")
    return number


class LocationStore:
    """Project-owned volumetric zones authored in Studio Edit mode."""

    def __init__(self, root: Path, bridge):
        self.root = root.resolve()
        self.bridge = bridge
        self.manifest_path = self.root / "assets/manifests/locations.json"
        self.registry_path = self.root / "src/shared/world/LocationRegistry.luau"
        self._ensure()

    @staticmethod
    def _empty() -> dict:
        return {"schemaVersion": SCHEMA_VERSION, "project": PROJECT, "records": {}}

    def _ensure(self) -> None:
        self.manifest_path.parent.mkdir(parents=True, exist_ok=True)
        if not self.manifest_path.is_file():
            self._atomic_json(self.manifest_path, self._empty())
        raw = json.loads(self.manifest_path.read_text(encoding="utf-8"))
        if raw.get("schemaVersion") == 1 and raw.get("project") == PROJECT and isinstance(raw.get("records"), dict):
            # Preserve polygon source verbatim; no arbitrary height or extrusion.
            if raw["records"]:
                backup = self.manifest_path.with_name("locations.polygon-v1.backup.json")
                if backup.exists() and json.loads(backup.read_text(encoding="utf-8")) != raw:
                    raise ValueError("Polygon backup already exists with different content; archive it before migration")
                if not backup.exists():
                    self._atomic_json(backup, raw)
            raw = {**raw, "schemaVersion": SCHEMA_VERSION, "records": {
                key: {**{k: row[k] for k in ("locationId", "name", "placeId", "createdAtUtc", "updatedAtUtc") if k in row},
                      "parts": [], "needsCapture": True} for key, row in raw["records"].items()}}
            self._atomic_json(self.manifest_path, raw)
        manifest = self._load()
        self._write_registry(manifest)

    def _load(self) -> dict:
        try:
            value = json.loads(self.manifest_path.read_text(encoding="utf-8"))
        except Exception as exc:
            raise ValueError(f"cannot read locations.json: {exc}") from exc
        if value.get("schemaVersion") != SCHEMA_VERSION or value.get("project") != PROJECT:
            raise ValueError("invalid locations.json schema/project")
        if not isinstance(value.get("records"), dict):
            raise ValueError("invalid locations.json records")
        return value

    @staticmethod
    def _validate_parts(raw_parts: object) -> list[dict]:
        if not isinstance(raw_parts, list) or not 1 <= len(raw_parts) <= MAX_PARTS:
            raise ValueError(f"Select from 1 to {MAX_PARTS} primitive Parts in Studio")
        parts = []
        for index, raw in enumerate(raw_parts, 1):
            if not isinstance(raw, dict) or not isinstance(raw.get("shape"), str) or raw["shape"] not in SHAPES:
                raise ValueError(f"Zone Part {index}: unsupported primitive shape")
            def numbers(key, count):
                values = raw.get(key)
                if not isinstance(values, list) or len(values) != count:
                    raise ValueError(f"Zone Part {index}: invalid {key}")
                return [_finite(value, f"Part {index} {key}") for value in values]
            size = numbers("size", 3)
            cf = numbers("worldCFrame", 12)
            if any(not 0.001 < v <= 4096 for v in size) or any(abs(v) > 1000000 for v in cf[:3]):
                raise ValueError(f"Zone Part {index}: size or position out of range")
            axes = [cf[3:6], cf[6:9], cf[9:12]]
            dot = lambda a, b: sum(x*y for x, y in zip(a, b))
            if any(abs(dot(axis, axis)-1) > 1e-4 for axis in axes) or any(abs(dot(axes[i], axes[j])) > 1e-4 for i in range(3) for j in range(i)):
                raise ValueError(f"Zone Part {index}: invalid rotation basis")
            a,b,c = axes
            det = dot(a, [b[1]*c[2]-b[2]*c[1], b[2]*c[0]-b[0]*c[2], b[0]*c[1]-b[1]*c[0]])
            if abs(det-1) > 1e-4:
                raise ValueError(f"Zone Part {index}: invalid rotation determinant")
            parts.append({"shape": raw["shape"], "size": size, "worldCFrame": cf})
        return parts

    @staticmethod
    def _core(record: dict) -> dict:
        return {"locationId": str(record.get("locationId") or ""),
                "name": str(record.get("name") or ""),
                "placeId": int(record.get("placeId") or 0),
                "parts": record.get("parts") or []}

    @classmethod
    def _fingerprint(cls, record: dict) -> str:
        body = json.dumps(cls._core(record), ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        return hashlib.sha256(body.encode("utf-8")).hexdigest()

    def _validate_record(self, payload: dict) -> dict:
        location_id = str(payload.get("locationId") or "").strip().casefold()
        if not re.fullmatch(r"location-[a-z0-9-]{12,64}", location_id):
            raise ValueError("Location ID is invalid")
        name = " ".join(str(payload.get("name") or "").strip().split())
        if not name or len(name) > 80:
            raise ValueError("Location name must contain from 1 to 80 characters")
        place_id = _finite(payload.get("placeId", 0), "Place ID")
        if place_id < 0 or not place_id.is_integer():
            raise ValueError("Place ID must be a non-negative integer")
        parts = self._validate_parts(payload.get("parts"))
        now = utc_now()
        return {
            "locationId": location_id,
            "name": name,
            "placeId": int(place_id),
            "parts": parts,
            "createdAtUtc": str(payload.get("createdAtUtc") or now),
            "updatedAtUtc": now,
        }

    def _record_view(self, record: dict) -> dict:
        value = json.loads(json.dumps(record))
        sync = record.get("studioSync") or {}
        synchronized = sync.get("status") == "synced" and sync.get("recordFingerprint") == self._fingerprint(record)
        value["syncState"] = "synced" if synchronized else ("error" if sync.get("status") == "error" else "stale")
        if record.get("needsCapture"):
            value["syncState"] = "needs capture"
        value["partCount"] = len(record.get("parts") or [])
        return value

    def snapshot(self) -> dict:
        manifest = self._load()
        records = [self._record_view(row) for _, row in sorted(manifest["records"].items())]
        return {
            "schemaVersion": SCHEMA_VERSION,
            "project": PROJECT,
            "records": records,
            "recordCount": len(records),
            "manifestPath": self.manifest_path.relative_to(self.root).as_posix(),
            "registryPath": self.registry_path.relative_to(self.root).as_posix(),
        }

    def capture(self, payload: dict) -> dict:
        manifest = self._load()
        location_id = str(payload.get("locationId") or "").strip().casefold() or f"location-{uuid.uuid4().hex}"
        existing = manifest["records"].get(location_id) or {}
        name = " ".join(str(payload.get("name") or existing.get("name") or "New Location").strip().split()) or "New Location"
        if not re.fullmatch(r"location-[a-z0-9-]{12,64}", location_id):
            raise ValueError("Location ID is invalid")
        if len(name) > 80:
            raise ValueError("Location name must contain from 1 to 80 characters")
        result = self.bridge(
            "capture",
            operation_id=str(uuid.uuid4()),
            location_id=location_id,
            name=name,
            place_id=int(payload.get("placeId") or existing.get("placeId") or 0),
            timeout_seconds=30,
        )
        if result.get("captured") is not True:
            raise ValueError("Studio did not confirm Part capture")
        draft = {
            **existing,
            "locationId": location_id,
            "name": name,
            "placeId": int(result.get("placeId") or 0),
            "parts": self._validate_parts(result.get("parts")),
            "needsCapture": False,
        }
        return {"ok": True, "draft": draft, "studio": result}

    def register(self, payload: dict) -> dict:
        manifest = self._load()
        location_id = str(payload.get("locationId") or "").strip().casefold()
        existing = manifest["records"].get(location_id) or {}
        record = self._validate_record({**existing, **payload})
        fingerprint = self._fingerprint(record)
        # A fingerprint proves only the last acknowledged write, not current Studio state.
        # Always upsert so Save also repairs missing markers.
        try:
            studio = self.bridge(
                "upsert",
                operation_id=str(uuid.uuid4()),
                location_id=record["locationId"],
                name=record["name"],
                place_id=record["placeId"],
                parts=record["parts"],
                timeout_seconds=30,
            )
            if studio.get("synchronized") is not True or not studio.get("markerPath"):
                raise ValueError("Studio did not confirm the zone marker upsert")
            record["studioSync"] = {
                "status": "synced",
                "recordFingerprint": fingerprint,
                "placeId": int(studio.get("placeId") or record["placeId"]),
                "markerPath": str(studio["markerPath"]),
                "syncedAtUtc": utc_now(),
            }
        except Exception as exc:
            studio = {"ok": False, "synchronized": False, "error": str(exc)}
            record["studioSync"] = {
                "status": "error",
                "recordFingerprint": fingerprint,
                "error": str(exc),
                "attemptedAtUtc": utc_now(),
            }
        manifest["records"][record["locationId"]] = record
        self._commit(manifest)
        return {"ok": True, "record": self._record_view(record), "studio": studio}

    def select(self, payload: dict) -> dict:
        location_id = str(payload.get("locationId") or "").strip().casefold()
        record = self._load()["records"].get(location_id)
        if not record:
            raise ValueError("Location is not registered")
        return self.bridge("select", operation_id=str(uuid.uuid4()), location_id=location_id,
                           place_id=record["placeId"], timeout_seconds=30)

    def restore(self) -> dict:
        manifest = self._load()
        if any(row.get("needsCapture") for row in manifest["records"].values()):
            raise ValueError("Recapture or delete old polygon zones before restoring markers")
        records = [self._core(self._validate_record(record)) for record in manifest["records"].values()]
        result = self.bridge("sync", operation_id=str(uuid.uuid4()), records=records, timeout_seconds=45)
        if result.get("synchronized") is not True:
            raise ValueError("Studio did not confirm marker restore")
        synced_ids = {str(value) for value in (result.get("syncedLocationIds") or [])}
        if not synced_ids.issubset(manifest["records"]):
            raise ValueError("Studio returned unregistered zone IDs")
        now = utc_now()
        for record in manifest["records"].values():
            if record["locationId"] not in synced_ids:
                continue
            record["studioSync"] = {
                "status": "synced",
                "recordFingerprint": self._fingerprint(record),
                "placeId": int(result.get("placeId") or record.get("placeId") or 0),
                "markerPath": "",
                "syncedAtUtc": now,
            }
        self._commit(manifest)
        return {"ok": True, "studio": result, "recordCount": len(synced_ids), "totalRecordCount": len(records)}

    def delete(self, payload: dict) -> dict:
        manifest = self._load()
        location_id = str(payload.get("locationId") or "").strip().casefold()
        record = manifest["records"].get(location_id)
        if not record:
            raise ValueError("Location is not registered")
        # Keep the canonical record until the matching Studio acknowledges deletion.
        # A lost response can be retried: the Studio delete is idempotent.
        studio = self.bridge("delete", operation_id=str(uuid.uuid4()), location_id=location_id,
                             place_id=record["placeId"], timeout_seconds=30)
        if studio.get("synchronized") is not True:
            raise ValueError("Studio did not confirm zone deletion; registry kept")
        del manifest["records"][location_id]
        self._commit(manifest)
        return {"ok": True, "locationId": location_id, "studio": studio}

    def validate(self) -> dict:
        manifest = self._load()
        errors: list[str] = []
        seen: set[str] = set()
        for key, source in manifest["records"].items():
            try:
                if source.get("needsCapture"):
                    errors.append(f"{key}: recapture volume Parts")
                    continue
                record = self._validate_record(source)
                if key != record["locationId"]:
                    errors.append(f"record key mismatch: {key}")
                if record["locationId"] in seen:
                    errors.append(f"duplicate locationId: {record['locationId']}")
                seen.add(record["locationId"])
            except Exception as exc:
                errors.append(f"{key}: {exc}")
        expected = self._runtime_payload(manifest)
        if not self.registry_path.is_file():
            errors.append("LocationRegistry.luau is missing")
        elif expected["sourceDigest"] not in self.registry_path.read_text(encoding="utf-8"):
            errors.append("LocationRegistry.luau is stale")
        if errors:
            raise ValueError("Location validation failed: " + " | ".join(errors))
        return {"ok": True, "recordCount": len(manifest["records"]), "registryCurrent": True}

    def _runtime_payload(self, manifest: dict) -> dict:
        records = [self._core(row) for _, row in sorted(manifest["records"].items()) if not row.get("needsCapture")]
        digest = hashlib.sha256(
            json.dumps(records, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")
        ).hexdigest()
        return {
            "schemaVersion": RUNTIME_SCHEMA_VERSION,
            "project": PROJECT,
            "sourceDigest": digest,
            "records": records,
        }

    def _write_registry(self, manifest: dict) -> None:
        payload = self._runtime_payload(manifest)
        encoded = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        self.registry_path.parent.mkdir(parents=True, exist_ok=True)
        atomic_text(
            self.registry_path,
            "-- generated from assets/manifests/locations.json. do not edit by hand.\n"
            "-- client-readable volumetric zone registry.\n"
            "local HttpService = game:GetService(\"HttpService\")\n\n"
            f"local data = HttpService:JSONDecode([==[{encoded}]==])\n\n"
            "return table.freeze(data)\n",
        )

    def _commit(self, manifest: dict) -> None:
        self._atomic_json(self.manifest_path, manifest)
        self._write_registry(manifest)

    @staticmethod
    def _atomic_json(path: Path, value: dict) -> None:
        tmp = path.with_suffix(path.suffix + ".tmp")
        tmp.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        tmp.replace(path)
