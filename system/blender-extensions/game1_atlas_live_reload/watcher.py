"""Debounce Photoshop's disk writes before reloading an existing image datablock."""

from dataclasses import dataclass
from pathlib import Path

import bpy
from bpy.app.handlers import persistent
import imbuf


WATCH_PROPERTY = "game1_atlas_live_reload"
POLL_SECONDS = 0.35
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
PNG_END = b"\x00\x00\x00\x00IEND\xaeB\x60\x82"
PSD_SIGNATURE = b"8BPS\x00\x01"
PSD_HEADER_BYTES = 26


@dataclass
class WatchState:
    path: Path
    observed: tuple | None = None
    applied: tuple | None = None
    rejected: tuple | None = None
    warning: str | None = None

    def report(self, message):
        if self.warning != message:
            print(f"[Atlas Live Reload] {self.path}: {message}", flush=True)
            self.warning = message


_watches = {}


def enabled(image):
    return bool(image.get(WATCH_PROPERTY))


def atlas_path(image):
    if image.source != "FILE" or image.packed_files or not image.filepath:
        return None
    path = Path(bpy.path.abspath(image.filepath, library=image.library))
    return path if path.suffix.lower() in {".psd", ".png"} and path.is_absolute() else None


def file_stamp(path):
    info = path.stat()
    return info.st_mtime_ns, info.st_ctime_ns, info.st_size, info.st_ino


def has_image_header(path, size):
    with path.open("rb") as stream:
        if path.suffix.lower() == ".psd":
            return size > PSD_HEADER_BYTES and stream.read(len(PSD_SIGNATURE)) == PSD_SIGNATURE
        if size < len(PNG_SIGNATURE) + len(PNG_END):
            return False
        if stream.read(len(PNG_SIGNATURE)) != PNG_SIGNATURE:
            return False
        stream.seek(-len(PNG_END), 2)
        return stream.read() == PNG_END


def decodable_image(path):
    try:
        buffer = imbuf.load(str(path))
    except (OSError, RuntimeError, ValueError):
        return False
    buffer.free()
    return True


def refresh(image, state):
    try:
        stamp = file_stamp(state.path)
        if stamp != state.observed:
            state.observed = stamp
            return
        if stamp == state.applied:
            state.warning = None
            return
        if stamp == state.rejected:
            return
        if image.is_dirty:
            state.report("Waiting for unsaved Blender image edits to be resolved")
            return
        if not has_image_header(state.path, stamp[2]):
            state.report("Waiting for a complete image file")
            state.rejected = stamp
            return
        if not decodable_image(state.path):
            state.report("Cannot decode image. Keeping the last loaded image")
            state.rejected = stamp
            return
        if file_stamp(state.path) != stamp:
            state.observed = None
            return
        image.reload()
        state.applied = stamp
        state.warning = None
    except (OSError, RuntimeError) as error:
        state.observed = None
        state.report(str(error))


def forget(image):
    _watches.pop(image.session_uid, None)


def poll():
    active = set()
    for image in bpy.data.images:
        if not image.is_editable or not enabled(image):
            continue
        uid = image.session_uid
        active.add(uid)
        path = atlas_path(image)
        if path is None:
            forget(image)
            continue
        state = _watches.get(uid)
        if state is None or state.path != path:
            state = _watches[uid] = WatchState(path)
        refresh(image, state)

    for uid in _watches.keys() - active:
        del _watches[uid]
    return POLL_SECONDS if active else None


def start():
    if not bpy.app.timers.is_registered(poll):
        bpy.app.timers.register(poll, first_interval=POLL_SECONDS)


def stop():
    if bpy.app.timers.is_registered(poll):
        bpy.app.timers.unregister(poll)
    _watches.clear()


@persistent
def on_file_loaded(_unused):
    _watches.clear()
    start()


@persistent
def on_history_changed(_unused):
    start()
