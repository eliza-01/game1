"""Exercise PSD and PNG replacement with real Blender image datablocks."""

import os
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory
import zlib

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import game1_atlas_live_reload as extension
from game1_atlas_live_reload import watcher


def png_chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def png_bytes(red, green, blue):
    return (
        watcher.PNG_SIGNATURE
        + png_chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0))
        + png_chunk(b"IDAT", zlib.compress(bytes((0, red, green, blue, 255))))
        + watcher.PNG_END
    )


def psd_bytes(red, green, blue):
    header = struct.pack(">4sH6xHIIHH", b"8BPS", 1, 3, 1, 1, 8, 3)
    empty_sections = struct.pack(">III", 0, 0, 0)
    raw_composite = struct.pack(">HBBB", 0, red, green, blue)
    return header + empty_sections + raw_composite


def replace_file(path, data):
    staged = path.with_suffix(".tmp")
    staged.write_bytes(data)
    os.replace(staged, path)


def assert_rgb(image, expected):
    actual = tuple(image.pixels[:3])
    assert actual == expected, (image.name, actual, expected)


def run(folder):
    path = folder / "atlas.png"
    red, green, blue = (1, 0, 0), (0, 1, 0), (0, 0, 1)
    red_png = png_bytes(255, 0, 0)
    green_png = png_bytes(0, 255, 0)
    blue_png = png_bytes(0, 0, 255)
    path.write_bytes(red_png)
    watched = bpy.data.images.load(str(path))
    other = bpy.data.images.load(str(path))
    watched_name = watched.name
    assert_rgb(watched, red)
    assert_rgb(other, red)

    material = bpy.data.materials.new("Atlas acceptance material")
    material.use_fake_user = True
    node = material.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = watched
    shader = material.node_tree.nodes.get("Principled BSDF")
    material.node_tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])

    assert watcher.poll() is None
    watched[watcher.WATCH_PROPERTY] = True
    watcher.poll()
    watcher.poll()
    assert_rgb(watched, red)
    replace_file(path, green_png)
    watcher.poll()
    assert_rgb(watched, red)
    watcher.poll()
    assert node.image == watched
    assert_rgb(watched, green)
    assert_rgb(other, red)

    replace_file(path, blue_png[:-12])
    watcher.poll()
    watcher.poll()
    assert_rgb(watched, green)
    replace_file(path, watcher.PNG_SIGNATURE + b"invalid data" + watcher.PNG_END)
    watcher.poll()
    watcher.poll()
    assert_rgb(watched, green)
    path.unlink()
    watcher.poll()
    assert_rgb(watched, green)
    replace_file(path, blue_png)
    watcher.poll()
    watcher.poll()
    assert_rgb(watched, blue)

    watched.pack()
    assert watcher.atlas_path(watched) is None
    watcher.poll()
    replace_file(path, red_png)
    watcher.poll()
    watcher.poll()
    assert_rgb(watched, blue)
    watched.unpack(method="USE_ORIGINAL")
    watched.filepath = "//atlas.png"
    blend = folder / "atlas.blend"
    bpy.ops.wm.save_as_mainfile(filepath=str(blend), relative_remap=False)
    bpy.ops.wm.open_mainfile(filepath=str(blend))
    watched = bpy.data.images[watched_name]
    assert watcher.enabled(watched)
    assert watcher.atlas_path(watched) == path
    assert bpy.app.timers.is_registered(watcher.poll)
    watcher.poll()
    watcher.poll()
    assert_rgb(watched, red)
    del watched[watcher.WATCH_PROPERTY]
    assert watcher.poll() is None
    assert not watcher._watches


def test_psd(folder):
    path = folder / "atlas.psd"
    path.write_bytes(psd_bytes(255, 0, 0))
    image = bpy.data.images.load(str(path))
    image[watcher.WATCH_PROPERTY] = True
    watcher.poll()
    watcher.poll()
    assert_rgb(image, (1, 0, 0))

    replace_file(path, psd_bytes(0, 255, 0))
    watcher.poll()
    assert_rgb(image, (1, 0, 0))
    watcher.poll()
    assert_rgb(image, (0, 1, 0))

    replace_file(path, psd_bytes(0, 0, 255)[:26])
    watcher.poll()
    watcher.poll()
    assert_rgb(image, (0, 1, 0))
    bpy.data.images.remove(image)
    assert watcher.poll() is None


extension.register()
try:
    assert not bpy.ops.image.game1_atlas_live_reload.poll()
    with TemporaryDirectory() as temporary:
        folder = Path(temporary)
        run(folder)
        test_psd(folder)
finally:
    extension.unregister()
    assert not bpy.app.timers.is_registered(watcher.poll)
    assert watcher.on_file_loaded not in bpy.app.handlers.load_post
    assert watcher.on_history_changed not in bpy.app.handlers.undo_post
    assert watcher.on_history_changed not in bpy.app.handlers.redo_post

print("Atlas Live Reload: PASS")
