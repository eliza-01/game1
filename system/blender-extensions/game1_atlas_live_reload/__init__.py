"""Refresh external atlas images selected in Blender's Image Editor."""

import bpy

from . import watcher


class GAME1ATLAS_OT_toggle_live_reload(bpy.types.Operator):
    bl_idname = "image.game1_atlas_live_reload"
    bl_label = "Atlas Live Reload"
    bl_description = "Watch this external PSD or PNG and refresh materials when it changes"
    bl_options = {"UNDO"}

    @classmethod
    def poll(cls, context):
        image = getattr(context.space_data, "image", None)
        if image and image.is_editable and (watcher.enabled(image) or watcher.atlas_path(image)):
            return True
        cls.poll_message_set("Select an unpacked, external PSD or PNG")
        return False

    def execute(self, context):
        image = context.space_data.image
        if watcher.enabled(image):
            del image[watcher.WATCH_PROPERTY]
            watcher.forget(image)
            self.report({"INFO"}, "Atlas Live Reload disabled")
        else:
            image[watcher.WATCH_PROPERTY] = True
            watcher.start()
            self.report({"INFO"}, "Watching external atlas")
        return {"FINISHED"}


def draw_image_menu(self, context):
    image = context.space_data.image
    if image:
        self.layout.separator()
        icon = "CHECKBOX_HLT" if watcher.enabled(image) else "CHECKBOX_DEHLT"
        self.layout.operator(GAME1ATLAS_OT_toggle_live_reload.bl_idname, icon=icon)


def register():
    bpy.utils.register_class(GAME1ATLAS_OT_toggle_live_reload)
    bpy.types.IMAGE_MT_image.append(draw_image_menu)
    bpy.app.handlers.load_post.append(watcher.on_file_loaded)
    bpy.app.handlers.undo_post.append(watcher.on_history_changed)
    bpy.app.handlers.redo_post.append(watcher.on_history_changed)
    watcher.start()


def unregister():
    watcher.stop()
    bpy.app.handlers.redo_post.remove(watcher.on_history_changed)
    bpy.app.handlers.undo_post.remove(watcher.on_history_changed)
    bpy.app.handlers.load_post.remove(watcher.on_file_loaded)
    bpy.types.IMAGE_MT_image.remove(draw_image_menu)
    bpy.utils.unregister_class(GAME1ATLAS_OT_toggle_live_reload)
