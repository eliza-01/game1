# Атлас Photoshop → Blender

1. В Blender 5.2 установите [Game1 Atlas Live Reload](../../artifacts/blender-extensions/game1_atlas_live_reload-1.1.0.zip) через **Edit → Preferences → Get Extensions → Install from Disk**.
2. Откройте исходный `.psd` в узле **Image Texture** материала. Если диалог скрывает PSD, отключите фильтр файлов. В **Image Editor** выберите то же изображение и включите **Image → Atlas Live Reload**. Оставьте PSD внешним файлом и сохраните `.blend`, чтобы сохранить настройку.
3. Правьте атлас в Photoshop и нажимайте **Ctrl+S**. Blender прочитает сохранённое совмещённое изображение PSD и обновит модель в **Material Preview**. Если Photoshop предлагает включить максимальную совместимость при сохранении PSD, включите её, чтобы сохранить совмещённый слой.

Чтобы остановить обновление, выключите **Atlas Live Reload** в меню **Image**. Расширение также поддерживает внешние PNG. При ошибке чтения Blender сохраняет предыдущую загруженную текстуру и пишет сообщение в системную консоль.

Если ранее добавили `game1_atlas_export.jsx` в **Script Events Manager**, удалите только этот обработчик. Группу `[Blender Live Atlas]` можно убрать, если она пустая.
