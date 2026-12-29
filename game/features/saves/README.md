# Подключение раздела «Сохранения»

Хост владеет каталогом, выбором пути и проверенным источником для копии. Пример подключения в хосте, имена обработчиков условные.

```gdscript
var saves = preload("res://features/saves/saves.tscn").instantiate()

func show_saves(slots: Array, current_id: String) -> void:
    saves.open_requested.connect(open_or_preview)
    saves.backup_requested.connect(preview_backup)
    saves.export_requested.connect(choose_export_path)
    saves.import_requested.connect(choose_import_file)
    saves.confirm_copy_requested.connect(create_separate_copy)
    saves.cancel_preview_requested.connect(discard_preview)
    saves.close_requested.connect(close_saves)
    add_child(saves)
    saves.present(slots, current_id)
```

Подключить сигналы один раз на экземпляр. Для повторного показа вызвать `present` с актуальным каталогом. Передавать локальный `id` строкой. Для одноимённых гильдий нужны разные метки `label`. Ниже приведён условный пример записи для `present` или `show_preview`.

```gdscript
{"id": "a", "label": "Кампания 1", "guild": "Ива", "revision": 3, "level": 2, "requires_copy": false}
```

- `open_or_preview(id)` открывает выбранную кампанию. При `requires_copy` хост готовит просмотр v1 или v2 через `saves.show_preview(data)`. То же делает `choose_import_file()` после проверки выбранного файла. Закрытие диалога без выбора оставляет экран как есть.
- Если `revision == 0`, текущая запись недоступна. Экран скрывает уровень и номер записи, блокирует открытие и экспорт. Можно выбрать другую кампанию или проверить резерв.
- Кнопка `%Backup` вызывает `backup_requested(id)` для выбранной строки. Только по этому сигналу хост отправляет `GuildProfiles` команду `{"op": "preview_backup", "id": id}` без пути. Ответ передаёт в `saves.show_preview(view.preview)`. Только у проверенного резерва в словаре просмотра есть `is_backup: true`. Если резерв отсутствует или нечитаем, хост вызывает `saves.show_error(message)`.
- В просмотре резерва `Esc` или «Отмена» возвращает к исходной строке и кнопке проверки. После подтверждения хост выбирает новую копию предыдущего состояния. Исходные файлы остаются без изменений.
- Хост хранит именно просмотренный источник до отмены или явного подтверждения. По `confirm_copy_requested` создаёт отдельную копию один раз и отвечает `saves.present(slots, current_id)` либо `saves.show_error(message)`. До ответа повторное подтверждение и отмена заблокированы.
- При отмене, ошибке или обновлении каталога сбросить источник и не передавать устаревшие ответы. В `message` передавать понятную игроку причину без путей и служебных данных.
