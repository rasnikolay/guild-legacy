extends SceneTree

const SIZE := Vector2i(1280, 720)

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В headless размер окна может отличаться от игрового разрешения.
	var viewport := SubViewport.new()
	viewport.size = SIZE
	root.add_child(viewport)
	var layer := CanvasLayer.new()
	viewport.add_child(layer)

	var equipment = preload("res://features/equipment/equipment.tscn").instantiate()
	layer.add_child(equipment)
	equipment.present({"id": "a", "name": "Клинок А", "damage": 10, "wide": false}, [
		{"id": "b", "name": "Клинок Б", "damage": 13, "wide": true, "delta": 3},
		{"id": "c", "name": "Клинок В", "damage": 8, "wide": false, "delta": -2},
	])
	await _check(equipment, "Снаряжение")
	equipment.free()

	var summary = preload("res://features/summary/summary.tscn").instantiate()
	layer.add_child(summary)
	summary.present({
		"victory": true, "elapsed_ticks": 7500, "previous_ticks": 8100,
		"gold": 12, "experience": 5, "weapon": {"name": "Клинок Б", "damage": 13, "delta": 3},
	})
	await _check(summary, "Победа")
	summary.present({
		"victory": false, "elapsed_ticks": 3600, "previous_ticks": 0,
		"gold": 0, "experience": 0, "weapon": {},
	})
	await _check(summary, "Поражение")
	summary.free()

	var campaign = preload("res://features/new_campaign/new_campaign.tscn").instantiate()
	layer.add_child(campaign)
	await _check(campaign, "Новая кампания")
	campaign.free()

	var saves = preload("res://features/saves/saves.tscn").instantiate()
	layer.add_child(saves)
	var slot := {
		"id": "a", "label": "Кампания 1", "guild": "Ива",
		"revision": 3, "level": 2, "requires_copy": false,
	}
	saves.present([slot], "a")
	await _check(saves, "Сохранения")
	saves.show_preview(slot)
	await _check(saves, "Просмотр копии")
	var unavailable := slot.duplicate()
	unavailable.merge({"revision": 0, "level": 0, "guild": "Запись недоступна"}, true)
	saves.present([unavailable], "")
	await _check(saves, "Кампания без основной записи")
	var backup := slot.duplicate()
	backup.is_backup = true
	saves.show_preview(backup)
	await _check(saves, "Просмотр резерва")
	saves.free()

	var hud = preload("res://features/combat_hud/combat_hud.tscn").instantiate()
	layer.add_child(hud)
	var state := {
		"location": "Зал", "hp": 10, "max_hp": 10, "message": "Выберите цель",
		"selected": 1, "speed": 1, "can_strike": true, "finished": false,
		"targets": [
			{"id": 1, "name": "Цель 1", "hp": 6, "max_hp": 6},
			{"id": 2, "name": "Цель 2", "hp": 4, "max_hp": 4},
		],
	}
	hud.present(state)
	await _check(hud, "Бой с двумя целями")
	state.targets.pop_back()
	state.speed = 0
	hud.present(state)
	await _check(hud, "Пауза с одной целью")
	if not _failed:
		print("GL_LAYOUT_OK ", SIZE)
	quit(1 if _failed else 0)


func _check(screen: Control, context: String) -> void:
	# Дать вложенным контейнерам пересчитать размеры после present().
	await process_frame
	await process_frame
	var bounds := Rect2(Vector2.ZERO, Vector2(SIZE))
	var buttons: Array[Button] = []
	for item: Control in screen.find_children("*", "Control", true, false):
		if not item.is_visible_in_tree():
			continue
		if item is Label:
			if item.clip_text or item.text.is_empty():
				continue
		elif not (item is Button or item is LineEdit):
			continue

		var rect := item.get_global_rect()
		if not bounds.encloses(rect):
			push_error("%s — %s за краем %s, область %s" % [
				context, screen.get_path_to(item), SIZE, rect,
			])
			_failed = true
		if not item is Button or item.disabled:
			continue
		for other in buttons:
			var overlap := rect.intersection(other.get_global_rect())
			if overlap.has_area():
				push_error("%s — кнопки %s и %s пересекаются в %s" % [
					context, screen.get_path_to(item), screen.get_path_to(other), overlap,
				])
				_failed = true
		buttons.append(item)
	if buttons.is_empty():
		push_error("%s — нет видимых активных кнопок" % context)
		_failed = true
